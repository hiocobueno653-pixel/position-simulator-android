package com.tinghai.campusrun.core

import java.io.IOException

interface NdefStorage {
    val capacity: Int
    val writable: Boolean
    fun write(bytes: ByteArray)
    fun read(): ByteArray?
}

object NdefWriter {
    fun writeAndVerify(storage: NdefStorage, message: ByteArray) {
        NdefCodec.decode(message)
        require(storage.writable) { "标签为只读，不能写入" }
        require(message.size <= storage.capacity) { "标签容量不足：需要 ${message.size} 字节，可用 ${storage.capacity} 字节" }
        storage.write(message)
        val actual = storage.read() ?: throw IOException("已发送写入命令，但无法读回核验，请重新贴靠读取")
        if (!message.contentEquals(actual)) throw IOException("写入后读回内容不一致，请重新贴靠核验")
    }
}
