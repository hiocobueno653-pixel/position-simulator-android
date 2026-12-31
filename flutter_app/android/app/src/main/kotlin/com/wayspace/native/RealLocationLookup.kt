package com.wayspace.native

import android.app.Activity
import android.Manifest
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel

/** One-shot system fix. Cached and streamed mock locations are explicitly rejected. */
class RealLocationLookup(private val activity:Activity) {
    private val manager=activity.getSystemService(Activity.LOCATION_SERVICE) as LocationManager
    private val handler=Handler(Looper.getMainLooper())
    private var pending:MethodChannel.Result?=null
    private var listener:LocationListener?=null
    private fun real(l:Location)=!(if(Build.VERSION.SDK_INT>=31) l.isMock else @Suppress("DEPRECATION") l.isFromMockProvider) && l.hasAccuracy()
    private fun fresh(l:Location)=System.currentTimeMillis()-l.time in 0..15000
    fun cancel() {listener?.let {runCatching{manager.removeUpdates(it)}};listener=null;handler.removeCallbacksAndMessages(null);val r=pending;pending=null;r?.success(null)}
    fun locate(result:MethodChannel.Result) {
        cancel()
        check(!MockLocationEngine.get(activity).active) {"请先停止模拟，再获取真实位置"}
        check(activity.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)==PackageManager.PERMISSION_GRANTED) {"请先允许精确定位权限"}
        val providers=manager.getProviders(true).filter{it=="gps"||it=="network"||it=="fused"}
        check(providers.isNotEmpty()) {"系统定位已关闭，请在系统设置中开启"}
        val cached=providers.mapNotNull {runCatching{manager.getLastKnownLocation(it)}.getOrNull()}.filter{real(it)&&fresh(it)}.minByOrNull{it.accuracy}
        pending=result
        if(cached!=null) {finish(cached);return}
        val observer=object:LocationListener {
            // 部分 ROM 注册监听后会立即回放旧缓存位置：与缓存分支一致，拒绝过期的回放坐标。
            override fun onLocationChanged(location:Location) {if(real(location)&&fresh(location)) finish(location)}
            override fun onProviderEnabled(provider:String)=Unit
            override fun onProviderDisabled(provider:String)=Unit
            @Deprecated("Legacy location callback") override fun onStatusChanged(provider:String?,status:Int,extras:Bundle?)=Unit
        }
        listener=observer
        try {providers.forEach{manager.requestLocationUpdates(it,500L,0f,observer,Looper.getMainLooper())}} catch(e:Exception){pending=null;cancel();throw e}
        handler.postDelayed({val r=pending;pending=null;listener?.let{runCatching{manager.removeUpdates(it)}};listener=null;r?.error("REAL_LOCATION_TIMEOUT","未获取到真实位置，请检查系统定位或到开阔处重试",null)},15000)
    }
    private fun finish(location:Location) {
        val r=pending?:return;pending=null
        listener?.let{runCatching{manager.removeUpdates(it)}};listener=null;handler.removeCallbacksAndMessages(null)
        r.success(mapOf("lat" to location.latitude,"lng" to location.longitude,"altitude" to if(location.hasAltitude()) location.altitude else null,"accuracy" to location.accuracy.toDouble(),"provider" to location.provider))
    }
}
