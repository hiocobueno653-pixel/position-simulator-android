package com.tinghai.campusrun.nfc

import android.nfc.cardemulation.HostApduService
import android.os.Bundle
import com.tinghai.campusrun.Graph
import com.tinghai.campusrun.core.Type4Tag

class CampusHceService : HostApduService() {
    private val protocol by lazy { Type4Tag({ Graph.nfc.messageBytes() }, { Graph.nfc.enabled }) }
    override fun processCommandApdu(commandApdu: ByteArray?, extras: Bundle?): ByteArray {
        return runCatching {
            val before = protocol.completedReads
            val response = protocol.process(commandApdu)
            if (protocol.completedReads != before) {
                Graph.store.putString("hceLastReadAt", System.currentTimeMillis().toString())
                Graph.log.record("HCE NDEF 文件已被读取")
            }
            response
        }.getOrElse { Graph.log.record("HCE 协议错误：${it.javaClass.simpleName}"); byteArrayOf(0x6F, 0) }
    }
    override fun onDeactivated(reason: Int) { protocol.reset() }
}
