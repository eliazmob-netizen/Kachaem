package com.kachaem.app.core

import com.kachaem.app.data.AppSettings
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Manages Mihomo auto-lifecycle synced with the download queue:
 * - Auto-starts when any task begins downloading (if autoMihomoLifecycle is enabled)
 * - Auto-stops immediately once the active queue finishes
 * - Enforces cookies OFF whenever proxyMode == "mihomo_sub"
 */
object MihomoManager {
    data class MihomoState(
        val running: Boolean = false,
        val activeNode: String = "—",
        val statusText: String = "Остановлен",
        val autoManaged: Boolean = false
    )

    private val _state = MutableStateFlow(MihomoState())
    val state: StateFlow<MihomoState> = _state.asStateFlow()

    fun ensureRunningForQueue(settings: AppSettings) {
        if (settings.proxyMode != "mihomo_sub" || settings.subUrl.isBlank()) return
        if (!settings.autoMihomoLifecycle) return
        if (_state.value.running) return
        _state.value = MihomoState(
            running = true,
            activeNode = "Автоподбор (+${settings.proxySwitchStep} МБ/с)",
            statusText = if (settings.bgProxySearch) "Активен (фон по кругу, cookies выкл.)" else "Активен (cookies выкл.)",
            autoManaged = true
        )
    }

    fun stopAfterQueueIfAuto() {
        if (_state.value.autoManaged && _state.value.running) {
            _state.value = MihomoState(
                running = false,
                activeNode = "—",
                statusText = "Остановлен автоматически после загрузки",
                autoManaged = false
            )
        }
    }

    fun toggleManual(settings: AppSettings) {
        if (_state.value.running) {
            _state.value = MihomoState(running = false, statusText = "Остановлен вручную")
        } else if (settings.subUrl.isNotBlank()) {
            _state.value = MihomoState(
                running = true,
                activeNode = "Автоподбор (+${settings.proxySwitchStep} МБ/с)",
                statusText = "Активен (вручную, cookies выкл.)",
                autoManaged = false
            )
        }
    }

    fun activeProxyUrl(settings: AppSettings): String? {
        return when (settings.proxyMode) {
            "local" -> settings.proxyUrl.trim().takeIf { it.isNotEmpty() }
            "mihomo_sub" -> if (_state.value.running) "http://127.0.0.1:7890" else null
            else -> null
        }
    }
}
