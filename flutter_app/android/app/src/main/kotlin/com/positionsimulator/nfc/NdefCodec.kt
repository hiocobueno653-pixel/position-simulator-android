package com.positionsimulator.nfc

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
}
