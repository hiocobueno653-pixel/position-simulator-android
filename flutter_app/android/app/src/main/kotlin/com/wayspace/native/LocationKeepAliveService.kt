package com.wayspace.native

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.PowerManager
import com.wayspace.MainActivity
import com.wayspace.R

/** 前台定位服务：在独立工作线程持续向系统 TestProvider 投递位置，切到后台同样保持生效。 */
class LocationKeepAliveService : Service() {
    companion object {
        const val CHANNEL = "position_run_flutter"
        const val NOTIF_ID = 4096
        const val STOP = "com.wayspace.STOP"
        const val TOGGLE = "com.wayspace.TOGGLE"

        @Volatile var running: Boolean = false

        private var startCallback: ((Boolean, String?) -> Unit)? = null

        /** 等待本次 startForegroundService 的真实初始化结果（成功进入前台 / 失败原因）。 */
        @Synchronized fun awaitStart(callback: (Boolean, String?) -> Unit) {
            startCallback = callback
        }

        @Synchronized fun clearStartCallback() {
            startCallback = null
        }

        @Synchronized fun deliverStart(ok: Boolean, error: String? = null) {
            val callback = startCallback
            startCallback = null
            callback?.invoke(ok, error)
        }
    }

    private var wake: PowerManager.WakeLock? = null
    private var serviceStarted = false
    private var inactivePulses = 0
    private val worker = HandlerThread("location-keepalive").apply { start() }
    private val handler = Handler(worker.looper)

    private val pulse = object : Runnable {
        override fun run() {
            val engine = MockLocationEngine.get(this@LocationKeepAliveService)
            engine.maintain()
            // 引擎已停止（被停止模拟/回滚/权限撤销）连续若干周期后自行退出，不依赖是否推送过首个点。
            if (!engine.active) {
                inactivePulses++
                if (inactivePulses >= 3) {
                    stopSelf()
                    return
                }
            } else {
                inactivePulses = 0
            }
            handler.postDelayed(this, 250)
        }
    }

    private val renew = object : Runnable {
        override fun run() {
            wake?.let {
                if (it.isHeld) it.release()
                it.acquire(60 * 60 * 1000L)
            }
            handler.postDelayed(this, 50 * 60 * 1000L)
        }
    }

    // 通知栏“停止”先交给 Dart 有序收尾（保存记录、移除模拟提供器）；超时未响应再兜底强停。
    private val forceStop = object : Runnable {
        override fun run() {
            val engine = MockLocationEngine.get(this@LocationKeepAliveService)
            engine.stop()
            stopSelf()
        }
    }

    override fun onCreate() {
        super.onCreate()
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "WaySpace 运行状态", NotificationManager.IMPORTANCE_LOW),
            )
        }
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        fun action(name: String, id: Int) = PendingIntent.getService(
            this,
            id,
            Intent(this, LocationKeepAliveService::class.java).setAction(name),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val n = builder
            .setContentTitle("WaySpace · 运行中")
            .setContentText("后台持续模拟定位中，点按返回应用或使用下方控制")
            .setSmallIcon(R.drawable.ic_notification)
            .setOngoing(true)
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(null, "开始／暂停", action(TOGGLE, 1)).build())
            .addAction(Notification.Action.Builder(null, "停止", action(STOP, 2)).build())
            .build()
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            } else {
                startForeground(NOTIF_ID, n)
            }
        } catch (e: Exception) {
            // 定位权限被收回或系统禁止后台启动前台服务：明确回报失败原因，由 Dart 回滚并提示用户。
            val restricted = e is SecurityException ||
                e.javaClass.simpleName.contains("ForegroundServiceStartNotAllowed")
            val message = if (restricted) {
                "系统限制在后台启动定位服务，请回到应用内再试"
            } else {
                "无法启动后台定位服务，请检查定位权限后重试"
            }
            stopSelf()
            deliverStart(false, message)
            return
        }
        serviceStarted = true
        running = true
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wake = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "wayspace:run").apply {
            setReferenceCounted(false)
            acquire(60 * 60 * 1000L)
        }
        handler.postDelayed(renew, 50 * 60 * 1000L)
        handler.postDelayed(pulse, 250)
        // 前台通知、WakeLock 与工作线程均已就绪，通知等待中的 Dart 调用成功。
        deliverStart(true)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        if (action == TOGGLE || action == STOP) {
            sendBroadcast(Intent(action).setPackage(packageName))
        }
        if (action == STOP) {
            // 不在这里直接 stop 引擎：否则下一帧 Dart 推送会因引擎已停而把记录原因误写成“模拟定位中断”。
            handler.removeCallbacks(forceStop)
            handler.postDelayed(forceStop, 1500)
        }
        // 服务已在运行时的重复 startKeepAlive 立即确认成功。
        if (running) deliverStart(true)
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        running = false
        handler.removeCallbacksAndMessages(null)
        worker.quitSafely()
        // 只有成功进入前台的会话才在销毁时停止共享引擎；启动失败（如前台限制）时由 Dart 负责回滚，
        // 避免把刚安装好的 TestProvider 误停。
        if (serviceStarted) MockLocationEngine.get(this).stop()
        serviceStarted = false
        wake?.let { if (it.isHeld) it.release() }
        deliverStart(false, "后台定位服务已停止")
        super.onDestroy()
    }
}
