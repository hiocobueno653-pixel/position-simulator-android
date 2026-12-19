package com.positionsimulator.nfc

import android.content.Context

/** Flutter UI 通过 MethodChannel 写入的 HCE 卡片（原始 NDEF 字节）；HostApduService 只读。 */
object HceStore {
    private const val PREFS = "flutter_hce"
    private fun p(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun enabled(ctx: Context) = p(ctx).getBoolean("enabled", false)
    fun setEnabled(ctx: Context, v: Boolean) { p(ctx).edit().putBoolean("enabled", v).apply() }

    fun message(ctx: Context): ByteArray? {
        val hex = p(ctx).getString("messageHex", null) ?: return null
        return runCatching {
            if (hex.isEmpty() || hex.length % 2 != 0) return null
            ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }
        }.getOrNull()
    }

    fun setMessage(ctx: Context, bytes: ByteArray) {
        p(ctx).edit().putString("messageHex", bytes.joinToString("") { "%02X".format(it) }).apply()
    }

    fun lastReadAt(ctx: Context) = p(ctx).getLong("lastReadAt", 0L)
    fun noteRead(ctx: Context) { p(ctx).edit().putLong("lastReadAt", System.currentTimeMillis()).apply() }
}
