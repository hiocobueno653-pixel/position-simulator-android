package com.wayspace.nfc

/** 供 HceController 使用的原生能力抽象，便于在 JVM 单元测试中验证状态回滚。 */
interface HceBackend {
    fun snapshot(): HceSnapshot
    fun activate(bytes: ByteArray, cardId: String): Boolean
    fun deactivate(): Boolean
    fun registerPreferred(): Boolean
    fun unregisterPreferred()
    val preferredRegistered: Boolean
}

/**
 * HCE 开关状态机：把「磁盘内容 + 开关」与「系统首选卡模拟服务注册」当作一个整体处理。
 *
 * - 启用：先原子落盘再注册首选服务；任一步失败都回滚到启用前快照并返回失败。
 * - 停止：先取消首选服务再原子清除；清除失败时恢复首选服务注册并返回失败。
 * - 返回值始终携带真实快照（active / cardId / preferred），Flutter 侧据此同步，绝不假成功。
 */
class HceController(private val backend: HceBackend) {
    @Synchronized
    fun enable(bytes: ByteArray, cardId: String): Map<String, Any?> {
        if (bytes.isEmpty()) return failed("NFC 卡片内容为空，无法模拟")
        if (bytes.size > Type4Tag.MAX_NDEF_BYTES) {
            return failed("NFC 卡片内容超过手机模拟容量（${Type4Tag.MAX_NDEF_BYTES} 字节）")
        }
        val previous = backend.snapshot()
        if (!backend.activate(bytes, cardId)) {
            // 落盘失败：恢复启用前的内容与开关，按真实状态回报。
            restore(previous)
            return failed("无法保存手机模拟数据，请重试")
        }
        if (!backend.registerPreferred()) {
            val safe = restore(previous)
            return failed(
                if (safe) {
                    "无法激活手机模拟：请确认 NFC 已开启并保持 WaySpace 在前台后重试"
                } else {
                    // 回滚也失败：磁盘仍停在新卡片启用状态，如实告知用户手动停止，绝不假装已关闭。
                    "无法激活手机模拟，且未能恢复到启用前状态；手机模拟仍处于启用状态，请手动停止后重试"
                }
            )
        }
        return success()
    }

    @Synchronized
    fun disable(): Map<String, Any?> {
        val previous = backend.snapshot()
        backend.unregisterPreferred()
        if (!backend.deactivate() || backend.snapshot().enabled) {
            // 停止失败：恢复首选服务注册，保持原来的启用状态，不假成功。
            if (previous.enabled) backend.registerPreferred()
            return failed("无法停止手机模拟，请重试")
        }
        return success()
    }

    /** 前置条件不满足（无 NFC、NFC 已关闭、不支持 HCE 等）时返回带真实状态的失败结果。 */
    fun failed(error: String): Map<String, Any?> = result(false, error)

    private fun success(): Map<String, Any?> = result(true, null)

    /** 恢复到启用前快照；返回 false 表示回滚后磁盘仍处于启用状态（回滚失败）。 */
    private fun restore(previous: HceSnapshot): Boolean {
        if (previous.enabled && previous.message != null) {
            val current = backend.snapshot()
            val alreadyPrevious =
                current.enabled &&
                    current.cardId == previous.cardId &&
                    current.message?.contentEquals(previous.message) == true
            if (alreadyPrevious) {
                // 落盘失败后磁盘仍保持启用前的旧内容：无需重写，重新注册首选服务即可。
                backend.registerPreferred()
                return true
            }
            if (backend.activate(previous.message, previous.cardId)) {
                backend.registerPreferred()
                return true
            }
        }
        // 无法恢复到启用前状态：明确同步为未启用，避免留下半启用或错卡状态。
        backend.unregisterPreferred()
        backend.deactivate()
        return !backend.snapshot().enabled
    }

    private fun result(ok: Boolean, error: String?): Map<String, Any?> {
        val snap = backend.snapshot()
        val active = snap.enabled && snap.message != null
        return buildMap {
            put("ok", ok)
            if (error != null) put("error", error)
            put("active", active)
            put("cardId", if (active) snap.cardId else "")
            put("preferred", active && backend.preferredRegistered)
        }
    }
}
