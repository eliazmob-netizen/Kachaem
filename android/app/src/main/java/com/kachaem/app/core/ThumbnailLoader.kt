package com.kachaem.app.core

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.URI
import java.net.URL
import java.security.MessageDigest

object ThumbnailLoader {
    private val memoryCache = LruCache<String, ImageBitmap>(24)

    private fun cacheFile(context: Context, url: String): File {
        val dir = File(context.cacheDir, "thumbs").apply { mkdirs() }
        val hash = MessageDigest.getInstance("SHA-1")
            .digest(url.toByteArray())
            .joinToString("") { "%02x".format(it) }
        return File(dir, "$hash.img")
    }

    private fun decodeSampled(bytes: ByteArray, maxDim: Int = 720): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        var sample = 1
        val longest = maxOf(bounds.outWidth, bounds.outHeight)
        while (longest / sample > maxDim) sample *= 2
        val opts = BitmapFactory.Options().apply { inSampleSize = sample }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
    }

    private fun openWithOptionalProxy(url: String, proxyUrl: String?): HttpURLConnection {
        val u = URL(url)
        val conn = if (!proxyUrl.isNullOrBlank()) {
            val parsed = runCatching { URI(proxyUrl.trim()) }.getOrNull()
            val host = parsed?.host
            val port = parsed?.port ?: -1
            if (!host.isNullOrBlank() && port > 0) {
                val pType = if (parsed.scheme?.startsWith("socks", true) == true) Proxy.Type.SOCKS else Proxy.Type.HTTP
                u.openConnection(Proxy(pType, InetSocketAddress(host, port))) as HttpURLConnection
            } else {
                u.openConnection() as HttpURLConnection
            }
        } else {
            u.openConnection() as HttpURLConnection
        }
        conn.connectTimeout = 7000
        conn.readTimeout = 9000
        conn.instanceFollowRedirects = true
        conn.setRequestProperty("User-Agent", "Mozilla/5.0 (Android) Kachaem")
        return conn
    }

    suspend fun load(context: Context, url: String, proxyUrl: String? = null): ImageBitmap? {
        val clean = url.trim()
        if (!clean.startsWith("http://", true) && !clean.startsWith("https://", true)) return null
        memoryCache.get(clean)?.let { return it }

        return withContext(Dispatchers.IO) {
            val file = cacheFile(context, clean)
            if (file.exists() && file.length() > 128L) {
                val bmp = runCatching { decodeSampled(file.readBytes()) }.getOrNull()
                if (bmp != null) {
                    val img = bmp.asImageBitmap()
                    memoryCache.put(clean, img)
                    return@withContext img
                }
            }

            // Try with proxy first (if configured), then direct fallback so thumbnails load even after Mihomo stops
            val attempts = if (!proxyUrl.isNullOrBlank()) listOf(proxyUrl, null) else listOf(null)
            for (px in attempts) {
                val bytes = runCatching {
                    val conn = openWithOptionalProxy(clean, px)
                    try {
                        if (conn.responseCode in 200..299) {
                            conn.inputStream.use { it.readBytes() }
                        } else null
                    } finally {
                        conn.disconnect()
                    }
                }.getOrNull()

                if (bytes != null && bytes.size > 128) {
                    val bmp = runCatching { decodeSampled(bytes) }.getOrNull()
                    if (bmp != null) {
                        runCatching { file.writeBytes(bytes) }
                        val img = bmp.asImageBitmap()
                        memoryCache.put(clean, img)
                        return@withContext img
                    }
                }
            }
            null
        }
    }
}

@Composable
fun rememberVideoThumbnail(url: String, proxyUrl: String? = null): ImageBitmap? {
    val context = LocalContext.current.applicationContext
    var bitmap by remember(url) { mutableStateOf<ImageBitmap?>(null) }
    LaunchedEffect(url, proxyUrl) {
        bitmap = if (url.isBlank()) null else ThumbnailLoader.load(context, url, proxyUrl)
    }
    return bitmap
}
