package com.tinghai.campusrun.ui

import android.app.*
import android.content.*
import android.content.pm.PackageManager
import android.nfc.*
import android.nfc.cardemulation.CardEmulation
import android.nfc.tech.*
import android.os.*
import android.provider.Settings
import android.widget.*
import com.tinghai.campusrun.Graph
import com.tinghai.campusrun.R
import com.tinghai.campusrun.core.*
import com.tinghai.campusrun.nfc.CampusHceService
import java.util.concurrent.atomic.AtomicBoolean

class NfcActivity : Activity(), NfcAdapter.ReaderCallback {
    @Volatile private var mode = 0 // read / write / emulate; reader mode and HCE are mutually exclusive.
    private var adapter: NfcAdapter? = null
    private var resumed = false
    private val busy = AtomicBoolean(false)
    @Volatile private var pendingWrite: ByteArray? = null
    private lateinit var state: TextView
    private lateinit var result: TextView
    private lateinit var input: EditText
    private lateinit var armedButton: Button
    private lateinit var format: RadioGroup
    private val screen = android.os.Handler(Looper.getMainLooper())
    private var compatReader = false
    private var uriDraft = false
    private val stateReceiver = object : BroadcastReceiver() { override fun onReceive(c: Context?, i: Intent?) { updateState(); configureReader() } }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState); Graph.init(application)
        adapter = (getSystemService(NFC_SERVICE) as NfcManager?)?.defaultAdapter
        mode = savedInstanceState?.getInt("mode") ?: 0
        uriDraft = savedInstanceState?.getBoolean("draftUri") ?: Graph.nfc.uriMode
        build(savedInstanceState?.getString("draft"))
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(stateReceiver, IntentFilter(NfcAdapter.ACTION_ADAPTER_STATE_CHANGED), RECEIVER_EXPORTED)
        else @Suppress("DEPRECATION") registerReceiver(stateReceiver, IntentFilter(NfcAdapter.ACTION_ADAPTER_STATE_CHANGED))
    }
    private fun build(draft: String? = null) {
        val body = vbox(20)
        state = tv("", 14f, Palette.primary).bold(); body.addView(state)
        body.addView(btn("打开系统 NFC 设置") { runCatching { startActivity(Intent(Settings.ACTION_NFC_SETTINGS)) }.onFailure { toast("此设备没有 NFC 设置") } })
        val tabs = hbox()
        listOf("读取标签", "写入标签", "手机模拟").forEachIndexed { i, label ->
            tabs.addView(btn(label) { pendingWrite = null; mode = i; build(input.text.toString()); configureReader() }.apply {
                if (mode == i) { setTextColor(android.graphics.Color.WHITE); backgroundTintList = android.content.res.ColorStateList.valueOf(Palette.primary) }
            }, LinearLayout.LayoutParams(0, dp(52), 1f))
        }
        body.addView(space(16)); body.addView(tabs); body.addView(space(20))
        result = tv(if (mode == 0) "将普通标签贴近手机 NFC 感应区。读取结果只在本机显示，不会自动打开网址。" else if (mode == 1) "填写内容，点击开始写入后再贴近标签。" else "保持 NFC 开启、屏幕点亮并解锁，让另一台读卡设备贴近本机。", 15f, Palette.muted).apply { setTextIsSelectable(true) }
        body.addView(result); body.addView(space(16))
        format = RadioGroup(this).apply {
            orientation = RadioGroup.HORIZONTAL
            addView(RadioButton(this@NfcActivity).apply { id = R.id.nfc_type_text; text = "文字"; minHeight = dp(48); setTextColor(Palette.ink) })
            addView(RadioButton(this@NfcActivity).apply { id = R.id.nfc_type_uri; text = "网址"; minHeight = dp(48); setTextColor(Palette.ink) })
            check(if (uriDraft) R.id.nfc_type_uri else R.id.nfc_type_text)
            setOnCheckedChangeListener { _, id -> uriDraft = id == R.id.nfc_type_uri }
        }
        input = field("输入文字或 https:// 网址", draft ?: Graph.nfc.tagText).apply { isSingleLine = false; maxLines = 5; minLines = 2 }
        if (mode != 0) {
            body.addView(format); body.addView(input)
            body.addView(tv("文字或网址内容最多 1024 个 UTF-8 字节；实际写入还受标签容量限制。", 12f, Palette.muted))
        }
        if (mode == 0) {
            val option = Switch(this).apply { text = "读取另一台手机的模拟标签"; setTextColor(Palette.ink); minHeight = dp(56); isChecked = compatReader
                setOnCheckedChangeListener { _, enabled -> compatReader = enabled; configureReader() } }
            body.addView(option); body.addView(tv("普通贴纸标签保持关闭；手机模拟标签可开启 ISO-DEP 兼容读取。", 12f, Palette.muted))
        }
        armedButton = primaryButton(if (mode == 1) "开始写入" else "保存模拟内容") {
            if (mode == 1 && pendingWrite != null) { armWrite(null); result.text = "已取消写入"; return@primaryButton }
            val bytes = payload() ?: return@primaryButton
            if (mode == 1) {
                AlertDialog.Builder(this).setTitle("准备写入标签").setMessage("会覆盖所贴标签上的现有 NDEF 内容，需要 ${bytes.size} 字节。不会锁定标签或修改标签 UID。").setNegativeButton("取消", null).setPositiveButton("准备好了") { _, _ -> armWrite(bytes); result.text = "正在等待标签，请贴近并保持不动…" }.show()
            } else {
                Graph.nfc.tagText = input.text.toString(); Graph.nfc.uriMode = format.checkedRadioButtonId == R.id.nfc_type_uri
                Graph.store.putString("tagText", Graph.nfc.tagText); Graph.store.putString("tagUriMode", Graph.nfc.uriMode.toString())
                result.text = "模拟内容已保存，共 ${bytes.size} 个 NDEF 字节。下一次贴靠读取生效。"; toast("已保存")
            }
        }
        if (mode != 0) body.addView(armedButton, LinearLayout.LayoutParams(-1, dp(56)))
        if (mode == 2) {
            val supported = packageManager.hasSystemFeature(PackageManager.FEATURE_NFC_HOST_CARD_EMULATION)
            body.addView(Switch(this).apply { text = "启用手机 NDEF 标签模拟"; minHeight = dp(56); setTextColor(Palette.ink); isEnabled = supported; isChecked = Graph.nfc.enabled
                setOnCheckedChangeListener { _, value ->
                    if (value && payload() == null) { isChecked = false; return@setOnCheckedChangeListener }
                    if (value) {
                        Graph.nfc.tagText = input.text.toString(); Graph.nfc.uriMode = format.checkedRadioButtonId == R.id.nfc_type_uri
                        Graph.store.putString("tagText", Graph.nfc.tagText); Graph.store.putString("tagUriMode", Graph.nfc.uriMode.toString())
                    }
                    Graph.nfc.enabled = value; Graph.store.putString("hceEnabled", value.toString()); configureReader(); updateState()
                } })
            val last = Graph.store.getString("hceLastReadAt")?.toLongOrNull()
            body.addView(tv(if (last == null) "尚无外部设备读取记录" else "上次被读取：${java.text.SimpleDateFormat("MM-dd HH:mm:ss", java.util.Locale.getDefault()).format(java.util.Date(last))}", 13f, Palette.muted))
            body.addView(tv("模拟只读 NDEF 文字／网址标签。不复制门禁、银行卡、身份证或 UID。部分设备存在多个 HCE 应用时，需要在系统 NFC 设置中选择本应用。", 12f, Palette.muted))
        }
        body.addView(space(12)); body.addView(btn("复制读取结果") {
            (getSystemService(CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("NFC 结果", result.text)); toast("已复制")
        })
        subpage("NFC 工具", body); updateState()
    }
    private fun payload(): ByteArray? = runCatching {
        val value = input.text.toString(); require(value.isNotBlank() && value.toByteArray(Charsets.UTF_8).size <= 1024) { "请输入 1–1024 个 UTF-8 字节" }
        if (format.checkedRadioButtonId == R.id.nfc_type_uri) NdefCodec.uri(value) else NdefCodec.text(value)
    }.onFailure { input.error = it.message }.getOrNull()
    private fun updateState() {
        val supported = adapter != null
        val defaultHce = adapter?.let { runCatching { CardEmulation.getInstance(it).isDefaultServiceForCategory(ComponentName(this, CampusHceService::class.java), CardEmulation.CATEGORY_PAYMENT) }.getOrDefault(false) } ?: false
        state.text = when { !supported -> "此设备不支持 NFC，无法读写实体标签"; adapter?.isEnabled != true -> "NFC 已关闭，请在系统设置中开启"; mode == 2 && !packageManager.hasSystemFeature(PackageManager.FEATURE_NFC_HOST_CARD_EMULATION) -> "此设备支持 NFC 读写，但不支持 HCE 手机模拟"; mode == 2 -> if (Graph.nfc.enabled) "手机模拟已启用 · 请保存内容并保持解锁" + (if (defaultHce) " · 已设为默认 NFC 服务" else " · 未设为默认（可在系统 NFC 设置中选择）") else "手机模拟未启用"; mode == 1 -> "写入模式 · 等待你确认后才写入"; else -> "读取模式 · 等待标签" }
        if (::armedButton.isInitialized && mode == 1) armedButton.isEnabled = supported && adapter?.isEnabled == true
    }
    private fun configureReader() {
        // 5.0 修复：手机模拟必须在整个贴靠期间保持 Activity 前台；把屏幕常亮直到离开本页，
        // 否则系统息屏 → onPause → unsetPreferredService，外部读卡器就读不到 HCE。
        if (mode == 2) window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        else window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        if (!resumed) return
        val nfc = adapter ?: return
        runCatching { nfc.disableReaderMode(this) }
        runCatching { CardEmulation.getInstance(nfc).unsetPreferredService(this) }
        if (!nfc.isEnabled) return
        if (mode == 2) {
            if (Graph.nfc.enabled && packageManager.hasSystemFeature(PackageManager.FEATURE_NFC_HOST_CARD_EMULATION)) runCatching { CardEmulation.getInstance(nfc).setPreferredService(this, ComponentName(this, CampusHceService::class.java)) }
        } else runCatching {
            var flags = NfcAdapter.FLAG_READER_NFC_A or NfcAdapter.FLAG_READER_NFC_B or NfcAdapter.FLAG_READER_NFC_F or NfcAdapter.FLAG_READER_NFC_V
            if (mode == 0 && compatReader) flags = NfcAdapter.FLAG_READER_NFC_A or NfcAdapter.FLAG_READER_SKIP_NDEF_CHECK
            nfc.enableReaderMode(this, this, flags, Bundle().apply { putInt(NfcAdapter.EXTRA_READER_PRESENCE_CHECK_DELAY, 250) })
        }.onFailure { result.text = "无法进入 NFC 读写模式：${it.message}" }
    }
    override fun onTagDiscovered(tag: Tag) {
        if (!busy.compareAndSet(false, true)) return
        val write = pendingWrite
        try {
            val bytes: ByteArray
            var formatted = false
            if (mode == 1) {
                if (write == null) { showResult("已发现标签；请先点击开始写入并确认。不会自动覆盖内容。"); return }
                val ndef = Ndef.get(tag)
                if (ndef != null) {
                    try {
                        ndef.connect()
                        NdefWriter.writeAndVerify(object : NdefStorage {
                            override val capacity get() = ndef.maxSize
                            override val writable get() = ndef.isWritable
                            override fun write(bytes: ByteArray) { ndef.writeNdefMessage(NdefMessage(bytes)) }
                            override fun read(): ByteArray? = ndef.ndefMessage?.toByteArray()
                        }, write)
                    } finally { runCatching { ndef.close() } }
                } else {
                    val formatable = NdefFormatable.get(tag) ?: error("标签不支持 NDEF 写入或格式化")
                    try { formatable.connect(); formatable.format(NdefMessage(write)); formatted = true } finally { runCatching { formatable.close() } }
                }
                bytes = write; pendingWrite = null
                showResult((if (formatted) "已格式化并写入；请移开后重新读取核验。" else "写入成功，已读回核验。") + "\n${describe(tag, bytes)}")
                screen.post { if (!isDestroyed && mode == 1) armWrite(null) }
            } else {
                val ndef = Ndef.get(tag)
                bytes = if (ndef != null && !compatReader) {
                    try { ndef.connect(); ndef.ndefMessage?.toByteArray() ?: error("标签没有 NDEF 内容") } finally { runCatching { ndef.close() } }
                } else {
                    val iso = IsoDep.get(tag) ?: error("标签没有可读取的 NDEF 内容；若为普通标签，请关闭手机标签兼容选项")
                    try { iso.connect(); iso.timeout = 5000; Type4Reader.read(iso::transceive) } finally { runCatching { iso.close() } }
                }
                showResult(describe(tag, bytes))
            }
            runCatching { adapter?.ignore(tag, 1500, null, null) }
        } catch (e: Exception) { showResult(when (e) { is TagLostException -> "标签已移开，请重新贴近并保持不动"; else -> e.message ?: "NFC 操作失败，请重新贴靠" }) }
        finally { busy.set(false) }
    }
    private fun describe(tag: Tag, bytes: ByteArray): String {
        val entries = runCatching { NdefCodec.decode(bytes).joinToString("\n\n") { "${it.kind}\n${it.value}" } }.getOrElse { "暂不支持解码此 NDEF 记录（${bytes.size} 字节）" }
        return "UID：${tag.id?.joinToString(":") { "%02X".format(it) } ?: "不可用"}\n技术：${tag.techList.joinToString { it.substringAfterLast('.') }}\nNDEF：${bytes.size} 字节\n\n$entries"
    }
    private fun showResult(value: String) { screen.post { if (!isDestroyed && !isFinishing) result.text = value } }
    private fun armWrite(bytes: ByteArray?) {
        pendingWrite = bytes
        armedButton.text = if (bytes == null) "开始写入" else "取消写入"
        input.isEnabled = bytes == null
        for (i in 0 until format.childCount) format.getChildAt(i).isEnabled = bytes == null
    }
    private fun toast(value: String) { Toast.makeText(this, value, Toast.LENGTH_SHORT).show() }
    override fun onResume() { super.onResume(); resumed = true; if (mode == 1 && pendingWrite == null) armedButton.text = "开始写入"; updateState(); configureReader() }
    override fun onPause() { resumed = false; window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON); if (mode == 1 && pendingWrite != null) { armWrite(null); result.text = "已离开页面，等待写入已取消" }; runCatching { adapter?.disableReaderMode(this) }; adapter?.let { runCatching { CardEmulation.getInstance(it).unsetPreferredService(this) } }; super.onPause() }
    override fun onSaveInstanceState(outState: Bundle) { outState.putInt("mode", mode); outState.putString("draft", input.text.toString()); outState.putBoolean("draftUri", uriDraft); super.onSaveInstanceState(outState) }
    override fun onDestroy() { runCatching { unregisterReceiver(stateReceiver) }; screen.removeCallbacksAndMessages(null); super.onDestroy() }
}
