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
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.Socket
import java.net.URI
import java.net.URL
import java.net.URLEncoder
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

/**
 * Manages the REAL embedded Mihomo core (`libmihomo.so` packaged in jniLibs):
 * - Downloads fresh Clash/Mihomo subscription YAML on every connect (cache fallback only on network error)
 * - Supports 0-indent YAML lists (`proxies:\n- ...`), top-level YAML anchors, and `proxy-providers:`
 * - Uses plain Android-friendly DNS (matches working Windows config — no blocked DoH first)
 * - Uses `select` groups YT_ACTIVE (:7890) and YT_PROBE (:7891) + REST controller on 127.0.0.1:9090
 * - Continuously tests ALL servers in rounds in background, switching YT_ACTIVE (+ DELETE /connections)
 *   when the active node dies or a faster node beats it by `proxySwitchStep` MB/s
 * - Never leaves a fake green `127.0.0.1:7890` status when 0 real servers exist
 * - Enforces cookies OFF whenever proxyMode == "mihomo_sub"
 */
object MihomoManager {
    private const val DEFAULT_MIHOMO_HOST = "127.0.0.1"
    private const val DEFAULT_MIHOMO_PORT = 7890
    private const val PROBE_PORT = 7891
    private const val DEFAULT_API_PORT = 9090
    private const val DEFAULT_MIHOMO_URL = "http://127.0.0.1:7890"
    private const val API_BASE = "http://127.0.0.1:9090"
    private const val GROUP_NAME = "YT_ACTIVE"
    private const val PROBE_GROUP_NAME = "YT_PROBE"
    private const val YOUTUBE_TEST_URL = "https://www.youtube.com/generate_204"
    private const val SPEED_PROBE_URL = "https://speed.cloudflare.com/__down?bytes=2000000"
    private const val IDLE_GRACE_MS = 15_000L

    private val PSEUDO_OR_GROUP_TYPES = setOf(
        "DIRECT", "REJECT", "REJECTDROP", "REJECT-DROP", "COMPATIBLE", "PASS",
        "SELECTOR", "URLTEST", "FALLBACK", "LOADBALANCE", "RELAY"
    )
    private val PSEUDO_NAMES = setOf(
        "DIRECT", "REJECT", "REJECT-DROP", "COMPATIBLE", "PASS", "GLOBAL",
        GROUP_NAME.uppercase(), PROBE_GROUP_NAME.uppercase()
    )

    data class MihomoState(
        val running: Boolean = false,
        val reachable: Boolean = false,
        val embeddedAvailable: Boolean = false,
        val activeNode: String = "—",
        val activeMBs: Double = 0.0,
        val nodeIndex: Int = 0,
        val nodeCount: Int = 0,
        val workingCount: Int = 0,
        val checkedCount: Int = 0,
        val roundNumber: Int = 0,
        val switchCount: Int = 0,
        val bgSearchActive: Boolean = false,
        val statusText: String = "Остановлен",
        val lastError: String = "",
        val lastSubSummary: String = "",
        val lastDebugDetails: String = "",
        val autoManaged: Boolean = false,
        val bypassedForVpn: Boolean = false
    )

    private data class SubFetchResult(
        val body: String,
        val meta: String
    )

    private data class BuiltConfig(
        val yaml: String,
        val summary: String,
        val proxyCount: Int,
        val providerNames: List<String>,
        val subPreview: String
    )

    private val _state = MutableStateFlow(MihomoState())
    val state: StateFlow<MihomoState> = _state.asStateFlow()

    private val lifecycleMutex = Mutex()
    private val managerScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val activeLeases = AtomicInteger(0)
    private var idleStopJob: Job? = null
    private var bgMonitorJob: Job? = null

    @Volatile
    private var process: Process? = null

    @Volatile
    private var activeNodeMBs: Double = 0.0

    @Volatile
    private var bestSeenNode: String = ""

    @Volatile
    private var bestSeenMBs: Double = 0.0

    @Volatile
    private var switchCounter: Int = 0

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
            val text = sanitizeSecrets(file.readText(Charsets.UTF_8))
            if (text.length <= maxChars) text.ifBlank { "Лог Mihomo пока пуст." }
            else "…" + text.takeLast(maxChars)
        }.getOrDefault("Не удалось прочитать лог Mihomo.")
    }

    fun checkLocalProxyReachable(settings: AppSettings): Boolean {
        return when (settings.proxyMode) {
            "mihomo_sub" -> isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_MIHOMO_PORT) && _state.value.nodeCount > 0
            "local" -> {
                val hp = parseHostPort(settings.proxyUrl) ?: return false
                isPortOpen(hp.first, hp.second)
            }
            else -> false
        }
    }

    private fun sanitizeSecrets(text: String): String {
        return text
            .replace(Regex("(?i)(uuid|password|passwd|secret|token|private-key|public-key|short-id|auth-str|psk)(\\s*[:=]\\s*\"?)([^\"\\s,}]+)"), "$1$2***")
    }

    private fun buildSubPreview(rawSub: String): String {
        val lines = rawSub
            .replace("\r\n", "\n")
            .replace("\r", "\n")
            .split("\n")
            .take(8)
            .map { ln -> sanitizeSecrets(ln).take(120) }
        return lines.joinToString("\n").take(600)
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

    /**
     * Extracts a top-level YAML section safely, including:
     * - Standard indented children (`  - ...` or `  key: ...`)
     * - Zero-indent YAML sequences (`proxies:\n- name: ...`), which are valid YAML!
     * - Inline flow values (`proxies: [{...}]`)
     */
    private fun extractYamlTopSection(rawYaml: String, sectionName: String): String {
        val lines = rawYaml.replace("\r\n", "\n").replace("\r", "\n").split("\n")
        val collected = mutableListOf<String>()
        var inSection = false
        var insideZeroIndentSeq = false
        val headerRegex = Regex("^${Regex.escape(sectionName)}\\s*:(.*)$")
        val topKeyRegex = Regex("^[A-Za-z0-9_.-]+\\s*:.*$")

        for (ln in lines) {
            if (!inSection) {
                if (ln.matches(headerRegex)) {
                    inSection = true
                    collected.add(ln)
                }
            } else {
                val isIndented = ln.startsWith(" ") || ln.startsWith("\t")
                val isComment = ln.trimStart().startsWith("#")
                val isZeroDash = ln.startsWith("-") && (ln.length == 1 || ln[1] == ' ' || ln[1] == '\t' || ln[1] == '{')
                if (ln.isBlank() || isIndented || isComment) {
                    collected.add(ln)
                } else if (isZeroDash) {
                    insideZeroIndentSeq = true
                    collected.add(ln)
                } else if (insideZeroIndentSeq && !ln.matches(topKeyRegex)) {
                    collected.add(ln)
                } else {
                    break
                }
            }
        }
        return collected.joinToString("\n").trimEnd()
    }

    /**
     * Preserves any top-level YAML anchor definitions (e.g. `p: &p { ... }` or `x-base: &base`)
     * outside `proxies:` and `proxy-providers:` so `*alias` references inside `proxies:` don't break!
     */
    private fun extractAnchorSections(rawYaml: String): String {
        val lines = rawYaml.replace("\r\n", "\n").replace("\r", "\n").split("\n")
        val anchorSections = mutableListOf<String>()
        val topKeyRegex = Regex("^([A-Za-z0-9_.-]+)\\s*:.*$")
        val skip = setOf("proxies", "proxy-providers", "proxy-groups", "rules", "rule-providers", "dns", "tun", "sniffer", "listeners")
        var i = 0
        while (i < lines.size) {
            val ln = lines[i]
            val m = topKeyRegex.matchEntire(ln)
            if (m != null) {
                val key = m.groupValues[1].lowercase()
                val start = i
                i++
                val block = mutableListOf(ln)
                while (i < lines.size) {
                    val next = lines[i]
                    val isInd = next.startsWith(" ") || next.startsWith("\t") || next.isBlank() || next.trimStart().startsWith("#") || next.startsWith("-")
                    if (!isInd && next.matches(topKeyRegex)) break
                    block.add(next)
                    i++
                }
                if (!skip.contains(key)) {
                    val joined = block.joinToString("\n")
                    if (Regex("&[A-Za-z0-9_-]+").containsMatchIn(joined)) {
                        anchorSections.add(joined.trimEnd())
                    }
                }
                if (i == start) i++
            } else {
                i++
            }
        }
        return anchorSections.joinToString("\n\n")
    }

    private fun extractProviderNames(providersBlock: String): List<String> {
        if (providersBlock.isBlank()) return emptyList()
        val lines = providersBlock.split("\n")
        val names = mutableListOf<String>()
        var minIndent = Int.MAX_VALUE
        for (ln in lines.drop(1)) {
            if (ln.isBlank() || ln.trimStart().startsWith("#")) continue
            val indent = ln.indexOfFirst { it != ' ' && it != '\t' }
            if (indent >= 0 && indent < minIndent) minIndent = indent
        }
        if (minIndent == Int.MAX_VALUE) return emptyList()
        val quotedKeyRegex = Regex("^\\s{$minIndent}([\"'])(.+?)\\1\\s*:(?:\\s*(?:#.*|\\{.*|&.*))?$")
        val plainKeyRegex = Regex("^\\s{$minIndent}([^\\s:#][^:]*?)\\s*:(?:\\s*(?:#.*|\\{.*|&.*))?$")
        for (ln in lines.drop(1)) {
            if (ln.isBlank() || ln.trimStart().startsWith("#")) continue
            val mQuoted = quotedKeyRegex.matchEntire(ln)
            val mPlain = if (mQuoted == null) plainKeyRegex.matchEntire(ln) else null
            val key = when {
                mQuoted != null -> mQuoted.groupValues[2].trim()
                mPlain != null -> mPlain.groupValues[1].trim()
                else -> ""
            }
            if (key.isNotBlank() && !names.contains(key)) {
                names.add(key)
            }
        }
        return names
    }

    private fun ensureProviderDirs(providersBlock: String, workDir: File) {
        val pathRegex = Regex("(?m)^\\s*path\\s*:\\s*['\"]?([^'\"\\r\\n#]+)['\"]?")
        pathRegex.findAll(providersBlock).forEach { m ->
            val raw = m.groupValues[1].trim().replace("\\", "/")
            if (raw.isNotBlank()) {
                val target = if (raw.startsWith("/")) File(raw) else File(workDir, raw.removePrefix("./"))
                runCatching { target.parentFile?.mkdirs() }
            }
        }
    }

    private fun downloadSubscriptionYaml(subUrl: String): SubFetchResult {
        var current = subUrl.trim().trim('"', '\'')
        repeat(8) {
            val conn = (URL(current).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                connectTimeout = 15000
                readTimeout = 25000
                setRequestProperty("User-Agent", "clash.meta/1.19")
                setRequestProperty("Accept", "application/yaml,text/yaml,text/plain,*/*")
            }
            val code = conn.responseCode
            if (code in listOf(301, 302, 303, 307, 308)) {
                val next = conn.getHeaderField("Location")
                conn.disconnect()
                if (next.isNullOrBlank()) throw IllegalStateException("Пустой redirect подписки ($code)")
                current = URL(URL(current), next).toString()
            } else if (code in 200..299) {
                val ctype = conn.contentType ?: "—"
                val body = conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
                conn.disconnect()
                val cleaned = body.removePrefix("\uFEFF")
                return SubFetchResult(cleaned, "HTTP $code, Content-Type: $ctype, ${cleaned.length} байт")
            } else {
                val errBody = runCatching {
                    conn.errorStream?.bufferedReader(Charsets.UTF_8)?.use { it.readText().take(120) }.orEmpty()
                }.getOrDefault("")
                conn.disconnect()
                throw IllegalStateException("HTTP $code при загрузке подписки${if (errBody.isNotBlank()) ": $errBody" else ""}")
            }
        }
        throw IllegalStateException("Слишком много перенаправлений подписки")
    }

    private fun countYamlProxyEntries(block: String): Int {
        if (block.isBlank()) return 0
        val lines = block.split("\n").drop(1)
        val firstHeader = block.lineSequence().firstOrNull().orEmpty()
        val afterColon = firstHeader.substringAfter(":", "").trim()
        if (afterColon.startsWith("[") && afterColon.contains("{")) {
            return afterColon.count { it == '{' }
        }
        var minDashIndent = Int.MAX_VALUE
        for (ln in lines) {
            val trimmed = ln.trimStart()
            if (trimmed.startsWith("-") && (trimmed.length == 1 || trimmed[1] == ' ' || trimmed[1] == '\t' || trimmed[1] == '{')) {
                val ind = ln.length - trimmed.length
                if (ind < minDashIndent) minDashIndent = ind
            }
        }
        if (minDashIndent == Int.MAX_VALUE) return 0
        return lines.count { ln ->
            val trimmed = ln.trimStart()
            val ind = ln.length - trimmed.length
            ind == minDashIndent && trimmed.startsWith("-") && (trimmed.length == 1 || trimmed[1] == ' ' || trimmed[1] == '\t' || trimmed[1] == '{')
        }
    }

    private fun buildConfigYaml(rawSubYaml: String, workDir: File, fetchMeta: String): BuiltConfig {
        val normalized = rawSubYaml
            .removePrefix("\uFEFF")
            .replace("\r\n", "\n")
            .replace("\r", "\n")
            .trim()
        val preview = buildSubPreview(normalized)

        val lowerStart = normalized.take(200).lowercase()
        if (lowerStart.contains("<!doctype html") || lowerStart.contains("<html")) {
            throw IllegalStateException("По ссылке подписки вернулась HTML-страница, а не YAML ($fetchMeta).\nНачало ответа:\n$preview")
        }

        val proxiesBlock = extractYamlTopSection(normalized, "proxies")
        val providersBlock = extractYamlTopSection(normalized, "proxy-providers")
        val anchorBlocks = extractAnchorSections(normalized)

        val proxyCount = countYamlProxyEntries(proxiesBlock)
        val providerNames = extractProviderNames(providersBlock)
        val hasProviders = providersBlock.isNotBlank() && (providersBlock.contains("url:") || providersBlock.contains("path:"))

        if (hasProviders) {
            ensureProviderDirs(providersBlock, workDir)
        }

        val summary = "$fetchMeta | proxies: $proxyCount | proxy-providers: ${if (hasProviders) providerNames.joinToString(",").ifBlank { "да" } else "нет"}"

        if (proxyCount == 0 && !hasProviders) {
            val looksLikeUriList = normalized.startsWith("vless://") ||
                normalized.startsWith("vmess://") ||
                normalized.startsWith("trojan://") ||
                normalized.startsWith("ss://") ||
                normalized.startsWith("hysteria2://") ||
                normalized.startsWith("hy2://")
            val looksBase64 = !normalized.contains(":") && normalized.length > 40
            val hint = when {
                looksLikeUriList -> "Ссылка отдаёт список ссылок (vless/vmess/trojan/ss), а не Clash/Mihomo YAML. Нужна ссылка формата Clash / Mihomo (YAML)."
                looksBase64 -> "Ссылка отдаёт Base64 вместо Clash/Mihomo YAML. Нужна ссылка формата Clash / Mihomo (YAML)."
                else -> "В файле подписки не найдены блоки proxies: или proxy-providers: ($summary).\nНачало файла:\n$preview"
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
            appendLine("find-process-mode: off")
            appendLine("geodata-mode: false")
            appendLine("external-controller: 127.0.0.1:$DEFAULT_API_PORT")
            appendLine()
            appendLine("listeners:")
            appendLine("  - name: yt-probe-in")
            appendLine("    type: mixed")
            appendLine("    port: $PROBE_PORT")
            appendLine("    listen: 127.0.0.1")
            appendLine("    proxy: $PROBE_GROUP_NAME")
            appendLine()
            appendLine("dns:")
            appendLine("  enable: true")
            appendLine("  ipv6: false")
            appendLine("  enhanced-mode: normal")
            appendLine("  default-nameserver:")
            appendLine("    - 77.88.8.8")
            appendLine("    - 1.1.1.1")
            appendLine("    - 8.8.8.8")
            appendLine("  proxy-server-nameserver:")
            appendLine("    - 77.88.8.8")
            appendLine("    - 1.1.1.1")
            appendLine("    - 8.8.8.8")
            appendLine("  nameserver:")
            appendLine("    - 77.88.8.8")
            appendLine("    - 1.1.1.1")
            appendLine("    - 8.8.8.8")
            appendLine()
            if (anchorBlocks.isNotBlank()) {
                appendLine(anchorBlocks)
                appendLine()
            }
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
            if (proxyCount > 0) {
                appendLine("    include-all: true")
            }
            if (providerNames.isNotEmpty()) {
                appendLine("    use:")
                providerNames.forEach { pn ->
                    val safe = pn.replace("\"", "\\\"")
                    appendLine("      - \"$safe\"")
                }
            } else if (proxyCount == 0 && hasProviders) {
                appendLine("    include-all: true")
            }
            appendLine("  - name: $PROBE_GROUP_NAME")
            appendLine("    type: select")
            if (proxyCount > 0) {
                appendLine("    include-all: true")
            }
            if (providerNames.isNotEmpty()) {
                appendLine("    use:")
                providerNames.forEach { pn ->
                    val safe = pn.replace("\"", "\\\"")
                    appendLine("      - \"$safe\"")
                }
            } else if (proxyCount == 0 && hasProviders) {
                appendLine("    include-all: true")
            }
            appendLine()
            appendLine("rules:")
            appendLine("  - MATCH,$GROUP_NAME")
        }

        return BuiltConfig(
            yaml = cfg,
            summary = summary,
            proxyCount = proxyCount,
            providerNames = providerNames,
            subPreview = preview
        )
    }

    private fun runConfigTest(bin: File, workDir: File, cfgFile: File): String {
        return runCatching {
            val pb = ProcessBuilder(bin.absolutePath, "-t", "-d", workDir.absolutePath, "-f", cfgFile.absolutePath)
                .directory(workDir)
                .redirectErrorStream(true)
            val p = pb.start()
            val out = p.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            p.waitFor(6, TimeUnit.SECONDS)
            if (p.isAlive) p.destroyForcibly()
            sanitizeSecrets(out.trim()).takeLast(700)
        }.getOrElse { "Не удалось запустить тест -t: ${it.message}" }
    }

    private fun apiRequestWithCode(method: String, path: String, jsonBody: String? = null, timeoutMs: Int = 4500): Pair<Int, String> {
        return try {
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
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val text = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
            conn.disconnect()
            code to text
        } catch (e: Exception) {
            -1 to (e.message ?: e.javaClass.simpleName)
        }
    }

    private fun apiRequest(method: String, path: String, jsonBody: String? = null, timeoutMs: Int = 4500): String? {
        val (code, body) = apiRequestWithCode(method, path, jsonBody, timeoutMs)
        return if (code in 200..299) body else null
    }

    private fun closeAllConnections() {
        runCatching { apiRequest("DELETE", "/connections", timeoutMs = 1500) }
    }

    private fun refreshProviders(): String {
        val (code, raw) = apiRequestWithCode("GET", "/providers/proxies", timeoutMs = 5000)
        if (code !in 200..299) return "providers GET HTTP $code: ${raw.take(120)}"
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
        if (names.isEmpty()) return "providers: список пуст"
        val notes = mutableListOf<String>()
        for (name in names) {
            val enc = URLEncoder.encode(name, "UTF-8").replace("+", "%20")
            val (putCode, putBody) = apiRequestWithCode("PUT", "/providers/proxies/$enc", timeoutMs = 15000)
            notes.add("$name→HTTP $putCode${if (putCode !in 200..299 && putBody.isNotBlank()) " (${putBody.take(80)})" else ""}")
        }
        return "providers PUT: ${notes.joinToString("; ")}"
    }

    private fun collectDebugSnapshot(cfg: BuiltConfig, providerNote: String, bin: File?, workDir: File, cfgFile: File): String {
        val (gCode, gRaw) = apiRequestWithCode("GET", "/proxies/$GROUP_NAME", timeoutMs = 3000)
        val (pCode, pRaw) = apiRequestWithCode("GET", "/proxies", timeoutMs = 3000)
        val (prCode, prRaw) = apiRequestWithCode("GET", "/providers/proxies", timeoutMs = 3000)
        val groupAll = if (gCode in 200..299) {
            runCatching {
                val arr = JSONObject(gRaw).optJSONArray("all") ?: JSONArray()
                val items = (0 until arr.length()).map { arr.optString(it) }
                "${items.size} шт.: ${items.take(8).joinToString(", ")}"
            }.getOrDefault("ошибка JSON")
        } else "HTTP $gCode (${gRaw.take(80)})"

        val rootProxies = if (pCode in 200..299) {
            runCatching {
                val obj = JSONObject(pRaw).optJSONObject("proxies") ?: JSONObject()
                val names = mutableListOf<String>()
                val keys = obj.keys()
                while (keys.hasNext()) {
                    val k = keys.next()
                    val t = obj.optJSONObject(k)?.optString("type", "").orEmpty().uppercase()
                    if (t.isNotBlank() && !PSEUDO_OR_GROUP_TYPES.contains(t)) {
                        names.add("$k[$t]")
                    }
                }
                "${names.size} реал.: ${names.take(6).joinToString(", ")}"
            }.getOrDefault("ошибка JSON")
        } else "HTTP $pCode (${pRaw.take(80)})"

        val provSummary = if (prCode in 200..299) {
            runCatching {
                val obj = JSONObject(prRaw).optJSONObject("providers") ?: JSONObject()
                val list = mutableListOf<String>()
                val keys = obj.keys()
                while (keys.hasNext()) {
                    val k = keys.next()
                    val pObj = obj.optJSONObject(k)
                    val cnt = pObj?.optJSONArray("proxies")?.length() ?: 0
                    val veh = pObj?.optString("vehicleType", "") ?: ""
                    list.add("$k($veh:$cnt)")
                }
                list.joinToString(", ")
            }.getOrDefault("ошибка JSON")
        } else "HTTP $prCode"

        val configTest = if (bin != null && cfgFile.exists()) runConfigTest(bin, workDir, cfgFile) else "—"
        return buildString {
            appendLine("Подписка: ${cfg.summary}")
            if (providerNote.isNotBlank()) appendLine(providerNote)
            appendLine("YT_ACTIVE all: $groupAll")
            appendLine("/proxies: $rootProxies")
            appendLine("/providers/proxies: $provSummary")
            if (configTest.isNotBlank() && configTest != "—") {
                appendLine("Проверка конфига (-t): $configTest")
            }
            appendLine("Начало подписки:")
            append(cfg.subPreview)
        }
    }

    private fun refreshNodesList(): List<String> {
        val rawGroup = apiRequest("GET", "/proxies/$GROUP_NAME", timeoutMs = 4000)
        val fromGroup = if (rawGroup != null) {
            runCatching {
                val arr: JSONArray = JSONObject(rawGroup).optJSONArray("all") ?: JSONArray()
                buildList {
                    for (i in 0 until arr.length()) {
                        val name = arr.optString(i, "").trim()
                        if (name.isNotBlank() && !PSEUDO_NAMES.contains(name.uppercase())) {
                            add(name)
                        }
                    }
                }
            }.getOrDefault(emptyList())
        } else emptyList()

        val all = if (fromGroup.isNotEmpty()) {
            fromGroup
        } else {
            // Fallback: inspect /proxies directly in case YT_ACTIVE didn't enumerate them yet
            val rawRoot = apiRequest("GET", "/proxies", timeoutMs = 4000)
            if (rawRoot != null) {
                runCatching {
                    val obj = JSONObject(rawRoot).optJSONObject("proxies") ?: JSONObject()
                    buildList {
                        val keys = obj.keys()
                        while (keys.hasNext()) {
                            val k = keys.next()
                            val t = obj.optJSONObject(k)?.optString("type", "").orEmpty().uppercase()
                            if (k.isNotBlank() && !PSEUDO_NAMES.contains(k.uppercase()) && !PSEUDO_OR_GROUP_TYPES.contains(t)) {
                                add(k)
                            }
                        }
                    }
                }.getOrDefault(emptyList())
            } else emptyList()
        }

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

    private fun setGroupNode(group: String, nodeName: String): Boolean {
        val body = JSONObject().put("name", nodeName).toString()
        val (code, _) = apiRequestWithCode("PUT", "/proxies/$group", body, timeoutMs = 3000)
        return code in 200..299
    }

    private fun measureNodeMBs(nodeName: String): Double {
        if (!setGroupNode(PROBE_GROUP_NAME, nodeName)) return 0.0
        var conn: HttpURLConnection? = null
        return try {
            val proxy = Proxy(Proxy.Type.HTTP, InetSocketAddress(DEFAULT_MIHOMO_HOST, PROBE_PORT))
            conn = (URL(SPEED_PROBE_URL).openConnection(proxy) as HttpURLConnection).apply {
                connectTimeout = 4000
                readTimeout = 4000
                instanceFollowRedirects = true
                setRequestProperty("User-Agent", "Mozilla/5.0")
            }
            val startNs = System.nanoTime()
            val buf = ByteArray(32768)
            var total = 0L
            conn.inputStream.use { input ->
                while (true) {
                    val elapsedSec = (System.nanoTime() - startNs) / 1_000_000_000.0
                    if (elapsedSec >= 4.0) break
                    val read = input.read(buf)
                    if (read <= 0) break
                    total += read
                    if (total >= 2_000_000L) break
                }
            }
            val sec = (System.nanoTime() - startNs) / 1_000_000_000.0
            if (total >= 65_536L && sec >= 0.15) {
                Math.round(((total / 1_048_576.0) / sec) * 100.0) / 100.0
            } else 0.0
        } catch (_: Exception) {
            0.0
        } finally {
            runCatching { conn?.disconnect() }
        }
    }

    private fun switchToNode(nodeName: String, index: Int, total: Int, statusHint: String = "", speedMBs: Double = -1.0): Boolean {
        val ok = setGroupNode(GROUP_NAME, nodeName)
        if (ok) {
            closeAllConnections()
            currentNodeIdx = index
            if (speedMBs >= 0.0) activeNodeMBs = speedMBs
            _state.value = _state.value.copy(
                running = true,
                reachable = true,
                activeNode = nodeName,
                activeMBs = if (speedMBs >= 0.0) speedMBs else _state.value.activeMBs,
                nodeIndex = index + 1,
                nodeCount = total,
                switchCount = switchCounter,
                lastError = "",
                statusText = statusHint.ifBlank { "Сервер ${index + 1}/$total: $nodeName (cookies выкл.)" }
            )
            runCatching { Thread.sleep(200) }
        }
        return ok
    }

    suspend fun selectFastestWorkingNode(
        limitToTest: Int = Int.MAX_VALUE,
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

        val toProbe = if (limitToTest == Int.MAX_VALUE || limitToTest >= nodes.size) nodes else nodes.take(limitToTest)
        val msgStart = "Проверяю все серверы YouTube (0/${toProbe.size})..."
        _state.value = _state.value.copy(nodeCount = nodes.size, checkedCount = 0, statusText = msgStart)
        onStatus?.invoke(msgStart)

        val doneCount = AtomicInteger(0)
        val foundCount = AtomicInteger(0)
        val sem = Semaphore(8)
        val results = coroutineScope {
            toProbe.map { name ->
                async(Dispatchers.IO) {
                    sem.withPermit {
                        val ms = probeNodeDelay(name, 2500)
                        val done = doneCount.incrementAndGet()
                        if (ms != null) foundCount.incrementAndGet()
                        val txt = "Проверка серверов $done/${toProbe.size} (ответили: ${foundCount.get()})"
                        _state.value = _state.value.copy(checkedCount = done, workingCount = foundCount.get(), statusText = txt)
                        onStatus?.invoke(txt)
                        if (ms != null) name to ms else null
                    }
                }
            }.awaitAll().filterNotNull()
        }

        responsiveNodesCount = results.size
        if (results.isEmpty()) {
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

    fun startBackgroundMonitor(settings: AppSettings) {
        if (settings.proxyMode != "mihomo_sub" || !settings.bgProxySearch) {
            stopBackgroundMonitor()
            return
        }
        if (bgMonitorJob?.isActive == true) return
        val step = settings.proxySwitchStep.coerceAtLeast(0.5)
        bgMonitorJob = managerScope.launch {
            var round = 1
            var hasActiveMeasured = false
            _state.value = _state.value.copy(bgSearchActive = true, roundNumber = round)
            while (process?.isAlive == true) {
                val nodes = if (candidateNodes.isNotEmpty()) candidateNodes else refreshNodesList()
                if (nodes.isEmpty()) {
                    delay(2000)
                    continue
                }
                for ((idx, node) in nodes.withIndex()) {
                    if (process?.isAlive != true) break
                    _state.value = _state.value.copy(
                        bgSearchActive = true,
                        checkedCount = idx + 1,
                        nodeCount = nodes.size,
                        roundNumber = round,
                        switchCount = switchCounter
                    )
                    val delayMs = probeNodeDelay(node, 2500)
                    val curActive = _state.value.activeNode
                    if (delayMs == null) {
                        // Active node died! Switch immediately to best alive server (or next candidate)
                        if (node == curActive) {
                            val fallback = if (bestSeenNode.isNotBlank() && bestSeenNode != node && nodes.contains(bestSeenNode)) {
                                bestSeenNode
                            } else {
                                nodes[(idx + 1) % nodes.size]
                            }
                            val fbIdx = nodes.indexOf(fallback).coerceAtLeast(0)
                            switchCounter++
                            val fbSpd = if (fallback == bestSeenNode) bestSeenMBs else 0.0
                            switchToNode(
                                fallback,
                                fbIdx,
                                nodes.size,
                                "Автопереключение (узел упал): $fallback",
                                speedMBs = fbSpd
                            )
                            hasActiveMeasured = fbSpd > 0.0
                        }
                        continue
                    }

                    // Measure real throughput via dedicated YT_PROBE port (:7891) without disturbing active download
                    val spd = if (isPortOpen(DEFAULT_MIHOMO_HOST, PROBE_PORT, 250)) {
                        measureNodeMBs(node)
                    } else 0.0

                    if (spd <= 0.0) continue

                    if (spd > bestSeenMBs) {
                        bestSeenNode = node
                        bestSeenMBs = spd
                    }

                    if (node == _state.value.activeNode) {
                        activeNodeMBs = spd
                        hasActiveMeasured = true
                        _state.value = _state.value.copy(activeMBs = spd)
                        continue
                    }

                    // Switch immediately if no active speed yet OR new node is faster by >= proxySwitchStep (default +3 MB/s)
                    if (!hasActiveMeasured || spd >= activeNodeMBs + step) {
                        switchCounter++
                        hasActiveMeasured = true
                        lastGoodNode = node
                        switchToNode(
                            node,
                            idx,
                            nodes.size,
                            "Быстрее (+${String.format("%.1f", step)} МБ/с): $node (${String.format("%.1f", spd)} МБ/с)",
                            speedMBs = spd
                        )
                    }
                }
                round++
                _state.value = _state.value.copy(roundNumber = round)
                delay(2500)
            }
            _state.value = _state.value.copy(bgSearchActive = false)
        }
    }

    fun stopBackgroundMonitor() {
        bgMonitorJob?.cancel()
        bgMonitorJob = null
        _state.value = _state.value.copy(bgSearchActive = false)
    }

    suspend fun switchToNextNode(reason: String = "повтор через другой сервер"): String? = withContext(Dispatchers.IO) {
        val nodes = if (candidateNodes.isNotEmpty()) candidateNodes else refreshNodesList()
        if (nodes.isEmpty()) return@withContext null
        val nextIdx = (currentNodeIdx + 1) % nodes.size
        val node = nodes[nextIdx]
        switchCounter++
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
        return total.coerceAtLeast(1)
    }

    private fun startEmbeddedProcessLocked(context: Context, settings: AppSettings, autoManaged: Boolean): Boolean {
        val hasBin = findMihomoBinary(context) != null

        // Reuse ONLY if our Mihomo port + API are open AND actually have real nodes!
        if (isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_MIHOMO_PORT)) {
            val apiReady = isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_API_PORT)
            if (apiReady) {
                val nodes = refreshNodesList()
                if (nodes.isNotEmpty()) {
                    _state.value = _state.value.copy(
                        running = true,
                        reachable = true,
                        embeddedAvailable = hasBin,
                        activeNode = lastGoodNode?.takeIf { nodes.contains(it) } ?: nodes.first(),
                        nodeIndex = (currentNodeIdx.coerceAtLeast(0) + 1).coerceAtMost(nodes.size),
                        nodeCount = nodes.size,
                        workingCount = responsiveNodesCount,
                        statusText = "Mihomo запущен (${nodes.size} серв., cookies выкл.)",
                        lastError = "",
                        autoManaged = _state.value.autoManaged && process?.isAlive == true
                    )
                    return true
                }
            }
            // Port is open with 0 real nodes (stale/broken core) — kill ours and restart cleanly
            stopProcessLocked()
            runCatching { Thread.sleep(250) }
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

        val subFetch = try {
            val fresh = downloadSubscriptionYaml(settings.subUrl)
            cachedSubFile.writeText(fresh.body, Charsets.UTF_8)
            fresh
        } catch (e: Exception) {
            if (cachedSubFile.exists() && cachedSubFile.length() > 20) {
                SubFetchResult(
                    body = cachedSubFile.readText(Charsets.UTF_8),
                    meta = "кэш (${cachedSubFile.length()} байт; ошибка сети: ${e.message?.take(80)})"
                )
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
            val built = buildConfigYaml(subFetch.body, workDir, subFetch.meta)
            cfgFile.writeText(built.yaml, Charsets.UTF_8)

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
            repeat(40) {
                if (!proxyOpen) proxyOpen = isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_MIHOMO_PORT, 250)
                if (!apiOpen) apiOpen = isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_API_PORT, 250)
                if (proxyOpen && apiOpen) return@repeat
                if (!proc.isAlive) return@repeat
                Thread.sleep(250)
            }

            if (proxyOpen) {
                var nodes = emptyList<String>()
                var providerNote = ""
                if (apiOpen) {
                    if (built.providerNames.isNotEmpty() || built.summary.contains("proxy-providers:") && !built.summary.contains("proxy-providers: нет")) {
                        providerNote = refreshProviders()
                    }
                    repeat(18) {
                        nodes = refreshNodesList()
                        if (nodes.isNotEmpty()) return@repeat
                        Thread.sleep(600)
                    }
                }
                if (nodes.isEmpty()) {
                    val debugSnap = collectDebugSnapshot(built, providerNote, bin, workDir, cfgFile)
                    stopProcessLocked()
                    val shortReason = when {
                        providerNote.contains("HTTP 4") || providerNote.contains("HTTP 5") || providerNote.contains("HTTP -1") ->
                            "Mihomo не смог загрузить провайдер из подписки ($providerNote)"
                        built.proxyCount > 0 ->
                            "В подписке есть ${built.proxyCount} записей proxies:, но Mihomo не смог их подключить (см. детали ниже)"
                        else ->
                            "Mihomo запустился, но не нашёл ни одного рабочего сервера (${built.summary})"
                    }
                    _state.value = MihomoState(
                        running = false,
                        reachable = false,
                        embeddedAvailable = true,
                        nodeCount = 0,
                        statusText = shortReason,
                        lastError = shortReason,
                        lastSubSummary = built.summary,
                        lastDebugDetails = debugSnap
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
                    lastSubSummary = built.summary,
                    lastDebugDetails = "",
                    autoManaged = autoManaged
                )
                true
            } else {
                val cfgCheck = runConfigTest(bin, workDir, cfgFile)
                val tailErr = runCatching {
                    if (logFile.exists()) sanitizeSecrets(logFile.readText()).takeLast(320).trim() else ""
                }.getOrDefault("")
                stopProcessLocked()
                val err = "Mihomo не запустился на :$DEFAULT_MIHOMO_PORT${if (tailErr.isNotBlank()) ": $tailErr" else " ($cfgCheck)"}"
                _state.value = MihomoState(
                    running = false,
                    reachable = false,
                    embeddedAvailable = true,
                    statusText = err,
                    lastError = err,
                    lastSubSummary = built.summary,
                    lastDebugDetails = "Проверка конфига (-t):\n$cfgCheck\n\nНачало подписки:\n${built.subPreview}"
                )
                false
            }
        } catch (e: Exception) {
            stopProcessLocked()
            val err = e.message ?: "Ошибка запуска Mihomo"
            _state.value = MihomoState(
                running = false,
                reachable = false,
                embeddedAvailable = true,
                statusText = err,
                lastError = err,
                lastDebugDetails = err
            )
            false
        }
    }

    private fun stopProcessLocked() {
        stopBackgroundMonitor()
        val p = process
        process = null
        activeNodeMBs = 0.0
        bestSeenNode = ""
        bestSeenMBs = 0.0
        if (p != null) {
            runCatching { p.destroy() }
            runCatching {
                if (!p.waitFor(500, TimeUnit.MILLISECONDS)) {
                    p.destroyForcibly()
                }
            }
        }
    }

    fun shouldSkipForSystemVpn(context: Context, settings: AppSettings): Boolean {
        return settings.proxyMode == "mihomo_sub" && settings.skipMihomoOnVpn && isSystemVpnActive(context)
    }

    suspend fun acquireForWork(
        context: Context,
        settings: AppSettings,
        onStatus: ((String) -> Unit)? = null
    ): Boolean = withContext(Dispatchers.IO) {
        if (settings.proxyMode != "mihomo_sub") return@withContext false
        if (shouldSkipForSystemVpn(context, settings)) {
            lifecycleMutex.withLock {
                if (_state.value.autoManaged && process != null) stopProcessLocked()
                _state.value = _state.value.copy(
                    running = false,
                    reachable = false,
                    activeNode = "—",
                    activeMBs = 0.0,
                    bgSearchActive = false,
                    bypassedForVpn = true,
                    lastError = "",
                    statusText = "Системный VPN активен → Mihomo пропущен"
                )
            }
            onStatus?.invoke("Системный VPN активен — работаю напрямую через VPN")
            return@withContext false
        }
        idleStopJob?.cancel()
        idleStopJob = null
        activeLeases.incrementAndGet()
        onStatus?.invoke("Обновление подписки и запуск Mihomo...")
        val started = lifecycleMutex.withLock {
            startEmbeddedProcessLocked(context, settings, autoManaged = settings.autoMihomoLifecycle)
        }
        if (started && isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_API_PORT)) {
            if (responsiveNodesCount == 0 || !lastGoodNode.isNullOrBlank() && !_state.value.activeNode.equals(lastGoodNode)) {
                selectFastestWorkingNode(limitToTest = Int.MAX_VALUE, onStatus = onStatus)
            }
            if (settings.bgProxySearch) {
                startBackgroundMonitor(settings)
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
            stopBackgroundMonitor()
            idleStopJob?.cancel()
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
                                activeMBs = 0.0,
                                bgSearchActive = false,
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
        if (shouldSkipForSystemVpn(context, settings)) {
            lifecycleMutex.withLock {
                if (_state.value.autoManaged && process != null) stopProcessLocked()
                _state.value = _state.value.copy(
                    running = false,
                    reachable = false,
                    embeddedAvailable = findMihomoBinary(context) != null,
                    activeNode = "—",
                    activeMBs = 0.0,
                    bgSearchActive = false,
                    bypassedForVpn = true,
                    lastError = "",
                    statusText = "Системный VPN активен → Mihomo пропущен"
                )
            }
            return@withContext true
        }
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
                selectFastestWorkingNode(limitToTest = Int.MAX_VALUE)
            }
            if (settings.bgProxySearch) {
                startBackgroundMonitor(settings)
            }
        }
        started
    }

    fun stopAfterQueueIfAuto() {
        if (activeLeases.get() > 0) return
        stopBackgroundMonitor()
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
                        activeMBs = 0.0,
                        bgSearchActive = false,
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
        val isRunningNow = process?.isAlive == true || (_state.value.running && _state.value.nodeCount > 0)
        if (!isRunningNow && shouldSkipForSystemVpn(context, settings)) {
            _state.value = _state.value.copy(
                running = false,
                reachable = false,
                embeddedAvailable = findMihomoBinary(context) != null,
                bypassedForVpn = true,
                lastError = "",
                statusText = "Системный VPN активен → Mihomo пропущен (откл. галочку ниже, если добавили «Качаем» в исключения VPN)"
            )
            return@withContext
        }
        val started = lifecycleMutex.withLock {
            if (isRunningNow) {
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
            selectFastestWorkingNode(limitToTest = Int.MAX_VALUE)
            if (settings.bgProxySearch) {
                startBackgroundMonitor(settings)
            }
        }
    }

    fun activeProxyUrl(settings: AppSettings, context: Context? = null): String? {
        return when (settings.proxyMode) {
            "local" -> {
                val raw = settings.proxyUrl.trim()
                val hp = parseHostPort(raw) ?: return null
                if (isPortOpen(hp.first, hp.second)) {
                    if (raw.contains("://")) raw else "http://$raw"
                } else null
            }
            "mihomo_sub" -> {
                if (context != null && shouldSkipForSystemVpn(context, settings)) return null
                if (_state.value.bypassedForVpn && settings.skipMihomoOnVpn) return null
                if (isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_MIHOMO_PORT) && _state.value.nodeCount > 0) DEFAULT_MIHOMO_URL else null
            }
            else -> null
        }
    }
}
