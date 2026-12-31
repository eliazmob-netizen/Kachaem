package com.kachaem.app.core

import java.net.URI
import java.net.URLDecoder

data class ResolvedOutputPath(
    val subfolder: String,
    val baseName: String
)

object TitleCleaner {
    private val URL_REGEX = Regex("""(?:https?://|www\.)\S+""", RegexOption.IGNORE_CASE)
    private val HASHTAG_REGEX = Regex("""(?:^|\s)#[^\s#.,!?;:()\[\]{}"'«»—–-]+""")
    private val INLINE_HASH_REGEX = Regex("""#[\p{L}\p{N}_-]+""")
    private val INVISIBLE_REGEX = Regex("""[\u200B-\u200F\u202A-\u202E\u2060\uFE0F]""")
    // Keep only Unicode letters, digits, whitespace, and standard punctuation
    private val ALLOWED_DISPLAY_REGEX = Regex("""[^\p{L}\p{N}\s.,!?;:\-–—()"'«»]""")
    private val BRACKET_WRAP_REGEX = Regex("""[()\[\]{}]+\s*[()\[\]{}]+""")
    private val MULTI_SPACE_REGEX = Regex("""\s{2,}""")
    private val MULTI_DASH_REGEX = Regex("""(?:\s*[-–—]\s*){2,}""")
    private val MULTI_PUNCT_REGEX = Regex("""([,!?;:])\s*\1+""")
    private val FILE_FORBIDDEN_REGEX = Regex("""[\\/*?"<>|]""")
    private val DIRECT_MEDIA_EXT_REGEX = Regex("""\.(mp4|mkv|webm|avi|mov|m4v|flv|ts|m3u8|mp3|m4a|opus|ogg|wav|flac)$""", RegexOption.IGNORE_CASE)
    private val EDGE_TRIM_CHARS = charArrayOf(' ', '.', '-', '–', '—', '_', ',', ';', ':')

    fun extractDirectFileName(rawUrl: String): String {
        val trimmed = rawUrl.trim()
        if (!trimmed.startsWith("http://", true) && !trimmed.startsWith("https://", true)) return ""
        return runCatching {
            val path = URI(trimmed).rawPath ?: return ""
            val decoded = runCatching { URLDecoder.decode(path, "UTF-8") }.getOrDefault(path)
            val seg = decoded.substringAfterLast('/').trim()
            if (seg.isNotBlank() && DIRECT_MEDIA_EXT_REGEX.containsMatchIn(seg)) {
                seg.replace(DIRECT_MEDIA_EXT_REGEX, "")
                    .replace(FILE_FORBIDDEN_REGEX, " ")
                    .trim(*EDGE_TRIM_CHARS)
            } else ""
        }.getOrDefault("")
    }

    fun cleanTitle(raw: String, forFileName: Boolean = false): String {
        if (raw.isBlank()) return ""
        var text = raw
        text = INVISIBLE_REGEX.replace(text, "")
        text = URL_REGEX.replace(text, " ")
        text = HASHTAG_REGEX.replace(text, " ")
        text = INLINE_HASH_REGEX.replace(text, " ")
        text = text.replace('_', ' ')
        text = ALLOWED_DISPLAY_REGEX.replace(text, " ")
        text = BRACKET_WRAP_REGEX.replace(text, " ")
        text = MULTI_PUNCT_REGEX.replace(text, "$1")
        text = MULTI_DASH_REGEX.replace(text, " - ")
        text = MULTI_SPACE_REGEX.replace(text, " ").trim()
        text = text.trim(*charArrayOf(' ', '-', '–', '—', ',', ';', ':', '.', '|'))
        if (text.isBlank()) {
            text = raw.replace(FILE_FORBIDDEN_REGEX, " ").replace(MULTI_SPACE_REGEX, " ").trim()
        }

        if (forFileName) {
            text = text.replace(":", " -")
            text = FILE_FORBIDDEN_REGEX.replace(text, " ")
            text = text.replace("\"", "").replace("'", "")
            text = MULTI_DASH_REGEX.replace(text, " - ")
            text = MULTI_SPACE_REGEX.replace(text, " ").trim(*EDGE_TRIM_CHARS)
            if (text.length > 130) {
                text = text.substring(0, 130).trim(*EDGE_TRIM_CHARS)
            }
        }
        return text.ifBlank { "video" }
    }

    fun sanitizeFolderSegment(raw: String, fallback: String = ""): String {
        val cleaned = cleanTitle(raw, forFileName = true)
            .replace("/", " ")
            .replace("\\", " ")
            .trim(*EDGE_TRIM_CHARS)
        val safe = if (cleaned == "video" && raw.isBlank()) "" else cleaned
        val limited = if (safe.length > 64) safe.substring(0, 64).trim(*EDGE_TRIM_CHARS) else safe
        return limited.ifBlank { fallback }
    }

    fun formatUploadDate(rawDate: String): String {
        val digits = rawDate.filter { it.isDigit() }
        if (digits.length >= 8) {
            val y = digits.substring(0, 4)
            val m = digits.substring(4, 6)
            val d = digits.substring(6, 8)
            return "$y.$m.$d"
        }
        val trimmed = rawDate.trim()
        if (Regex("""^\d{4}\.\d{2}\.\d{2}$""").matches(trimmed)) return trimmed
        return ""
    }

    fun resolveOutputPath(
        subfolderTemplate: String,
        filenameTemplate: String,
        cleanTitleFlag: Boolean,
        rawTitle: String,
        channel: String,
        uploader: String,
        uploadDate: String,
        playlist: String = "",
        playlistIndex: String = "",
        videoId: String = "",
        resolution: String = ""
    ): ResolvedOutputPath {
        // Do NOT fabricate today's date when upload_date is absent (e.g. direct links like .../2ynom.mp4)
        val dateStr = formatUploadDate(uploadDate)
        val yearStr = if (dateStr.length >= 4) dateStr.substring(0, 4) else ""
        val effChannel = channel.ifBlank { uploader }
        val effUploader = uploader.ifBlank { channel }
        val directFallback = extractDirectFileName(rawTitle)
        val titleStr = when {
            directFallback.isNotBlank() -> directFallback
            cleanTitleFlag -> cleanTitle(rawTitle, forFileName = true)
            else -> FILE_FORBIDDEN_REGEX.replace(rawTitle.replace(":", " -"), " ")
                .replace(MULTI_SPACE_REGEX, " ")
                .trim(*EDGE_TRIM_CHARS)
                .ifBlank { "video" }
        }

        val tokenValues = mapOf(
            "title" to titleStr,
            "channel" to sanitizeFolderSegment(effChannel),
            "uploader" to sanitizeFolderSegment(effUploader),
            "date" to dateStr,
            "year" to yearStr,
            "playlist" to sanitizeFolderSegment(playlist),
            "index" to playlistIndex.trim(),
            "id" to videoId.replace(FILE_FORBIDDEN_REGEX, "").trim(),
            "res" to resolution.replace(FILE_FORBIDDEN_REGEX, "").trim()
        )

        fun applyTokens(tpl: String): String {
            var out = tpl
            tokenValues.forEach { (k, v) ->
                out = out.replace("{$k}", v)
            }
            return out
        }

        // Subfolder segments
        val subRaw = subfolderTemplate.trim().replace('\\', '/')
        val subParts = if (subRaw.isBlank()) {
            emptyList()
        } else {
            subRaw.split('/')
                .map { seg -> sanitizeFolderSegment(applyTokens(seg)) }
                .filter { it.isNotBlank() }
        }
        val subfolder = subParts.joinToString("/")

        // File base name
        val tplName = filenameTemplate.trim().ifBlank { "{date} - {title}" }
        var baseName = applyTokens(tplName)
        baseName = baseName.replace(":", " -")
        baseName = FILE_FORBIDDEN_REGEX.replace(baseName, " ")
        baseName = MULTI_DASH_REGEX.replace(baseName, " - ")
        baseName = MULTI_SPACE_REGEX.replace(baseName, " ").trim(*EDGE_TRIM_CHARS)
        // Collapse orphaned leading/trailing separators if a token was blank
        baseName = baseName.replace(Regex("""^\s*[-_.,]+\s*"""), "").replace(Regex("""\s*[-_.,]+\s*$"""), "")
        if (baseName.length > 150) {
            baseName = baseName.substring(0, 150).trim(*EDGE_TRIM_CHARS)
        }
        if (baseName.isBlank()) baseName = titleStr.ifBlank { "video" }

        return ResolvedOutputPath(subfolder = subfolder, baseName = baseName)
    }

    fun previewExample(
        rootDirName: String,
        subfolderTemplate: String,
        filenameTemplate: String,
        cleanTitleFlag: Boolean
    ): String {
        val sampleRawTitle = "🔥 Куда исчезли рыцарские ордена? #история #shorts [HD]"
        val res = resolveOutputPath(
            subfolderTemplate = subfolderTemplate,
            filenameTemplate = filenameTemplate,
            cleanTitleFlag = cleanTitleFlag,
            rawTitle = sampleRawTitle,
            channel = "Redroom",
            uploader = "Егор Зырянов",
            uploadDate = "20261228",
            playlist = "Средневековье",
            playlistIndex = "01",
            videoId = "dQw4w9WgXcQ",
            resolution = "1080p"
        )
        val root = rootDirName.trim().trim('/').ifBlank { "Kachaem" }
        val folderPart = if (res.subfolder.isNotBlank()) "$root/${res.subfolder}" else root
        return "Downloads/$folderPart/${res.baseName}.mp4"
    }

    fun combineDownloadSubdir(rootDirName: String, nestedSubfolder: String): String {
        val root = rootDirName.trim().trim('/').ifBlank { "Kachaem" }
        val nested = nestedSubfolder.trim().trim('/').replace('\\', '/')
        return if (nested.isNotBlank()) "$root/$nested" else root
    }
}
