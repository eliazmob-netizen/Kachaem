package com.kachaem.app.core

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import com.kachaem.app.BuildConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL

data class AppUpdateInfo(
    val versionCode: Int,
    val versionName: String,
    val apkUrl: String,
    val notes: String = ""
)

/**
 * Simple zero-dependency self-updater using GitHub Releases `update.json`:
 * - Checks releases/latest/download/update.json
 * - Compares remote versionCode against BuildConfig.VERSION_CODE
 * - Downloads APK to cacheDir/updates/kachaem-update.apk with progress
 * - Opens standard Android package installer to update in-place over previous install
 */
object AppUpdater {
    const val DEFAULT_UPDATE_URL =
        "https://github.com/eliazmob-netizen/Kachaem/releases/latest/download/update.json"

    private fun openFollowRedirects(rawUrl: String, timeoutMs: Int = 15000): HttpURLConnection {
        var current = rawUrl
        repeat(6) {
            val conn = (URL(current).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                connectTimeout = timeoutMs
                readTimeout = 30000
                setRequestProperty("User-Agent", "Kachaem-Android/${BuildConfig.VERSION_NAME}")
            }
            val code = conn.responseCode
            if (code in listOf(301, 302, 303, 307, 308)) {
                val next = conn.getHeaderField("Location")
                conn.disconnect()
                if (next.isNullOrBlank()) {
                    throw IllegalStateException("Пустое перенаправление при загрузке обновления ($code)")
                }
                current = URL(URL(current), next).toString()
            } else {
                return conn
            }
        }
        throw IllegalStateException("Слишком много перенаправлений при проверке обновления")
    }

    suspend fun checkForUpdate(manifestUrl: String = DEFAULT_UPDATE_URL): Result<AppUpdateInfo?> =
        withContext(Dispatchers.IO) {
            try {
                val url = manifestUrl.trim().ifBlank { DEFAULT_UPDATE_URL }
                val conn = openFollowRedirects(url, timeoutMs = 10000)
                val code = conn.responseCode
                if (code == 404) {
                    conn.disconnect()
                    return@withContext Result.failure(
                        IllegalStateException("Файл update.json не найден. Убедитесь, что репозиторий GitHub открытый (Public) и сборка завершена.")
                    )
                }
                if (code !in 200..299) {
                    conn.disconnect()
                    return@withContext Result.failure(IllegalStateException("Ошибка сервера обновлений (HTTP $code)"))
                }
                val body = conn.inputStream.bufferedReader().use { it.readText() }
                conn.disconnect()

                val j = JSONObject(body)
                val remoteCode = j.optInt("versionCode", 0)
                val remoteName = j.optString("versionName", "").ifBlank { "$remoteCode" }
                val apkUrl = j.optString("apkUrl", "").trim()
                val notes = j.optString("notes", "").trim()

                if (remoteCode <= 0 || apkUrl.isBlank()) {
                    return@withContext Result.failure(IllegalStateException("Некорректный формат update.json"))
                }
                if (remoteCode > BuildConfig.VERSION_CODE) {
                    Result.success(AppUpdateInfo(remoteCode, remoteName, apkUrl, notes))
                } else {
                    Result.success(null)
                }
            } catch (e: Exception) {
                Result.failure(e)
            }
        }

    suspend fun downloadApk(
        context: Context,
        update: AppUpdateInfo,
        onProgress: (Int) -> Unit
    ): Result<File> = withContext(Dispatchers.IO) {
        try {
            val dir = File(context.cacheDir, "updates").apply { mkdirs() }
            val outFile = File(dir, "kachaem-update.apk")
            val tmpFile = File(dir, "kachaem-update.apk.part")
            if (tmpFile.exists()) tmpFile.delete()

            val conn = openFollowRedirects(update.apkUrl, timeoutMs = 15000)
            val code = conn.responseCode
            if (code !in 200..299) {
                conn.disconnect()
                return@withContext Result.failure(IllegalStateException("Не удалось скачать APK (HTTP $code)"))
            }
            val total = conn.contentLengthLong
            var readTotal = 0L
            var lastPct = -1

            conn.inputStream.use { input ->
                FileOutputStream(tmpFile).use { output ->
                    val buf = ByteArray(32 * 1024)
                    while (true) {
                        val n = input.read(buf)
                        if (n <= 0) break
                        output.write(buf, 0, n)
                        readTotal += n
                        if (total > 0L) {
                            val pct = ((readTotal * 100L) / total).toInt().coerceIn(0, 100)
                            if (pct != lastPct) {
                                lastPct = pct
                                onProgress(pct)
                            }
                        }
                    }
                    output.flush()
                }
            }
            conn.disconnect()

            if (outFile.exists()) outFile.delete()
            if (!tmpFile.renameTo(outFile)) {
                tmpFile.copyTo(outFile, overwrite = true)
                tmpFile.delete()
            }
            onProgress(100)
            Result.success(outFile)
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    fun canInstallPackages(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.packageManager.canRequestPackageInstalls()
        } else {
            true
        }
    }

    fun openInstallPermissionSettings(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${context.packageName}")
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
        }
    }

    fun installApk(context: Context, apkFile: File): Result<Unit> {
        return try {
            val uri = FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                apkFile
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            Result.success(Unit)
        } catch (e: Exception) {
            Result.failure(e)
        }
    }
}
