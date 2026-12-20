package com.sonoscontroller.android

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL

/** Loads bounded artwork from a media provider, HTTPS, or the connected speaker. */
internal fun loadArtwork(context: Context, location: String, speakerAddress: String): Bitmap? {
    if (location.isBlank()) return null
    return runCatching {
        val resolved = if (location.startsWith("/") && speakerAddress.isNotBlank()) {
            URL("http://$speakerAddress:1400$location").toString()
        } else location
        val uri = Uri.parse(resolved)
        val bytes = when (uri.scheme?.lowercase()) {
            "content", "android.resource" -> context.contentResolver.openInputStream(uri)?.use(::readArtworkBytes)
            "http", "https" -> {
                require(uri.scheme.equals("https", ignoreCase = true) ||
                    (uri.host == speakerAddress && uri.port == 1400))
                val connection = URL(resolved).openConnection() as HttpURLConnection
                try {
                    connection.connectTimeout = 3000
                    connection.readTimeout = 3000
                    connection.instanceFollowRedirects = false
                    check(connection.responseCode in 200..299)
                    connection.inputStream.use(::readArtworkBytes)
                } finally {
                    connection.disconnect()
                }
            }
            else -> null
        } ?: return@runCatching null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return@runCatching null
        var sample = 1
        while (bounds.outWidth / sample > 1024 || bounds.outHeight / sample > 1024) sample *= 2
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample })
    }.getOrNull()
}

private fun readArtworkBytes(input: InputStream): ByteArray {
    val maximum = 4 * 1024 * 1024
    val output = ByteArrayOutputStream()
    val buffer = ByteArray(8192)
    while (true) {
        val count = input.read(buffer)
        if (count < 0) break
        if (output.size() + count > maximum) error("Artwork is too large")
        output.write(buffer, 0, count)
    }
    return output.toByteArray()
}
