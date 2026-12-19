package com.sonoscontroller.android

import org.junit.Assert.assertEquals
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder

class WavHeaderTest {
    @Test
    fun headerDescribesStereo48kHzPcmForSonos() {
        val header = streamingWavHeader()
        assertEquals(44, header.size)
        assertEquals("RIFF", String(header, 0, 4, Charsets.US_ASCII))
        assertEquals("WAVE", String(header, 8, 4, Charsets.US_ASCII))
        assertEquals("data", String(header, 36, 4, Charsets.US_ASCII))
        val fields = ByteBuffer.wrap(header).order(ByteOrder.LITTLE_ENDIAN)
        assertEquals(1, fields.getShort(20).toInt())
        assertEquals(2, fields.getShort(22).toInt())
        assertEquals(48000, fields.getInt(24))
        assertEquals(192000, fields.getInt(28))
        assertEquals(4, fields.getShort(32).toInt())
        assertEquals(16, fields.getShort(34).toInt())
        assertEquals(0x7ffff000, fields.getInt(40))
    }
}
