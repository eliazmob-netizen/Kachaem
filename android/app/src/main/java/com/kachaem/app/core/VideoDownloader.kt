package com.kachaem.app.core

import android.content.Context
import com.kachaem.app.data.AppSettings
import com.kachaem.app.data.AudioCodec
import com.kachaem.app.data.DownloadTask
import com.kachaem.app.data.ProfileItem
import com.kachaem.app.data.StreamOption
import com.kachaem.app.data.VideoMode
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File

object VideoDownloader {
    @Volatile
    private var initialized = false

    val isReady: Boolean
        get() = initialized

    fun ensureInit(context: Context): Boolean {
        if (initialized) return true
        return synchronized(this) {
            if (initialized) return true
            val ok = runCatching {
                YoutubeDL.getInstance().init(context.applicationContext)
                FFmpeg.getInstance().init(context.applicationContext)
                true
            }.getOrDefault(false)
            initialized = ok
            ok
        }
    }

    suspend fun probeUrl(
        context: Context,
        url: String,
        settings: AppSettings
    ): Pair<String, List<StreamOption>> = withContext(Dispatchers.IO) {
        if (!ensureInit(context)) {
            return@withContext Pair(url, emptyList())
        }
        val req = YoutubeDLRequest(url).apply {
            addOption("--dump-single-json")
            addOption("--no-playlist")
            addOption("--socket-timeout", "15")
            MihomoManager.activeProxyUrl(settings)?.let { addOption("--proxy", it) }
        }
        val resp = runCatching { YoutubeDL.getInstance().execute(req) }.getOrNull()
            ?: return@withContext Pair(url, emptyList())

        val json = runCatching { JSONObject(resp.out) }.getOrNull()
            ?: return@withContext Pair(url, emptyList())

        val title = json.optString("title", url)
        val formats = json.optJSONArray("formats") ?: return@withContext Pair(title, emptyList())
        val out = mutableListOf<StreamOption>()
        for (i in formats.length() - 1 downTo 0) {
            val f = formats.getJSONObject(i)
            val id = f.optString("format_id", "")
            val ext = f.optString("ext", "")
            val h = f.optInt("height", 0)
            val fps = f.optInt("fps", 0)
            val vc = f.optString("vcodec", "none")
            val ac = f.optString("acodec", "none")
            val bytes = f.optLong("filesize", f.optLong("filesize_approx", 0L))
            val mb = bytes / (1024.0 * 1024.0)
            if (id.isBlank() || (vc == "none" && ac == "none")) continue
            val res = if (h > 0) "${h}p" else "Аудио"
            val label = "$res${if (fps > 0) " ${fps}fps" else ""} · $ext · ${if (mb > 0.1) String.format("%.1f МБ", mb) else "—"}"
            out.add(StreamOption(id, label, res, fps, vc, ac, ext, mb))
            if (out.size >= 40) break
        }
        Pair(title, out)
    }

    suspend fun download(
        context: Context,
        task: DownloadTask,
        profile: ProfileItem,
        settings: AppSettings,
        saveDir: File,
        onProgress: (progress: Int, speedText: String, stage: String) -> Unit
    ): Result<String> = withContext(Dispatchers.IO) {
        try {
            if (!ensureInit(context)) {
                return@withContext Result.failure(IllegalStateException("Движок yt-dlp/ffmpeg не инициализирован"))
            }
            if (!saveDir.exists()) saveDir.mkdirs()

            val req = YoutubeDLRequest(task.source).apply {
                addOption("--no-playlist")
                addOption("-N", settings.fragments.toString())
                addOption("-o", "${saveDir.absolutePath}/%(title).120s.%(ext)s")

                MihomoManager.activeProxyUrl(settings)?.let { addOption("--proxy", it) }

                if (profile.audioOnly) {
                    val fmt = if (task.audioCodec != AudioCodec.AUTO.id) task.audioCodec else "mp3"
                    addOption("-f", "bestaudio/best")
                    addOption("-x")
                    addOption("--audio-format", fmt)
                    if (task.audioBitrate > 0) {
                        addOption("--audio-quality", "${task.audioBitrate}K")
                    }
                } else {
                    if (task.selectedFormatId.isNotBlank()) {
                        addOption("-f", "${task.selectedFormatId}+bestaudio/${task.selectedFormatId}/best")
                    } else {
                        val hFilter = if (profile.targetHeight > 0) "[height<=${profile.targetHeight}]" else ""
                        val fpsFilter = if (profile.maxFps > 0) "[fps<=${profile.maxFps + 1}]" else ""
                        addOption("-f", "bv*$hFilter$fpsFilter+ba/b$hFilter/best")
                    }

                    val cont = task.container.ifBlank { profile.container }.lowercase()
                    if (cont == "mkv" || cont == "mp4") {
                        addOption("--merge-output-format", cont)
                    }
                    if (cont == "mp4") {
                        addOption("--postprocessor-args", "Merger:-movie_timescale 1000")
                    }

                    // 3-mode video/audio encoding synced with Windows & CLI
                    val mode = VideoMode.fromId(task.videoMode)
                    val aCodec = AudioCodec.fromId(task.audioCodec)
                    val aCodecArg = when (aCodec) {
                        AudioCodec.AAC -> "-c:a aac -ac 2 -ar 48000"
                        AudioCodec.AC3 -> "-c:a ac3 -ac 2 -ar 48000"
                        AudioCodec.MP3 -> "-c:a libmp3lame -ac 2 -ar 44100"
                        AudioCodec.OPUS -> "-c:a libopus"
                        AudioCodec.AUTO -> "-c:a copy"
                    }
                    val aBrArg = if (aCodec != AudioCodec.AUTO && task.audioBitrate > 0) " -b:a ${task.audioBitrate}k" else ""

                    when (mode) {
                        VideoMode.COPY_ALL -> {
                            if (aCodec != AudioCodec.AUTO) {
                                addOption("--postprocessor-args", "ffmpeg:-c:v copy $aCodecArg$aBrArg")
                            }
                        }
                        VideoMode.COPY_VIDEO_REENCODE_AUDIO -> {
                            addOption("--postprocessor-args", "ffmpeg:-c:v copy $aCodecArg$aBrArg")
                        }
                        VideoMode.REENCODE_VIDEO -> {
                            val vArgs = "-c:v libx264 -preset veryfast -crf 23 -pix_fmt yuv420p"
                            addOption("--postprocessor-args", "ffmpeg:$vArgs $aCodecArg$aBrArg")
                        }
                    }
                }

                if (settings.embedMetadata) addOption("--embed-metadata")
                if (settings.embedThumbnail) addOption("--embed-thumbnail")
                if (settings.embedSubs && !profile.audioOnly) {
                    addOption("--write-subs")
                    addOption("--write-auto-subs")
                    addOption("--embed-subs")
                }
                if (settings.sponsorBlockMode == "remove") {
                    addOption("--sponsorblock-remove", "all")
                } else if (settings.sponsorBlockMode == "mark") {
                    addOption("--sponsorblock-mark", "all")
                }
            }

            YoutubeDL.getInstance().execute(req, task.id) { progress, etaInSeconds, line ->
                val pct = progress.toInt().coerceIn(0, 100)
                val spd = Regex("([0-9.]+[KMG]iB/s)").find(line)?.groupValues?.get(1) ?: if (etaInSeconds > 0) "${etaInSeconds}с" else ""
                onProgress(pct, spd, if (pct >= 99) "Сборка / обработка" else "Загрузка видео")
            }
            Result.success(saveDir.absolutePath)
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    fun cancel(taskId: String) {
        runCatching { YoutubeDL.getInstance().destroyProcessById(taskId) }
    }
}
