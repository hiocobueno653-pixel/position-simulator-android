package com.tinghai.campusrun

import android.Manifest
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.nfc.NdefMessage
import android.nfc.NdefRecord
import android.nfc.NfcAdapter
import android.nfc.Tag
import android.nfc.cardemulation.CardEmulation
import android.nfc.tech.IsoDep
import android.nfc.tech.Ndef
import android.nfc.tech.NdefFormatable
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.widget.Toast
import com.tinghai.campusrun.native.LocationKeepAliveService
import com.tinghai.campusrun.native.MockLocationEngine
import com.tinghai.campusrun.nfc.CampusHceService
import com.tinghai.campusrun.nfc.HceStore
import com.tinghai.campusrun.nfc.Type4Reader
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Flutter 版唯一 Activity：Flutter 负责 UI + Dart 引擎；这里提供 Android 专属桥
 * （TestProvider 定位、前台保活、ReaderMode 读卡、HCE 手机模拟）。
 */
class MainActivity : FlutterActivity(), NfcAdapter.ReaderCallback {
    private val channelName = "com.tinghai.campusrun/native"
    private var channel: MethodChannel? = null
    private lateinit var mock: MockLocationEngine
    private var adapter: NfcAdapter? = null
    private var readerOn = false
    private var readerCompat = false
    private var pendingWrite: ByteArray? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        mock = MockLocationEngine(applicationContext)
        adapter = (getSystemService(NFC_SERVICE) as? android.nfc.NfcManager)?.defaultAdapter
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel?.setMethodCallHandler { call, result -> handle(call, result) }
    }

    private fun status(): Map<String, Any?> {
        val lm = getSystemService(LOCATION_SERVICE) as android.location.LocationManager
        val locationEnabled = if (Build.VERSION.SDK_INT >= 28) lm.isLocationEnabled else lm.isProviderEnabled("gps")
        return mapOf(
            "sdkInt" to Build.VERSION.SDK_INT,
            "manufacturer" to Build.MANUFACTURER,
            "model" to Build.MODEL,
            "mockAllowed" to mock.isMockLocationApp(),
            "mockActive" to mock.active,
            "activeProviders" to mock.installed.toList(),
            "lastWarning" to mock.lastWarning,
            "lastError" to mock.lastError,
            "lastPushedAt" to mock.lastPushedAt,
            "lastReadback" to mock.lastReadback,
            "lastDelivered" to mock.lastDelivered,
            "locationEnabled" to locationEnabled,
            "fineLocation" to (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED),
            "overlayAllowed" to (Build.VERSION.SDK_INT < 23 || Settings.canDrawOverlays(this)),
            "hasNfc" to (adapter != null),
            "nfcEnabled" to (adapter?.isEnabled == true),
            "hceSupported" to packageManager.hasSystemFeature(PackageManager.FEATURE_NFC_HOST_CARD_EMULATION),
            "hceEnabled" to HceStore.enabled(this),
            "hceLastReadAt" to HceStore.lastReadAt(this),
            "readerOn" to readerOn,
        )
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "getStatus" -> result.success(status())
                "openDeveloperSettings" -> { startActivity(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS)); result.success(true) }
                "openLocationSettings" -> { startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)); result.success(true) }
                "openNfcSettings" -> { startActivity(Intent(Settings.ACTION_NFC_SETTINGS)); result.success(true) }
                "openOverlaySettings" -> {
                    if (Build.VERSION.SDK_INT >= 23) startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
                    result.success(true)
                }
                "openAppDetails" -> { startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))); result.success(true) }
                "requestLocationPermission" -> {
                    requestPermissions(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION), 1001)
                    result.success(true)
                }
                "mockStart" -> {
                    val ok = mock.start()
                    result.success(mapOf("ok" to ok, "error" to mock.lastError, "warning" to mock.lastWarning, "providers" to mock.installed.toList()))
                }
                "mockPush" -> {
                    val a = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                    val ok = mock.push(
                        (a["lat"] as Number).toDouble(), (a["lng"] as Number).toDouble(),
                        (a["altitude"] as Number?)?.toDouble() ?: 0.0,
                        (a["accuracy"] as Number?)?.toDouble() ?: 5.0,
                        (a["speed"] as Number?)?.toDouble() ?: 0.0,
                        (a["course"] as Number?)?.toDouble() ?: 0.0,
                        (a["verticalAccuracy"] as Number?)?.toDouble() ?: 3.0
                    )
                    result.success(mapOf("ok" to ok, "error" to mock.lastError, "readback" to mock.lastReadback, "delivered" to mock.lastDelivered))
                }
                "mockStop" -> { mock.stop(); result.success(true) }
                "startKeepAlive" -> {
                    if (Build.VERSION.SDK_INT >= 26) startForegroundService(Intent(this, LocationKeepAliveService::class.java))
                    else startService(Intent(this, LocationKeepAliveService::class.java))
                    result.success(true)
                }
                "stopKeepAlive" -> { stopService(Intent(this, LocationKeepAliveService::class.java)); result.success(true) }
                "nfcConfigure" -> {
                    val a = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                    HceStore.setContent(this, a["text"] as? String ?: "位置模拟 NFC", a["uri"] as? Boolean ?: false)
                    result.success(true)
                }
                "nfcSetEnabled" -> {
                    val on = call.arguments as? Boolean ?: false
                    val nfc = adapter
                    if (on) {
                        if (nfc == null) { result.success(mapOf("ok" to false, "error" to "此设备没有 NFC")); return }
                        val cm = CardEmulation.getInstance(nfc)
                        cm.setPreferredService(this, ComponentName(this, CampusHceService::class.java))
                        HceStore.setEnabled(this, true)
                        result.success(mapOf("ok" to true, "error" to null))
                    } else {
                        HceStore.setEnabled(this, false)
                        runCatching { nfc?.let { CardEmulation.getInstance(it).unsetPreferredService(this) } }
                        result.success(mapOf("ok" to true, "error" to null))
                    }
                }
                "nfcStartReader" -> {
                    val a = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                    readerCompat = a["compat"] as? Boolean ?: false
                    val nfc = adapter
                    if (nfc == null || !nfc.isEnabled) { result.success(false); return }
                    var flags = NfcAdapter.FLAG_READER_NFC_A or NfcAdapter.FLAG_READER_NFC_B or NfcAdapter.FLAG_READER_NFC_F or NfcAdapter.FLAG_READER_NFC_V
                    if (readerCompat) flags = NfcAdapter.FLAG_READER_NFC_A or NfcAdapter.FLAG_READER_SKIP_NDEF_CHECK
                    nfc.enableReaderMode(this, this, flags, Bundle().apply { putInt(NfcAdapter.EXTRA_READER_PRESENCE_CHECK_DELAY, 250) })
                    readerOn = true
                    result.success(true)
                }
                "nfcStopReader" -> { adapter?.disableReaderMode(this); readerOn = false; result.success(true) }
                "nfcPrepareWrite" -> {
                    val list = (call.arguments as? List<*>)?.mapNotNull { (it as? Number)?.toInt() }?.map { it.toByte() }?.toByteArray()
                    pendingWrite = list
                    result.success(list != null)
                }
                "nfcCancelWrite" -> { pendingWrite = null; result.success(true) }
                "keepScreenOn" -> {
                    val on = call.arguments as? Boolean ?: false
                    if (on) window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    else window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    result.success(true)
                }
                "toast" -> { Toast.makeText(this, call.arguments as? String ?: "", Toast.LENGTH_SHORT).show(); result.success(true) }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("NATIVE_ERROR", e.message, e.toString())
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        channel?.invokeMethod("onPermissionResult", mapOf("requestCode" to requestCode, "granted" to (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)))
    }

    override fun onResume() {
        super.onResume()
        channel?.invokeMethod("onResume", null)
    }

    override fun onTagDiscovered(tag: Tag) {
        val payload = pendingWrite
        if (payload != null) { writeTag(tag, payload); return }
        try {
            var bytes: ByteArray? = null
            val ndef = Ndef.get(tag)
            if (ndef != null && !readerCompat) {
                try { ndef.connect(); bytes = ndef.ndefMessage?.toByteArray() } finally { runCatching { ndef.close() } }
            } else {
                val iso = IsoDep.get(tag)
                if (iso != null) { try { iso.connect(); iso.timeout = 5000; bytes = Type4Reader.read { iso.transceive(it) } } finally { runCatching { iso.close() } } }
            }
            if (bytes == null) throw IllegalStateException("标签没有可读取的 NDEF 内容")
            runCatching { adapter?.ignore(tag, 1500, null, null) }
            runOnUiThread { channel?.invokeMethod("nfcTag", mapOf("bytes" to bytes.map { it.toInt() and 0xFF }, "uid" to (tag.id?.joinToString(":") { "%02X".format(it) } ?: ""), "tech" to tag.techList.joinToString { it.substringAfterLast('.') })) }
        } catch (e: Exception) {
            runOnUiThread { channel?.invokeMethod("nfcError", e.message ?: "NFC 读取失败") }
        }
    }

    private fun writeTag(tag: Tag, payload: ByteArray) {
        try {
            val ndef = Ndef.get(tag)
            if (ndef != null) {
                try {
                    ndef.connect()
                    if (!ndef.isWritable) throw IllegalStateException("标签只读")
                    if (ndef.maxSize < payload.size) throw IllegalStateException("标签容量不足：${ndef.maxSize} < ${payload.size}")
                    ndef.writeNdefMessage(NdefMessage(payload))
                    val readback = ndef.ndefMessage?.toByteArray()
                    if (readback == null || !readback.contentEquals(payload)) throw IllegalStateException("读回内容不一致")
                } finally { runCatching { ndef.close() } }
            } else {
                val f = NdefFormatable.get(tag) ?: throw IllegalStateException("标签不支持 NDEF 写入或格式化")
                try { f.connect(); f.format(NdefMessage(payload)) } finally { runCatching { f.close() } }
            }
            pendingWrite = null
            runOnUiThread { channel?.invokeMethod("nfcWriteResult", mapOf("ok" to true, "message" to "写入成功，已读回核验")) }
        } catch (e: Exception) {
            runOnUiThread { channel?.invokeMethod("nfcWriteResult", mapOf("ok" to false, "message" to (e.message ?: "写入失败"))) }
        }
    }
}
