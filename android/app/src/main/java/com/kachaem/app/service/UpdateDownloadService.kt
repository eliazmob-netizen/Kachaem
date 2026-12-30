package com.kachaem.app.service

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import com.kachaem.app.BuildConfig
import com.kachaem.app.MainActivity
import com.kachaem.app.core.AppUpdateInfo
import com.kachaem.app.core.AppUpdater
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL

data class UpdateDownloadState(
    val running: Boolean = false,
    val progress: Int = -1,
    val statusText: String = "",
    val readyFile: File? = null,
    val targetVersion: String = ""
)

object UpdateStateStore {
    private val _state = MutableStateFlow(UpdateDownloadState())
    val state: StateFlow<UpdateDownloadState> = _state.asStateFlow()

    fun update(block: (UpdateDownloadState) -> UpdateDownloadState) {
        _state.value = block(_state.value)
    }

    fun clearReadyFile() {
        _state.value = _state.value.copy(readyFile = null)
    }
}

/**
 * Foreground service that downloads APK updates safely in the background.
 * Survives app minimization, screen lock, and Activity recreation.
 * Supports HTTP Range resume (up to 5 retries) if cellular network flickers.
 */
class UpdateDownloadService : Service() {
    companion object {
        const val CHANNEL_ID = "kachaem_updates"
        const val NOTIF_ID = 1002
        const val ACTION_START = "com.kachaem.app.UPDATE_START"
        const val EXTRA_URL = "apk_url"
        const val EXTRA_VER_NAME = "ver_name"
        const val EXTRA_VER_CODE = "ver_code"
        const val EXTRA_INSTALL_READY = "install_ready_apk"

        fun start(context: Context, info: AppUpdateInfo) {
            val intent = Intent(context, UpdateDownloadService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_URL, info.apkUrl)
                putExtra(EXTRA_VER_NAME, info.versionName)
                putExtra(EXTRA_VER_CODE, info.versionCode)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    @Volatile
    private var activeDownload = false

    override fun onCreate() {
        super.onCreate()
        createChannel()
        acquireLocks()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val url = intent?.getStringExtra(EXTRA_URL).orEmpty()
        val verName = intent?.getStringExtra(EXTRA_VER_NAME).orEmpty().ifBlank { "новая" }

        if (url.isBlank() || activeDownload) {
            if (!activeDownload) stopSelf()
            return START_NOT_STICKY
        }

        activeDownload = true
        startForeground(NOTIF_ID, buildNotification("Загрузка обновления $verName...", 0, false, done = false))
        UpdateStateStore.update {
            UpdateDownloadState(
                running = true,
                progress = 0,
                statusText = "Скачиваю версию $verName (можно свернуть приложение)...",
                readyFile = null,
                targetVersion = verName
            )
        }

        scope.launch {
            val result = downloadWithResume(url, verName)
            activeDownload = false
            result.onSuccess { file ->
                UpdateStateStore.update {
                    it.copy(
                        running = false,
                        progress = -1,
                        statusText = "Версия $verName скачана! Открываю установщик...",
                        readyFile = file
                    )
                }
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.notify(
                    NOTIF_ID,
                    buildNotification("Обновление $verName готово — нажмите для установки", 100, false, done = true, apkPath = file.absolutePath)
                )
                if (AppUpdater.canInstallPackages(this@UpdateDownloadService)) {
                    runCatching { AppUpdater.installApk(this@UpdateDownloadService, file) }
                }
                stopForeground(STOP_FOREGROUND_DETACH)
                stopSelf()
            }.onFailure { err ->
                UpdateStateStore.update {
                    it.copy(
                        running = false,
                        progress = -1,
                        statusText = "Ошибка загрузки: ${err.message ?: "проверьте сеть"}",
                        readyFile = null
                    )
                }
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.notify(
                    NOTIF_ID,
                    buildNotification("Не удалось скачать обновление", 0, false, done = true)
                )
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
        }
        return START_NOT_STICKY
    }

    private fun openFollowRedirects(rawUrl: String, rangeStart: Long): HttpURLConnection {
        var current = rawUrl
        repeat(8) {
            val conn = (URL(current).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                connectTimeout = 20000
                readTimeout = 35000
                setRequestProperty("User-Agent", "Kachaem-Android/${BuildConfig.VERSION_NAME}")
                if (rangeStart > 0L) {
                    setRequestProperty("Range", "bytes=$rangeStart-")
                }
            }
            val code = conn.responseCode
            if (code in listOf(301, 302, 303, 307, 308)) {
                val next = conn.getHeaderField("Location")
                conn.disconnect()
                if (next.isNullOrBlank()) throw IllegalStateException("Пустой redirect ($code)")
                current = URL(URL(current), next).toString()
            } else {
                return conn
            }
        }
        throw IllegalStateException("Слишком много перенаправлений")
    }

    private suspend fun downloadWithResume(apkUrl: String, verName: String): Result<File> {
        val dir = File(cacheDir, "updates").apply { mkdirs() }
        val outFile = File(dir, "kachaem-update.apk")
        val tmpFile = File(dir, "kachaem-update.apk.part")
        if (tmpFile.exists()) tmpFile.delete()

        var expectedTotal = -1L
        var lastError: Exception? = null
        var lastPct = -1

        for (attempt in 1..5) {
            val existing = if (tmpFile.exists()) tmpFile.length() else 0L
            try {
                val conn = openFollowRedirects(apkUrl, existing)
                val code = conn.responseCode
                val isPartial = code == HttpURLConnection.HTTP_PARTIAL
                if (code !in listOf(HttpURLConnection.HTTP_OK, HttpURLConnection.HTTP_PARTIAL)) {
                    conn.disconnect()
                    throw IllegalStateException("HTTP $code")
                }

                val append = isPartial && existing > 0L
                val startOffset = if (append) existing else 0L
                if (!append && tmpFile.exists()) tmpFile.delete()

                val lenHeader = conn.contentLengthLong
                if (expectedTotal <= 0L && lenHeader > 0L) {
                    expectedTotal = if (append) startOffset + lenHeader else lenHeader
                }

                var written = startOffset
                conn.inputStream.use { input ->
                    FileOutputStream(tmpFile, append).use { output ->
                        val buf = ByteArray(32 * 1024)
                        while (true) {
                            val n = input.read(buf)
                            if (n <= 0) break
                            output.write(buf, 0, n)
                            written += n
                            if (expectedTotal > 0L) {
                                val pct = ((written * 100L) / expectedTotal).toInt().coerceIn(0, 100)
                                if (pct != lastPct) {
                                    lastPct = pct
                                    UpdateStateStore.update {
                                        it.copy(
                                            progress = pct,
                                            statusText = "Скачиваю $verName: $pct% (можно свернуть)"
                                        )
                                    }
                                    val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                                    nm.notify(NOTIF_ID, buildNotification("Обновление $verName: $pct%", pct, false, done = false))
                                }
                            }
                        }
                        output.flush()
                    }
                }
                conn.disconnect()

                val finalLen = tmpFile.length()
                if (finalLen < 500_000L) {
                    throw IllegalStateException("Файл обновления слишком маленький ($finalLen байт)")
                }
                if (expectedTotal > 0L && finalLen < expectedTotal) {
                    throw IllegalStateException("Загрузка прервалась (${finalLen * 100 / expectedTotal}%)")
                }

                if (outFile.exists()) outFile.delete()
                if (!tmpFile.renameTo(outFile)) {
                    tmpFile.copyTo(outFile, overwrite = true)
                    tmpFile.delete()
                }
                return Result.success(outFile)
            } catch (e: Exception) {
                lastError = e
                if (attempt < 5) {
                    val resumePct = if (expectedTotal > 0L && tmpFile.exists()) {
                        ((tmpFile.length() * 100L) / expectedTotal).toInt().coerceIn(0, 99)
                    } else 0
                    UpdateStateStore.update {
                        it.copy(
                            progress = resumePct,
                            statusText = "Связь прервалась, докачиваю с $resumePct% (попытка ${attempt + 1}/5)..."
                        )
                    }
                    delay(1500L * attempt)
                }
            }
        }
        return Result.failure(lastError ?: IllegalStateException("Не удалось скачать APK"))
    }

    private fun buildNotification(
        text: String,
        progress: Int,
        indeterminate: Boolean,
        done: Boolean,
        apkPath: String? = null
    ): Notification {
        val tapIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            if (!apkPath.isNullOrBlank()) {
                putExtra(EXTRA_INSTALL_READY, apkPath)
            }
        }
        val pi = PendingIntent.getActivity(
            this,
            2,
            tapIntent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(if (done) android.R.drawable.stat_sys_download_done else android.R.drawable.stat_sys_download)
            .setContentTitle("Качаем — обновление")
            .setContentText(text)
            .setContentIntent(pi)
            .setAutoCancel(done)
            .setOngoing(!done)
            .setOnlyAlertOnce(true)
            .setProgress(if (done) 0 else 100, if (done) 0 else progress, indeterminate)
            .build()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val ch = NotificationChannel(
                CHANNEL_ID,
                "Обновления приложения",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Загрузка обновлений Качаем в фоне"
            }
            nm.createNotificationChannel(ch)
        }
    }

    @Suppress("DEPRECATION")
    private fun acquireLocks() {
        runCatching {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Kachaem::UpdateWake").apply {
                acquire(20 * 60 * 1000L)
            }
        }
        runCatching {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            wifiLock = wm.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "Kachaem::UpdateWifi").apply {
                acquire()
            }
        }
    }

    override fun onDestroy() {
        runCatching { if (wakeLock?.isHeld == true) wakeLock?.release() }
        runCatching { if (wifiLock?.isHeld == true) wifiLock?.release() }
        scope.cancel()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
