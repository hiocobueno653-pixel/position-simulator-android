package com.wayspace

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.ComponentName
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.Uri
import android.nfc.NdefMessage
import android.nfc.NfcAdapter
import android.nfc.NfcManager
import android.nfc.Tag
import android.nfc.TagLostException
import android.nfc.cardemulation.CardEmulation
import android.nfc.tech.IsoDep
import android.nfc.tech.Ndef
import android.nfc.tech.NdefFormatable
import android.os.Build
import android.os.Bundle
import android.os.Parcelable
import android.os.PowerManager
import android.provider.Settings
import android.widget.Toast
import com.amap.api.services.core.AMapException
import com.amap.api.services.core.LatLonPoint
import com.amap.api.services.geocoder.GeocodeQuery
import com.amap.api.services.geocoder.GeocodeSearch
import com.amap.api.services.poisearch.PoiSearchV2
import com.wayspace.maps.AmapAccess
import com.wayspace.maps.AmapPlatformView
import com.wayspace.native.LocationKeepAliveService
import com.wayspace.native.MockLocationEngine
import com.wayspace.native.OverlayControlService
import com.wayspace.native.RealLocationLookup
import com.wayspace.native.StepBridge
import com.wayspace.nfc.CampusHceService
import com.wayspace.nfc.HceBackend
import com.wayspace.nfc.HceController
import com.wayspace.nfc.HceSnapshot
import com.wayspace.nfc.HceStore
import com.wayspace.nfc.Type4Reader
import com.wayspace.nfc.Type4Tag
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.util.concurrent.Executors

/**
 * Flutter 版唯一 Activity：Flutter 负责 UI + Dart 引擎；这里提供 Android 专属桥
 * （TestProvider 定位、后台保活服务、高德地图平台视图及悬浮控制）。
 */
class MainActivity : FlutterActivity(), NfcAdapter.ReaderCallback {
    private val channelName = "com.wayspace/native"
    private var channel: MethodChannel? = null
    private lateinit var mock: MockLocationEngine
    private val maps = linkedSetOf<AmapPlatformView>()
    private val amapAccess by lazy { AmapAccess(this) }
    private var documentResult: MethodChannel.Result? = null
    private var documentContent: String? = null
    private var keepAliveResult: MethodChannel.Result? = null
    private var locationPermissionResult: MethodChannel.Result? = null
    private val keepAliveHandler = android.os.Handler(android.os.Looper.getMainLooper())
    private val keepAliveTimeout = Runnable {
        val pending = keepAliveResult
        keepAliveResult = null
        LocationKeepAliveService.clearStartCallback()
        pending?.error("NATIVE_ERROR", "启动后台定位服务超时，请重试", null)
    }
    private val realLookup by lazy { RealLocationLookup(this) }
    private var pendingOverlayPermission = false
    @Volatile private var activityResumed = false
    private val healthExecutor = Executors.newSingleThreadExecutor()
    // 授权状态查询与写入分开串行：健康写入挂起等待时，状态刷新不会被阻塞在队列后面。
    private val healthStateExecutor = Executors.newSingleThreadExecutor()
    // 高德隐私授权/Key 落盘（commit）在独立后台线程执行，避免阻塞主线程。
    private val amapExecutor = Executors.newSingleThreadExecutor()
    private var nfcAdapter: NfcAdapter? = null
    @Volatile private var nfcReaderOn = false
    @Volatile private var nfcReaderCompat = false
    @Volatile private var nfcReaderGeneration = 0
    @Volatile private var pendingWrite: ByteArray? = null
    @Volatile private var hcePreferredRegistered = false

    /** HCE 状态机：磁盘内容/开关与首选卡模拟服务注册作为一个整体提交或回滚。 */
    private val hceController by lazy {
        HceController(object : HceBackend {
            override fun snapshot(): HceSnapshot = HceStore.snapshot(this@MainActivity)
            override fun activate(bytes: ByteArray, cardId: String): Boolean =
                HceStore.activate(this@MainActivity, bytes, cardId)
            override fun deactivate(): Boolean = HceStore.deactivate(this@MainActivity)
            override fun registerPreferred(): Boolean = setNfcPreferred()
            override fun unregisterPreferred() = unsetNfcPreferred()
            override val preferredRegistered: Boolean get() = hcePreferredRegistered
        })
    }

    private val runControls = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            channel?.invokeMethod(
                when (intent.action) {
                    LocationKeepAliveService.STOP -> "stopSimulation"
                    OverlayControlService.CHANGED -> "overlayChanged"
                    OverlayControlService.START -> "startSimulation"
                    OverlayControlService.SPEED_DOWN -> "speedDown"
                    OverlayControlService.SPEED_UP -> "speedUp"
                    else -> "togglePause"
                },
                null,
            )
        }
    }

    /** 应用保持前台时系统 NFC 开关变化：立即恢复读卡模式或 HCE 首选服务，并通知 Flutter 刷新状态。 */
    private val nfcStateReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action != NfcAdapter.ACTION_ADAPTER_STATE_CHANGED) return
            when (intent.getIntExtra(NfcAdapter.EXTRA_ADAPTER_STATE, NfcAdapter.STATE_OFF)) {
                NfcAdapter.STATE_ON -> {
                    if (nfcReaderOn) {
                        configureNfcReader()
                    } else if (HceStore.enabled(this@MainActivity)) {
                        setNfcPreferred()
                    }
                }
                NfcAdapter.STATE_TURNING_OFF, NfcAdapter.STATE_OFF -> {
                    hcePreferredRegistered = false
                }
            }
            channel?.invokeMethod("nfcAdapterChanged", null)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        mock = MockLocationEngine.get(applicationContext)
        mock.clearStaleProviders()
        nfcAdapter = (getSystemService(Context.NFC_SERVICE) as? NfcManager)?.defaultAdapter
        val filter = IntentFilter().apply {
            addAction(LocationKeepAliveService.STOP)
            addAction(LocationKeepAliveService.TOGGLE)
            addAction(OverlayControlService.CHANGED)
            addAction(OverlayControlService.START)
            addAction(OverlayControlService.SPEED_DOWN)
            addAction(OverlayControlService.SPEED_UP)
        }
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(runControls, filter, Context.RECEIVER_NOT_EXPORTED)
            // NFC 适配器状态由系统发送的保护广播，需要 RECEIVER_EXPORTED 才能稳定接收。
            registerReceiver(
                nfcStateReceiver,
                IntentFilter(NfcAdapter.ACTION_ADAPTER_STATE_CHANGED),
                Context.RECEIVER_EXPORTED,
            )
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(runControls, filter)
            @Suppress("DEPRECATION")
            registerReceiver(
                nfcStateReceiver,
                IntentFilter(NfcAdapter.ACTION_ADAPTER_STATE_CHANGED),
            )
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
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        val notificationsAllowed = nm.areNotificationsEnabled() && (
            Build.VERSION.SDK_INT < 33 ||
                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
            )
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        val batteryIgnored = runCatching { pm.isIgnoringBatteryOptimizations(packageName) }.getOrDefault(false)
        val nfcEnabled = nfcAdapter?.isEnabled == true
        val hceSnapshot = HceStore.snapshot(this)
        // 系统可能在不清空前台 Activity 的情况下清除首选卡模拟服务（如 NFC 关闭再开启）：
        // 状态查询时若仍在前台且具备条件，顺手恢复一次首选服务，保证返回值是真实且已修复的状态。
        if (activityResumed && nfcEnabled && hceSnapshot.enabled && !nfcReaderOn && !hcePreferredRegistered) {
            setNfcPreferred()
        }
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
            "notificationsAllowed" to notificationsAllowed,
            "batteryOptimizationIgnored" to batteryIgnored,
            "overlayAllowed" to (Build.VERSION.SDK_INT < 23 || Settings.canDrawOverlays(this)),
            "overlayVisible" to OverlayControlService.enabled(this),
            "overlayServiceRunning" to OverlayControlService.serviceRunning,
            "hasNfc" to (nfcAdapter != null),
            "nfcEnabled" to nfcEnabled,
            "hceSupported" to packageManager.hasSystemFeature(PackageManager.FEATURE_NFC_HOST_CARD_EMULATION),
            "hceActive" to hceSnapshot.enabled,
            "hceCardId" to if (hceSnapshot.enabled) hceSnapshot.cardId else "",
            "hcePreferred" to (nfcEnabled && hceSnapshot.enabled && hcePreferredRegistered),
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
                            (arg["speedKmh"] as? Number)?.let { OverlayControlService.speedKmh = it.toFloat() }
                        }
                        else -> {
                            OverlayControlService.paused = arg == true
                            if (arg != true) OverlayControlService.waitingRoute = false
                        }
                    }
                    result.success(true)
                }
                "toggleOverlay" -> {
                    if (OverlayControlService.enabled(this) || OverlayControlService.serviceRunning) {
                        // 立即落盘关闭状态，避免 stopService 异步销毁期间状态查询仍读到“已开启”。
                        OverlayControlService.setEnabled(this, false)
                        stopService(Intent(this, OverlayControlService::class.java))
                        result.success(false)
                    } else if (Build.VERSION.SDK_INT < 23 || Settings.canDrawOverlays(this)) {
                        OverlayControlService.setEnabled(this, true)
                        OverlayControlService.show(this)
                        result.success(true)
                    } else {
                        pendingOverlayPermission = true
                        if (!startSettings(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))) {
                            pendingOverlayPermission = false
                            result.error("NATIVE_ERROR", "无法打开悬浮窗权限设置，请手动前往系统设置", null)
                            return
                        }
                        result.success(false)
                    }
                }
                "openGpxDocument" -> {
                    check(documentResult == null) { "请先完成当前文件操作" }
                    documentResult = result
                    try {
                        startActivityForResult(
                            Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*").addCategory(Intent.CATEGORY_OPENABLE),
                            41201,
                        )
                    } catch (e: Exception) {
                        documentResult = null
                        throw e
                    }
                }
                "saveDocument" -> {
                    check(documentResult == null) { "请先完成当前文件操作" }
                    val a = call.arguments as Map<*, *>
                    documentContent = a["content"] as String
                    documentResult = result
                    try {
                        startActivityForResult(
                            Intent(Intent.ACTION_CREATE_DOCUMENT)
                                .setType(a["mime"] as? String ?: "text/plain")
                                .addCategory(Intent.CATEGORY_OPENABLE)
                                .putExtra(Intent.EXTRA_TITLE, a["name"] as? String ?: "WaySpace.txt"),
                            41202,
                        )
                    } catch (e: Exception) {
                        documentResult = null
                        documentContent = null
                        throw e
                    }
                }
                "amapConfig" -> result.success(amapAccess.config())
                "amapSetConsent" -> {
                    val agreed = call.arguments == true
                    // SharedPreferences.commit() 是同步落盘 IO，放到后台线程执行，完成后再回传真实结果。
                    amapExecutor.execute {
                        val ok = runCatching { amapAccess.setConsent(agreed) }.getOrDefault(false)
                        runOnUiThread {
                            if (isFinishing || isDestroyed) {
                                result.error("NATIVE_ERROR", "页面已关闭，请重试", null)
                            } else if (ok) {
                                result.success(amapAccess.config())
                            } else {
                                result.error(
                                    "NATIVE_ERROR",
                                    if (agreed) "同意隐私说明失败，请重试" else "撤回隐私同意失败，请重试",
                                    null,
                                )
                            }
                        }
                    }
                }
                "amapSetKey" -> {
                    val key = (call.arguments as? String ?: "").trim()
                    amapExecutor.execute {
                        val outcome = runCatching { amapAccess.setKey(key) }
                        runOnUiThread {
                            if (isFinishing || isDestroyed) {
                                result.error("NATIVE_ERROR", "页面已关闭，请重试", null)
                            } else if (outcome.getOrNull() == true) {
                                result.success(amapAccess.config())
                            } else {
                                val message = outcome.exceptionOrNull()?.message
                                    ?.trim()
                                    ?.takeIf { it.isNotEmpty() }
                                    ?: "高德 Key 保存失败，请重试"
                                result.error("NATIVE_ERROR", message, null)
                            }
                        }
                    }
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
                    if (startSettings(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS))) result.success(true)
                    else result.error("NATIVE_ERROR", "无法打开系统设置，请手动前往系统设置", null)
                }
                "openLocationSettings" -> {
                    if (startSettings(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))) result.success(true)
                    else result.error("NATIVE_ERROR", "无法打开定位设置，请手动前往系统设置", null)
                }
                "openNfcSettings" -> {
                    if (startSettings(Intent(Settings.ACTION_NFC_SETTINGS))) result.success(true)
                    else result.error("NATIVE_ERROR", "无法打开 NFC 设置，请手动前往系统设置", null)
                }
                "openOverlaySettings" -> {
                    pendingOverlayPermission = true
                    val ok = Build.VERSION.SDK_INT < 23 ||
                        startSettings(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
                    if (ok) result.success(true)
                    else result.error("NATIVE_ERROR", "无法打开悬浮窗权限设置，请手动前往系统设置", null)
                }
                "openAppDetails" -> {
                    if (startSettings(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))) result.success(true)
                    else result.error("NATIVE_ERROR", "无法打开应用详情，请手动前往系统设置", null)
                }
                "openBatteryOptimizationSettings" -> {
                    val opened = try {
                        startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                        true
                    } catch (_: Exception) {
                        startSettings(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                    }
                    if (opened) result.success(true)
                    else result.error("NATIVE_ERROR", "无法打开电池优化设置，请手动前往系统设置", null)
                }
                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                    ) {
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1002)
                        result.success(true)
                    } else {
                        val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                        val opened = try {
                            startActivity(intent)
                            true
                        } catch (_: Exception) {
                            startSettings(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                        }
                        if (opened) result.success(true)
                        else result.error("NATIVE_ERROR", "无法打开通知设置，请手动前往系统设置", null)
                    }
                }
                "requestLocationPermission" -> {
                    if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED) {
                        result.success(mapOf("granted" to true, "permanentlyDenied" to false))
                    } else if (locationPermissionResult != null) {
                        result.error("NATIVE_ERROR", "正在请求定位权限，请稍候", null)
                    } else {
                        // 等用户在系统授权框做出选择后再返回真实结果（授予/拒绝/永久拒绝）。
                        locationPermissionResult = result
                        requestPermissions(
                            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION),
                            1001,
                        )
                    }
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
                            expectedLength = (a?.get("length") as? Number)?.toDouble() ?: 0.0,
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
                            // 后台服务推进的进度快照：Dart 据此同步引擎，避免轨迹回跳或里程丢失。
                            "advanced" to mock.lastPushAdvanced,
                            "traveled" to mock.lastPushTraveled,
                            "reversing" to mock.lastPushReversing,
                            "laps" to mock.lastPushLaps,
                        ),
                    )
                }
                "mockStop" -> {
                    mock.stop()
                    result.success(true)
                }
                "startKeepAlive" -> {
                    if (LocationKeepAliveService.running) {
                        result.success(mapOf("ok" to true))
                        return
                    }
                    if (keepAliveResult != null) {
                        result.error("NATIVE_ERROR", "正在启动后台定位服务，请稍候", null)
                        return
                    }
                    keepAliveResult = result
                    LocationKeepAliveService.awaitStart { ok, error ->
                        runOnUiThread {
                            val pending = keepAliveResult
                            keepAliveResult = null
                            keepAliveHandler.removeCallbacks(keepAliveTimeout)
                            if (pending != null) {
                                if (ok) pending.success(mapOf("ok" to true))
                                else pending.error("NATIVE_ERROR", error ?: "无法启动后台定位服务", null)
                            }
                        }
                    }
                    keepAliveHandler.postDelayed(keepAliveTimeout, 4500)
                    try {
                        if (Build.VERSION.SDK_INT >= 26) {
                            startForegroundService(Intent(this, LocationKeepAliveService::class.java))
                        } else {
                            startService(Intent(this, LocationKeepAliveService::class.java))
                        }
                    } catch (e: Exception) {
                        keepAliveHandler.removeCallbacks(keepAliveTimeout)
                        keepAliveResult = null
                        LocationKeepAliveService.clearStartCallback()
                        val restricted = e is IllegalStateException ||
                            e.javaClass.simpleName.contains("ForegroundServiceStartNotAllowed")
                        result.error(
                            "NATIVE_ERROR",
                            if (restricted) "系统限制在后台启动定位服务，请回到应用内再试"
                            else "无法启动后台定位服务：${e.message ?: e.javaClass.simpleName}",
                            null,
                        )
                    }
                }
                "stopKeepAlive" -> {
                    stopService(Intent(this, LocationKeepAliveService::class.java))
                    result.success(true)
                }
                "nfcStartReader" -> {
                    val a = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                    pendingWrite = null
                    nfcReaderCompat = a["compat"] == true
                    val nfc = nfcAdapter
                    if (nfc == null || !nfc.isEnabled) {
                        result.success(false)
                        return
                    }
                    nfcReaderOn = true
                    nfcReaderGeneration++
                    configureNfcReader()
                    result.success(true)
                }
                "nfcStopReader" -> {
                    pendingWrite = null
                    nfcReaderGeneration++
                    nfcAdapter?.disableReaderMode(this)
                    nfcReaderOn = false
                    if (HceStore.enabled(this)) setNfcPreferred()
                    result.success(true)
                }
                "nfcPrepareWrite" -> {
                    val raw = call.arguments as? List<*> ?: emptyList<Any>()
                    val bytes = raw.map { (it as Number).toInt().toByte() }.toByteArray()
                    require(bytes.isNotEmpty() && bytes.size <= 4096) { "NFC 写入内容必须在 1～4096 字节之间" }
                    NdefMessage(bytes)
                    val nfc = nfcAdapter
                    if (nfc == null) {
                        result.success(mapOf("ok" to false, "error" to "此设备没有 NFC 硬件"))
                        return
                    }
                    if (!nfc.isEnabled) {
                        result.success(mapOf("ok" to false, "error" to "请先在系统设置中开启 NFC"))
                        return
                    }
                    pendingWrite = bytes
                    nfcReaderCompat = false
                    nfcReaderOn = true
                    nfcReaderGeneration++
                    configureNfcReader()
                    result.success(mapOf("ok" to true))
                }
                "nfcCancelWrite" -> {
                    pendingWrite = null
                    nfcReaderGeneration++
                    nfcAdapter?.disableReaderMode(this)
                    nfcReaderOn = false
                    if (HceStore.enabled(this)) setNfcPreferred()
                    result.success(true)
                }
                "nfcSetHce" -> {
                    pendingWrite = null
                    val a = call.arguments as? Map<*, *>
                    val raw = a?.get("bytes") as? List<*>
                    if (raw == null) {
                        result.success(hceController.disable())
                    } else {
                        val nfc = nfcAdapter
                        if (nfc == null) {
                            result.success(hceController.failed("此设备没有 NFC"))
                            return
                        }
                        if (!nfc.isEnabled) {
                            result.success(hceController.failed("请先开启系统 NFC"))
                            return
                        }
                        if (!packageManager.hasSystemFeature(PackageManager.FEATURE_NFC_HOST_CARD_EMULATION)) {
                            result.success(hceController.failed("此设备不支持 NFC 卡模拟（HCE）"))
                            return
                        }
                        val bytes = raw.map { (it as Number).toInt().toByte() }.toByteArray()
                        val valid = runCatching { NdefMessage(bytes) }.isSuccess
                        if (!valid) {
                            result.success(hceController.failed("卡片内容不是有效的 NDEF 消息"))
                            return
                        }
                        val cardId = (a["cardId"] as? String)?.trim().orEmpty()
                        nfc.disableReaderMode(this)
                        nfcReaderGeneration++
                        nfcReaderOn = false
                        result.success(hceController.enable(bytes, cardId))
                    }
                }
                "nfcRunActions" -> result.success(nfcRunActions(call.arguments))
                "stepBridgeUpdate" -> {
                    val a = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                    StepBridge.update(
                        this,
                        steps = (a["steps"] as? Number)?.toLong() ?: 0L,
                        cadence = (a["cadence"] as? Number)?.toDouble() ?: 0.0,
                        distance = (a["distance"] as? Number)?.toDouble() ?: 0.0,
                        running = a["running"] == true,
                        walking = a["walking"] == true,
                    )
                    result.success(true)
                }
                "healthRequestPermission" -> {
                    result.success(HealthStepWriter.requestPermission(this))
                }
                "healthState" -> healthStateExecutor.execute {
                    val st = try { HealthStepWriter.sdkStatus(applicationContext) } catch (_: Throwable) { 1 }
                    val granted = try { HealthStepWriter.hasPermission(applicationContext) } catch (_: Throwable) { false }
                    runOnUiThread {
                        if (!isFinishing && !isDestroyed) {
                            result.success(mapOf("status" to st, "granted" to granted))
                        }
                    }
                }
                "healthWriteSteps" -> {
                    val a = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                    val steps = (a["steps"] as? Number)?.toLong() ?: 0L
                    val startMs = (a["startMs"] as? Number)?.toLong() ?: 0L
                    val endMs = (a["endMs"] as? Number)?.toLong() ?: 0L
                    val cadence = (a["cadence"] as? Number)?.toDouble() ?: 0.0
                    val clientRecordId = a["clientRecordId"] as? String
                    // Health Connect insertRecords 是挂起 IPC，必须在单线程后台队列顺序执行，不能阻塞主线程。
                    healthExecutor.execute {
                        val res = HealthStepWriter.writeSteps(
                            applicationContext,
                            steps,
                            startMs,
                            endMs,
                            cadence,
                            clientRecordId,
                        )
                        runOnUiThread {
                            if (!isFinishing && !isDestroyed) {
                                result.success(res)
                            }
                        }
                    }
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
        if (requestCode == HealthStepWriter.REQUEST_CODE) {
            // 真实查询授权结果，在后台队列执行避免阻塞主线程，也不无条件上报“已授权”。
            healthStateExecutor.execute {
                val granted = HealthStepWriter.hasPermission(applicationContext)
                runOnUiThread {
                    if (!isFinishing && !isDestroyed) {
                        channel?.invokeMethod(
                            "onPermissionResult",
                            mapOf("requestCode" to requestCode, "granted" to granted),
                        )
                    }
                }
            }
            return
        }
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
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        if (requestCode == 1001) {
            val permanentlyDenied = !granted &&
                !shouldShowRequestPermissionRationale(Manifest.permission.ACCESS_FINE_LOCATION)
            locationPermissionResult?.let { pending ->
                locationPermissionResult = null
                pending.success(
                    mapOf(
                        "granted" to granted,
                        "permanentlyDenied" to permanentlyDenied,
                    ),
                )
            }
        }
        channel?.invokeMethod(
            "onPermissionResult",
            mapOf("requestCode" to requestCode, "granted" to granted),
        )
    }

    override fun onResume() {
        super.onResume()
        activityResumed = true
        CampusHceService.foreground = true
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
        if (nfcReaderOn) configureNfcReader()
        if (HceStore.enabled(this) && !nfcReaderOn) setNfcPreferred() else if (!HceStore.enabled(this)) hcePreferredRegistered = false
        channel?.invokeMethod("onResume", null)
    }

    override fun onPause() {
        maps.forEach { it.pause() }
        activityResumed = false
        CampusHceService.foreground = false
        // 离开前台时结束当前读卡/写入会话，在途的贴卡回调不再回传 Flutter。
        nfcReaderGeneration++
        if (pendingWrite != null) {
            pendingWrite = null
            nfcReaderOn = false
            channel?.invokeMethod(
                "nfcWriteResult",
                mapOf("ok" to false, "message" to "应用已离开前台，写入已取消"),
            )
        }
        nfcAdapter?.disableReaderMode(this)
        unsetNfcPreferred()
        OverlayControlService.setAppForeground(this, false)
        super.onPause()
    }

    override fun onDestroy() {
        activityResumed = false
        CampusHceService.foreground = false
        OverlayControlService.setAppForeground(this, false)
        realLookup.cancel()
        maps.toList().forEach { it.dispose() }
        runCatching { unregisterReceiver(runControls) }
        runCatching { unregisterReceiver(nfcStateReceiver) }
        keepAliveHandler.removeCallbacksAndMessages(null)
        keepAliveResult?.let { pending ->
            keepAliveResult = null
            pending.error("NATIVE_ERROR", "应用已关闭，无法启动后台定位服务", null)
        }
        LocationKeepAliveService.clearStartCallback()
        locationPermissionResult?.let { pending ->
            locationPermissionResult = null
            pending.success(mapOf("granted" to false, "permanentlyDenied" to false))
        }
        documentResult?.let { pending ->
            documentResult = null
            documentContent = null
            pending.success(null)
        }
        healthExecutor.shutdownNow()
        healthStateExecutor.shutdownNow()
        amapExecutor.shutdownNow()
        channel?.setMethodCallHandler(null)
        channel = null
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    private fun setNfcPreferred(): Boolean {
        val nfc = nfcAdapter
        if (nfc == null || !nfc.isEnabled || !packageManager.hasSystemFeature(PackageManager.FEATURE_NFC_HOST_CARD_EMULATION)) {
            hcePreferredRegistered = false
            return false
        }
        val ok = runCatching {
            CardEmulation.getInstance(nfc).setPreferredService(this, ComponentName(this, CampusHceService::class.java))
        }.getOrDefault(false)
        hcePreferredRegistered = ok
        return ok
    }

    private fun unsetNfcPreferred() {
        runCatching { nfcAdapter?.let { CardEmulation.getInstance(it).unsetPreferredService(this) } }
        hcePreferredRegistered = false
    }

    private fun nfcErrorText(e: Exception): String = when (e) {
        is TagLostException -> "标签已离开，请保持贴近后重试"
        is java.io.IOException -> "NFC 通信中断，请保持贴近后重试"
        else -> e.message ?: "NFC 读取失败"
    }

    private fun configureNfcReader() {
        val nfc = nfcAdapter ?: return
        if (!nfc.isEnabled || !nfcReaderOn) return
        unsetNfcPreferred()
        var flags = NfcAdapter.FLAG_READER_NFC_A or NfcAdapter.FLAG_READER_NFC_B or
            NfcAdapter.FLAG_READER_NFC_F or NfcAdapter.FLAG_READER_NFC_V
        if (nfcReaderCompat) flags = NfcAdapter.FLAG_READER_NFC_A or NfcAdapter.FLAG_READER_SKIP_NDEF_CHECK
        nfc.enableReaderMode(
            this,
            this,
            flags,
            Bundle().apply { putInt(NfcAdapter.EXTRA_READER_PRESENCE_CHECK_DELAY, 250) },
        )
    }

    override fun onTagDiscovered(tag: Tag) {
        val generation = nfcReaderGeneration
        val payload = pendingWrite
        if (payload != null) {
            runCatching { nfcAdapter?.ignore(tag, 1500, null, null) }
            writeTag(tag, payload)
            return
        }
        try {
            val bytes = readNdefBytes(tag)
            if (bytes == null) throw IllegalStateException("标签没有可读取的 NDEF 内容")
            runCatching { nfcAdapter?.ignore(tag, 1500, null, null) }
            runOnUiThread {
                // 读取期间用户已取消/停止读卡、切换 HCE 或离开前台：丢弃迟到的标签结果。
                if (generation != nfcReaderGeneration || !nfcReaderOn) return@runOnUiThread
                channel?.invokeMethod(
                    "nfcTag",
                    mapOf(
                        "bytes" to bytes.map { it.toInt() and 0xFF },
                        "uid" to (tag.id?.joinToString(":") { "%02X".format(it) } ?: ""),
                        "tech" to tag.techList.joinToString { it.substringAfterLast('.') },
                    ),
                )
            }
        } catch (e: Exception) {
            runOnUiThread {
                if (generation != nfcReaderGeneration || !nfcReaderOn) return@runOnUiThread
                channel?.invokeMethod("nfcError", nfcErrorText(e))
            }
        }
    }

    /**
     * 读取标签中的 NDEF 原始字节：
     * 优先走系统 NDEF 技术；若系统未识别出 NDEF 技术、读取失败或内容为空（例如另一台手机的 HCE 标签），
     * 再回退到 ISO-DEP + Type 4 APDU 读取，避免“兼容读取”开关关闭时读不到手机模拟卡片。
     */
    private fun readNdefBytes(tag: Tag): ByteArray? {
        if (!nfcReaderCompat) {
            val ndef = Ndef.get(tag)
            if (ndef != null) {
                val fromNdef = runCatching {
                    try {
                        ndef.connect()
                        ndef.ndefMessage?.toByteArray()
                    } finally {
                        runCatching { ndef.close() }
                    }
                }.getOrNull()
                if (fromNdef != null && fromNdef.isNotEmpty()) return fromNdef
            }
        }
        val iso = IsoDep.get(tag) ?: return null
        try {
            iso.connect()
            iso.timeout = 5000
            return Type4Reader.read { iso.transceive(it) }
        } finally {
            runCatching { iso.close() }
        }
    }

    private fun writeTag(tag: Tag, payload: ByteArray) {
        try {
            var verified = false
            val ndef = Ndef.get(tag)
            if (ndef != null) {
                try {
                    ndef.connect()
                    if (!ndef.isWritable) throw IllegalStateException("标签为只读，无法写入")
                    if (ndef.maxSize < payload.size) {
                        throw IllegalStateException("标签容量不足：${ndef.maxSize} 字节 < ${payload.size} 字节")
                    }
                    ndef.writeNdefMessage(NdefMessage(payload))
                    val readback = ndef.ndefMessage?.toByteArray()
                    if (readback == null || !readback.contentEquals(payload)) {
                        throw IllegalStateException("写入后读回内容不一致")
                    }
                    verified = true
                } finally {
                    runCatching { ndef.close() }
                }
            } else {
                val formatable = NdefFormatable.get(tag)
                    ?: throw IllegalStateException("标签不支持 NDEF 写入或格式化")
                try {
                    formatable.connect()
                    formatable.format(NdefMessage(payload))
                } finally {
                    runCatching { formatable.close() }
                }
                val formatted = Ndef.get(tag)
                if (formatted != null) {
                    try {
                        formatted.connect()
                        val readback = formatted.ndefMessage?.toByteArray()
                        if (readback == null || !readback.contentEquals(payload)) {
                            throw IllegalStateException("格式化后读回内容不一致")
                        }
                        verified = true
                    } finally {
                        runCatching { formatted.close() }
                    }
                }
            }
            pendingWrite = null
            nfcReaderGeneration++
            nfcReaderOn = false
            runCatching { nfcAdapter?.disableReaderMode(this) }
            if (HceStore.enabled(this)) setNfcPreferred()
            runOnUiThread {
                channel?.invokeMethod(
                    "nfcWriteResult",
                    mapOf(
                        "ok" to true,
                        "message" to if (verified) "写入成功，已读回核验" else "写入并格式化成功",
                    ),
                )
            }
        } catch (e: Exception) {
            pendingWrite = null
            nfcReaderGeneration++
            nfcReaderOn = false
            runCatching { nfcAdapter?.disableReaderMode(this) }
            if (HceStore.enabled(this)) setNfcPreferred()
            runOnUiThread {
                channel?.invokeMethod(
                    "nfcWriteResult",
                    mapOf("ok" to false, "message" to (e.message ?: "写入失败")),
                )
            }
        }
    }

    private fun isAllowedLaunchUri(uri: Uri): Boolean {
        val scheme = uri.scheme?.lowercase().orEmpty()
        if (scheme.isEmpty()) return false
        if (scheme in setOf("file", "content", "javascript", "data", "blob", "about", "android.resource")) return false
        if (scheme == "http" || scheme == "https") return !uri.host.isNullOrBlank()
        if (scheme == "intent") return uri.toString().lowercase().endsWith(";end")
        return Regex("^[a-z][a-z0-9+.-]*$").matches(scheme)
    }

    /** 打开系统设置页；部分 ROM 缺少具体入口时退回系统设置首页，避免向界面抛出原始异常。 */
    private fun startSettings(intent: Intent): Boolean = try {
        startActivity(intent)
        true
    } catch (_: Exception) {
        try {
            startActivity(Intent(Settings.ACTION_SETTINGS))
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun startSafely(intent: Intent): Exception? = try {
        startActivity(intent)
        null
    } catch (e: Exception) {
        e
    }

    private fun launchUriAction(uri: Uri, packageHint: String): Map<String, Any?> {
        val scheme = uri.scheme?.lowercase().orEmpty()
        val errors = ArrayList<String>()
        if (scheme == "intent") {
            val parsed = try {
                Intent.parseUri(uri.toString(), Intent.URI_INTENT_SCHEME)
            } catch (e: Exception) {
                return mapOf("ok" to 0, "notes" to listOf("Android Intent 链接格式无效：${e.message ?: e.javaClass.simpleName}"))
            }
            parsed.flags = 0
            parsed.selector = null
            parsed.clipData = null
            if (parsed.`package`.isNullOrEmpty() && parsed.component == null && packageHint.isNotEmpty()) {
                parsed.setPackage(packageHint)
            }
            val err = startSafely(parsed)
            if (err == null) {
                return mapOf(
                    "ok" to 1,
                    "exact" to true,
                    "launchedBy" to "intent-uri",
                    "package" to (parsed.`package` ?: packageHint),
                    "note" to "已打开应用内指定页面",
                )
            }
            errors.add("Intent 页面跳转失败：${err.javaClass.simpleName} ${err.message.orEmpty()}".trim())
            val fallbackUrl = parsed.getStringExtra("browser_fallback_url")?.trim().orEmpty()
            if (fallbackUrl.isNotEmpty()) {
                val fallbackUri = Uri.parse(fallbackUrl)
                if (isAllowedLaunchUri(fallbackUri)) {
                    val fallbackIntent = Intent(Intent.ACTION_VIEW, fallbackUri)
                        .addCategory(Intent.CATEGORY_BROWSABLE)
                    val fallbackErr = startSafely(fallbackIntent)
                    if (fallbackErr == null) {
                        return mapOf(
                            "ok" to 1,
                            "exact" to false,
                            "launchedBy" to "web",
                            "note" to "目标应用未安装或不支持该页面，已打开网页兜底链接",
                        )
                    }
                    errors.add("Intent 网页兜底失败：${fallbackErr.javaClass.simpleName}")
                }
            }
        }

        // 先直接尝试限定包名的 ACTION_VIEW，不依赖 queryIntentActivities：
        // Android 11+ 包可见性受限时 query 可能为空，但 startActivity 仍可直达对应页面。
        if (packageHint.isNotEmpty()) {
            for (category in listOf(Intent.CATEGORY_BROWSABLE, null)) {
                val intent = Intent(Intent.ACTION_VIEW, uri).setPackage(packageHint)
                if (category != null) intent.addCategory(category)
                val err = startSafely(intent)
                if (err == null) {
                    return mapOf(
                        "ok" to 1,
                        "exact" to true,
                        "launchedBy" to "deeplink",
                        "package" to packageHint,
                        "note" to "已打开目标应用内页面",
                    )
                }
                errors.add("${category ?: "默认"}页面入口不可用：${err.javaClass.simpleName}")
            }
        }

        // 未提供包名或目标应用不接受该 Scheme 时，尝试由系统选择能处理此 URI 的应用/浏览器。
        for (category in listOf(Intent.CATEGORY_BROWSABLE, null)) {
            val intent = Intent(Intent.ACTION_VIEW, uri)
            if (category != null) intent.addCategory(category)
            val err = startSafely(intent)
            if (err == null) {
                val isWeb = scheme == "http" || scheme == "https"
                return mapOf(
                    "ok" to 1,
                    "exact" to (!isWeb || packageHint.isEmpty()),
                    "launchedBy" to if (isWeb) "web" else "scheme",
                    "note" to when {
                        !isWeb -> "已打开链接对应的应用页面"
                        packageHint.isNotEmpty() -> "目标应用不支持该页面直达，已改用系统链接打开"
                        else -> "已打开链接页面"
                    },
                )
            }
            errors.add("${category ?: "默认"}通用链接不可用：${err.javaClass.simpleName}")
        }
        return mapOf("ok" to 0, "notes" to errors)
    }

    private fun launchPackageAction(packageName: String): Map<String, Any?> {
        val launch = packageManager.getLaunchIntentForPackage(packageName)
            ?: Intent(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER)
                .setPackage(packageName)
        val err = startSafely(launch)
        return if (err == null) {
            mapOf(
                "ok" to 1,
                "exact" to false,
                "launchedBy" to "package",
                "package" to packageName,
                "note" to "未匹配到具体页面，已启动应用 $packageName",
            )
        } else {
            mapOf("ok" to 0, "notes" to listOf("未安装或无法启动应用：$packageName"))
        }
    }

    /**
     * 以系统 NFC 服务派发标签的方式启动 ACTION_NDEF_DISCOVERED：携带 URI 记录、同卡 AAR 包名与原始 NDEF 消息。
     * 支付宝“碰一下”等标签只有走这个入口才会进入对应页面；直接打开标签 scheme 参数里的应用内链接，
     * 通常只会命中一个立即退出的中转 Activity（startActivity 不报错但界面毫无反应）。
     */
    private fun launchNdefAction(uri: Uri, packageHint: String, rawBytes: Any?): Map<String, Any?> {
        val errors = ArrayList<String>()
        val ndef = (rawBytes as? List<*>)
            ?.mapNotNull { (it as? Number)?.toInt()?.toByte() }
            ?.toByteArray()
            ?.takeIf { it.isNotEmpty() }
        val attempts = if (packageHint.isNotEmpty()) listOf(packageHint, "") else listOf("")
        for (pkg in attempts) {
            val intent = Intent(NfcAdapter.ACTION_NDEF_DISCOVERED, uri)
            if (pkg.isNotEmpty()) intent.setPackage(pkg)
            if (ndef != null) {
                runCatching {
                    intent.putExtra(NfcAdapter.EXTRA_NDEF_MESSAGES, arrayOf<Parcelable>(NdefMessage(ndef)))
                }
            }
            val err = startSafely(intent)
            if (err == null) {
                return mapOf(
                    "ok" to 1,
                    "exact" to true,
                    "launchedBy" to "ndef",
                    "package" to pkg,
                    "note" to if (pkg.isNotEmpty()) "已按系统 NFC 标签方式打开目标应用页面" else "已按系统 NFC 标签方式打开对应应用页面",
                )
            }
            errors.add("NDEF 标签直达不可用${if (pkg.isNotEmpty()) "（$pkg）" else ""}：${err.javaClass.simpleName}")
        }
        return mapOf("ok" to 0, "notes" to errors)
    }

    /** 运行已保存 NFC 卡片的自动动作：系统 NFC 直达 → 页面直达 → 应用首页只作最后兜底。 */
    private fun nfcRunActions(arg: Any?): Map<String, Any?> {
        val map = arg as? Map<*, *>
        val list: List<*> = when {
            arg is List<*> -> arg
            map != null -> map["actions"] as? List<*> ?: emptyList<Any>()
            else -> emptyList<Any>()
        }
        val rawBytes = map?.get("bytes")
        val errors = ArrayList<String>()
        for (item in list) {
            val m = item as? Map<*, *> ?: continue
            val type = m["type"] as? String ?: continue
            val value = (m["value"] as? String)?.trim() ?: continue
            val pkgHint = (m["package"] as? String)?.trim().orEmpty()
            try {
                when (type) {
                    "ndef" -> {
                        val uri = Uri.parse(value)
                        if (!isAllowedLaunchUri(uri)) {
                            errors.add("不支持的链接类型：$value")
                            continue
                        }
                        val outcome = launchNdefAction(uri, pkgHint, rawBytes)
                        if (outcome["ok"] == 1) return outcome
                        errors.addAll((outcome["notes"] as? List<*>)?.mapNotNull { it?.toString() } ?: emptyList())
                    }
                    "uri" -> {
                        val uri = Uri.parse(value)
                        if (!isAllowedLaunchUri(uri)) {
                            errors.add("不支持的链接类型：$value")
                            continue
                        }
                        val outcome = launchUriAction(uri, pkgHint)
                        if (outcome["ok"] == 1) return outcome
                        errors.addAll((outcome["notes"] as? List<*>)?.mapNotNull { it?.toString() } ?: emptyList())
                    }
                    "package" -> {
                        val outcome = launchPackageAction(value)
                        if (outcome["ok"] == 1) {
                            val previous = errors.lastOrNull()
                            return if (previous != null) {
                                outcome + mapOf("fallbackReason" to previous)
                            } else outcome
                        }
                        errors.addAll((outcome["notes"] as? List<*>)?.mapNotNull { it?.toString() } ?: emptyList())
                    }
                }
            } catch (e: Exception) {
                errors.add("${e.javaClass.simpleName}: ${e.message ?: "跳转失败"}")
            }
        }
        return mapOf("ok" to 0, "notes" to errors)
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
