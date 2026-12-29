package com.kachaem.app.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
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
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.SwapHoriz
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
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
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.kachaem.app.data.AudioCodec
import com.kachaem.app.data.ProfileItem
import com.kachaem.app.data.StreamOption
import com.kachaem.app.data.TaskKind
import com.kachaem.app.data.TorrentFileItem
import com.kachaem.app.data.VideoMode

data class IncomingPayload(
    val source: String,
    val kind: TaskKind,
    val loading: Boolean = true,
    val loadingStatus: String = "Анализ ссылки...",
    val title: String = "Анализ ссылки...",
    val streams: List<StreamOption> = emptyList(),
    val torrentFiles: List<TorrentFileItem> = emptyList(),
    val errorMessage: String? = null
)

@Composable
fun ShareSheetDialog(
    payload: IncomingPayload,
    profiles: List<ProfileItem>,
    initialProfileId: String,
    showSwitchServer: Boolean = false,
    onRetry: (() -> Unit)? = null,
    onSwitchServerAndRetry: (() -> Unit)? = null,
    onDismiss: () -> Unit,
    onConfirm: (
        profileId: String,
        container: String,
        videoMode: String,
        audioCodec: String,
        audioBitrate: Int,
        selectedFormatId: String,
        selectedTorrentFiles: List<Int>,
        startImmediately: Boolean
    ) -> Unit
) {
    var profileId by remember { mutableStateOf(initialProfileId) }
    val activeProfile = profiles.firstOrNull { it.id == profileId } ?: profiles.first()
    var container by remember(profileId) { mutableStateOf(activeProfile.container) }
    var videoMode by remember(profileId) {
        mutableStateOf(
            if (activeProfile.convertPolicy == "always") VideoMode.REENCODE_VIDEO else VideoMode.COPY_ALL
        )
    }
    var audioCodec by remember(profileId) { mutableStateOf(AudioCodec.fromId(activeProfile.audioCodec)) }
    var audioBitrate by remember(profileId) { mutableStateOf(activeProfile.audioBitrate) }
    var selectedStreamId by remember { mutableStateOf("") }

    val fileChecked = remember(payload.torrentFiles) {
        mutableStateMapOf<Int, Boolean>().apply {
            payload.torrentFiles.forEach { put(it.index, it.selected) }
        }
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Surface(
            shape = RoundedCornerShape(18.dp),
            color = Color.White,
            tonalElevation = 4.dp,
            modifier = Modifier
                .fillMaxWidth()
                .statusBarsPadding()
                .navigationBarsPadding()
                .padding(horizontal = 14.dp, vertical = 16.dp)
        ) {
            Column(modifier = Modifier.padding(16.dp)) {
                Text(
                    text = if (payload.kind == TaskKind.TORRENT) "Торрент (Android)" else "Ссылка на видео",
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.primary
                )
                Spacer(Modifier.height(3.dp))
                Text(
                    text = payload.title,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.Bold,
                    color = Color(0xFF0F172A),
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
                Spacer(Modifier.height(10.dp))

                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f, fill = false)
                        .verticalScroll(rememberScrollState())
                ) {
                    if (payload.loading) {
                        Row(
                            modifier = Modifier.fillMaxWidth().padding(vertical = 24.dp),
                            horizontalArrangement = Arrangement.Center,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            CircularProgressIndicator(strokeWidth = 2.5.dp, modifier = Modifier.size(22.dp))
                            Spacer(Modifier.width(12.dp))
                            Text(
                                payload.loadingStatus.ifBlank {
                                    if (payload.kind == TaskKind.TORRENT) "Читаю список файлов торрента..." else "Получаю доступные потоки..."
                                },
                                fontSize = 12.sp,
                                color = Color(0xFF475569),
                                maxLines = 3,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f, fill = false)
                            )
                        }
                    } else if (payload.kind == TaskKind.TORRENT) {
                        Text(
                            "Выберите файлы для загрузки (${fileChecked.values.count { it }}/${payload.torrentFiles.size}):",
                            fontSize = 12.sp,
                            color = Color(0xFF475569)
                        )
                        Spacer(Modifier.height(6.dp))
                        LazyColumn(
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(max = 240.dp)
                                .background(Color(0xFFF8FAFC), RoundedCornerShape(10.dp))
                                .padding(6.dp)
                        ) {
                            items(payload.torrentFiles) { f ->
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clickable { fileChecked[f.index] = !(fileChecked[f.index] ?: true) }
                                        .padding(vertical = 4.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Checkbox(
                                        checked = fileChecked[f.index] ?: true,
                                        onCheckedChange = { fileChecked[f.index] = it }
                                    )
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(f.path, fontSize = 12.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                        if (f.sizeBytes > 0L) {
                                            Text(
                                                String.format("%.1f МБ", f.sizeBytes / (1024.0 * 1024.0)),
                                                fontSize = 11.sp,
                                                color = Color(0xFF64748B)
                                            )
                                        }
                                    }
                                }
                                HorizontalDivider(color = Color(0xFFE2E8F0))
                            }
                        }
                    } else {
                        if (!payload.errorMessage.isNullOrBlank()) {
                            Surface(
                                color = Color(0xFFFEF2F2),
                                shape = RoundedCornerShape(10.dp),
                                border = BorderStroke(1.dp, Color(0xFFFECACA)),
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Column(
                                    modifier = Modifier.padding(10.dp),
                                    verticalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    Text(
                                        "Не удалось прочитать потоки",
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.Bold,
                                        color = Color(0xFFDC2626)
                                    )
                                    Box(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .heightIn(max = 100.dp)
                                            .verticalScroll(rememberScrollState())
                                    ) {
                                        Text(
                                            payload.errorMessage,
                                            fontSize = 11.sp,
                                            color = Color(0xFF7F1D1D)
                                        )
                                    }
                                    if (onRetry != null || (showSwitchServer && onSwitchServerAndRetry != null)) {
                                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                            if (onRetry != null) {
                                                OutlinedButton(
                                                    onClick = onRetry,
                                                    shape = RoundedCornerShape(8.dp),
                                                    contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp),
                                                    modifier = Modifier.weight(1f)
                                                ) {
                                                    Icon(Icons.Default.Refresh, contentDescription = null, modifier = Modifier.size(14.dp))
                                                    Spacer(Modifier.width(4.dp))
                                                    Text("Повторить", fontSize = 11.sp, maxLines = 1, softWrap = false)
                                                }
                                            }
                                            if (showSwitchServer && onSwitchServerAndRetry != null) {
                                                OutlinedButton(
                                                    onClick = onSwitchServerAndRetry,
                                                    shape = RoundedCornerShape(8.dp),
                                                    contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp),
                                                    modifier = Modifier.weight(1f)
                                                ) {
                                                    Icon(Icons.Default.SwapHoriz, contentDescription = null, modifier = Modifier.size(14.dp))
                                                    Spacer(Modifier.width(4.dp))
                                                    Text("Другой сервер", fontSize = 11.sp, maxLines = 1, softWrap = false)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            Spacer(Modifier.height(10.dp))
                        }

                        CompactDropdown(
                            label = "Профиль",
                            current = activeProfile.name,
                            options = profiles.map { it.id to it.name },
                            onSelect = { profileId = it }
                        )
                        Spacer(Modifier.height(8.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Box(modifier = Modifier.weight(1f)) {
                                CompactDropdown(
                                    label = "Контейнер",
                                    current = container.uppercase(),
                                    options = listOf("mkv" to "MKV", "mp4" to "MP4", "mp3" to "MP3", "m4a" to "M4A"),
                                    onSelect = { container = it }
                                )
                            }
                            Box(modifier = Modifier.weight(1f)) {
                                CompactDropdown(
                                    label = "Аудиокодек",
                                    current = audioCodec.id.uppercase(),
                                    options = AudioCodec.entries.map { it.id to it.label },
                                    onSelect = {
                                        audioCodec = AudioCodec.fromId(it)
                                        audioBitrate = 0
                                    }
                                )
                            }
                        }
                        Spacer(Modifier.height(8.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Box(modifier = Modifier.weight(1f)) {
                                val brOpts = audioCodec.bitrates().map { it to if (it == 0) "Авто" else "$it кбит/с" }
                                CompactDropdown(
                                    label = "Битрейт аудио",
                                    current = if (audioBitrate == 0) "Авто" else "$audioBitrate кбит/с",
                                    options = brOpts.map { it.first.toString() to it.second },
                                    onSelect = { audioBitrate = it.toIntOrNull() ?: 0 }
                                )
                            }
                            Box(modifier = Modifier.weight(1f)) {
                                CompactDropdown(
                                    label = "Режим обработки",
                                    current = videoMode.shortLabel,
                                    options = VideoMode.entries.map { it.id to it.label },
                                    onSelect = { videoMode = VideoMode.fromId(it) }
                                )
                            }
                        }
                        if (payload.streams.isNotEmpty()) {
                            Spacer(Modifier.height(8.dp))
                            val curLabel = payload.streams.firstOrNull { it.formatId == selectedStreamId }?.label ?: "Авто по профилю"
                            CompactDropdown(
                                label = "Поток (${payload.streams.size})",
                                current = curLabel,
                                options = listOf("" to "Авто по профилю") + payload.streams.map { it.formatId to it.label },
                                onSelect = { selectedStreamId = it }
                            )
                        }
                    }
                }

                Spacer(Modifier.height(12.dp))
                Button(
                    onClick = {
                        val selFiles = fileChecked.filter { it.value }.keys.sorted()
                        onConfirm(profileId, container, videoMode.id, audioCodec.id, audioBitrate, selectedStreamId, selFiles, true)
                    },
                    enabled = !payload.loading,
                    shape = RoundedCornerShape(10.dp),
                    contentPadding = PaddingValues(horizontal = 16.dp, vertical = 11.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Text(
                        if (payload.kind == TaskKind.TORRENT) "Скачать торрент" else "Скачать сейчас",
                        maxLines = 1,
                        softWrap = false,
                        fontWeight = FontWeight.SemiBold
                    )
                }
                Spacer(Modifier.height(8.dp))
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    OutlinedButton(
                        onClick = onDismiss,
                        shape = RoundedCornerShape(10.dp),
                        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 9.dp),
                        modifier = Modifier.weight(1f)
                    ) {
                        Text("Отмена", maxLines = 1, softWrap = false)
                    }

                    if (payload.kind == TaskKind.VIDEO) {
                        OutlinedButton(
                            onClick = {
                                onConfirm(profileId, container, videoMode.id, audioCodec.id, audioBitrate, selectedStreamId, emptyList(), false)
                            },
                            enabled = !payload.loading,
                            shape = RoundedCornerShape(10.dp),
                            contentPadding = PaddingValues(horizontal = 12.dp, vertical = 9.dp),
                            modifier = Modifier.weight(1f)
                        ) {
                            Text("В пакет", maxLines = 1, softWrap = false)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun CompactDropdown(
    label: String,
    current: String,
    options: List<Pair<String, String>>,
    onSelect: (String) -> Unit
) {
    var expanded by remember { mutableStateOf(false) }
    Column(modifier = Modifier.fillMaxWidth()) {
        Text(label, fontSize = 11.sp, color = Color(0xFF64748B), maxLines = 1, overflow = TextOverflow.Ellipsis)
        Spacer(Modifier.height(2.dp))
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .background(Color(0xFFF8FAFC), RoundedCornerShape(8.dp))
                .clickable { expanded = true }
                .padding(horizontal = 10.dp, vertical = 9.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(current, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                Icon(Icons.Default.ArrowDropDown, contentDescription = null, tint = Color(0xFF64748B))
            }
            DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
                options.forEach { (value, text) ->
                    DropdownMenuItem(
                        text = { Text(text, fontSize = 13.sp) },
                        onClick = {
                            onSelect(value)
                            expanded = false
                        }
                    )
                }
            }
        }
    }
}
