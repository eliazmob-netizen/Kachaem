package com.kachaem.app.core

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.PowerManager
import androidx.core.content.ContextCompat
import com.kachaem.app.data.AppSettings
import com.kachaem.app.data.CheckSeverity
import com.kachaem.app.data.HardwareInfo
import com.kachaem.app.data.SelfCheckItem
import com.kachaem.app.data.SettingsRepository

object SelfCheckManager {
    fun runChecks(
        context: Context,
        settings: AppSettings,
        hw: HardwareInfo,
        videoEngineReady: Boolean,
        torrentEngineReady: Boolean,
        mihomoRunning: Boolean,
        proxyReachable: Boolean = false
    ): List<SelfCheckItem> {
        val items = mutableListOf<SelfCheckItem>()

        // 1. Notifications permission (Android 13+)
        val notifOk = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        } else true
        items.add(
            SelfCheckItem(
                id = "notif",
                name = "Уведомления фона",
                severity = if (notifOk) CheckSeverity.OK else CheckSeverity.WARN,
                detail = if (notifOk) "Разрешены" else "Запрещены — не будет видно прогресс",
                fixInstruction = if (notifOk) "Фоновая служба отображает прогресс штатно." else "Нажмите «Исправить» или включите уведомления в настройках приложения.",
                fixAction = if (notifOk) "" else "notif"
            )
        )

        // 2. Battery optimization exemption (critical for 100% background work)
        val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val batteryIgnored = pm?.isIgnoringBatteryOptimizations(context.packageName) == true
        items.add(
            SelfCheckItem(
                id = "battery",
                name = "Фоновая работа (батарея)",
                severity = if (batteryIgnored) CheckSeverity.OK else CheckSeverity.WARN,
                detail = if (batteryIgnored) "Без ограничений" else "Система может усыпить загрузку",
                fixInstruction = if (batteryIgnored) "Загрузки и торренты работают 100% в фоне." else "Нажмите «Исправить», чтобы Android не останавливал загрузку при выключенном экране.",
                fixAction = if (batteryIgnored) "" else "battery"
            )
        )

        // 3. Storage & free space
        val outDir = SettingsRepository(context).getDownloadDir(settings)
        val storageOk = outDir.exists() && outDir.canWrite() && hw.freeDiskGb >= 1.5
        items.add(
            SelfCheckItem(
                id = "storage",
                name = "Хранилище и место",
                severity = when {
                    !outDir.exists() || !outDir.canWrite() -> CheckSeverity.ERROR
                    hw.freeDiskGb < 1.5 -> CheckSeverity.WARN
                    else -> CheckSeverity.OK
                },
                detail = "Свободно ${hw.freeDiskGb} ГБ (${outDir.name})",
                fixInstruction = when {
                    !outDir.canWrite() -> "Проверьте доступ к папке Загрузки в настройках Android."
                    hw.freeDiskGb < 1.5 -> "Освободите минимум 1.5–3 ГБ для крупных видео и торрентов."
                    else -> "Папка готова к записи."
                },
                fixAction = if (storageOk) "" else "storage"
            )
        )

        // 4. Video downloader engine
        items.add(
            SelfCheckItem(
                id = "ytdlp",
                name = "Движок видео (yt-dlp + ffmpeg)",
                severity = if (videoEngineReady) CheckSeverity.OK else CheckSeverity.ERROR,
                detail = if (videoEngineReady) "Инициализирован" else "Не удалось запустить",
                fixInstruction = if (videoEngineReady) "Готов к загрузке и перекодировке аудио/видео." else "Перезапустите приложение или очистите кэш «Качаем».",
                fixAction = if (videoEngineReady) "" else "rescan"
            )
        )

        // 5. Torrent engine (Android only)
        items.add(
            SelfCheckItem(
                id = "torrent",
                name = "Торрент-движок (libtorrent4j)",
                severity = if (torrentEngineReady) CheckSeverity.OK else CheckSeverity.WARN,
                detail = if (torrentEngineReady) "Готов (magnet и .torrent)" else "Ожидает старта службы",
                fixInstruction = if (torrentEngineReady) "Перехват magnet: и .torrent активен." else "Добавьте ссылку или нажмите «Проверить» для повторной инициализации.",
                fixAction = if (torrentEngineReady) "" else "rescan"
            )
        )

        // 6. Network
        val netOk = hw.networkType != "Нет сети"
        items.add(
            SelfCheckItem(
                id = "net",
                name = "Подключение к сети",
                severity = if (netOk) CheckSeverity.OK else CheckSeverity.ERROR,
                detail = hw.networkType,
                fixInstruction = if (netOk) "Сеть доступна." else "Включите Wi-Fi или мобильные данные.",
                fixAction = if (netOk) "" else "rescan"
            )
        )

        // 7. Proxy / Mihomo reachability & cookies protection
        if (settings.proxyMode == "mihomo_sub") {
            val subOk = settings.subUrl.isNotBlank()
            val binOk = MihomoManager.findMihomoBinary(context) != null
            val lastErr = MihomoManager.state.value.lastError
            val ckSafe = settings.cookieMode == "none"
            items.add(
                SelfCheckItem(
                    id = "mihomo",
                    name = "Встроенный Mihomo (:7890)",
                    severity = when {
                        !binOk || !subOk -> CheckSeverity.ERROR
                        lastErr.isNotBlank() -> CheckSeverity.ERROR
                        proxyReachable || mihomoRunning -> CheckSeverity.OK
                        else -> CheckSeverity.OK
                    },
                    detail = when {
                        !binOk -> "В APK отсутствует ядро libmihomo.so"
                        !subOk -> "Не указана ссылка на подписку Mihomo / Clash"
                        lastErr.isNotBlank() -> lastErr.take(180)
                        proxyReachable || mihomoRunning -> "Запущен (${MihomoManager.state.value.activeNode})"
                        else -> "Готов к автозапуску при открытии ссылки"
                    },
                    fixInstruction = when {
                        !subOk -> "Укажите ссылку на Clash/Mihomo YAML подписку в «Настройках»."
                        lastErr.isNotBlank() -> "Проверьте формат подписки (нужен Clash YAML) и откройте «Лог Mihomo» в «Настройках»."
                        else -> "Запустится автоматически перед чтением ссылки и переберёт серверы до рабочего."
                    },
                    fixAction = if (lastErr.isNotBlank()) "proxy_off" else ""
                )
            )
            items.add(
                SelfCheckItem(
                    id = "cookies",
                    name = "Защита cookies (Mihomo)",
                    severity = if (ckSafe) CheckSeverity.OK else CheckSeverity.WARN,
                    detail = if (ckSafe) "Cookies отключены" else "Cookies нужно выключить!",
                    fixInstruction = if (ckSafe) "Аккаунт защищён при переборе серверов." else "Нажмите «Исправить», чтобы принудительно отключить cookies.",
                    fixAction = if (ckSafe) "" else "mihomo_cookies"
                )
            )
        } else if (settings.proxyMode == "local") {
            items.add(
                SelfCheckItem(
                    id = "local_proxy",
                    name = "Локальный прокси",
                    severity = if (proxyReachable) CheckSeverity.OK else CheckSeverity.WARN,
                    detail = if (proxyReachable) "Отвечает (${settings.proxyUrl})" else "Недоступен (${settings.proxyUrl.ifBlank { "не задан" }})",
                    fixInstruction = if (proxyReachable) {
                        "Прокси готов к работе."
                    } else {
                        "Запустите прокси-приложение на телефоне или нажмите «Исправить», чтобы переключиться на прямое соединение / VPN."
                    },
                    fixAction = if (proxyReachable) "" else "proxy_off"
                )
            )
        }

        return items
    }
}
