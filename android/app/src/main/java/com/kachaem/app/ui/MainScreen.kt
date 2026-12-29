package com.kachaem.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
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
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Layers
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.Button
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.kachaem.app.BuildConfig
import com.kachaem.app.core.AppUpdateInfo
import com.kachaem.app.core.MihomoManager
import com.kachaem.app.core.VideoDownloader
import com.kachaem.app.data.AppSettings
import com.kachaem.app.data.AppVersions
import com.kachaem.app.data.CheckSeverity
import com.kachaem.app.data.DownloadTask
import com.kachaem.app.data.HardwareInfo
import com.kachaem.app.data.ProfileItem
import com.kachaem.app.data.SelfCheckItem
import com.kachaem.app.data.TaskKind
import com.kachaem.app.data.TaskStatus

@Composable
fun MainScreen(
    settings: AppSettings,
    profiles: List<ProfileItem>,
    tasks: List<DownloadTask>,
    hwInfo: HardwareInfo,
    checks: List<SelfCheckItem>,
    mihomoState: MihomoManager.MihomoState,
    engineUpdateStatus: String,
    isUpdatingEngine: Boolean,
    availableAppUpdate: AppUpdateInfo?,
    appUpdateStatus: String,
    appUpdateProgress: Int,
    isCheckingAppUpdate: Boolean,
    onCheckAppUpdate: () -> Unit,
    onInstallAppUpdate: () -> Unit,
    onAddLink: (String) -> Unit,
    onStartStaged: () -> Unit,
    onRetryTask: (String) -> Unit,
    onRemoveTask: (String) -> Unit,
    onDisableProxy: () -> Unit,
    onSelectProfile: (String) -> Unit,
    onSaveProfile: (ProfileItem) -> Unit,
    onDeleteProfile: (String) -> Unit,
    onUpdateSettings: (AppSettings) -> Unit,
    onToggleMihomo: () -> Unit,
    onApplyHwTune: () -> Unit,
    onRunSelfCheck: () -> Unit,
    onUpdateEngine: () -> Unit,
    onFixCheck: (String) -> Unit
) {
    var tab by remember { mutableStateOf(0) }
    var urlInput by remember { mutableStateOf("") }
    var showProfileEditor by remember { mutableStateOf(false) }
    var editingProfile by remember { mutableStateOf<ProfileItem?>(null) }

    Scaffold(
        containerColor = Color(0xFFF4F6FA),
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
                        .padding(horizontal = 18.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            "Качаем",
                            fontSize = 18.sp,
                            fontWeight = FontWeight.Bold,
                            color = Color(0xFF0F172A),
                            maxLines = 1
                        )
                        Text(
                            "Android ${AppVersions.ANDROID_VERSION} · Win ${AppVersions.WINDOWS_VERSION} · CLI ${AppVersions.CLI_VERSION}",
                            fontSize = 11.sp,
                            color = Color(0xFF64748B),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    Text(
                        when {
                            mihomoState.running -> "Прокси: ВКЛ"
                            settings.proxyMode == "mihomo_sub" -> "Mihomo: выкл."
                            settings.proxyMode == "local" -> "Прокси: выкл."
                            else -> "Сеть: VPN/прямая"
                        },
                        fontSize = 11.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = if (mihomoState.running) Color(0xFF16A34A) else Color(0xFF64748B),
                        maxLines = 1
                    )
                }
                HorizontalDivider(color = Color(0xFFE2E8F0))
                if (availableAppUpdate != null) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(Color(0xFFEFF6FF))
                            .padding(horizontal = 16.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                "Доступно обновление ${availableAppUpdate.versionName}",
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
                                    "Установится поверх текущей версии"
                                },
                                fontSize = 11.sp,
                                color = Color(0xFF1D4ED8),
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
                            contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp)
                        ) {
                            Text(
                                if (appUpdateProgress in 0..99) "$appUpdateProgress%" else "Обновить",
                                fontSize = 12.sp,
                                maxLines = 1,
                                softWrap = false
                            )
                        }
                    }
                    HorizontalDivider(color = Color(0xFFBFDBFE))
                }
            }
        },
        bottomBar = {
            NavigationBar(containerColor = Color.White) {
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
                hasProxyConfigured = settings.proxyMode.isNotBlank(),
                onStartStaged = onStartStaged,
                onRetryTask = onRetryTask,
                onRemoveTask = onRemoveTask,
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
                engineUpdateStatus = engineUpdateStatus,
                isUpdatingEngine = isUpdatingEngine,
                availableAppUpdate = availableAppUpdate,
                appUpdateStatus = appUpdateStatus,
                appUpdateProgress = appUpdateProgress,
                isCheckingAppUpdate = isCheckingAppUpdate,
                onCheckAppUpdate = onCheckAppUpdate,
                onInstallAppUpdate = onInstallAppUpdate,
                onUpdate = onUpdateSettings,
                onToggleMihomo = onToggleMihomo,
                onUpdateEngine = onUpdateEngine
            )
            3 -> DiagnosticsTab(
                modifier = contentMod,
                hwInfo = hwInfo,
                checks = checks,
                engineUpdateStatus = engineUpdateStatus,
                isUpdatingEngine = isUpdatingEngine,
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
private fun QueueTab(
    modifier: Modifier,
    urlInput: String,
    onUrlChange: (String) -> Unit,
    onAdd: () -> Unit,
    tasks: List<DownloadTask>,
    hasProxyConfigured: Boolean,
    onStartStaged: () -> Unit,
    onRetryTask: (String) -> Unit,
    onRemoveTask: (String) -> Unit,
    onDisableProxy: () -> Unit
) {
    LazyColumn(
        modifier = modifier.fillMaxSize().padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        item {
            Card(colors = CardDefaults.cardColors(containerColor = Color.White), shape = RoundedCornerShape(14.dp)) {
                Column(modifier = Modifier.padding(14.dp)) {
                    Text("Видео или торрент (magnet / ссылка)", fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                    Spacer(Modifier.height(8.dp))
                    OutlinedTextField(
                        value = urlInput,
                        onValueChange = onUrlChange,
                        placeholder = { Text("https://... или magnet:?xt=...", fontSize = 13.sp) },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                    Spacer(Modifier.height(10.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Button(onClick = onAdd, modifier = Modifier.weight(1f)) {
                            Text("Разобрать и добавить", maxLines = 1, softWrap = false)
                        }
                        if (tasks.any { it.status == TaskStatus.STAGED }) {
                            OutlinedButton(
                                onClick = onStartStaged,
                                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp)
                            ) {
                                Icon(Icons.Default.PlayArrow, contentDescription = null)
                                Text("Старт", maxLines = 1, softWrap = false)
                            }
                        }
                    }
                }
            }
        }
        if (tasks.isEmpty()) {
            item {
                Card(colors = CardDefaults.cardColors(containerColor = Color.White), shape = RoundedCornerShape(14.dp)) {
                    Text(
                        "Очередь пуста. Вставьте ссылку или нажмите «Поделиться» в YouTube, браузере или торрент-сайте и выберите «Качаем».",
                        fontSize = 13.sp,
                        color = Color(0xFF64748B),
                        modifier = Modifier.padding(16.dp)
                    )
                }
            }
        } else {
            items(tasks, key = { it.id }) { task ->
                var showLog by remember(task.id) { mutableStateOf(false) }
                val isErr = task.status == TaskStatus.ERROR
                val isConnRefused = task.errorText.contains("Connection refused", ignoreCase = true) ||
                    task.errorText.contains("Errno 111", ignoreCase = true)

                Card(colors = CardDefaults.cardColors(containerColor = Color.White), shape = RoundedCornerShape(14.dp)) {
                    Column(modifier = Modifier.padding(14.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    if (task.kind == TaskKind.TORRENT) "ТОРРЕНТ · ${task.stageText}" else task.stageText,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = if (isErr) Color(0xFFDC2626) else MaterialTheme.colorScheme.primary
                                )
                                Text(
                                    task.title,
                                    fontSize = 14.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                            if (isErr || task.status == TaskStatus.CANCELLED) {
                                IconButton(onClick = { onRetryTask(task.id) }) {
                                    Icon(Icons.Default.Refresh, contentDescription = "Повторить", tint = MaterialTheme.colorScheme.primary)
                                }
                            }
                            IconButton(onClick = { onRemoveTask(task.id) }) {
                                Icon(Icons.Default.Delete, contentDescription = "Удалить", tint = Color(0xFF94A3B8))
                            }
                        }
                        Spacer(Modifier.height(6.dp))
                        LinearProgressIndicator(
                            progress = { (task.progress / 100f).coerceIn(0f, 1f) },
                            color = if (isErr) Color(0xFFDC2626) else MaterialTheme.colorScheme.primary,
                            modifier = Modifier.fillMaxWidth()
                        )
                        Spacer(Modifier.height(4.dp))
                        Text(
                            buildString {
                                append("${task.progress}%")
                                if (task.speedText.isNotBlank()) append(" · ${task.speedText}")
                                if (task.kind == TaskKind.TORRENT && task.peers > 0) append(" · пиров: ${task.peers}")
                            },
                            fontSize = 11.sp,
                            color = Color(0xFF64748B)
                        )
                        if (isErr && task.errorText.isNotBlank()) {
                            Spacer(Modifier.height(6.dp))
                            Text(
                                VideoDownloader.friendlyError(task.errorText),
                                fontSize = 12.sp,
                                color = Color(0xFF991B1B),
                                maxLines = 4,
                                overflow = TextOverflow.Ellipsis
                            )
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                modifier = Modifier.padding(top = 4.dp)
                            ) {
                                TextButton(
                                    onClick = { showLog = !showLog },
                                    contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)
                                ) {
                                    Text(if (showLog) "Скрыть лог" else "Показать лог", fontSize = 11.sp)
                                }
                                if (isConnRefused && hasProxyConfigured) {
                                    TextButton(
                                        onClick = onDisableProxy,
                                        contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)
                                    ) {
                                        Text("Отключить прокси", fontSize = 11.sp, color = Color(0xFFDC2626))
                                    }
                                }
                            }
                            if (showLog) {
                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .heightIn(max = 160.dp)
                                        .background(Color(0xFFF8FAFC), RoundedCornerShape(8.dp))
                                        .verticalScroll(rememberScrollState())
                                        .padding(8.dp)
                                ) {
                                    Text(
                                        task.errorText,
                                        fontSize = 10.sp,
                                        fontFamily = FontFamily.Monospace,
                                        color = Color(0xFF334155)
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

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
        modifier = modifier.fillMaxSize().padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        item {
            Button(
                onClick = onCreate,
                modifier = Modifier.fillMaxWidth(),
                contentPadding = PaddingValues(vertical = 12.dp)
            ) {
                Icon(Icons.Default.Add, contentDescription = null)
                Spacer(Modifier.width(6.dp))
                Text("Создать ручной профиль", maxLines = 1, softWrap = false, fontWeight = FontWeight.SemiBold)
            }
        }
        items(profiles, key = { it.id }) { p ->
            val selected = p.id == activeProfileId
            Card(
                colors = CardDefaults.cardColors(containerColor = if (selected) Color(0xFFEFF6FF) else Color.White),
                shape = RoundedCornerShape(14.dp),
                modifier = Modifier.fillMaxWidth().clickable { onSelect(p.id) }
            ) {
                Column(modifier = Modifier.padding(14.dp)) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween,
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(p.name, fontSize = 14.sp, fontWeight = FontWeight.Bold, color = Color(0xFF0F172A))
                            Text(
                                if (p.builtIn) "Встроенный" else "Ручной профиль",
                                fontSize = 10.sp,
                                color = if (p.builtIn) Color(0xFF64748B) else Color(0xFF2563EB)
                            )
                        }
                        if (selected) {
                            Text("Активен", fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF1D4ED8))
                        }
                    }
                    Spacer(Modifier.height(4.dp))
                    Text(
                        buildString {
                            if (p.audioOnly) {
                                append("Аудио (${p.audioFormat.uppercase()})")
                            } else {
                                append(if (p.targetHeight > 0) "${p.targetHeight}p" else "МАКС")
                                if (p.maxFps > 0) append(" ${p.maxFps}fps")
                                append(" · ${p.container.uppercase()}")
                                if (p.requireH264) append(" · H.264")
                            }
                            append(" · аудио: ${p.audioCodec.uppercase()}")
                            if (p.audioBitrate > 0) append(" ${p.audioBitrate}k")
                            if (p.maxBitrateKbps > 0) append(" · до ${p.maxBitrateKbps}k")
                            if (p.maxFileGb > 0.0) append(" · ≤ ${p.maxFileGb} ГБ")
                        },
                        fontSize = 12.sp,
                        color = Color(0xFF475569)
                    )
                    if (p.customArgs.isNotBlank()) {
                        Spacer(Modifier.height(2.dp))
                        Text(
                            "Флаги: ${p.customArgs}",
                            fontSize = 10.sp,
                            fontFamily = FontFamily.Monospace,
                            color = Color(0xFF475569),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    if (p.notes.isNotBlank()) {
                        Spacer(Modifier.height(4.dp))
                        Text(p.notes, fontSize = 11.sp, color = Color(0xFF64748B))
                    }
                    Spacer(Modifier.height(6.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        TextButton(
                            onClick = { onEdit(p) },
                            contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)
                        ) {
                            Icon(
                                if (p.builtIn) Icons.Default.ContentCopy else Icons.Default.Edit,
                                contentDescription = null,
                                modifier = Modifier.padding(end = 4.dp)
                            )
                            Text(if (p.builtIn) "Копировать как свой" else "Изменить", fontSize = 12.sp)
                        }
                        if (!p.builtIn) {
                            TextButton(
                                onClick = { onDelete(p.id) },
                                contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)
                            ) {
                                Icon(Icons.Default.Delete, contentDescription = null, tint = Color(0xFFDC2626), modifier = Modifier.padding(end = 4.dp))
                                Text("Удалить", fontSize = 12.sp, color = Color(0xFFDC2626))
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun SettingsTab(
    modifier: Modifier,
    settings: AppSettings,
    mihomoState: MihomoManager.MihomoState,
    engineUpdateStatus: String,
    isUpdatingEngine: Boolean,
    availableAppUpdate: AppUpdateInfo?,
    appUpdateStatus: String,
    appUpdateProgress: Int,
    isCheckingAppUpdate: Boolean,
    onCheckAppUpdate: () -> Unit,
    onInstallAppUpdate: () -> Unit,
    onUpdate: (AppSettings) -> Unit,
    onToggleMihomo: () -> Unit,
    onUpdateEngine: () -> Unit
) {
    LazyColumn(
        modifier = modifier.fillMaxSize().padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        item {
            Card(colors = CardDefaults.cardColors(containerColor = Color.White), shape = RoundedCornerShape(14.dp)) {
                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Обновление приложения", fontSize = 14.sp, fontWeight = FontWeight.Bold)
                    Text(
                        "Текущая версия: ${BuildConfig.VERSION_NAME} (код ${BuildConfig.VERSION_CODE}). Установка идёт поверх предыдущей без потери настроек.",
                        fontSize = 12.sp,
                        color = Color(0xFF475569)
                    )
                    if (appUpdateProgress in 0..100) {
                        LinearProgressIndicator(
                            progress = { (appUpdateProgress / 100f).coerceIn(0f, 1f) },
                            modifier = Modifier.fillMaxWidth()
                        )
                    }
                    if (appUpdateStatus.isNotBlank()) {
                        Text(appUpdateStatus, fontSize = 11.sp, color = Color(0xFF1D4ED8))
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(
                            onClick = onCheckAppUpdate,
                            enabled = !isCheckingAppUpdate && appUpdateProgress !in 0..99,
                            modifier = Modifier.weight(1f),
                            contentPadding = PaddingValues(horizontal = 10.dp, vertical = 10.dp)
                        ) {
                            Text(
                                if (isCheckingAppUpdate) "Проверка..." else "Проверить",
                                maxLines = 1,
                                softWrap = false
                            )
                        }
                        if (availableAppUpdate != null) {
                            Button(
                                onClick = onInstallAppUpdate,
                                enabled = appUpdateProgress !in 0..99,
                                modifier = Modifier.weight(1f),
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
                    OutlinedTextField(
                        value = settings.updateUrl,
                        onValueChange = { onUpdate(settings.copy(updateUrl = it)) },
                        label = { Text("Ссылка на update.json") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            }
        }
        item {
            Card(colors = CardDefaults.cardColors(containerColor = Color.White), shape = RoundedCornerShape(14.dp)) {
                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Сеть, VPN и прокси", fontSize = 14.sp, fontWeight = FontWeight.Bold)
                    val modes = listOf(
                        "" to "Прямое соединение / системный VPN (рекомендуется)",
                        "local" to "Локальный прокси (HTTP / SOCKS5)",
                        "mihomo_sub" to "Подписка Mihomo (локальный порт :7890)"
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
                                .padding(vertical = 2.dp)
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
                            Text(title, fontSize = 12.sp, modifier = Modifier.weight(1f))
                        }
                    }

                    if (settings.proxyMode == "local") {
                        OutlinedTextField(
                            value = settings.proxyUrl,
                            onValueChange = { onUpdate(settings.copy(proxyUrl = it)) },
                            label = { Text("Адрес прокси") },
                            placeholder = { Text("http://127.0.0.1:7890") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth()
                        )
                        Text(
                            "Перед скачиванием порт проверяется: если прокси не запущен, запрос идёт напрямую/через VPN без ошибки Errno 111.",
                            fontSize = 11.sp,
                            color = Color(0xFF64748B)
                        )
                    }

                    if (settings.proxyMode == "mihomo_sub") {
                        OutlinedTextField(
                            value = settings.subUrl,
                            onValueChange = { onUpdate(settings.copy(subUrl = it)) },
                            label = { Text("Ссылка на подписку Mihomo / Clash") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth()
                        )
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                            Text("Автозапуск/остановка с загрузками", fontSize = 13.sp, modifier = Modifier.weight(1f))
                            Switch(
                                checked = settings.autoMihomoLifecycle,
                                onCheckedChange = { onUpdate(settings.copy(autoMihomoLifecycle = it)) }
                            )
                        }
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                            Text("Фоновый поиск по кругу", fontSize = 13.sp, modifier = Modifier.weight(1f))
                            Switch(
                                checked = settings.bgProxySearch,
                                onCheckedChange = { onUpdate(settings.copy(bgProxySearch = it)) }
                            )
                        }
                        Text(
                            "Cookies принудительно отключены ради безопасности аккаунта.\nСтатус: ${mihomoState.statusText}",
                            fontSize = 11.sp,
                            color = Color(0xFFB45309)
                        )
                        OutlinedButton(onClick = onToggleMihomo) {
                            Text(if (mihomoState.running) "Остановить Mihomo" else "Запустить Mihomo")
                        }
                    }
                }
            }
        }
        item {
            Card(colors = CardDefaults.cardColors(containerColor = Color.White), shape = RoundedCornerShape(14.dp)) {
                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Общие параметры", fontSize = 14.sp, fontWeight = FontWeight.Bold)
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                        Text("Вшивать метаданные", fontSize = 13.sp)
                        Switch(checked = settings.embedMetadata, onCheckedChange = { onUpdate(settings.copy(embedMetadata = it)) })
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                        Text("Вшивать обложку", fontSize = 13.sp)
                        Switch(checked = settings.embedThumbnail, onCheckedChange = { onUpdate(settings.copy(embedThumbnail = it)) })
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                        Text("Вшивать субтитры", fontSize = 13.sp)
                        Switch(checked = settings.embedSubs, onCheckedChange = { onUpdate(settings.copy(embedSubs = it)) })
                    }
                    OutlinedTextField(
                        value = settings.customArgs,
                        onValueChange = { onUpdate(settings.copy(customArgs = it)) },
                        label = { Text("Общие флаги yt-dlp (для всех задач)") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedButton(onClick = onUpdateEngine, enabled = !isUpdatingEngine) {
                        Text(if (isUpdatingEngine) "Обновление yt-dlp..." else "Обновить yt-dlp")
                    }
                    if (engineUpdateStatus.isNotBlank()) {
                        Text(engineUpdateStatus, fontSize = 11.sp, color = Color(0xFF475569))
                    }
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
    onApplyHwTune: () -> Unit,
    onRunSelfCheck: () -> Unit,
    onUpdateEngine: () -> Unit,
    onFixCheck: (String) -> Unit
) {
    LazyColumn(
        modifier = modifier.fillMaxSize().padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        item {
            Card(colors = CardDefaults.cardColors(containerColor = Color.White), shape = RoundedCornerShape(14.dp)) {
                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text("Проверка устройства", fontSize = 14.sp, fontWeight = FontWeight.Bold)
                    Text("CPU: ${hwInfo.cpuCores} ядер (${hwInfo.abis})", fontSize = 12.sp, color = Color(0xFF334155))
                    Text("ОЗУ: ${hwInfo.totalRamGb} ГБ · Свободно: ${hwInfo.freeDiskGb} ГБ", fontSize = 12.sp, color = Color(0xFF334155))
                    Text("Аппаратные кодеки: ${hwInfo.hwCodecs}", fontSize = 12.sp, color = Color(0xFF334155))
                    Text("Сеть: ${hwInfo.networkType} · Энергосбережение: ${if (hwInfo.batterySaver) "ВКЛ" else "выкл."}", fontSize = 12.sp, color = Color(0xFF334155))
                    Text(hwInfo.recHint, fontSize = 12.sp, color = Color(0xFF1D4ED8), fontWeight = FontWeight.Medium)
                    Spacer(Modifier.height(4.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Button(onClick = onApplyHwTune, modifier = Modifier.weight(1f), contentPadding = PaddingValues(horizontal = 10.dp, vertical = 10.dp)) {
                            Text("Оптимально", maxLines = 1, softWrap = false)
                        }
                        OutlinedButton(onClick = onRunSelfCheck, modifier = Modifier.weight(1f), contentPadding = PaddingValues(horizontal = 10.dp, vertical = 10.dp)) {
                            Text("Проверить", maxLines = 1, softWrap = false)
                        }
                    }
                    OutlinedButton(onClick = onUpdateEngine, enabled = !isUpdatingEngine, modifier = Modifier.fillMaxWidth()) {
                        Text(if (isUpdatingEngine) "Обновление yt-dlp..." else "Обновить движок yt-dlp")
                    }
                    if (engineUpdateStatus.isNotBlank()) {
                        Text(engineUpdateStatus, fontSize = 11.sp, color = Color(0xFF475569))
                    }
                }
            }
        }
        items(checks, key = { it.id }) { c ->
            val color = when (c.severity) {
                CheckSeverity.OK -> Color(0xFF16A34A)
                CheckSeverity.WARN -> Color(0xFFD97706)
                CheckSeverity.ERROR -> Color(0xFFDC2626)
            }
            Card(colors = CardDefaults.cardColors(containerColor = Color.White), shape = RoundedCornerShape(14.dp)) {
                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Row(horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                        Text(c.name, fontSize = 13.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                        Text(
                            when (c.severity) {
                                CheckSeverity.OK -> "OK"
                                CheckSeverity.WARN -> "Внимание"
                                CheckSeverity.ERROR -> "Ошибка"
                            },
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = color
                        )
                    }
                    Text(c.detail, fontSize = 12.sp, color = Color(0xFF334155))
                    Text(c.fixInstruction, fontSize = 11.sp, color = Color(0xFF64748B))
                    if (c.fixAction.isNotEmpty()) {
                        Spacer(Modifier.height(4.dp))
                        OutlinedButton(onClick = { onFixCheck(c.fixAction) }) {
                            Text("Исправить")
                        }
                    }
                }
            }
        }
    }
}
