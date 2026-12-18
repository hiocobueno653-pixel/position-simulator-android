package com.tinghai.campusrun.native

import android.app.*
import android.content.*
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.*
import android.provider.Settings
import android.view.*
import android.widget.*
import com.tinghai.campusrun.MainActivity
import com.tinghai.campusrun.R

/** User-controlled floating start/pause/stop panel; no location is started by granting permission. */
class OverlayControlService:Service() {
    companion object {
        const val CHANGED="com.tinghai.campusrun.OVERLAY_CHANGED"
        const val START="com.tinghai.campusrun.START"
        @Volatile var visible=false
            private set
        @Volatile var paused=false
        fun enabled(context:Context)=context.getSharedPreferences("overlay_controls",MODE_PRIVATE).getBoolean("enabled",false)
        fun show(context:Context) {val i=Intent(context,OverlayControlService::class.java);if(Build.VERSION.SDK_INT>=26) context.startForegroundService(i) else context.startService(i)}
    }
    private val handler=Handler(Looper.getMainLooper())
    private lateinit var manager:WindowManager
    private var panel:LinearLayout?=null
    private lateinit var toggle:Button
    private lateinit var stop:Button
    private lateinit var params:WindowManager.LayoutParams
    private fun dp(v:Int)=(v*resources.displayMetrics.density).toInt()
    private val refresh=object:Runnable {override fun run(){if(!Settings.canDrawOverlays(this@OverlayControlService)){stopSelf();return};update();handler.postDelayed(this,400)}}
    override fun onCreate() {
        super.onCreate()
        val nm=getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        nm.createNotificationChannel(NotificationChannel("position_overlay","悬浮定位控制",NotificationManager.IMPORTANCE_LOW))
        val open=PendingIntent.getActivity(this,2,Intent(this,MainActivity::class.java),PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val notification=Notification.Builder(this,"position_overlay").setContentTitle("位置模拟 · 悬浮控制已开启").setContentText("可在悬浮窗中开始、暂停或停止模拟").setSmallIcon(android.R.drawable.ic_menu_mylocation).setContentIntent(open).setOngoing(true).build()
        if(Build.VERSION.SDK_INT>=34) startForeground(4097,notification,ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE) else startForeground(4097,notification)
        if(!Settings.canDrawOverlays(this)) {stopSelf();return}
        manager=getSystemService(WINDOW_SERVICE) as WindowManager
        params=WindowManager.LayoutParams(-2,-2,WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,PixelFormat.TRANSLUCENT).apply{gravity=Gravity.TOP or Gravity.START;x=dp(8);y=dp(160)}
        val row=LinearLayout(this).apply{orientation=LinearLayout.HORIZONTAL;gravity=Gravity.CENTER_VERTICAL;setPadding(dp(5),dp(3),dp(5),dp(3));elevation=dp(8).toFloat();contentDescription="位置模拟悬浮控制";background=GradientDrawable().apply{setColor(Color.rgb(248,250,253));cornerRadius=dp(24).toFloat();setStroke(dp(1),Color.rgb(215,228,244))}}
        val handle=ImageView(this).apply{setImageResource(R.drawable.ic_overlay_drag);scaleType=ImageView.ScaleType.CENTER;contentDescription="拖动悬浮窗"}
        var downX=0f;var downY=0f;var oldX=0;var oldY=0
        handle.setOnTouchListener{_,event->when(event.actionMasked){MotionEvent.ACTION_DOWN->{downX=event.rawX;downY=event.rawY;oldX=params.x;oldY=params.y};MotionEvent.ACTION_MOVE->{params.x=(oldX+event.rawX-downX).toInt().coerceIn(0,(resources.displayMetrics.widthPixels-row.width).coerceAtLeast(0));params.y=(oldY+event.rawY-downY).toInt().coerceIn(0,(resources.displayMetrics.heightPixels-row.height).coerceAtLeast(0));runCatching{manager.updateViewLayout(row,params)}}};true}
        row.addView(handle,LinearLayout.LayoutParams(dp(26),dp(42)))
        toggle=Button(this).apply{textSize=13f;setTextColor(Color.rgb(0,92,204));setPadding(dp(3),0,dp(3),0);minWidth=0;minimumWidth=0;compoundDrawablePadding=dp(3);background=GradientDrawable().apply{setColor(Color.rgb(232,242,255));cornerRadius=dp(19).toFloat()};setOnClickListener{
            if(MockLocationEngine.get(this@OverlayControlService).active) sendBroadcast(Intent(LocationKeepAliveService.TOGGLE).setPackage(packageName))
            else sendBroadcast(Intent(START).setPackage(packageName))
        }}
        row.addView(toggle,LinearLayout.LayoutParams(dp(88),dp(40)))
        stop=Button(this).apply{text="停止";contentDescription="悬浮停止";textSize=13f;setTextColor(Color.rgb(190,48,48));setPadding(dp(2),0,dp(2),0);minWidth=0;minimumWidth=0;compoundDrawablePadding=dp(2);background=GradientDrawable().apply{setColor(Color.rgb(255,239,239));cornerRadius=dp(18).toFloat()};setOnClickListener{MockLocationEngine.get(this@OverlayControlService).stop();sendBroadcast(Intent(LocationKeepAliveService.STOP).setPackage(packageName));stopService(Intent(this@OverlayControlService,LocationKeepAliveService::class.java));update()}}
        row.addView(stop,LinearLayout.LayoutParams(dp(50),dp(42)))
        val close=ImageButton(this).apply{setImageResource(R.drawable.ic_overlay_close);scaleType=ImageView.ScaleType.CENTER;contentDescription="关闭悬浮窗";background=GradientDrawable().apply{setColor(Color.TRANSPARENT);cornerRadius=dp(16).toFloat()};setOnClickListener{stopSelf()}}
        row.addView(close,LinearLayout.LayoutParams(dp(32),dp(42)))
        try {manager.addView(row,params);panel=row;visible=true;getSharedPreferences("overlay_controls",MODE_PRIVATE).edit().putBoolean("enabled",true).apply();sendBroadcast(Intent(CHANGED).setPackage(packageName));handler.post(refresh)} catch(_:Exception){stopSelf()}
    }
    private fun update(){val running=MockLocationEngine.get(this).active;toggle.text=if(!running)"开始模拟" else if(paused)"继续" else "暂停";toggle.setCompoundDrawablesWithIntrinsicBounds(if(!running)R.drawable.ic_overlay_play else if(paused)R.drawable.ic_overlay_resume else R.drawable.ic_overlay_pause,0,0,0);toggle.contentDescription=if(!running)"悬浮开始模拟" else if(paused)"悬浮继续" else "悬浮暂停";stop.setCompoundDrawablesWithIntrinsicBounds(R.drawable.ic_overlay_stop,0,0,0);stop.visibility=if(running) View.VISIBLE else View.GONE}
    override fun onBind(intent:Intent?):IBinder?=null
    override fun onStartCommand(intent:Intent?,flags:Int,startId:Int)=START_NOT_STICKY
    override fun onDestroy(){handler.removeCallbacksAndMessages(null);panel?.let{runCatching{manager.removeView(it)}};panel=null;visible=false;getSharedPreferences("overlay_controls",MODE_PRIVATE).edit().putBoolean("enabled",false).apply();sendBroadcast(Intent(CHANGED).setPackage(packageName));super.onDestroy()}
}
