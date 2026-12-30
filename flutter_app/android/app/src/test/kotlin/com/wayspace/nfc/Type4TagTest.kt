package com.wayspace.nfc

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** NFCC Type 4 Tag 只读 NDEF 模拟的 APDU 协议测试（纯 JVM，不依赖 Android 框架）。 */
class Type4TagTest {
    private fun hex(value: String) = value.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
    private val selectApp = hex("00A4040007D276000085010100")
    private val selectCc = hex("00A4000C02E103")
    private val selectNdef = hex("00A4000C02E104")
    private fun status(bytes: ByteArray) = bytes.takeLast(2).joinToString("") { "%02X".format(it) }

    @Test fun capabilityContainerDeclaresSafeFrameSizeAndCapacity() {
        val tag = Type4Tag({ NdefCodec.text("hello") })
        tag.process(selectApp)
        tag.process(selectCc)
        val ccRead = tag.process(hex("00B000000F"))
        assertEquals("9000", status(ccRead))
        val cc = ccRead.dropLast(2).toByteArray()
        assertEquals(15, cc.size) // CCLEN 与实际长度一致
        assertEquals(0x000F, ((cc[0].toInt() and 255) shl 8) or (cc[1].toInt() and 255))
        assertEquals(0x20, cc[2].toInt() and 255) // Mapping v2.0
        val mle = ((cc[3].toInt() and 255) shl 8) or (cc[4].toInt() and 255)
        val mlc = ((cc[5].toInt() and 255) shl 8) or (cc[6].toInt() and 255)
        assertEquals(Type4Tag.MLE, mle)
        assertEquals(Type4Tag.MLC, mlc)
        assertTrue("MLe 不应超过 240，避免单帧超过 ISO-DEP 256 字节上限", mle in 15..240)
        assertArrayEquals(hex("0406E104200000FF"), cc.copyOfRange(7, 15))
        val capacity = ((cc[11].toInt() and 255) shl 8) or (cc[12].toInt() and 255)
        assertEquals(0x2000, capacity)
        assertEquals(capacity - 2, Type4Tag.MAX_NDEF_BYTES)
    }

    @Test fun textAndUriRoundTripThroughFullApduExchange() {
        for (payload in listOf(
            NdefCodec.text("hello", "en"),
            NdefCodec.text("位置模拟 NFC"),
            NdefCodec.uri("https://example.org/path?q=hello"),
            NdefCodec.text("长文本分片".repeat(400)),
        )) {
            val tag = Type4Tag({ payload })
            val received = Type4Reader.read(tag::process)
            assertArrayEquals(payload, received)
            assertEquals(1L, tag.completedReads)
        }
    }

    @Test fun maximumMessageSizeIsAcceptedAndOversizeIsRejected() {
        // 长记录头 7 字节 + 文本状态/语言 3 字节 + 正文字节 = 8190 字节上限。
        val maxPayload = NdefCodec.text("a".repeat(Type4Tag.MAX_NDEF_BYTES - 10))
        assertEquals(Type4Tag.MAX_NDEF_BYTES, maxPayload.size)
        val ok = Type4Tag({ maxPayload })
        assertEquals("9000", status(ok.process(selectApp)))
        val received = Type4Reader.read(ok::process)
        assertArrayEquals(maxPayload, received)

        val tooBig = ByteArray(Type4Tag.MAX_NDEF_BYTES + 1) { 0x01 }
        val rejected = Type4Tag({ tooBig })
        assertEquals("6A84", status(rejected.process(selectApp)))
    }

    @Test fun selectRejectsUnknownApplicationAndRequiresSelectionBeforeRead() {
        val tag = Type4Tag({ NdefCodec.text("hello") })
        assertEquals("6986", status(tag.process(hex("00B0000002"))))
        val wrong = tag.process(hex("00A4040007D2760000850102"))
        assertEquals("6A82", status(wrong))
        tag.process(selectApp)
        assertEquals("6986", status(tag.process(hex("00B0000002"))))
        assertEquals("6A82", status(tag.process(hex("00A4000C02E199"))))
        tag.process(selectNdef)
        assertEquals("6B00", status(tag.process(hex("00B07FFF01"))))
    }

    @Test fun readBinaryHandlesZeroLeWarningsAndCapabilityPartialReads() {
        val tag = Type4Tag({ NdefCodec.text("a".repeat(600)) })
        tag.process(selectApp)
        tag.process(selectNdef)
        val all = tag.process(hex("00B0000000")) // Le=0 读取 256 字节，未到 EOF → 9000
        assertEquals(258, all.size)
        assertEquals("9000", status(all))
        // 超出文件末尾的读取返回已读数据并带 6282 警告。
        val tail = tag.process(hex("00B0026000"))
        assertEquals("6282", status(tail))
        assertTrue(tail.dropLast(2).isNotEmpty())
    }

    @Test fun disabledOrResetTagStopsServingContent() {
        var enabled = true
        val tag = Type4Tag({ NdefCodec.text("x") }, { enabled })
        tag.process(selectApp)
        assertEquals("9000", status(tag.process(selectNdef)))
        tag.reset()
        assertEquals("6985", status(tag.process(selectNdef)))
        assertEquals("6986", status(tag.process(hex("00B0000002"))))
        enabled = false
        assertEquals("6985", status(tag.process(selectApp)))
    }

    @Test fun sessionSnapshotIsStableAndWriteCommandsAreRejected() {
        var value = "first"
        val tag = Type4Tag({ NdefCodec.text(value) })
        tag.process(selectApp)
        tag.process(selectNdef)
        value = "second"
        val read = tag.process(hex("00B000020C")).dropLast(2).toByteArray()
        assertEquals("first", String(read.copyOfRange(read.size - 5, read.size)))
        tag.reset()
        val next = Type4Reader.read(tag::process)
        assertEquals("second", String(next.copyOfRange(next.size - 6, next.size)))
        assertEquals("6986", status(tag.process(hex("00D600000100"))))
    }

    @Test fun malformedApdusFailWithoutCrashing() {
        val tag = Type4Tag({ NdefCodec.text("x") })
        for (apdu in listOf(byteArrayOf(), hex("00A40400"), hex("00A4040007D2"), hex("00B00000"))) {
            assertEquals("6700", status(tag.process(apdu)))
        }
        assertEquals("6E00", status(tag.process(hex("80B0000002"))))
        assertEquals("6D00", status(tag.process(hex("00FF000000"))))
        assertFalse(tag.process(hex("00FF000000")).size > 2)
    }
}
