package com.wayspace.nfc

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** HCE 状态机（开关 + 首选服务注册）的回滚与一致性测试，使用纯 JVM 假实现。 */
class HceControllerTest {
    private class FakeBackend : HceBackend {
        var snap = HceSnapshot(false, null, "")
        var allowActivate = true
        var allowDeactivate = true
        var registerFailures = 0
        var registerCalls = 0
        var unregisterCalls = 0
        private var preferred = false
        override fun snapshot(): HceSnapshot = snap
        override fun activate(bytes: ByteArray, cardId: String): Boolean {
            if (!allowActivate) return false
            snap = HceSnapshot(true, bytes.copyOf(), cardId)
            return true
        }
        override fun deactivate(): Boolean {
            if (!allowDeactivate) return false
            snap = HceSnapshot(false, null, "")
            return true
        }
        override fun registerPreferred(): Boolean {
            registerCalls++
            if (registerFailures > 0) {
                registerFailures--
                preferred = false
                return false
            }
            preferred = true
            return true
        }
        override fun unregisterPreferred() {
            unregisterCalls++
            preferred = false
        }
        override val preferredRegistered: Boolean get() = preferred
    }

    private val bytesA = NdefCodec.uri("https://example.com/a")
    private val bytesB = NdefCodec.uri("https://example.com/b")

    @Test fun enableActivatesContentAndRegistersPreferredService() {
        val backend = FakeBackend()
        val result = HceController(backend).enable(bytesA, "card-a")
        assertEquals(true, result["ok"])
        assertEquals(true, result["active"])
        assertEquals("card-a", result["cardId"])
        assertEquals(true, result["preferred"])
        assertArrayEquals(bytesA, backend.snap.message)
    }

    @Test fun switchingFromCardAToCardBReplacesContentAtomically() {
        val backend = FakeBackend()
        val controller = HceController(backend)
        controller.enable(bytesA, "card-a")
        val result = controller.enable(bytesB, "card-b")
        assertEquals(true, result["ok"])
        assertEquals("card-b", result["cardId"])
        assertArrayEquals(bytesB, backend.snap.message)
    }

    @Test fun failedSwitchRollsBackToPreviousCardAndReportsFailure() {
        val backend = FakeBackend()
        val controller = HceController(backend)
        controller.enable(bytesA, "card-a")
        backend.registerFailures = 1
        val result = controller.enable(bytesB, "card-b")
        assertEquals(false, result["ok"])
        // 磁盘内容回滚为 A，并尝试重新注册首选服务成功。
        assertEquals(true, result["active"])
        assertEquals("card-a", result["cardId"])
        assertEquals(true, result["preferred"])
        assertArrayEquals(bytesA, backend.snap.message)
        assertTrue((result["error"] as String).contains("无法激活手机模拟"))
    }

    @Test fun failedSwitchWhenPreferredCannotBeRestoredReportsInactivePreferred() {
        val backend = FakeBackend()
        val controller = HceController(backend)
        controller.enable(bytesA, "card-a")
        backend.registerFailures = 2 // B 注册失败 + 回滚后再次注册仍失败
        val result = controller.enable(bytesB, "card-b")
        assertEquals(false, result["ok"])
        // 内容已回滚为 A，但首选服务确实未注册，必须如实报告 preferred=false。
        assertEquals(true, result["active"])
        assertEquals("card-a", result["cardId"])
        assertEquals(false, result["preferred"])
        assertArrayEquals(bytesA, backend.snap.message)
    }

    @Test fun failedPersistenceKeepsPreviousCardAndNeverReportsSuccess() {
        val backend = FakeBackend()
        val controller = HceController(backend)
        controller.enable(bytesA, "card-a")
        backend.allowActivate = false
        val result = controller.enable(bytesB, "card-b")
        assertEquals(false, result["ok"])
        assertTrue((result["error"] as String).contains("无法保存"))
        // 磁盘仍完整保留启用前的 A 卡：状态不变并继续如实报告 A 在模拟。
        assertEquals("card-a", result["cardId"])
        assertEquals(true, result["active"])
        assertEquals(true, result["preferred"])
        assertArrayEquals(bytesA, backend.snap.message)
    }

    @Test fun failedPersistenceAfterPartialWriteEndsInactiveRatherThanFakeActive() {
        val backend = FakeBackend()
        val controller = HceController(backend)
        controller.enable(bytesA, "card-a")
        // 模拟 commit 失败但内存已被改成 B，且随后回滚写 A 也失败：必须明确同步为未启用。
        val partial = object : HceBackend by backend {
            override fun activate(bytes: ByteArray, cardId: String): Boolean {
                if (cardId == "card-b") {
                    backend.snap = HceSnapshot(true, bytes.copyOf(), cardId)
                }
                return false
            }
        }
        val result = HceController(partial).enable(bytesB, "card-b")
        assertEquals(false, result["ok"])
        assertEquals(false, result["active"])
        assertEquals("", result["cardId"])
        assertEquals(false, result["preferred"])
        assertFalse(backend.snap.enabled)
        assertEquals(null, backend.snap.message)
    }

    @Test fun failedPersistenceWhenInactiveEndsInactive() {
        val backend = FakeBackend()
        backend.allowActivate = false
        val result = HceController(backend).enable(bytesA, "card-a")
        assertEquals(false, result["ok"])
        assertEquals(false, result["active"])
        assertEquals("", result["cardId"])
        assertFalse(backend.snap.enabled)
    }

    @Test fun registerFailureWithNoPreviousCardDeactivatesContent() {
        val backend = FakeBackend()
        backend.registerFailures = 1
        val result = HceController(backend).enable(bytesA, "card-a")
        assertEquals(false, result["ok"])
        assertEquals(false, result["active"])
        assertEquals("", result["cardId"])
        assertEquals(false, result["preferred"])
        assertFalse(backend.snap.enabled)
        assertEquals(null, backend.snap.message)
    }

    @Test fun rollbackFailureAfterRegisterFailureReportsStillActiveCardHonestly() {
        val backend = FakeBackend()
        backend.registerFailures = 1
        backend.allowDeactivate = false // 回滚时的 deactivate 也失败：磁盘仍停在新卡片启用状态
        val result = HceController(backend).enable(bytesA, "card-a")
        assertEquals(false, result["ok"])
        assertEquals(true, result["active"])
        assertEquals("card-a", result["cardId"])
        assertEquals(false, result["preferred"])
        assertTrue((result["error"] as String).contains("未能恢复到启用前状态"))
        assertTrue(backend.snap.enabled)
    }

    @Test fun disableStopsAndClearsContent() {
        val backend = FakeBackend()
        val controller = HceController(backend)
        controller.enable(bytesA, "card-a")
        val result = controller.disable()
        assertEquals(true, result["ok"])
        assertEquals(false, result["active"])
        assertEquals("", result["cardId"])
        assertEquals(false, result["preferred"])
        assertFalse(backend.snap.enabled)
        assertEquals(null, backend.snap.message)
        assertTrue(backend.unregisterCalls >= 1)
    }

    @Test fun disableFailureKeepsActiveStateAndRestoresPreferredService() {
        val backend = FakeBackend()
        val controller = HceController(backend)
        controller.enable(bytesA, "card-a")
        backend.allowDeactivate = true
        // 模拟清除失败：deactivate 返回 false 且快照保持启用。
        val failing = object : HceBackend by backend {
            override fun deactivate(): Boolean = false
        }
        val result = HceController(failing).disable()
        assertEquals(false, result["ok"])
        assertEquals(true, result["active"])
        assertEquals("card-a", result["cardId"])
        assertEquals(true, result["preferred"])
        assertTrue((result["error"] as String).contains("无法停止手机模拟"))
        controller.disable() // 原实例仍可正常停止，状态未被污染
    }

    @Test fun validationRejectsEmptyAndOversizedContentWithoutTouchingState() {
        val backend = FakeBackend()
        val controller = HceController(backend)
        val empty = controller.enable(ByteArray(0), "card-a")
        assertEquals(false, empty["ok"])
        assertEquals(false, empty["active"])
        val big = controller.enable(ByteArray(Type4Tag.MAX_NDEF_BYTES + 1) { 0x01 }, "card-a")
        assertEquals(false, big["ok"])
        assertTrue((big["error"] as String).contains("超过手机模拟容量"))
        assertEquals(0, backend.registerCalls)
        assertFalse(backend.snap.enabled)
    }

    @Test fun failedPreconditionReturnsCurrentRealSnapshot() {
        val backend = FakeBackend()
        val controller = HceController(backend)
        controller.enable(bytesA, "card-a")
        // 例如用户随后关闭了 NFC：启用 B 被前置检查拒绝，应带回当前 A 的真实状态。
        val result = controller.failed("请先开启系统 NFC")
        assertEquals(false, result["ok"])
        assertEquals(true, result["active"])
        assertEquals("card-a", result["cardId"])
        assertEquals(true, result["preferred"])
    }

    @Test fun repeatedEnableOfSameCardIsIdempotent() {
        val backend = FakeBackend()
        val controller = HceController(backend)
        controller.enable(bytesA, "card-a")
        val again = controller.enable(bytesA, "card-a")
        assertEquals(true, again["ok"])
        assertEquals("card-a", again["cardId"])
        assertEquals(true, again["preferred"])
    }
}
