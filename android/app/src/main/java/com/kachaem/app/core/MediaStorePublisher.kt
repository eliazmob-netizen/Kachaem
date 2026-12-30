package com.kachaem.app.core

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import java.io.File

/**
 * Publishes finished downloads cleanly into the public Downloads/<subfolder> directory
 * via MediaStore (Android 10+) so files are always visible in Files & Gallery apps,
 * and falls back gracefully on Android 8–9 with MediaScannerConnection.
 */
object MediaStorePublisher {
    fun getDisplayPath(subfolder: String): String {
        val clean = subfolder.trim().trim('/').ifBlank { "Kachaem" }
        return "Загрузки/$clean (Downloads/$clean)"
    }

    fun getStagingDir(context: Context): File {
        return File(context.cacheDir, "dl_stage").apply { mkdirs() }
    }

    fun publishToDownloads(context: Context, file: File, subfolder: String): String {
        val cleanSub = subfolder.trim().trim('/').ifBlank { "Kachaem" }
        val mime = guessMime(file.name)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val savedUri = runCatching {
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
                    put(MediaStore.MediaColumns.MIME_TYPE, mime)
                    put(MediaStore.MediaColumns.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/$cleanSub")
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
                val resolver = context.contentResolver
                val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                    ?: return@runCatching null
                resolver.openOutputStream(uri)?.use { out ->
                    file.inputStream().use { inp -> inp.copyTo(out) }
                } ?: run {
                    resolver.delete(uri, null, null)
                    return@runCatching null
                }
                val doneVals = ContentValues().apply {
                    put(MediaStore.MediaColumns.IS_PENDING, 0)
                }
                resolver.update(uri, doneVals, null, null)
                uri
            }.getOrNull()

            if (savedUri != null) {
                runCatching { file.delete() }
                return "Downloads/$cleanSub/${file.name}"
            }
        }

        // Legacy Android 8–9 or fallback
        val pubBase = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        val pubDir = File(pubBase, cleanSub).apply { mkdirs() }
        if (pubDir.exists() && pubDir.canWrite()) {
            val dest = File(pubDir, file.name)
            runCatching {
                if (file.canonicalPath != dest.canonicalPath) {
                    file.copyTo(dest, overwrite = true)
                    file.delete()
                }
                MediaScannerConnection.scanFile(
                    context,
                    arrayOf(dest.absolutePath),
                    arrayOf(mime),
                    null
                )
                return "Downloads/$cleanSub/${dest.name}"
            }
        }

        MediaScannerConnection.scanFile(
            context,
            arrayOf(file.absolutePath),
            arrayOf(mime),
            null
        )
        return file.absolutePath
    }

    fun openDownloadsFolder(context: Context) {
        val intents = listOf(
            Intent(android.app.DownloadManager.ACTION_VIEW_DOWNLOADS),
            Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(
                    Uri.parse("content://com.android.externalstorage.documents/document/primary%3ADownload"),
                    "vnd.android.document/directory"
                )
            }
        )
        for (i in intents) {
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            val ok = runCatching { context.startActivity(i); true }.getOrDefault(false)
            if (ok) return
        }
    }

    fun openFile(context: Context, pathHint: String) {
        val cleanHint = pathHint.trim()
        if (cleanHint.isEmpty()) {
            openDownloadsFolder(context)
            return
        }

        // Try MediaStore lookup for "Downloads/<subDir>/<fileName>" on Android 10+
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && (cleanHint.startsWith("Downloads/") || cleanHint.startsWith("Download/"))) {
            val subAndFile = cleanHint.removePrefix("Downloads/").removePrefix("Download/")
            val fileName = subAndFile.substringAfterLast('/')
            val subDir = if (subAndFile.contains('/')) subAndFile.substringBeforeLast('/') else ""
            val relDir = if (subDir.isNotBlank()) "${Environment.DIRECTORY_DOWNLOADS}/$subDir/" else "${Environment.DIRECTORY_DOWNLOADS}/"
            runCatching {
                val projection = arrayOf(MediaStore.MediaColumns._ID)
                val selection = "${MediaStore.MediaColumns.DISPLAY_NAME} = ? AND ${MediaStore.MediaColumns.RELATIVE_PATH} = ?"
                context.contentResolver.query(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    projection,
                    selection,
                    arrayOf(fileName, relDir),
                    null
                )?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val id = cursor.getLong(0)
                        val uri = Uri.withAppendedPath(MediaStore.Downloads.EXTERNAL_CONTENT_URI, id.toString())
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, guessMime(fileName))
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        context.startActivity(intent)
                        return
                    }
                }
            }
        }

        val candidatePaths = buildList {
            add(cleanHint)
            if (cleanHint.startsWith("Downloads/")) {
                val pub = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                add(File(pub, cleanHint.removePrefix("Downloads/")).absolutePath)
            }
        }
        for (p in candidatePaths) {
            val f = File(p)
            if (f.exists() && f.isFile) {
                runCatching {
                    val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", f)
                    val i = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, guessMime(f.name))
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    context.startActivity(i)
                    return
                }
            }
        }
        openDownloadsFolder(context)
    }

    private fun guessMime(name: String): String {
        val ext = name.substringAfterLast('.', "").lowercase()
        return when (ext) {
            "mp4" -> "video/mp4"
            "mkv" -> "video/x-matroska"
            "webm" -> "video/webm"
            "mp3" -> "audio/mpeg"
            "m4a" -> "audio/mp4"
            "opus" -> "audio/opus"
            "ogg" -> "audio/ogg"
            else -> "application/octet-stream"
        }
    }
}
