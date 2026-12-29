package com.kachaem.app.ui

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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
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
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.kachaem.app.data.AudioCodec
import com.kachaem.app.data.ProfileItem
import java.util.UUID

@Composable
fun ProfileEditorDialog(
    initial: ProfileItem?,
    onDismiss: () -> Unit,
    onSave: (ProfileItem) -> Unit
) {
    val isEditing = initial != null && !initial.builtIn
    var name by remember { mutableStateOf(initial?.let { if (it.builtIn) "${it.name} (копия)" else it.name } ?: "") }
    var audioOnly by remember { mutableStateOf(initial?.audioOnly ?: false) }
    var targetHeight by remember { mutableStateOf(initial?.targetHeight ?: 1080) }
    var maxFps by remember { mutableStateOf(initial?.maxFps ?: 30) }
    var container by remember { mutableStateOf(initial?.container ?: "mp4") }
    var requireH264 by remember { mutableStateOf(initial?.requireH264 ?: false) }
    var convertPolicy by remember { mutableStateOf(initial?.convertPolicy ?: "if_needed") }
    var tvMode by remember { mutableStateOf(initial?.tvMode ?: false) }
    var encoderMode by remember { mutableStateOf(initial?.encoderMode ?: "auto") }
    var cpuPreset by remember { mutableStateOf(initial?.cpuPreset ?: "veryfast") }
    var segFormat by remember { mutableStateOf(initial?.segFormat ?: "ts") }
    var audioFormat by remember { mutableStateOf(initial?.audioFormat ?: "mp3") }
    var audioCodec by remember { mutableStateOf(AudioCodec.fromId(initial?.audioCodec)) }
    var audioBitrate by remember { mutableStateOf(initial?.audioBitrate ?: 0) }
    var maxBitrateText by remember { mutableStateOf(if ((initial?.maxBitrateKbps ?: 0) > 0) initial!!.maxBitrateKbps.toString() else "") }
    var maxFileGbText by remember { mutableStateOf(if ((initial?.maxFileGb ?: 0.0) > 0.0) initial!!.maxFileGb.toString() else "") }
    var strictMaxSize by remember { mutableStateOf(initial?.strictMaxSize ?: false) }
    var customArgs by remember { mutableStateOf(initial?.customArgs ?: "") }
    var notes by remember { mutableStateOf(initial?.notes ?: "") }
    var nameError by remember { mutableStateOf(false) }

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
                .padding(horizontal = 16.dp, vertical = 20.dp)
        ) {
            Column(modifier = Modifier.padding(18.dp)) {
                Text(
                    if (isEditing) "Редактирование профиля" else "Новый ручной профиль",
                    fontSize = 17.sp,
                    fontWeight = FontWeight.Bold,
                    color = Color(0xFF0F172A)
                )
                Spacer(Modifier.height(2.dp))
                Text(
                    "Полная настройка видео, аудио, кодека и аргументов yt-dlp",
                    fontSize = 12.sp,
                    color = Color(0xFF64748B)
                )
                Spacer(Modifier.height(10.dp))
                HorizontalDivider(color = Color(0xFFE2E8F0))

                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = 470.dp)
                        .verticalScroll(rememberScrollState())
                        .padding(vertical = 10.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    OutlinedTextField(
                        value = name,
                        onValueChange = {
                            name = it
                            if (it.isNotBlank()) nameError = false
                        },
                        isError = nameError,
                        label = { Text("Название профиля *") },
                        placeholder = { Text("Например: Смартфон 720p AAC 128k") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )

                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween,
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text("Только аудио", fontSize = 13.sp, fontWeight = FontWeight.Medium)
                            Text("Извлекать только звуковую дорожку", fontSize = 11.sp, color = Color(0xFF64748B))
                        }
                        Switch(
                            checked = audioOnly,
                            onCheckedChange = {
                                audioOnly = it
                                if (it && container != "mp3" && container != "m4a") {
                                    container = "mp3"
                                } else if (!it && (container == "mp3" || container == "m4a")) {
                                    container = "mp4"
                                }
                            }
                        )
                    }

                    if (audioOnly) {
                        EditorDropdown(
                            label = "Формат аудиофайла",
                            current = audioFormat.uppercase(),
                            options = listOf("mp3" to "MP3", "m4a" to "M4A", "opus" to "Opus"),
                            onSelect = {
                                audioFormat = it
                                container = if (it == "opus") "mkv" else it
                            }
                        )
                    } else {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Box(modifier = Modifier.weight(1f)) {
                                EditorDropdown(
                                    label = "Разрешение",
                                    current = if (targetHeight == 0) "Макс (авто)" else "${targetHeight}p",
                                    options = listOf(
                                        "0" to "Макс (авто)",
                                        "2160" to "2160p (4K)",
                                        "1440" to "1440p (2K)",
                                        "1080" to "1080p (FHD)",
                                        "720" to "720p (HD)",
                                        "480" to "480p",
                                        "360" to "360p"
                                    ),
                                    onSelect = { targetHeight = it.toIntOrNull() ?: 1080 }
                                )
                            }
                            Box(modifier = Modifier.weight(1f)) {
                                EditorDropdown(
                                    label = "Макс. FPS",
                                    current = if (maxFps == 0) "Авто" else "$maxFps fps",
                                    options = listOf("0" to "Авто", "60" to "60 fps", "30" to "30 fps", "24" to "24 fps"),
                                    onSelect = { maxFps = it.toIntOrNull() ?: 0 }
                                )
                            }
                        }

                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Box(modifier = Modifier.weight(1f)) {
                                EditorDropdown(
                                    label = "Контейнер",
                                    current = container.uppercase(),
                                    options = listOf("mp4" to "MP4", "mkv" to "MKV"),
                                    onSelect = { container = it }
                                )
                            }
                            Box(modifier = Modifier.weight(1f)) {
                                val polLabel = when (convertPolicy) {
                                    "never" -> "Без перекода"
                                    "always" -> "Всегда"
                                    else -> "По условию"
                                }
                                EditorDropdown(
                                    label = "Перекодирование",
                                    current = polLabel,
                                    options = listOf(
                                        "never" to "Без перекода",
                                        "if_needed" to "По условию",
                                        "always" to "Всегда перекодировать"
                                    ),
                                    onSelect = { convertPolicy = it }
                                )
                            }
                        }

                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween,
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Text("Предпочитать H.264 (avc1, без HDR)", fontSize = 13.sp, modifier = Modifier.weight(1f))
                            Switch(checked = requireH264, onCheckedChange = { requireH264 = it })
                        }

                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween,
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Text("Режим ТВ-совместимости", fontSize = 13.sp, modifier = Modifier.weight(1f))
                            Switch(checked = tvMode, onCheckedChange = { tvMode = it })
                        }

                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Box(modifier = Modifier.weight(1f)) {
                                EditorDropdown(
                                    label = "Энкодер (ПК/авто)",
                                    current = encoderMode.uppercase(),
                                    options = listOf(
                                        "auto" to "AUTO",
                                        "cpu" to "CPU (x264)",
                                        "nvenc" to "NVENC",
                                        "amf" to "AMF",
                                        "qsv" to "QSV"
                                    ),
                                    onSelect = { encoderMode = it }
                                )
                            }
                            Box(modifier = Modifier.weight(1f)) {
                                EditorDropdown(
                                    label = "Пресет CPU",
                                    current = cpuPreset,
                                    options = listOf(
                                        "ultrafast" to "ultrafast",
                                        "superfast" to "superfast",
                                        "veryfast" to "veryfast",
                                        "faster" to "faster",
                                        "fast" to "fast",
                                        "medium" to "medium",
                                        "slow" to "slow"
                                    ),
                                    onSelect = { cpuPreset = it }
                                )
                            }
                        }

                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Box(modifier = Modifier.weight(1f)) {
                                EditorDropdown(
                                    label = "Сегменты (ПК)",
                                    current = when (segFormat) {
                                        "none" -> "Нет"
                                        "mp4" -> "MP4"
                                        else -> "TS"
                                    },
                                    options = listOf("none" to "Нет", "ts" to "TS", "mp4" to "MP4"),
                                    onSelect = { segFormat = it }
                                )
                            }
                            Box(modifier = Modifier.weight(1f)) {
                                OutlinedTextField(
                                    value = maxBitrateText,
                                    onValueChange = { maxBitrateText = it.filter(Char::isDigit) },
                                    label = { Text("Битрейт кбит/с", fontSize = 11.sp) },
                                    placeholder = { Text("0 = авто", fontSize = 11.sp) },
                                    singleLine = true,
                                    modifier = Modifier.fillMaxWidth()
                                )
                            }
                        }
                    }

                    HorizontalDivider(color = Color(0xFFE2E8F0))
                    Text("Аудиодорожка", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.primary)

                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Box(modifier = Modifier.weight(1f)) {
                            EditorDropdown(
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
                            val brOpts = audioCodec.bitrates().map { it.toString() to if (it == 0) "Авто" else "$it кбит/с" }
                            EditorDropdown(
                                label = "Битрейт аудио",
                                current = if (audioBitrate == 0) "Авто" else "$audioBitrate кбит/с",
                                options = brOpts,
                                onSelect = { audioBitrate = it.toIntOrNull() ?: 0 }
                            )
                        }
                    }

                    HorizontalDivider(color = Color(0xFFE2E8F0))
                    Text("Ограничения и дополнительно", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.primary)

                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        OutlinedTextField(
                            value = maxFileGbText,
                            onValueChange = { maxFileGbText = it.replace(',', '.').filter { ch -> ch.isDigit() || ch == '.' } },
                            label = { Text("Лимит файла, ГБ", fontSize = 11.sp) },
                            placeholder = { Text("0 = без лимита", fontSize = 11.sp) },
                            singleLine = true,
                            modifier = Modifier.weight(1f)
                        )
                        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.weight(1f)) {
                            Switch(checked = strictMaxSize, onCheckedChange = { strictMaxSize = it })
                            Text("Строгий лимит", fontSize = 12.sp, maxLines = 1, modifier = Modifier.padding(start = 6.dp))
                        }
                    }

                    OutlinedTextField(
                        value = customArgs,
                        onValueChange = { customArgs = it },
                        label = { Text("Свои флаги yt-dlp") },
                        placeholder = { Text("Например: --write-auto-subs --sub-langs ru") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )

                    OutlinedTextField(
                        value = notes,
                        onValueChange = { notes = it },
                        label = { Text("Заметка / описание") },
                        placeholder = { Text("Краткое описание назначения профиля") },
                        maxLines = 2,
                        modifier = Modifier.fillMaxWidth()
                    )
                }

                HorizontalDivider(color = Color(0xFFE2E8F0))
                Spacer(Modifier.height(10.dp))
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    OutlinedButton(
                        onClick = onDismiss,
                        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 10.dp),
                        modifier = Modifier.weight(1f)
                    ) {
                        Text("Отмена", maxLines = 1, softWrap = false)
                    }
                    Button(
                        onClick = {
                            val cleanName = name.trim()
                            if (cleanName.isEmpty()) {
                                nameError = true
                                return@Button
                            }
                            val maxGb = maxFileGbText.toDoubleOrNull()?.coerceAtLeast(0.0) ?: 0.0
                            val maxBr = maxBitrateText.toIntOrNull()?.coerceAtLeast(0) ?: 0
                            val autoNote = if (audioOnly) {
                                "Аудио ${audioFormat.uppercase()}${if (audioBitrate > 0) " ${audioBitrate}k" else ""}"
                            } else {
                                "${if (targetHeight > 0) "${targetHeight}p" else "МАКС"} · ${if (maxFps > 0) "${maxFps}fps" else "авто FPS"} · ${container.uppercase()} · аудио ${audioCodec.id.uppercase()}"
                            }
                            onSave(
                                ProfileItem(
                                    id = if (isEditing) initial!!.id else "custom_${UUID.randomUUID().toString().take(6)}",
                                    name = cleanName,
                                    builtIn = false,
                                    targetHeight = if (audioOnly) 0 else targetHeight,
                                    maxFps = if (audioOnly) 0 else maxFps,
                                    requireH264 = if (audioOnly) false else requireH264,
                                    container = if (audioOnly) (if (audioFormat == "opus") "mkv" else audioFormat) else container,
                                    convertPolicy = if (audioOnly) "never" else convertPolicy,
                                    tvMode = !audioOnly && tvMode,
                                    encoderMode = encoderMode,
                                    cpuPreset = cpuPreset,
                                    segFormat = segFormat,
                                    maxBitrateKbps = maxBr,
                                    strictMaxSize = strictMaxSize || maxGb > 0.0,
                                    audioOnly = audioOnly,
                                    audioFormat = audioFormat,
                                    audioCodec = audioCodec.id,
                                    audioBitrate = audioBitrate,
                                    maxFileGb = maxGb,
                                    customArgs = customArgs.trim(),
                                    notes = notes.trim().ifBlank { autoNote }
                                )
                            )
                        },
                        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 10.dp),
                        modifier = Modifier.weight(1.3f)
                    ) {
                        Text(if (isEditing) "Сохранить" else "Создать", maxLines = 1, softWrap = false)
                    }
                }
            }
        }
    }
}

@Composable
private fun EditorDropdown(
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
