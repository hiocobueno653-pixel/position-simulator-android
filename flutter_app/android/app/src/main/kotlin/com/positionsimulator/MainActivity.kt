package com.positionsimulator

import android.Manifest
import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.widget.Toast
import com.amap.api.services.core.AMapException
import com.amap.api.services.core.LatLonPoint
import com.amap.api.services.geocoder.GeocodeQuery
import com.amap.api.services.geocoder.GeocodeSearch
import com.amap.api.services.poisearch.PoiSearchV2
import com.positionsimulator.maps.AmapAccess
import com.positionsimulator.maps.AmapPlatformView
import com.positionsimulator.native.LocationKeepAliveService
import com.positionsimulator.native.MockLocationEngine
import com.positionsimulator.native.OverlayControlService
import com.positionsimulator.native.RealLocationLookup
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * Flutter 版唯一 Activity：Flutter 负责 UI + Dart 引擎；这里提供 Android 专属桥
 * （TestProvider 定位、后台保活服务、高德地图平台视图及悬浮控制）。
 */
class MainActivity : FlutterActivity() {
    private val channelName = "com.positionsimulator/native"
    private var channel: MethodChannel? = null
    private lateinit var mock: MockLocationEngine
    private val maps = linkedSetOf<AmapPlatformView>()
    private val amapAccess by lazy { AmapAccess(this) }
    private var documentResult: MethodChannel.Result? = null
    private var documentContent: String? = null
    private val realLookup by lazy { RealLocationLookup(this) }
    private var pendingOverlayPermission = false

    private val runControls = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            channel?.invokeMethod(
                when (intent.action) {
                    LocationKeepAliveService.STOP -> "stopSimulation"
                    OverlayControlService.CHANGED -> "overlayChanged"
                    OverlayControlService.START -> "startSimulation"
                    else -> "togglePause"
                },
                null,
            )
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        mock = MockLocationEngine.get(applicationContext)
        mock.clearStaleProviders()
        val filter = IntentFilter().apply {
            addAction(LocationKeepAliveService.STOP)
            addAction(LocationKeepAliveService.TOGGLE)
            addAction(OverlayControlService.CHANGED)
            addAction(OverlayControlService.START)
        }
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(runControls, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(runControls, filter)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel?.setMethodCallHandler { call, result -> handle(call, result) }
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "position_simulator/amap",
            object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
                override fun create(context: Context, id: Int, args: Any?): PlatformView {
                    return AmapPlatformView(
                        this@MainActivity,
                        flutterEngine.dartExecutor.binaryMessenger,
                        id,
                        amapAccess,
                        args as? Map<*, *> ?: emptyMap<Any, Any>(),
                    ) { maps.remove(it) }.also { maps.add(it) }
                }
            },
        )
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
            "lastReadbackSpeed" to mock.lastReadbackSpeed,
            "lastReadbackHasSpeed" to mock.lastReadbackHasSpeed,
            "lastDelivered" to mock.lastDelivered,
            "lastReadbackAltitude" to mock.lastReadbackAltitude,
            "locationEnabled" to locationEnabled,
            "fineLocation" to (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED),
            "overlayAllowed" to (Build.VERSION.SDK_INT < 23 || Settings.canDrawOverlays(this)),
            "overlayVisible" to OverlayControlService.enabled(this),
            "overlayServiceRunning" to OverlayControlService.serviceRunning,
        )
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "getRealLocation" -> realLookup.locate(result)
                "cancelRealLocation" -> {
                    realLookup.cancel()
                    result.success(true)
                }
                "overlayState" -> {
                    when (val arg = call.arguments) {
                        is Map<*, *> -> {
                            OverlayControlService.paused = arg["paused"] == true
                            OverlayControlService.waitingRoute = arg["waitingRoute"] == true
                        }
                        else -> {
                            OverlayControlService.paused = arg == true
                            if (arg != true) OverlayControlService.waitingRoute = false
                        }
                    }
                    result.success(true)
                }
                "toggleOverlay" -> {
                    if (OverlayControlService.enabled(this)) {
                        stopService(Intent(this, OverlayControlService::class.java))
                        result.success(false)
                    } else if (Build.VERSION.SDK_INT < 23 || Settings.canDrawOverlays(this)) {
                        OverlayControlService.show(this)
                        result.success(true)
                    } else {
                        pendingOverlayPermission = true
                        startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
                        result.success(false)
                    }
                }
                "openGpxDocument" -> {
                    check(documentResult == null) { "请先完成当前文件操作" }
                    documentResult = result
                    startActivityForResult(
                        Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*").addCategory(Intent.CATEGORY_OPENABLE),
                        41201,
                    )
                }
                "saveDocument" -> {
                    check(documentResult == null) { "请先完成当前文件操作" }
                    val a = call.arguments as Map<*, *>
                    documentContent = a["content"] as String
                    documentResult = result
                    startActivityForResult(
                        Intent(Intent.ACTION_CREATE_DOCUMENT)
                            .setType(a["mime"] as? String ?: "text/plain")
                            .addCategory(Intent.CATEGORY_OPENABLE)
                            .putExtra(Intent.EXTRA_TITLE, a["name"] as? String ?: "位置模拟.txt"),
                        41202,
                    )
                }
                "amapConfig" -> result.success(amapAccess.config())
                "amapSetConsent" -> {
                    amapAccess.setConsent(call.arguments == true)
                    result.success(amapAccess.config())
                }
                "amapSetKey" -> {
                    amapAccess.setKey((call.arguments as? String ?: "").trim())
                    result.success(amapAccess.config())
                }
                "amapSearch" -> searchPlaces(call.arguments as? Map<*, *> ?: emptyMap<Any, Any>(), result)
                "openUrl" -> {
                    val uri = Uri.parse(call.arguments as String)
                    require(uri.scheme == "https")
                    startActivity(Intent(Intent.ACTION_VIEW, uri))
                    result.success(true)
                }
                "appVersion" -> {
                    val info = packageManager.getPackageInfo(packageName, 0)
                    result.success(info.versionName ?: "")
                }
                "getStatus" -> result.success(status())
                "openDeveloperSettings" -> {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS))
                    result.success(true)
                }
                "openLocationSettings" -> {
                    startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                    result.success(true)
                }
                "openOverlaySettings" -> {
                    pendingOverlayPermission = true
                    if (Build.VERSION.SDK_INT >= 23) {
                        startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
                    }
                    result.success(true)
                }
                "openAppDetails" -> {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                    result.success(true)
                }
                "requestLocationPermission" -> {
                    requestPermissions(
                        arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION),
                        1001,
                    )
                    result.success(true)
                }
                "mockStart" -> {
                    val ok = mock.start()
                    result.success(
                        mapOf(
                            "ok" to ok,
                            "error" to mock.lastError,
                            "warning" to mock.lastWarning,
                            "providers" to mock.installed.toList(),
                        ),
                    )
                }
                "mockSetRoute" -> {
                    val a = call.arguments as? Map<*, *>
                    val pts = (a?.get("points") as? List<*>)?.filterIsInstance<Map<*, *>>() ?: emptyList()
                    if (pts.size < 2) {
                        mock.clearRoute()
                    } else {
                        mock.setRoute(
                            rawPoints = pts,
                            closed = a?.get("closed") == true,
                            pingPong = a?.get("pingPong") == true,
                            traveled = (a?.get("traveled") as? Number)?.toDouble() ?: 0.0,
                            reversing = a?.get("reversing") == true,
                            laps = (a?.get("laps") as? Number)?.toInt() ?: 0,
                        )
                    }
                    result.success(true)
                }
                "mockRouteProgress" -> result.success(mock.consumeRouteProgress())
                "mockPush" -> {
                    val manager = getSystemService(LOCATION_SERVICE) as android.location.LocationManager
                    val enabled = if (Build.VERSION.SDK_INT >= 28) manager.isLocationEnabled else manager.isProviderEnabled("gps")
                    if (!enabled) {
                        mock.stop()
                        result.success(mapOf("ok" to false, "error" to "系统定位已关闭，模拟已停止"))
                        return
                    }
                    val a = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                    val ok = mock.push(
                        (a["lat"] as Number).toDouble(),
                        (a["lng"] as Number).toDouble(),
                        (a["altitude"] as Number?)?.toDouble() ?: 0.0,
                        (a["horizontalAccuracy"] as Number?)?.toDouble() ?: 5.0,
                        (a["speed"] as Number?)?.toDouble() ?: 0.0,
                        (a["course"] as Number?)?.toDouble() ?: 0.0,
                        (a["verticalAccuracy"] as Number?)?.toDouble() ?: 3.0,
                        traveled = (a["traveled"] as? Number)?.toDouble(),
                        reversing = a["reversing"] as? Boolean,
                        laps = (a["laps"] as? Number)?.toInt(),
                        prime = a["prime"] == true,
                    )
                    result.success(
                        mapOf(
                            "ok" to ok,
                            "error" to mock.lastError,
                            "readback" to mock.lastReadback,
                            "delivered" to mock.lastDelivered,
                            "altitude" to mock.lastReadbackAltitude,
                            "speed" to mock.lastReadbackSpeed,
                            "hasSpeed" to mock.lastReadbackHasSpeed,
                        ),
                    )
                }
                "mockStop" -> {
                    mock.stop()
                    result.success(true)
                }
                "startKeepAlive" -> {
                    if (Build.VERSION.SDK_INT >= 26) {
                        startForegroundService(Intent(this, LocationKeepAliveService::class.java))
                    } else {
                        startService(Intent(this, LocationKeepAliveService::class.java))
                    }
                    result.success(true)
                }
                "stopKeepAlive" -> {
                    stopService(Intent(this, LocationKeepAliveService::class.java))
                    result.success(true)
                }
                "toast" -> {
                    Toast.makeText(this, call.arguments as? String ?: "", Toast.LENGTH_SHORT).show()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("NATIVE_ERROR", e.message, e.toString())
        }
    }

    @Deprecated("Android document provider result")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 41201 && requestCode != 41202) return
        val result = documentResult ?: return
        val content = documentContent
        documentResult = null
        documentContent = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        Thread {
            try {
                if (requestCode == 41201) {
                    val bytes = contentResolver.openInputStream(uri)?.use { input ->
                        val out = java.io.ByteArrayOutputStream()
                        val buffer = ByteArray(8192)
                        while (true) {
                            val count = input.read(buffer)
                            if (count < 0) break
                            out.write(buffer, 0, count)
                            require(out.size() <= 2 * 1024 * 1024) { "GPX 文件不得超过 2 MB" }
                        }
                        out.toByteArray()
                    } ?: error("无法读取所选文件")
                    runOnUiThread { result.success(String(bytes, Charsets.UTF_8)) }
                } else {
                    contentResolver.openOutputStream(uri, "wt")?.use {
                        it.write((content ?: "").toByteArray(Charsets.UTF_8))
                    } ?: error("无法写入所选位置")
                    runOnUiThread { result.success(true) }
                }
            } catch (e: Exception) {
                runOnUiThread { result.error("DOCUMENT", e.message, null) }
            }
        }.start()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        channel?.invokeMethod(
            "onPermissionResult",
            mapOf("requestCode" to requestCode, "granted" to (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)),
        )
    }

    override fun onResume() {
        super.onResume()
        OverlayControlService.setAppForeground(this, true)
        if ((Build.VERSION.SDK_INT < 23 || Settings.canDrawOverlays(this)) &&
            (pendingOverlayPermission || OverlayControlService.enabled(this)) &&
            !OverlayControlService.serviceRunning
        ) {
            OverlayControlService.show(this)
        }
        pendingOverlayPermission = false
        maps.forEach { it.resume() }
        if (::mock.isInitialized && !mock.active) mock.clearStaleProviders()
        channel?.invokeMethod("onResume", null)
    }

    override fun onPause() {
        maps.forEach { it.pause() }
        OverlayControlService.setAppForeground(this, false)
        super.onPause()
    }

    override fun onDestroy() {
        OverlayControlService.setAppForeground(this, false)
        realLookup.cancel()
        maps.toList().forEach { it.dispose() }
        runCatching { unregisterReceiver(runControls) }
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    private fun searchPlaces(args: Map<*, *>, result: MethodChannel.Result) {
        amapAccess.initialize()
        val query = (args["query"] as? String ?: "").trim()
        require(query.isNotEmpty() && query.length <= 120) { "请输入有效地点名称" }
        val q = PoiSearchV2.Query(query, "").apply {
            pageSize = 10
            pageNum = 0
            val lat = (args["lat"] as? Number)?.toDouble()
            val lng = (args["lng"] as? Number)?.toDouble()
            if (lat != null && lng != null) location = LatLonPoint(lat, lng)
        }
        val poi = PoiSearchV2(this, q)
        val geo = GeocodeSearch(this)
        Thread {
            try {
                val found = arrayListOf<Map<String, Any>>()
                poi.searchPOI()?.pois?.forEach { item ->
                    item.latLonPoint?.let { p ->
                        found.add(
                            mapOf(
                                "name" to item.title,
                                "address" to listOfNotNull(item.cityName, item.snippet).joinToString(" "),
                                "lat" to p.latitude,
                                "lng" to p.longitude,
                            ),
                        )
                    }
                }
                if (found.isEmpty()) {
                    geo.getFromLocationName(GeocodeQuery(query, ""))?.take(10)?.forEach { item ->
                        item.latLonPoint?.let { p ->
                            found.add(
                                mapOf(
                                    "name" to (item.formatAddress ?: query),
                                    "address" to "",
                                    "lat" to p.latitude,
                                    "lng" to p.longitude,
                                ),
                            )
                        }
                    }
                }
                runOnUiThread { result.success(found) }
            } catch (e: Exception) {
                val code = (e as? AMapException)?.errorCode ?: 0
                val message = when (code) {
                    1001, 1008 -> "高德 Key 与当前包名／签名不匹配，请检查地图设置"
                    1002, 1013 -> "高德 Key 无效，请检查地图设置"
                    1004, 1005, 1010 -> "高德服务调用已达配额，请稍后重试"
                    else -> "高德搜索失败，请检查网络或使用坐标输入（$code）"
                }
                runOnUiThread { result.error("AMAP_SEARCH", message, null) }
            }
        }.start()
    }
}
