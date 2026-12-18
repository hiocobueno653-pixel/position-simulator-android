package com.positionsimulator.native

import android.app.AppOpsManager
import android.content.Context
import android.location.Criteria
import android.location.Location
import android.location.LocationManager
import android.location.provider.ProviderProperties
import android.os.Build
import android.os.SystemClock

/**
 * Android 标准 TestProvider 定位注入（Flutter 平台侧）。
 *
 * 5.0 修复要点：
 *  - 同时安装 gps / network / fused 以及厂商 getAllProviders() 中可写的同类通道；
 *  - addTestProvider 后补 setTestProviderStatus(AVAILABLE)，让监听者立即收到首个点；
 *  - 每次 push 后回读 getLastKnownLocation，记录 lastPushedAt/lastReadback 供 UI 诊断；
 *  - 权限被撤销时不吞异常，回传明确错误给 Flutter。
 */
class MockLocationEngine(private val ctx: Context) {
    companion object {
        @Volatile private var shared:MockLocationEngine?=null
        fun get(ctx:Context):MockLocationEngine=shared?:synchronized(this){shared?:MockLocationEngine(ctx.applicationContext).also{shared=it}}
    }
    private data class Sample(val lat:Double,val lng:Double,val altitude:Double,val accuracy:Double,val speed:Double,val bearing:Double,val vertical:Double)
    @Volatile private var sample:Sample?=null
    @Volatile var lastSampleAt:Long=0
        private set
    private val lm = ctx.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    private val appOps = ctx.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager

    @Volatile var active: Boolean = false
        private set
    var lastError: String? = null
    var lastWarning: String? = null
    @Volatile var lastPushedAt: Long = 0
    var lastReadback: String = ""
    @Volatile var lastReadbackSpeed: Double? = null
        private set
    @Volatile var lastReadbackHasSpeed: Boolean = false
        private set
    var lastDelivered: Int = 0
    var lastReadbackAltitude: Double? = null
        private set
    val installed = linkedSetOf<String>()

    private fun providerCandidates(): List<String> {
        val out = linkedSetOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
        if (Build.VERSION.SDK_INT >= 31) out.add(LocationManager.FUSED_PROVIDER)
        try {
            val all = if (Build.VERSION.SDK_INT >= 31) lm.allProviders else lm.getProviders(true)
            for (p in all ?: emptyList()) {
                if (p.contains("gps", true) || p.contains("network", true) || p.contains("fused", true)) out.add(p)
            }
        } catch (_: Exception) {}
        return out.toList()
    }

    fun isMockLocationApp(): Boolean = try {
        appOps.checkOpNoThrow("android:mock_location", android.os.Process.myUid(), ctx.packageName) == AppOpsManager.MODE_ALLOWED
    } catch (_: Exception) { false }

    @Synchronized fun clearStaleProviders() {
        if (active || !isMockLocationApp()) return
        for (p in providerCandidates()) runCatching { lm.removeTestProvider(p) }
        installed.clear()
    }

    @Synchronized fun start(): Boolean {
        if (active) return true
        if (!isMockLocationApp()) {
            lastError = "请在开发者选项中将位置模拟设为模拟位置信息应用"
            return false
        }
        clearStaleProviders()
        lastWarning = null
        for (p in providerCandidates()) {
            try {
                if (Build.VERSION.SDK_INT >= 31) {
                    lm.addTestProvider(
                        p,
                        ProviderProperties.Builder()
                            .setHasAltitudeSupport(true).setHasSpeedSupport(true).setHasBearingSupport(true)
                            .setPowerUsage(ProviderProperties.POWER_USAGE_LOW)
                            .setAccuracy(ProviderProperties.ACCURACY_FINE).build()
                    )
                } else {
                    @Suppress("DEPRECATION", "WrongConstant")
                    lm.addTestProvider(p, false, false, false, false, true, true, true, Criteria.POWER_LOW, Criteria.ACCURACY_FINE)
                }
                installed.add(p)
                lm.setTestProviderEnabled(p, true)
                if (Build.VERSION.SDK_INT >= 31) {
                    runCatching { lm.setTestProviderStatus(p, android.location.LocationProvider.AVAILABLE, null, SystemClock.elapsedRealtime()) }
                } else {
                    @Suppress("DEPRECATION")
                    runCatching { lm.setTestProviderStatus(p, android.location.LocationProvider.AVAILABLE, null, SystemClock.elapsedRealtime()) }
                }
            } catch (e: SecurityException) {
                lastError = "未将本应用设为模拟位置信息应用：${e.message}"
                stop()
                return false
            } catch (e: Exception) {
                installed.remove(p)
                runCatching { lm.removeTestProvider(p) }
                lastWarning = "$p 通道不可用：${e.message}"
            }
        }
        if (installed.isEmpty()) { lastError = "当前系统没有可用的模拟定位通道"; return false }
        active = true
        lastError = null
        return true
    }

    @Synchronized fun push(
        lat: Double, lng: Double, altitude: Double, accuracy: Double,
        speed: Double, bearing: Double, accuracyVertical: Double
    ): Boolean {
        if(!active) return false
        sample=Sample(lat,lng,altitude,accuracy,speed,bearing,accuracyVertical)
        lastSampleAt=SystemClock.elapsedRealtime()
        return publish(lat,lng,altitude,accuracy,speed,bearing,accuracyVertical)
    }
    @Synchronized fun maintain() {
        if(!active || System.currentTimeMillis()-lastPushedAt<200) return
        val s=sample?:return
        val age=(SystemClock.elapsedRealtime()-lastSampleAt).coerceAtLeast(0L)
        if(age<=750) {
            publish(s.lat,s.lng,s.altitude,s.accuracy,s.speed,s.bearing,s.vertical)
            return
        }

        // Flutter's UI isolate may stop producing timer ticks while its Activity is
        // backgrounded. Keep the foreground location service moving from the last
        // known velocity until fresh route samples arrive again.
        val seconds=age/1000.0
        val distance=s.speed.coerceAtLeast(0.0)*seconds
        val radians=Math.toRadians(s.bearing)
        val north=distance*kotlin.math.cos(radians)
        val east=distance*kotlin.math.sin(radians)
        val lat=s.lat+north/111_111.0
        val cosLat=kotlin.math.cos(Math.toRadians(s.lat)).coerceAtLeast(1e-6)
        val lng=s.lng+east/(111_111.0*cosLat)
        publish(lat.coerceIn(-90.0,90.0),(((lng+180.0)%360.0+360.0)%360.0)-180.0,s.altitude,s.accuracy,s.speed,s.bearing,s.vertical)
    }
    private fun publish(lat:Double,lng:Double,altitude:Double,accuracy:Double,speed:Double,bearing:Double,accuracyVertical:Double):Boolean {
        if (!active) return false
        val enabled=if(Build.VERSION.SDK_INT>=28) lm.isLocationEnabled else lm.isProviderEnabled("gps")
        if(!enabled) {lastError="系统定位已关闭";stop();return false}
        if (!lat.isFinite() || !lng.isFinite() || lat !in -90.0..90.0 || lng !in -180.0..180.0) {
            lastError = "拒绝输出无效位置数据"; stop(); return false
        }
        var delivered = 0
        for (p in installed.toList()) {
            try {
                val l = Location(p)
                l.latitude = lat; l.longitude = lng; l.altitude = altitude
                l.accuracy = accuracy.toFloat(); l.speed = speed.coerceAtLeast(0.0).toFloat()
                l.bearing = ((bearing % 360 + 360) % 360).toFloat()
                l.time = System.currentTimeMillis()
                l.elapsedRealtimeNanos = SystemClock.elapsedRealtimeNanos()
                l.verticalAccuracyMeters = accuracyVertical.coerceAtLeast(1.0).toFloat()
                l.speedAccuracyMetersPerSecond = 0.1f
                l.bearingAccuracyDegrees = 1f
                if (Build.VERSION.SDK_INT >= 31) l.isMock = true
                lm.setTestProviderLocation(p, l)
                delivered++
            } catch (e: SecurityException) {
                lastError = "模拟位置权限已撤销；重新授权后将自动清理残留定位通道"; stop(); return false
            } catch (e: Exception) { lastError = e.message }
        }
        lastDelivered = delivered
        if(delivered<installed.size) lastWarning="仅成功投递 $delivered/${installed.size} 个模拟通道，请检查定位诊断"
        lastPushedAt = System.currentTimeMillis()
        if (delivered == 0) { active = false; return false }
        lastError = null
        // 回读：证明位置已进入系统 LocationManager（有些厂商会吞掉 test provider）。
        try {
            val first = installed.firstOrNull()
            val got = if (first != null) lm.getLastKnownLocation(first) else null
            lastReadback = if (got == null) "无回读" else "%.7f,%.7f".format(java.util.Locale.US,got.latitude, got.longitude)
            lastReadbackAltitude=got?.takeIf {it.hasAltitude()}?.altitude
            lastReadbackHasSpeed = got?.hasSpeed() == true
            lastReadbackSpeed = got?.takeIf { it.hasSpeed() }?.speed?.toDouble()
        } catch (_: Exception) {}
        return true
    }

    @Synchronized fun stop() {
        active = false
        sample=null
        for (p in installed.toList()) {
            runCatching { lm.setTestProviderEnabled(p, false) }
            runCatching { lm.removeTestProvider(p); installed.remove(p) }
        }
    }
}
