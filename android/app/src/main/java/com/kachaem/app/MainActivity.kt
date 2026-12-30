package com.kachaem.app

import android.Manifest
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.lifecycle.lifecycleScope
import com.kachaem.app.core.AppUpdateInfo
import com.kachaem.app.core.AppUpdater
import com.kachaem.app.core.DoctorReport
import com.kachaem.app.core.HardwareInspector
import com.kachaem.app.core.MediaStorePublisher
import com.kachaem.app.core.MihomoManager
import com.kachaem.app.core.SelfCheckManager
import com.kachaem.app.core.SmartDoctor
import com.kachaem.app.core.TorrentEngine
import com.kachaem.app.core.VideoDownloader
import com.kachaem.app.data.AppSettings
import com.kachaem.app.data.DownloadTask
import com.kachaem.app.data.ProfileItem
import com.kachaem.app.data.SettingsRepository
import com.kachaem.app.data.TaskKind
import com.kachaem.app.data.TaskStatus
import com.kachaem.app.data.VideoMode
import com.kachaem.app.service.DownloadForegroundService
import com.kachaem.app.service.QueueStore
import com.kachaem.app.service.UpdateDownloadService
import com.kachaem.app.service.UpdateStateStore
import com.kachaem.app.ui.IncomingPayload
import com.kachaem.app.ui.KachaemTheme
import com.kachaem.app.ui.MainScreen
import com.kachaem.app.ui.ShareSheetDialog
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.UUID

class MainActivity : ComponentActivity() {
    private lateinit var repo: SettingsRepository
    private val pendingShare = mutableStateOf<IncomingPayload?>(null)
    private var pendingApkFile: File? = null

    private val notifPermLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { /* re-check happens in UI */ }

    override fun onResume() {
        super.onResume()
        val apk = pendingApkFile ?: UpdateStateStore.state.value.readyFile
        if (apk != null && apk.exists() && AppUpdater.canInstallPackages(this)) {
            pendingApkFile = null
            UpdateStateStore.clearReadyFile()
            AppUpdater.installApk(this, apk)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.light(Color.WHITE, Color.WHITE),
            navigationBarStyle = SystemBarStyle.light(Color.WHITE, Color.WHITE)
        )
        super.onCreate(savedInstanceState)
        repo = SettingsRepository(this)
        QueueStore.init(this)
        VideoDownloader.ensureInit(this)

        handleIncomingIntent(intent)

        setContent {
            KachaemTheme {
                var settings by remember { mutableStateOf(repo.loadSettings()) }
                val profiles = remember(settings) { repo.getAllProfiles(settings) }
                val tasks by QueueStore.tasks.collectAsState()
                val mihomoState by MihomoManager.state.collectAsState()
                var hwInfo by remember { mutableStateOf(HardwareInspector.inspect(this)) }
                var checks by remember {
                    mutableStateOf(
                        SelfCheckManager.runChecks(
                            this,
                            settings,
                            hwInfo,
                            VideoDownloader.isReady,
                            TorrentEngine.isReady,
                            mihomoState.running,
                            proxyReachable = false
                        )
                    )
                }
                var engineUpdateStatus by remember { mutableStateOf("") }
                var isUpdatingEngine by remember { mutableStateOf(false) }
                var ytDlpVersion by remember { mutableStateOf(VideoDownloader.getVersion(this)) }
                var systemVpnActive by remember { mutableStateOf(MihomoManager.isSystemVpnActive(this)) }
                var doctorReport by remember { mutableStateOf<DoctorReport?>(null) }
                var doctorRunning by remember { mutableStateOf(false) }
                var doctorProgress by remember { mutableStateOf("") }

                // Background-safe app self-updater state (survives minimization & rotation)
                var availableAppUpdate by remember { mutableStateOf<AppUpdateInfo?>(null) }
                var appUpdateStatus by remember { mutableStateOf("") }
                val bgUpdateState by UpdateStateStore.state.collectAsState()
                var isCheckingAppUpdate by remember { mutableStateOf(false) }

                LaunchedEffect(bgUpdateState.readyFile) {
                    val file = bgUpdateState.readyFile
                    if (file != null && file.exists() && !AppUpdater.canInstallPackages(this@MainActivity)) {
                        pendingApkFile = file
                        appUpdateStatus = "Разрешите установку из «Качаем» — установка запустится сама."
                        AppUpdater.openInstallPermissionSettings(this@MainActivity)
                    }
                }

                val effectiveUpdateProgress = if (bgUpdateState.running) bgUpdateState.progress else -1
                val effectiveUpdateStatus = if (bgUpdateState.statusText.isNotBlank()) bgUpdateState.statusText else appUpdateStatus

                fun checkAppUpdate(silent: Boolean) {
                    if (isCheckingAppUpdate) return
                    isCheckingAppUpdate = true
                    if (!silent) appUpdateStatus = "Проверяю новую версию..."
                    lifecycleScope.launch {
                        val res = AppUpdater.checkForUpdate(settings.updateUrl)
                        isCheckingAppUpdate = false
                        res.onSuccess { info ->
                            availableAppUpdate = info
                            appUpdateStatus = when {
                                info != null -> "Доступна версия ${info.versionName} (код ${info.versionCode})"
                                !silent -> "Установлена последняя версия (${BuildConfig.VERSION_NAME})"
                                else -> ""
                            }
                        }.onFailure { err ->
                            if (!silent) {
                                appUpdateStatus = err.message ?: "Не удалось проверить обновление"
                            }
                        }
                    }
                }

                fun downloadAndInstallAppUpdate() {
                    val info = availableAppUpdate ?: return
                    if (bgUpdateState.running) return
                    UpdateDownloadService.start(this@MainActivity, info)
                }

                fun refreshDiagnostics(s: AppSettings = settings) {
                    lifecycleScope.launch {
                        val reachable = withContext(Dispatchers.IO) {
                            MihomoManager.checkLocalProxyReachable(s)
                        }
                        hwInfo = HardwareInspector.inspect(this@MainActivity)
                        systemVpnActive = MihomoManager.isSystemVpnActive(this@MainActivity)
                        checks = SelfCheckManager.runChecks(
                            this@MainActivity,
                            s,
                            hwInfo,
                            VideoDownloader.isReady,
                            TorrentEngine.isReady,
                            MihomoManager.state.value.running,
                            proxyReachable = reachable
                        )
                    }
                }

                LaunchedEffect(Unit) {
                    refreshDiagnostics(settings)
                    checkAppUpdate(silent = true)
                }

                fun disableProxy() {
                    val next = settings.copy(proxyMode = "", proxyUrl = "")
                    settings = next
                    repo.saveSettings(next)
                    lifecycleScope.launch(Dispatchers.IO) {
                        MihomoManager.ensureRunningForQueue(this@MainActivity, next)
                    }
                    refreshDiagnostics(next)
                }

                fun runSmartDoctor() {
                    if (doctorRunning) return
                    doctorRunning = true
                    doctorProgress = "Запуск агента автодиагностики..."
                    lifecycleScope.launch {
                        try {
                            val report = SmartDoctor.runFullDiagnosis(
                                context = this@MainActivity,
                                settings = settings,
                                tasks = tasks,
                                autoUpdateEngine = true,
                                onProgress = { msg ->
                                    runOnUiThread { doctorProgress = msg }
                                }
                            )
                            doctorReport = report
                            settings = repo.loadSettings()
                            ytDlpVersion = VideoDownloader.getVersion(this@MainActivity)
                            refreshDiagnostics(settings)
                        } catch (e: Exception) {
                            doctorProgress = "Ошибка диагностики: ${e.message ?: "неизвестно"}"
                        } finally {
                            doctorRunning = false
                        }
                    }
                }

                MainScreen(
                    settings = settings,
                    profiles = profiles,
                    tasks = tasks,
                    hwInfo = hwInfo,
                    checks = checks,
                    mihomoState = mihomoState,
                    systemVpnActive = systemVpnActive,
                    engineUpdateStatus = engineUpdateStatus,
                    isUpdatingEngine = isUpdatingEngine,
                    ytDlpVersion = ytDlpVersion,
                    doctorReport = doctorReport,
                    doctorRunning = doctorRunning,
                    doctorProgress = doctorProgress,
                    onRunDoctor = { runSmartDoctor() },
                    availableAppUpdate = availableAppUpdate,
                    appUpdateStatus = effectiveUpdateStatus,
                    appUpdateProgress = effectiveUpdateProgress,
                    isCheckingAppUpdate = isCheckingAppUpdate,
                    onCheckAppUpdate = { checkAppUpdate(silent = false) },
                    onInstallAppUpdate = { downloadAndInstallAppUpdate() },
                    onReadMihomoLog = { MihomoManager.readLogTail(this) },
                    onAddLink = { link -> inspectIncoming(link, settings) },
                    onStartStaged = {
                        QueueStore.startAllStaged()
                        DownloadForegroundService.triggerQueue(this)
                    },
                    onRetryTask = { id ->
                        QueueStore.retryTask(id)
                        DownloadForegroundService.triggerQueue(this)
                    },
                    onSwitchServerAndRetry = { id ->
                        lifecycleScope.launch {
                            if (settings.proxyMode == "mihomo_sub") {
                                withContext(Dispatchers.IO) {
                                    MihomoManager.switchToNextNode("повтор с новым сервером")
                                }
                            }
                            QueueStore.retryTask(id)
                            DownloadForegroundService.triggerQueue(this@MainActivity)
                        }
                    },
                    onRemoveTask = { id ->
                        VideoDownloader.cancel(id)
                        TorrentEngine.cancel(id)
                        QueueStore.removeTask(id)
                    },
                    onOpenFile = { path -> MediaStorePublisher.openFile(this, path) },
                    onOpenDownloadsFolder = { MediaStorePublisher.openDownloadsFolder(this) },
                    onDisableProxy = { disableProxy() },
                    onSelectProfile = { id ->
                        val next = settings.copy(activeProfile = id)
                        settings = next
                        repo.saveSettings(next)
                    },
                    onSaveProfile = { saved: ProfileItem ->
                        val existingIdx = settings.customProfiles.indexOfFirst { it.id == saved.id }
                        val nextList = if (existingIdx >= 0) {
                            settings.customProfiles.toMutableList().apply { set(existingIdx, saved) }
                        } else {
                            settings.customProfiles + saved
                        }
                        val next = settings.copy(customProfiles = nextList, activeProfile = saved.id)
                        settings = next
                        repo.saveSettings(next)
                    },
                    onDeleteProfile = { id ->
                        val nextList = settings.customProfiles.filterNot { it.id == id }
                        val nextActive = if (settings.activeProfile == id) "yt_phone" else settings.activeProfile
                        val next = settings.copy(customProfiles = nextList, activeProfile = nextActive)
                        settings = next
                        repo.saveSettings(next)
                    },
                    onUpdateSettings = { next ->
                        val safe = if (next.proxyMode == "mihomo_sub") next.copy(cookieMode = "none") else next
                        settings = safe
                        repo.saveSettings(safe)
                        refreshDiagnostics(safe)
                    },
                    onToggleMihomo = {
                        lifecycleScope.launch {
                            withContext(Dispatchers.IO) {
                                MihomoManager.toggleManual(this@MainActivity, settings)
                            }
                            refreshDiagnostics()
                        }
                    },
                    onFindFastestNode = {
                        lifecycleScope.launch {
                            withContext(Dispatchers.IO) {
                                if (!MihomoManager.state.value.running) {
                                    MihomoManager.toggleManual(this@MainActivity, settings)
                                } else {
                                    MihomoManager.selectFastestWorkingNode(limitToTest = 10)
                                }
                            }
                            refreshDiagnostics()
                        }
                    },
                    onSwitchMihomoNode = {
                        lifecycleScope.launch {
                            withContext(Dispatchers.IO) {
                                MihomoManager.switchToNextNode("вручную")
                            }
                            refreshDiagnostics()
                        }
                    },
                    onApplyHwTune = {
                        val tuned = settings.copy(
                            maxParallel = hwInfo.recParallel,
                            fragments = hwInfo.recFragments
                        )
                        settings = tuned
                        repo.saveSettings(tuned)
                        refreshDiagnostics(tuned)
                    },
                    onRunSelfCheck = {
                        VideoDownloader.ensureInit(this)
                        TorrentEngine.ensureStarted()
                        refreshDiagnostics()
                    },
                    onUpdateEngine = {
                        if (!isUpdatingEngine) {
                            isUpdatingEngine = true
                            engineUpdateStatus = "Проверяю обновление yt-dlp..."
                            lifecycleScope.launch {
                                val res = VideoDownloader.updateEngine(this@MainActivity)
                                engineUpdateStatus = res.getOrElse { "Ошибка обновления: ${it.message ?: "неизвестно"}" }
                                ytDlpVersion = VideoDownloader.getVersion(this@MainActivity)
                                isUpdatingEngine = false
                                refreshDiagnostics()
                            }
                        }
                    },
                    onFixCheck = { action ->
                        when (action) {
                            "notif" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                notifPermLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                            }
                            "battery" -> runCatching {
                                val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                                    data = Uri.parse("package:$packageName")
                                }
                                startActivity(intent)
                            }
                            "storage" -> runCatching {
                                startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                    data = Uri.parse("package:$packageName")
                                })
                            }
                            "mihomo_cookies" -> {
                                val fixed = settings.copy(cookieMode = "none")
                                settings = fixed
                                repo.saveSettings(fixed)
                            }
                            "proxy_off" -> disableProxy()
                            else -> {
                                VideoDownloader.ensureInit(this)
                                TorrentEngine.ensureStarted()
                            }
                        }
                        refreshDiagnostics()
                    }
                )

                pendingShare.value?.let { payload ->
                    ShareSheetDialog(
                        payload = payload,
                        profiles = profiles,
                        initialProfileId = settings.activeProfile,
                        showSwitchServer = settings.proxyMode == "mihomo_sub" && payload.kind == TaskKind.VIDEO,
                        onRetry = {
                            inspectIncoming(payload.source, settings, switchServerFirst = false)
                        },
                        onSwitchServerAndRetry = {
                            inspectIncoming(payload.source, settings, switchServerFirst = true)
                        },
                        onDismiss = { pendingShare.value = null },
                        onConfirm = { profId, container, videoMode, audioCodec, audioBitrate, fmtId, selTorrentFiles, startNow ->
                            val task = DownloadTask(
                                id = UUID.randomUUID().toString(),
                                kind = payload.kind,
                                source = payload.source,
                                title = payload.title,
                                thumbnailUrl = payload.thumbnailUrl,
                                channel = payload.channel,
                                uploader = payload.uploader,
                                uploadDate = payload.uploadDate,
                                videoId = payload.videoId,
                                playlistTitle = payload.playlistTitle,
                                profileId = profId,
                                container = container,
                                videoMode = videoMode,
                                audioCodec = audioCodec,
                                audioBitrate = audioBitrate,
                                selectedFormatId = fmtId,
                                selectedTorrentFiles = selTorrentFiles,
                                status = if (startNow) TaskStatus.PENDING else TaskStatus.STAGED,
                                stageText = if (startNow) "В очереди" else "Подготовка"
                            )
                            QueueStore.addTask(task)
                            pendingShare.value = null
                            if (startNow) {
                                DownloadForegroundService.triggerQueue(this)
                            }
                        }
                    )
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleIncomingIntent(intent)
    }

    private fun handleIncomingIntent(intent: Intent?) {
        if (intent == null) return
        val readyApkPath = intent.getStringExtra(UpdateDownloadService.EXTRA_INSTALL_READY)
        if (!readyApkPath.isNullOrBlank()) {
            val f = File(readyApkPath)
            if (f.exists()) {
                if (AppUpdater.canInstallPackages(this)) {
                    UpdateStateStore.clearReadyFile()
                    AppUpdater.installApk(this, f)
                } else {
                    pendingApkFile = f
                    AppUpdater.openInstallPermissionSettings(this)
                }
            }
            return
        }
        val action = intent.action ?: return
        val settings = repo.loadSettings()

        if (action == Intent.ACTION_SEND) {
            val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT)
            if (!sharedText.isNullOrBlank()) {
                val url = Regex("(magnet:\\?[^\\s]+|https?://[^\\s]+)").find(sharedText)?.value ?: sharedText.trim()
                inspectIncoming(url, settings)
                return
            }
            @Suppress("DEPRECATION")
            val streamUri: Uri? = intent.getParcelableExtra(Intent.EXTRA_STREAM)
            if (streamUri != null) {
                copyTorrentUriAndInspect(streamUri)
            }
        } else if (action == Intent.ACTION_VIEW) {
            val uri = intent.data ?: return
            val s = uri.toString()
            if (s.startsWith("magnet:", ignoreCase = true)) {
                inspectIncoming(s, settings)
            } else if (uri.scheme == "content" || uri.scheme == "file" || s.endsWith(".torrent", true)) {
                copyTorrentUriAndInspect(uri)
            } else {
                inspectIncoming(s, settings)
            }
        }
    }

    private fun copyTorrentUriAndInspect(uri: Uri) {
        val tempFile = File(cacheDir, "incoming_${System.currentTimeMillis()}.torrent")
        runCatching {
            contentResolver.openInputStream(uri)?.use { input ->
                tempFile.outputStream().use { output -> input.copyTo(output) }
            }
        }
        pendingShare.value = IncomingPayload(
            source = tempFile.absolutePath,
            kind = TaskKind.TORRENT,
            loading = true,
            title = "Анализ .torrent файла..."
        )
        lifecycleScope.launch {
            val (name, files) = TorrentEngine.inspectSource(tempFile.absolutePath, cacheDir)
            pendingShare.value = IncomingPayload(
                source = tempFile.absolutePath,
                kind = TaskKind.TORRENT,
                loading = false,
                title = name,
                torrentFiles = files
            )
        }
    }

    private fun inspectIncoming(source: String, settings: AppSettings, switchServerFirst: Boolean = false) {
        val isTorrent = source.startsWith("magnet:", ignoreCase = true) || source.endsWith(".torrent", true)
        if (!isTorrent && !switchServerFirst && settings.linkActionMode == "auto") {
            val activeProf = repo.getActiveProfile(settings)
            val task = DownloadTask(
                id = UUID.randomUUID().toString(),
                kind = TaskKind.VIDEO,
                source = source,
                title = source,
                profileId = activeProf.id,
                container = activeProf.container,
                videoMode = if (activeProf.convertPolicy == "always") VideoMode.REENCODE_VIDEO.id else VideoMode.COPY_ALL.id,
                audioCodec = activeProf.audioCodec,
                audioBitrate = activeProf.audioBitrate,
                status = TaskStatus.PENDING,
                stageText = "В очереди (${activeProf.name.take(20)})"
            )
            QueueStore.addTask(task)
            DownloadForegroundService.triggerQueue(this)
            Toast.makeText(this, "Старт: ${activeProf.name}", Toast.LENGTH_SHORT).show()
            return
        }
        pendingShare.value = IncomingPayload(
            source = source,
            kind = if (isTorrent) TaskKind.TORRENT else TaskKind.VIDEO,
            loading = true,
            loadingStatus = if (isTorrent) "Чтение метаданных торрента..." else "Подготовка соединения...",
            title = source
        )
        lifecycleScope.launch {
            if (isTorrent) {
                val (name, files) = TorrentEngine.inspectSource(source, cacheDir)
                pendingShare.value = IncomingPayload(
                    source = source,
                    kind = TaskKind.TORRENT,
                    loading = false,
                    title = name,
                    torrentFiles = files
                )
            } else {
                val wantsMihomo = settings.proxyMode == "mihomo_sub"
                val updateStatus: (String) -> Unit = { st ->
                    runOnUiThread {
                        val cur = pendingShare.value
                        if (cur != null && cur.loading && cur.source == source) {
                            pendingShare.value = cur.copy(loadingStatus = st)
                        }
                    }
                }
                if (wantsMihomo) {
                    if (settings.subUrl.isBlank()) {
                        pendingShare.value = IncomingPayload(
                            source = source,
                            kind = TaskKind.VIDEO,
                            loading = false,
                            title = source,
                            errorMessage = "Не указана ссылка на подписку Mihomo / Clash. Откройте «Настройки» → «Сеть, VPN и Mihomo» или переключитесь на системный VPN."
                        )
                        return@launch
                    }
                    updateStatus("Запуск Mihomo и проверка серверов...")
                    val started = MihomoManager.acquireForWork(
                        context = this@MainActivity,
                        settings = settings,
                        onStatus = updateStatus
                    )
                    if (!started) {
                        val mihomoErr = MihomoManager.state.value.lastError.ifBlank {
                            MihomoManager.state.value.statusText
                        }
                        pendingShare.value = IncomingPayload(
                            source = source,
                            kind = TaskKind.VIDEO,
                            loading = false,
                            title = source,
                            errorMessage = "Mihomo не запустился: $mihomoErr\nОткройте «Настройки» → «Лог Mihomo» для подробностей."
                        )
                        return@launch
                    }
                    if (switchServerFirst) {
                        val nextNode = MihomoManager.switchToNextNode("повтор вручную")
                        if (nextNode != null) {
                            updateStatus("Переключаюсь на сервер ${nextNode.take(26)}...")
                        }
                    }
                }
                try {
                    updateStatus("Чтение потоков видео...")
                    val probe = VideoDownloader.probeUrl(
                        context = this@MainActivity,
                        url = source,
                        settings = settings,
                        onStatus = updateStatus,
                        onClientLearned = { learned ->
                            runOnUiThread {
                                val cur = repo.loadSettings()
                                if (cur.preferredClient != learned) {
                                    repo.saveSettings(cur.copy(preferredClient = learned))
                                }
                            }
                        }
                    )
                    pendingShare.value = IncomingPayload(
                        source = source,
                        kind = TaskKind.VIDEO,
                        loading = false,
                        title = probe.title,
                        thumbnailUrl = probe.thumbnailUrl,
                        channel = probe.channel,
                        uploader = probe.uploader,
                        uploadDate = probe.uploadDate,
                        playlistTitle = probe.playlistTitle,
                        videoId = probe.videoId,
                        streams = probe.streams,
                        errorMessage = probe.errorMessage
                    )
                } finally {
                    if (wantsMihomo) {
                        MihomoManager.releaseAfterWork(settings)
                    }
                }
            }
        }
    }
}
