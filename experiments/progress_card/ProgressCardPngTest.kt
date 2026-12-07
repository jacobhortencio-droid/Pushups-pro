package com.example.flexoes_pro

import java.nio.ByteBuffer

private fun sample(width: Int = 1080, height: Int = 1350): ByteArray =
    ByteBuffer.allocate(45).apply {
        put(byteArrayOf(137.toByte(), 80, 78, 71, 13, 10, 26, 10))
        putInt(13)
        putInt(0x49484452)
        putInt(width)
        putInt(height)
    }.array()

fun main() {
    check(ProgressCardPng.isExpected(sample()))
    check(!ProgressCardPng.isExpected(sample(width = 1)))
    check(!ProgressCardPng.isExpected(sample(height = 10000)))
    check(!ProgressCardPng.isExpected(sample().also { it[0] = 0 }))
    check(!ProgressCardPng.isExpected(sample().also { it[15] = 0 }))
    check(!ProgressCardPng.isExpected(sample().copyOf(20)))
    check(!ProgressCardPng.isExpected(sample().copyOf(ProgressCardPng.MAX_BYTES + 1)))
    println("PASS bounded PNG signature, IHDR and expected dimensions")
}
