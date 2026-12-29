package com.kachaem.app.core

import com.kachaem.app.data.TorrentFileItem
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import org.libtorrent4j.Priority
import org.libtorrent4j.SessionManager
import org.libtorrent4j.TorrentHandle
import org.libtorrent4j.TorrentInfo
import org.libtorrent4j.TorrentStatus
import java.io.File
import java.util.concurrent.ConcurrentHashMap

/**
 * Real BitTorrent engine powered by libtorrent4j (Android ONLY).
 * Supports magnet: URIs, .torrent files, metadata inspection, selective file download,
 * pause/resume/cancel, and real-time progress/speed/peers callbacks.
 */
object TorrentEngine {
    private val session = SessionManager()
    private val handles = ConcurrentHashMap<String, TorrentHandle>()

    @Volatile
    private var started = false

    val isReady: Boolean
        get() = started

    fun ensureStarted() {
        if (!started) {
            synchronized(this) {
                if (!started) {
                    runCatching {
                        session.start()
                        started = true
                    }
                }
            }
        }
    }

    suspend fun inspectSource(
        source: String,
        tempDir: File
    ): Pair<String, List<TorrentFileItem>> = withContext(Dispatchers.IO) {
        ensureStarted()
        if (!tempDir.exists()) tempDir.mkdirs()

        val info: TorrentInfo? = if (source.startsWith("magnet:", ignoreCase = true)) {
            val rawBytes = runCatching {
                session.fetchMagnet(source, 25, tempDir)
            }.getOrNull()
            if (rawBytes != null && rawBytes.isNotEmpty()) {
                runCatching { TorrentInfo.bdecode(rawBytes) }.getOrNull()
            } else null
        } else {
            val f = File(source)
            if (f.exists()) runCatching { TorrentInfo(f) }.getOrNull() else null
        }

        if (info == null) {
            return@withContext Pair(
                extractMagnetDisplayName(source),
                listOf(TorrentFileItem(0, "Все файлы торрента (метаданные загрузятся при старте)", 0L, true))
            )
        }

        val storage = info.files()
        val files = mutableListOf<TorrentFileItem>()
        for (i in 0 until storage.numFiles()) {
            files.add(
                TorrentFileItem(
                    index = i,
                    path = storage.filePath(i),
                    sizeBytes = storage.fileSize(i),
                    selected = true
                )
            )
        }
        Pair(info.name().ifBlank { extractMagnetDisplayName(source) }, files)
    }

    suspend fun download(
        taskId: String,
        source: String,
        saveDir: File,
        selectedFileIndices: List<Int>,
        isPaused: () -> Boolean,
        isCancelled: () -> Boolean,
        onProgress: (progress: Int, speedText: String, peers: Int, stage: String) -> Unit
    ): Result<String> = withContext(Dispatchers.IO) {
        try {
            ensureStarted()
            if (!saveDir.exists()) saveDir.mkdirs()
            onProgress(0, "", 0, "Подключение к пирам...")

            val info: TorrentInfo = if (source.startsWith("magnet:", ignoreCase = true)) {
                val rawBytes = session.fetchMagnet(source, 45, saveDir)
                if (rawBytes != null && rawBytes.isNotEmpty()) {
                    TorrentInfo.bdecode(rawBytes)
                } else {
                    return@withContext Result.failure(IllegalStateException("Не удалось получить метаданные по magnet-ссылке"))
                }
            } else {
                val f = File(source)
                if (!f.exists()) return@withContext Result.failure(IllegalStateException("Файл .torrent не найден"))
                TorrentInfo(f)
            }

            session.download(info, saveDir)
            val handle: TorrentHandle? = session.find(info.infoHash())
            if (handle == null || !handle.isValid) {
                return@withContext Result.failure(IllegalStateException("Не удалось добавить торрент в сессию"))
            }
            handles[taskId] = handle

            // Apply selective file priorities
            val ti = handle.torrentFile()
            if (ti != null && selectedFileIndices.isNotEmpty()) {
                val count = ti.numFiles()
                val priorities = Array(count) { idx ->
                    if (selectedFileIndices.contains(idx)) Priority.DEFAULT else Priority.IGNORE
                }
                handle.prioritizeFiles(priorities)
            }

            while (!isCancelled()) {
                val st = handle.status()
                if (isPaused()) {
                    handle.pause()
                    onProgress((st.progress() * 100f).toInt(), "Пауза", st.numPeers(), "Пауза")
                    delay(800)
                    continue
                } else {
                    handle.resume()
                }

                val pct = (st.progress() * 100f).toInt().coerceIn(0, 100)
                val speedMb = st.downloadRate() / (1024.0 * 1024.0)
                val spdTxt = if (speedMb >= 0.1) String.format("%.1f МБ/с", speedMb) else "${st.downloadRate() / 1024} КБ/с"
                onProgress(pct, spdTxt, st.numPeers(), if (pct < 100) "Торрент" else "Готово")

                val state = st.state()
                if (state == TorrentStatus.State.FINISHED || state == TorrentStatus.State.SEEDING || pct >= 100) {
                    handles.remove(taskId)
                    return@withContext Result.success(saveDir.absolutePath)
                }
                delay(750)
            }

            session.remove(handle)
            handles.remove(taskId)
            Result.failure(InterruptedException("Загрузка отменена"))
        } catch (e: Exception) {
            handles.remove(taskId)
            Result.failure(e)
        }
    }

    fun cancel(taskId: String) {
        handles.remove(taskId)?.let { h ->
            runCatching { if (h.isValid) session.remove(h) }
        }
    }

    fun stopAll() {
        runCatching {
            if (started) {
                session.stop()
                started = false
            }
        }
    }

    private fun extractMagnetDisplayName(uri: String): String {
        val match = Regex("dn=([^&]+)").find(uri) ?: return "Торрент-загрузка"
        return runCatching { java.net.URLDecoder.decode(match.groupValues[1], "UTF-8") }
            .getOrDefault("Торрент-загрузка")
    }
}
