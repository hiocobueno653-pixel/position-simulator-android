package com.tinghai.campusrun.native

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/** 前台服务：Flutter UI 负责算轨迹，这个服务只负责让进程在后台活着。 */
class LocationKeepAliveService : Service() {
    companion object {
        const val CHANNEL = "position_run_flutter"
        const val NOTIF_ID = 4096
    }

    private var wake: PowerManager.WakeLock? = null

    override fun onCreate() {
        super.onCreate()
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) nm.createNotificationChannel(NotificationChannel(CHANNEL, "位置模拟运行状态", NotificationManager.IMPORTANCE_LOW))
        val n: Notification = if (Build.VERSION.SDK_INT >= 26)
            Notification.Builder(this, CHANNEL).setContentTitle("位置模拟 · 运行中").setContentText("Flutter 引擎正在输出模拟位置").setSmallIcon(android.R.drawable.ic_menu_mylocation).setOngoing(true).build()
        else @Suppress("DEPRECATION") Notification.Builder(this).setContentTitle("位置模拟 · 运行中").setContentText("Flutter 引擎正在输出模拟位置").setSmallIcon(android.R.drawable.ic_menu_mylocation).setOngoing(true).build()
        startForeground(NOTIF_ID, n)
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wake = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "position_simulator:run").apply { setReferenceCounted(false); acquire(60 * 60 * 1000L) }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int = START_STICKY
    override fun onBind(intent: Intent?): IBinder? = null
    override fun onDestroy() {
        wake?.let { if (it.isHeld) it.release() }
        super.onDestroy()
    }
}
