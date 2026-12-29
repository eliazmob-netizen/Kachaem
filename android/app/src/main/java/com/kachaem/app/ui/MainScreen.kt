package com.kachaem.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Build
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Layers
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.kachaem.app.core.MihomoManager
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
    onAddLink: (String) -> Unit,
    onStartStaged: () -> Unit,
    onRemoveTask: (String) -> Unit,
    onSelectProfile: (String) -> Unit,
    onUpdateSettings: (AppSettings) -> Unit,
    onToggleMihomo: () -> Unit,
    onApplyHwTune: () -> Unit,
    onRunSelfCheck: () -> Unit,
    onFixCheck: (String) -> Unit
) {
    var tab by remember { mutableStateOf(0) }
    var urlInput by remember { mutableStateOf("") }

    Scaffold(
        containerColor = Color(0xFFF4F6FA),
        topBar = {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(Color.White)
                    .padding(horizontal = 18.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Column {
                    Text("Качаем", fontSize = 18.sp, fontWeight = FontWeight.Bold, color = Color(0xFF0F172A))
                    Text(
                        "Android ${AppVersions.ANDROID_VERSION} · Win ${AppVersions.WINDOWS_VERSION} · CLI ${AppVersions.CLI_VERSION}",
                        fontSize = 11.sp,
                        color = Color(0xFF64748B)
                    )
                }
                Text(
                    if (mihomoState.running) "Mihomo: ВКЛ" else "Mihomo: выкл.",
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = if (mihomoState.running) Color(0xFF16A34A) else Color(0xFF64748B)
                )
            }
        },
        bottomBar = {
            NavigationBar(containerColor = Color.White) {
                NavigationBarItem(
                    selected = tab == 0,
                    onClick = { tab = 0 },
                    icon = { Icon(Icons.Default.Download, contentDescription = null) },
                    label = { Text("Загрузки") }
                )
                NavigationBarItem(
                    selected = tab == 1,
                    onClick = { tab = 1 },
                    icon = { Icon(Icons.Default.Layers, contentDescription = null) },
                    label = { Text("Профили") }
                )
                NavigationBarItem(
                    selected = tab == 2,
                    onClick = { tab = 2 },
                    icon = { Icon(Icons.Default.Settings, contentDescription = null) },
                    label = { Text("Настройки") }
                )
                NavigationBarItem(
                    selected = tab == 3,
                    onClick = { tab = 3 },
                    icon = { Icon(Icons.Default.Build, contentDescription = null) },
                    label = { Text("Проверка") }
                )
            }
        }
    ) { padding ->
        when (tab) {
            0 -> QueueTab(
                modifier = Modifier.padding(padding),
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
                onStartStaged = onStartStaged,
                onRemoveTask = onRemoveTask
            )
            1 -> ProfilesTab(
                modifier = Modifier.padding(padding),
                profiles = profiles,
                activeProfileId = settings.activeProfile,
                onSelect = onSelectProfile
            )
            2 -> SettingsTab(
                modifier = Modifier.padding(padding),
                settings = settings,
                mihomoState = mihomoState,
                onUpdate = onUpdateSettings,
                onToggleMihomo = onToggleMihomo
            )
            3 -> DiagnosticsTab(
                modifier = Modifier.padding(padding),
                hwInfo = hwInfo,
                checks = checks,
                onApplyHwTune = onApplyHwTune,
                onRunSelfCheck = onRunSelfCheck,
                onFixCheck = onFixCheck
            )
        }
    }
}

@Composable
private fun QueueTab(
    modifier: Modifier,
    urlInput: String,
    onUrlChange: (String) -> Unit,
    onAdd: () -> Unit,
    tasks: List<DownloadTask>,
    onStartStaged: () -> Unit,
    onRemoveTask: (String) -> Unit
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
                            Text("Разобрать и добавить")
                        }
                        if (tasks.any { it.status == TaskStatus.STAGED }) {
                            OutlinedButton(onClick = onStartStaged) {
                                Icon(Icons.Default.PlayArrow, contentDescription = null)
                                Text("Старт пакета")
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
                Card(colors = CardDefaults.cardColors(containerColor = Color.White), shape = RoundedCornerShape(14.dp)) {
                    Column(modifier = Modifier.padding(14.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    if (task.kind == TaskKind.TORRENT) "ТОРРЕНТ · ${task.stageText}" else task.stageText,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = if (task.status == TaskStatus.ERROR) Color(0xFFDC2626) else MaterialTheme.colorScheme.primary
                                )
                                Text(task.title, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            }
                            IconButton(onClick = { onRemoveTask(task.id) }) {
                                Icon(Icons.Default.Delete, contentDescription = "Удалить", tint = Color(0xFF94A3B8))
                            }
                        }
                        Spacer(Modifier.height(6.dp))
                        LinearProgressIndicator(
                            progress = { (task.progress / 100f).coerceIn(0f, 1f) },
                            modifier = Modifier.fillMaxWidth()
                        )
                        Spacer(Modifier.height(4.dp))
                        Text(
                            buildString {
                                append("${task.progress}%")
                                if (task.speedText.isNotBlank()) append(" · ${task.speedText}")
                                if (task.kind == TaskKind.TORRENT && task.peers > 0) append(" · пиров: ${task.peers}")
                                if (task.errorText.isNotBlank()) append(" · ${task.errorText}")
                            },
                            fontSize = 11.sp,
                            color = Color(0xFF64748B)
                        )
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
    onSelect: (String) -> Unit
) {
    LazyColumn(
        modifier = modifier.fillMaxSize().padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        items(profiles, key = { it.id }) { p ->
            val selected = p.id == activeProfileId
            Card(
                colors = CardDefaults.cardColors(containerColor = if (selected) Color(0xFFEFF6FF) else Color.White),
                shape = RoundedCornerShape(14.dp),
                modifier = Modifier.fillMaxWidth().clickable { onSelect(p.id) }
            ) {
                Column(modifier = Modifier.padding(14.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                        Text(p.name, fontSize = 14.sp, fontWeight = FontWeight.Bold, color = Color(0xFF0F172A))
                        if (selected) {
                            Text("Активен", fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF1D4ED8))
                        }
                    }
                    Spacer(Modifier.height(4.dp))
                    Text(
                        "${if (p.audioOnly) "Аудио" else if (p.targetHeight > 0) "${p.targetHeight}p" else "МАКС"} · ${p.container.uppercase()} · аудио: ${p.audioCodec.uppercase()}${if (p.audioBitrate > 0) " ${p.audioBitrate}k" else ""}",
                        fontSize = 12.sp,
                        color = Color(0xFF475569)
                    )
                    if (p.notes.isNotBlank()) {
                        Spacer(Modifier.height(4.dp))
                        Text(p.notes, fontSize = 11.sp, color = Color(0xFF64748B))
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
    onUpdate: (AppSettings) -> Unit,
    onToggleMihomo: () -> Unit
) {
    LazyColumn(
        modifier = modifier.fillMaxSize().padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        item {
            Card(colors = CardDefaults.cardColors(containerColor = Color.White), shape = RoundedCornerShape(14.dp)) {
                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text("Mihomo и прокси", fontSize = 14.sp, fontWeight = FontWeight.Bold)
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                        Text("Использовать подписку Mihomo", fontSize = 13.sp, modifier = Modifier.weight(1f))
                        Switch(
                            checked = settings.proxyMode == "mihomo_sub",
                            onCheckedChange = { enabled ->
                                onUpdate(
                                    settings.copy(
                                        proxyMode = if (enabled) "mihomo_sub" else "",
                                        cookieMode = if (enabled) "none" else settings.cookieMode
                                    )
                                )
                            }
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
    onApplyHwTune: () -> Unit,
    onRunSelfCheck: () -> Unit,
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
                        Button(onClick = onApplyHwTune) { Text("Применить оптимально") }
                        OutlinedButton(onClick = onRunSelfCheck) { Text("Проверить") }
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
                        Text(c.name, fontSize = 13.sp, fontWeight = FontWeight.Bold)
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
