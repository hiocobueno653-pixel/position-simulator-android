package com.positionsimulator.nfc

import android.nfc.cardemulation.HostApduService
import android.os.Bundle

/** 手机模拟的只读 Type 4 NDEF 标签：内容取自最近一张被设为「手机模拟」的已保存 NFC 卡片。 */
class CampusHceService : HostApduService() {
    private val protocol by lazy { Type4Tag({ HceStore.message(this) ?: byteArrayOf() }, { HceStore.enabled(this) }) }
    override fun processCommandApdu(commandApdu: ByteArray?, extras: Bundle?): ByteArray {
        return try {
            val before = protocol.completedReads
            val response = protocol.process(commandApdu)
            if (protocol.completedReads != before) HceStore.noteRead(this)
            response
        } catch (_: Exception) { byteArrayOf(0x6F, 0) }
    }
    override fun onDeactivated(reason: Int) { protocol.reset() }
}
