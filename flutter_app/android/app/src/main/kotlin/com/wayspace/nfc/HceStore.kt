package com.wayspace.nfc

import android.content.Context

/** HCE 持久化快照：仅当开关打开、内容为非空且在容量上限内时才视为启用。 */
data class HceSnapshot(val enabled: Boolean, val message: ByteArray?, val cardId: String)

/** 应用内 HCE 卡片的持久化存储（原始 NDEF 字节 + 卡片关联 id + 开关，一次提交原子写入）。 */
object HceStore {
    private const val PREFS = "flutter_hce"
    private const val KEY_ENABLED = "enabled"
    private const val KEY_MESSAGE = "messageHex"
    private const val KEY_CARD = "cardId"

    private fun p(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun decode(hex: String?): ByteArray? {
        if (hex == null || hex.isEmpty() || hex.length % 2 != 0) return null
        return runCatching {
            ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }
        }.getOrNull()
    }

    private fun encode(bytes: ByteArray) = bytes.joinToString("") { "%02X".format(it) }

    /** 以磁盘内容为准解析当前状态；损坏/超限的内容一律视为未启用。 */
    fun snapshot(ctx: Context): HceSnapshot {
        val prefs = p(ctx)
        val enabled = prefs.getBoolean(KEY_ENABLED, false)
        val message = decode(prefs.getString(KEY_MESSAGE, null))
        val valid = message != null && message.isNotEmpty() && message.size <= Type4Tag.MAX_NDEF_BYTES
        if (!enabled || !valid) return HceSnapshot(false, null, "")
        val cardId = prefs.getString(KEY_CARD, "") ?: ""
        return HceSnapshot(true, message, cardId)
    }

    fun enabled(ctx: Context) = snapshot(ctx).enabled

    fun message(ctx: Context) = snapshot(ctx).message

    /**
     * 原子写入「内容 + 卡片 id + 开启」并读回校验。
     * 使用 commit 同步落盘并检查返回值，保证返回成功时 HostApduService 一定能读到新内容。
     */
    fun activate(ctx: Context, bytes: ByteArray, cardId: String): Boolean {
        if (bytes.isEmpty() || bytes.size > Type4Tag.MAX_NDEF_BYTES) return false
        val hex = encode(bytes)
        val committed = p(ctx).edit()
            .putBoolean(KEY_ENABLED, true)
            .putString(KEY_MESSAGE, hex)
            .putString(KEY_CARD, cardId)
            .commit()
        if (!committed) return false
        val snap = snapshot(ctx)
        return snap.enabled && snap.cardId == cardId && snap.message?.contentEquals(bytes) == true
    }

    /** 原子关闭并清除内容；返回是否确认已处于未启用状态。 */
    fun deactivate(ctx: Context): Boolean {
        val committed = p(ctx).edit()
            .putBoolean(KEY_ENABLED, false)
            .remove(KEY_MESSAGE)
            .remove(KEY_CARD)
            .commit()
        if (!committed) return false
        return !snapshot(ctx).enabled
    }

    fun lastReadAt(ctx: Context) = p(ctx).getLong("lastReadAt", 0L)
    fun noteRead(ctx: Context) { p(ctx).edit().putLong("lastReadAt", System.currentTimeMillis()).apply() }
}
