package com.wayspace.nfc

/** Read-only NFC Forum Type 4 NDEF application. Each RF session reads one immutable snapshot. */
class Type4Tag(private val message: () -> ByteArray, private val enabled: () -> Boolean = { true }) {
    companion object {
        val AID = byteArrayOf(0xD2.toByte(), 0x76, 0x00, 0x00, 0x85.toByte(), 0x01, 0x01)

        /** NDEF 文件容量（字节，含 2 字节 NLEN 长度域）。 */
        const val FILE_CAPACITY = 0x2000
        const val MAX_NDEF_BYTES = FILE_CAPACITY - 2

        /**
         * 单次 READ BINARY 最大返回的数据字节数。声明为 240 而非 255：
         * 240 + 2 字节状态字 + ISO-DEP 帧头/CRC 仍不超过 256 字节的协议帧上限，
         * 避免部分手机/读卡器因单帧超长导致 HCE 读取中断。
         */
        const val MLE = 0x00F0
        const val MLC = 0x00F0
    }

    private var selected = false
    private var file = 0
    private var snapshot = byteArrayOf()
    private var completed = false
    @Volatile var completedReads = 0L
        private set

    // CCLEN=000F, Mapping=v2.0, MLe, MLc, NDEF File Control TLV(04 06, E104, 容量, 读=00, 写=FF 只读)
    private val cc = byteArrayOf(
        0x00, 0x0F, 0x20,
        (MLE ushr 8).toByte(), MLE.toByte(),
        (MLC ushr 8).toByte(), MLC.toByte(),
        0x04, 0x06, 0xE1.toByte(), 0x04,
        (FILE_CAPACITY ushr 8).toByte(), FILE_CAPACITY.toByte(),
        0x00, 0xFF.toByte(),
    )

    @Synchronized fun reset() { selected = false; file = 0; snapshot = byteArrayOf(); completed = false }
    private fun status(code: Int) = byteArrayOf((code ushr 8).toByte(), code.toByte())

    @Synchronized fun process(command: ByteArray?): ByteArray {
        if (!enabled()) { reset(); return status(0x6985) }
        if (command == null || command.size < 4) return status(0x6700)
        fun u(i: Int) = command[i].toInt() and 255
        if (u(0) != 0) return status(0x6E00)
        when (u(1)) {
            0xA4 -> {
                if (command.size < 5) return status(0x6700)
                val length = u(4)
                if (length == 0 || command.size !in (5 + length)..(6 + length)) return status(0x6700)
                val data = command.copyOfRange(5, 5 + length)
                if (u(2) == 4 && u(3) in listOf(0, 12)) {
                    reset()
                    if (!data.contentEquals(AID)) return status(0x6A82)
                    val ndef = runCatching { message() }.getOrNull() ?: return status(0x6A84)
                    if (ndef.isEmpty() || ndef.size > MAX_NDEF_BYTES) return status(0x6A84)
                    snapshot = byteArrayOf((ndef.size ushr 8).toByte(), ndef.size.toByte()) + ndef
                    selected = true; return status(0x9000)
                }
                if (u(2) !in listOf(0, 2) || u(3) !in listOf(0, 12)) return status(0x6A86)
                if (!selected) return status(0x6985)
                if (data.size != 2) return status(0x6700)
                val fid = ((data[0].toInt() and 255) shl 8) or (data[1].toInt() and 255)
                file = when (fid) { 0xE103 -> 1; 0xE104 -> 2; else -> 0 }
                return status(if (file == 0) 0x6A82 else 0x9000)
            }
            0xB0 -> {
                if (command.size != 5) return status(0x6700)
                if (!selected || file == 0) return status(0x6986)
                val offset = u(2) * 256 + u(3); val length = u(4).let { if (it == 0) 256 else it }
                val bytes = if (file == 1) cc else snapshot
                if (offset > bytes.size) return status(0x6B00)
                val end = minOf(bytes.size, offset + length)
                if (file == 2 && end == bytes.size && offset < end && !completed) { completedReads++; completed = true }
                return bytes.copyOfRange(offset, end) + status(if (offset + length > bytes.size) 0x6282 else 0x9000)
            }
            0xD6 -> return status(0x6986)
            else -> return status(0x6D00)
        }
    }
}

/** Reader used for Android-to-Android HCE and tested through an actual APDU exchange loop. */
object Type4Reader {
    fun read(exchange: (ByteArray) -> ByteArray): ByteArray {
        fun command(bytes: ByteArray): ByteArray {
            val result = exchange(bytes); require(result.size >= 2) { "NFC 响应不完整" }
            val sw = (result[result.size - 2].toInt() and 255) * 256 + (result.last().toInt() and 255)
            require(sw == 0x9000 || sw == 0x6282) { "NFC 标签不支持此命令（%04X）".format(sw) }
            return result.copyOf(result.size - 2)
        }
        command(byteArrayOf(0, 0xA4.toByte(), 4, 0, 7) + Type4Tag.AID + byteArrayOf(0))
        command(byteArrayOf(0, 0xA4.toByte(), 0, 12, 2, 0xE1.toByte(), 3))
        val cc = command(byteArrayOf(0, 0xB0.toByte(), 0, 0, 15))
        require(cc.size >= 15 && cc[7] == 4.toByte() && cc[13] == 0.toByte()) { "标签未提供可读取的 NDEF 文件" }
        val max = ((cc[3].toInt() and 255) * 256 + (cc[4].toInt() and 255)).coerceIn(1, 240)
        command(byteArrayOf(0, 0xA4.toByte(), 0, 12, 2, cc[9], cc[10]))
        val nlen = command(byteArrayOf(0, 0xB0.toByte(), 0, 0, 2))
        require(nlen.size == 2) { "NDEF 长度响应无效" }
        val size = (nlen[0].toInt() and 255) * 256 + (nlen[1].toInt() and 255)
        val fileCapacity = (cc[11].toInt() and 255) * 256 + (cc[12].toInt() and 255)
        require(size in 1..minOf(32766, fileCapacity - 2)) { "NDEF 内容为空或超出标签声明的容量" }
        val output = java.io.ByteArrayOutputStream(); var offset = 2
        while (output.size() < size) {
            val count = minOf(max, size - output.size())
            val data = command(byteArrayOf(0, 0xB0.toByte(), (offset ushr 8).toByte(), offset.toByte(), count.toByte()))
            require(data.size == count) { "NDEF 内容读取不完整，请保持贴近" }
            output.write(data); offset += data.size
        }
        return output.toByteArray()
    }
}
