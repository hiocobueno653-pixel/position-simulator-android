package com.positionsimulator.native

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
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.ImageButton
import android.widget.ImageView
import android.widget.LinearLayout
import com.positionsimulator.MainActivity
import com.positionsimulator.R

/** User controlled icon-only start/pause/stop panel. */
class OverlayControlService : Service() {
    companion object {
        const val CHANGED = "com.positionsimulator.OVERLAY_CHANGED"
        const val START = "com.positionsimulator.START"
        private const val APP_VISIBILITY = "com.positionsimulator.APP_VISIBILITY"

        @Volatile
        var visible = false
            private set

        @Volatile
        var serviceRunning = false
            private set

        @Volatile
        var paused = false

        @Volatile
        private var appForeground = false

        fun enabled(context: Context) = context.getSharedPreferences(
            "overlay_controls",
            Context.MODE_PRIVATE,
        ).getBoolean("enabled", false)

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
    private var panel: LinearLayout? = null
    private lateinit var handle: ImageButton
    private lateinit var toggle: ImageButton
    private lateinit var stop: ImageButton
    private lateinit var close: ImageButton
    private var attached = false
    private var expanded = false
    private var nearLeft = false
    private var moved = false
    private var downX = 0f
    private var downY = 0f
    private var originX = 0
    private var originY = 0

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    private val hideRunnable = Runnable { tuckToEdge() }
    private val visibilityReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            appForeground = intent.getBooleanExtra("foreground", false)
            updatePresentation()
        }
    }
    private val refresh = object : Runnable {
        override fun run() {
            if (!Settings.canDrawOverlays(this@OverlayControlService)) {
                stopSelf()
                return
            }
            updateControls()
            handler.postDelayed(this, 600)
        }
    }

    override fun onCreate() {
        super.onCreate()
        serviceRunning = true
        startOverlayForegroundNotification()
        if (!Settings.canDrawOverlays(this)) {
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
        params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = resources.displayMetrics.widthPixels - dp(70)
            y = dp(180)
        }
        createPanel()
        val filter = IntentFilter(APP_VISIBILITY)
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(visibilityReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(visibilityReceiver, filter)
        }
        getSharedPreferences("overlay_controls", MODE_PRIVATE).edit()
            .putBoolean("enabled", true).apply()
        updatePresentation()
        handler.post(refresh)
        sendBroadcast(Intent(CHANGED).setPackage(packageName))
    }

    private fun startOverlayForegroundNotification() {
        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        manager.createNotificationChannel(
            NotificationChannel(
                "position_overlay",
                "悬浮定位控制",
                NotificationManager.IMPORTANCE_LOW,
            ),
        )
        val open = PendingIntent.getActivity(
            this,
            2,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val notification = Notification.Builder(this, "position_overlay")
            .setContentTitle("位置模拟 · 悬浮控制已开启")
            .setContentText("悬浮图标可开始、暂停或停止模拟")
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setContentIntent(open)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(4097, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(4097, notification)
        }
    }

    private fun createPanel() {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(dp(4), dp(4), dp(4), dp(4))
            elevation = dp(10).toFloat()
            background = roundedBackground(Color.argb(245, 250, 252, 255), dp(26))
            contentDescription = "位置模拟悬浮控制"
        }
        handle = iconButton(R.drawable.ic_overlay_pin, "展开或收起悬浮控制").apply {
            background = roundedBackground(Color.rgb(8, 120, 249), dp(23))
            setOnTouchListener(::dragPanel)
            setOnClickListener {
                if (expanded) collapseAndTuck() else expand()
            }
        }
        toggle = iconButton(R.drawable.ic_overlay_play, "开始模拟") {
            val engine = MockLocationEngine.get(this)
            val action = if (engine.active) LocationKeepAliveService.TOGGLE else START
            sendBroadcast(Intent(action).setPackage(packageName))
            scheduleTuck()
        }
        stop = iconButton(R.drawable.ic_overlay_stop, "停止模拟") {
            MockLocationEngine.get(this).stop()
            sendBroadcast(Intent(LocationKeepAliveService.STOP).setPackage(packageName))
            stopService(Intent(this, LocationKeepAliveService::class.java))
            collapseAndTuck()
        }
        close = iconButton(R.drawable.ic_overlay_close, "关闭悬浮控制") {
            stopSelf()
        }
        root.addView(handle, LinearLayout.LayoutParams(dp(48), dp(48)))
        root.addView(toggle, controlLayout())
        root.addView(stop, controlLayout())
        root.addView(close, controlLayout())
        panel = root
        updateControls()
    }

    private fun iconButton(resource: Int, label: String, action: (() -> Unit)? = null) =
        ImageButton(this).apply {
            setImageResource(resource)
            scaleType = ImageView.ScaleType.CENTER
            contentDescription = label
            setPadding(dp(12), dp(12), dp(12), dp(12))
            background = roundedBackground(Color.rgb(238, 244, 252), dp(22))
            if (action != null) setOnClickListener { action() }
        }

    private fun controlLayout() = LinearLayout.LayoutParams(dp(44), dp(48)).apply {
        marginStart = dp(3)
    }

    private fun roundedBackground(color: Int, radius: Int) = GradientDrawable().apply {
        setColor(color)
        cornerRadius = radius.toFloat()
        setStroke(dp(1), Color.argb(42, 50, 87, 128))
    }

    private fun dragPanel(view: View, event: MotionEvent): Boolean {
        val root = panel ?: return false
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
                    params.x = originX + dx.toInt()
                    params.y = (originY + dy).toInt().coerceIn(
                        dp(8),
                        resources.displayMetrics.heightPixels - dp(64),
                    )
                    if (attached) runCatching { manager.updateViewLayout(root, params) }
                }
                return true
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                if (moved) {
                    snapToEdge()
                    scheduleTuck()
                } else {
                    view.performClick()
                }
                return true
            }
        }
        return false
    }

    private fun snapToEdge() {
        val root = panel ?: return
        nearLeft = params.x + root.width / 2 < resources.displayMetrics.widthPixels / 2
        params.x = if (nearLeft) 0 else resources.displayMetrics.widthPixels - root.width
        params.x = params.x.coerceAtLeast(0)
        if (attached) runCatching { manager.updateViewLayout(root, params) }
    }

    private fun expand() {
        handler.removeCallbacks(hideRunnable)
        expanded = true
        toggle.visibility = View.VISIBLE
        stop.visibility = if (MockLocationEngine.get(this).active) View.VISIBLE else View.GONE
        close.visibility = View.VISIBLE
        panel?.post {
            alignToEdge()
            updateWindow()
            scheduleTuck()
        }
    }

    private fun collapseAndTuck() {
        expanded = false
        toggle.visibility = View.GONE
        stop.visibility = View.GONE
        close.visibility = View.GONE
        panel?.post {
            alignToEdge()
            updateWindow()
            tuckToEdge()
        }
    }

    private fun scheduleTuck() {
        handler.removeCallbacks(hideRunnable)
        handler.postDelayed(hideRunnable, 2200)
    }

    private fun tuckToEdge() {
        val root = panel ?: return
        if (expanded) {
            expanded = false
            toggle.visibility = View.GONE
            stop.visibility = View.GONE
            close.visibility = View.GONE
            root.post { tuckToEdge() }
            return
        }
        val width = resources.displayMetrics.widthPixels
        params.x = if (nearLeft) -dp(28) else width - dp(22)
        updateWindow()
    }

    private fun alignToEdge() {
        val root = panel ?: return
        params.x = if (nearLeft) 0 else resources.displayMetrics.widthPixels - root.width
        params.x = params.x.coerceAtLeast(0)
    }

    private fun updateWindow() {
        panel?.let { if (attached) runCatching { manager.updateViewLayout(it, params) } }
    }

    private fun updatePresentation() {
        val root = panel ?: return
        if (appForeground) {
            handler.removeCallbacks(hideRunnable)
            if (attached) runCatching { manager.removeView(root) }
            attached = false
            visible = false
            return
        }
        if (!attached) {
            runCatching {
                manager.addView(root, params)
                attached = true
                visible = true
                if (expanded) scheduleTuck()
            }.onFailure { stopSelf() }
        }
    }

    private fun updateControls() {
        if (!::toggle.isInitialized) return
        val running = MockLocationEngine.get(this).active
        toggle.setImageResource(
            if (!running) R.drawable.ic_overlay_play
            else if (paused) R.drawable.ic_overlay_resume
            else R.drawable.ic_overlay_pause,
        )
        toggle.contentDescription = if (!running) "开始模拟" else if (paused) "继续模拟" else "暂停模拟"
        if (expanded) stop.visibility = if (running) View.VISIBLE else View.GONE
        if (attached) panel?.let { runCatching { manager.updateViewLayout(it, params) } }
    }

    override fun onBind(intent: Intent?): IBinder? = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int) = START_NOT_STICKY

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        runCatching { unregisterReceiver(visibilityReceiver) }
        panel?.let { if (attached) runCatching { manager.removeView(it) } }
        panel = null
        attached = false
        visible = false
        serviceRunning = false
        getSharedPreferences("overlay_controls", MODE_PRIVATE).edit()
            .putBoolean("enabled", false).apply()
        sendBroadcast(Intent(CHANGED).setPackage(packageName))
        super.onDestroy()
    }
}
