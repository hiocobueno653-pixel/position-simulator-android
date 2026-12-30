package com.wayspace.nfc

import android.content.Context

/** Flutter UI 通过 MethodChannel 写入的 HCE 卡片（原始 NDEF 字节）；HostApduService 只读。 */
object HceStore {
    private const val PREFS = "flutter_hce"
    private fun p(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun enabled(ctx: Context) = p(ctx).getBoolean("enabled", false)
    // 使用 commit 同步落盘：HCE 开启状态与卡片内容必须在返回成功前持久化，
    // 避免应用之后被系统回收时 HostApduService 读到旧数据。
    fun setEnabled(ctx: Context, v: Boolean) { p(ctx).edit().putBoolean("enabled", v).commit() }

    fun message(ctx: Context): ByteArray? {
        val hex = p(ctx).getString("messageHex", null) ?: return null
        return runCatching {
            if (hex.isEmpty() || hex.length % 2 != 0) return null
            ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }
        }.getOrNull()
    }

    fun setMessage(ctx: Context, bytes: ByteArray) {
        p(ctx).edit().putString("messageHex", bytes.joinToString("") { "%02X".format(it) }).commit()
    }

    fun lastReadAt(ctx: Context) = p(ctx).getLong("lastReadAt", 0L)
    fun noteRead(ctx: Context) { p(ctx).edit().putLong("lastReadAt", System.currentTimeMillis()).apply() }
}
