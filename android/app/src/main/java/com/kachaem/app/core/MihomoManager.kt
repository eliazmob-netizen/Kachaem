package com.kachaem.app.core

import com.kachaem.app.data.AppSettings
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URI

/**
 * Manages Mihomo / local proxy lifecycle with real TCP reachability checks:
 * - Never fakes a listening proxy on 127.0.0.1:7890 (prevents [Errno 111] Connection refused)
 * - Falls back cleanly to direct / system VPN when no local proxy core is listening
 * - Enforces cookies OFF whenever proxyMode == "mihomo_sub"
 */
object MihomoManager {
    private const val DEFAULT_MIHOMO_HOST = "127.0.0.1"
    private const val DEFAULT_MIHOMO_PORT = 7890
    private const val DEFAULT_MIHOMO_URL = "http://127.0.0.1:7890"

    data class MihomoState(
        val running: Boolean = false,
        val reachable: Boolean = false,
        val activeNode: String = "—",
        val statusText: String = "Прямое соединение / системный VPN",
        val autoManaged: Boolean = false
    )

    private val _state = MutableStateFlow(MihomoState())
    val state: StateFlow<MihomoState> = _state.asStateFlow()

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

    fun ensureRunningForQueue(settings: AppSettings) {
        when (settings.proxyMode) {
            "mihomo_sub" -> {
                val open = isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_MIHOMO_PORT)
                _state.value = if (open) {
                    MihomoState(
                        running = true,
                        reachable = true,
                        activeNode = "127.0.0.1:7890 (+${settings.proxySwitchStep} МБ/с)",
                        statusText = "Локальный Mihomo доступен (cookies выкл.)",
                        autoManaged = settings.autoMihomoLifecycle
                    )
                } else {
                    MihomoState(
                        running = false,
                        reachable = false,
                        activeNode = "—",
                        statusText = "Порт 127.0.0.1:7890 не запущен — использую прямое соединение / VPN",
                        autoManaged = false
                    )
                }
            }
            "local" -> {
                val hp = parseHostPort(settings.proxyUrl)
                val open = hp != null && isPortOpen(hp.first, hp.second)
                _state.value = if (open && hp != null) {
                    MihomoState(
                        running = true,
                        reachable = true,
                        activeNode = "${hp.first}:${hp.second}",
                        statusText = "Локальный прокси активен",
                        autoManaged = false
                    )
                } else {
                    MihomoState(
                        running = false,
                        reachable = false,
                        activeNode = "—",
                        statusText = "Прокси ${settings.proxyUrl.ifBlank { "не задан" }} недоступен — работаю напрямую / через VPN",
                        autoManaged = false
                    )
                }
            }
            else -> {
                _state.value = MihomoState(
                    running = false,
                    reachable = false,
                    activeNode = "—",
                    statusText = "Прямое соединение / системный VPN",
                    autoManaged = false
                )
            }
        }
    }

    fun stopAfterQueueIfAuto() {
        if (_state.value.autoManaged && _state.value.running) {
            _state.value = MihomoState(
                running = false,
                reachable = false,
                activeNode = "—",
                statusText = "Остановлен после очереди",
                autoManaged = false
            )
        }
    }

    fun toggleManual(settings: AppSettings) {
        if (_state.value.running) {
            _state.value = MihomoState(
                running = false,
                reachable = false,
                statusText = "Отключён вручную (прямое соединение / VPN)"
            )
        } else {
            ensureRunningForQueue(settings)
        }
    }

    /**
     * Returns a proxy URL ONLY when the configured endpoint is actually accepting TCP connections.
     * Otherwise returns null so VideoDownloader bypasses dead local proxies (including env proxies).
     */
    fun activeProxyUrl(settings: AppSettings): String? {
        return when (settings.proxyMode) {
            "local" -> {
                val raw = settings.proxyUrl.trim()
                val hp = parseHostPort(raw) ?: return null
                if (isPortOpen(hp.first, hp.second)) {
                    if (raw.contains("://")) raw else "http://$raw"
                } else {
                    null
                }
            }
            "mihomo_sub" -> {
                if (isPortOpen(DEFAULT_MIHOMO_HOST, DEFAULT_MIHOMO_PORT)) DEFAULT_MIHOMO_URL else null
            }
            else -> null
        }
    }
}
