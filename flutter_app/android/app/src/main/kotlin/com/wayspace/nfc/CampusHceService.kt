package com.wayspace.nfc

import android.nfc.cardemulation.HostApduService
import android.os.Bundle

/**
 * 手机模拟的只读 Type 4 NDEF 标签：内容取自最近一张被设为「手机模拟」的已保存 NFC 卡片。
 * 仅在本应用处于前台（用户可见）时响应 APDU：即使系统在后台/锁屏时仍按 AID 路由绑定本服务，
 * 这里也会以 6985（使用条件不满足）拒绝，避免在用户不知情时继续对外模拟卡片。
 */
class CampusHceService : HostApduService() {
    companion object {
        @Volatile var foreground: Boolean = false
    }

    private val protocol by lazy {
        Type4Tag(
            { HceStore.message(this) ?: byteArrayOf() },
            { foreground && HceStore.enabled(this) },
        )
    }

    override fun processCommandApdu(commandApdu: ByteArray?, extras: Bundle?): ByteArray {
        if (!foreground) return byteArrayOf(0x69.toByte(), 0x85.toByte())
        return try {
            val before = protocol.completedReads
            val response = protocol.process(commandApdu)
            if (protocol.completedReads != before) HceStore.noteRead(this)
            response
        } catch (_: Exception) { byteArrayOf(0x6F, 0) }
    }

    override fun onDeactivated(reason: Int) { protocol.reset() }
}
