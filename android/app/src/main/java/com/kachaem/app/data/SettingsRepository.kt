package com.kachaem.app.data

import android.content.Context
import android.os.Environment
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

class SettingsRepository(private val context: Context) {
    private val prefs = context.getSharedPreferences("kachaem_prefs", Context.MODE_PRIVATE)

    fun loadSettings(): AppSettings {
        val raw = prefs.getString("settings_json", null) ?: return AppSettings()
        return try {
            val j = JSONObject(raw)
            val proxyMode = j.optString("ProxyMode", "")
            val customList = mutableListOf<ProfileItem>()
            val cpArr = j.optJSONArray("CustomProfiles")
            if (cpArr != null) {
                for (i in 0 until cpArr.length()) {
                    val p = cpArr.getJSONObject(i)
                    val maxFileGb = p.optDouble("MaxFileGB", 0.0)
                    customList.add(
                        ProfileItem(
                            id = p.optString("Id", "custom_$i"),
                            name = p.optString("Name", "Свой профиль"),
                            builtIn = false,
                            targetHeight = p.optInt("TargetHeight", 1080),
                            maxFps = p.optInt("MaxFps", 30),
                            requireH264 = p.optBoolean("RequireH264", false),
                            container = p.optString("OutputContainer", "mkv"),
                            convertPolicy = p.optString("ConvertPolicy", "if_needed"),
                            tvMode = p.optBoolean("TvMode", false),
                            encoderMode = p.optString("EncoderMode", "auto"),
                            cpuPreset = p.optString("CpuPreset", "veryfast"),
                            segFormat = p.optString("SegFormat", "ts"),
                            maxBitrateKbps = p.optInt("MaxBitrateKbps", 0),
                            strictMaxSize = p.optBoolean("StrictMaxSize", maxFileGb > 0.0),
                            audioOnly = p.optBoolean("AudioOnly", false),
                            audioFormat = p.optString("AudioFormat", "mp3"),
                            audioCodec = p.optString("AudioCodec", "auto"),
                            audioBitrate = p.optInt("AudioBitrate", 0),
                            maxFileGb = maxFileGb,
                            customArgs = p.optString("CustomArgs", ""),
                            notes = p.optString("Notes", "")
                        )
                    )
                }
            }
            AppSettings(
                activeProfile = j.optString("ActiveProfile", "yt_phone"),
                linkActionMode = if (j.optString("LinkActionMode", "auto") == "prompt") "prompt" else "auto",
                subfolderTemplate = j.optString("SubfolderTemplate", "{channel}"),
                filenameTemplate = j.optString("FilenameTemplate", "{date} - {title}").ifBlank { "{date} - {title}" },
                cleanTitle = j.optBoolean("CleanTitle", true),
                fragments = j.optInt("Fragments", 4).coerceIn(1, 16),
                maxParallel = j.optInt("MaxParallel", 2).coerceIn(1, 6),
                outDirName = j.optString("OutDirName", "Kachaem"),
                proxyMode = proxyMode,
                proxyUrl = j.optString("ProxyUrl", ""),
                subUrl = j.optString("SubUrl", ""),
                proxySwitchStep = j.optDouble("ProxySwitchStep", 3.0).coerceAtLeast(0.5),
                bgProxySearch = j.optBoolean("BgProxySearch", true),
                autoMihomoLifecycle = j.optBoolean("AutoMihomoLifecycle", true),
                skipMihomoOnVpn = j.optBoolean("SkipMihomoOnVpn", true),
                cookieMode = if (proxyMode == "mihomo_sub") "none" else j.optString("CookieMode", "none"),
                appIconId = j.optString("AppIconId", "compass_k"),
                embedSubs = j.optBoolean("EmbedSubs", false),
                embedMetadata = j.optBoolean("EmbedMetadata", true),
                embedThumbnail = j.optBoolean("EmbedThumbnail", false),
                sponsorBlockMode = j.optString("SponsorBlockMode", "off"),
                customArgs = j.optString("CustomArgs", ""),
                preferredClient = j.optString("PreferredClient", ""),
                autoUpdateYtDlp = j.optBoolean("AutoUpdateYtDlp", true),
                updateUrl = j.optString("UpdateUrl", "https://github.com/eliazmob-netizen/Kachaem/releases/latest/download/update.json"),
                customProfiles = customList
            )
        } catch (_: Exception) {
            AppSettings()
        }
    }

    fun saveSettings(s: AppSettings) {
        val safeCookie = if (s.proxyMode == "mihomo_sub") "none" else s.cookieMode
        val cpArr = JSONArray()
        for (p in s.customProfiles) {
            cpArr.put(JSONObject().apply {
                put("Id", p.id)
                put("Name", p.name)
                put("BuiltIn", false)
                put("TargetHeight", p.targetHeight)
                put("MaxFps", p.maxFps)
                put("RequireH264", p.requireH264)
                put("OutputContainer", p.container)
                put("ConvertPolicy", p.convertPolicy)
                put("TvMode", p.tvMode)
                put("EncoderMode", p.encoderMode)
                put("CpuPreset", p.cpuPreset)
                put("SegFormat", p.segFormat)
                put("MaxBitrateKbps", p.maxBitrateKbps)
                put("StrictMaxSize", p.strictMaxSize || p.maxFileGb > 0.0)
                put("AudioOnly", p.audioOnly)
                put("AudioFormat", p.audioFormat)
                put("AudioCodec", p.audioCodec)
                put("AudioBitrate", p.audioBitrate)
                put("MaxFileGB", p.maxFileGb)
                put("CustomArgs", p.customArgs)
                put("Notes", p.notes)
            })
        }
        val j = JSONObject().apply {
            put("ActiveProfile", s.activeProfile)
            put("LinkActionMode", s.linkActionMode)
            put("SubfolderTemplate", s.subfolderTemplate)
            put("FilenameTemplate", s.filenameTemplate)
            put("CleanTitle", s.cleanTitle)
            put("Fragments", s.fragments)
            put("MaxParallel", s.maxParallel)
            put("OutDirName", s.outDirName)
            put("ProxyMode", s.proxyMode)
            put("ProxyUrl", s.proxyUrl)
            put("SubUrl", s.subUrl)
            put("ProxySwitchStep", s.proxySwitchStep)
            put("BgProxySearch", s.bgProxySearch)
            put("AutoMihomoLifecycle", s.autoMihomoLifecycle)
            put("SkipMihomoOnVpn", s.skipMihomoOnVpn)
            put("CookieMode", safeCookie)
            put("AppIconId", s.appIconId)
            put("EmbedSubs", s.embedSubs)
            put("EmbedMetadata", s.embedMetadata)
            put("EmbedThumbnail", s.embedThumbnail)
            put("SponsorBlockMode", s.sponsorBlockMode)
            put("CustomArgs", s.customArgs)
            put("PreferredClient", s.preferredClient)
            put("AutoUpdateYtDlp", s.autoUpdateYtDlp)
            put("UpdateUrl", s.updateUrl)
            put("CustomProfiles", cpArr)
        }
        prefs.edit().putString("settings_json", j.toString()).apply()
    }

    fun exportJson(s: AppSettings): String {
        saveSettings(s)
        return prefs.getString("settings_json", "{}") ?: "{}"
    }

    fun getAllProfiles(s: AppSettings): List<ProfileItem> =
        BUILT_IN_PROFILES + s.customProfiles

    fun getActiveProfile(s: AppSettings): ProfileItem =
        getAllProfiles(s).firstOrNull { it.id == s.activeProfile } ?: BUILT_IN_PROFILES.first()

    fun getDownloadDir(s: AppSettings): File {
        val base = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        val dir = File(base, s.outDirName.ifBlank { "Kachaem" })
        if (!dir.exists()) {
            dir.mkdirs()
        }
        return if (dir.exists() && dir.canWrite()) dir else File(context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), "Kachaem").also { it.mkdirs() }
    }

    fun loadQueue(): List<DownloadTask> {
        val raw = prefs.getString("queue_json", null) ?: return emptyList()
        return try {
            val arr = JSONArray(raw)
            val list = mutableListOf<DownloadTask>()
            for (i in 0 until arr.length()) {
                val j = arr.getJSONObject(i)
                val filesArr = j.optJSONArray("selectedTorrentFiles")
                val files = mutableListOf<Int>()
                if (filesArr != null) {
                    for (k in 0 until filesArr.length()) files.add(filesArr.getInt(k))
                }
                val savedStatus = runCatching { TaskStatus.valueOf(j.optString("status", "PENDING")) }.getOrDefault(TaskStatus.PENDING)
                val restoredStatus = if (savedStatus == TaskStatus.RUNNING) TaskStatus.PENDING else savedStatus
                list.add(
                    DownloadTask(
                        id = j.getString("id"),
                        kind = runCatching { TaskKind.valueOf(j.optString("kind", "VIDEO")) }.getOrDefault(TaskKind.VIDEO),
                        source = j.getString("source"),
                        title = j.optString("title", j.getString("source")),
                        thumbnailUrl = j.optString("thumbnailUrl", ""),
                        channel = j.optString("channel", ""),
                        uploader = j.optString("uploader", ""),
                        uploadDate = j.optString("uploadDate", ""),
                        videoId = j.optString("videoId", ""),
                        playlistTitle = j.optString("playlistTitle", ""),
                        profileId = j.optString("profileId", "yt_phone"),
                        container = j.optString("container", "mp4"),
                        videoMode = j.optString("videoMode", VideoMode.COPY_ALL.id),
                        audioCodec = j.optString("audioCodec", AudioCodec.AUTO.id),
                        audioBitrate = j.optInt("audioBitrate", 0),
                        selectedFormatId = j.optString("selectedFormatId", ""),
                        selectedTorrentFiles = files,
                        status = restoredStatus,
                        progress = j.optInt("progress", 0),
                        speedText = j.optString("speedText", ""),
                        stageText = j.optString("stageText", restoredStatus.label),
                        errorText = j.optString("errorText", ""),
                        savedPath = j.optString("savedPath", ""),
                        mediaInfo = j.optString("mediaInfo", ""),
                        convertInfo = j.optString("convertInfo", ""),
                        peers = j.optInt("peers", 0),
                        createdAt = j.optLong("createdAt", System.currentTimeMillis())
                    )
                )
            }
            list
        } catch (_: Exception) {
            emptyList()
        }
    }

    fun saveQueue(tasks: List<DownloadTask>) {
        val arr = JSONArray()
        for (t in tasks) {
            arr.put(JSONObject().apply {
                put("id", t.id)
                put("kind", t.kind.name)
                put("source", t.source)
                put("title", t.title)
                put("thumbnailUrl", t.thumbnailUrl)
                put("channel", t.channel)
                put("uploader", t.uploader)
                put("uploadDate", t.uploadDate)
                put("videoId", t.videoId)
                put("playlistTitle", t.playlistTitle)
                put("profileId", t.profileId)
                put("container", t.container)
                put("videoMode", t.videoMode)
                put("audioCodec", t.audioCodec)
                put("audioBitrate", t.audioBitrate)
                put("selectedFormatId", t.selectedFormatId)
                put("selectedTorrentFiles", JSONArray(t.selectedTorrentFiles))
                put("status", t.status.name)
                put("progress", t.progress)
                put("speedText", t.speedText)
                put("stageText", t.stageText)
                put("errorText", t.errorText)
                put("savedPath", t.savedPath)
                put("mediaInfo", t.mediaInfo)
                put("convertInfo", t.convertInfo)
                put("peers", t.peers)
                put("createdAt", t.createdAt)
            })
        }
        prefs.edit().putString("queue_json", arr.toString()).apply()
    }
}
