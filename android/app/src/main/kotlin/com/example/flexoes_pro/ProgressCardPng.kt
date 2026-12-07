package com.example.flexoes_pro

import java.nio.ByteBuffer

/** Bound the document-picker input; never decode or load external images. */
internal object ProgressCardPng {
    const val MAX_BYTES = 2 * 1024 * 1024
    private val signature = byteArrayOf(137.toByte(), 80, 78, 71, 13, 10, 26, 10)

    fun isExpected(data: ByteArray): Boolean {
        if (data.size !in 45..MAX_BYTES || signature.indices.any { data[it] != signature[it] }) {
            return false
        }
        val header = ByteBuffer.wrap(data)
        return header.getInt(8) == 13 && header.getInt(12) == 0x49484452 &&
            header.getInt(16) == 1080 && header.getInt(20) == 1350
    }
}
