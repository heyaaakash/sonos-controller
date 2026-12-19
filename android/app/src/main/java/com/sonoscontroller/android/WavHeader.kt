package com.sonoscontroller.android

import java.nio.ByteBuffer
import java.nio.ByteOrder

internal fun streamingWavHeader(): ByteArray {
    val size = 0x7ffff000
    return ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN).apply {
        put("RIFF".toByteArray(Charsets.US_ASCII))
        putInt(size + 36)
        put("WAVEfmt ".toByteArray(Charsets.US_ASCII))
        putInt(16)
        putShort(1)
        putShort(2)
        putInt(48000)
        putInt(192000)
        putShort(4)
        putShort(16)
        put("data".toByteArray(Charsets.US_ASCII))
        putInt(size)
    }.array()
}
