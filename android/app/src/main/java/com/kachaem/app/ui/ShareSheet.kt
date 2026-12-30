package com.kachaem.app.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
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
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.PlayArrow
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
import androidx.compose.material3.RadioButton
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.kachaem.app.core.rememberVideoThumbnail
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
    val thumbnailUrl: String = "",
    val channel: String = "",
    val uploader: String = "",
    val uploadDate: String = "",
    val playlistTitle: String = "",
    val videoId: String = "",
    val streams: List<StreamOption> = emptyList(),
    val torrentFiles: List<TorrentFileItem> = emptyList(),
    val errorMessage: String? = null
)

@OptIn(ExperimentalLayoutApi::class)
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
    // Manual stream mode state
    var selectedStreamId by remember(payload.source, payload.streams) { mutableStateOf("") }
    var wantConvert by remember(payload.source) { mutableStateOf(false) }
    val activeProfile = profiles.firstOrNull { it.id == initialProfileId } ?: profiles.first()
    var container by remember(selectedStreamId) { mutableStateOf(activeProfile.container.ifBlank { "mp4" }) }
    var videoMode by remember(selectedStreamId) { mutableStateOf(VideoMode.COPY_VIDEO_REENCODE_AUDIO) }
    var audioCodec by remember(selectedStreamId) { mutableStateOf(AudioCodec.AAC) }
    var audioBitrate by remember(selectedStreamId) { mutableStateOf(0) }

    val thumbBitmap = if (payload.kind == TaskKind.VIDEO) rememberVideoThumbnail(payload.thumbnailUrl) else null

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
                .padding(horizontal = 14.dp, vertical = 14.dp)
        ) {
            Column(modifier = Modifier.padding(14.dp)) {
                // Header (with video thumbnail background when available)
                if (payload.kind == TaskKind.VIDEO && thumbBitmap != null) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(102.dp)
                            .clip(RoundedCornerShape(12.dp))
                    ) {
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
                                    Brush.verticalGradient(
                                        colors = listOf(
                                            Color(0xB30F172A),
                                            Color(0xE60F172A)
                                        )
                                    )
                                )
                        )
                        Column(
                            modifier = Modifier
                                .align(Alignment.BottomStart)
                                .padding(12.dp),
                            verticalArrangement = Arrangement.spacedBy(2.dp)
                        ) {
                            Text(
                                text = listOfNotNull(
                                    payload.channel.takeIf { it.isNotBlank() },
                                    payload.uploadDate.takeIf { it.length >= 8 }?.let {
                                        val d = it.filter { c -> c.isDigit() }
                                        if (d.length >= 8) "${d.substring(0, 4)}.${d.substring(4, 6)}.${d.substring(6, 8)}" else it
                                    }
                                ).joinToString(" · ").ifBlank { "Выбор профиля или потока" },
                                fontSize = 11.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = Color(0xFF93C5FD),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            Text(
                                text = payload.title,
                                fontSize = 14.sp,
                                fontWeight = FontWeight.Bold,
                                color = Color.White,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }
                } else {
                    Text(
                        text = if (payload.kind == TaskKind.TORRENT) "Торрент (Android)" else "Выбор профиля или потока",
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
                }

                Spacer(Modifier.height(10.dp))

                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f, fill = false)
                        .verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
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
                        LazyColumn(
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(max = 260.dp)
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
                                    Text(
                                        payload.errorMessage,
                                        fontSize = 11.sp,
                                        color = Color(0xFF7F1D1D)
                                    )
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
                                                    Text("Повторить", fontSize = 11.sp, maxLines = 1)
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
                                                    Text("Другой сервер", fontSize = 11.sp, maxLines = 1)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Section 1: One-tap launch by profile (auto applies all profile rules!)
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text(
                                "Запуск по профилю (в одно нажатие):",
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Bold,
                                color = Color(0xFF0F172A)
                            )
                            FlowRow(
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                                verticalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                profiles.forEach { p ->
                                    val isDefault = p.id == initialProfileId
                                    Surface(
                                        color = if (isDefault) Color(0xFFEFF6FF) else Color(0xFFF8FAFC),
                                        shape = RoundedCornerShape(10.dp),
                                        border = BorderStroke(
                                            width = if (isDefault) 1.5.dp else 1.dp,
                                            color = if (isDefault) Color(0xFF2563EB) else Color(0xFFE2E8F0)
                                        ),
                                        modifier = Modifier.clickable {
                                            val vm = if (p.convertPolicy == "always") VideoMode.REENCODE_VIDEO.id else VideoMode.COPY_ALL.id
                                            onConfirm(p.id, p.container, vm, p.audioCodec, p.audioBitrate, "", emptyList(), true)
                                        }
                                    ) {
                                        Row(
                                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(5.dp)
                                        ) {
                                            Icon(
                                                Icons.Default.PlayArrow,
                                                contentDescription = null,
                                                tint = if (isDefault) Color(0xFF2563EB) else Color(0xFF64748B),
                                                modifier = Modifier.size(15.dp)
                                            )
                                            Column {
                                                Text(
                                                    p.name,
                                                    fontSize = 11.sp,
                                                    fontWeight = if (isDefault) FontWeight.Bold else FontWeight.SemiBold,
                                                    color = Color(0xFF0F172A),
                                                    maxLines = 1,
                                                    overflow = TextOverflow.Ellipsis
                                                )
                                                Text(
                                                    buildString {
                                                        if (p.audioOnly) {
                                                            append("Аудио ${p.audioFormat.uppercase()}")
                                                        } else {
                                                            append(if (p.targetHeight > 0) "${p.targetHeight}p" else "МАКС")
                                                            append(" · ${p.container.uppercase()}")
                                                        }
                                                    },
                                                    fontSize = 10.sp,
                                                    color = Color(0xFF64748B)
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Section 2: Manual stream list
                        if (payload.streams.isNotEmpty()) {
                            HorizontalDivider(color = Color(0xFFE2E8F0))
                            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Text(
                                        "Ручной выбор потока (${payload.streams.size}):",
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.Bold,
                                        color = Color(0xFF0F172A)
                                    )
                                    if (selectedStreamId.isNotBlank()) {
                                        Text(
                                            "Сбросить",
                                            fontSize = 11.sp,
                                            color = Color(0xFF2563EB),
                                            modifier = Modifier.clickable {
                                                selectedStreamId = ""
                                                wantConvert = false
                                            }
                                        )
                                    }
                                }

                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .heightIn(max = 210.dp)
                                        .background(Color(0xFFF8FAFC), RoundedCornerShape(10.dp))
                                        .verticalScroll(rememberScrollState())
                                        .padding(6.dp),
                                    verticalArrangement = Arrangement.spacedBy(4.dp)
                                ) {
                                    payload.streams.forEach { st ->
                                        val selected = selectedStreamId == st.formatId
                                        Surface(
                                            color = if (selected) Color(0xFFEFF6FF) else Color.White,
                                            shape = RoundedCornerShape(8.dp),
                                            border = BorderStroke(
                                                width = if (selected) 1.5.dp else 1.dp,
                                                color = if (selected) Color(0xFF2563EB) else Color(0xFFE2E8F0)
                                            ),
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .clickable { selectedStreamId = st.formatId }
                                        ) {
                                            Row(
                                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp),
                                                verticalAlignment = Alignment.CenterVertically,
                                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                                            ) {
                                                Column(modifier = Modifier.weight(1f)) {
                                                    Text(
                                                        st.label,
                                                        fontSize = 12.sp,
                                                        fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                                                        color = Color(0xFF0F172A),
                                                        maxLines = 1,
                                                        overflow = TextOverflow.Ellipsis
                                                    )
                                                    Text(
                                                        "ID: ${st.formatId} · ${if (st.vCodec == "none") "только аудио" else st.vCodec.substringBefore('.')} / ${if (st.aCodec == "none") "без звука" else st.aCodec.substringBefore('.')}",
                                                        fontSize = 10.sp,
                                                        color = Color(0xFF64748B),
                                                        maxLines = 1,
                                                        overflow = TextOverflow.Ellipsis
                                                    )
                                                }
                                                if (selected) {
                                                    Icon(
                                                        Icons.Default.CheckCircle,
                                                        contentDescription = null,
                                                        tint = Color(0xFF2563EB),
                                                        modifier = Modifier.size(18.dp)
                                                    )
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Section 3: Ask about conversion ONLY when a specific stream is chosen
                        if (selectedStreamId.isNotBlank()) {
                            Surface(
                                color = Color(0xFFF8FAFC),
                                shape = RoundedCornerShape(10.dp),
                                border = BorderStroke(1.dp, Color(0xFFCBD5E1)),
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Column(
                                    modifier = Modifier.padding(10.dp),
                                    verticalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    Text(
                                        "Конвертировать видео после скачивания?",
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.Bold,
                                        color = Color(0xFF0F172A)
                                    )
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        modifier = Modifier.fillMaxWidth().clickable { wantConvert = false }
                                    ) {
                                        RadioButton(selected = !wantConvert, onClick = { wantConvert = false })
                                        Text("Нет, скачать как есть (без перекодирования)", fontSize = 12.sp, color = Color(0xFF0F172A))
                                    }
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        modifier = Modifier.fillMaxWidth().clickable { wantConvert = true }
                                    ) {
                                        RadioButton(selected = wantConvert, onClick = { wantConvert = true })
                                        Text("Да, сконвертировать с параметрами", fontSize = 12.sp, color = Color(0xFF0F172A))
                                    }

                                    if (wantConvert) {
                                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                            Box(modifier = Modifier.weight(1f)) {
                                                CompactDropdown(
                                                    label = "Контейнер",
                                                    current = container.uppercase(),
                                                    options = listOf("mp4" to "MP4", "mkv" to "MKV", "mp3" to "MP3", "m4a" to "M4A"),
                                                    onSelect = { container = it }
                                                )
                                            }
                                            Box(modifier = Modifier.weight(1f)) {
                                                CompactDropdown(
                                                    label = "Режим видео",
                                                    current = videoMode.shortLabel,
                                                    options = listOf(
                                                        VideoMode.COPY_VIDEO_REENCODE_AUDIO.id to VideoMode.COPY_VIDEO_REENCODE_AUDIO.label,
                                                        VideoMode.REENCODE_VIDEO.id to VideoMode.REENCODE_VIDEO.label
                                                    ),
                                                    onSelect = { videoMode = VideoMode.fromId(it) }
                                                )
                                            }
                                        }
                                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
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
                                            Box(modifier = Modifier.weight(1f)) {
                                                val brOpts = audioCodec.bitrates().map { it to if (it == 0) "Авто" else "$it кбит/с" }
                                                CompactDropdown(
                                                    label = "Битрейт аудио",
                                                    current = if (audioBitrate == 0) "Авто" else "$audioBitrate кбит/с",
                                                    options = brOpts.map { it.first.toString() to it.second },
                                                    onSelect = { audioBitrate = it.toIntOrNull() ?: 0 }
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Spacer(Modifier.height(10.dp))

                if (payload.kind == TaskKind.TORRENT) {
                    Button(
                        onClick = {
                            val selFiles = fileChecked.filter { it.value }.keys.sorted()
                            onConfirm(initialProfileId, activeProfile.container, VideoMode.COPY_ALL.id, AudioCodec.AUTO.id, 0, "", selFiles, true)
                        },
                        enabled = !payload.loading,
                        shape = RoundedCornerShape(10.dp),
                        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 11.dp),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Text("Скачать торрент", maxLines = 1, fontWeight = FontWeight.SemiBold)
                    }
                } else if (selectedStreamId.isNotBlank()) {
                    val effMode = if (wantConvert) videoMode.id else VideoMode.COPY_ALL.id
                    val effAudio = if (wantConvert) audioCodec.id else AudioCodec.AUTO.id
                    val effBr = if (wantConvert) audioBitrate else 0
                    val effCont = if (wantConvert) container else {
                        payload.streams.firstOrNull { it.formatId == selectedStreamId }?.ext ?: activeProfile.container
                    }
                    Button(
                        onClick = {
                            onConfirm(initialProfileId, effCont, effMode, effAudio, effBr, selectedStreamId, emptyList(), true)
                        },
                        enabled = !payload.loading,
                        shape = RoundedCornerShape(10.dp),
                        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 11.dp),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Text("Скачать выбранный поток", maxLines = 1, fontWeight = FontWeight.SemiBold)
                    }
                }

                Spacer(Modifier.height(6.dp))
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
                        Text("Отмена", maxLines = 1)
                    }
                    if (payload.kind == TaskKind.VIDEO && selectedStreamId.isNotBlank()) {
                        val effMode = if (wantConvert) videoMode.id else VideoMode.COPY_ALL.id
                        val effAudio = if (wantConvert) audioCodec.id else AudioCodec.AUTO.id
                        val effBr = if (wantConvert) audioBitrate else 0
                        val effCont = if (wantConvert) container else {
                            payload.streams.firstOrNull { it.formatId == selectedStreamId }?.ext ?: activeProfile.container
                        }
                        OutlinedButton(
                            onClick = {
                                onConfirm(initialProfileId, effCont, effMode, effAudio, effBr, selectedStreamId, emptyList(), false)
                            },
                            enabled = !payload.loading,
                            shape = RoundedCornerShape(10.dp),
                            contentPadding = PaddingValues(horizontal = 12.dp, vertical = 9.dp),
                            modifier = Modifier.weight(1f)
                        ) {
                            Text("В пакет", maxLines = 1)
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
                .background(Color.White, RoundedCornerShape(8.dp))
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
