package com.tinghai.campusrun.nfc

import android.content.Context

/** Flutter UI 通过 MethodChannel 写这里的 HCE 内容；HostApduService 只读。 */
object HceStore {
    private const val PREFS = "flutter_hce"
    private fun p(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    fun enabled(ctx: Context) = p(ctx).getBoolean("enabled", false)
    fun setEnabled(ctx: Context, v: Boolean) { p(ctx).edit().putBoolean("enabled", v).apply() }
    fun text(ctx: Context) = p(ctx).getString("text", "位置模拟 NFC") ?: "位置模拟 NFC"
    fun uriMode(ctx: Context) = p(ctx).getBoolean("uriMode", false)
    fun setContent(ctx: Context, text: String, uri: Boolean) { p(ctx).edit().putString("text", text).putBoolean("uriMode", uri).apply() }
    fun lastReadAt(ctx: Context) = p(ctx).getLong("lastReadAt", 0L)
    fun noteRead(ctx: Context) { p(ctx).edit().putLong("lastReadAt", System.currentTimeMillis()).apply() }
    fun message(ctx: Context): ByteArray = if (uriMode(ctx)) NdefCodec.uri(text(ctx)) else NdefCodec.text(text(ctx), "zh")
}
