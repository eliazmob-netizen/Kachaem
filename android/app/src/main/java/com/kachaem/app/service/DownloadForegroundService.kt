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
import com.kachaem.app.MainActivity
import com.kachaem.app.R
import com.kachaem.app.core.MihomoManager
import com.kachaem.app.core.TorrentEngine
import com.kachaem.app.core.VideoDownloader
import com.kachaem.app.data.DownloadTask
import com.kachaem.app.data.SettingsRepository
import com.kachaem.app.data.TaskKind
import com.kachaem.app.data.TaskStatus
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.util.concurrent.ConcurrentHashMap

object QueueStore {
    private val _tasks = MutableStateFlow<List<DownloadTask>>(emptyList())
    val tasks: StateFlow<List<DownloadTask>> = _tasks.asStateFlow()

    private var repo: SettingsRepository? = null

    fun init(context: Context) {
        if (repo == null) {
            repo = SettingsRepository(context.applicationContext)
            _tasks.value = repo!!.loadQueue()
        }
    }

    fun addTask(task: DownloadTask) {
        _tasks.value = listOf(task) + _tasks.value
        persist()
    }

    fun updateTask(id: String, transform: (DownloadTask) -> DownloadTask) {
        _tasks.value = _tasks.value.map { if (it.id == id) transform(it) else it }
        persist()
    }

    fun removeTask(id: String) {
        _tasks.value = _tasks.value.filterNot { it.id == id }
        persist()
    }

    fun startAllStaged() {
        _tasks.value = _tasks.value.map {
            if (it.status == TaskStatus.STAGED) it.copy(status = TaskStatus.PENDING, stageText = "В очереди") else it
        }
        persist()
    }

    fun retryTask(id: String) {
        _tasks.value = _tasks.value.map {
            if (it.id == id) {
                it.copy(
                    status = TaskStatus.PENDING,
                    progress = 0,
                    speedText = "",
                    stageText = "В очереди",
                    errorText = ""
                )
            } else it
        }
        persist()
    }

    private fun persist() {
        repo?.saveQueue(_tasks.value)
    }
}

class DownloadForegroundService : Service() {
    companion object {
        const val CHANNEL_ID = "kachaem_downloads"
        const val DONE_CHANNEL_ID = "kachaem_done"
        const val NOTIF_ID = 1001
        const val ACTION_START_QUEUE = "com.kachaem.app.START_QUEUE"
        const val ACTION_PAUSE_ALL = "com.kachaem.app.PAUSE_ALL"
        const val ACTION_CANCEL_TASK = "com.kachaem.app.CANCEL_TASK"
        const val EXTRA_TASK_ID = "task_id"

        fun triggerQueue(context: Context) {
            val intent = Intent(context, DownloadForegroundService::class.java).apply {
                action = ACTION_START_QUEUE
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val scheduleMutex = Mutex()
    private val runningIds = ConcurrentHashMap.newKeySet<String>()
    private val pausedIds = ConcurrentHashMap.newKeySet<String>()
    private val cancelledIds = ConcurrentHashMap.newKeySet<String>()

    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private lateinit var repo: SettingsRepository

    override fun onCreate() {
        super.onCreate()
        repo = SettingsRepository(this)
        QueueStore.init(this)
        createChannel()
        acquireLocks()
        VideoDownloader.ensureInit(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForeground(NOTIF_ID, buildNotification("Качаем работает в фоне", 0, true))
        when (intent?.action) {
            ACTION_PAUSE_ALL -> {
                for (id in runningIds) {
                    if (pausedIds.contains(id)) pausedIds.remove(id) else pausedIds.add(id)
                }
                updateNotification()
            }
            ACTION_CANCEL_TASK -> {
                val id = intent.getStringExtra(EXTRA_TASK_ID)
                if (id != null) {
                    cancelledIds.add(id)
                    VideoDownloader.cancel(id)
                    TorrentEngine.cancel(id)
                    QueueStore.updateTask(id) { it.copy(status = TaskStatus.CANCELLED, stageText = "Отменено") }
                }
            }
            else -> schedulePending()
        }
        return START_STICKY
    }

    private fun schedulePending() {
        scope.launch {
            scheduleMutex.withLock {
                val settings = repo.loadSettings()
                val maxParallel = settings.maxParallel.coerceIn(1, 6)
                val pending = QueueStore.tasks.value.filter { it.status == TaskStatus.PENDING && !runningIds.contains(it.id) }
                if (pending.isNotEmpty()) {
                    val hasPendingVideo = pending.any { it.kind == TaskKind.VIDEO }
                    if (hasPendingVideo && settings.proxyMode == "mihomo_sub") {
                        val ok = MihomoManager.ensureRunningForQueue(this@DownloadForegroundService, settings)
                        if (!ok) {
                            val mErr = MihomoManager.state.value.lastError.ifBlank {
                                MihomoManager.state.value.statusText.ifBlank { "Mihomo не запустился" }
                            }
                            pending.filter { it.kind == TaskKind.VIDEO }.forEach { vt ->
                                QueueStore.updateTask(vt.id) {
                                    it.copy(
                                        status = TaskStatus.ERROR,
                                        speedText = "",
                                        stageText = "Ошибка Mihomo",
                                        errorText = "Mihomo не запустился: $mErr\nОткройте «Проверка» → «Запустить диагностику и автолечение»."
                                    )
                                }
                            }
                            val remainingTorrents = pending.filter { it.kind == TaskKind.TORRENT }
                            val tSlots = (maxParallel - runningIds.size).coerceAtLeast(0)
                            remainingTorrents.take(tSlots).forEach { launchTask(it) }
                            checkIdleStop()
                            return@withLock
                        }
                    } else if (settings.proxyMode == "local") {
                        MihomoManager.ensureRunningForQueue(this@DownloadForegroundService, settings)
                    }
                }
                val slots = (maxParallel - runningIds.size).coerceAtLeast(0)
                pending.take(slots).forEach { task ->
                    launchTask(task)
                }
                checkIdleStop()
            }
        }
    }

    private fun launchTask(task: DownloadTask) {
        runningIds.add(task.id)
        cancelledIds.remove(task.id)
        QueueStore.updateTask(task.id) { it.copy(status = TaskStatus.RUNNING, stageText = "Запуск...") }
        updateNotification()

        scope.launch {
            val settings = repo.loadSettings()
            val profile = repo.getAllProfiles(settings).firstOrNull { it.id == task.profileId }
                ?: repo.getActiveProfile(settings)
            val saveDir = repo.getDownloadDir(settings)

            val result = if (task.kind == TaskKind.TORRENT) {
                TorrentEngine.download(
                    taskId = task.id,
                    source = task.source,
                    saveDir = saveDir,
                    selectedFileIndices = task.selectedTorrentFiles,
                    isPaused = { pausedIds.contains(task.id) },
                    isCancelled = { cancelledIds.contains(task.id) },
                    onProgress = { pct, spd, peers, stage ->
                        QueueStore.updateTask(task.id) {
                            it.copy(
                                status = if (pausedIds.contains(task.id)) TaskStatus.PAUSED else TaskStatus.RUNNING,
                                progress = pct,
                                speedText = spd,
                                peers = peers,
                                stageText = stage
                            )
                        }
                        updateNotification()
                    }
                )
            } else {
                VideoDownloader.download(
                    context = this@DownloadForegroundService,
                    task = task,
                    profile = profile,
                    settings = settings,
                    onProgress = { pct, spd, stage ->
                        QueueStore.updateTask(task.id) {
                            it.copy(
                                status = TaskStatus.RUNNING,
                                progress = pct,
                                speedText = spd,
                                stageText = stage
                            )
                        }
                        updateNotification()
                    },
                    onClientLearned = { learned ->
                        val latest = repo.loadSettings()
                        if (latest.preferredClient != learned) {
                            repo.saveSettings(latest.copy(preferredClient = learned))
                        }
                    },
                    onMetadata = { mTitle, mThumb, mChannel, mUploader, mDate, mVidId, mPl, mMediaInfo, mConvertInfo ->
                        QueueStore.updateTask(task.id) {
                            it.copy(
                                title = mTitle.ifBlank { it.title },
                                thumbnailUrl = mThumb.ifBlank { it.thumbnailUrl },
                                channel = mChannel.ifBlank { it.channel },
                                uploader = mUploader.ifBlank { it.uploader },
                                uploadDate = mDate.ifBlank { it.uploadDate },
                                videoId = mVidId.ifBlank { it.videoId },
                                playlistTitle = mPl.ifBlank { it.playlistTitle },
                                mediaInfo = mMediaInfo.ifBlank { it.mediaInfo },
                                convertInfo = mConvertInfo.ifBlank { it.convertInfo }
                            )
                        }
                    }
                )
            }

            runningIds.remove(task.id)
            pausedIds.remove(task.id)

            if (cancelledIds.remove(task.id)) {
                QueueStore.updateTask(task.id) { it.copy(status = TaskStatus.CANCELLED, stageText = "Отменено") }
            } else if (result.isSuccess) {
                val outPath = result.getOrNull().orEmpty().ifBlank { "Downloads/${settings.outDirName.ifBlank { "Kachaem" }}" }
                QueueStore.updateTask(task.id) {
                    it.copy(
                        status = TaskStatus.DONE,
                        progress = 100,
                        speedText = "",
                        savedPath = outPath,
                        stageText = "Сохранено"
                    )
                }
                val latest = QueueStore.tasks.value.firstOrNull { it.id == task.id } ?: task
                notifyTaskFinished(
                    taskId = task.id,
                    title = "Загрузка завершена",
                    body = buildString {
                        append(latest.title)
                        if (latest.mediaInfo.isNotBlank()) append("\n${latest.mediaInfo}")
                    },
                    isError = false
                )
            } else {
                val msg = result.exceptionOrNull()?.message ?: "Неизвестная ошибка"
                QueueStore.updateTask(task.id) {
                    it.copy(status = TaskStatus.ERROR, speedText = "", stageText = "Ошибка", errorText = msg)
                }
                val latest = QueueStore.tasks.value.firstOrNull { it.id == task.id } ?: task
                notifyTaskFinished(
                    taskId = task.id,
                    title = "Ошибка загрузки",
                    body = "${latest.title}\n${VideoDownloader.friendlyError(msg)}",
                    isError = true
                )
            }

            schedulePending()
        }
    }

    private fun checkIdleStop() {
        val hasPending = QueueStore.tasks.value.any { it.status == TaskStatus.PENDING }
        if (runningIds.isEmpty() && !hasPending) {
            MihomoManager.stopAfterQueueIfAuto()
            updateNotification(finished = true)
            stopForeground(STOP_FOREGROUND_DETACH)
            stopSelf()
        } else {
            updateNotification()
        }
    }

    private fun notifyTaskFinished(taskId: String, title: String, body: String, isError: Boolean) {
        runCatching {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val openIntent = PendingIntent.getActivity(
                this,
                taskId.hashCode(),
                Intent(this, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                },
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            val icon = if (isError) android.R.drawable.stat_notify_error else android.R.drawable.stat_sys_download_done
            val notif = NotificationCompat.Builder(this, DONE_CHANNEL_ID)
                .setSmallIcon(icon)
                .setContentTitle(title)
                .setContentText(body.lineSequence().firstOrNull().orEmpty())
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setContentIntent(openIntent)
                .setAutoCancel(true)
                .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                .build()
            val nid = 2000 + (kotlin.math.abs(taskId.hashCode()) % 50000)
            nm.notify(nid, notif)
        }
    }

    private fun updateNotification(finished: Boolean = false) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val active = QueueStore.tasks.value.filter { it.status == TaskStatus.RUNNING || it.status == TaskStatus.PAUSED }
        if (finished || active.isEmpty()) {
            nm.notify(NOTIF_ID, buildNotification("Все загрузки завершены", 100, false))
            return
        }
        val avg = active.map { it.progress }.average().toInt().coerceIn(0, 100)
        val first = active.first()
        val mState = MihomoManager.state.value
        val nodeLine = when {
            mState.bypassedForVpn -> "Системный VPN активен → Mihomo пропущен"
            mState.running && mState.nodeCount > 0 -> {
                val spdPart = if (mState.activeMBs > 0.0) " · ${String.format("%.1f", mState.activeMBs)} МБ/с" else ""
                val scanPart = if (mState.bgSearchActive) " · скан ${mState.checkedCount}/${mState.nodeCount} (р.${mState.roundNumber})" else ""
                "Mihomo: ${mState.activeNode.take(20)}$spdPart$scanPart"
            }
            else -> ""
        }
        val text = if (active.size == 1) {
            buildString {
                append("${first.title.take(40)} · $avg%")
                if (first.speedText.isNotBlank()) append(" · ${first.speedText}")
                if (first.stageText.isNotBlank()) append(" · ${first.stageText}")
            }.trim()
        } else {
            "Активно задач: ${active.size} · средний прогресс $avg%"
        }
        nm.notify(NOTIF_ID, buildNotification(text, avg, false, subText = nodeLine))
    }

    private fun buildNotification(text: String, progress: Int, indeterminate: Boolean, subText: String = ""): Notification {
        val openIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val pauseIntent = PendingIntent.getService(
            this,
            1,
            Intent(this, DownloadForegroundService::class.java).apply { action = ACTION_PAUSE_ALL },
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val isDone = text.startsWith("Все загрузки")
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(if (isDone) android.R.drawable.stat_sys_download_done else android.R.drawable.stat_sys_download)
            .setContentTitle(if (isDone) "Качаем" else "Качаем · $progress%")
            .setContentText(text)
            .setContentIntent(openIntent)
            .setOngoing(!isDone)
            .setOnlyAlertOnce(true)
            .setProgress(100, progress, indeterminate)
        if (subText.isNotBlank()) {
            builder.setSubText(subText)
            builder.setStyle(NotificationCompat.BigTextStyle().bigText("$text\n$subText"))
        }
        if (!isDone) {
            builder.addAction(android.R.drawable.ic_media_pause, "Пауза / Продолж.", pauseIntent)
        }
        return builder.build()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val ch = NotificationChannel(
                CHANNEL_ID,
                getString(R.string.notif_channel_name),
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = getString(R.string.notif_channel_desc)
            }
            val doneCh = NotificationChannel(
                DONE_CHANNEL_ID,
                "Завершение и ошибки загрузок",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Уведомления о завершённых файлах и ошибках скачивания"
            }
            nm.createNotificationChannel(ch)
            nm.createNotificationChannel(doneCh)
        }
    }

    @Suppress("DEPRECATION")
    private fun acquireLocks() {
        runCatching {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Kachaem::DownloadWake").apply {
                acquire(6 * 60 * 60 * 1000L)
            }
        }
        runCatching {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            wifiLock = wm.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "Kachaem::DownloadWifi").apply {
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
