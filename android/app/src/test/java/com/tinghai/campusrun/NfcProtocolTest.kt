package com.tinghai.campusrun

import com.tinghai.campusrun.core.*
import org.junit.Assert.*
import org.junit.Test

class NfcProtocolTest {
    private fun hex(value: String) = value.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
    private val selectApp = hex("00A4040007D276000085010100")
    private val selectFile = hex("00A4000C02E104")
    private fun status(bytes: ByteArray) = bytes.takeLast(2).joinToString("") { "%02X".format(it) }
    @Test fun standardTextAndUriGoldenRecords() {
        assertArrayEquals(hex("D101085402656E68656C6C6F"), NdefCodec.text("hello", "en"))
        assertArrayEquals(hex("D1010C55046578616D706C652E636F6D"), NdefCodec.uri("https://example.com"))
    }
    @Test fun chineseTextAndLongMessagesRoundTripThroughChunkedApdus() {
        for (text in listOf("位置模拟 NFC", "文字与表情 🌍".repeat(100))) {
            val payload = NdefCodec.text(text); val tag = Type4Tag({ payload })
            val received = Type4Reader.read(tag::process)
            assertArrayEquals(payload, received); assertEquals(text, NdefCodec.decode(received).single().value)
            assertEquals(1, tag.completedReads)
        }
    }
    @Test fun urlRecordRoundTripsThroughNdefAndType4() {
        val value = "https://example.org/path?q=hello"
        val payload = NdefCodec.uri(value)
        assertEquals(value, NdefCodec.decode(Type4Reader.read(Type4Tag({ payload })::process)).single().value)
    }
    @Test fun selectApplicationWithoutOptionalLeWorks() {
        val tag = Type4Tag({ NdefCodec.text("hello") })
        assertEquals("9000", status(tag.process(selectApp.dropLast(1).toByteArray())))
        assertEquals("9000", status(tag.process(selectFile)))
    }
    @Test fun readRequiresApplicationAndFileSelection() {
        val tag = Type4Tag({ NdefCodec.text("hello") })
        assertEquals("6985", status(tag.process(selectFile)))
        assertEquals("6986", status(tag.process(hex("00B0000002"))))
        tag.process(selectApp); assertEquals("6986", status(tag.process(hex("00B0000002"))))
    }
    @Test fun capabilityContainerSupportsPartialReadsAndDeclaresReadOnly() {
        val tag = Type4Tag({ NdefCodec.text("hello") }); tag.process(selectApp); tag.process(hex("00A4000C02E103"))
        val head = tag.process(hex("00B0000007")); assertEquals(9, head.size); assertEquals("9000", status(head))
        assertEquals(0x20.toByte(), head[2]); assertArrayEquals(hex("00FF9000"), tag.process(hex("00B0000D02")))
    }
    @Test fun zeroLeMeans256AndEofHasWarningStatus() {
        val tag = Type4Tag({ NdefCodec.text("a".repeat(600)) }); tag.process(selectApp); tag.process(selectFile)
        assertEquals(258, tag.process(hex("00B0000000")).size)
        assertEquals("6282", status(tag.process(hex("00B0026000"))))
        assertEquals("6B00", status(tag.process(hex("00B07FFF01"))))
    }
    @Test fun editingWhileReadingDoesNotTearSessionSnapshot() {
        var value = "first"; val tag = Type4Tag({ NdefCodec.text(value) })
        tag.process(selectApp); value = "second"; tag.process(selectFile)
        val bytes = tag.process(hex("00B000020C")).dropLast(2).toByteArray()
        assertEquals("first", NdefCodec.decode(bytes).single().value)
        tag.reset(); assertEquals("second", NdefCodec.decode(Type4Reader.read(tag::process)).single().value)
    }
    @Test fun deactivationAndDisabledStateClearSelection() {
        var enabled = true; val tag = Type4Tag({ NdefCodec.text("x") }, { enabled })
        tag.process(selectApp); tag.process(selectFile); tag.reset()
        assertEquals("6986", status(tag.process(hex("00B0000002"))))
        enabled = false; assertEquals("6985", status(tag.process(selectApp)))
    }
    @Test fun malformedApdusAndWriteCommandsFailWithoutCrashing() {
        val tag = Type4Tag({ NdefCodec.text("x") })
        for (bytes in listOf(byteArrayOf(), hex("00A40400"), hex("00A4040007D2"), hex("00B00000"))) assertEquals("6700", status(tag.process(bytes)))
        assertEquals("6E00", status(tag.process(hex("80B0000002"))))
        assertEquals("6D00", status(tag.process(hex("00FF000000"))))
        assertEquals("6986", status(tag.process(hex("00D600000100"))))
    }
    @Test(expected = IllegalArgumentException::class) fun corruptRecordLengthIsRejected() { NdefCodec.decode(hex("D101FF54")) }
    @Test(expected = IllegalArgumentException::class) fun invalidUriIsRejected() { NdefCodec.uri("javascript:alert(1)") }
    @Test fun multiRecordNdefCanBeDecoded() {
        val a = NdefCodec.text("hello"); val b = NdefCodec.uri("https://example.org")
        a[0] = (a[0].toInt() and 0xBF).toByte(); b[0] = (b[0].toInt() and 0x7F).toByte()
        val result = NdefCodec.decode(a + b); assertEquals(2, result.size); assertEquals("hello", result[0].value)
    }
}
