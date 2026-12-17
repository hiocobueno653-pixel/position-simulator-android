package com.tinghai.campusrun.service

import android.Manifest
import android.app.*
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.PixelFormat
import android.os.*
import android.provider.Settings
import android.view.*
import android.widget.*
import com.tinghai.campusrun.Graph
import com.tinghai.campusrun.R
import com.tinghai.campusrun.ui.*

/** Owns the running session independently of the Activity and optional overlay. */
class FloatingPanelService : Service() {
    companion object {
        const val START = "position.START"
        const val STOP = "position.STOP"
        const val PAUSE = "position.PAUSE"
        const val OVERLAY = "position.OVERLAY"
        const val HIDE = "position.HIDE"
        @Volatile var alive = false
        @Volatile var error: String? = null
    }
    private val handler = Handler(Looper.getMainLooper())
    private var overlay: LinearLayout? = null
    private var overlayText: TextView? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var session = false
    private var foregroundReady = false
    private var ticks = 0
    private var clockWall = 0L
    private var clockMonotonic = 0L
    private var renewWakeAt = 0L
    private fun sessionNow() = clockWall + (SystemClock.elapsedRealtime() - clockMonotonic)
    private val wm by lazy { getSystemService(WINDOW_SERVICE) as WindowManager }
    private val ticker = object : Runnable {
        override fun run() {
            val e = Graph.engine
            ticks++
            if (e.running) {
                val manager = getSystemService(LOCATION_SERVICE) as android.location.LocationManager
                if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) e.stopWithReason("精确定位权限已撤销")
                else if (Build.VERSION.SDK_INT >= 28 && !manager.isLocationEnabled) e.stopWithReason("系统定位已关闭")
                if (e.running) {
                    e.tick(sessionNow())
                    // Deliver the endpoint sample even when this tick completed the route.
                    if (!Graph.mockLocation.push(e.makeLocation())) {
                        error = Graph.mockLocation.lastError ?: "模拟定位中断，请检查系统权限"
                        if (e.running) e.stopWithReason(error!!)
                    }
                }
                if (!e.userPaused && !e.paused) { Graph.motion.tick(1.0, e.effectiveCadence(), e.speed); if (Graph.motion.enabled) Graph.motion.notifyPulse() }
                if (ticks % 5 == 0 && e.running) Graph.repository.record(e, "进程退出时中断（自动保存）")
                if (e.running && SystemClock.elapsedRealtime() >= renewWakeAt) renewWakeLock()
            }
            if (!e.running && session) finishSession()
            overlayText?.text = if (e.running) "位置模拟 · ${if (e.userPaused) "已暂停" else "运行中"}\n%.0f 米 · %d 步".format(e.totalDistance, e.totalStepsIntValue()) else "位置模拟 · 已停止"
            if (ticks % 5 == 0) notifyState()
            if (!e.running && overlay == null) { stopSelf(); return }
            handler.postDelayed(this, 1000)
        }
    }
    override fun onCreate() {
        super.onCreate(); Graph.init(application); alive = true
        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        manager.createNotificationChannel(NotificationChannel("position", "定位模拟运行状态", NotificationManager.IMPORTANCE_LOW))
        try { startForeground(2048, notification()); foregroundReady = true }
        catch (e: Exception) { error = "无法创建定位前台服务，请检查定位权限后重试"; Graph.log.record(e.toString()); stopSelf(); return }
        handler.postDelayed(ticker, 1000)
    }
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!foregroundReady) { stopSelf(); return START_NOT_STICKY }
        when (intent?.action) {
            START -> startSimulation()
            STOP -> { Graph.engine.stop(); finishSession(); removeOverlay(); stopSelf() }
            PAUSE -> { Graph.engine.togglePause(sessionNow()); notifyState() }
            OVERLAY -> if (overlay == null) showOverlay() else { removeOverlay(); if (!Graph.engine.running) stopSelf() }
            HIDE -> { removeOverlay(); if (!Graph.engine.running) stopSelf() }
            else -> if (!Graph.engine.running) stopSelf()
        }
        return START_NOT_STICKY
    }
    private fun startSimulation() {
        if (Graph.engine.running) return
        error = null
        if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) { fail("请先允许精确定位权限"); return }
        if (!Graph.mockLocation.isMockLocationApp()) { fail("请在开发者选项中选择「位置模拟」作为模拟位置信息应用"); return }
        if (Graph.engine.routeSize < 1 || !Graph.engine.fixedMode && (Graph.engine.routeSize < 2 || Graph.engine.routeLength < 30)) { fail("请选择一个定点位置，或至少 30 米的路线"); return }
        if (!Graph.mockLocation.start()) { fail(Graph.mockLocation.lastError ?: "系统拒绝启用模拟定位"); return }
        clockWall = System.currentTimeMillis(); clockMonotonic = SystemClock.elapsedRealtime()
        if (!Graph.engine.start(clockWall)) { Graph.mockLocation.stop(); fail(Graph.engine.lastStopReason ?: "启动失败"); return }
        session = true
        if (!Graph.mockLocation.push(Graph.engine.makeLocation())) { Graph.engine.stopWithReason(Graph.mockLocation.lastError ?: "位置输出失败"); finishSession(); stopSelf(); return }
        Graph.repository.record(Graph.engine, "进程退出时中断（自动保存）")
        wakeLock = (getSystemService(POWER_SERVICE) as PowerManager).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "$packageName:simulation").apply { setReferenceCounted(false) }
        renewWakeLock()
        Graph.log.record("开始模拟：${Graph.repository.currentName()}"); notifyState()
    }
    private fun renewWakeLock() { wakeLock?.acquire(30 * 60 * 1000L); renewWakeAt = SystemClock.elapsedRealtime() + 20 * 60 * 1000L }
    private fun fail(message: String) { error = message; Graph.log.record(message); Toast.makeText(this, message, Toast.LENGTH_LONG).show(); if (overlay == null) stopSelf() }
    private fun finishSession() {
        Graph.mockLocation.stop()
        if (session) {
            Graph.repository.record(Graph.engine, Graph.engine.lastStopReason ?: "服务已停止")
            Graph.log.record("停止模拟：${Graph.engine.lastStopReason}"); session = false
        }
        wakeLock?.let { if (it.isHeld) it.release() }; wakeLock = null
    }
    private fun notification(): Notification {
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(this, 1, Intent(this, FloatingPanelService::class.java).setAction(STOP), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val pause = PendingIntent.getService(this, 2, Intent(this, FloatingPanelService::class.java).setAction(PAUSE), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val e = Graph.engine
        return Notification.Builder(this, "position").setContentTitle("位置模拟${if (e.userPaused) " · 已暂停" else if (e.running) " · 运行中" else " · 控制面板"}")
            .setContentText(if (e.running) "${Graph.repository.currentName()} · %.0f 米".format(e.totalDistance) else "点击返回应用")
            .setSmallIcon(R.drawable.ic_notification).setContentIntent(open).setOngoing(true).setOnlyAlertOnce(true)
            .addAction(Notification.Action.Builder(null, if (e.userPaused) "继续" else "暂停", pause).build())
            .addAction(Notification.Action.Builder(null, "停止并退出", stop).build()).build()
    }
    private fun notifyState() { (getSystemService(NOTIFICATION_SERVICE) as NotificationManager).notify(2048, notification()) }
    private fun showOverlay() {
        if (overlay != null) return
        if (!Settings.canDrawOverlays(this)) { fail("请先允许悬浮窗权限"); return }
        val box = card(10)
        overlayText = tv("位置模拟", 13f).bold(); box.addView(overlayText)
        val row = hbox()
        row.addView(iconButton("pause", "暂停或继续模拟") { Graph.engine.togglePause(sessionNow()) })
        row.addView(iconButton("stop", "停止模拟") { Graph.engine.stop(); finishSession(); removeOverlay(); stopSelf() })
        row.addView(iconButton("back", "收起悬浮窗") { removeOverlay(); if (!Graph.engine.running) stopSelf() })
        box.addView(row)
        val p = WindowManager.LayoutParams(dp(180), -2, WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE, PixelFormat.TRANSLUCENT).apply { gravity = Gravity.TOP or Gravity.START; x = dp(12); y = dp(180) }
        var startX = 0f; var startY = 0f; var px = 0; var py = 0
        overlayText?.setOnTouchListener { _, event ->
            when (event.action) {
                MotionEvent.ACTION_DOWN -> { startX = event.rawX; startY = event.rawY; px = p.x; py = p.y; true }
                MotionEvent.ACTION_MOVE -> { p.x = (px + event.rawX - startX).toInt().coerceIn(0, (resources.displayMetrics.widthPixels - dp(180)).coerceAtLeast(0)); p.y = (py + event.rawY - startY).toInt().coerceIn(0, (resources.displayMetrics.heightPixels - dp(150)).coerceAtLeast(0)); runCatching { wm.updateViewLayout(box, p) }; true }
                else -> false
            }
        }
        runCatching { wm.addView(box, p); overlay = box }.onFailure { fail("悬浮窗无法显示，请检查权限") }
    }
    private fun removeOverlay() { overlay?.let { runCatching { wm.removeView(it) } }; overlay = null; overlayText = null }
    override fun onBind(intent: Intent?) = null
    override fun onDestroy() {
        handler.removeCallbacks(ticker); Graph.engine.stopWithReason("服务已停止"); finishSession(); removeOverlay(); alive = false
        stopForeground(STOP_FOREGROUND_REMOVE); super.onDestroy()
    }
}
