package com.tinghai.campusrun.nfc

import android.nfc.cardemulation.HostApduService
import android.os.Bundle

class CampusHceService : HostApduService() {
    private val protocol by lazy { Type4Tag({ HceStore.message(this) }, { HceStore.enabled(this) }) }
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
