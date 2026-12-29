package com.kachaem.app.core

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import com.kachaem.app.data.AppSettings
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URI
import java.net.URL
import java.net.URLEncoder
import java.util.concurrent.atomic.AtomicInteger

/**
 * Manages the REAL embedded Mihomo core (`libmihomo.so` packaged in jniLibs):
 * - Downloads Clash/Mihomo subscription YAML (with cached fallback)
 * - Uses `select` group YT_ACTIVE + REST controller on 127.0.0.1:9090
 * - Probes nodes specifically against YouTube (`https://www.youtube.com/generate_204`)
 * - Automatically cycles through servers until one actually works for the requested video stream
 * - Auto-starts BEFORE probing links AND BEFORE downloading the queue, auto-stops after work
 * - Enforces cookies OFF whenever proxyMode == "mihomo_sub"
 */
object MihomoManager {
    private const val DEFAULT_MIHOMO_HOST = "127.0.0.1"
    private const val DEFAULT_MIHOMO_PORT = 7890
    private const val DEFAULT_API_PORT = 9090
    private const val DEFAULT_MIHOMO_URL = "http://127.0.0.1:7890"
    private const val API_BASE = "http://127.0.0.1:9090"
    private const val GROUP_NAME = "YT_ACTIVE"
    private const val YOUTUBE_TEST_URL = "https://www.youtube.com/generate_204"

    data class MihomoState(
        val running: Boolean = false,
        val reachable: Boolean = false,
        val embeddedAvailable: Boolean = false,
        val activeNode: String = "—",
        val nodeIndex: Int = 0,
        val nodeCount: Int = 0,
        val statusText: String = "Остановлен",
        val autoManaged: Boolean = false
    )

    private val _state = MutableStateFlow(MihomoState())
    val state: StateFlow<MihomoState> = _state.asStateFlow()

    private val lifecycleMutex = Mutex()
    private val activeLeases = AtomicInteger(0)

    @Volatile
    private var process: Process? = null

    @Volatile
    private var candidateNodes: List<String> = emptyList()

    @Volatile
    private var lastGoodNode: String? = null

    @Volatile
    private var currentNodeIdx: Int = -1

    fun isSystemVpnActive(context: Context): Boolean {
        return runCatching {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                ?: return@runCatching false
            val net = cm.activeNetwork ?: return@runCatching false
            val caps = cm.getNetworkCapabilities(net) ?: return@runCatching false
            caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
        }.getOrDefault(false)
    }

    fun parseHostPort(rawUrl: String): Pair<String, Int>? {
        val trimmed = rawUrl.trim()
        if (trimmed.isEmpty()) return null
        val normalized = if (trimmed.contains("://")) trimmed else "http://$trimmed"
        return runCatching {
            val uri = URI(normalized)
            val host = uri.host ?: return null
            val port = when {
                uri.port > 0 -> uri.port
                uri.scheme.equals("https", true) -> 443
                uri.scheme.startsWith("socks", true) -> 1080
                else -> 80
            }
            host to port
        }.getOrNull()
    }

    fun isPortOpen(host: String, port: Int, timeoutMs: Int = 350): Boolean {
        return runCatching {
            Socket().use { socket ->
                socket.connect(InetSocketAddress(host, port), timeoutMs)
                true
            }
        }.getOrDefault(false)
    }

    fun findMihomoBinary(context: Context): File? {
        val bin = File(context.applicationInfo.nativeLibraryDir, "libmihomo.so")
        return bin.takeIf { it.exists() && it.canExecute() }
    }

    fun checkLocalProxyReachable(settings: AppSettings): Boolean {
        return when (settings.proxyMode) {
            "mihomo_sub" -> isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_MIHOMO_PORT)
            "local" -> {
                val hp = parseHostPort(settings.proxyUrl) ?: return false
                isPortOpen(hp.first, hp.second)
            }
            else -> false
        }
    }

    private fun extractYamlTopSection(rawYaml: String, sectionName: String): String {
        val lines = rawYaml.replace("\r\n", "\n").replace("\r", "\n").split("\n")
        val collected = mutableListOf<String>()
        var inSection = false
        for (ln in lines) {
            if (!inSection) {
                if (ln.matches(Regex("^${Regex.escape(sectionName)}\\s*:.*$"))) {
                    inSection = true
                    collected.add(ln)
                }
            } else {
                if (ln.isNotBlank() && !ln.startsWith(" ") && !ln.startsWith("\t") && !ln.startsWith("#")) {
                    break
                }
                collected.add(ln)
            }
        }
        return collected.joinToString("\n").trimEnd()
    }

    private fun downloadSubscriptionYaml(subUrl: String): String {
        var current = subUrl.trim()
        repeat(6) {
            val conn = (URL(current).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = true
                connectTimeout = 12000
                readTimeout = 20000
                setRequestProperty("User-Agent", "clash.meta/1.19")
            }
            val code = conn.responseCode
            if (code in listOf(301, 302, 303, 307, 308)) {
                val next = conn.getHeaderField("Location")
                conn.disconnect()
                if (next.isNullOrBlank()) throw IllegalStateException("Пустой redirect подписки ($code)")
                current = next
            } else if (code in 200..299) {
                val body = conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
                conn.disconnect()
                return body.removePrefix("\uFEFF")
            } else {
                conn.disconnect()
                throw IllegalStateException("Ошибка загрузки подписки (HTTP $code)")
            }
        }
        throw IllegalStateException("Слишком много перенаправлений подписки")
    }

    private fun buildConfigYaml(rawSubYaml: String): String {
        val proxiesBlock = extractYamlTopSection(rawSubYaml, "proxies")
        val providersBlock = extractYamlTopSection(rawSubYaml, "proxy-providers")
        if (proxiesBlock.isBlank() && providersBlock.isBlank()) {
            throw IllegalStateException("В подписке нет блока proxies: или proxy-providers: (нужен Clash/Mihomo YAML)")
        }
        return buildString {
            appendLine("mixed-port: $DEFAULT_MIHOMO_PORT")
            appendLine("allow-lan: false")
            appendLine("mode: rule")
            appendLine("log-level: warning")
            appendLine("ipv6: false")
            appendLine("unified-delay: true")
            appendLine("external-controller: 127.0.0.1:$DEFAULT_API_PORT")
            appendLine()
            appendLine("dns:")
            appendLine("  enable: true")
            appendLine("  ipv6: false")
            appendLine("  enhanced-mode: normal")
            appendLine("  default-nameserver:")
            appendLine("    - 77.88.8.8")
            appendLine("    - 1.1.1.1")
            appendLine("    - 8.8.8.8")
            appendLine("  nameserver:")
            appendLine("    - 77.88.8.8")
            appendLine("    - 1.1.1.1")
            appendLine("    - 8.8.8.8")
            appendLine()
            if (proxiesBlock.isNotBlank()) {
                appendLine(proxiesBlock)
                appendLine()
            }
            if (providersBlock.isNotBlank()) {
                appendLine(providersBlock)
                appendLine()
            }
            appendLine("proxy-groups:")
            appendLine("  - name: $GROUP_NAME")
            appendLine("    type: select")
            appendLine("    include-all: true")
            appendLine()
            appendLine("rules:")
            appendLine("  - MATCH,$GROUP_NAME")
        }
    }

    private fun apiRequest(method: String, path: String, jsonBody: String? = null, timeoutMs: Int = 4500): String? {
        return runCatching {
            val conn = (URL("$API_BASE$path").openConnection() as HttpURLConnection).apply {
                requestMethod = method
                connectTimeout = timeoutMs
                readTimeout = timeoutMs
                if (jsonBody != null) {
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json")
                }
            }
            if (jsonBody != null) {
                conn.outputStream.use { it.write(jsonBody.toByteArray(Charsets.UTF_8)) }
            }
            val code = conn.responseCode
            val text = if (code in 200..299) {
                conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            } else {
                null
            }
            conn.disconnect()
            text
        }.getOrNull()
    }

    private fun refreshNodesList(): List<String> {
        val raw = apiRequest("GET", "/proxies/$GROUP_NAME", timeoutMs = 4000) ?: return emptyList()
        val all = runCatching {
            val j = JSONObject(raw)
            val arr: JSONArray = j.optJSONArray("all") ?: JSONArray()
            buildList {
                for (i in 0 until arr.length()) {
                    val name = arr.optString(i, "").trim()
                    if (name.isNotBlank() && !name.equals("DIRECT", true) && !name.equals("REJECT", true) && name != GROUP_NAME) {
                        add(name)
                    }
                }
            }
        }.getOrDefault(emptyList())
        if (all.isNotEmpty()) {
            // Keep last known good node at the front!
            val ordered = if (lastGoodNode != null && all.contains(lastGoodNode)) {
                listOf(lastGoodNode!!) + all.filterNot { it == lastGoodNode }
            } else {
                all
            }
            candidateNodes = ordered
        }
        return candidateNodes
    }

    private fun probeNodeDelay(nodeName: String, timeoutMs: Int = 3500): Int? {
        val encNode = URLEncoder.encode(nodeName, "UTF-8").replace("+", "%20")
        val encUrl = URLEncoder.encode(YOUTUBE_TEST_URL, "UTF-8")
        val raw = apiRequest("GET", "/proxies/$encNode/delay?timeout=$timeoutMs&url=$encUrl", timeoutMs = timeoutMs + 1000)
            ?: return null
        return runCatching {
            val delay = JSONObject(raw).optInt("delay", 0)
            if (delay > 0) delay else null
        }.getOrNull()
    }

    private fun switchToNode(nodeName: String, index: Int, total: Int, statusHint: String = ""): Boolean {
        val body = JSONObject().put("name", nodeName).toString()
        val ok = runCatching {
            val conn = (URL("$API_BASE/proxies/$GROUP_NAME").openConnection() as HttpURLConnection).apply {
                requestMethod = "PUT"
                connectTimeout = 3000
                readTimeout = 3000
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
            }
            conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            val code = conn.responseCode
            conn.disconnect()
            code in 200..299
        }.getOrDefault(false)
        if (ok) {
            currentNodeIdx = index
            _state.value = _state.value.copy(
                running = true,
                reachable = true,
                activeNode = nodeName,
                nodeIndex = index + 1,
                nodeCount = total,
                statusText = statusHint.ifBlank { "Сервер ${index + 1}/$total: $nodeName (cookies выкл.)" }
            )
        }
        return ok
    }

    /**
     * Tests candidate nodes against YouTube and sorts working ones fastest-first.
     */
    suspend fun selectFastestWorkingNode(limitToTest: Int = 10): String? = withContext(Dispatchers.IO) {
        val nodes = refreshNodesList()
        if (nodes.isEmpty()) return@withContext null
        val scored = mutableListOf<Pair<String, Int>>()
        val toProbe = nodes.take(limitToTest)
        _state.value = _state.value.copy(
            nodeCount = nodes.size,
            statusText = "Проверяю серверы для YouTube (0/${toProbe.size})..."
        )
        toProbe.forEachIndexed { idx, name ->
            val d = probeNodeDelay(name, 3000)
            if (d != null) {
                scored.add(name to d)
                _state.value = _state.value.copy(
                    statusText = "Найден рабочий: $name (${d} мс) · ${idx + 1}/${toProbe.size}"
                )
            }
        }
        if (scored.isEmpty()) {
            // Fall back to first node anyway and let caller cycle through all nodes
            switchToNode(nodes.first(), 0, nodes.size, "Сервер 1/${nodes.size}: ${nodes.first()} (пинг не ответил)")
            return@withContext nodes.first()
        }
        val sortedFast = scored.sortedBy { it.second }.map { it.first }
        val rest = nodes.filterNot { sortedFast.contains(it) }
        candidateNodes = sortedFast + rest
        val best = candidateNodes.first()
        val bestMs = scored.minByOrNull { it.second }?.second ?: 0
        switchToNode(best, 0, candidateNodes.size, "Лучший: $best (${bestMs} мс, cookies выкл.)")
        lastGoodNode = best
        best
    }

    /**
     * Cycles to the next server in the subscription for video-stream failover.
     */
    suspend fun switchToNextNode(reason: String = "повтор через другой сервер"): String? = withContext(Dispatchers.IO) {
        val nodes = if (candidateNodes.isNotEmpty()) candidateNodes else refreshNodesList()
        if (nodes.isEmpty()) return@withContext null
        val nextIdx = (currentNodeIdx + 1) % nodes.size
        val node = nodes[nextIdx]
        switchToNode(node, nextIdx, nodes.size, "Сервер ${nextIdx + 1}/${nodes.size}: $node ($reason)")
        node
    }

    fun markCurrentNodeGood() {
        val n = _state.value.activeNode
        if (n.isNotBlank() && n != "—") {
            lastGoodNode = n
        }
    }

    fun maxFailoverAttempts(): Int {
        return candidateNodes.size.coerceIn(1, 8)
    }

    private fun startEmbeddedProcessLocked(context: Context, settings: AppSettings, autoManaged: Boolean): Boolean {
        val hasBin = findMihomoBinary(context) != null
        if (isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_MIHOMO_PORT)) {
            val nodes = if (isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_API_PORT)) refreshNodesList() else emptyList()
            _state.value = MihomoState(
                running = true,
                reachable = true,
                embeddedAvailable = hasBin,
                activeNode = lastGoodNode ?: nodes.firstOrNull() ?: "127.0.0.1:$DEFAULT_MIHOMO_PORT",
                nodeCount = nodes.size,
                statusText = if (process?.isAlive == true) {
                    "Mihomo запущен (${nodes.size} серв., cookies выкл.)"
                } else {
                    "Внешний прокси активен на :$DEFAULT_MIHOMO_PORT"
                },
                autoManaged = _state.value.autoManaged && process?.isAlive == true
            )
            return true
        }

        val bin = findMihomoBinary(context)
        if (bin == null) {
            _state.value = MihomoState(
                running = false,
                reachable = false,
                embeddedAvailable = false,
                statusText = "Встроенное ядро Mihomo не найдено в APK"
            )
            return false
        }
        if (settings.subUrl.isBlank()) {
            _state.value = MihomoState(
                running = false,
                reachable = false,
                embeddedAvailable = true,
                statusText = "Укажите ссылку на подписку Mihomo / Clash"
            )
            return false
        }

        _state.value = _state.value.copy(
            running = false,
            reachable = false,
            embeddedAvailable = true,
            statusText = "Загрузка подписки и запуск Mihomo..."
        )

        val workDir = File(context.filesDir, "mihomo").apply { mkdirs() }
        val cachedSubFile = File(workDir, "last_sub.yaml")
        val cfgFile = File(workDir, "config.yaml")
        val logFile = File(workDir, "mihomo.log")

        val rawSub = try {
            val fresh = downloadSubscriptionYaml(settings.subUrl)
            cachedSubFile.writeText(fresh, Charsets.UTF_8)
            fresh
        } catch (e: Exception) {
            if (cachedSubFile.exists()) {
                cachedSubFile.readText(Charsets.UTF_8)
            } else {
                _state.value = MihomoState(
                    running = false,
                    reachable = false,
                    embeddedAvailable = true,
                    statusText = "Ошибка подписки: ${e.message ?: "не удалось скачать"}"
                )
                return false
            }
        }

        return try {
            val cfgYaml = buildConfigYaml(rawSub)
            cfgFile.writeText(cfgYaml, Charsets.UTF_8)

            stopProcessLocked()
            val pb = ProcessBuilder(bin.absolutePath, "-d", workDir.absolutePath, "-f", cfgFile.absolutePath)
                .directory(workDir)
                .redirectErrorStream(true)
                .redirectOutput(logFile)
            val proc = pb.start()
            process = proc

            var opened = false
            repeat(32) {
                if (isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_MIHOMO_PORT, 250)) {
                    opened = true
                    return@repeat
                }
                if (!proc.isAlive) return@repeat
                Thread.sleep(250)
            }

            if (opened) {
                val nodes = refreshNodesList()
                currentNodeIdx = 0
                val initial = nodes.firstOrNull() ?: "YT_ACTIVE"
                _state.value = MihomoState(
                    running = true,
                    reachable = true,
                    embeddedAvailable = true,
                    activeNode = initial,
                    nodeIndex = if (nodes.isNotEmpty()) 1 else 0,
                    nodeCount = nodes.size,
                    statusText = "Mihomo ВКЛ (${nodes.size} серв., cookies выкл.)",
                    autoManaged = autoManaged
                )
                true
            } else {
                val tailErr = runCatching {
                    if (logFile.exists()) logFile.readText().takeLast(200).trim() else ""
                }.getOrDefault("")
                stopProcessLocked()
                _state.value = MihomoState(
                    running = false,
                    reachable = false,
                    embeddedAvailable = true,
                    statusText = "Mihomo не открыл :$DEFAULT_MIHOMO_PORT${if (tailErr.isNotBlank()) ": $tailErr" else ""}"
                )
                false
            }
        } catch (e: Exception) {
            stopProcessLocked()
            _state.value = MihomoState(
                running = false,
                reachable = false,
                embeddedAvailable = true,
                statusText = "Ошибка запуска Mihomo: ${e.message ?: "неизвестно"}"
            )
            false
        }
    }

    private fun stopProcessLocked() {
        runCatching {
            process?.destroy()
            process = null
        }
    }

    suspend fun acquireForWork(context: Context, settings: AppSettings): Boolean = withContext(Dispatchers.IO) {
        if (settings.proxyMode != "mihomo_sub") return@withContext false
        activeLeases.incrementAndGet()
        val started = lifecycleMutex.withLock {
            startEmbeddedProcessLocked(context, settings, autoManaged = settings.autoMihomoLifecycle)
        }
        if (started && isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_API_PORT)) {
            selectFastestWorkingNode(limitToTest = 8)
        }
        started
    }

    suspend fun releaseAfterWork(settings: AppSettings) = withContext(Dispatchers.IO) {
        val left = activeLeases.decrementAndGet().coerceAtLeast(0)
        if (left == 0 && settings.autoMihomoLifecycle) {
            lifecycleMutex.withLock {
                if (_state.value.autoManaged && process != null) {
                    stopProcessLocked()
                    _state.value = _state.value.copy(
                        running = false,
                        reachable = false,
                        activeNode = "—",
                        statusText = "Остановлен автоматически",
                        autoManaged = false
                    )
                }
            }
        }
    }

    suspend fun ensureRunningForQueue(context: Context, settings: AppSettings) = withContext(Dispatchers.IO) {
        val started = lifecycleMutex.withLock {
            when (settings.proxyMode) {
                "mihomo_sub" -> startEmbeddedProcessLocked(context, settings, autoManaged = settings.autoMihomoLifecycle)
                "local" -> {
                    val hp = parseHostPort(settings.proxyUrl)
                    val open = hp != null && isPortOpen(hp.first, hp.second)
                    _state.value = MihomoState(
                        running = open,
                        reachable = open,
                        embeddedAvailable = findMihomoBinary(context) != null,
                        activeNode = if (open && hp != null) "${hp.first}:${hp.second}" else "—",
                        statusText = if (open) "Локальный прокси активен" else "Локальный прокси недоступен"
                    )
                    open
                }
                else -> {
                    _state.value = MihomoState(
                        running = false,
                        reachable = false,
                        embeddedAvailable = findMihomoBinary(context) != null,
                        activeNode = "—",
                        statusText = "Прямое соединение / системный VPN"
                    )
                    false
                }
            }
        }
        if (started && settings.proxyMode == "mihomo_sub" && isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_API_PORT)) {
            selectFastestWorkingNode(limitToTest = 8)
        }
    }

    fun stopAfterQueueIfAuto() {
        if (activeLeases.get() > 0) return
        if (_state.value.autoManaged && process != null) {
            stopProcessLocked()
            _state.value = _state.value.copy(
                running = false,
                reachable = false,
                activeNode = "—",
                statusText = "Остановлен после очереди",
                autoManaged = false
            )
        }
    }

    suspend fun toggleManual(context: Context, settings: AppSettings) = withContext(Dispatchers.IO) {
        val started = lifecycleMutex.withLock {
            if (process?.isAlive == true || _state.value.running) {
                stopProcessLocked()
                _state.value = MihomoState(
                    running = false,
                    reachable = false,
                    embeddedAvailable = findMihomoBinary(context) != null,
                    statusText = "Остановлен вручную"
                )
                false
            } else {
                startEmbeddedProcessLocked(context, settings, autoManaged = false)
            }
        }
        if (started && isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_API_PORT)) {
            selectFastestWorkingNode(limitToTest = 10)
        }
    }

    fun activeProxyUrl(settings: AppSettings): String? {
        return when (settings.proxyMode) {
            "local" -> {
                val raw = settings.proxyUrl.trim()
                val hp = parseHostPort(raw) ?: return null
                if (isPortOpen(hp.first, hp.second)) {
                    if (raw.contains("://")) raw else "http://$raw"
                } else null
            }
            "mihomo_sub" -> {
                if (isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_MIHOMO_PORT)) DEFAULT_MIHOMO_URL else null
            }
            else -> null
        }
    }
}
