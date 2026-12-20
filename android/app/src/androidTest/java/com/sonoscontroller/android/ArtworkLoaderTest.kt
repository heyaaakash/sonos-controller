package com.sonoscontroller.android

import android.graphics.Bitmap
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import java.io.ByteArrayOutputStream
import java.net.InetAddress
import java.net.ServerSocket
import kotlin.concurrent.thread

@RunWith(AndroidJUnit4::class)
class ArtworkLoaderTest {
    @Test
    fun loadsArtworkFromConnectedSpeaker() {
        val image = Bitmap.createBitmap(24, 16, Bitmap.Config.ARGB_8888)
        val output = ByteArrayOutputStream()
        image.compress(Bitmap.CompressFormat.PNG, 100, output)
        val bytes = output.toByteArray()
        image.recycle()
        ServerSocket(1400, 1, InetAddress.getByName("127.0.0.1")).use { server ->
            server.soTimeout = 5000
            val worker = thread {
                server.accept().use { socket ->
                    socket.soTimeout = 5000
                    val reader = socket.getInputStream().bufferedReader()
                    while (true) {
                        val line = reader.readLine() ?: break
                        if (line.isEmpty()) break
                    }
                    val response = socket.getOutputStream()
                    response.write("HTTP/1.1 200 OK\r\nContent-Type: image/png\r\nContent-Length: ${bytes.size}\r\nConnection: close\r\n\r\n".toByteArray())
                    response.write(bytes)
                    response.flush()
                }
            }
            val context = InstrumentationRegistry.getInstrumentation().targetContext
            val artwork = loadArtwork(context, "/cover.png", "127.0.0.1")
            worker.join(5000)
            assertNotNull(artwork)
            assertEquals(24, artwork?.width)
            assertEquals(16, artwork?.height)
            artwork?.recycle()
        }
    }

    @Test
    fun rejectsCleartextArtworkFromOtherHosts() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        assertNull(loadArtwork(context, "http://example.com/cover.png", "192.168.1.2"))
    }
}
