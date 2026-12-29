package com.kachaem.app.core

import android.app.ActivityManager
import android.content.Context
import android.media.MediaCodecList
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Environment
import android.os.PowerManager
import android.os.StatFs
import com.kachaem.app.data.HardwareInfo
import kotlin.math.roundToInt

object HardwareInspector {
    fun inspect(context: Context): HardwareInfo {
        val cores = Runtime.getRuntime().availableProcessors().coerceAtLeast(1)
        val abis = Build.SUPPORTED_ABIS.joinToString(", ")

        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        val mi = ActivityManager.MemoryInfo()
        am?.getMemoryInfo(mi)
        val totalRamGb = ((mi.totalMem.toDouble() / (1024.0 * 1024.0 * 1024.0)) * 10.0).roundToInt() / 10.0

        val freeDiskGb = try {
            val stat = StatFs(Environment.getExternalStorageDirectory().path)
            val bytes = stat.availableBlocksLong * stat.blockSizeLong
            ((bytes.toDouble() / (1024.0 * 1024.0 * 1024.0)) * 10.0).roundToInt() / 10.0
        } catch (_: Exception) {
            0.0
        }

        val hwCodecs = try {
            val list = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
            val found = mutableSetOf<String>()
            for (c in list) {
                if (!c.isEncoder) continue
                val n = c.name.lowercase()
                if (n.contains("omx.google") || n.contains("c2.android")) continue
                for (t in c.supportedTypes) {
                    when {
                        t.equals("video/avc", true) -> found.add("H.264 HW")
                        t.equals("video/hevc", true) -> found.add("HEVC HW")
                        t.equals("video/av01", true) -> found.add("AV1 HW")
                    }
                }
            }
            if (found.isEmpty()) "Только программные" else found.joinToString(", ")
        } catch (_: Exception) {
            "Не определены"
        }

        val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val batterySaver = pm?.isPowerSaveMode == true

        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        val netType = try {
            val caps = cm?.getNetworkCapabilities(cm.activeNetwork)
            when {
                caps == null -> "Нет сети"
                caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "Wi-Fi"
                caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "Ethernet"
                caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "Мобильная сеть"
                else -> "Подключено"
            }
        } catch (_: Exception) {
            "Неизвестно"
        }

        val recParallel = when {
            batterySaver -> 1
            totalRamGb >= 6.0 && cores >= 8 -> 3
            totalRamGb >= 4.0 && cores >= 4 -> 2
            else -> 1
        }
        val recFragments = when {
            batterySaver -> 2
            cores >= 8 -> 4
            else -> 2
        }
        val hint = if (batterySaver) {
            "Включено энергосбережение — снижено до 1 потока и 2 фрагментов."
        } else {
            "Оптимально под устройство: параллельно $recParallel, фрагменты -N $recFragments."
        }

        return HardwareInfo(
            cpuCores = cores,
            abis = abis,
            totalRamGb = totalRamGb,
            freeDiskGb = freeDiskGb,
            hwCodecs = hwCodecs,
            batterySaver = batterySaver,
            networkType = netType,
            recParallel = recParallel,
            recFragments = recFragments,
            recHint = hint
        )
    }
}
