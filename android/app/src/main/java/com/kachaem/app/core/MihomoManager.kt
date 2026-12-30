package com.kachaem.app.core

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import com.kachaem.app.data.AppSettings
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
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
 * - Downloads Clash/Mihomo subscription YAML (with cached fallback & clear format errors)
 * - Configures Android-safe settings (find-process-mode: off, geodata-mode: false, chrome fingerprint, DoH fallback)
 * - Uses `select` group YT_ACTIVE + REST controller on 127.0.0.1:9090
 * - Probes nodes in parallel against YouTube (`https://www.youtube.com/generate_204`)
 * - Drops stale tunnels (DELETE /connections) whenever switching nodes
 * - Keeps Mihomo warm for 60s between link probe and download so switching to download is instant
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
    private const val IDLE_GRACE_MS = 60_000L

    data class MihomoState(
        val running: Boolean = false,
        val reachable: Boolean = false,
        val embeddedAvailable: Boolean = false,
        val activeNode: String = "—",
        val nodeIndex: Int = 0,
        val nodeCount: Int = 0,
        val workingCount: Int = 0,
        val statusText: String = "Остановлен",
        val lastError: String = "",
        val lastSubSummary: String = "",
        val autoManaged: Boolean = false
    )

    private val _state = MutableStateFlow(MihomoState())
    val state: StateFlow<MihomoState> = _state.asStateFlow()

    private val lifecycleMutex = Mutex()
    private val managerScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val activeLeases = AtomicInteger(0)
    private var idleStopJob: Job? = null

    @Volatile
    private var process: Process? = null

    @Volatile
    private var candidateNodes: List<String> = emptyList()

    @Volatile
    private var responsiveNodesCount: Int = 0

    @Volatile
    private var lastGoodNode: String? = null

    @Volatile
    private var currentNodeIdx: Int = -1

    @Volatile
    private var lastLogFile: File? = null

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

    fun readLogTail(context: Context, maxChars: Int = 3000): String {
        val file = lastLogFile ?: File(context.filesDir, "mihomo/mihomo.log")
        if (!file.exists()) return "Лог Mihomo пока пуст."
        return runCatching {
            val text = file.readText(Charsets.UTF_8)
            if (text.length <= maxChars) text.ifBlank { "Лог Mihomo пока пуст." }
            else "…" + text.takeLast(maxChars)
        }.getOrDefault("Не удалось прочитать лог Mihomo.")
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

    private fun isInfoPlaceholderNode(name: String): Boolean {
        val n = name.lowercase()
        val bad = listOf(
            "осталось", "трафик", "подписк", "истекает", "срок", "expire",
            "remaining", "traffic", "quota", "plan", "reset", "website",
            "telegram", "t.me/", "http://", "https://", "обнов"
        )
        return bad.any { n.contains(it) }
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
                connectTimeout = 15000
                readTimeout = 25000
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

    private fun countYamlProxyEntries(block: String): Int {
        if (block.isBlank()) return 0
        return Regex("(?m)^\\s*-\\s*").findAll(block).count()
    }

    private fun buildConfigYaml(rawSubYaml: String): Pair<String, String> {
        val trimmed = rawSubYaml.trim()
        val proxiesBlock = extractYamlTopSection(trimmed, "proxies")
        val providersBlock = extractYamlTopSection(trimmed, "proxy-providers")
        val proxyCount = countYamlProxyEntries(proxiesBlock)
        val hasProviders = providersBlock.isNotBlank() && providersBlock.contains("url:")
        val summary = "Размер YAML: ${trimmed.length} байт, proxies: $proxyCount, proxy-providers: ${if (hasProviders) "да" else "нет"}"

        if (proxyCount == 0 && !hasProviders) {
            val looksLikeUriList = trimmed.startsWith("vless://") ||
                trimmed.startsWith("vmess://") ||
                trimmed.startsWith("trojan://") ||
                trimmed.startsWith("ss://")
            val looksBase64 = !trimmed.contains(":") && trimmed.length > 40
            val hint = when {
                looksLikeUriList -> "Подписка отдала список ссылок (vless/vmess/trojan), а не Clash/Mihomo YAML. Используйте ссылку подписки с ?format=clash."
                looksBase64 -> "Подписка вернула Base64 вместо Clash/Mihomo YAML. Нужна ссылка формата Clash Meta / Mihomo."
                else -> "В подписке найдено 0 реальных серверов ($summary). Проверьте ссылку подписки."
            }
            throw IllegalStateException(hint)
        }
        val cfg = buildString {
            appendLine("mixed-port: $DEFAULT_MIHOMO_PORT")
            appendLine("bind-address: 127.0.0.1")
            appendLine("allow-lan: false")
            appendLine("mode: rule")
            appendLine("log-level: info")
            appendLine("ipv6: false")
            appendLine("unified-delay: true")
            appendLine("tcp-concurrent: true")
            appendLine("find-process-mode: off")
            appendLine("geodata-mode: false")
            appendLine("global-client-fingerprint: chrome")
            appendLine("external-controller: 127.0.0.1:$DEFAULT_API_PORT")
            appendLine()
            appendLine("dns:")
            appendLine("  enable: true")
            appendLine("  ipv6: false")
            appendLine("  enhanced-mode: normal")
            appendLine("  default-nameserver:")
            appendLine("    - 77.88.8.8")
            appendLine("    - 223.5.5.5")
            appendLine("    - 8.8.8.8")
            appendLine("  proxy-server-nameserver:")
            appendLine("    - 77.88.8.8")
            appendLine("    - 223.5.5.5")
            appendLine("    - 8.8.8.8")
            appendLine("  nameserver:")
            appendLine("    - https://dns.google/dns-query")
            appendLine("    - https://1.1.1.1/dns-query")
            appendLine("    - 77.88.8.8")
            appendLine("    - 8.8.8.8")
            appendLine()
            if (proxyCount > 0) {
                appendLine(proxiesBlock)
                appendLine()
            }
            if (hasProviders) {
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
        return cfg to summary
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

    private fun closeAllConnections() {
        runCatching { apiRequest("DELETE", "/connections", timeoutMs = 1500) }
    }

    private fun refreshProviders() {
        val raw = apiRequest("GET", "/providers/proxies", timeoutMs = 4000) ?: return
        val names = runCatching {
            val provObj = JSONObject(raw).optJSONObject("providers") ?: return@runCatching emptyList()
            buildList {
                val keys = provObj.keys()
                while (keys.hasNext()) {
                    val k = keys.next()
                    if (!k.equals("default", true) && !k.equals(GROUP_NAME, true)) {
                        add(k)
                    }
                }
            }
        }.getOrDefault(emptyList())
        for (name in names) {
            val enc = URLEncoder.encode(name, "UTF-8").replace("+", "%20")
            apiRequest("PUT", "/providers/proxies/$enc", timeoutMs = 8000)
        }
    }

    private fun refreshNodesList(): List<String> {
        val raw = apiRequest("GET", "/proxies/$GROUP_NAME", timeoutMs = 4000) ?: return candidateNodes
        val pseudoNodes = setOf("DIRECT", "REJECT", "REJECT-DROP", "COMPATIBLE", "PASS", "GLOBAL", GROUP_NAME.uppercase())
        val all = runCatching {
            val j = JSONObject(raw)
            val arr: JSONArray = j.optJSONArray("all") ?: JSONArray()
            buildList {
                for (i in 0 until arr.length()) {
                    val name = arr.optString(i, "").trim()
                    if (name.isNotBlank() && !pseudoNodes.contains(name.uppercase())) {
                        add(name)
                    }
                }
            }
        }.getOrDefault(emptyList())
        if (all.isNotEmpty()) {
            val realNodes = all.filterNot { isInfoPlaceholderNode(it) }
            val filtered = if (realNodes.isNotEmpty()) realNodes else all
            val ordered = if (lastGoodNode != null && filtered.contains(lastGoodNode)) {
                listOf(lastGoodNode!!) + filtered.filterNot { it == lastGoodNode }
            } else {
                filtered
            }
            candidateNodes = ordered
        } else {
            candidateNodes = emptyList()
        }
        return candidateNodes
    }

    private fun probeNodeDelay(nodeName: String, timeoutMs: Int = 3500): Int? {
        val encNode = URLEncoder.encode(nodeName, "UTF-8").replace("+", "%20")
        val encUrl = URLEncoder.encode(YOUTUBE_TEST_URL, "UTF-8")
        val raw = apiRequest("GET", "/proxies/$encNode/delay?timeout=$timeoutMs&url=$encUrl", timeoutMs = timeoutMs + 1200)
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
            // Immediately drop stale broken tunnels so yt-dlp connects through the new server!
            closeAllConnections()
            currentNodeIdx = index
            _state.value = _state.value.copy(
                running = true,
                reachable = true,
                activeNode = nodeName,
                nodeIndex = index + 1,
                nodeCount = total,
                lastError = "",
                statusText = statusHint.ifBlank { "Сервер ${index + 1}/$total: $nodeName (cookies выкл.)" }
            )
            runCatching { Thread.sleep(250) }
        }
        return ok
    }

    /**
     * Tests candidate nodes in parallel (6 at a time) specifically against YouTube,
     * sorts working nodes fastest-first, and switches YT_ACTIVE to the fastest one.
     */
    suspend fun selectFastestWorkingNode(
        limitToTest: Int = 32,
        onStatus: ((String) -> Unit)? = null
    ): String? = withContext(Dispatchers.IO) {
        var nodes = refreshNodesList()
        if (nodes.isEmpty()) {
            repeat(4) {
                delay(300)
                nodes = refreshNodesList()
                if (nodes.isNotEmpty()) return@repeat
            }
        }
        if (nodes.isEmpty()) return@withContext null

        val toProbe = nodes.take(limitToTest)
        val msgStart = "Проверяю серверы YouTube (0/${toProbe.size})..."
        _state.value = _state.value.copy(nodeCount = nodes.size, statusText = msgStart)
        onStatus?.invoke(msgStart)

        val doneCount = AtomicInteger(0)
        val foundCount = AtomicInteger(0)
        val sem = Semaphore(6)
        val results = coroutineScope {
            toProbe.map { name ->
                async(Dispatchers.IO) {
                    sem.withPermit {
                        val ms = probeNodeDelay(name, 3500)
                        val done = doneCount.incrementAndGet()
                        if (ms != null) foundCount.incrementAndGet()
                        val txt = "Проверка серверов $done/${toProbe.size} (ответили: ${foundCount.get()})"
                        _state.value = _state.value.copy(statusText = txt)
                        onStatus?.invoke(txt)
                        if (ms != null) name to ms else null
                    }
                }
            }.awaitAll().filterNotNull()
        }

        responsiveNodesCount = results.size
        if (results.isEmpty()) {
            // None replied to generate_204; still cycle through all nodes during yt-dlp extraction
            switchToNode(nodes.first(), 0, nodes.size, "Сервер 1/${nodes.size}: ${nodes.first()} (пинг пуст, пробую напрямую)")
            return@withContext nodes.first()
        }
        val sortedFast = results.sortedBy { it.second }.map { it.first }
        val rest = nodes.filterNot { sortedFast.contains(it) }
        candidateNodes = sortedFast + rest
        val best = candidateNodes.first()
        val bestMs = results.minByOrNull { it.second }?.second ?: 0
        switchToNode(best, 0, candidateNodes.size, "Лучший: $best (${bestMs} мс, раб. ${results.size}/${nodes.size})")
        _state.value = _state.value.copy(workingCount = results.size)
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
        val total = candidateNodes.size
        if (total <= 0) return 1
        // Try all nodes that passed YouTube probe (minimum 6, up to 20)
        return maxOf(responsiveNodesCount, minOf(total, 12)).coerceIn(1, minOf(total, 20))
    }

    private fun startEmbeddedProcessLocked(context: Context, settings: AppSettings, autoManaged: Boolean): Boolean {
        val hasBin = findMihomoBinary(context) != null
        if (isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_MIHOMO_PORT)) {
            val apiReady = isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_API_PORT)
            val nodes = if (apiReady) refreshNodesList() else emptyList()
            _state.value = MihomoState(
                running = true,
                reachable = true,
                embeddedAvailable = hasBin,
                activeNode = lastGoodNode ?: nodes.firstOrNull() ?: "127.0.0.1:$DEFAULT_MIHOMO_PORT",
                nodeIndex = if (nodes.isNotEmpty()) (currentNodeIdx.coerceAtLeast(0) + 1) else 0,
                nodeCount = nodes.size,
                workingCount = responsiveNodesCount,
                statusText = if (process?.isAlive == true) {
                    "Mihomo запущен (${nodes.size} серв., cookies выкл.)"
                } else {
                    "Внешний прокси активен на :$DEFAULT_MIHOMO_PORT"
                },
                lastError = "",
                autoManaged = _state.value.autoManaged && process?.isAlive == true
            )
            return true
        }

        val bin = findMihomoBinary(context)
        if (bin == null) {
            val err = "Встроенное ядро Mihomo (libmihomo.so) не найдено в APK."
            _state.value = MihomoState(
                running = false,
                reachable = false,
                embeddedAvailable = false,
                statusText = err,
                lastError = err
            )
            return false
        }
        if (settings.subUrl.isBlank()) {
            val err = "Укажите ссылку на подписку Mihomo / Clash в «Настройках»."
            _state.value = MihomoState(
                running = false,
                reachable = false,
                embeddedAvailable = true,
                statusText = err,
                lastError = err
            )
            return false
        }

        _state.value = _state.value.copy(
            running = false,
            reachable = false,
            embeddedAvailable = true,
            lastError = "",
            statusText = "Загрузка подписки и запуск Mihomo..."
        )

        val workDir = File(context.filesDir, "mihomo").apply { mkdirs() }
        val cachedSubFile = File(workDir, "last_sub.yaml")
        val cfgFile = File(workDir, "config.yaml")
        val logFile = File(workDir, "mihomo.log")
        lastLogFile = logFile

        val rawSub = try {
            val fresh = downloadSubscriptionYaml(settings.subUrl)
            cachedSubFile.writeText(fresh, Charsets.UTF_8)
            fresh
        } catch (e: Exception) {
            if (cachedSubFile.exists() && cachedSubFile.length() > 20) {
                cachedSubFile.readText(Charsets.UTF_8)
            } else {
                val err = "Не удалось скачать подписку: ${e.message ?: "проверьте ссылку и интернет"}"
                _state.value = MihomoState(
                    running = false,
                    reachable = false,
                    embeddedAvailable = true,
                    statusText = err,
                    lastError = err
                )
                return false
            }
        }

        return try {
            val (cfgYaml, subSummary) = buildConfigYaml(rawSub)
            cfgFile.writeText(cfgYaml, Charsets.UTF_8)

            stopProcessLocked()
            runCatching { logFile.writeText("") }
            val pb = ProcessBuilder(bin.absolutePath, "-d", workDir.absolutePath, "-f", cfgFile.absolutePath)
                .directory(workDir)
                .redirectErrorStream(true)
                .redirectOutput(logFile)
            val proc = pb.start()
            process = proc

            var proxyOpen = false
            var apiOpen = false
            repeat(36) {
                if (!proxyOpen) proxyOpen = isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_MIHOMO_PORT, 250)
                if (!apiOpen) apiOpen = isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_API_PORT, 250)
                if (proxyOpen && apiOpen) return@repeat
                if (!proc.isAlive) return@repeat
                Thread.sleep(250)
            }

            if (proxyOpen) {
                var nodes = emptyList<String>()
                if (apiOpen) {
                    // Force HTTP/file proxy-providers to fetch immediately if present
                    if (subSummary.contains("proxy-providers: да")) {
                        refreshProviders()
                    }
                    repeat(16) {
                        nodes = refreshNodesList()
                        if (nodes.isNotEmpty()) return@repeat
                        Thread.sleep(600)
                    }
                }
                if (nodes.isEmpty()) {
                    stopProcessLocked()
                    val err = "Подписка загружена ($subSummary), но Mihomo не нашёл ни одного реального сервера (только заглушка COMPATIBLE). Проверьте «Лог Mihomo» или используйте системный VPN."
                    _state.value = MihomoState(
                        running = false,
                        reachable = false,
                        embeddedAvailable = true,
                        statusText = err,
                        lastError = err,
                        lastSubSummary = subSummary
                    )
                    return false
                }
                currentNodeIdx = 0
                val initial = nodes.first()
                _state.value = MihomoState(
                    running = true,
                    reachable = true,
                    embeddedAvailable = true,
                    activeNode = initial,
                    nodeIndex = 1,
                    nodeCount = nodes.size,
                    statusText = "Mihomo ВКЛ (${nodes.size} серв., cookies выкл.)",
                    lastError = "",
                    lastSubSummary = subSummary,
                    autoManaged = autoManaged
                )
                true
            } else {
                val tailErr = runCatching {
                    if (logFile.exists()) logFile.readText().takeLast(320).trim() else ""
                }.getOrDefault("")
                stopProcessLocked()
                val err = "Mihomo не запустился на :$DEFAULT_MIHOMO_PORT${if (tailErr.isNotBlank()) ": $tailErr" else " (см. Лог Mihomo)"}"
                _state.value = MihomoState(
                    running = false,
                    reachable = false,
                    embeddedAvailable = true,
                    statusText = err,
                    lastError = err,
                    lastSubSummary = subSummary
                )
                false
            }
        } catch (e: Exception) {
            stopProcessLocked()
            val err = "Ошибка запуска Mihomo: ${e.message ?: "неизвестно"}"
            _state.value = MihomoState(
                running = false,
                reachable = false,
                embeddedAvailable = true,
                statusText = err,
                lastError = err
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

    suspend fun acquireForWork(
        context: Context,
        settings: AppSettings,
        onStatus: ((String) -> Unit)? = null
    ): Boolean = withContext(Dispatchers.IO) {
        if (settings.proxyMode != "mihomo_sub") return@withContext false
        idleStopJob?.cancel()
        idleStopJob = null
        activeLeases.incrementAndGet()
        onStatus?.invoke("Запуск Mihomo...")
        val started = lifecycleMutex.withLock {
            startEmbeddedProcessLocked(context, settings, autoManaged = settings.autoMihomoLifecycle)
        }
        if (started && isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_API_PORT)) {
            if (responsiveNodesCount == 0 || !lastGoodNode.isNullOrBlank() && !_state.value.activeNode.equals(lastGoodNode)) {
                selectFastestWorkingNode(limitToTest = 32, onStatus = onStatus)
            }
        }
        if (!started) {
            activeLeases.decrementAndGet().coerceAtLeast(0)
        }
        started
    }

    suspend fun releaseAfterWork(settings: AppSettings) = withContext(Dispatchers.IO) {
        val left = activeLeases.decrementAndGet().coerceAtLeast(0)
        if (left == 0 && settings.autoMihomoLifecycle) {
            idleStopJob?.cancel()
            // Keep Mihomo warm for 60s so tapping "Скачать сейчас" reuses the active working node instantly!
            idleStopJob = managerScope.launch {
                delay(IDLE_GRACE_MS)
                if (activeLeases.get() == 0) {
                    lifecycleMutex.withLock {
                        if (_state.value.autoManaged && process != null && activeLeases.get() == 0) {
                            stopProcessLocked()
                            _state.value = _state.value.copy(
                                running = false,
                                reachable = false,
                                activeNode = "—",
                                statusText = "Остановлен автоматически (режим ожидания)",
                                autoManaged = false
                            )
                        }
                    }
                }
            }
        }
    }

    suspend fun ensureRunningForQueue(context: Context, settings: AppSettings): Boolean = withContext(Dispatchers.IO) {
        idleStopJob?.cancel()
        idleStopJob = null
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
            if (responsiveNodesCount == 0 || lastGoodNode.isNullOrBlank()) {
                selectFastestWorkingNode(limitToTest = 32)
            }
        }
        started
    }

    fun stopAfterQueueIfAuto() {
        if (activeLeases.get() > 0) return
        if (_state.value.autoManaged && process != null) {
            idleStopJob?.cancel()
            idleStopJob = managerScope.launch {
                delay(IDLE_GRACE_MS)
                if (activeLeases.get() == 0 && _state.value.autoManaged && process != null) {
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
        }
    }

    suspend fun toggleManual(context: Context, settings: AppSettings) = withContext(Dispatchers.IO) {
        idleStopJob?.cancel()
        idleStopJob = null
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
            selectFastestWorkingNode(limitToTest = 32)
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
