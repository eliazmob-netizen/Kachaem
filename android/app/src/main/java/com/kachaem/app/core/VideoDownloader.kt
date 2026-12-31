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

data class ProbeResult(
    val title: String,
    val streams: List<StreamOption>,
    val errorMessage: String? = null,
    val usedClient: String = "",
    val thumbnailUrl: String = "",
    val channel: String = "",
    val uploader: String = "",
    val uploadDate: String = "",
    val playlistTitle: String = "",
    val videoId: String = "",
    val mediaInfo: String = ""
)

object VideoDownloader {
    val YOUTUBE_CLIENTS = listOf(
        "android_vr",
        "tv",
        "ios",
        "mweb",
        "web_safari",
        ""
    )

    @Volatile
    private var initialized = false

    @Volatile
    private var autoUpdatedThisSession = false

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

    fun getVersion(context: Context): String {
        return runCatching {
            if (!ensureInit(context)) "не инициализирован"
            else YoutubeDL.getInstance().version(context.applicationContext) ?: "неизвестно"
        }.getOrDefault("неизвестно")
    }

    suspend fun updateEngine(context: Context, preferNightly: Boolean = true): Result<String> = withContext(Dispatchers.IO) {
        try {
            if (!ensureInit(context)) {
                return@withContext Result.failure(IllegalStateException("Движок не инициализирован"))
            }
            val channels = if (preferNightly) {
                listOf("NIGHTLY" to YoutubeDL.UpdateChannel.NIGHTLY, "STABLE" to YoutubeDL.UpdateChannel.STABLE)
            } else {
                listOf("STABLE" to YoutubeDL.UpdateChannel.STABLE, "NIGHTLY" to YoutubeDL.UpdateChannel.NIGHTLY)
            }
            var lastEx: Exception? = null
            for ((chLabel, ch) in channels) {
                try {
                    val status = YoutubeDL.getInstance().updateYoutubeDL(context.applicationContext, ch)
                    autoUpdatedThisSession = true
                    val ver = getVersion(context)
                    val msg = when (status) {
                        YoutubeDL.UpdateStatus.DONE -> "yt-dlp обновлён до $ver ($chLabel)"
                        YoutubeDL.UpdateStatus.ALREADY_UP_TO_DATE -> "Уже актуальный yt-dlp: $ver ($chLabel)"
                        else -> "Обновление завершено ($ver): $status"
                    }
                    return@withContext Result.success(msg)
                } catch (e: Exception) {
                    lastEx = e
                }
            }
            Result.failure(lastEx ?: IllegalStateException("Не удалось обновить yt-dlp"))
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    fun friendlyError(raw: String): String {
        val text = raw.trim()
        if (text.isBlank()) return "Неизвестная ошибка загрузки."
        if (text.contains("HTTP Error 403", ignoreCase = true) || text.contains("Forbidden", ignoreCase = true)) {
            return "YouTube отклонил загрузку (403 Forbidden). Откройте «Проверка» → «Автодиагностика (Агент)» — обновит yt-dlp и подберёт рабочий клиент (android_vr / tv / ios)."
        }
        if (text.contains("No address associated with hostname", ignoreCase = true) || text.contains("Errno 7", ignoreCase = true)) {
            return "Не удаётся найти адрес сервера (DNS / Errno 7). Включите системный VPN или рабочую подписку Mihomo."
        }
        if (text.contains("Connection refused", ignoreCase = true) || text.contains("Errno 111", ignoreCase = true)) {
            return "Соединение отклонено (Errno 111). Проверьте, запущен ли Mihomo / прокси, или отключите прокси."
        }
        if (text.contains("Name or service not known", ignoreCase = true) || text.contains("Temporary failure in name resolution", ignoreCase = true)) {
            return "Ошибка DNS. Проверьте интернет, VPN или подписку Mihomo."
        }
        if (text.contains("timed out", ignoreCase = true)) {
            return "Истекло время ожидания ответа. Повторите попытку или переключите сервер VPN/Mihomo."
        }
        if (text.contains("Sign in to confirm", ignoreCase = true) || text.contains("not a bot", ignoreCase = true)) {
            return "YouTube заблокировал этот IP (проверка «не бот»). Смените локацию VPN/сервер Mihomo и запустите «Автодиагностика»."
        }
        if (text.contains("Failed to extract any player response", ignoreCase = true)) {
            return "Не удалось получить данные видео. Нажмите «Обновить yt-dlp» или запустите «Автодиагностика»."
        }
        if (text.contains("UNEXPECTED_EOF_WHILE_READING", ignoreCase = true) || text.contains("SSLError", ignoreCase = true) || text.contains("TLS", ignoreCase = true)) {
            return "Соединение оборвано при TLS/SSL (блокировка провайдера или нерабочий узел). Включите системный VPN или рабочую подписку Mihomo."
        }
        if (text.contains("Video unavailable", ignoreCase = true) || text.contains("Private video", ignoreCase = true)) {
            return "Видео недоступно, удалено или имеет ограниченный доступ."
        }
        val errLine = text.lineSequence().firstOrNull { it.trim().startsWith("ERROR:") }
        return (errLine ?: text.lineSequence().lastOrNull { it.isNotBlank() } ?: text).take(280)
    }

    fun isClientFallbackEligible(raw: String): Boolean {
        val text = raw.lowercase()
        return listOf(
            "http error 403",
            "forbidden",
            "sign in to confirm",
            "not a bot",
            "failed to extract any player response",
            "requested format is not available",
            "unable to download video data",
            "po token",
            "sabr"
        ).any { text.contains(it) }
    }

    private fun isNetworkFailoverEligible(raw: String): Boolean {
        val text = raw.lowercase()
        if (text.contains("video unavailable") || text.contains("private video") || text.contains("members-only")) {
            return false
        }
        return listOf(
            "no address associated with hostname",
            "errno 7",
            "errno 111",
            "errno 104",
            "connection refused",
            "connection reset",
            "connection aborted",
            "temporary failure in name resolution",
            "name or service not known",
            "timed out",
            "timeout",
            "ssl",
            "eof",
            "proxy",
            "unable to download api page",
            "unable to download webpage",
            "transporterror",
            "incomplete read",
            "http error 403",
            "forbidden",
            "http error 429",
            "http error 502",
            "http error 503",
            "sign in to confirm",
            "not a bot"
        ).any { text.contains(it) }
    }

    fun isYouTubeUrl(url: String): Boolean {
        val u = url.lowercase()
        return u.contains("youtube.com") || u.contains("youtu.be")
    }

    fun buildOrderedClients(preferredClient: String): List<String> {
        val pref = preferredClient.trim()
        return if (pref.isNotEmpty() && YOUTUBE_CLIENTS.contains(pref)) {
            listOf(pref) + YOUTUBE_CLIENTS.filterNot { it == pref }
        } else {
            YOUTUBE_CLIENTS
        }
    }

    private fun applyNetworkAndClientFlags(
        req: YoutubeDLRequest,
        settings: AppSettings,
        url: String,
        client: String,
        fastFailover: Boolean = false,
        context: Context? = null
    ) {
        req.addOption("--force-ipv4")
        req.addOption("--geo-bypass")
        req.addOption("--socket-timeout", if (fastFailover) "12" else "20")
        req.addOption("--retries", if (fastFailover) "1" else "2")
        req.addOption("--extractor-retries", if (fastFailover) "0" else "1")
        req.addOption("--fragment-retries", "3")
        // Omit --proxy completely when blank/null or bypassed for active system VPN.
        val proxy = MihomoManager.activeProxyUrl(settings, context)
        if (!proxy.isNullOrBlank()) {
            req.addOption("--proxy", proxy)
        }
        if (isYouTubeUrl(url) && client.isNotBlank()) {
            req.addOption("--extractor-args", "youtube:player_client=$client")
        }
    }

    private fun splitCustomArgs(raw: String): List<String> {
        val out = mutableListOf<String>()
        val matcher = Regex("\"([^\"]*)\"|'([^']*)'|(\\S+)").findAll(raw.trim())
        for (m in matcher) {
            val tok = m.groupValues[1].ifEmpty { m.groupValues[2].ifEmpty { m.groupValues[3] } }
            if (tok.isNotBlank()) out.add(tok)
        }
        return out
    }

    suspend fun probeUrl(
        context: Context,
        url: String,
        settings: AppSettings,
        onStatus: ((String) -> Unit)? = null,
        onClientLearned: ((String) -> Unit)? = null
    ): ProbeResult = withContext(Dispatchers.IO) {
        if (!ensureInit(context)) {
            return@withContext ProbeResult(url, emptyList(), "Движок yt-dlp/ffmpeg не инициализирован")
        }

        val isYt = isYouTubeUrl(url)
        val clients = if (isYt) buildOrderedClients(settings.preferredClient) else listOf("")
        val canCycleMihomo = settings.proxyMode == "mihomo_sub" && MihomoManager.activeProxyUrl(settings, context) != null
        val maxNodeAttempts = if (canCycleMihomo) MihomoManager.maxFailoverAttempts() else 1
        var lastErrorRaw = ""
        var triedNodes = 0
        var didAutoUpdate = false

        nodeLoop@ for (nodeAttempt in 1..maxNodeAttempts) {
            triedNodes = nodeAttempt
            for ((clientIdx, client) in clients.withIndex()) {
                val clientLabel = client.ifBlank { "auto" }
                if (onStatus != null) {
                    val nodePart = if (canCycleMihomo) " · серв. $nodeAttempt/$maxNodeAttempts (${MihomoManager.state.value.activeNode.take(18)})" else ""
                    onStatus("Поиск потоков [$clientLabel]$nodePart")
                }

                val req = YoutubeDLRequest(url).apply {
                    addOption("--dump-single-json")
                    addOption("--no-playlist")
                    applyNetworkAndClientFlags(this, settings, url, client, fastFailover = canCycleMihomo || clients.size > 1, context = context)
                }

                val resp = try {
                    YoutubeDL.getInstance().execute(req)
                } catch (e: Exception) {
                    lastErrorRaw = e.message ?: "Ошибка чтения потоков"
                    // Auto-update yt-dlp once on 403/player_response/bot errors!
                    if (isYt && settings.autoUpdateYtDlp && !autoUpdatedThisSession && !didAutoUpdate && isClientFallbackEligible(lastErrorRaw)) {
                        didAutoUpdate = true
                        onStatus?.invoke("Автообновление yt-dlp для обхода ошибки...")
                        updateEngine(context, preferNightly = true)
                    }
                    if (isYt && clientIdx < clients.lastIndex && isClientFallbackEligible(lastErrorRaw)) {
                        continue
                    }
                    if (canCycleMihomo && nodeAttempt < maxNodeAttempts && isNetworkFailoverEligible(lastErrorRaw)) {
                        val nextNode = MihomoManager.switchToNextNode("смена сервера")
                        if (nextNode != null) {
                            onStatus?.invoke("Смена сервера ($nodeAttempt/$maxNodeAttempts) → ${nextNode.take(22)}")
                            continue@nodeLoop
                        }
                    }
                    break@nodeLoop
                }

                val json = runCatching { JSONObject(resp.out) }.getOrNull()
                if (json == null) {
                    lastErrorRaw = resp.err.ifBlank { resp.out }
                    if (isYt && clientIdx < clients.lastIndex && isClientFallbackEligible(lastErrorRaw)) {
                        continue
                    }
                    if (canCycleMihomo && nodeAttempt < maxNodeAttempts && isNetworkFailoverEligible(lastErrorRaw)) {
                        val nextNode = MihomoManager.switchToNextNode("ошибка разбора")
                        if (nextNode != null) continue@nodeLoop
                    }
                    break@nodeLoop
                }

                if (canCycleMihomo) MihomoManager.markCurrentNodeGood()
                if (isYt && client.isNotBlank() && client != settings.preferredClient) {
                    onClientLearned?.invoke(client)
                }

                val rawTitle = json.optString("title", url).ifBlank { url }
                val directStem = TitleCleaner.extractDirectFileName(url)
                val effectiveRawTitle = if (directStem.isNotBlank() && (rawTitle.isBlank() || rawTitle.startsWith("http", true) || rawTitle == json.optString("id", ""))) {
                    directStem
                } else rawTitle
                val title = if (settings.cleanTitle && directStem.isBlank()) TitleCleaner.cleanTitle(effectiveRawTitle, forFileName = false) else effectiveRawTitle
                val channel = json.optString("channel", "").ifBlank { json.optString("uploader", "") }
                val uploader = json.optString("uploader", "").ifBlank { channel }
                val uploadDate = json.optString("upload_date", "").ifBlank { json.optString("release_date", "") }
                val playlistTitle = json.optString("playlist_title", "")
                val videoId = json.optString("id", "")
                val topMediaInfo = formatMediaInfoFromJson(
                    height = json.optInt("height", 0),
                    fps = json.optInt("fps", 0),
                    vcodec = json.optString("vcodec", ""),
                    vbr = json.optDouble("vbr", json.optDouble("tbr", 0.0)),
                    acodec = json.optString("acodec", ""),
                    abr = json.optDouble("abr", 0.0)
                )
                var thumb = json.optString("thumbnail", "")
                if (thumb.isBlank()) {
                    val thumbs = json.optJSONArray("thumbnails")
                    if (thumbs != null && thumbs.length() > 0) {
                        thumb = thumbs.optJSONObject(thumbs.length() - 1)?.optString("url", "").orEmpty()
                    }
                }
                val formats = json.optJSONArray("formats") ?: return@withContext ProbeResult(
                    title = title,
                    streams = emptyList(),
                    usedClient = client,
                    thumbnailUrl = thumb,
                    channel = channel,
                    uploader = uploader,
                    uploadDate = uploadDate,
                    playlistTitle = playlistTitle,
                    videoId = videoId,
                    mediaInfo = topMediaInfo
                )
                val out = mutableListOf<StreamOption>()
                var bestVideoH = 0
                var bestVideoFps = 0
                var bestVCodec = ""
                var bestVbr = 0.0
                var bestACodec = ""
                var bestAbr = 0.0
                for (i in formats.length() - 1 downTo 0) {
                    val f = formats.getJSONObject(i)
                    val id = f.optString("format_id", "")
                    val ext = f.optString("ext", "")
                    val h = f.optInt("height", 0)
                    val fps = f.optInt("fps", 0)
                    val vc = f.optString("vcodec", "none")
                    val ac = f.optString("acodec", "none")
                    val vbr = f.optDouble("vbr", f.optDouble("tbr", 0.0))
                    val abr = f.optDouble("abr", 0.0)
                    val bytes = f.optLong("filesize", f.optLong("filesize_approx", 0L))
                    val mb = bytes / (1024.0 * 1024.0)
                    if (id.isBlank() || (vc == "none" && ac == "none")) continue
                    if (vc != "none" && (h > bestVideoH || (h == bestVideoH && fps > bestVideoFps))) {
                        bestVideoH = h
                        bestVideoFps = fps
                        bestVCodec = vc
                        bestVbr = vbr
                    }
                    if (ac != "none" && abr > bestAbr) {
                        bestACodec = ac
                        bestAbr = abr
                    }
                    val res = if (h > 0) "${h}p" else "Аудио"
                    val codecShort = if (h > 0) vc.substringBefore('.').take(6) else ac.substringBefore('.').take(6)
                    val label = "$res${if (fps > 0) " ${fps}fps" else ""} · $ext ($codecShort) · ${if (mb > 0.1) String.format("%.1f МБ", mb) else "—"}"
                    out.add(StreamOption(id, label, res, fps, vc, ac, ext, mb))
                    if (out.size >= 40) break
                }
                val resolvedMediaInfo = topMediaInfo.ifBlank {
                    formatMediaInfoFromJson(bestVideoH, bestVideoFps, bestVCodec, bestVbr, bestACodec, bestAbr)
                }
                return@withContext ProbeResult(
                    title = title,
                    streams = out,
                    usedClient = client,
                    thumbnailUrl = thumb,
                    channel = channel,
                    uploader = uploader,
                    uploadDate = uploadDate,
                    playlistTitle = playlistTitle,
                    videoId = videoId,
                    mediaInfo = resolvedMediaInfo
                )
            }
        }

        val prefix = if (canCycleMihomo && triedNodes > 1) "Перебрано $triedNodes серв. Mihomo. " else ""
        ProbeResult(url, emptyList(), prefix + friendlyError(lastErrorRaw.ifBlank { "Не удалось прочитать потоки видео." }))
    }

    private fun shortCodecName(raw: String): String {
        val c = raw.trim().lowercase()
        if (c.isBlank() || c == "none" || c == "unknown") return ""
        return when {
            c.startsWith("av01") || c.startsWith("av1") -> "AV1"
            c.startsWith("vp09") || c.startsWith("vp9") -> "VP9"
            c.startsWith("vp08") || c.startsWith("vp8") -> "VP8"
            c.startsWith("avc1") || c.startsWith("h264") -> "H.264"
            c.startsWith("hev1") || c.startsWith("hvc1") || c.startsWith("hevc") || c.startsWith("h265") -> "H.265"
            c.startsWith("mp4a") || c == "aac" -> "AAC"
            c.startsWith("opus") -> "Opus"
            c.startsWith("ec-3") || c.startsWith("eac3") -> "EAC3"
            c.startsWith("ac-3") || c.startsWith("ac3") -> "AC3"
            c.startsWith("mp3") || c.startsWith("libmp3") -> "MP3"
            c.startsWith("vorbis") -> "Vorbis"
            else -> raw.substringBefore('.').uppercase().take(8)
        }
    }

    private fun formatBitrate(kbps: Double): String {
        if (kbps <= 1.0 || kbps.isNaN() || kbps.isInfinite()) return ""
        return if (kbps >= 1000.0) String.format("%.1f Мбит/с", kbps / 1000.0) else "${kbps.toInt()} кбит/с"
    }

    fun formatMediaInfoFromJson(
        height: Int,
        fps: Int,
        vcodec: String,
        vbr: Double,
        acodec: String,
        abr: Double
    ): String {
        val parts = mutableListOf<String>()
        if (height > 0) parts.add("${height}p")
        if (fps > 0) parts.add("${fps}fps")
        val vc = shortCodecName(vcodec)
        val vb = formatBitrate(vbr)
        if (vc.isNotBlank() && vb.isNotBlank()) parts.add("$vc $vb")
        else if (vc.isNotBlank()) parts.add(vc)
        else if (vb.isNotBlank()) parts.add(vb)
        val ac = shortCodecName(acodec)
        val ab = formatBitrate(abr)
        if (ac.isNotBlank() && ab.isNotBlank()) parts.add("$ac $ab")
        else if (ac.isNotBlank()) parts.add(ac)
        else if (ab.isNotBlank()) parts.add(ab)
        return parts.joinToString(" · ")
    }

    fun buildConvertInfo(task: DownloadTask, profile: ProfileItem): String {
        val cont = task.container.ifBlank { profile.container }.uppercase()
        if (profile.audioOnly) {
            val fmt = when {
                task.audioCodec != AudioCodec.AUTO.id -> task.audioCodec.uppercase()
                profile.audioFormat.isNotBlank() -> profile.audioFormat.uppercase()
                else -> "MP3"
            }
            val br = if (task.audioBitrate > 0) task.audioBitrate else profile.audioBitrate
            return if (br > 0) "Конвертация → аудио $fmt ${br} кбит/с" else "Конвертация → аудио $fmt"
        }
        val mode = VideoMode.fromId(task.videoMode)
        val aCodec = AudioCodec.fromId(task.audioCodec.ifBlank { profile.audioCodec })
        val effAudioBr = if (task.audioBitrate > 0) task.audioBitrate else profile.audioBitrate
        val shouldReencodeVideo = mode == VideoMode.REENCODE_VIDEO || profile.convertPolicy == "always"
        val resPart = if (profile.targetHeight > 0) "${profile.targetHeight}p" else "исх."
        val fpsPart = if (profile.maxFps > 0) " ${profile.maxFps}fps" else ""
        val brPart = if (profile.maxBitrateKbps > 0) " ≤${profile.maxBitrateKbps}к" else ""
        val aPart = if (aCodec != AudioCodec.AUTO) {
            " · ${aCodec.name}${if (effAudioBr > 0) " ${effAudioBr}к" else ""}"
        } else ""
        return when {
            shouldReencodeVideo -> "Конвертация → $cont H.264 $resPart$fpsPart$brPart$aPart"
            mode == VideoMode.COPY_VIDEO_REENCODE_AUDIO || aCodec != AudioCodec.AUTO -> "Видео копия → $cont$aPart"
            profile.convertPolicy == "if_needed" && profile.requireH264 -> "Если нужно → $cont H.264 $resPart$fpsPart"
            else -> "Без конвертации (копия) · $cont"
        }
    }

    suspend fun download(
        context: Context,
        task: DownloadTask,
        profile: ProfileItem,
        settings: AppSettings,
        onProgress: (progress: Int, speedText: String, stage: String) -> Unit,
        onClientLearned: ((String) -> Unit)? = null,
        onMetadata: ((title: String, thumbnailUrl: String, channel: String, uploader: String, uploadDate: String, videoId: String, playlistTitle: String, mediaInfo: String, convertInfo: String) -> Unit)? = null
    ): Result<String> = withContext(Dispatchers.IO) {
        val stageDir = File(MediaStorePublisher.getStagingDir(context), task.id)
        try {
            if (!ensureInit(context)) {
                return@withContext Result.failure(IllegalStateException("Движок yt-dlp/ffmpeg не инициализирован"))
            }

            var metaTitle = task.title
            var metaThumb = task.thumbnailUrl
            var metaChannel = task.channel
            var metaUploader = task.uploader
            var metaDate = task.uploadDate
            var metaVideoId = task.videoId
            var metaPlaylist = task.playlistTitle
            var metaMediaInfo = task.mediaInfo
            val metaConvertInfo = buildConvertInfo(task, profile)

            val directStem = TitleCleaner.extractDirectFileName(task.source)
            if (directStem.isNotBlank() && (metaTitle.isBlank() || metaTitle.startsWith("http", true))) {
                metaTitle = directStem
            }

            // Immediately push conversion info so the card displays it right away
            onMetadata?.invoke(metaTitle, metaThumb, metaChannel, metaUploader, metaDate, metaVideoId, metaPlaylist, metaMediaInfo, metaConvertInfo)

            // In auto-start mode (or retry before metadata was fetched), grab preview + channel + date + stream info first
            if (metaMediaInfo.isBlank() || (directStem.isBlank() && (metaThumb.isBlank() || metaChannel.isBlank() || metaDate.isBlank() || metaTitle.startsWith("http", true)))) {
                onProgress(0, "", "Получение информации и превью...")
                val probe = probeUrl(
                    context = context,
                    url = task.source,
                    settings = settings,
                    onStatus = { st -> onProgress(0, "", st) },
                    onClientLearned = onClientLearned
                )
                if (probe.errorMessage == null) {
                    if (probe.title.isNotBlank() && (directStem.isBlank() || !probe.title.startsWith("http", true))) {
                        metaTitle = probe.title
                    }
                    if (probe.thumbnailUrl.isNotBlank()) metaThumb = probe.thumbnailUrl
                    if (probe.channel.isNotBlank()) metaChannel = probe.channel
                    if (probe.uploader.isNotBlank()) metaUploader = probe.uploader
                    if (probe.uploadDate.isNotBlank()) metaDate = probe.uploadDate
                    if (probe.videoId.isNotBlank()) metaVideoId = probe.videoId
                    if (probe.playlistTitle.isNotBlank()) metaPlaylist = probe.playlistTitle
                    if (probe.mediaInfo.isNotBlank()) metaMediaInfo = probe.mediaInfo
                    onMetadata?.invoke(metaTitle, metaThumb, metaChannel, metaUploader, metaDate, metaVideoId, metaPlaylist, metaMediaInfo, metaConvertInfo)
                }
            }

            val resolvedRes = if (profile.targetHeight > 0) "${profile.targetHeight}p" else ""
            val resolvedOut = TitleCleaner.resolveOutputPath(
                subfolderTemplate = settings.subfolderTemplate,
                filenameTemplate = settings.filenameTemplate,
                cleanTitleFlag = settings.cleanTitle,
                rawTitle = metaTitle.ifBlank { directStem.ifBlank { task.source } },
                channel = metaChannel,
                uploader = metaUploader,
                uploadDate = metaDate,
                playlist = metaPlaylist,
                videoId = metaVideoId,
                resolution = resolvedRes
            )
            val safeStageName = if ((metaTitle.startsWith("http", true) || metaTitle.isBlank()) && directStem.isBlank()) {
                "%(title).120s"
            } else {
                resolvedOut.baseName.replace("%", "")
            }

            val isYt = isYouTubeUrl(task.source)
            val clients = if (isYt) buildOrderedClients(settings.preferredClient) else listOf("")
            val canCycleMihomo = settings.proxyMode == "mihomo_sub" && MihomoManager.activeProxyUrl(settings, context) != null
            val maxNodeAttempts = if (canCycleMihomo) MihomoManager.maxFailoverAttempts() else 1
            var lastEx: Exception? = null
            var didAutoUpdate = false

            nodeLoop@ for (nodeAttempt in 1..maxNodeAttempts) {
                for ((clientIdx, client) in clients.withIndex()) {
                    runCatching { stageDir.deleteRecursively() }
                    stageDir.mkdirs()

                    val clientLabel = client.ifBlank { "auto" }
                    val nodePart = if (canCycleMihomo) " · ${MihomoManager.state.value.activeNode.take(18)}" else ""
                    onProgress(0, "", "Попытка [$clientLabel]$nodePart")

                    val req = YoutubeDLRequest(task.source).apply {
                        addOption("--no-playlist")
                        addOption("-N", settings.fragments.toString())
                        addOption("-o", "${stageDir.absolutePath}/$safeStageName.%(ext)s")
                        applyNetworkAndClientFlags(this, settings, task.source, client, fastFailover = false, context = context)

                        if (profile.audioOnly) {
                            val fmt = when {
                                task.audioCodec != AudioCodec.AUTO.id -> task.audioCodec
                                profile.audioFormat.isNotBlank() -> profile.audioFormat
                                else -> "mp3"
                            }
                            addOption("-f", "bestaudio/best")
                            addOption("-x")
                            addOption("--audio-format", fmt)
                            if (task.audioBitrate > 0) {
                                addOption("--audio-quality", "${task.audioBitrate}K")
                            } else if (profile.audioBitrate > 0) {
                                addOption("--audio-quality", "${profile.audioBitrate}K")
                            }
                        } else {
                            if (task.selectedFormatId.isNotBlank() && clientIdx == 0) {
                                addOption("-f", "${task.selectedFormatId}+bestaudio/${task.selectedFormatId}/best")
                            } else {
                                val hFilter = if (profile.targetHeight > 0) "[height<=${profile.targetHeight}]" else ""
                                val fpsFilter = if (profile.maxFps > 0) "[fps<=${profile.maxFps + 1}]" else ""
                                if (profile.requireH264) {
                                    addOption(
                                        "-f",
                                        "bv*$hFilter$fpsFilter[vcodec^=avc1][dynamic_range!=HDR10]+ba[ext=m4a]/bv*$hFilter$fpsFilter+ba/b$hFilter/18/best"
                                    )
                                } else {
                                    addOption("-f", "bv*$hFilter$fpsFilter+ba/b$hFilter/18/best")
                                }
                            }

                            val cont = task.container.ifBlank { profile.container }.lowercase()
                            if (cont == "mkv" || cont == "mp4") {
                                addOption("--merge-output-format", cont)
                            }
                            if (cont == "mp4") {
                                addOption("--postprocessor-args", "Merger:-movie_timescale 1000")
                            }

                            val mode = VideoMode.fromId(task.videoMode)
                            val aCodec = AudioCodec.fromId(task.audioCodec.ifBlank { profile.audioCodec })
                            val effAudioBr = if (task.audioBitrate > 0) task.audioBitrate else profile.audioBitrate
                            val aCodecArg = when (aCodec) {
                                AudioCodec.AAC -> "-c:a aac -ac 2 -ar 48000"
                                AudioCodec.AC3 -> "-c:a ac3 -ac 2 -ar 48000"
                                AudioCodec.MP3 -> "-c:a libmp3lame -ac 2 -ar 44100"
                                AudioCodec.OPUS -> "-c:a libopus"
                                AudioCodec.AUTO -> "-c:a copy"
                            }
                            val aBrArg = if (aCodec != AudioCodec.AUTO && effAudioBr > 0) " -b:a ${effAudioBr}k" else ""

                            val shouldReencodeVideo = mode == VideoMode.REENCODE_VIDEO || profile.convertPolicy == "always"
                            when {
                                shouldReencodeVideo -> {
                                    val preset = profile.cpuPreset.ifBlank { "veryfast" }
                                    val brCap = if (profile.maxBitrateKbps > 0) {
                                        " -maxrate ${profile.maxBitrateKbps}k -bufsize ${profile.maxBitrateKbps * 2}k"
                                    } else ""
                                    val vArgs = "-c:v libx264 -preset $preset -crf 23 -pix_fmt yuv420p$brCap"
                                    addOption("--postprocessor-args", "ffmpeg:$vArgs $aCodecArg$aBrArg")
                                }
                                mode == VideoMode.COPY_VIDEO_REENCODE_AUDIO || aCodec != AudioCodec.AUTO -> {
                                    addOption("--postprocessor-args", "ffmpeg:-c:v copy $aCodecArg$aBrArg")
                                }
                            }

                            if (profile.maxFileGb > 0.0 && profile.strictMaxSize) {
                                val mb = (profile.maxFileGb * 1024).toInt().coerceAtLeast(1)
                                addOption("--max-filesize", "${mb}M")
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

                        val extra = listOf(settings.customArgs, profile.customArgs)
                            .joinToString(" ") { it.trim() }
                            .trim()
                        if (extra.isNotEmpty()) {
                            splitCustomArgs(extra).forEach { addOption(it) }
                        }
                    }

                    try {
                        YoutubeDL.getInstance().execute(req, task.id) { progress, etaInSeconds, line ->
                            val pct = progress.toInt().coerceIn(0, 100)
                            val spd = Regex("([0-9.]+[KMG]iB/s)").find(line)?.groupValues?.get(1) ?: if (etaInSeconds > 0) "${etaInSeconds}с" else ""
                            onProgress(pct, spd, if (pct >= 99) "Сборка и сохранение" else "Загрузка [$clientLabel]")
                        }

                        if (canCycleMihomo) MihomoManager.markCurrentNodeGood()
                        if (isYt && client.isNotBlank() && client != settings.preferredClient) {
                            onClientLearned?.invoke(client)
                        }

                        val produced = stageDir.listFiles()
                            ?.filter { f ->
                                f.isFile &&
                                    !f.name.endsWith(".part", true) &&
                                    !f.name.endsWith(".ytdl", true) &&
                                    !f.name.endsWith(".temp", true)
                            }
                            ?.sortedByDescending { it.length() }
                            .orEmpty()

                        if (produced.isEmpty()) {
                            throw IllegalStateException("Файл не был создан в папке загрузки.")
                        }

                        val targetSubdir = TitleCleaner.combineDownloadSubdir(settings.outDirName, resolvedOut.subfolder)
                        var primarySavedPath = ""
                        for (file in produced) {
                            val pubPath = MediaStorePublisher.publishToDownloads(context, file, targetSubdir)
                            if (primarySavedPath.isEmpty()) primarySavedPath = pubPath
                        }
                        runCatching { stageDir.deleteRecursively() }
                        return@withContext Result.success(primarySavedPath)
                    } catch (e: Exception) {
                        lastEx = e
                        val msg = e.message.orEmpty()
                        if (msg.contains("destroyed", ignoreCase = true) || msg.contains("cancel", ignoreCase = true)) {
                            runCatching { stageDir.deleteRecursively() }
                            return@withContext Result.failure(e)
                        }
                        // Automatically update yt-dlp once on 403/player_response/bot errors
                        if (isYt && settings.autoUpdateYtDlp && !autoUpdatedThisSession && !didAutoUpdate && isClientFallbackEligible(msg)) {
                            didAutoUpdate = true
                            onProgress(0, "", "Автообновление yt-dlp (исправление 403)...")
                            updateEngine(context, preferNightly = true)
                        }
                        // Retry with next YouTube player_client strategy (works BOTH with VPN and with Mihomo!)
                        if (isYt && clientIdx < clients.lastIndex && isClientFallbackEligible(msg)) {
                            val nextLabel = clients[clientIdx + 1].ifBlank { "auto" }
                            onProgress(0, "", "Обход 403 → пробую [$nextLabel]")
                            continue
                        }
                        // Retry with next Mihomo server if network/bot/SSL issue
                        if (canCycleMihomo && nodeAttempt < maxNodeAttempts && isNetworkFailoverEligible(msg)) {
                            val nextNode = MihomoManager.switchToNextNode("повтор загрузки")
                            if (nextNode != null) {
                                onProgress(0, "", "Смена сервера → ${nextNode.take(22)}")
                                continue@nodeLoop
                            }
                        }
                        break@nodeLoop
                    }
                }
            }

            runCatching { stageDir.deleteRecursively() }
            Result.failure(lastEx ?: IllegalStateException("Не удалось скачать видео всеми стратегиями."))
        } catch (e: Exception) {
            runCatching { stageDir.deleteRecursively() }
            Result.failure(e)
        }
    }

    fun cancel(taskId: String) {
        runCatching { YoutubeDL.getInstance().destroyProcessById(taskId) }
    }
}
