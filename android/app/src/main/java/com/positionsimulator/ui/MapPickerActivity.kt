package com.positionsimulator.ui

import android.Manifest
import android.app.*
import android.content.pm.PackageManager
import android.content.ClipData
import android.content.ClipboardManager
import android.location.*
import android.os.*
import android.view.*
import android.widget.*
import com.positionsimulator.Graph
import com.positionsimulator.core.*
import com.amap.api.services.core.AMapException
import com.amap.api.services.core.LatLonPoint
import com.amap.api.services.poisearch.PoiSearchV2
import com.amap.api.services.geocoder.GeocodeSearch
import com.amap.api.services.geocoder.GeocodeQuery
import java.util.Locale

class MapPickerActivity : Activity() {
    private lateinit var map: RouteMapView
    private lateinit var info: TextView
    private lateinit var search: EditText
    private lateinit var searchButton: Button
    private lateinit var history: RouteEditHistory
    private lateinit var undoButton: Button
    private lateinit var redoButton: Button
    private lateinit var pointsButton: Button
    private var routeId: String? = null
    private var original: List<Coord> = emptyList()
    private var routeName = ""
    private var locationListener: LocationListener? = null
    private val handler = Handler(Looper.getMainLooper())
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState); Graph.init(application)
        routeId = savedInstanceState?.getString("id") ?: intent.getStringExtra("routeId")
        val saved = Graph.repository.routes().firstOrNull { it.id == routeId }
        routeName = saved?.name ?: "新路线"
        original = saved?.points ?: emptyList()
        val root = vbox(0)
        val row = hbox().apply { setPadding(dp(12), 0, dp(12), 0) }
        search = field("搜索地点或 WGS-84 纬度,经度").apply { imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH; setOnEditorActionListener { _, _, _ -> doSearch(); true } }
        searchButton = btn("搜索") { doSearch() }
        search.setText(savedInstanceState?.getString("search") ?: "")
        row.addView(search, LinearLayout.LayoutParams(0, -2, 1f)); row.addView(searchButton)
        root.addView(row)
        map = RouteMapView(this)
        map.restoreNativeState(savedInstanceState?.getBundle("amapState"))
        val coordinates = savedInstanceState?.getDoubleArray("points")
        @Suppress("DEPRECATION")
        val retainedHistory = lastNonConfigurationInstance as? RouteEditHistory
        history = retainedHistory ?: RouteEditHistory(if (coordinates != null) coordinates.toList().chunked(2).map { Coord(it[0], it[1]) } else original)
        map.setPoints(history.points)
        map.onChanged = { history.record(map.points); refreshInfo() }
        map.onPointClick = { pointMenu(it) }
        map.onLongPress = { showPointInput("长按选点", it) }
        map.onPoiClick = { name, point -> showPointInput(name, point) }
        val mapFrame = android.widget.FrameLayout(this); mapFrame.addView(map, android.widget.FrameLayout.LayoutParams(-1, -1))
        mapFrame.addView(layerSelector(map), android.widget.FrameLayout.LayoutParams(-2, -2, Gravity.TOP or Gravity.END).apply { setMargins(dp(10), dp(10), dp(10), 0) })
        root.addView(mapFrame, LinearLayout.LayoutParams(-1, 0, 1f))
        map.post { if (savedInstanceState?.containsKey("centerLat") == true) map.restoreCamera(Coord(savedInstanceState.getDouble("centerLat"), savedInstanceState.getDouble("centerLng")), savedInstanceState.getInt("zoom", 16)) else if (map.points.isNotEmpty()) map.fitRoute() }
        val controls = hbox().apply { gravity = Gravity.END }
        controls.addView(iconButton("locate", "定位到真实位置") { locate() })
        controls.addView(btn("−") { map.zoomBy(-1) }.apply { contentDescription = "缩小地图" }, LinearLayout.LayoutParams(dp(56), dp(48)))
        controls.addView(btn("+") { map.zoomBy(1) }.apply { contentDescription = "放大地图" }, LinearLayout.LayoutParams(dp(56), dp(48)))
        controls.addView(btn("全览") { map.fitRoute() })
        root.addView(controls)
        val foot = vbox(16); foot.setPadding(dp(16), dp(4), dp(16), dp(8))
        info = tv("", 14f).bold(); foot.addView(info)
        foot.addView(tv("点按加点 · 长按精确选点 · 点按标记编辑 · 长按标记拖动", 12f, Palette.muted))
        val actions = hbox()
        undoButton = btn("撤销") { history.undo()?.let { map.setPoints(it); refreshInfo() } }
        actions.addView(undoButton, LinearLayout.LayoutParams(0, -2, 1f))
        redoButton = btn("重做") { history.redo()?.let { map.setPoints(it); refreshInfo() } }
        actions.addView(redoButton, LinearLayout.LayoutParams(0, -2, 1f))
        actions.addView(btn("清空") { AlertDialog.Builder(this).setTitle("清空当前点位？").setMessage("保存的路线不会受影响，直到你再次保存；清空后仍可撤销。").setNegativeButton("取消", null).setPositiveButton("清空") { _, _ -> applyDraft(emptyList()) }.show() }, LinearLayout.LayoutParams(0, -2, 1f))
        foot.addView(actions)
        val tools = hbox()
        tools.addView(btn("坐标加点") { showPointInput("坐标选点", map.center) }, LinearLayout.LayoutParams(0, -2, 1f))
        pointsButton = btn("点位列表") { showPoints() }
        tools.addView(pointsButton, LinearLayout.LayoutParams(0, -2, 1f))
        tools.addView(btn("环形") { ring() }, LinearLayout.LayoutParams(0, -2, 1f))
        foot.addView(tools)
        foot.addView(primaryButton("保存路线") { saveRoute() }, LinearLayout.LayoutParams(-1, dp(56)))
        root.addView(foot); subpage("编辑路线", root, false) { requestExit() }; refreshInfo()
        if (Build.VERSION.SDK_INT >= 33) onBackInvokedDispatcher.registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT) { requestExit() }
    }
    private fun refreshInfo() {
        val length = RouteGeometry.build(map.points, Graph.engine.closedRoute).length
        info.text = if (map.points.size < 2) "${map.points.size} 个点 · 单点保存为定点位置" else "${map.points.size} 个点 · ${if (Graph.engine.closedRoute) "一圈" else "单程"} %.0f 米 · 约 %d 分 %02d 秒".format(length, (length / Graph.engine.speed).toInt() / 60, (length / Graph.engine.speed).toInt() % 60)
        if (::undoButton.isInitialized) { undoButton.isEnabled = history.canUndo; redoButton.isEnabled = history.canRedo; pointsButton.isEnabled = map.points.isNotEmpty() }
    }
    private fun applyDraft(next: List<Coord>, fit: Boolean = false) {
        history.record(next); map.setPoints(history.points)
        if (fit) map.fitRoute()
        refreshInfo()
    }
    private fun showPointInput(title: String, point: Coord, index: Int? = null) {
        coordinateDialog(title, point, if (index == null) "添加点位" else "应用修改", { value ->
            val next = map.points.toMutableList()
            if (index == null) next.add(value) else next[index] = value
            applyDraft(next); map.centerOn(value)
        }, { map.centerOn(it) })
    }
    private fun showPoints() {
        if (map.points.isEmpty()) return
        val entries = map.points.mapIndexed { index, point ->
            val gps = Geo.mapToSystem(point)
            "${index + 1}${if (index == 0) " · 起点" else ""}   %.6f, %.6f".format(Locale.US, gps.lat, gps.lng)
        }
        AlertDialog.Builder(this).setTitle("点位列表 · WGS-84").setItems(entries.toTypedArray()) { _, index -> pointMenu(index) }.setNegativeButton("关闭", null).show()
    }
    private fun pointMenu(index: Int) {
        val point = map.points.getOrNull(index) ?: return
        val actions = mutableListOf<Pair<String, () -> Unit>>()
        actions.add("精确修改坐标" to { showPointInput("编辑点位 ${index + 1}", point, index) })
        actions.add("定位到此点" to { map.centerOn(point) })
        actions.add("复制 GPS 坐标" to {
            val gps = Geo.mapToSystem(point)
            (getSystemService(CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("WGS-84", "%.7f, %.7f".format(Locale.US, gps.lat, gps.lng)))
            toast("已复制 WGS-84 坐标")
        })
        fun swap(other: Int) { val next = map.points.toMutableList(); val old = next[index]; next[index] = next[other]; next[other] = old; applyDraft(next) }
        if (index > 0) actions.add("向前移动一位" to { swap(index - 1) })
        if (index < map.points.lastIndex) actions.add("向后移动一位" to { swap(index + 1) })
        if (index > 0 && Graph.engine.closedRoute) actions.add("将此点作为起点" to { applyDraft(map.points.drop(index) + map.points.take(index)) })
        actions.add("删除点位" to { applyDraft(map.points.filterIndexed { i, _ -> i != index }); toast("点位已删除，可撤销") })
        AlertDialog.Builder(this).setTitle("点位 ${index + 1}${if (index == 0) " · 起点" else ""}")
            .setItems(actions.map { it.first }.toTypedArray()) { _, which -> actions[which].second() }.setNegativeButton("关闭", null).show()
    }
    private fun ring() {
        val input = field("半径（米），例如 64", "64").apply { inputType = 8194 }
        val dialog = AlertDialog.Builder(this).setTitle("生成环形路线").setMessage("以地图中心为圆心，替换当前点位。半径支持 5–5000 米。").setView(input).setNegativeButton("取消", null).setPositiveButton("生成", null).create()
        dialog.setOnShowListener { dialog.getButton(-1).setOnClickListener {
            val radius = input.text.toString().toDoubleOrNull()
            if (radius == null || !radius.isFinite() || radius !in 5.0..5000.0) { input.error = "请输入 5–5000 米"; return@setOnClickListener }
            val points = (0 until 36).map { val angle = 2 * Math.PI * it / 36; Geo.offset(map.center, radius * kotlin.math.cos(angle), radius * kotlin.math.sin(angle)) }
            runCatching { applyDraft(points, true) }.onSuccess { dialog.dismiss() }.onFailure { input.error = it.message }
        } }; dialog.show()
    }
    private fun doSearch() {
        if (!searchButton.isEnabled) return
        val query = search.text.toString().trim()
        if (query.isEmpty()) { search.error = "请输入地点名称或坐标"; return }
        val pair = runCatching { CoordinateSystem.parsePair(query) }.getOrElse { search.error = it.message; return }
        if (pair != null) { val point = CoordinateSystem.WGS84.toMap(pair); map.centerOn(point); showPointInput("坐标选点", point); return }
        if (!AmapAccess.consent) { AmapAccess.showConsent(this) { doSearch() }; return }
        if (!AmapConfig.validKey(AmapAccess.key)) { AmapAccess.showSettings(this) {}; return }
        AmapAccess.initialize()
        val poiQuery = PoiSearchV2.Query(query, "").apply { pageSize = 10; pageNum = 0; location = LatLonPoint(map.center.lat, map.center.lng) }
        val poiSearch = runCatching { PoiSearchV2(this, poiQuery) }.getOrElse { toast("高德搜索初始化失败，请检查 Key 和隐私设置"); return }
        val geocoder = runCatching { GeocodeSearch(this) }.getOrElse { toast("高德地址搜索初始化失败"); return }
        searchButton.isEnabled = false; searchButton.text = "搜索中"
        (getSystemService(INPUT_METHOD_SERVICE) as android.view.inputmethod.InputMethodManager).hideSoftInputFromWindow(search.windowToken, 0)
        Thread {
            val results = arrayListOf<Pair<String, Coord>>()
            try {
                poiSearch.searchPOI()?.pois?.forEach { p -> p.latLonPoint?.let { coordinate ->
                    results.add((p.title + " · " + listOfNotNull(p.cityName, p.snippet).joinToString(" ")) to Coord(coordinate.latitude, coordinate.longitude))
                } }
                if (results.isEmpty()) {
                    geocoder.getFromLocationName(GeocodeQuery(query, ""))?.take(10)?.forEach { address -> address.latLonPoint?.let { coordinate ->
                        results.add((address.formatAddress ?: query) to Coord(coordinate.latitude, coordinate.longitude))
                    } }
                }
                runOnUiThread { if (!isFinishing && !isDestroyed) {
                    if (results.isEmpty()) toast("没有找到地点，请输入详细地址或坐标")
                    else AlertDialog.Builder(this).setTitle("选择搜索结果").setItems(results.map { it.first }.toTypedArray()) { _, i -> map.centerOn(results[i].second); showPointInput("搜索结果选点", results[i].second) }.setNegativeButton("取消", null).show()
                } }
            } catch (e: Exception) { runOnUiThread { if (!isFinishing && !isDestroyed) toast(if (e is AMapException) AmapConfig.searchError(e.errorCode) else "搜索失败，请检查网络或输入坐标") } }
            finally { runOnUiThread { handler.postDelayed({ if (!isDestroyed) { searchButton.isEnabled = true; searchButton.text = "搜索" } }, 1500) } }
        }.start()
    }
    private fun locate() {
        if (Graph.engine.running) { toast("请先停止模拟，才能获取真实位置"); return }
        if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) { requestPermissions(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION), 10); return }
        val manager = getSystemService(LOCATION_SERVICE) as LocationManager
        try {
            val providers = manager.getProviders(true).filter { it == LocationManager.GPS_PROVIDER || it == LocationManager.NETWORK_PROVIDER }
            if (providers.isEmpty()) { toast("系统定位已关闭，请在系统设置开启"); return }
            val cached = providers.mapNotNull { manager.getLastKnownLocation(it) }.filter { !it.isFromMockProvider && System.currentTimeMillis() - it.time < 120000 }.maxByOrNull { it.time }
            if (cached != null) { map.centerOn(Geo.wgsToGCJ(Coord(cached.latitude, cached.longitude))); toast("已定位，精度约 ${cached.accuracy.toInt()} 米"); return }
            locationListener?.let { manager.removeUpdates(it) }
            val listener = object : LocationListener {
                override fun onLocationChanged(location: Location) { if (location.isFromMockProvider) return; map.centerOn(Geo.wgsToGCJ(Coord(location.latitude, location.longitude))); manager.removeUpdates(this); locationListener = null; toast("已获取真实位置") }
                @Deprecated("Deprecated") override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
                override fun onProviderEnabled(provider: String) {}
                override fun onProviderDisabled(provider: String) {}
            }
            locationListener = listener; providers.forEach { manager.requestLocationUpdates(it, 1000L, 0f, listener, mainLooper) }; toast("正在获取真实位置…")
            handler.postDelayed({ if (locationListener === listener) { manager.removeUpdates(listener); locationListener = null; if (!isFinishing) toast("定位超时，请到开阔处重试，也可搜索地点") } }, 15000)
        } catch (_: Exception) { toast("无法获取位置，请检查系统定位与精确定位权限") }
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) { super.onRequestPermissionsResult(requestCode, permissions, grantResults); if (requestCode == 10 && grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) locate() }
    private fun saveRoute() {
        if (Graph.engine.running) { toast("请先停止模拟再保存路线"); return }
        if (map.points.isEmpty() || map.points.size > 1 && RouteGeometry.build(map.points, Graph.engine.closedRoute).length < 30) { toast("添加一个定点位置，或至少两个点组成 30 米路线"); return }
        val input = field("路线名称", routeName)
        val dialog = AlertDialog.Builder(this).setTitle("保存路线").setView(input).setNegativeButton("取消", null).setPositiveButton("保存并使用", null).create()
        dialog.setOnShowListener { dialog.getButton(-1).setOnClickListener {
            if (input.text.isBlank()) { input.error = "请填写路线名称"; return@setOnClickListener }
            runCatching {
                val route = if (routeId != null) Graph.repository.saveRoute(input.text.toString(), map.points.toList(), routeId!!) else Graph.repository.saveRoute(input.text.toString(), map.points.toList())
                Graph.repository.select(route, Graph.engine, Graph.store)
                Graph.engine.fixedMode = map.points.size == 1; Graph.store.saveConfig(Graph.engine)
            }.onSuccess { dialog.dismiss(); original = map.points.toList(); toast("路线已保存"); finish() }.onFailure { input.error = it.message }
        } }; dialog.show()
    }
    private fun requestExit() {
        if (map.points == original) { finish(); return }
        AlertDialog.Builder(this).setTitle("保存路线修改？").setMessage("当前点位尚未保存。").setNegativeButton("继续编辑", null).setNeutralButton("放弃修改") { _, _ -> finish() }.setPositiveButton("保存") { _, _ -> saveRoute() }.show()
    }
    // API 33+ uses the OnBackInvokedDispatcher callback registered in onCreate.
    @android.annotation.SuppressLint("GestureBackNavigation")
    @Deprecated("Legacy API 26–32 back button") override fun onBackPressed() { requestExit() }
    override fun onResume() { super.onResume(); map.resumeMap() }
    override fun onPause() { map.pauseMap(); super.onPause() }
    override fun onSaveInstanceState(outState: Bundle) { super.onSaveInstanceState(outState); outState.putBundle("amapState", Bundle().also { map.saveMapState(it) }); outState.putString("id", routeId); outState.putDoubleArray("points", map.points.flatMap { listOf(it.lat, it.lng) }.toDoubleArray()); outState.putDouble("centerLat", map.center.lat); outState.putDouble("centerLng", map.center.lng); outState.putInt("zoom", map.zoom); outState.putString("search", search.text.toString()) }
    override fun onDestroy() { map.destroyMap(); handler.removeCallbacksAndMessages(null); locationListener?.let { runCatching { (getSystemService(LOCATION_SERVICE) as LocationManager).removeUpdates(it) } }; super.onDestroy() }
    @Deprecated("Retain only pure edit history across configuration changes")
    override fun onRetainNonConfigurationInstance(): Any = history
    private fun toast(message: String) { Toast.makeText(this, message, Toast.LENGTH_LONG).show() }
}
