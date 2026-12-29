package com.kachaem.app.core

import android.content.Context
import com.kachaem.app.data.AppSettings
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URI
import java.net.URL
import java.util.concurrent.atomic.AtomicInteger

/**
 * Manages the REAL embedded Mihomo core (`libmihomo.so` packaged in jniLibs):
 * - Automatically downloads the user's Clash/Mihomo subscription YAML (with cached fallback)
 * - Generates config with mixed-port 7890, controller 9090, DNS & url-test fastest-server selection
 * - Auto-starts BEFORE probing links AND BEFORE downloading the queue
 * - Auto-stops automatically once both link inspection and queue finish
 * - Enforces cookies OFF whenever proxyMode == "mihomo_sub"
 */
object MihomoManager {
    private const val DEFAULT_MIHOMO_HOST = "127.0.0.1"
    private const val DEFAULT_MIHOMO_PORT = 7890
    private const val DEFAULT_API_PORT = 9090
    private const val DEFAULT_MIHOMO_URL = "http://127.0.0.1:7890"

    data class MihomoState(
        val running: Boolean = false,
        val reachable: Boolean = false,
        val embeddedAvailable: Boolean = false,
        val activeNode: String = "—",
        val statusText: String = "Остановлен",
        val autoManaged: Boolean = false
    )

    private val _state = MutableStateFlow(MihomoState())
    val state: StateFlow<MihomoState> = _state.asStateFlow()

    private val lifecycleMutex = Mutex()
    private val activeLeases = AtomicInteger(0)

    @Volatile
    private var process: Process? = null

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
                // Stop on next top-level YAML key (no leading whitespace)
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
        throw IllegalStateException("Слишком много перенаправлений при загрузке подписки")
    }

    private fun buildConfigYaml(rawSubYaml: String): String {
        val proxiesBlock = extractYamlTopSection(rawSubYaml, "proxies")
        val providersBlock = extractYamlTopSection(rawSubYaml, "proxy-providers")
        if (proxiesBlock.isBlank() && providersBlock.isBlank()) {
            throw IllegalStateException("В подписке не найден блок proxies: или proxy-providers: (нужен Clash/Mihomo YAML)")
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
            appendLine("  - name: YT_ACTIVE")
            appendLine("    type: url-test")
            appendLine("    include-all: true")
            appendLine("    url: 'https://www.gstatic.com/generate_204'")
            appendLine("    interval: 180")
            appendLine("    tolerance: 50")
            appendLine()
            appendLine("rules:")
            appendLine("  - MATCH,YT_ACTIVE")
        }
    }

    private fun startEmbeddedProcessLocked(context: Context, settings: AppSettings, autoManaged: Boolean): Boolean {
        val hasBin = findMihomoBinary(context) != null
        // Already alive?
        if (isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_MIHOMO_PORT)) {
            _state.value = MihomoState(
                running = true,
                reachable = true,
                embeddedAvailable = hasBin,
                activeNode = "127.0.0.1:$DEFAULT_MIHOMO_PORT (автовыбор)",
                statusText = if (process?.isAlive == true) {
                    "Mihomo запущен (автовыбор лучшего сервера, cookies выкл.)"
                } else {
                    "Внешний Mihomo/прокси активен на :$DEFAULT_MIHOMO_PORT"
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
                statusText = "Встроенное ядро Mihomo не найдено в APK — пересоберите APK через GitHub Actions"
            )
            return false
        }
        if (settings.subUrl.isBlank()) {
            _state.value = MihomoState(
                running = false,
                reachable = false,
                embeddedAvailable = true,
                statusText = "Укажите ссылку на подписку Mihomo / Clash в настройках"
            )
            return false
        }

        _state.value = MihomoState(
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
                _state.value = MihomoState(
                    running = true,
                    reachable = true,
                    embeddedAvailable = true,
                    activeNode = "YT_ACTIVE (url-test)",
                    statusText = if (settings.bgProxySearch) {
                        "Mihomo ВКЛ — автоподбор самого быстрого сервера (cookies выкл.)"
                    } else {
                        "Mihomo ВКЛ на :$DEFAULT_MIHOMO_PORT (cookies выкл.)"
                    },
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
                    statusText = "Mihomo не открыл порт :$DEFAULT_MIHOMO_PORT${if (tailErr.isNotBlank()) ": $tailErr" else ""}"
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
        if (settings.proxyMode != "mihomo_sub") {
            return@withContext false
        }
        activeLeases.incrementAndGet()
        lifecycleMutex.withLock {
            startEmbeddedProcessLocked(context, settings, autoManaged = settings.autoMihomoLifecycle)
        }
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
                        statusText = "Остановлен автоматически после завершения",
                        autoManaged = false
                    )
                }
            }
        }
    }

    suspend fun ensureRunningForQueue(context: Context, settings: AppSettings) = withContext(Dispatchers.IO) {
        lifecycleMutex.withLock {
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
                }
                else -> {
                    _state.value = MihomoState(
                        running = false,
                        reachable = false,
                        embeddedAvailable = findMihomoBinary(context) != null,
                        activeNode = "—",
                        statusText = "Прямое соединение / системный VPN"
                    )
                }
            }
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
                statusText = "Остановлен автоматически после очереди",
                autoManaged = false
            )
        }
    }

    suspend fun toggleManual(context: Context, settings: AppSettings) = withContext(Dispatchers.IO) {
        lifecycleMutex.withLock {
            if (process?.isAlive == true || _state.value.running) {
                stopProcessLocked()
                _state.value = MihomoState(
                    running = false,
                    reachable = false,
                    embeddedAvailable = findMihomoBinary(context) != null,
                    statusText = "Остановлен вручную"
                )
            } else {
                startEmbeddedProcessLocked(context, settings, autoManaged = false)
            }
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
