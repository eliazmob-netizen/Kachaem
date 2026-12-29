package com.kachaem.app

import android.Manifest
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.lifecycle.lifecycleScope
import com.kachaem.app.core.HardwareInspector
import com.kachaem.app.core.MihomoManager
import com.kachaem.app.core.SelfCheckManager
import com.kachaem.app.core.TorrentEngine
import com.kachaem.app.core.VideoDownloader
import com.kachaem.app.data.AppSettings
import com.kachaem.app.data.DownloadTask
import com.kachaem.app.data.SettingsRepository
import com.kachaem.app.data.TaskKind
import com.kachaem.app.data.TaskStatus
import com.kachaem.app.service.DownloadForegroundService
import com.kachaem.app.service.QueueStore
import com.kachaem.app.ui.IncomingPayload
import com.kachaem.app.ui.KachaemTheme
import com.kachaem.app.ui.MainScreen
import com.kachaem.app.ui.ShareSheetDialog
import kotlinx.coroutines.launch
import java.io.File
import java.util.UUID

class MainActivity : ComponentActivity() {
    private lateinit var repo: SettingsRepository
    private val pendingShare = mutableStateOf<IncomingPayload?>(null)

    private val notifPermLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { /* re-check happens in UI */ }

    override fun onCreate(savedInstanceState: Bundle?) {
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
                            mihomoState.running
                        )
                    )
                }

                fun refreshDiagnostics(s: AppSettings = settings) {
                    hwInfo = HardwareInspector.inspect(this)
                    checks = SelfCheckManager.runChecks(
                        this,
                        s,
                        hwInfo,
                        VideoDownloader.isReady,
                        TorrentEngine.isReady,
                        mihomoState.running
                    )
                }

                MainScreen(
                    settings = settings,
                    profiles = profiles,
                    tasks = tasks,
                    hwInfo = hwInfo,
                    checks = checks,
                    mihomoState = mihomoState,
                    onAddLink = { link -> inspectIncoming(link, settings) },
                    onStartStaged = {
                        QueueStore.startAllStaged()
                        DownloadForegroundService.triggerQueue(this)
                    },
                    onRemoveTask = { id ->
                        VideoDownloader.cancel(id)
                        TorrentEngine.cancel(id)
                        QueueStore.removeTask(id)
                    },
                    onSelectProfile = { id ->
                        val next = settings.copy(activeProfile = id)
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
                        MihomoManager.toggleManual(settings)
                        refreshDiagnostics()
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
                        onDismiss = { pendingShare.value = null },
                        onConfirm = { profId, container, videoMode, audioCodec, audioBitrate, fmtId, selTorrentFiles, startNow ->
                            val task = DownloadTask(
                                id = UUID.randomUUID().toString(),
                                kind = payload.kind,
                                source = payload.source,
                                title = payload.title,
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

    private fun inspectIncoming(source: String, settings: AppSettings) {
        val isTorrent = source.startsWith("magnet:", ignoreCase = true) || source.endsWith(".torrent", true)
        pendingShare.value = IncomingPayload(
            source = source,
            kind = if (isTorrent) TaskKind.TORRENT else TaskKind.VIDEO,
            loading = true,
            title = if (isTorrent) "Чтение метаданных торрента..." else "Чтение потоков видео..."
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
                val (title, streams) = VideoDownloader.probeUrl(this@MainActivity, source, settings)
                pendingShare.value = IncomingPayload(
                    source = source,
                    kind = TaskKind.VIDEO,
                    loading = false,
                    title = title,
                    streams = streams
                )
            }
        }
    }
}
