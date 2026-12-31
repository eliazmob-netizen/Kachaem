package com.kachaem.app.data

object AppVersions {
    const val PLATFORM_VERSION = "2026.12"
    const val ANDROID_VERSION = "1.11"
    const val WINDOWS_VERSION = "2.13"
    const val CLI_VERSION = "v3.39"
}

enum class AudioCodec(val id: String, val label: String) {
    AUTO("auto", "Авто (как у оригинала)"),
    AAC("aac", "AAC (универсальный)"),
    AC3("ac3", "AC3 (Dolby Digital для ТВ)"),
    MP3("mp3", "MP3 (макс. совместимость)"),
    OPUS("opus", "Opus (компактный для MKV)");

    fun bitrates(): List<Int> = when (this) {
        AUTO -> listOf(0)
        AAC -> listOf(0, 96, 128, 160, 192, 256, 320)
        AC3 -> listOf(0, 128, 192, 256, 384, 448, 640)
        MP3 -> listOf(0, 128, 160, 192, 256, 320)
        OPUS -> listOf(0, 64, 96, 128, 160, 192, 256)
    }

    companion object {
        fun fromId(id: String?): AudioCodec =
            entries.firstOrNull { it.id == id } ?: AUTO
    }
}

enum class VideoMode(val id: String, val label: String, val shortLabel: String) {
    COPY_ALL("copy_all", "Без перекодирования (копия)", "Копия"),
    COPY_VIDEO_REENCODE_AUDIO("copy_video_reencode_audio", "Видео копия + перекод аудио", "Видео копия + аудио"),
    REENCODE_VIDEO("reencode_video", "Перекодировать видео и аудио", "Перекод всего");

    companion object {
        fun fromId(id: String?): VideoMode =
            entries.firstOrNull { it.id == id } ?: COPY_ALL
    }
}

enum class TaskKind { VIDEO, TORRENT }

enum class TaskStatus(val label: String) {
    STAGED("Подготовка"),
    PENDING("В очереди"),
    RUNNING("Загрузка"),
    PAUSED("Пауза"),
    DONE("Готово"),
    ERROR("Ошибка"),
    CANCELLED("Отменено")
}

data class ProfileItem(
    val id: String,
    val name: String,
    val builtIn: Boolean = true,
    val targetHeight: Int = 1080,
    val maxFps: Int = 30,
    val requireH264: Boolean = false,
    val container: String = "mkv",
    val convertPolicy: String = "if_needed", // never, if_needed, always
    val tvMode: Boolean = false,
    val encoderMode: String = "auto", // auto, cpu, nvenc, amf, qsv
    val cpuPreset: String = "veryfast", // ultrafast..slow
    val segFormat: String = "ts", // none, ts, mp4
    val maxBitrateKbps: Int = 0,
    val strictMaxSize: Boolean = false,
    val audioOnly: Boolean = false,
    val audioFormat: String = "mp3", // mp3, m4a, opus
    val audioCodec: String = "auto",
    val audioBitrate: Int = 0,
    val maxFileGb: Double = 0.0,
    val customArgs: String = "",
    val notes: String = ""
)

val BUILT_IN_PROFILES = listOf(
    ProfileItem(
        id = "yt_max",
        name = "YouTube Макс (оригинал)",
        targetHeight = 0,
        maxFps = 0,
        container = "mkv",
        convertPolicy = "never",
        notes = "Макс. качество (4K/8K, VP9/AV1/H.264, 60fps) строго без перекодирования."
    ),
    ProfileItem(
        id = "yt_phone",
        name = "Телефон 1080p 30fps",
        targetHeight = 1080,
        maxFps = 30,
        container = "mp4",
        convertPolicy = "never",
        notes = "Оптимально для смартфона: 1080p 30fps без лишнего перекодирования."
    ),
    ProfileItem(
        id = "telegram_1080",
        name = "Telegram 1080p 30fps (MP4)",
        targetHeight = 1080,
        maxFps = 30,
        requireH264 = true,
        tvMode = true,
        container = "mp4",
        convertPolicy = "if_needed",
        notes = "MP4 H.264 1080p 30fps для быстрой отправки."
    ),
    ProfileItem(
        id = "legacy_tv_x264",
        name = "Мой ТВ (PS50C490 — MKV)",
        targetHeight = 1080,
        maxFps = 30,
        requireH264 = true,
        tvMode = true,
        encoderMode = "cpu",
        cpuPreset = "veryfast",
        segFormat = "mp4",
        container = "mkv",
        convertPolicy = "if_needed",
        maxBitrateKbps = 3800,
        maxFileGb = 3.9,
        strictMaxSize = true,
        notes = "MKV, H.264 High@L4.0, 1080p 30fps, до 3.9 ГБ."
    ),
    ProfileItem(
        id = "standard",
        name = "Универсальный ТВ / ПК (MP4)",
        targetHeight = 1080,
        maxFps = 30,
        requireH264 = true,
        tvMode = true,
        container = "mp4",
        convertPolicy = "if_needed",
        notes = "MP4 с -movie_timescale 1000."
    ),
    ProfileItem(
        id = "audio_only",
        name = "Только аудио (MP3 / M4A)",
        targetHeight = 0,
        maxFps = 0,
        container = "mp3",
        convertPolicy = "never",
        audioOnly = true,
        audioFormat = "mp3",
        audioCodec = "mp3",
        audioBitrate = 192,
        notes = "Извлекает аудиодорожку с метаданными."
    )
)

data class AppSettings(
    val activeProfile: String = "yt_phone",
    val linkActionMode: String = "auto", // "auto" = сразу качать по активному профилю, "prompt" = меню выбора перед загрузкой
    val subfolderTemplate: String = "{channel}",
    val filenameTemplate: String = "{date} - {title}",
    val cleanTitle: Boolean = true,
    val fragments: Int = 4,
    val maxParallel: Int = 2,
    val outDirName: String = "Kachaem",
    val proxyMode: String = "", // "", "local", "mihomo_sub"
    val proxyUrl: String = "",
    val subUrl: String = "",
    val proxySwitchStep: Double = 3.0,
    val bgProxySearch: Boolean = true,
    val autoMihomoLifecycle: Boolean = true,
    val skipMihomoOnVpn: Boolean = true,
    val cookieMode: String = "none", // none, file
    val appIconId: String = "compass_k",
    val embedSubs: Boolean = false,
    val embedMetadata: Boolean = true,
    val embedThumbnail: Boolean = false,
    val sponsorBlockMode: String = "off",
    val customArgs: String = "",
    val preferredClient: String = "", // auto-learned working player_client: "", "android_vr", "tv", "ios", "mweb", "web_safari"
    val autoUpdateYtDlp: Boolean = true,
    val updateUrl: String = "https://github.com/eliazmob-netizen/Kachaem/releases/latest/download/update.json",
    val customProfiles: List<ProfileItem> = emptyList()
)

data class StreamOption(
    val formatId: String,
    val label: String,
    val resolution: String,
    val fps: Int,
    val vCodec: String,
    val aCodec: String,
    val ext: String,
    val sizeMb: Double
)

data class TorrentFileItem(
    val index: Int,
    val path: String,
    val sizeBytes: Long,
    val selected: Boolean = true
)

data class DownloadTask(
    val id: String,
    val kind: TaskKind,
    val source: String,
    val title: String,
    val thumbnailUrl: String = "",
    val channel: String = "",
    val uploader: String = "",
    val uploadDate: String = "",
    val videoId: String = "",
    val playlistTitle: String = "",
    val profileId: String,
    val container: String = "mp4",
    val videoMode: String = VideoMode.COPY_ALL.id,
    val audioCodec: String = AudioCodec.AUTO.id,
    val audioBitrate: Int = 0,
    val selectedFormatId: String = "",
    val selectedTorrentFiles: List<Int> = emptyList(),
    val status: TaskStatus = TaskStatus.PENDING,
    val progress: Int = 0,
    val speedText: String = "",
    val stageText: String = "Ожидание",
    val errorText: String = "",
    val savedPath: String = "",
    val mediaInfo: String = "",
    val convertInfo: String = "",
    val peers: Int = 0,
    val createdAt: Long = System.currentTimeMillis()
)

data class HardwareInfo(
    val cpuCores: Int,
    val abis: String,
    val totalRamGb: Double,
    val freeDiskGb: Double,
    val hwCodecs: String,
    val batterySaver: Boolean,
    val networkType: String,
    val recParallel: Int,
    val recFragments: Int,
    val recHint: String
)

enum class CheckSeverity { OK, WARN, ERROR }

data class SelfCheckItem(
    val id: String,
    val name: String,
    val severity: CheckSeverity,
    val detail: String,
    val fixInstruction: String,
    val fixAction: String = "" // notif, battery, storage, mihomo_cookies, proxy_off, rescan
)
