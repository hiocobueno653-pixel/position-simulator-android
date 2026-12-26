package com.wayspace.native

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.view.animation.OvershootInterpolator
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import com.wayspace.MainActivity
import com.wayspace.R
import java.util.Locale

/**
 * 悬浮定位控制：贴边玻璃悬浮球 + 展开后的玻璃胶囊控制条。
 *  - 收起：54dp 圆形悬浮球（按状态变色），可拖动、贴边收起；
 *  - 展开：主按钮（模拟位置 / 模拟路线 / 暂停·继续）、速度 − 数值 ＋、停止、关闭；
 *  - 玻璃质感由半透明渐变胶囊 + 白色描边 + 投影提供（不启用窗口模糊，避免部分 ROM 全屏变糊）。
 * 所有按钮均通过包内广播控制模拟，绝不拉起或跳转到应用主界面。
 */
class OverlayControlService : Service() {
    companion object {
        const val CHANGED = "com.wayspace.OVERLAY_CHANGED"
        const val START = "com.wayspace.START"
        const val SPEED_DOWN = "com.wayspace.SPEED_DOWN"
        const val SPEED_UP = "com.wayspace.SPEED_UP"
        private const val APP_VISIBILITY = "com.wayspace.APP_VISIBILITY"

        private val BLUE = Color.rgb(10, 122, 255)
        private val GREEN = Color.rgb(34, 197, 94)
        private val AMBER = Color.rgb(245, 158, 11)
        private val RED = Color.rgb(239, 68, 68)

        @Volatile
        var visible = false
            private set

        @Volatile
        var serviceRunning = false
            private set

        @Volatile
        var paused = false

        @Volatile
        var waitingRoute = false

        @Volatile
        var speedKmh = 8.0f

        @Volatile
        private var appForeground = false

        fun enabled(context: Context) = context.getSharedPreferences(
            "overlay_controls",
            Context.MODE_PRIVATE,
        ).getBoolean("enabled", false)

        fun setEnabled(context: Context, enabled: Boolean) {
            context.getSharedPreferences("overlay_controls", Context.MODE_PRIVATE).edit()
                .putBoolean("enabled", enabled).apply()
        }

        fun setAppForeground(context: Context, foreground: Boolean) {
            appForeground = foreground
            context.sendBroadcast(
                Intent(APP_VISIBILITY).setPackage(context.packageName)
                    .putExtra("foreground", foreground),
            )
        }

        fun show(context: Context) {
            val intent = Intent(context, OverlayControlService::class.java)
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent)
            else context.startService(intent)
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private lateinit var manager: WindowManager
    private lateinit var params: WindowManager.LayoutParams
    private lateinit var rootView: FrameLayout
    private lateinit var bubble: ImageButton
    private lateinit var capsule: LinearLayout
    private lateinit var toggle: ImageButton
    private lateinit var stop: ImageButton
    private lateinit var close: ImageButton
    private lateinit var slower: ImageButton
    private lateinit var faster: ImageButton
    private lateinit var speedValue: TextView
    private lateinit var speedUnit: TextView
    private lateinit var speedPill: LinearLayout
    private var attached = false
    private var expanded = false
    private var nearLeft = false
    private var moved = false
    private var downX = 0f
    private var downY = 0f
    private var originX = 0
    private var originY = 0
    private var lastWaitingRoute: Boolean? = null
    private var lastRunning: Boolean? = null
    private var lastStateColor = 0
    private var lastNightMode: Boolean? = null
    private var lastControlsKey = ""

    private val bubbleSize get() = dp(54)

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    private fun isNightMode(): Boolean =
        (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES

    private fun savePosition() {
        val h = resources.displayMetrics.heightPixels.coerceAtLeast(1)
        val ratio = (params.y.toFloat() / h).coerceIn(0.02f, 0.90f)
        getSharedPreferences("overlay_controls", Context.MODE_PRIVATE).edit()
            .putBoolean("near_left", nearLeft)
            .putFloat("y_ratio", ratio)
            .apply()
    }

    private val hideRunnable = Runnable { tuckToEdge() }
    // 停止按钮只通知 Dart 走有序停止；若 Dart 未响应（例如主界面已被销毁）再延迟兜底强停。
    private val forceStop = Runnable {
        if (MockLocationEngine.get(this).active) {
            MockLocationEngine.get(this).stop()
            stopService(Intent(this, LocationKeepAliveService::class.java))
        }
    }
    private val visibilityReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            appForeground = intent.getBooleanExtra("foreground", false)
            updatePresentation()
        }
    }
    // 仅在悬浮窗真正挂在窗口上时才轮询状态，应用在前台或悬浮窗收起时不空转，降低耗电。
    private val refresh = object : Runnable {
        override fun run() {
            if (Build.VERSION.SDK_INT >= 23 && !Settings.canDrawOverlays(this@OverlayControlService)) {
                stopSelf()
                return
            }
            if (!attached) return
            updateControls()
            handler.postDelayed(this, 600)
        }
    }

    override fun onCreate() {
        super.onCreate()
        serviceRunning = true
        if (!startOverlayForegroundNotification()) {
            stopSelf()
            return
        }
        if (Build.VERSION.SDK_INT >= 23 && !Settings.canDrawOverlays(this)) {
            stopSelf()
            return
        }
        manager = getSystemService(WINDOW_SERVICE) as WindowManager
        val type = if (Build.VERSION.SDK_INT >= 26) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }
        // 不启用 FLAG_BLUR_BEHIND：部分 ROM 会把模糊范围扩到整块屏幕（桌面整体变糊）。
        // 玻璃质感由半透明渐变胶囊 + 白色描边 + 投影提供。
        val flags = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
            WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS
        val prefs = getSharedPreferences("overlay_controls", Context.MODE_PRIVATE)
        nearLeft = prefs.getBoolean("near_left", false)
        val savedRatio = prefs.getFloat("y_ratio", -1f)
        val screenW = resources.displayMetrics.widthPixels
        val screenH = resources.displayMetrics.heightPixels
        val initialY = if (savedRatio in 0f..1f) {
            (savedRatio * screenH).toInt().coerceIn(dp(8), (screenH - bubbleSize - dp(16)).coerceAtLeast(dp(8)))
        } else {
            dp(160)
        }
        params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            type,
            flags,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = if (nearLeft) dp(4) else (screenW - bubbleSize - dp(4)).coerceAtLeast(dp(4))
            y = initialY
        }
        createPanel()
        val filter = IntentFilter(APP_VISIBILITY)
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(visibilityReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(visibilityReceiver, filter)
        }
        setEnabled(this, true)
        updatePresentation()
        sendBroadcast(Intent(CHANGED).setPackage(packageName))
    }

    private fun startOverlayForegroundNotification(): Boolean {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(
                    "position_overlay",
                    "悬浮定位控制",
                    NotificationManager.IMPORTANCE_LOW,
                ),
            )
        }
        val open = PendingIntent.getActivity(
            this,
            2,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(this, "position_overlay")
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setContentTitle("WaySpace · 悬浮控制已开启")
            .setContentText("退出应用后显示悬浮球，可直接控制起点、路线与速度")
            .setSmallIcon(R.drawable.ic_notification)
            .setContentIntent(open)
            .setOngoing(true)
            .build()
        return try {
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(4097, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
            } else {
                startForeground(4097, notification)
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    // ==================== 视图 ====================

    private fun createPanel() {
        rootView = FrameLayout(this)

        // 收起态：圆形悬浮球（可按状态变色、可拖动、贴边半隐藏）
        bubble = ImageButton(this).apply {
            setImageResource(R.drawable.ic_overlay_pin)
            scaleType = ImageView.ScaleType.CENTER
            setPadding(dp(14), dp(14), dp(14), dp(14))
            setColorFilter(Color.WHITE)
            contentDescription = "展开悬浮控制"
            elevation = dp(10).toFloat()
            background = bubbleDrawable(BLUE)
            setOnTouchListener(::dragPanel)
            setOnClickListener { expand() }
        }
        rootView.addView(bubble, FrameLayout.LayoutParams(bubbleSize, bubbleSize))

        // 展开态：玻璃胶囊控制条
        capsule = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(7), dp(7), dp(7), dp(7))
            elevation = dp(16).toFloat()
            background = glassCapsuleDrawable()
            contentDescription = "WaySpace 悬浮控制"
        }
        toggle = iconButton(R.drawable.ic_overlay_play, "模拟位置") {
            // 全部状态交给 Dart 决策：待机→模拟起点；已在起点→模拟路线；运行中→暂停/继续。
            sendBroadcast(Intent(START).setPackage(packageName))
            scheduleTuck()
        }.apply {
            setColorFilter(Color.WHITE)
            setPadding(dp(12), dp(12), dp(12), dp(12))
        }
        stop = iconButton(R.drawable.ic_overlay_stop, "停止模拟") {
            sendBroadcast(Intent(LocationKeepAliveService.STOP).setPackage(packageName))
            handler.removeCallbacks(forceStop)
            handler.postDelayed(forceStop, 1500)
            collapse(animated = true)
        }
        close = iconButton(R.drawable.ic_overlay_close, "关闭悬浮控制") {
            stopSelf()
        }.apply {
            setColorFilter(Color.rgb(100, 112, 130))
            setPadding(dp(10), dp(10), dp(10), dp(10))
        }
        slower = iconButton(R.drawable.ic_overlay_slower, "减速") {
            sendBroadcast(Intent(SPEED_DOWN).setPackage(packageName))
            scheduleTuck()
        }.apply {
            setColorFilter(Color.rgb(10, 122, 255))
            setPadding(dp(9), dp(9), dp(9), dp(9))
        }
        faster = iconButton(R.drawable.ic_overlay_faster, "加速") {
            sendBroadcast(Intent(SPEED_UP).setPackage(packageName))
            scheduleTuck()
        }.apply {
            setColorFilter(Color.rgb(10, 122, 255))
            setPadding(dp(9), dp(9), dp(9), dp(9))
        }
        speedValue = TextView(this).apply {
            setTextColor(Color.rgb(15, 23, 42))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            typeface = android.graphics.Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            minWidth = dp(34)
            includeFontPadding = false
            text = String.format(Locale.US, "%.0f", speedKmh)
        }
        speedUnit = TextView(this).apply {
            setTextColor(Color.argb(150, 15, 23, 42))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 9f)
            includeFontPadding = false
            text = "km/h"
        }
        speedPill = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(2), dp(2), dp(2), dp(2))
            background = pillDrawable(Color.argb(26, 10, 122, 255), Color.argb(34, 10, 122, 255))
            addView(slower, LinearLayout.LayoutParams(dp(32), dp(32)))
            addView(speedValue, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(2)
                marginEnd = dp(2)
            })
            addView(speedUnit, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginEnd = dp(2)
            })
            addView(faster, LinearLayout.LayoutParams(dp(32), dp(32)))
        }

        capsule.addView(toggle, LinearLayout.LayoutParams(dp(46), dp(46)))
        capsule.addView(speedPill, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
            marginStart = dp(5)
        })
        capsule.addView(stop, LinearLayout.LayoutParams(dp(40), dp(40)).apply { marginStart = dp(5) })
        capsule.addView(close, LinearLayout.LayoutParams(dp(36), dp(36)).apply { marginStart = dp(2) })
        rootView.addView(capsule, FrameLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        capsule.visibility = View.GONE

        applyThemeColors(force = true)
        updateControls()
    }

    private fun applyThemeColors(force: Boolean = false) {
        if (!::capsule.isInitialized) return
        val dark = isNightMode()
        if (!force && lastNightMode == dark) return
        lastNightMode = dark
        capsule.background = glassCapsuleDrawable(dark)
        if (dark) {
            speedValue.setTextColor(Color.rgb(241, 245, 249))
            speedUnit.setTextColor(Color.argb(175, 203, 213, 225))
            speedPill.background = pillDrawable(Color.argb(46, 59, 130, 246), Color.argb(66, 96, 165, 250))
            slower.background = pillDrawable(Color.argb(36, 255, 255, 255), Color.argb(54, 148, 163, 184))
            faster.background = pillDrawable(Color.argb(36, 255, 255, 255), Color.argb(54, 148, 163, 184))
            slower.setColorFilter(Color.rgb(96, 165, 250))
            faster.setColorFilter(Color.rgb(96, 165, 250))
            close.background = pillDrawable(Color.argb(36, 255, 255, 255), Color.argb(54, 148, 163, 184))
            close.setColorFilter(Color.rgb(203, 213, 225))
        } else {
            speedValue.setTextColor(Color.rgb(15, 23, 42))
            speedUnit.setTextColor(Color.argb(150, 15, 23, 42))
            speedPill.background = pillDrawable(Color.argb(26, 10, 122, 255), Color.argb(34, 10, 122, 255))
            slower.background = pillDrawable(Color.argb(140, 255, 255, 255), Color.argb(70, 10, 122, 255))
            faster.background = pillDrawable(Color.argb(140, 255, 255, 255), Color.argb(70, 10, 122, 255))
            slower.setColorFilter(Color.rgb(10, 122, 255))
            faster.setColorFilter(Color.rgb(10, 122, 255))
            close.background = pillDrawable(Color.argb(140, 255, 255, 255), Color.argb(70, 10, 122, 255))
            close.setColorFilter(Color.rgb(100, 112, 130))
        }
        lastControlsKey = ""
        lastStateColor = 0
    }

    private fun iconButton(resource: Int, label: String, action: (() -> Unit)? = null) =
        ImageButton(this).apply {
            setImageResource(resource)
            scaleType = ImageView.ScaleType.CENTER
            contentDescription = label
            setPadding(dp(11), dp(11), dp(11), dp(11))
            background = pillDrawable(Color.argb(140, 255, 255, 255), Color.argb(70, 10, 122, 255))
            if (action != null) setOnClickListener { action() }
        }

    private fun bubbleDrawable(color: Int) = GradientDrawable(
        GradientDrawable.Orientation.TL_BR,
        intArrayOf(lighten(color, 0.18f), color),
    ).apply {
        shape = GradientDrawable.OVAL
        setStroke(dp(2), Color.argb(120, 255, 255, 255))
    }

    private fun glassCapsuleDrawable(dark: Boolean = isNightMode()) = GradientDrawable(
        GradientDrawable.Orientation.TL_BR,
        if (dark) {
            intArrayOf(Color.argb(236, 30, 34, 42), Color.argb(226, 19, 22, 29))
        } else {
            intArrayOf(Color.argb(240, 255, 255, 255), Color.argb(220, 236, 245, 255))
        },
    ).apply {
        cornerRadius = dp(30).toFloat()
        setStroke(dp(1), if (dark) Color.argb(72, 255, 255, 255) else Color.argb(170, 255, 255, 255))
    }

    private fun pillDrawable(color: Int, stroke: Int) = GradientDrawable().apply {
        setColor(color)
        cornerRadius = dp(22).toFloat()
        setStroke(dp(1), stroke)
    }

    private fun circleBackground(color: Int, radius: Int, stroke: Int) = GradientDrawable(
        GradientDrawable.Orientation.TL_BR,
        intArrayOf(lighten(color, 0.18f), color),
    ).apply {
        shape = GradientDrawable.OVAL
        setStroke(dp(1), stroke)
    }

    private fun lighten(color: Int, amount: Float): Int {
        val r = (Color.red(color) + (255 - Color.red(color)) * amount).toInt().coerceIn(0, 255)
        val g = (Color.green(color) + (255 - Color.green(color)) * amount).toInt().coerceIn(0, 255)
        val b = (Color.blue(color) + (255 - Color.blue(color)) * amount).toInt().coerceIn(0, 255)
        return Color.rgb(r, g, b)
    }

    // ==================== 拖动 / 贴边 ====================

    private fun dragPanel(view: View, event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                handler.removeCallbacks(hideRunnable)
                downX = event.rawX
                downY = event.rawY
                originX = params.x
                originY = params.y
                moved = false
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                val dx = event.rawX - downX
                val dy = event.rawY - downY
                if (kotlin.math.abs(dx) + kotlin.math.abs(dy) > dp(8)) moved = true
                if (moved) {
                    params.x = (originX + dx).toInt().coerceIn(
                        -dp(20),
                        resources.displayMetrics.widthPixels - dp(34),
                    )
                    params.y = (originY + dy).toInt().coerceIn(
                        dp(8),
                        resources.displayMetrics.heightPixels - dp(64),
                    )
                    updateWindow()
                }
                return true
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                if (moved) {
                    snapBubbleToEdge()
                    savePosition()
                    scheduleTuck()
                } else {
                    view.performClick()
                }
                return true
            }
        }
        return false
    }

    private fun snapBubbleToEdge() {
        val width = resources.displayMetrics.widthPixels
        nearLeft = params.x + bubbleSize / 2 < width / 2
        params.x = if (nearLeft) dp(4) else width - bubbleSize - dp(4)
        updateWindow()
    }

    private fun alignCapsuleToEdge() {
        val width = resources.displayMetrics.widthPixels
        val rootWidth = if (rootView.width > 0) rootView.width else capsule.width
        params.x = if (nearLeft) dp(6) else (width - rootWidth - dp(6)).coerceAtLeast(0)
        updateWindow()
    }

    private fun updateWindow() {
        if (attached) runCatching { manager.updateViewLayout(rootView, params) }
    }

    // ==================== 展开 / 收起动画 ====================

    private fun expand() {
        if (expanded) return
        handler.removeCallbacks(hideRunnable)
        expanded = true
        updateControls()
        bubble.animate().cancel()
        capsule.animate().cancel()
        // 先测量展开后的胶囊尺寸并对齐窗口位置，再从悬浮球位置做缩放 + 位移过渡，避免动画结束时窗口跳动。
        capsule.visibility = View.VISIBLE
        val spec = View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED)
        capsule.measure(spec, spec)
        val capsuleW = capsule.measuredWidth.coerceAtLeast(1)
        val capsuleH = capsule.measuredHeight.coerceAtLeast(1)
        val screenW = resources.displayMetrics.widthPixels
        val oldX = params.x
        val targetX = if (nearLeft) dp(6) else (screenW - capsuleW - dp(6)).coerceAtLeast(0)
        val maxY = (resources.displayMetrics.heightPixels - capsuleH - dp(12)).coerceAtLeast(dp(8))
        params.x = targetX
        params.y = params.y.coerceIn(dp(8), maxY)
        updateWindow()
        val startTx = (oldX + bubbleSize / 2f - targetX) - capsuleW / 2f
        capsule.alpha = 0f
        capsule.scaleX = 0.62f
        capsule.scaleY = 0.62f
        capsule.translationX = startTx
        capsule.animate()
            .alpha(1f)
            .scaleX(1f)
            .scaleY(1f)
            .translationX(0f)
            .setDuration(240)
            .setInterpolator(OvershootInterpolator(0.8f))
            .withEndAction {
                if (expanded) scheduleTuck()
            }
            .start()
        bubble.animate()
            .alpha(0f)
            .scaleX(0.6f)
            .scaleY(0.6f)
            .setDuration(100)
            .withEndAction { if (expanded) bubble.visibility = View.GONE }
            .start()
    }

    private fun collapse(animated: Boolean) {
        if (!expanded) return
        expanded = false
        handler.removeCallbacks(hideRunnable)
        capsule.animate().cancel()
        bubble.animate().cancel()
        val showBubble = {
            val screenW = resources.displayMetrics.widthPixels
            params.x = if (nearLeft) 0 else screenW - bubbleSize
            updateWindow()
            bubble.visibility = View.VISIBLE
            bubble.alpha = 0f
            bubble.scaleX = 0.6f
            bubble.scaleY = 0.6f
            bubble.animate()
                .alpha(1f)
                .scaleX(1f)
                .scaleY(1f)
                .setDuration(190)
                .setInterpolator(OvershootInterpolator(0.7f))
                .withEndAction {
                    if (!expanded) scheduleTuck()
                }
                .start()
        }
        if (!animated) {
            capsule.visibility = View.GONE
            showBubble()
            return
        }
        val screenW = resources.displayMetrics.widthPixels
        val capsuleW = (if (capsule.width > 0) capsule.width else capsule.measuredWidth).coerceAtLeast(1)
        val bubbleX = if (nearLeft) 0 else screenW - bubbleSize
        val tx = (bubbleX + bubbleSize / 2f) - (params.x + capsuleW / 2f)
        capsule.animate()
            .alpha(0f)
            .scaleX(0.84f)
            .scaleY(0.84f)
            .translationX(tx)
            .setDuration(130)
            .withEndAction {
                if (!expanded) {
                    capsule.translationX = 0f
                    capsule.visibility = View.GONE
                    showBubble()
                }
            }
            .start()
    }

    private fun scheduleTuck() {
        handler.removeCallbacks(hideRunnable)
        handler.postDelayed(hideRunnable, 2600)
    }

    private fun tuckToEdge() {
        if (expanded) {
            collapse(animated = true)
            return
        }
        val width = resources.displayMetrics.widthPixels
        params.x = if (nearLeft) -dp(24) else width - dp(30)
        updateWindow()
    }

    // ==================== 窗口挂载 ====================

    private fun updatePresentation() {
        if (!::rootView.isInitialized) return
        if (appForeground) {
            handler.removeCallbacks(hideRunnable)
            handler.removeCallbacks(refresh)
            rootView.animate().cancel()
            bubble.animate().cancel()
            capsule.animate().cancel()
            if (attached) runCatching { manager.removeView(rootView) }
            attached = false
            visible = false
            updateControls()
            return
        }
        if (!attached) {
            runCatching {
                if (expanded) {
                    bubble.visibility = View.GONE
                    capsule.visibility = View.VISIBLE
                    capsule.alpha = 1f
                    capsule.scaleX = 1f
                    capsule.scaleY = 1f
                    capsule.translationX = 0f
                } else {
                    capsule.visibility = View.GONE
                    bubble.visibility = View.VISIBLE
                    bubble.alpha = 1f
                    bubble.scaleX = 1f
                    bubble.scaleY = 1f
                }
                manager.addView(rootView, params)
                attached = true
                visible = true
                rootView.alpha = 0f
                rootView.animate().alpha(1f).setDuration(180).start()
                updateControls()
                handler.removeCallbacks(refresh)
                handler.post(refresh)
                rootView.post {
                    if (expanded) alignCapsuleToEdge() else snapBubbleToEdge()
                    scheduleTuck()
                }
            }.onFailure { stopSelf() }
        }
    }

    // ==================== 状态刷新 ====================

    private fun updateControls() {
        if (!::toggle.isInitialized) return
        val running = MockLocationEngine.get(this).active
        // 二段式启动切换与停止时用 Toast 告知当前阶段（后台没有界面文字）。
        if (attached) {
            val prevWaiting = lastWaitingRoute
            val prevRunning = lastRunning
            if (prevWaiting != null && prevRunning != null) {
                if (running && waitingRoute && !prevWaiting) {
                    Toast.makeText(this, "已在起点模拟位置，再次点击开始模拟路线", Toast.LENGTH_SHORT).show()
                } else if (running && prevWaiting && !waitingRoute && !paused) {
                    Toast.makeText(this, "已开始模拟路线", Toast.LENGTH_SHORT).show()
                } else if (!running && prevRunning) {
                    Toast.makeText(this, "模拟已停止", Toast.LENGTH_SHORT).show()
                }
            }
            lastWaitingRoute = waitingRoute
            lastRunning = running
        } else {
            lastWaitingRoute = null
            lastRunning = null
        }
        val stateColor = when {
            !running -> BLUE
            waitingRoute -> GREEN
            paused -> AMBER
            else -> BLUE
        }
        val speedText = String.format(Locale.US, "%.0f", speedKmh)
        val key = "$running|$waitingRoute|$paused|$stateColor|$speedText"
        if (key == lastControlsKey) return
        lastControlsKey = key
        if (stateColor != lastStateColor) {
            lastStateColor = stateColor
            val dark = isNightMode()
            bubble.background = bubbleDrawable(stateColor)
            toggle.background = circleBackground(stateColor, dp(23), Color.argb(120, 255, 255, 255))
            stop.background = if (dark) {
                pillDrawable(
                    if (running) Color.argb(95, 239, 68, 68) else Color.argb(36, 255, 255, 255),
                    if (running) Color.argb(110, 248, 113, 113) else Color.argb(54, 148, 163, 184),
                )
            } else {
                pillDrawable(
                    if (running) Color.argb(230, 254, 226, 226) else Color.argb(140, 255, 255, 255),
                    if (running) Color.argb(60, 239, 68, 68) else Color.argb(70, 10, 122, 255),
                )
            }
        }
        toggle.setImageResource(
            when {
                !running || waitingRoute -> R.drawable.ic_overlay_play
                paused -> R.drawable.ic_overlay_resume
                else -> R.drawable.ic_overlay_pause
            },
        )
        toggle.contentDescription = when {
            !running -> "模拟位置"
            waitingRoute -> "模拟路线"
            paused -> "继续模拟"
            else -> "暂停模拟"
        }
        stop.visibility = if (running) View.VISIBLE else View.GONE
        if (speedValue.text.toString() != speedText) speedValue.text = speedText
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        applyThemeColors()
        updateControls()
        if (!::params.isInitialized || !attached) return
        // 旋转、折叠屏展开或分屏尺寸变化后把悬浮窗重新收回可见区域。
        val w = resources.displayMetrics.widthPixels
        val h = resources.displayMetrics.heightPixels
        val height = if (expanded) capsule.height.coerceAtLeast(bubbleSize) else bubbleSize
        params.y = params.y.coerceIn(dp(8), (h - height - dp(16)).coerceAtLeast(dp(8)))
        if (expanded) {
            alignCapsuleToEdge()
        } else {
            params.x = if (nearLeft) dp(4) else (w - bubbleSize - dp(4)).coerceAtLeast(dp(4))
            updateWindow()
        }
        handler.removeCallbacks(hideRunnable)
        scheduleTuck()
    }

    override fun onBind(intent: Intent?): IBinder? = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int) = START_NOT_STICKY

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        runCatching { unregisterReceiver(visibilityReceiver) }
        if (::rootView.isInitialized) {
            rootView.animate().cancel()
            bubble.animate().cancel()
            capsule.animate().cancel()
            if (attached) runCatching { manager.removeView(rootView) }
        }
        attached = false
        visible = false
        serviceRunning = false
        waitingRoute = false
        paused = false
        setEnabled(this, false)
        sendBroadcast(Intent(CHANGED).setPackage(packageName))
        super.onDestroy()
    }
}
