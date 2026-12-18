package com.tinghai.campusrun

import android.Manifest
import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.IntentFilter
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
import com.tinghai.campusrun.native.RealLocationLookup
import com.tinghai.campusrun.native.OverlayControlService
import com.tinghai.campusrun.nfc.CampusHceService
import com.tinghai.campusrun.nfc.HceStore
import com.tinghai.campusrun.nfc.Type4Reader
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import com.tinghai.campusrun.maps.AmapAccess
import com.tinghai.campusrun.maps.AmapPlatformView
import com.amap.api.services.poisearch.PoiSearchV2
import com.amap.api.services.core.LatLonPoint
import com.amap.api.services.core.AMapException
import com.amap.api.services.geocoder.GeocodeSearch
import com.amap.api.services.geocoder.GeocodeQuery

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
    @Volatile private var pendingWrite: ByteArray? = null
    private val maps = linkedSetOf<AmapPlatformView>()
    private val amapAccess by lazy { AmapAccess(this) }
    private var documentResult: MethodChannel.Result? = null
    private var documentContent: String? = null
    private val realLookup by lazy {RealLocationLookup(this)}
    private var pendingOverlayStart=false
    private var pendingOverlayPermission=false
    private val runControls=object:BroadcastReceiver(){override fun onReceive(context:Context,intent:Intent){channel?.invokeMethod(when(intent.action){LocationKeepAliveService.STOP->"stopSimulation";OverlayControlService.CHANGED->"overlayChanged";OverlayControlService.START->"startSimulation";else->"togglePause"},null)}}

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        pendingOverlayStart=intent.getBooleanExtra("overlayStart",false)
        mock = MockLocationEngine.get(applicationContext)
        mock.clearStaleProviders()
        adapter = (getSystemService(NFC_SERVICE) as? android.nfc.NfcManager)?.defaultAdapter
        val filter=IntentFilter().apply{addAction(LocationKeepAliveService.STOP);addAction(LocationKeepAliveService.TOGGLE);addAction(OverlayControlService.CHANGED);addAction(OverlayControlService.START)}
        if(Build.VERSION.SDK_INT>=33) registerReceiver(runControls,filter,Context.RECEIVER_NOT_EXPORTED) else @Suppress("DEPRECATION") registerReceiver(runControls,filter)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel?.setMethodCallHandler { call, result -> handle(call, result) }
        flutterEngine.platformViewsController.registry.registerViewFactory("position_simulator/amap", object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
            override fun create(context: android.content.Context, id: Int, args: Any?): PlatformView {
                return AmapPlatformView(this@MainActivity, flutterEngine.dartExecutor.binaryMessenger, id, amapAccess, args as? Map<*, *> ?: emptyMap<Any,Any>()) { maps.remove(it) }.also { maps.add(it) }
            }
        })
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
            "lastReadbackAltitude" to mock.lastReadbackAltitude,
            "locationEnabled" to locationEnabled,
            "fineLocation" to (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED),
            "overlayAllowed" to (Build.VERSION.SDK_INT < 23 || Settings.canDrawOverlays(this)),
            "overlayVisible" to OverlayControlService.visible,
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
                "getRealLocation" -> realLookup.locate(result)
                "cancelRealLocation" -> {realLookup.cancel();result.success(true)}
                "takeOverlayStart" -> {val pending=pendingOverlayStart;pendingOverlayStart=false;result.success(pending)}
                "overlayState" -> {OverlayControlService.paused=call.arguments==true;result.success(true)}
                "toggleOverlay" -> {
                    if(OverlayControlService.visible) {stopService(Intent(this,OverlayControlService::class.java));result.success(false)}
                    else if(Settings.canDrawOverlays(this)) {OverlayControlService.show(this);result.success(true)}
                    else {pendingOverlayPermission=true;startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION,Uri.parse("package:$packageName")));result.success(false)}
                }
                "openGpxDocument" -> {
                    check(documentResult==null) { "请先完成当前文件操作" }
                    documentResult=result
                    startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*").addCategory(Intent.CATEGORY_OPENABLE),41201)
                }
                "saveDocument" -> {
                    check(documentResult==null) { "请先完成当前文件操作" }
                    val a=call.arguments as Map<*, *>
                    documentContent=a["content"] as String;documentResult=result
                    startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).setType(a["mime"] as? String ?: "text/plain").addCategory(Intent.CATEGORY_OPENABLE).putExtra(Intent.EXTRA_TITLE,a["name"] as? String ?: "位置模拟.txt"),41202)
                }
                "amapConfig" -> result.success(amapAccess.config())
                "amapSetConsent" -> { amapAccess.setConsent(call.arguments == true); result.success(amapAccess.config()) }
                "amapSetKey" -> { amapAccess.setKey((call.arguments as? String ?: "").trim()); result.success(amapAccess.config()) }
                "amapSearch" -> searchPlaces(call.arguments as? Map<*, *> ?: emptyMap<Any,Any>(), result)
                "openUrl" -> {
                    val uri = Uri.parse(call.arguments as String)
                    require(uri.scheme == "https")
                    startActivity(Intent(Intent.ACTION_VIEW,uri)); result.success(true)
                }
                "appVersion" -> {
                    val info = packageManager.getPackageInfo(packageName,0)
                    result.success(info.versionName ?: "")
                }
                "getStatus" -> result.success(status())
                "openDeveloperSettings" -> { startActivity(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS)); result.success(true) }
                "openLocationSettings" -> { startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)); result.success(true) }
                "openNfcSettings" -> { startActivity(Intent(Settings.ACTION_NFC_SETTINGS)); result.success(true) }
                "openOverlaySettings" -> {
                    pendingOverlayPermission=true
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
                    val manager = getSystemService(LOCATION_SERVICE) as android.location.LocationManager
                    val enabled = if(Build.VERSION.SDK_INT>=28) manager.isLocationEnabled else manager.isProviderEnabled("gps")
                    if(!enabled) {mock.stop(); result.success(mapOf("ok" to false,"error" to "系统定位已关闭，模拟已停止")); return}
                    val a = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                    val ok = mock.push(
                        (a["lat"] as Number).toDouble(), (a["lng"] as Number).toDouble(),
                        (a["altitude"] as Number?)?.toDouble() ?: 0.0,
                        (a["horizontalAccuracy"] as Number?)?.toDouble() ?: 5.0,
                        (a["speed"] as Number?)?.toDouble() ?: 0.0,
                        (a["course"] as Number?)?.toDouble() ?: 0.0,
                        (a["verticalAccuracy"] as Number?)?.toDouble() ?: 3.0
                    )
                    result.success(mapOf("ok" to ok, "error" to mock.lastError, "readback" to mock.lastReadback, "delivered" to mock.lastDelivered,"altitude" to mock.lastReadbackAltitude))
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
                    val value=a["text"] as? String ?: "位置模拟 NFC"
                    val bytes=if(a["uri"]==true) com.tinghai.campusrun.nfc.NdefCodec.uri(value) else com.tinghai.campusrun.nfc.NdefCodec.text(value,"zh")
                    require(bytes.size<=4096) { "模拟标签最多支持 4096 个 NDEF 字节" }
                    HceStore.setContent(this, a["text"] as? String ?: "位置模拟 NFC", a["uri"] as? Boolean ?: false)
                    result.success(true)
                }
                "nfcSetEnabled" -> {
                    val on = call.arguments as? Boolean ?: false
                    val nfc = adapter
                    if (on) {
                        if (nfc == null) { result.success(mapOf("ok" to false, "error" to "此设备没有 NFC")); return }
                        if(!nfc.isEnabled || !packageManager.hasSystemFeature(PackageManager.FEATURE_NFC_HOST_CARD_EMULATION)) {result.success(mapOf("ok" to false,"error" to "请确认设备支持 HCE 并开启系统 NFC")); return}
                        nfc.disableReaderMode(this);readerOn=false;pendingWrite=null
                        setHcePreferred()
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
                    readerOn = true
                    configureReader()
                    result.success(true)
                }
                "nfcStopReader" -> { adapter?.disableReaderMode(this); readerOn = false; pendingWrite=null; result.success(true) }
                "nfcPrepareWrite" -> {
                    val list = (call.arguments as? List<*>)?.mapNotNull { (it as? Number)?.toInt() }?.map { it.toByte() }?.toByteArray()
                    check(adapter?.isEnabled==true) { "请先开启 NFC，且设备须支持 NFC" }
                    require(list!=null && list.isNotEmpty() && list.size<=4096) { "NDEF 内容必须在 1～4096 字节之间" }
                    NdefMessage(list)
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

    @Deprecated("Android document provider result")
    override fun onActivityResult(requestCode: Int,resultCode: Int,data: Intent?) {
        super.onActivityResult(requestCode,resultCode,data)
        if(requestCode!=41201 && requestCode!=41202) return
        val result=documentResult ?: return
        val content=documentContent;documentResult=null;documentContent=null
        val uri=data?.data
        if(resultCode!=Activity.RESULT_OK || uri==null) {result.success(null);return}
        Thread {
            try {
                if(requestCode==41201) {
                    val bytes=contentResolver.openInputStream(uri)?.use { input ->
                        val out=java.io.ByteArrayOutputStream();val buffer=ByteArray(8192)
                        while(true) {val count=input.read(buffer);if(count<0) break;out.write(buffer,0,count);require(out.size()<=2*1024*1024) {"GPX 文件不得超过 2 MB"}}
                        out.toByteArray()
                    } ?: error("无法读取所选文件")
                    runOnUiThread {result.success(String(bytes,Charsets.UTF_8))}
                } else {
                    contentResolver.openOutputStream(uri,"wt")?.use {it.write((content ?: "").toByteArray(Charsets.UTF_8))} ?: error("无法写入所选位置")
                    runOnUiThread {result.success(true)}
                }
            } catch(e:Exception) {runOnUiThread {result.error("DOCUMENT",e.message,null)}}
        }.start()
    }

    private fun setHcePreferred() {
        val nfc=adapter ?: return
        if(!nfc.isEnabled || !packageManager.hasSystemFeature(PackageManager.FEATURE_NFC_HOST_CARD_EMULATION)) return
        runCatching {CardEmulation.getInstance(nfc).setPreferredService(this,ComponentName(this,CampusHceService::class.java))}
    }
    private fun configureReader() {
        val nfc=adapter ?: return
        if(!nfc.isEnabled || !readerOn) return
        runCatching {CardEmulation.getInstance(nfc).unsetPreferredService(this)}
        var flags=NfcAdapter.FLAG_READER_NFC_A or NfcAdapter.FLAG_READER_NFC_B or NfcAdapter.FLAG_READER_NFC_F or NfcAdapter.FLAG_READER_NFC_V
        if(readerCompat) flags=NfcAdapter.FLAG_READER_NFC_A or NfcAdapter.FLAG_READER_SKIP_NDEF_CHECK
        nfc.enableReaderMode(this,this,flags,Bundle().apply {putInt(NfcAdapter.EXTRA_READER_PRESENCE_CHECK_DELAY,250)})
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        channel?.invokeMethod("onPermissionResult", mapOf("requestCode" to requestCode, "granted" to (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)))
    }

    override fun onResume() {
        super.onResume()
        if(Settings.canDrawOverlays(this) && (pendingOverlayPermission || OverlayControlService.enabled(this)) && !OverlayControlService.visible) OverlayControlService.show(this)
        pendingOverlayPermission=false
        maps.forEach { it.resume() }
        if (::mock.isInitialized && !mock.active) mock.clearStaleProviders()
        if(readerOn) configureReader()
        if (HceStore.enabled(this) && !readerOn) setHcePreferred()
        channel?.invokeMethod("onResume", null)
    }

    override fun onPause() {
        maps.forEach { it.pause() }
        adapter?.disableReaderMode(this)
        runCatching { adapter?.let { CardEmulation.getInstance(it).unsetPreferredService(this) } }
        pendingWrite = null
        super.onPause()
    }
    override fun onDestroy() {realLookup.cancel(); maps.toList().forEach { it.dispose() };runCatching{unregisterReceiver(runControls)}; super.onDestroy() }
    override fun onNewIntent(intent:Intent) {super.onNewIntent(intent);setIntent(intent);if(intent.getBooleanExtra("overlayStart",false)) {pendingOverlayStart=true;channel?.invokeMethod("onResume",null)}}

    private fun searchPlaces(args: Map<*, *>, result: MethodChannel.Result) {
        amapAccess.initialize()
        val query = (args["query"] as? String ?: "").trim()
        require(query.isNotEmpty() && query.length <= 120) { "请输入有效地点名称" }
        val q = PoiSearchV2.Query(query, "").apply {
            pageSize=10; pageNum=0
            val lat=(args["lat"] as? Number)?.toDouble(); val lng=(args["lng"] as? Number)?.toDouble()
            if(lat!=null && lng!=null) location=LatLonPoint(lat,lng)
        }
        val poi=PoiSearchV2(this,q); val geo=GeocodeSearch(this)
        Thread {
            try {
                val found= arrayListOf<Map<String,Any>>()
                poi.searchPOI()?.pois?.forEach { item -> item.latLonPoint?.let { p ->
                    found.add(mapOf("name" to item.title,"address" to listOfNotNull(item.cityName,item.snippet).joinToString(" "),"lat" to p.latitude,"lng" to p.longitude))
                } }
                if(found.isEmpty()) geo.getFromLocationName(GeocodeQuery(query,""))?.take(10)?.forEach { item -> item.latLonPoint?.let { p ->
                    found.add(mapOf("name" to (item.formatAddress ?: query),"address" to "","lat" to p.latitude,"lng" to p.longitude))
                } }
                runOnUiThread { result.success(found) }
            } catch(e: Exception) {
                val code=(e as? AMapException)?.errorCode ?: 0
                val message=when(code) {
                    1001,1008 -> "高德 Key 与当前包名／签名不匹配，请检查地图设置"
                    1002,1013 -> "高德 Key 无效，请检查地图设置"
                    1004,1005,1010 -> "高德服务调用已达配额，请稍后重试"
                    else -> "高德搜索失败，请检查网络或使用坐标输入（$code）"
                }
                runOnUiThread {result.error("AMAP_SEARCH",message,null)}
            }
        }.start()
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
            var verified=false
            val ndef = Ndef.get(tag)
            if (ndef != null) {
                try {
                    ndef.connect()
                    if (!ndef.isWritable) throw IllegalStateException("标签只读")
                    if (ndef.maxSize < payload.size) throw IllegalStateException("标签容量不足：${ndef.maxSize} < ${payload.size}")
                    ndef.writeNdefMessage(NdefMessage(payload))
                    val readback = ndef.ndefMessage?.toByteArray()
                    if (readback == null || !readback.contentEquals(payload)) throw IllegalStateException("读回内容不一致")
                    verified=true
                } finally { runCatching { ndef.close() } }
            } else {
                val f = NdefFormatable.get(tag) ?: throw IllegalStateException("标签不支持 NDEF 写入或格式化")
                try { f.connect(); f.format(NdefMessage(payload)) } finally { runCatching { f.close() } }
            }
            pendingWrite = null
            runOnUiThread { channel?.invokeMethod("nfcWriteResult", mapOf("ok" to true, "message" to if(verified) "写入成功，已读回核验" else "已格式化并写入，请重新贴靠读取以核验内容")) }
        } catch (e: Exception) {
            runOnUiThread { channel?.invokeMethod("nfcWriteResult", mapOf("ok" to false, "message" to (e.message ?: "写入失败"))) }
        }
    }
}
