package com.tinghai.campusrun.core

/** Persisted HCE content. Android hardware availability is checked in the NFC screen. */
class NfcSimulator {
    @Volatile var enabled = false
    @Volatile var tagText = "位置模拟 NFC"
    @Volatile var uriMode = false
    fun ndefBytesForText(text: String = tagText): ByteArray = NdefCodec.text(text, "en")
    fun messageBytes(): ByteArray = if (uriMode) NdefCodec.uri(tagText) else NdefCodec.text(tagText)
}
