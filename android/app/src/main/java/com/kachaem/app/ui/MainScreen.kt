package com.kachaem.app.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Build
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.ContentPaste
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.FolderOpen
import androidx.compose.material.icons.filled.Layers
import androidx.compose.material.icons.filled.OpenInNew
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.SwapHoriz
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.kachaem.app.BuildConfig
import com.kachaem.app.core.AppUpdateInfo
import com.kachaem.app.core.DoctorReport
import com.kachaem.app.core.MediaStorePublisher
import com.kachaem.app.core.MihomoManager
import com.kachaem.app.core.TitleCleaner
import com.kachaem.app.core.VideoDownloader
import com.kachaem.app.core.rememberVideoThumbnail
import com.kachaem.app.data.AppSettings
import com.kachaem.app.data.AppVersions
import com.kachaem.app.data.CheckSeverity
import com.kachaem.app.data.DownloadTask
import com.kachaem.app.data.HardwareInfo
import com.kachaem.app.data.ProfileItem
import com.kachaem.app.data.SelfCheckItem
import com.kachaem.app.data.TaskKind
import com.kachaem.app.data.TaskStatus

private val Slate900 = Color(0xFF0F172A)
private val Slate700 = Color(0xFF334155)
private val Slate500 = Color(0xFF64748B)
private val Slate400 = Color(0xFF94A3B8)
private val BorderLight = Color(0xFFE2E8F0)
private val BgSurface = Color(0xFFF1F5F9)
private val Blue600 = Color(0xFF2563EB)
private val Blue50 = Color(0xFFEFF6FF)
private val Green700 = Color(0xFF15803D)
private val Green50 = Color(0xFFF0FDF4)
private val Red700 = Color(0xFFB91C1C)
private val Red50 = Color(0xFFFEF2F2)
private val Amber700 = Color(0xFFB45309)
private val Amber50 = Color(0xFFFFFBEB)

@Composable
fun MainScreen(
    settings: AppSettings,
    profiles: List<ProfileItem>,
    tasks: List<DownloadTask>,
    hwInfo: HardwareInfo,
    checks: List<SelfCheckItem>,
    mihomoState: MihomoManager.MihomoState,
    systemVpnActive: Boolean,
    engineUpdateStatus: String,
    isUpdatingEngine: Boolean,
    ytDlpVersion: String = "",
    doctorReport: DoctorReport? = null,
    doctorRunning: Boolean = false,
    doctorProgress: String = "",
    onRunDoctor: () -> Unit = {},
    availableAppUpdate: AppUpdateInfo?,
    appUpdateStatus: String,
    appUpdateProgress: Int,
    isCheckingAppUpdate: Boolean,
    onCheckAppUpdate: () -> Unit,
    onInstallAppUpdate: () -> Unit,
    onReadMihomoLog: () -> String = { "" },
    onAddLink: (String) -> Unit,
    onStartStaged: () -> Unit,
    onRetryTask: (String) -> Unit,
    onSwitchServerAndRetry: (String) -> Unit,
    onRemoveTask: (String) -> Unit,
    onOpenFile: (String) -> Unit,
    onOpenDownloadsFolder: () -> Unit,
    onDisableProxy: () -> Unit,
    onSelectProfile: (String) -> Unit,
    onSaveProfile: (ProfileItem) -> Unit,
    onDeleteProfile: (String) -> Unit,
    onUpdateSettings: (AppSettings) -> Unit,
    onToggleMihomo: () -> Unit,
    onFindFastestNode: () -> Unit,
    onSwitchMihomoNode: () -> Unit,
    onApplyHwTune: () -> Unit,
    onRunSelfCheck: () -> Unit,
    onUpdateEngine: () -> Unit,
    onFixCheck: (String) -> Unit
) {
    var tab by remember { mutableStateOf(0) }
    var urlInput by remember { mutableStateOf("") }
    var showProfileEditor by remember { mutableStateOf(false) }
    var editingProfile by remember { mutableStateOf<ProfileItem?>(null) }
    var updateBannerDismissed by remember { mutableStateOf(false) }

    val statusText: String
    val statusFg: Color
    val statusBg: Color
    when {
        mihomoState.running -> {
            val shortNode = mihomoState.activeNode.take(16).ifBlank { "ВКЛ" }
            statusText = "Mihomo: $shortNode"
            statusFg = Green700
            statusBg = Green50
        }
        systemVpnActive && settings.proxyMode == "mihomo_sub" && settings.skipMihomoOnVpn -> {
            statusText = "VPN (без Mihomo)"
            statusFg = Blue600
            statusBg = Blue50
        }
        systemVpnActive -> {
            statusText = "VPN активен"
            statusFg = Blue600
            statusBg = Blue50
        }
        settings.proxyMode == "mihomo_sub" -> {
            statusText = "Mihomo: авто"
            statusFg = Amber700
            statusBg = Amber50
        }
        settings.proxyMode == "local" -> {
            statusText = "Прокси: авто"
            statusFg = Slate700
            statusBg = BgSurface
        }
        else -> {
            statusText = "Сеть: прямая"
            statusFg = Slate500
            statusBg = BgSurface
        }
    }

    Scaffold(
        containerColor = BgSurface,
        topBar = {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(Color.White)
                    .statusBarsPadding()
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            "Качаем",
                            fontSize = 19.sp,
                            fontWeight = FontWeight.Bold,
                            color = Slate900,
                            maxLines = 1
                        )
                        Text(
                            "v${AppVersions.ANDROID_VERSION} · Win ${AppVersions.WINDOWS_VERSION} · CLI ${AppVersions.CLI_VERSION}",
                            fontSize = 11.sp,
                            color = Slate500,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    Surface(
                        color = statusBg,
                        shape = RoundedCornerShape(8.dp),
                        border = BorderStroke(1.dp, statusFg.copy(alpha = 0.2f)),
                        modifier = Modifier.clickable { tab = 2 }
                    ) {
                        Text(
                            statusText,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = statusFg,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(horizontal = 8.dp, vertical = 5.dp)
                        )
                    }
                }
                HorizontalDivider(color = BorderLight)
                // Show top update banner only OUTSIDE Settings tab to eliminate duplicate update UI
                if (tab != 2 && availableAppUpdate != null && !updateBannerDismissed) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(Blue50)
                            .padding(start = 16.dp, end = 6.dp, top = 8.dp, bottom = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                "Доступна версия ${availableAppUpdate.versionName}",
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Bold,
                                color = Color(0xFF1E3A8A),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            Text(
                                if (appUpdateProgress in 0..100) {
                                    "Загрузка: $appUpdateProgress%"
                                } else {
                                    "Обновится поверх текущей"
                                },
                                fontSize = 11.sp,
                                color = Blue600,
                                maxLines = 1
                            )
                            if (appUpdateProgress in 0..100) {
                                Spacer(Modifier.height(4.dp))
                                LinearProgressIndicator(
                                    progress = { (appUpdateProgress / 100f).coerceIn(0f, 1f) },
                                    modifier = Modifier.fillMaxWidth()
                                )
                            }
                        }
                        Button(
                            onClick = onInstallAppUpdate,
                            enabled = appUpdateProgress !in 0..99,
                            contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp),
                            shape = RoundedCornerShape(8.dp)
                        ) {
                            Text(
                                if (appUpdateProgress in 0..99) "$appUpdateProgress%" else "Обновить",
                                fontSize = 12.sp,
                                maxLines = 1,
                                softWrap = false
                            )
                        }
                        IconButton(
                            onClick = { updateBannerDismissed = true },
                            modifier = Modifier.size(32.dp)
                        ) {
                            Icon(
                                Icons.Default.Close,
                                contentDescription = "Скрыть",
                                tint = Slate500,
                                modifier = Modifier.size(16.dp)
                            )
                        }
                    }
                    HorizontalDivider(color = Color(0xFFBFDBFE))
                }
            }
        },
        bottomBar = {
            NavigationBar(containerColor = Color.White, tonalElevation = 0.dp) {
                NavigationBarItem(
                    selected = tab == 0,
                    onClick = { tab = 0 },
                    icon = { Icon(Icons.Default.Download, contentDescription = null) },
                    label = { Text("Загрузки", maxLines = 1, softWrap = false) }
                )
                NavigationBarItem(
                    selected = tab == 1,
                    onClick = { tab = 1 },
                    icon = { Icon(Icons.Default.Layers, contentDescription = null) },
                    label = { Text("Профили", maxLines = 1, softWrap = false) }
                )
                NavigationBarItem(
                    selected = tab == 2,
                    onClick = { tab = 2 },
                    icon = { Icon(Icons.Default.Settings, contentDescription = null) },
                    label = { Text("Настройки", maxLines = 1, softWrap = false) }
                )
                NavigationBarItem(
                    selected = tab == 3,
                    onClick = { tab = 3 },
                    icon = { Icon(Icons.Default.Build, contentDescription = null) },
                    label = { Text("Проверка", maxLines = 1, softWrap = false) }
                )
            }
        }
    ) { padding ->
        val contentMod = Modifier.padding(padding).imePadding()
        when (tab) {
            0 -> QueueTab(
                modifier = contentMod,
                urlInput = urlInput,
                onUrlChange = { urlInput = it },
                onAdd = {
                    val trimmed = urlInput.trim()
                    if (trimmed.isNotEmpty()) {
                        onAddLink(trimmed)
                        urlInput = ""
                    }
                },
                tasks = tasks,
                settings = settings,
                activeProfileName = profiles.firstOrNull { it.id == settings.activeProfile }?.name ?: "Профиль",
                mihomoState = mihomoState,
                onStartStaged = onStartStaged,
                onRetryTask = onRetryTask,
                onSwitchServerAndRetry = onSwitchServerAndRetry,
                onRemoveTask = onRemoveTask,
                onOpenFile = onOpenFile,
                onOpenDownloadsFolder = onOpenDownloadsFolder,
                onDisableProxy = onDisableProxy
            )
            1 -> ProfilesTab(
                modifier = contentMod,
                profiles = profiles,
                activeProfileId = settings.activeProfile,
                onSelect = onSelectProfile,
                onCreate = {
                    editingProfile = null
                    showProfileEditor = true
                },
                onEdit = { p ->
                    editingProfile = p
                    showProfileEditor = true
                },
                onDelete = onDeleteProfile
            )
            2 -> SettingsTab(
                modifier = contentMod,
                settings = settings,
                mihomoState = mihomoState,
                systemVpnActive = systemVpnActive,
                engineUpdateStatus = engineUpdateStatus,
                isUpdatingEngine = isUpdatingEngine,
                availableAppUpdate = availableAppUpdate,
                appUpdateStatus = appUpdateStatus,
                appUpdateProgress = appUpdateProgress,
                isCheckingAppUpdate = isCheckingAppUpdate,
                onCheckAppUpdate = onCheckAppUpdate,
                onInstallAppUpdate = onInstallAppUpdate,
                onReadMihomoLog = onReadMihomoLog,
                onOpenDownloadsFolder = onOpenDownloadsFolder,
                onUpdate = onUpdateSettings,
                onToggleMihomo = onToggleMihomo,
                onFindFastestNode = onFindFastestNode,
                onSwitchMihomoNode = onSwitchMihomoNode,
                onUpdateEngine = onUpdateEngine
            )
            3 -> DiagnosticsTab(
                modifier = contentMod,
                hwInfo = hwInfo,
                checks = checks,
                engineUpdateStatus = engineUpdateStatus,
                isUpdatingEngine = isUpdatingEngine,
                ytDlpVersion = ytDlpVersion,
                preferredClient = settings.preferredClient,
                doctorReport = doctorReport,
                doctorRunning = doctorRunning,
                doctorProgress = doctorProgress,
                onRunDoctor = onRunDoctor,
                onApplyHwTune = onApplyHwTune,
                onRunSelfCheck = onRunSelfCheck,
                onUpdateEngine = onUpdateEngine,
                onFixCheck = onFixCheck
            )
        }
    }

    if (showProfileEditor) {
        ProfileEditorDialog(
            initial = editingProfile,
            onDismiss = { showProfileEditor = false },
            onSave = { saved ->
                onSaveProfile(saved)
                showProfileEditor = false
            }
        )
    }
}

@Composable
private fun SectionCard(content: @Composable () -> Unit) {
    Card(
        colors = CardDefaults.cardColors(containerColor = Color.White),
        shape = RoundedCornerShape(14.dp),
        border = BorderStroke(1.dp, BorderLight),
        elevation = CardDefaults.cardElevation(defaultElevation = 0.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            content()
        }
    }
}

@Composable
private fun TagChip(text: String, bg: Color = BgSurface, fg: Color = Slate700) {
    Surface(color = bg, shape = RoundedCornerShape(6.dp)) {
        Text(
            text = text,
            fontSize = 10.sp,
            fontWeight = FontWeight.SemiBold,
            color = fg,
            maxLines = 1,
            modifier = Modifier.padding(horizontal = 6.dp, vertical = 2.dp)
        )
    }
}

@Composable
private fun QueueTab(
    modifier: Modifier,
    urlInput: String,
    onUrlChange: (String) -> Unit,
    onAdd: () -> Unit,
    tasks: List<DownloadTask>,
    settings: AppSettings,
    activeProfileName: String,
    mihomoState: MihomoManager.MihomoState,
    onStartStaged: () -> Unit,
    onRetryTask: (String) -> Unit,
    onSwitchServerAndRetry: (String) -> Unit,
    onRemoveTask: (String) -> Unit,
    onOpenFile: (String) -> Unit,
    onOpenDownloadsFolder: () -> Unit,
    onDisableProxy: () -> Unit
) {
    val clipboard = LocalClipboardManager.current
    var filter by remember { mutableStateOf("all") } // all, active, done, error

    val activeCount = tasks.count { it.status == TaskStatus.RUNNING || it.status == TaskStatus.PENDING || it.status == TaskStatus.STAGED || it.status == TaskStatus.PAUSED }
    val doneCount = tasks.count { it.status == TaskStatus.DONE }
    val errCount = tasks.count { it.status == TaskStatus.ERROR || it.status == TaskStatus.CANCELLED }

    val visibleTasks = remember(tasks, filter) {
        when (filter) {
            "active" -> tasks.filter { it.status == TaskStatus.RUNNING || it.status == TaskStatus.PENDING || it.status == TaskStatus.STAGED || it.status == TaskStatus.PAUSED }
            "done" -> tasks.filter { it.status == TaskStatus.DONE }
            "error" -> tasks.filter { it.status == TaskStatus.ERROR || it.status == TaskStatus.CANCELLED }
            else -> tasks
        }
    }

    LazyColumn(
        modifier = modifier.fillMaxSize(),
        contentPadding = PaddingValues(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        item {
            SectionCard {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text("Новая загрузка", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = Slate900)
                    Text(
                        "Папка: Downloads/${settings.outDirName.ifBlank { "Kachaem" }}",
                        fontSize = 11.sp,
                        color = Slate500,
                        modifier = Modifier.clickable { onOpenDownloadsFolder() }
                    )
                }
                OutlinedTextField(
                    value = urlInput,
                    onValueChange = onUrlChange,
                    placeholder = { Text("https://... или magnet:?xt=...", fontSize = 13.sp) },
                    singleLine = true,
                    trailingIcon = {
                        if (urlInput.isNotEmpty()) {
                            IconButton(onClick = { onUrlChange("") }) {
                                Icon(Icons.Default.Close, contentDescription = "Очистить", modifier = Modifier.size(18.dp))
                            }
                        } else {
                            IconButton(onClick = {
                                val clip = clipboard.getText()?.text?.trim().orEmpty()
                                if (clip.isNotEmpty()) onUrlChange(clip)
                            }) {
                                Icon(Icons.Default.ContentPaste, contentDescription = "Вставить", modifier = Modifier.size(18.dp), tint = Blue600)
                            }
                        }
                    },
                    shape = RoundedCornerShape(10.dp),
                    modifier = Modifier.fillMaxWidth()
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(
                        onClick = onAdd,
                        modifier = Modifier.weight(1f),
                        shape = RoundedCornerShape(10.dp),
                        contentPadding = PaddingValues(vertical = 11.dp)
                    ) {
                        Icon(
                            if (settings.linkActionMode == "auto") Icons.Default.PlayArrow else Icons.Default.Add,
                            contentDescription = null,
                            modifier = Modifier.size(18.dp)
                        )
                        Spacer(Modifier.width(6.dp))
                        Text(
                            if (settings.linkActionMode == "auto") "Скачать сразу" else "Добавить и выбрать",
                            maxLines = 1,
                            softWrap = false,
                            fontWeight = FontWeight.SemiBold
                        )
                    }
                    if (tasks.any { it.status == TaskStatus.STAGED }) {
                        OutlinedButton(
                            onClick = onStartStaged,
                            shape = RoundedCornerShape(10.dp),
                            contentPadding = PaddingValues(horizontal = 14.dp, vertical = 11.dp)
                        ) {
                            Icon(Icons.Default.PlayArrow, contentDescription = null, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(4.dp))
                            Text("Старт", maxLines = 1, softWrap = false)
                        }
                    }
                }
                Text(
                    if (settings.linkActionMode == "auto") {
                        "Автостарт по профилю: $activeProfileName"
                    } else {
                        "Режим: меню выбора потока или профиля перед загрузкой"
                    },
                    fontSize = 11.sp,
                    color = Slate500,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }

        if (tasks.isNotEmpty()) {
            item {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    val tabs = listOf(
                        Triple("all", "Все", tasks.size),
                        Triple("active", "В работе", activeCount),
                        Triple("done", "Готово", doneCount),
                        Triple("error", "Ошибки", errCount)
                    )
                    tabs.forEach { (id, label, count) ->
                        val selected = filter == id
                        Surface(
                            color = if (selected) Blue600 else Color.White,
                            shape = RoundedCornerShape(8.dp),
                            border = BorderStroke(1.dp, if (selected) Blue600 else BorderLight),
                            modifier = Modifier.clickable { filter = id }
                        ) {
                            Text(
                                "$label ($count)",
                                fontSize = 12.sp,
                                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                                color = if (selected) Color.White else Slate700,
                                maxLines = 1,
                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp)
                            )
                        }
                    }
                }
            }
        }

        if (visibleTasks.isEmpty()) {
            item {
                SectionCard {
                    Text(
                        if (tasks.isEmpty()) {
                            "Очередь пуста. Вставьте ссылку кнопкой выше или нажмите «Поделиться» в YouTube, браузере или торрент-клиенте и выберите «Качаем»."
                        } else {
                            "В этой вкладке пока нет задач."
                        },
                        fontSize = 13.sp,
                        color = Slate500
                    )
                }
            }
        } else {
            items(visibleTasks, key = { it.id }) { task ->
                var showLog by remember(task.id) { mutableStateOf(false) }
                val isErr = task.status == TaskStatus.ERROR
                val isDone = task.status == TaskStatus.DONE
                val isRunning = task.status == TaskStatus.RUNNING
                val thumbBitmap = if (task.kind == TaskKind.VIDEO) {
                    rememberVideoThumbnail(task.thumbnailUrl, MihomoManager.activeProxyUrl(settings))
                } else null
                val hasThumbBg = thumbBitmap != null && !isDone

                val badgeBg = when {
                    hasThumbBg && isErr -> Color(0xCC991B1B)
                    hasThumbBg && isRunning -> Color(0xCC1D4ED8)
                    hasThumbBg -> Color(0x66FFFFFF)
                    isErr -> Red50
                    isDone -> Green50
                    isRunning -> Blue50
                    else -> BgSurface
                }
                val badgeFg = when {
                    hasThumbBg -> Color.White
                    isErr -> Red700
                    isDone -> Green700
                    isRunning -> Blue600
                    else -> Slate700
                }
                val titleFg = if (hasThumbBg) Color.White else Slate900
                val metaFg = if (hasThumbBg) Color(0xFFE2E8F0) else Slate500
                val delTint = if (hasThumbBg) Color(0xFFE2E8F0) else Slate400
                val progressTrack = if (hasThumbBg) Color(0x4DFFFFFF) else BgSurface
                val progressColor = when {
                    hasThumbBg && isErr -> Color(0xFFF87171)
                    hasThumbBg -> Color(0xFF60A5FA)
                    isErr -> Red700
                    else -> Blue600
                }
                val isNetworkErr = task.errorText.contains("Connection refused", ignoreCase = true) ||
                    task.errorText.contains("Errno 111", ignoreCase = true) ||
                    task.errorText.contains("Errno 7", ignoreCase = true)

                Card(
                    colors = CardDefaults.cardColors(containerColor = if (hasThumbBg) Slate900 else Color.White),
                    shape = RoundedCornerShape(14.dp),
                    border = BorderStroke(1.dp, if (hasThumbBg) Color(0x33FFFFFF) else BorderLight),
                    elevation = CardDefaults.cardElevation(defaultElevation = 0.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Box(modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp))) {
                        if (hasThumbBg && thumbBitmap != null) {
                            Image(
                                bitmap = thumbBitmap,
                                contentDescription = null,
                                contentScale = ContentScale.Crop,
                                modifier = Modifier.matchParentSize()
                            )
                            Box(
                                modifier = Modifier
                                    .matchParentSize()
                                    .background(
                                        Brush.horizontalGradient(
                                            colors = listOf(
                                                Color(0xE00F172A),
                                                Color(0xCC0F172A),
                                                Color(0xA60F172A)
                                            )
                                        )
                                    )
                            )
                        }
                        Column(
                            modifier = Modifier.fillMaxWidth().padding(14.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                    Row(
                        verticalAlignment = Alignment.Top,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                TagChip(
                                    text = if (task.kind == TaskKind.TORRENT) "ТОРРЕНТ" else "ВИДЕО",
                                    bg = if (hasThumbBg) Color(0x33FFFFFF) else BgSurface,
                                    fg = if (hasThumbBg) Color.White else Slate700
                                )
                                TagChip(
                                    text = task.status.label,
                                    bg = badgeBg,
                                    fg = badgeFg
                                )
                                if (task.container.isNotBlank() && task.kind == TaskKind.VIDEO) {
                                    TagChip(
                                        text = task.container.uppercase(),
                                        bg = if (hasThumbBg) Color(0x33FFFFFF) else BgSurface,
                                        fg = if (hasThumbBg) Color.White else Slate700
                                    )
                                }
                            }
                            Text(
                                task.title,
                                fontSize = 14.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = titleFg,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis
                            )
                            if (task.channel.isNotBlank() && !isDone) {
                                Text(
                                    task.channel,
                                    fontSize = 11.sp,
                                    color = metaFg,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                            if (task.kind == TaskKind.VIDEO && (task.mediaInfo.isNotBlank() || task.convertInfo.isNotBlank())) {
                                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    if (task.mediaInfo.isNotBlank()) {
                                        Text(
                                            task.mediaInfo,
                                            fontSize = 10.sp,
                                            fontWeight = FontWeight.Medium,
                                            color = if (hasThumbBg) Color(0xFFBAE6FD) else Blue600,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                    }
                                    if (task.convertInfo.isNotBlank()) {
                                        Text(
                                            task.convertInfo,
                                            fontSize = 10.sp,
                                            color = if (hasThumbBg) Color(0xFFA7F3D0) else Green700,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                    }
                                }
                            }
                        }
                        IconButton(
                            onClick = { onRemoveTask(task.id) },
                            modifier = Modifier.size(32.dp)
                        ) {
                            Icon(Icons.Default.Delete, contentDescription = "Удалить", tint = delTint, modifier = Modifier.size(18.dp))
                        }
                    }

                    if (!isDone) {
                        LinearProgressIndicator(
                            progress = { (task.progress / 100f).coerceIn(0f, 1f) },
                            color = progressColor,
                            trackColor = progressTrack,
                            modifier = Modifier.fillMaxWidth().height(6.dp).clip(RoundedCornerShape(4.dp))
                        )
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Text(
                                buildString {
                                    append("${task.progress}%")
                                    if (task.speedText.isNotBlank()) append(" · ${task.speedText}")
                                    if (task.kind == TaskKind.TORRENT && task.peers > 0) append(" · пиров: ${task.peers}")
                                },
                                fontSize = 11.sp,
                                fontWeight = if (hasThumbBg) FontWeight.SemiBold else FontWeight.Normal,
                                color = if (hasThumbBg) Color.White else Slate500
                            )
                            Text(
                                task.stageText,
                                fontSize = 11.sp,
                                color = if (isErr) (if (hasThumbBg) Color(0xFFFCA5A5) else Red700) else metaFg,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        if (isRunning && mihomoState.running && settings.proxyMode == "mihomo_sub") {
                            val spdPart = if (mihomoState.activeMBs > 0.0) " · ${String.format("%.1f", mihomoState.activeMBs)} МБ/с" else ""
                            val bgPart = if (mihomoState.bgSearchActive) " · скан ${mihomoState.checkedCount}/${mihomoState.nodeCount} (р.${mihomoState.roundNumber})" else ""
                            Text(
                                "Сервер: ${mihomoState.activeNode.take(28)}$spdPart$bgPart",
                                fontSize = 10.sp,
                                color = if (hasThumbBg) Color(0xFF86EFAC) else Green700,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }

                    if (isDone) {
                        val pathDisplay = task.savedPath.ifBlank { "Downloads/${settings.outDirName.ifBlank { "Kachaem" }}" }
                        Surface(color = Green50, shape = RoundedCornerShape(8.dp), modifier = Modifier.fillMaxWidth()) {
                            Text(
                                pathDisplay,
                                fontSize = 11.sp,
                                fontFamily = FontFamily.Monospace,
                                color = Green700,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 6.dp)
                            )
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Button(
                                onClick = { onOpenFile(pathDisplay) },
                                shape = RoundedCornerShape(8.dp),
                                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp),
                                modifier = Modifier.weight(1f)
                            ) {
                                Icon(Icons.Default.OpenInNew, contentDescription = null, modifier = Modifier.size(16.dp))
                                Spacer(Modifier.width(4.dp))
                                Text("Открыть", fontSize = 12.sp, maxLines = 1)
                            }
                            OutlinedButton(
                                onClick = onOpenDownloadsFolder,
                                shape = RoundedCornerShape(8.dp),
                                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp),
                                modifier = Modifier.weight(1f)
                            ) {
                                Icon(Icons.Default.FolderOpen, contentDescription = null, modifier = Modifier.size(16.dp))
                                Spacer(Modifier.width(4.dp))
                                Text("Папка", fontSize = 12.sp, maxLines = 1)
                            }
                        }
                    }

                    if (task.status == TaskStatus.CANCELLED) {
                        OutlinedButton(
                            onClick = { onRetryTask(task.id) },
                            shape = RoundedCornerShape(8.dp),
                            contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp)
                        ) {
                            Icon(Icons.Default.Refresh, contentDescription = null, modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(4.dp))
                            Text("Повторить", fontSize = 12.sp)
                        }
                    }

                    if (isErr && task.errorText.isNotBlank()) {
                        Surface(color = Red50, shape = RoundedCornerShape(8.dp), modifier = Modifier.fillMaxWidth()) {
                            Text(
                                VideoDownloader.friendlyError(task.errorText),
                                fontSize = 12.sp,
                                color = Red700,
                                maxLines = 4,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.padding(8.dp)
                            )
                        }
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            modifier = Modifier.horizontalScroll(rememberScrollState())
                        ) {
                            OutlinedButton(
                                onClick = { onRetryTask(task.id) },
                                shape = RoundedCornerShape(8.dp),
                                contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp)
                            ) {
                                Icon(Icons.Default.Refresh, contentDescription = null, modifier = Modifier.size(14.dp))
                                Spacer(Modifier.width(4.dp))
                                Text("Повторить", fontSize = 11.sp, maxLines = 1)
                            }
                            if (settings.proxyMode == "mihomo_sub") {
                                OutlinedButton(
                                    onClick = { onSwitchServerAndRetry(task.id) },
                                    shape = RoundedCornerShape(8.dp),
                                    contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp)
                                ) {
                                    Icon(Icons.Default.SwapHoriz, contentDescription = null, modifier = Modifier.size(14.dp))
                                    Spacer(Modifier.width(4.dp))
                                    Text("Другой сервер", fontSize = 11.sp, maxLines = 1)
                                }
                            }
                            if (isNetworkErr && settings.proxyMode.isNotBlank()) {
                                TextButton(
                                    onClick = onDisableProxy,
                                    contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)
                                ) {
                                    Text("Откл. прокси", fontSize = 11.sp, color = Red700, maxLines = 1)
                                }
                            }
                            TextButton(
                                onClick = { showLog = !showLog },
                                contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)
                            ) {
                                Text(if (showLog) "Скрыть лог" else "Лог", fontSize = 11.sp, maxLines = 1)
                            }
                        }
                        if (showLog) {
                            var errCopied by remember(task.id) { mutableStateOf(false) }
                            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .heightIn(max = 150.dp)
                                        .background(BgSurface, RoundedCornerShape(8.dp))
                                        .verticalScroll(rememberScrollState())
                                        .padding(8.dp)
                                ) {
                                    Text(
                                        task.errorText,
                                        fontSize = 10.sp,
                                        fontFamily = FontFamily.Monospace,
                                        color = Slate700
                                    )
                                }
                                TextButton(
                                    onClick = {
                                        clipboard.setText(AnnotatedString(task.errorText))
                                        errCopied = true
                                    },
                                    contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)
                                ) {
                                    Icon(Icons.Default.ContentCopy, contentDescription = null, modifier = Modifier.size(14.dp))
                                    Spacer(Modifier.width(4.dp))
                                    Text(if (errCopied) "Скопировано" else "Копировать лог", fontSize = 11.sp)
                                }
                            }
                        }
                        }
                        }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ProfilesTab(
    modifier: Modifier,
    profiles: List<ProfileItem>,
    activeProfileId: String,
    onSelect: (String) -> Unit,
    onCreate: () -> Unit,
    onEdit: (ProfileItem) -> Unit,
    onDelete: (String) -> Unit
) {
    LazyColumn(
        modifier = modifier.fillMaxSize(),
        contentPadding = PaddingValues(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        item {
            Button(
                onClick = onCreate,
                modifier = Modifier.fillMaxWidth(),
                shape = RoundedCornerShape(10.dp),
                contentPadding = PaddingValues(vertical = 12.dp)
            ) {
                Icon(Icons.Default.Add, contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(6.dp))
                Text("Создать ручной профиль", maxLines = 1, softWrap = false, fontWeight = FontWeight.SemiBold)
            }
        }
        items(profiles, key = { it.id }) { p ->
            val selected = p.id == activeProfileId
            Card(
                colors = CardDefaults.cardColors(containerColor = if (selected) Blue50 else Color.White),
                shape = RoundedCornerShape(14.dp),
                border = BorderStroke(if (selected) 1.5.dp else 1.dp, if (selected) Blue600 else BorderLight),
                elevation = CardDefaults.cardElevation(defaultElevation = 0.dp),
                modifier = Modifier.fillMaxWidth().clickable { onSelect(p.id) }
            ) {
                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween,
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(p.name, fontSize = 14.sp, fontWeight = FontWeight.Bold, color = Slate900)
                            Text(
                                if (p.builtIn) "Встроенный" else "Ручной профиль",
                                fontSize = 10.sp,
                                color = if (p.builtIn) Slate500 else Blue600
                            )
                        }
                        if (selected) {
                            TagChip("Активен", bg = Blue600, fg = Color.White)
                        }
                    }
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                        verticalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        if (p.audioOnly) {
                            TagChip("Аудио ${p.audioFormat.uppercase()}")
                        } else {
                            TagChip(if (p.targetHeight > 0) "${p.targetHeight}p" else "МАКС")
                            if (p.maxFps > 0) TagChip("${p.maxFps}fps")
                            TagChip(p.container.uppercase())
                            if (p.requireH264) TagChip("H.264")
                        }
                        TagChip(
                            if (p.audioBitrate > 0) "${p.audioCodec.uppercase()} ${p.audioBitrate}k"
                            else "Аудио: ${p.audioCodec.uppercase()}"
                        )
                        if (p.maxBitrateKbps > 0) TagChip("≤ ${p.maxBitrateKbps}k")
                        if (p.maxFileGb > 0.0) TagChip("≤ ${p.maxFileGb} ГБ")
                    }
                    if (p.customArgs.isNotBlank()) {
                        Text(
                            "Флаги: ${p.customArgs}",
                            fontSize = 10.sp,
                            fontFamily = FontFamily.Monospace,
                            color = Slate700,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    if (p.notes.isNotBlank()) {
                        Text(p.notes, fontSize = 11.sp, color = Slate500)
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        TextButton(
                            onClick = { onEdit(p) },
                            contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)
                        ) {
                            Icon(
                                if (p.builtIn) Icons.Default.ContentCopy else Icons.Default.Edit,
                                contentDescription = null,
                                modifier = Modifier.size(15.dp).padding(end = 3.dp)
                            )
                            Text(if (p.builtIn) "Копировать" else "Изменить", fontSize = 12.sp)
                        }
                        if (!p.builtIn) {
                            TextButton(
                                onClick = { onDelete(p.id) },
                                contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)
                            ) {
                                Icon(Icons.Default.Delete, contentDescription = null, tint = Red700, modifier = Modifier.size(15.dp).padding(end = 3.dp))
                                Text("Удалить", fontSize = 12.sp, color = Red700)
                            }
                        }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SettingsTab(
    modifier: Modifier,
    settings: AppSettings,
    mihomoState: MihomoManager.MihomoState,
    systemVpnActive: Boolean,
    engineUpdateStatus: String,
    isUpdatingEngine: Boolean,
    availableAppUpdate: AppUpdateInfo?,
    appUpdateStatus: String,
    appUpdateProgress: Int,
    isCheckingAppUpdate: Boolean,
    onCheckAppUpdate: () -> Unit,
    onInstallAppUpdate: () -> Unit,
    onReadMihomoLog: () -> String,
    onOpenDownloadsFolder: () -> Unit,
    onUpdate: (AppSettings) -> Unit,
    onToggleMihomo: () -> Unit,
    onFindFastestNode: () -> Unit,
    onSwitchMihomoNode: () -> Unit,
    onUpdateEngine: () -> Unit
) {
    var showUpdateSource by remember { mutableStateOf(false) }
    var showMihomoLog by remember { mutableStateOf(false) }
    var mihomoLogText by remember { mutableStateOf("") }

    LazyColumn(
        modifier = modifier.fillMaxSize(),
        contentPadding = PaddingValues(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        // 1. Save Folder & Naming Rules
        item {
            SectionCard {
                Text("Поведение при добавлении ссылки", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = Slate900)
                val linkModes = listOf(
                    "auto" to "Сразу качать по активному профилю",
                    "prompt" to "Меню выбора потока и профиля"
                )
                linkModes.forEach { (value, title) ->
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { onUpdate(settings.copy(linkActionMode = value)) }
                    ) {
                        RadioButton(
                            selected = settings.linkActionMode == value,
                            onClick = { onUpdate(settings.copy(linkActionMode = value)) }
                        )
                        Text(title, fontSize = 12.sp, color = Slate900, modifier = Modifier.weight(1f))
                    }
                }
                Text(
                    if (settings.linkActionMode == "auto") {
                        "Без окна подтверждения: ссылка сразу ставится в очередь с параметрами активного профиля."
                    } else {
                        "Показывает все потоки видео (с вопросом о конвертации) и кнопки запуска по любому профилю."
                    },
                    fontSize = 11.sp,
                    color = Slate500
                )
            }
        }

        item {
            SectionCard {
                Text("Папка и именование файлов", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = Slate900)
                Surface(color = BgSurface, shape = RoundedCornerShape(8.dp), modifier = Modifier.fillMaxWidth()) {
                    Text(
                        TitleCleaner.previewExample(
                            settings.outDirName,
                            settings.subfolderTemplate,
                            settings.filenameTemplate,
                            settings.cleanTitle
                        ),
                        fontSize = 11.sp,
                        fontFamily = FontFamily.Monospace,
                        color = Slate700,
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp)
                    )
                }
                Text(
                    "Действует для YouTube, Rutube и других видеосайтов. Файлы публикуются через MediaStore.",
                    fontSize = 11.sp,
                    color = Slate500
                )
                OutlinedTextField(
                    value = settings.outDirName,
                    onValueChange = { onUpdate(settings.copy(outDirName = it.replace("/", "").replace("\\", ""))) },
                    label = { Text("Корневая папка внутри Downloads") },
                    singleLine = true,
                    shape = RoundedCornerShape(10.dp),
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = settings.subfolderTemplate,
                    onValueChange = { onUpdate(settings.copy(subfolderTemplate = it)) },
                    label = { Text("Шаблон подпапки (пусто = без подпапки)") },
                    placeholder = { Text("{channel}") },
                    singleLine = true,
                    shape = RoundedCornerShape(10.dp),
                    modifier = Modifier.fillMaxWidth()
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    val subPresets = listOf(
                        "" to "Без подпапки",
                        "{channel}" to "Канал",
                        "{uploader}" to "Автор",
                        "{channel}/{year}" to "Канал/Год",
                        "{playlist}" to "Плейлист",
                        "{date}" to "Дата"
                    )
                    subPresets.forEach { (tpl, label) ->
                        val active = settings.subfolderTemplate == tpl
                        Surface(
                            color = if (active) Blue600 else BgSurface,
                            shape = RoundedCornerShape(8.dp),
                            modifier = Modifier.clickable { onUpdate(settings.copy(subfolderTemplate = tpl)) }
                        ) {
                            Text(
                                label,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Medium,
                                color = if (active) Color.White else Slate700,
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 5.dp)
                            )
                        }
                    }
                }
                OutlinedTextField(
                    value = settings.filenameTemplate,
                    onValueChange = { onUpdate(settings.copy(filenameTemplate = it)) },
                    label = { Text("Шаблон имени файла") },
                    placeholder = { Text("{date} - {title}") },
                    singleLine = true,
                    shape = RoundedCornerShape(10.dp),
                    modifier = Modifier.fillMaxWidth()
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    val tokens = listOf(
                        "{date}" to "+Дата",
                        "{title}" to "+Название",
                        "{channel}" to "+Канал",
                        "{uploader}" to "+Автор",
                        "{year}" to "+Год",
                        "{res}" to "+Качество",
                        "{id}" to "+ID"
                    )
                    tokens.forEach { (tok, label) ->
                        Surface(
                            color = Blue50,
                            shape = RoundedCornerShape(8.dp),
                            modifier = Modifier.clickable {
                                val next = if (settings.filenameTemplate.isBlank()) tok else "${settings.filenameTemplate} - $tok"
                                onUpdate(settings.copy(filenameTemplate = next))
                            }
                        ) {
                            Text(
                                label,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = Blue600,
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 5.dp)
                            )
                        }
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                    Text("Очищать название от хэштегов и мусора", fontSize = 12.sp, color = Slate900, modifier = Modifier.weight(1f))
                    Switch(
                        checked = settings.cleanTitle,
                        onCheckedChange = { onUpdate(settings.copy(cleanTitle = it)) }
                    )
                }
                OutlinedButton(
                    onClick = onOpenDownloadsFolder,
                    shape = RoundedCornerShape(10.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Icon(Icons.Default.FolderOpen, contentDescription = null, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(6.dp))
                    Text("Открыть папку загрузок")
                }
            }
        }

        // 2. App Update (single progress UI — top banner hidden on Settings tab!)
        item {
            SectionCard {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text("Обновление приложения", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = Slate900)
                    TagChip("v${BuildConfig.VERSION_NAME} (b${BuildConfig.VERSION_CODE})", bg = BgSurface, fg = Slate700)
                }
                Text(
                    "Установка выполняется поверх текущей версии без потери профилей и настроек.",
                    fontSize = 11.sp,
                    color = Slate500
                )
                if (appUpdateProgress in 0..100) {
                    LinearProgressIndicator(
                        progress = { (appUpdateProgress / 100f).coerceIn(0f, 1f) },
                        modifier = Modifier.fillMaxWidth()
                    )
                }
                if (appUpdateStatus.isNotBlank()) {
                    Text(appUpdateStatus, fontSize = 12.sp, color = Blue600, fontWeight = FontWeight.Medium)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(
                        onClick = onCheckAppUpdate,
                        enabled = !isCheckingAppUpdate && appUpdateProgress !in 0..99,
                        modifier = Modifier.weight(1f),
                        shape = RoundedCornerShape(10.dp),
                        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 10.dp)
                    ) {
                        Text(if (isCheckingAppUpdate) "Проверка..." else "Проверить", maxLines = 1, softWrap = false)
                    }
                    if (availableAppUpdate != null) {
                        Button(
                            onClick = onInstallAppUpdate,
                            enabled = appUpdateProgress !in 0..99,
                            modifier = Modifier.weight(1f),
                            shape = RoundedCornerShape(10.dp),
                            contentPadding = PaddingValues(horizontal = 10.dp, vertical = 10.dp)
                        ) {
                            Text(
                                if (appUpdateProgress in 0..99) "$appUpdateProgress%" else "Обновить ${availableAppUpdate.versionName}",
                                maxLines = 1,
                                softWrap = false
                            )
                        }
                    }
                }
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable { showUpdateSource = !showUpdateSource }
                        .padding(vertical = 2.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Text("Источник обновлений (update.json)", fontSize = 11.sp, color = Slate500)
                    Icon(
                        if (showUpdateSource) Icons.Default.ExpandLess else Icons.Default.ExpandMore,
                        contentDescription = null,
                        tint = Slate500,
                        modifier = Modifier.size(18.dp)
                    )
                }
                if (showUpdateSource) {
                    OutlinedTextField(
                        value = settings.updateUrl,
                        onValueChange = { onUpdate(settings.copy(updateUrl = it)) },
                        label = { Text("URL файла update.json") },
                        singleLine = true,
                        shape = RoundedCornerShape(10.dp),
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            }
        }

        // 3. Network, VPN & Mihomo
        item {
            SectionCard {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text("Сеть, VPN и Mihomo", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = Slate900)
                    TagChip(
                        text = if (systemVpnActive) "VPN активен" else "VPN выкл.",
                        bg = if (systemVpnActive) Blue50 else BgSurface,
                        fg = if (systemVpnActive) Blue600 else Slate500
                    )
                }
                val modes = listOf(
                    "" to "Прямое соединение / системный VPN",
                    "local" to "Локальный прокси (HTTP / SOCKS5)",
                    "mihomo_sub" to "Подписка Mihomo (встроенное ядро :7890)"
                )
                modes.forEach { (value, title) ->
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable {
                                onUpdate(
                                    settings.copy(
                                        proxyMode = value,
                                        cookieMode = if (value == "mihomo_sub") "none" else settings.cookieMode
                                    )
                                )
                            }
                    ) {
                        RadioButton(
                            selected = settings.proxyMode == value,
                            onClick = {
                                onUpdate(
                                    settings.copy(
                                        proxyMode = value,
                                        cookieMode = if (value == "mihomo_sub") "none" else settings.cookieMode
                                    )
                                )
                            }
                        )
                        Text(title, fontSize = 12.sp, color = Slate900, modifier = Modifier.weight(1f))
                    }
                }

                if (settings.proxyMode == "local") {
                    OutlinedTextField(
                        value = settings.proxyUrl,
                        onValueChange = { onUpdate(settings.copy(proxyUrl = it)) },
                        label = { Text("Адрес прокси") },
                        placeholder = { Text("http://127.0.0.1:7890") },
                        singleLine = true,
                        shape = RoundedCornerShape(10.dp),
                        modifier = Modifier.fillMaxWidth()
                    )
                    Text(
                        "Если локальный порт не запущен, запрос пойдёт напрямую/через VPN без ошибки Errno 111.",
                        fontSize = 11.sp,
                        color = Slate500
                    )
                }

                if (settings.proxyMode == "mihomo_sub") {
                    if (systemVpnActive) {
                        val skipping = settings.skipMihomoOnVpn
                        Surface(
                            color = if (skipping) Blue50 else Amber50,
                            shape = RoundedCornerShape(8.dp),
                            border = BorderStroke(1.dp, (if (skipping) Blue600 else Amber700).copy(alpha = 0.25f)),
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Text(
                                    if (skipping) {
                                        "Системный VPN активен — Mihomo пропущен автоматически"
                                    } else {
                                        "Системный VPN + Mihomo включены одновременно"
                                    },
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Bold,
                                    color = if (skipping) Blue600 else Amber700
                                )
                                Text(
                                    if (skipping) {
                                        "Загрузка идёт сразу через ваш VPN без двойного туннеля. Как только VPN выключится — Mihomo запустится сам."
                                    } else {
                                        "Работает без двойного туннеля, только если «Качаем» добавлен в исключения (Split Tunneling) вашего VPN."
                                    },
                                    fontSize = 11.sp,
                                    color = Slate700
                                )
                            }
                        }
                    }
                    OutlinedTextField(
                        value = settings.subUrl,
                        onValueChange = { onUpdate(settings.copy(subUrl = it)) },
                        label = { Text("Ссылка на подписку Mihomo / Clash") },
                        singleLine = true,
                        shape = RoundedCornerShape(10.dp),
                        modifier = Modifier.fillMaxWidth()
                    )
                    Surface(
                        color = when {
                            mihomoState.lastError.isNotBlank() -> Red50
                            mihomoState.running -> Green50
                            else -> Amber50
                        },
                        shape = RoundedCornerShape(8.dp),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(
                                when {
                                    mihomoState.lastError.isNotBlank() -> mihomoState.lastError
                                    mihomoState.running && mihomoState.nodeCount > 0 -> {
                                        val okPart = if (mihomoState.workingCount > 0) " (раб. ${mihomoState.workingCount})" else ""
                                        val spdPart = if (mihomoState.activeMBs > 0.0) " · ${String.format("%.1f", mihomoState.activeMBs)} МБ/с" else ""
                                        "Сервер ${mihomoState.nodeIndex}/${mihomoState.nodeCount}$okPart: ${mihomoState.activeNode}$spdPart"
                                    }
                                    else -> mihomoState.statusText
                                },
                                fontSize = 11.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = when {
                                    mihomoState.lastError.isNotBlank() -> Red700
                                    mihomoState.running -> Green700
                                    else -> Amber700
                                }
                            )
                            if (mihomoState.running && mihomoState.bgSearchActive) {
                                Text(
                                    "Фон: проверено ${mihomoState.checkedCount}/${mihomoState.nodeCount} · круг ${mihomoState.roundNumber} · переключений: ${mihomoState.switchCount}",
                                    fontSize = 10.sp,
                                    color = Green700
                                )
                            }
                            Text(
                                "Подписка обновляется при каждом подключении. Проверяются все серверы по кругу; переключение при шаге +${String.format("%.1f", settings.proxySwitchStep)} МБ/с или падении. Cookies выключены.",
                                fontSize = 10.sp,
                                color = Slate700
                            )
                        }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(
                            onClick = onToggleMihomo,
                            modifier = Modifier.weight(1f),
                            shape = RoundedCornerShape(10.dp),
                            contentPadding = PaddingValues(horizontal = 8.dp, vertical = 8.dp)
                        ) {
                            Text(if (mihomoState.running) "Остановить" else "Запустить", fontSize = 12.sp, maxLines = 1)
                        }
                        OutlinedButton(
                            onClick = onFindFastestNode,
                            modifier = Modifier.weight(1f),
                            shape = RoundedCornerShape(10.dp),
                            contentPadding = PaddingValues(horizontal = 8.dp, vertical = 8.dp)
                        ) {
                            Icon(Icons.Default.Speed, contentDescription = null, modifier = Modifier.size(15.dp))
                            Spacer(Modifier.width(4.dp))
                            Text("Быстрый", fontSize = 12.sp, maxLines = 1)
                        }
                        OutlinedButton(
                            onClick = onSwitchMihomoNode,
                            enabled = mihomoState.running && mihomoState.nodeCount > 1,
                            shape = RoundedCornerShape(10.dp),
                            contentPadding = PaddingValues(horizontal = 10.dp, vertical = 8.dp)
                        ) {
                            Icon(Icons.Default.SwapHoriz, contentDescription = null, modifier = Modifier.size(16.dp))
                        }
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                        Text("Автозапуск перед ссылкой и остановка", fontSize = 12.sp, color = Slate900, modifier = Modifier.weight(1f))
                        Switch(
                            checked = settings.autoMihomoLifecycle,
                            onCheckedChange = { onUpdate(settings.copy(autoMihomoLifecycle = it)) }
                        )
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                        Text("Автоподбор и перебор серверов", fontSize = 12.sp, color = Slate900, modifier = Modifier.weight(1f))
                        Switch(
                            checked = settings.bgProxySearch,
                            onCheckedChange = { onUpdate(settings.copy(bgProxySearch = it)) }
                        )
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text("При активном VPN не запускать Mihomo", fontSize = 12.sp, color = Slate900)
                            Text(
                                "Выключите, только если «Качаем» добавлен в исключения VPN",
                                fontSize = 10.sp,
                                color = Slate500
                            )
                        }
                        Switch(
                            checked = settings.skipMihomoOnVpn,
                            onCheckedChange = { onUpdate(settings.copy(skipMihomoOnVpn = it)) }
                        )
                    }
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable {
                                showMihomoLog = !showMihomoLog
                                if (showMihomoLog) mihomoLogText = onReadMihomoLog()
                            }
                            .padding(vertical = 2.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Text("Лог Mihomo (диагностика подключения)", fontSize = 11.sp, color = Slate500)
                        Icon(
                            if (showMihomoLog) Icons.Default.ExpandLess else Icons.Default.ExpandMore,
                            contentDescription = null,
                            tint = Slate500,
                            modifier = Modifier.size(18.dp)
                        )
                    }
                    if (showMihomoLog) {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(max = 180.dp)
                                .background(BgSurface, RoundedCornerShape(8.dp))
                                .verticalScroll(rememberScrollState())
                                .padding(8.dp)
                        ) {
                            Text(
                                mihomoLogText.ifBlank { "Лог пуст. Попробуйте нажать «Запустить»." },
                                fontSize = 10.sp,
                                fontFamily = FontFamily.Monospace,
                                color = Slate700
                            )
                        }
                        TextButton(
                            onClick = { mihomoLogText = onReadMihomoLog() },
                            contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)
                        ) {
                            Text("Обновить лог", fontSize = 11.sp)
                        }
                    }
                }
            }
        }

        // 4. Engine & Metadata
        item {
            SectionCard {
                Text("Обработка и движок", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = Slate900)
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                    Text("Вшивать метаданные", fontSize = 13.sp, color = Slate900)
                    Switch(checked = settings.embedMetadata, onCheckedChange = { onUpdate(settings.copy(embedMetadata = it)) })
                }
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                    Text("Вшивать обложку", fontSize = 13.sp, color = Slate900)
                    Switch(checked = settings.embedThumbnail, onCheckedChange = { onUpdate(settings.copy(embedThumbnail = it)) })
                }
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                    Text("Вшивать субтитры", fontSize = 13.sp, color = Slate900)
                    Switch(checked = settings.embedSubs, onCheckedChange = { onUpdate(settings.copy(embedSubs = it)) })
                }
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                    Text("Автообновление yt-dlp при ошибке 403", fontSize = 12.sp, color = Slate900, modifier = Modifier.weight(1f))
                    Switch(checked = settings.autoUpdateYtDlp, onCheckedChange = { onUpdate(settings.copy(autoUpdateYtDlp = it)) })
                }
                OutlinedTextField(
                    value = settings.customArgs,
                    onValueChange = { onUpdate(settings.copy(customArgs = it)) },
                    label = { Text("Общие флаги yt-dlp") },
                    singleLine = true,
                    shape = RoundedCornerShape(10.dp),
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedButton(
                    onClick = onUpdateEngine,
                    enabled = !isUpdatingEngine,
                    shape = RoundedCornerShape(10.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Text(if (isUpdatingEngine) "Обновление yt-dlp..." else "Обновить движок yt-dlp")
                }
                if (engineUpdateStatus.isNotBlank()) {
                    Text(engineUpdateStatus, fontSize = 11.sp, color = Slate500)
                }
            }
        }
    }
}

@Composable
private fun DiagnosticsTab(
    modifier: Modifier,
    hwInfo: HardwareInfo,
    checks: List<SelfCheckItem>,
    engineUpdateStatus: String,
    isUpdatingEngine: Boolean,
    ytDlpVersion: String,
    preferredClient: String,
    doctorReport: DoctorReport?,
    doctorRunning: Boolean,
    doctorProgress: String,
    onRunDoctor: () -> Unit,
    onApplyHwTune: () -> Unit,
    onRunSelfCheck: () -> Unit,
    onUpdateEngine: () -> Unit,
    onFixCheck: (String) -> Unit
) {
    val clipboard = LocalClipboardManager.current
    var reportCopied by remember(doctorReport) { mutableStateOf(false) }

    LazyColumn(
        modifier = modifier.fillMaxSize(),
        contentPadding = PaddingValues(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        item {
            SectionCard {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text("Агент автодиагностики", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = Slate900)
                    TagChip(
                        text = if (preferredClient.isBlank()) "Клиент: авто" else "Клиент: $preferredClient",
                        bg = Blue50,
                        fg = Blue600
                    )
                }
                Text(
                    "Проверяет сеть/VPN, подписку Mihomo, обновляет yt-dlp, подбирает рабочий клиент YouTube (android_vr / tv / ios / mweb) и запоминает его автоматически.",
                    fontSize = 11.sp,
                    color = Slate500
                )
                Text(
                    "yt-dlp: ${ytDlpVersion.ifBlank { "определяется..." }}",
                    fontSize = 11.sp,
                    fontFamily = FontFamily.Monospace,
                    color = Slate700
                )
                Button(
                    onClick = onRunDoctor,
                    enabled = !doctorRunning,
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(10.dp),
                    contentPadding = PaddingValues(vertical = 11.dp),
                    colors = ButtonDefaults.buttonColors(containerColor = Blue600)
                ) {
                    Text(
                        if (doctorRunning) "Выполняется диагностика..." else "Запустить диагностику и автолечение",
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        fontWeight = FontWeight.SemiBold
                    )
                }
                if (doctorRunning) {
                    LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
                    if (doctorProgress.isNotBlank()) {
                        Text(doctorProgress, fontSize = 11.sp, color = Blue600, fontWeight = FontWeight.Medium)
                    }
                }
                if (doctorReport != null) {
                    val okAll = doctorReport.learnedClient != null
                    Surface(
                        color = if (okAll) Green50 else Amber50,
                        shape = RoundedCornerShape(8.dp),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Text(
                            doctorReport.verdict,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = if (okAll) Green700 else Amber700,
                            modifier = Modifier.padding(10.dp)
                        )
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        doctorReport.steps.forEach { st ->
                            val stFg = when (st.status) {
                                "ok" -> Green700
                                "warn" -> Amber700
                                else -> Red700
                            }
                            val stBg = when (st.status) {
                                "ok" -> Green50
                                "warn" -> Amber50
                                else -> Red50
                            }
                            val stLabel = when (st.status) {
                                "ok" -> "OK"
                                "warn" -> "ВНИМ"
                                else -> "ОШИБКА"
                            }
                            Surface(
                                color = BgSurface,
                                shape = RoundedCornerShape(8.dp),
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Column(modifier = Modifier.padding(8.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        Text(st.title, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Slate900, modifier = Modifier.weight(1f))
                                        TagChip(text = stLabel, bg = stBg, fg = stFg)
                                    }
                                    Text(st.detail, fontSize = 11.sp, color = Slate700)
                                }
                            }
                        }
                    }
                    OutlinedButton(
                        onClick = {
                            clipboard.setText(AnnotatedString(doctorReport.fullReportText))
                            reportCopied = true
                        },
                        shape = RoundedCornerShape(10.dp),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Icon(Icons.Default.ContentCopy, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(6.dp))
                        Text(if (reportCopied) "Отчёт скопирован" else "Скопировать отчёт")
                    }
                }
            }
        }
        item {
            SectionCard {
                Text("Проверка устройства", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = Slate900)
                Text("CPU: ${hwInfo.cpuCores} ядер (${hwInfo.abis})", fontSize = 12.sp, color = Slate700)
                Text("ОЗУ: ${hwInfo.totalRamGb} ГБ · Свободно: ${hwInfo.freeDiskGb} ГБ", fontSize = 12.sp, color = Slate700)
                Text("Аппаратные кодеки: ${hwInfo.hwCodecs}", fontSize = 12.sp, color = Slate700)
                Text("Сеть: ${hwInfo.networkType} · Энергосбережение: ${if (hwInfo.batterySaver) "ВКЛ" else "выкл."}", fontSize = 12.sp, color = Slate700)
                Text(hwInfo.recHint, fontSize = 12.sp, color = Blue600, fontWeight = FontWeight.Medium)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(
                        onClick = onApplyHwTune,
                        modifier = Modifier.weight(1f),
                        shape = RoundedCornerShape(10.dp),
                        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 10.dp),
                        colors = ButtonDefaults.buttonColors(containerColor = Blue600)
                    ) {
                        Text("Оптимально", maxLines = 1, softWrap = false)
                    }
                    OutlinedButton(
                        onClick = onRunSelfCheck,
                        modifier = Modifier.weight(1f),
                        shape = RoundedCornerShape(10.dp),
                        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 10.dp)
                    ) {
                        Text("Проверить", maxLines = 1, softWrap = false)
                    }
                }
                OutlinedButton(
                    onClick = onUpdateEngine,
                    enabled = !isUpdatingEngine,
                    shape = RoundedCornerShape(10.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Text(if (isUpdatingEngine) "Обновление yt-dlp..." else "Обновить движок yt-dlp")
                }
                if (engineUpdateStatus.isNotBlank()) {
                    Text(engineUpdateStatus, fontSize = 11.sp, color = Slate500)
                }
            }
        }
        items(checks, key = { it.id }) { c ->
            val fg = when (c.severity) {
                CheckSeverity.OK -> Green700
                CheckSeverity.WARN -> Amber700
                CheckSeverity.ERROR -> Red700
            }
            val bg = when (c.severity) {
                CheckSeverity.OK -> Green50
                CheckSeverity.WARN -> Amber50
                CheckSeverity.ERROR -> Red50
            }
            SectionCard {
                Row(
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Text(c.name, fontSize = 13.sp, fontWeight = FontWeight.Bold, color = Slate900, modifier = Modifier.weight(1f))
                    TagChip(
                        text = when (c.severity) {
                            CheckSeverity.OK -> "OK"
                            CheckSeverity.WARN -> "Внимание"
                            CheckSeverity.ERROR -> "Ошибка"
                        },
                        bg = bg,
                        fg = fg
                    )
                }
                Text(c.detail, fontSize = 12.sp, color = Slate700)
                Text(c.fixInstruction, fontSize = 11.sp, color = Slate500)
                if (c.fixAction.isNotEmpty()) {
                    OutlinedButton(
                        onClick = { onFixCheck(c.fixAction) },
                        shape = RoundedCornerShape(8.dp),
                        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp)
                    ) {
                        Text("Исправить", fontSize = 12.sp)
                    }
                }
            }
        }
    }
}
