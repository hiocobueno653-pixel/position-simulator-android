package com.tinghai.campusrun.ui

import android.Manifest
import android.app.*
import android.content.*
import android.content.pm.PackageManager
import android.content.res.ColorStateList
import android.graphics.Color
import android.net.Uri
import android.os.*
import android.provider.Settings
import android.view.*
import android.widget.*
import com.tinghai.campusrun.Graph
import com.tinghai.campusrun.core.*
import com.tinghai.campusrun.data.SavedRoute
import com.tinghai.campusrun.service.FloatingPanelService
import java.text.SimpleDateFormat
import java.util.*

class MainActivity : Activity() {
    private var tab = 0
    private lateinit var content: FrameLayout
    private lateinit var navigation: LinearLayout
    private lateinit var heading: TextView
    private var stateText: TextView? = null
    private var distanceText: TextView? = null
    private var stepsText: TextView? = null
    private var timeText: TextView? = null
    private var coordinateText: TextView? = null
    private var startButton: Button? = null
    private var pauseButton: Button? = null
    private var map: RouteMapView? = null
    private var exportText: String? = null
    private val handler = Handler(Looper.getMainLooper())
    private val ticker = object : Runnable { override fun run() { updateLive(); handler.postDelayed(this, 1000) } }
    private val titles = listOf("位置模拟", "我的路线", "运行记录", "设置")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState); Graph.init(application); tab = savedInstanceState?.getInt("tab") ?: 0
        exportText = savedInstanceState?.getString("export")
        val root = vbox(0).apply { setBackgroundColor(Palette.background) }
        val bar = hbox().apply { setPadding(dp(20), dp(8), dp(12), 0) }
        heading = tv(titles[tab], 32f).bold(); bar.addView(heading, LinearLayout.LayoutParams(0, -2, 1f))
        bar.addView(iconButton("nfc", "NFC 工具") { startActivity(Intent(this, NfcActivity::class.java)) })
        bar.addView(iconButton("info", "使用说明") { showHelp() }); root.addView(bar, LinearLayout.LayoutParams(-1, dp(68)))
        content = FrameLayout(this)
        navigation = GlassNavigation(this)
        if (resources.configuration.screenWidthDp >= 600) {
            val body = hbox(); navigation.orientation = LinearLayout.VERTICAL
            body.addView(navigation, LinearLayout.LayoutParams(dp(100), -1)); body.addView(content, LinearLayout.LayoutParams(0, -1, 1f)); root.addView(body, LinearLayout.LayoutParams(-1, 0, 1f))
        } else {
            val stage = FrameLayout(this); stage.addView(content, FrameLayout.LayoutParams(-1, -1))
            stage.addView(navigation, FrameLayout.LayoutParams(-1, dp(76), Gravity.BOTTOM).apply { setMargins(dp(16), 0, dp(16), dp(12)) })
            root.addView(stage, LinearLayout.LayoutParams(-1, 0, 1f))
        }
        (navigation as GlassNavigation).sampleContent(content)
        installRoot(root); render()
    }
    override fun onResume() { super.onResume(); if (!Graph.engine.running) Graph.mockLocation.clearStaleProviders(); render(); handler.removeCallbacks(ticker); handler.post(ticker) }
    override fun onPause() { handler.removeCallbacks(ticker); super.onPause() }
    override fun onSaveInstanceState(outState: Bundle) { outState.putInt("tab", tab); outState.putString("export", exportText); super.onSaveInstanceState(outState) }
    private fun render() {
        if (!::content.isInitialized) return
        heading.text = titles[tab]; content.removeAllViews(); navigation.removeAllViews()
        stateText = null; distanceText = null; stepsText = null; timeText = null; coordinateText = null; startButton = null; pauseButton = null; map = null
        val wide = resources.configuration.screenWidthDp >= 600
        (navigation as GlassNavigation).reducedTransparency = Graph.store.getString("reducedGlass", "false").toBoolean()
        listOf("首页" to "pin", "路线" to "route", "记录" to "history", "设置" to "settings").forEachIndexed { i, item ->
            val nav = vbox(4).apply { gravity = Gravity.CENTER; contentDescription = item.first; isFocusable = true; isSelected = i == tab; minimumHeight = dp(64) }
            val selected = i == tab
            val iv = icon(item.second, if (selected) Palette.primary else Palette.muted, 24)
            nav.addView(iv); nav.addView(tv(item.first, 12f, if (selected) Palette.primary else Palette.muted).apply { gravity = Gravity.CENTER })
            if (selected) nav.background = roundBg(Palette.soft, dp(30).toFloat())
            nav.setOnClickListener { nav.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK); tab = i; render() }
            navigation.addView(nav, if (wide) LinearLayout.LayoutParams(-1, dp(76)) else LinearLayout.LayoutParams(0, -1, 1f).apply { setMargins(dp(6), dp(5), dp(6), dp(5)) })
        }
        val body = vbox(20)
        if (!wide) body.setPadding(dp(20), dp(12), dp(20), dp(112))
        when (tab) { 0 -> home(body); 1 -> routes(body); 2 -> history(body); 3 -> settings(body) }
        content.addView(ScrollView(this).apply { isFillViewport = true; isVerticalScrollBarEnabled = false; addView(body) })
        updateLive()
    }
    private fun home(body: LinearLayout) {
        val e = Graph.engine
        stateText = tv("", 13f, Palette.primary).bold(); body.addView(stateText); body.addView(space(12))
        val preview = RouteMapView(this).apply { editable = false; interactive = true; setPoints(e.snapshotRoute()) }
        map = preview
        val mapFrame = FrameLayout(this); mapFrame.addView(preview, FrameLayout.LayoutParams(-1, -1))
        mapFrame.addView(layerSelector(preview), FrameLayout.LayoutParams(-2, -2, Gravity.TOP or Gravity.END).apply { setMargins(dp(10), dp(10), dp(10), 0) })
        body.addView(mapFrame, LinearLayout.LayoutParams(-1, dp(258))); preview.post { if (e.routeSize > 0) preview.fitRoute() }
        val current = hbox(); val copy = vbox(0)
        copy.addView(tv(if (e.routeSize == 0) "从一条路线开始" else Graph.repository.currentName(), 18f).bold())
        copy.addView(tv(if (e.routeSize == 0) "地图选点，或导入已有 GPX 路线" else if (e.fixedMode) "定点模式 · 始终保持在起点" else "${if (e.closedRoute) "闭合一圈" else "单程"} %.0f 米 · %d 个点".format(e.routeLength, e.routeSize), 12f, Palette.muted))
        current.addView(copy, LinearLayout.LayoutParams(0, -2, 1f)); current.addView(iconButton("route", "选择或编辑路线") { tab = 1; render() }); body.addView(space(12)); body.addView(current)
        val metrics = hbox().apply { setPadding(0, dp(16), 0, dp(16)) }
        fun metric(label: String): TextView { val col = vbox(0); val value = tv("0", 22f).bold(); col.addView(value); col.addView(tv(label, 12f, Palette.muted)); metrics.addView(col, LinearLayout.LayoutParams(0, -2, 1f)); return value }
        distanceText = metric("累计距离 / 米"); stepsText = metric("模拟步数"); timeText = metric("运行时长")
        body.addView(metrics)
        coordinateText = tv("", 12f, Palette.muted).apply { setTextIsSelectable(true) }; body.addView(coordinateText)
        val actions = hbox(); pauseButton = btn("暂停") { service(FloatingPanelService.PAUSE) }.apply { visibility = if (e.running) View.VISIBLE else View.GONE }
        actions.addView(pauseButton, LinearLayout.LayoutParams(0, dp(56), 1f))
        startButton = primaryButton("开始模拟") { if (Graph.engine.running) service(FloatingPanelService.STOP) else startSimulation() }
        actions.addView(startButton, LinearLayout.LayoutParams(0, dp(56), 2f)); body.addView(space(12)); body.addView(actions)
        body.addView(space(20)); body.addView(tv("运行参数", 18f).bold())
        val parameters = card()
        parameters.addView(actionRow("模拟方式", if (e.fixedMode) "定点定位 · 保持在起点" else "沿路线移动") {
            if (e.running) toast("请先停止模拟") else AlertDialog.Builder(this).setTitle("模拟方式").setSingleChoiceItems(arrayOf("沿路线移动", "定点定位（保持起点）"), if (e.fixedMode) 1 else 0) { d, i ->
                e.fixedMode = i == 1; Graph.store.saveConfig(e); d.dismiss(); render()
            }.setNegativeButton("取消", null).show()
        }); parameters.addView(divider())
        if (!e.fixedMode) {
            parameters.addView(actionRow("路线方式", if (e.closedRoute) "闭合循环 · 首尾连接" else "单程 · 到达终点停止") {
                if (e.running) toast("请先停止模拟") else AlertDialog.Builder(this).setTitle("路线方式").setSingleChoiceItems(arrayOf("闭合循环", "单程，到终点停止"), if (e.closedRoute) 0 else 1) { d, i -> e.closedRoute = i == 0; Graph.store.saveConfig(e); d.dismiss(); render() }.setNegativeButton("取消", null).show()
            }); parameters.addView(divider())
        }
        parameters.addView(actionRow("移动速度", "%.2f 米/秒 · 配速 %s / 公里".format(e.speed, pace(e.speed))) { editNumber("移动速度（米/秒）", e.speed.toString(), .5, 20.0) { e.speed = it } })
        parameters.addView(divider()); parameters.addView(actionRow("模拟步频", "%.0f 步/分钟 · 仅在本应用内统计".format(e.cadence)) { editNumber("模拟步频（步/分钟）", e.cadence.toString(), 40.0, 300.0, true) { e.cadence = it } })
        if (!e.fixedMode && e.closedRoute) { parameters.addView(divider()); parameters.addView(actionRow("循环圈数", if (e.loopCount == 0) "无限循环" else "${e.loopCount} 圈后自动停止") { editNumber("循环圈数（0 表示无限）", e.loopCount.toString(), 0.0, 9999.0, true) { e.loopCount = it.toInt() } }) }
        body.addView(space(8)); body.addView(parameters)
        body.addView(space(12)); body.addView(tv("定位由 Android 系统的模拟位置接口输出。步数与传感器数据仅供应用内预览。", 12f, Palette.muted))
    }
    private fun routes(body: LinearLayout) {
        body.addView(tv("在地图上规划，自由切换", 14f, Palette.muted)); body.addView(space(12))
        body.addView(primaryButton("新建路线") { editRoute(null) }, LinearLayout.LayoutParams(-1, dp(56)))
        body.addView(btn("从 GPX 文件导入") { if (Graph.engine.running) toast("请先停止模拟再导入") else startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*").addCategory(Intent.CATEGORY_OPENABLE), 81) })
        val routes = Graph.repository.routes()
        if (routes.isEmpty()) { emptyState(body, "还没有保存的路线", "点击新建路线，搜索地点后在地图上添加点位。路线保存在本机。", "map"); return }
        routes.forEach { r ->
            body.addView(space(16)); val item = card(); val top = hbox()
            top.addView(tv(r.name, 18f).bold(), LinearLayout.LayoutParams(0, -2, 1f))
            if (r.id == Graph.repository.selectedId) top.addView(tv("使用中", 12f, Palette.primary).bold())
            item.addView(top); item.addView(tv(if (r.points.size == 1) "定点位置" else "%.0f 米 / 圈 · %d 个路线点".format(r.length, r.points.size), 13f, Palette.muted))
            val row = hbox()
            row.addView(btn("使用") { if (Graph.engine.running) toast("请先停止模拟再切换路线") else { Graph.repository.select(r, Graph.engine, Graph.store); Graph.engine.fixedMode = r.points.size == 1; Graph.store.saveConfig(Graph.engine); tab = 0; render() } }, LinearLayout.LayoutParams(0, -2, 1f))
            row.addView(btn("编辑") { editRoute(r) }, LinearLayout.LayoutParams(0, -2, 1f))
            row.addView(btn("更多") { routeMenu(r) }, LinearLayout.LayoutParams(0, -2, 1f)); item.addView(row); body.addView(item)
        }
    }
    private fun history(body: LinearLayout) {
        val records = Graph.repository.records()
        body.addView(tv("仅记录本机的模拟会话，最近 200 条", 14f, Palette.muted)); body.addView(space(12))
        if (records.isEmpty()) { emptyState(body, "还没有运行记录", "开始一次模拟，结束后会自动保存距离、步数与停止原因。", "history"); return }
        val row = hbox(); row.addView(btn("导出 CSV") {
            val rows = listOf("开始时间,路线,距离(米),模拟步数,圈数,时长(秒),停止原因") + records.map { "${date(it.id)},${csv(it.routeName)},${"%.2f".format(Locale.US, it.distance)},${it.steps},${it.laps},${it.duration},${csv(it.reason)}" }
            exportText = "\uFEFF" + rows.joinToString("\r\n"); createFile("text/csv", "位置模拟-运行记录.csv")
        }, LinearLayout.LayoutParams(0, -2, 1f))
        row.addView(btn("清空记录") { if (Graph.engine.running) toast("请先停止模拟") else confirm("清空所有运行记录？", "清空后无法恢复，建议先导出 CSV。") { Graph.repository.clearRecords(); render() } }, LinearLayout.LayoutParams(0, -2, 1f)); body.addView(row)
        records.forEach { r ->
            body.addView(space(14)); val item = card(); item.addView(tv(r.routeName, 17f).bold()); item.addView(tv(date(r.id), 12f, Palette.muted))
            item.addView(space(8)); item.addView(tv("%.0f 米   ·   %d 步   ·   %s".format(r.distance, r.steps, duration(r.duration)), 16f))
            item.addView(tv(if (Graph.engine.running && r.id == Graph.engine.startDate) "运行中 · ${Graph.engine.laps} 圈" else "${r.laps} 圈 · ${r.reason}", 12f, Palette.muted)); body.addView(item)
        }
    }
    private fun settings(body: LinearLayout) {
        body.addView(tv("运行准备", 18f).bold()); body.addView(space(8)); val permissions = card()
        permissions.addView(actionRow("精确定位权限", if (locationGranted()) "已允许" else "未允许 · 开始前需要授权", if (locationGranted()) "check" else "chevron") { requestLocation() })
        permissions.addView(divider()); val mock = Graph.mockLocation.isMockLocationApp()
        permissions.addView(actionRow("模拟位置应用", if (mock) "已选择位置模拟" else "去开发者选项选择「位置模拟」", if (mock) "check" else "chevron") { openDeveloper() })
        permissions.addView(divider()); val notifications = (getSystemService(NOTIFICATION_SERVICE) as NotificationManager).areNotificationsEnabled()
        permissions.addView(actionRow("运行通知", if (notifications) "已允许 · 可在通知栏暂停或停止" else "未允许 · 建议开启通知") { if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 12) else safeOpen(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)) })
        permissions.addView(divider()); permissions.addView(actionRow("悬浮控制窗", if (Settings.canDrawOverlays(this)) "已允许 · 点按显示或收起" else "可选权限 · 便于切换应用时控制") { if (!Settings.canDrawOverlays(this)) safeOpen(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName"))) else if (!locationGranted()) requestLocation() else service(FloatingPanelService.OVERLAY) })
        permissions.addView(divider()); permissions.addView(actionRow("后台电池设置", "若锁屏后停止，可在系统中允许后台运行") { safeOpen(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))) }); body.addView(permissions)
        body.addView(space(24)); body.addView(tv("模拟设置", 18f).bold()); body.addView(space(8)); val options = card()
        addSwitch(options, "路线点停顿", "每圈在指定点短暂停留", Graph.engine.checkpointEnabled) { Graph.engine.checkpointEnabled = it; Graph.store.saveConfig(Graph.engine) }
        options.addView(divider()); options.addView(actionRow("位置微扰", if (Graph.engine.jitterMeters == 0.0) "关闭 · 精确沿路线输出" else "最大 %.1f 米".format(Graph.engine.jitterMeters)) { editNumber("位置微扰半径（米）", Graph.engine.jitterMeters.toString(), 0.0, 10.0) { Graph.engine.jitterMeters = it } })
        options.addView(divider()); options.addView(actionRow("模拟海拔", "%.1f 米".format(Graph.engine.altitudeMeters)) { editNumber("模拟海拔（米）", Graph.engine.altitudeMeters.toString(), -500.0, 10000.0) { Graph.engine.altitudeMeters = it } })
        options.addView(divider()); options.addView(actionRow("报告定位精度", "%.1f 米 · 模拟数据声明值".format(Graph.engine.accuracyMeters)) { editNumber("报告定位精度（米）", Graph.engine.accuracyMeters.toString(), 1.0, 100.0) { Graph.engine.accuracyMeters = it } })
        options.addView(divider()); addSwitch(options, "应用内传感器预览", "生成预览数据，不替换其他应用的传感器", Graph.motion.enabled) { Graph.motion.enabled = it; Graph.store.putString("motionEnabled", it.toString()) }
        options.addView(actionRow("NFC 读写与手机模拟", "普通标签读写 · NDEF 手机模拟", "nfc") { startActivity(Intent(this, NfcActivity::class.java)) })
        options.addView(actionRow("传感器预览", "查看应用内模拟数据") { startActivity(Intent(this, ToolsActivity::class.java)) }); body.addView(options)
        body.addView(actionRow("地图数据源", "标准与卫星底图 · 自定义兼容服务", "map") { editMapSources() })
        addSwitch(body, "减少透明效果", "使用实色导航，增强对比度", Graph.store.getString("reducedGlass", "false").toBoolean()) { Graph.store.putString("reducedGlass", it.toString()); render() }
        body.addView(space(24)); body.addView(tv("关于", 18f).bold()); body.addView(space(8)); val about = card()
        about.addView(actionRow("使用说明", "权限设置、真实地图与常见问题", "info") { showHelp() })
        about.addView(divider()); about.addView(actionRow("运行诊断", "检查环境并复制运行日志", "shield") { startActivity(Intent(this, DiagnosticsActivity::class.java)) })
        about.addView(divider()); about.addView(tv("位置模拟  ${CampusRunConstants.VERSION}\nAndroid 8.0 及以上 · 无需卡密或授权服务器\n路线与记录保存在本机。标准地图由 OpenStreetMap 提供，卫星／航空影像由 Esri 及数据提供方提供，不是实时画面。地图请求会携带所浏览区域。", 12f, Palette.muted).apply { setPadding(0, dp(16), 0, 0) })
        body.addView(about)
    }
    private fun updateLive() {
        val e = Graph.engine
        val ready = locationGranted() && Graph.mockLocation.isMockLocationApp()
        stateText?.text = when { e.running && e.userPaused -> "已暂停 · 位置保持不动"; e.running && e.fixedMode -> "定点模拟运行中 · 位置保持不动"; e.running && e.paused -> "运行中 · 路线点停留"; e.running && !e.closedRoute -> "单程模拟运行中"; e.running -> "模拟定位运行中 · ${e.laps} 圈"; FloatingPanelService.error != null -> FloatingPanelService.error; !ready -> "完成权限设置，即可开始"; e.routeSize < 1 -> "准备就绪 · 请先创建路线"; else -> e.lastStopReason ?: "准备就绪 · 可以开始模拟" }
        stateText?.setTextColor(if (FloatingPanelService.error != null && !e.running) Palette.error else Palette.primary)
        distanceText?.text = "%.0f".format(e.totalDistance); stepsText?.text = e.totalStepsIntValue().toString()
        timeText?.text = duration(e.elapsedMillis / 1000)
        if (e.routeSize > 0) { val w = Geo.gcjToWGS(e.currentCoordinate()); coordinateText?.text = "WGS-84  %.6f, %.6f".format(Locale.US, w.lat, w.lng); map?.marker = e.currentCoordinate(); map?.invalidate() }
        else coordinateText?.text = "尚未选择模拟位置"
        startButton?.text = if (e.running) "停止模拟" else "开始模拟"
        pauseButton?.visibility = if (e.running) View.VISIBLE else View.GONE; pauseButton?.text = if (e.userPaused) "继续" else "暂停"
    }
    private fun startSimulation() {
        FloatingPanelService.error = null
        if (!locationGranted()) { requestLocation(); return }
        if (!Graph.mockLocation.isMockLocationApp()) { AlertDialog.Builder(this).setTitle("选择模拟位置应用").setMessage("进入系统开发者选项，找到「选择模拟位置信息应用」，选择「位置模拟」，然后返回。若没有开发者选项，请在「关于手机」连续点按版本号开启。").setNegativeButton("稍后", null).setPositiveButton("打开设置") { _, _ -> openDeveloper() }.show(); return }
        val manager = getSystemService(LOCATION_SERVICE) as android.location.LocationManager
        val enabled = if (Build.VERSION.SDK_INT >= 28) manager.isLocationEnabled else manager.isProviderEnabled("gps")
        if (!enabled) { toast("请先开启系统定位服务"); safeOpen(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)); return }
        if (Graph.engine.routeSize < 1 || !Graph.engine.fixedMode && (Graph.engine.routeSize < 2 || Graph.engine.routeLength < 30)) { tab = 1; render(); toast("请先选择定点位置或一条至少 30 米的路线"); return }
        service(FloatingPanelService.START)
    }
    private fun service(action: String) {
        try {
            val i = Intent(this, FloatingPanelService::class.java).setAction(action)
            if (FloatingPanelService.alive) startService(i) else if (action == FloatingPanelService.START || action == FloatingPanelService.OVERLAY) startForegroundService(i)
            handler.postDelayed({ updateLive() }, 350)
        } catch (e: Exception) { toast("服务启动失败，请检查定位权限并保持应用在前台后重试"); Graph.log.record(e.toString()) }
    }
    private fun locationGranted() = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
    private fun requestLocation() {
        if (locationGranted() || Graph.store.getString("askedLocation", "false") == "true" && !shouldShowRequestPermissionRationale(Manifest.permission.ACCESS_FINE_LOCATION)) {
            safeOpen(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
        } else { Graph.store.putString("askedLocation", "true"); requestPermissions(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION), 11) }
    }
    private fun editMapSources() {
        val body = vbox(); val tile = field("HTTPS 瓦片地址，含 {z}/{x}/{y}", Graph.store.getString("tileSource", "https://tile.openstreetmap.org/{z}/{x}/{y}.png")!!)
        val search = field("兼容 Nominatim 的 HTTPS 搜索服务", Graph.store.getString("searchSource", "https://nominatim.openstreetmap.org")!!)
        val satellite = field("HTTPS 卫星瓦片地址，含 {z}/{x}/{y}", Graph.store.getString("satelliteSource", MapLayer.SATELLITE.template)!!)
        body.addView(tv("默认使用 OpenStreetMap 标准底图和 Esri 卫星／航空影像。来源在地图底部显示，点按可查看许可。影像不是实时画面。可更换兼容服务；地名搜索仅在点击时请求并缓存。", 13f, Palette.muted)); body.addView(tile); body.addView(satellite); body.addView(search)
        val d = AlertDialog.Builder(this).setTitle("地图数据源").setView(body).setNegativeButton("取消", null).setNeutralButton("恢复默认") { _, _ -> Graph.store.remove("tileSource"); Graph.store.remove("searchSource"); Graph.store.remove("satelliteSource"); render() }.setPositiveButton("保存", null).create()
        d.setOnShowListener { d.getButton(-1).setOnClickListener {
            val t = tile.text.toString().trim(); val s = search.text.toString().trim()
            if (!t.startsWith("https://") || !listOf("{z}", "{x}", "{y}").all { t.contains(it) }) { tile.error = "填写带 {z}、{x}、{y} 的 HTTPS 地址"; return@setOnClickListener }
            if (!s.startsWith("https://") || Uri.parse(s).host.isNullOrBlank()) { search.error = "请填写 HTTPS 服务地址"; return@setOnClickListener }
            val sat = satellite.text.toString().trim()
            if (!sat.startsWith("https://") || !listOf("{z}", "{x}", "{y}").all { sat.contains(it) }) { satellite.error = "填写带 {z}、{x}、{y} 的 HTTPS 地址"; return@setOnClickListener }
            Graph.store.putString("satelliteSource", sat)
            Graph.store.putString("tileSource", t); Graph.store.putString("searchSource", s.trimEnd('/')); d.dismiss(); render()
        } }; d.show()
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) { super.onRequestPermissionsResult(requestCode, permissions, grantResults); render(); if (requestCode == 11 && !locationGranted()) toast("需要精确定位权限；若不再弹出授权，请到系统应用设置中开启") }
    private fun openDeveloper() { safeOpen(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS)) }
    private fun safeOpen(intent: Intent) { runCatching { startActivity(intent) }.onFailure { toast("系统未提供该设置入口，请在系统设置中手动打开") } }
    private fun editRoute(route: SavedRoute?) { if (Graph.engine.running) { toast("请先停止模拟再编辑路线"); return }; startActivity(Intent(this, MapPickerActivity::class.java).apply { route?.let { putExtra("routeId", it.id) } }) }
    private fun routeMenu(r: SavedRoute) { AlertDialog.Builder(this).setTitle(r.name).setItems(arrayOf("导出 GPX", "重命名", "删除路线")) { _, i -> when (i) {
        0 -> { exportText = GpxFiles.write(r.name, r.points); createFile("application/gpx+xml", "${r.name.replace(Regex("[\\\\/:*?\"<>|]"), "_")}.gpx") }
        1 -> { val input = field("路线名称", r.name); AlertDialog.Builder(this).setTitle("重命名路线").setView(input).setNegativeButton("取消", null).setPositiveButton("保存") { _, _ -> if (input.text.isNotBlank()) { Graph.repository.saveRoute(input.text.toString(), r.points, r.id); render() } }.show() }
        2 -> { if (Graph.engine.running) toast("请先停止模拟") else confirm("删除这条路线？", r.name) { Graph.repository.deleteRoute(r.id); if (Graph.repository.selectedId.isEmpty()) { Graph.engine.clearRoute(); Graph.store.saveRoute(Graph.engine) }; render() } }
    } }.show() }
    private fun editNumber(title: String, value: String, min: Double, max: Double, integer: Boolean = false, apply: (Double) -> Unit) {
        if (Graph.engine.running) { toast("请先停止模拟再修改参数"); return }
        val input = field(title, value).apply { inputType = if (integer) 2 else if (min < 0) 12290 else 8194 }
        val d = AlertDialog.Builder(this).setTitle(title).setMessage("有效范围：$min – $max").setView(input).setNegativeButton("取消", null).setPositiveButton("保存", null).create()
        d.setOnShowListener { d.getButton(-1).setOnClickListener { val n = input.text.toString().toDoubleOrNull(); if (n == null || !n.isFinite() || n !in min..max || integer && n != n.toInt().toDouble()) input.error = "请输入范围内的${if (integer) "整数" else "数字"}" else { apply(n); Graph.store.saveConfig(Graph.engine); d.dismiss(); render() } } }; d.show()
    }
    private fun addSwitch(parent: LinearLayout, title: String, subtitle: String, checked: Boolean, change: (Boolean) -> Unit) {
        val row = hbox(); val col = vbox(0); col.addView(tv(title, 16f).bold()); col.addView(tv(subtitle, 12f, Palette.muted)); row.addView(col, LinearLayout.LayoutParams(0, -2, 1f))
        row.addView(Switch(this).apply { contentDescription = title; isChecked = checked; minWidth = dp(56); minHeight = dp(56); thumbTintList = ColorStateList.valueOf(Palette.primary); setOnCheckedChangeListener { _, c -> change(c) } }); parent.addView(row)
    }
    private fun showHelp() { AlertDialog.Builder(this).setTitle("开始使用位置模拟").setMessage("1. 允许精确定位权限，并开启系统定位。\n2. 在开发者选项中，把「位置模拟」设为模拟位置信息应用。\n3. 新建路线，搜索真实地点或输入 WGS-84 坐标；在地图上添加点位并保存。单点可保存为定点位置，多点可选择闭合或单程。\n4. 在首页选择路线方式、设置速度和圈数后开始，可暂停、继续或停止；通知栏也可控制。\n\n停止后会移除模拟位置提供器，系统重新获取真实位置可能需要一点时间。\n\n地图首次加载需要网络。搜索失败时可输入纬度,经度。标准／卫星底图可切换，影像不是实时画面。NFC 工具支持普通文字／网址标签读写和手机标签模拟，需要相应硬件。传感器与计步为应用内预览。第三方应用可识别或拒绝系统模拟位置。\n\n无需卡密、账号或授权服务器。").setPositiveButton("知道了", null).show() }
    private fun emptyState(body: LinearLayout, title: String, copy: String, iconName: String) { body.addView(space(40)); body.addView(icon(iconName, Palette.primary, 48)); body.addView(space(16)); body.addView(tv(title, 20f).bold()); body.addView(tv(copy, 14f, Palette.muted)) }
    private fun confirm(title: String, message: String, action: () -> Unit) { AlertDialog.Builder(this).setTitle(title).setMessage(message).setNegativeButton("取消", null).setPositiveButton("确定") { _, _ -> action() }.show() }
    private fun createFile(mime: String, name: String) { startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).setType(mime).addCategory(Intent.CATEGORY_OPENABLE).putExtra(Intent.EXTRA_TITLE, name), 82) }
    @Deprecated("Deprecated") override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (resultCode != RESULT_OK || data?.data == null) return
        val uri = data.data!!
        if (requestCode == 82) runCatching { val text = exportText ?: error("导出内容已失效，请重试"); contentResolver.openOutputStream(uri)?.use { it.write(text.toByteArray(Charsets.UTF_8)) } ?: error("无法打开目标文件"); exportText = null }.onSuccess { toast("文件已导出") }.onFailure { toast("导出失败：${it.message}") }
        if (requestCode == 81) { Thread { runCatching {
            val input = contentResolver.openInputStream(uri) ?: error("无法读取文件")
            val text = input.use { source -> val bytes = java.io.ByteArrayOutputStream(); val buffer = ByteArray(8192); var n = source.read(buffer); while (n != -1) { require(bytes.size() + n <= 2 * 1024 * 1024) { "GPX 文件最大 2 MB" }; bytes.write(buffer, 0, n); n = source.read(buffer) }; bytes.toByteArray() }
            GpxFiles.read(String(text, Charsets.UTF_8))
        }.onSuccess { result -> runOnUiThread { if (!isFinishing && !isDestroyed) runCatching { check(!Graph.engine.running) { "请先停止模拟" }; val r = Graph.repository.saveRoute(result.first, result.second); Graph.repository.select(r, Graph.engine, Graph.store); render(); toast("已导入 ${r.points.size} 个点") }.onFailure { toast(it.message ?: "导入失败") } } }.onFailure { runOnUiThread { toast("导入失败：${it.message}") } } }.start() }
    }
    private fun csv(value: String) = "\"" + value.replace("\"", "\"\"").replace("\n", " ") + "\""
    private fun date(ms: Long) = SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.getDefault()).format(Date(ms))
    private fun duration(seconds: Long) = "%02d:%02d".format(seconds.coerceAtLeast(0) / 60, seconds.coerceAtLeast(0) % 60)
    private fun pace(speed: Double) = duration((1000 / speed).toLong())
    private fun toast(text: String) { if (!isDestroyed) Toast.makeText(this, text, Toast.LENGTH_LONG).show() }
}
