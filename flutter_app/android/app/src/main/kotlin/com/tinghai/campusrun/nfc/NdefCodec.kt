package com.tinghai.campusrun.nfc

import java.io.ByteArrayOutputStream
import java.net.URI

/** NDEF well-known Text/URI records, independent of Android for protocol tests. */
object NdefCodec {
    data class Entry(val kind: String, val value: String)
    private val prefixes = listOf("", "http://www.", "https://www.", "http://", "https://", "tel:", "mailto:")

    fun text(value: String, language: String = "zh"): ByteArray {
        val lang = language.toByteArray(Charsets.US_ASCII)
        require(lang.size <= 63) { "语言代码过长" }
        return record('T', byteArrayOf(lang.size.toByte()) + lang + value.toByteArray(Charsets.UTF_8))
    }

    fun uri(value: String): ByteArray {
        val parsed = runCatching { URI(value.trim()) }.getOrNull()
        require(parsed != null && parsed.scheme?.lowercase() in listOf("http", "https") && !parsed.host.isNullOrBlank()) { "请输入有效的 http 或 https 网址" }
        val normalized = parsed.toASCIIString()
        val prefix = prefixes.indices.drop(1).filter { normalized.startsWith(prefixes[it]) }.maxByOrNull { prefixes[it].length } ?: 0
        return record('U', byteArrayOf(prefix.toByte()) + normalized.removePrefix(prefixes[prefix]).toByteArray(Charsets.UTF_8))
    }

    private fun record(type: Char, payload: ByteArray): ByteArray {
        val short = payload.size <= 255
        val header = ByteArrayOutputStream()
        header.write(if (short) 0xD1 else 0xC1); header.write(1)
        if (short) header.write(payload.size) else for (i in 3 downTo 0) header.write(payload.size ushr (8 * i) and 255)
        header.write(type.code); header.write(payload)
        return header.toByteArray()
    }

    fun decode(bytes: ByteArray): List<Entry> {
        require(bytes.size <= 65536) { "NDEF 内容过大" }
        var at = 0; val out = ArrayList<Entry>(); var ended = false
        fun next(): Int { require(at < bytes.size) { "NDEF 数据不完整" }; return bytes[at++].toInt() and 255 }
        fun take(n: Int): ByteArray { require(n >= 0 && n <= bytes.size - at) { "NDEF 数据长度无效" }; return bytes.copyOfRange(at, at + n).also { at += n } }
        while (at < bytes.size) {
            val flags = next(); require(flags and 0x20 == 0) { "暂不支持分块 NDEF 记录" }
            require((out.isEmpty() && flags and 0x80 != 0) || (out.isNotEmpty() && flags and 0x80 == 0)) { "NDEF 消息起始标记无效" }
            val typeLength = next()
            val length = if (flags and 0x10 != 0) next().toLong() else (0..3).fold(0L) { v, _ -> (v shl 8) or next().toLong() }
            require(length <= 65536) { "NDEF 记录过大" }
            val idLength = if (flags and 8 != 0) next() else 0
            val type = take(typeLength); take(idLength); val payload = take(length.toInt())
            val tnf = flags and 7
            out.add(when {
                tnf == 1 && type.contentEquals(byteArrayOf('T'.code.toByte())) -> {
                    require(payload.isNotEmpty()) { "文字记录为空" }; val languageLength = payload[0].toInt() and 63
                    require(payload.size >= 1 + languageLength) { "文字语言标记无效" }
                    val encoding = if (payload[0].toInt() and 128 != 0) Charsets.UTF_16 else Charsets.UTF_8
                    Entry("文字", String(payload.copyOfRange(1 + languageLength, payload.size), encoding))
                }
                tnf == 1 && type.contentEquals(byteArrayOf('U'.code.toByte())) -> {
                    require(payload.isNotEmpty()) { "网址记录为空" }; val index = payload[0].toInt() and 255
                    val allPrefixes = arrayOf("", "http://www.", "https://www.", "http://", "https://", "tel:", "mailto:", "ftp://anonymous:anonymous@", "ftp://ftp.", "ftps://", "sftp://", "smb://", "nfs://", "ftp://", "dav://", "news:", "telnet://", "imap:", "rtsp://", "urn:", "pop:", "sip:", "sips:", "tftp:", "btspp://", "btl2cap://", "btgoep://", "tcpobex://", "irdaobex://", "file://", "urn:epc:id:", "urn:epc:tag:", "urn:epc:pat:", "urn:epc:raw:", "urn:epc:", "urn:nfc:")
                    require(index < allPrefixes.size) { "网址前缀无效" }
                    Entry("网址", allPrefixes[index] + String(payload.copyOfRange(1, payload.size), Charsets.UTF_8))
                }
                else -> Entry(if (tnf == 2) String(type, Charsets.US_ASCII) else "其他 NDEF", "${payload.size} 字节")
            })
            if (flags and 0x40 != 0) { ended = true; break }
        }
        require(ended && at == bytes.size) { "NDEF 消息结束标记无效" }
        return out
    }
}

