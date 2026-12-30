package com.kachaem.app.core

import android.content.Context
import android.os.Build
import com.kachaem.app.BuildConfig
import com.kachaem.app.data.AppSettings
import com.kachaem.app.data.DownloadTask
import com.kachaem.app.data.SettingsRepository
import com.kachaem.app.data.TaskStatus
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.URL

data class DoctorStep(
    val title: String,
    val status: String, // "ok", "warn", "err"
    val detail: String
)

data class DoctorReport(
    val steps: List<DoctorStep>,
    val learnedClient: String? = null,
    val verdict: String,
    val fullReportText: String
)

/**
 * On-device self-healing diagnostic agent («ИИ-доктор»).
 * Runs real end-to-end checks on the phone without needing any external AI API key:
 * 1. Network, system VPN & double-tunnel detection
 * 2. yt-dlp version check + automatic update (NIGHTLY -> STABLE)
 * 3. Mihomo core & subscription verification (detects fake COMPATIBLE node)
 * 4. Real HTTP probe to youtube.com/generate_204
 * 5. Live yt-dlp strategy sweep (android_vr / tv / ios / mweb / web_safari / auto)
 *    and automatically saves the winning strategy to AppSettings!
 * 6. Builds a copyable plain-text diagnostic report including mihomo.log & last errors.
 */
object SmartDoctor {
    private const val TEST_YOUTUBE_URL = "https://www.youtube.com/watch?v=jNQXAC9IVRw"
    private const val TEST_204_URL = "https://www.youtube.com/generate_204"

    private fun testHttp204(proxyUrl: String?): Pair<Boolean, String> {
        val t0 = System.currentTimeMillis()
        return try {
            val url = URL(TEST_204_URL)
            val conn = if (!proxyUrl.isNullOrBlank()) {
                val hp = MihomoManager.parseHostPort(proxyUrl)
                if (hp != null) {
                    val p = Proxy(Proxy.Type.HTTP, InetSocketAddress(hp.first, hp.second))
                    url.openConnection(p) as HttpURLConnection
                } else {
                    url.openConnection() as HttpURLConnection
                }
            } else {
                url.openConnection() as HttpURLConnection
            }
            conn.apply {
                connectTimeout = 8000
                readTimeout = 8000
                requestMethod = "GET"
                setRequestProperty("User-Agent", "Mozilla/5.0")
            }
            val code = conn.responseCode
            val ms = System.currentTimeMillis() - t0
            conn.disconnect()
            if (code in 200..399) {
                true to "HTTP $code (${ms} мс)"
            } else {
                false to "HTTP $code (${ms} мс)"
            }
        } catch (e: Exception) {
            false to (e.message ?: e.javaClass.simpleName).take(140)
        }
    }

    suspend fun runFullDiagnosis(
        context: Context,
        settings: AppSettings,
        tasks: List<DownloadTask>,
        autoUpdateEngine: Boolean = true,
        onProgress: (String) -> Unit
    ): DoctorReport = withContext(Dispatchers.IO) {
        val steps = mutableListOf<DoctorStep>()
        val repo = SettingsRepository(context)
        val vpnOn = MihomoManager.isSystemVpnActive(context)
        val hw = HardwareInspector.inspect(context)

        // Step 1: Network & VPN check
        onProgress("1/5 · Анализ сети и VPN...")
        val doubleTunnel = vpnOn && settings.proxyMode == "mihomo_sub"
        steps.add(
            DoctorStep(
                title = "Сеть и VPN",
                status = when {
                    hw.networkType == "Нет сети" -> "err"
                    doubleTunnel -> "warn"
                    else -> "ok"
                },
                detail = buildString {
                    append("${hw.networkType} · системный VPN: ${if (vpnOn) "ВКЛ" else "выкл."}")
                    append(" · режим: ${settings.proxyMode.ifBlank { "direct/VPN" }}")
                    if (doubleTunnel) append("\nВНИМАНИЕ: двойной туннель (VPN + Mihomo). Выберите «Прямое / системный VPN» или выключите системный VPN.")
                }
            )
        )

        // Step 2: yt-dlp version & optional update
        onProgress("2/5 · Проверка и обновление yt-dlp...")
        VideoDownloader.ensureInit(context)
        val verBefore = VideoDownloader.getVersion(context)
        val updateMsg = if (autoUpdateEngine) {
            VideoDownloader.updateEngine(context, preferNightly = true)
                .getOrElse { "Не удалось обновить: ${it.message?.take(100)}" }
        } else {
            "Автообновление пропущено"
        }
        val verAfter = VideoDownloader.getVersion(context)
        steps.add(
            DoctorStep(
                title = "Движок yt-dlp",
                status = if (VideoDownloader.isReady) "ok" else "err",
                detail = "Версия: $verAfter (была: $verBefore)\n$updateMsg"
            )
        )

        // Step 3: Mihomo & subscription audit
        var activeProxy: String? = null
        if (settings.proxyMode == "mihomo_sub") {
            onProgress("3/5 · Проверка Mihomo и подписки...")
            val started = MihomoManager.ensureRunningForQueue(context, settings)
            val st = MihomoManager.state.value
            activeProxy = MihomoManager.activeProxyUrl(settings)
            steps.add(
                DoctorStep(
                    title = "Mihomo и подписка",
                    status = when {
                        started && st.nodeCount > 0 -> "ok"
                        else -> "err"
                    },
                    detail = buildString {
                        if (st.lastSubSummary.isNotBlank()) appendLine(st.lastSubSummary)
                        appendLine("Реальных серверов: ${st.nodeCount} (ответили YouTube: ${st.workingCount})")
                        append("Статус: ${st.lastError.ifBlank { st.statusText }}")
                        if (!started && st.lastDebugDetails.isNotBlank()) {
                            appendLine()
                            appendLine()
                            append(st.lastDebugDetails.take(700))
                        }
                    }
                )
            )
        } else if (settings.proxyMode == "local") {
            activeProxy = MihomoManager.activeProxyUrl(settings)
            steps.add(
                DoctorStep(
                    title = "Локальный прокси",
                    status = if (activeProxy != null) "ok" else "warn",
                    detail = if (activeProxy != null) "Доступен: $activeProxy" else "Не отвечает: ${settings.proxyUrl}"
                )
            )
        } else {
            steps.add(
                DoctorStep(
                    title = "Режим подключения",
                    status = "ok",
                    detail = if (vpnOn) "Используется системный VPN напрямую." else "Прямое соединение без прокси."
                )
            )
        }

        // Step 4: HTTP 204 test to YouTube
        onProgress("4/5 · Проверка связи с YouTube...")
        val (ytOk, ytDetail) = testHttp204(activeProxy)
        steps.add(
            DoctorStep(
                title = "Доступ к youtube.com",
                status = if (ytOk) "ok" else "err",
                detail = "${if (activeProxy != null) "Через $activeProxy" else "Напрямую/VPN"} → $ytDetail"
            )
        )

        // Step 5: Live yt-dlp player_client strategy sweep (skip if mihomo_sub failed to start)
        val mihomoFailed = settings.proxyMode == "mihomo_sub" && MihomoManager.state.value.nodeCount == 0
        val clients = VideoDownloader.buildOrderedClients(settings.preferredClient)
        val clientResults = mutableListOf<String>()
        var winningClient: String? = null

        if (mihomoFailed) {
            steps.add(
                DoctorStep(
                    title = "Подбор стратегии yt-dlp",
                    status = "warn",
                    detail = "Пропущено: сначала нужно запустить Mihomo с реальными серверами (или переключиться на системный VPN)."
                )
            )
        } else {
            onProgress("5/5 · Подбор рабочего клиента YouTube (android_vr / tv / ios)...")
            for (client in clients) {
                val label = client.ifBlank { "auto" }
                onProgress("5/5 · Тестирую стратегию [$label]...")
                val req = YoutubeDLRequest(TEST_YOUTUBE_URL).apply {
                    addOption("--dump-single-json")
                    addOption("--no-playlist")
                    addOption("--force-ipv4")
                    addOption("--geo-bypass")
                    addOption("--socket-timeout", "12")
                    addOption("--retries", "1")
                    if (!activeProxy.isNullOrBlank()) {
                        addOption("--proxy", activeProxy)
                    }
                    if (client.isNotBlank()) {
                        addOption("--extractor-args", "youtube:player_client=$client")
                    }
                }
                try {
                    val resp = YoutubeDL.getInstance().execute(req)
                    if (resp.out.contains("\"formats\"") || resp.out.contains("\"title\"")) {
                        clientResults.add("[$label]: OK")
                        winningClient = client
                        break
                    } else {
                        clientResults.add("[$label]: пустой ответ")
                    }
                } catch (e: Exception) {
                    val shortErr = (e.message ?: "ошибка").lineSequence()
                        .firstOrNull { it.contains("ERROR:") } ?: (e.message ?: "ошибка")
                    clientResults.add("[$label]: ${shortErr.take(90)}")
                }
            }

            if (winningClient != null) {
                repo.saveSettings(settings.copy(preferredClient = winningClient))
                steps.add(
                    DoctorStep(
                        title = "Подбор стратегии yt-dlp",
                        status = "ok",
                        detail = "Найдена рабочая стратегия: [${winningClient.ifBlank { "auto" }}] (сохранена автоматически!)\n" +
                            clientResults.joinToString("\n")
                    )
                )
            } else {
                steps.add(
                    DoctorStep(
                        title = "Подбор стратегии yt-dlp",
                        status = "err",
                        detail = "Ни один клиент не смог открыть тестовое видео:\n" +
                            clientResults.joinToString("\n")
                    )
                )
            }
        }

        // Build final verdict using actual Mihomo/network reason
        val mihomoErr = MihomoManager.state.value.lastError.ifBlank { MihomoManager.state.value.statusText }
        val verdict = when {
            winningClient != null ->
                "Готово! Рабочая стратегия [${winningClient.ifBlank { "auto" }}] найдена и применена. Теперь можно повторять загрузки."
            mihomoFailed ->
                "Ошибка запуска Mihomo: $mihomoErr\nНажмите «Скопировать отчёт» ниже и пришлите его — там будут детали подписки и лог ядра."
            !ytOk ->
                "Причина найдена: YouTube недоступен в текущем соединении ($ytDetail). Включите рабочий системный VPN или рабочую подписку Mihomo."
            else ->
                "YouTube доступен, но все клиенты yt-dlp отклонены (возможна блокировка IP «не бот»). Смените сервер VPN и нажмите «Скопировать отчёт»."
        }

        // Build copyable report
        val recentErrors = tasks.filter { it.status == TaskStatus.ERROR }.take(2)
        val mihomoTail = MihomoManager.readLogTail(context, 900)
        val reportText = buildString {
            appendLine("=== Качаем Android v${BuildConfig.VERSION_NAME} (b${BuildConfig.VERSION_CODE}) ===")
            appendLine("Android: ${Build.VERSION.RELEASE} (SDK ${Build.VERSION.SDK_INT}) · ${Build.MANUFACTURER} ${Build.MODEL}")
            appendLine("Сеть: ${hw.networkType} · VPN: $vpnOn · ProxyMode: '${settings.proxyMode}'")
            appendLine("yt-dlp: $verAfter · preferredClient: '${winningClient ?: settings.preferredClient}'")
            appendLine("Mihomo: running=${MihomoManager.state.value.running}, nodes=${MihomoManager.state.value.nodeCount}, working=${MihomoManager.state.value.workingCount}, sub=${MihomoManager.state.value.lastSubSummary}")
            if (MihomoManager.state.value.lastError.isNotBlank()) {
                appendLine("Mihomo lastError: ${MihomoManager.state.value.lastError}")
            }
            appendLine()
            appendLine("ВЕРДИКТ: $verdict")
            appendLine()
            steps.forEach { s ->
                appendLine("[${s.status.uppercase()}] ${s.title}: ${s.detail.replace("\n", " | ")}")
            }
            if (recentErrors.isNotEmpty()) {
                appendLine()
                appendLine("Последние ошибки очереди:")
                recentErrors.forEach { t ->
                    appendLine("- ${t.title.take(60)}: ${t.errorText.take(220).replace("\n", " ")}")
                }
            }
            if (settings.proxyMode == "mihomo_sub") {
                if (MihomoManager.state.value.lastDebugDetails.isNotBlank()) {
                    appendLine()
                    appendLine("Диагностика Mihomo:")
                    appendLine(MihomoManager.state.value.lastDebugDetails)
                }
                appendLine()
                appendLine("Лог Mihomo:")
                appendLine(mihomoTail)
            }
        }

        DoctorReport(
            steps = steps,
            learnedClient = winningClient,
            verdict = verdict,
            fullReportText = reportText
        )
    }
}
