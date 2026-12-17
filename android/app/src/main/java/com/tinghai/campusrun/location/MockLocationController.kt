package com.tinghai.campusrun.location

import android.content.Context
import android.location.Criteria
import android.location.Location
import android.location.LocationManager
import android.location.provider.ProviderProperties
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import com.tinghai.campusrun.core.SimLocation

/** Publishes marked mock locations through Android's standard TestProvider API. */
class MockLocationController(private val ctx: Context) {
    private val lm = ctx.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    var active: Boolean = false
        private set
    var lastError: String? = null
        private set
    var lastWarning: String? = null
        private set
    var lastReadback: String = ""
        private set
    var lastPushedAt: Long = 0
        private set
    var lastDelivered: Int = 0
        private set

    private val installed = mutableSetOf<String>()
    val activeProviders: List<String> get() = installed.toList()
    private val appOps = ctx.getSystemService(Context.APP_OPS_SERVICE) as android.app.AppOpsManager
    private val main = Handler(Looper.getMainLooper())
    private val opListener = android.app.AppOpsManager.OnOpChangedListener { _, packageName ->
        if (packageName == ctx.packageName) main.post {
            if (isMockLocationApp()) {
                if (!active) clearStaleProviders()
            } else if (active) {
                lastError = "模拟位置权限已撤销；重新授权后将自动清理残留定位通道"
                stop()
            }
        }
    }
    init { appOps.startWatchingMode("android:mock_location", ctx.packageName, opListener) }

    fun isMockLocationApp(): Boolean = try {
        appOps.checkOpNoThrow("android:mock_location", android.os.Process.myUid(), ctx.packageName) == android.app.AppOpsManager.MODE_ALLOWED
    } catch (e: Exception) { false }

    /** gps / network / fused 加厂商 getProviders 里可写的同类通道。 */
    private fun candidates(): List<String> {
        val out = linkedSetOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
        if (Build.VERSION.SDK_INT >= 31) out.add(LocationManager.FUSED_PROVIDER)
        runCatching {
            val all = if (Build.VERSION.SDK_INT >= 31) lm.allProviders else lm.getProviders(true)
            for (p in all ?: emptyList()) if (p.contains("gps", true) || p.contains("network", true) || p.contains("fused", true)) out.add(p)
        }
        return out.toList()
    }

    fun clearStaleProviders() {
        if (active || !isMockLocationApp()) return
        candidates().forEach { p -> runCatching { lm.removeTestProvider(p) }.onSuccess { installed.remove(p) } }
    }

    fun start(): Boolean {
        if (active) return true
        if (!isMockLocationApp()) { lastError = "请在开发者选项中将位置模拟设为模拟位置信息应用"; return false }
        clearStaleProviders()
        try {
            lastWarning = null
            for (p in candidates()) {
                try {
                    if (Build.VERSION.SDK_INT >= 31) {
                        lm.addTestProvider(p, ProviderProperties.Builder().setHasAltitudeSupport(true).setHasSpeedSupport(true).setHasBearingSupport(true)
                            .setPowerUsage(ProviderProperties.POWER_USAGE_LOW).setAccuracy(ProviderProperties.ACCURACY_FINE).build())
                    } else {
                        @Suppress("DEPRECATION", "WrongConstant")
                        lm.addTestProvider(p, false, false, false, false, true, true, true, Criteria.POWER_LOW, Criteria.ACCURACY_FINE)
                    }
                    installed.add(p)
                    lm.setTestProviderEnabled(p, true)
                    runCatching {
                        @Suppress("DEPRECATION")
                        lm.setTestProviderStatus(p, android.location.LocationProvider.AVAILABLE, null, SystemClock.elapsedRealtime())
                    }
                } catch (e: SecurityException) { throw e }
                catch (e: Exception) { installed.remove(p); runCatching { lm.removeTestProvider(p) }; lastWarning = "$p 通道不可用：${e.message}" }
            }
            check(installed.isNotEmpty()) { "当前系统没有可用的模拟定位通道" }
            active = true
            lastError = null
            return true
        } catch (e: SecurityException) {
            lastError = "未将本应用设为模拟位置信息应用：${e.message}"
            stop()
            return false
        } catch (e: Exception) {
            lastError = e.message
            stop()
            return false
        }
    }

    fun push(loc: SimLocation): Boolean {
        if (!active) return false
        if (!loc.lat.isFinite() || !loc.lng.isFinite() || loc.lat !in -90.0..90.0 || loc.lng !in -180.0..180.0 || !loc.speed.isFinite() || !loc.altitude.isFinite()) { lastError = "拒绝输出无效位置数据"; stop(); return false }
        var delivered = 0
        for (p in installed.toList()) {
            try {
                val l = Location(p)
                l.latitude = loc.lat
                l.longitude = loc.lng
                l.altitude = loc.altitude
                l.accuracy = loc.horizontalAccuracy.toFloat()
                l.speed = loc.speed.coerceAtLeast(0.0).toFloat()
                l.bearing = ((loc.course % 360 + 360) % 360).toFloat()
                l.time = System.currentTimeMillis()
                l.elapsedRealtimeNanos = SystemClock.elapsedRealtimeNanos()
                l.verticalAccuracyMeters = loc.verticalAccuracy.coerceAtLeast(1.0).toFloat()
                l.speedAccuracyMetersPerSecond = 0.1f
                l.bearingAccuracyDegrees = 1f
                if (Build.VERSION.SDK_INT >= 31) l.isMock = true
                lm.setTestProviderLocation(p, l)
                delivered++
            } catch (e: SecurityException) {
                lastError = "模拟位置权限已撤销；重新授权后将自动清理残留定位通道"; stop(); return false
            } catch (e: Exception) { lastError = e.message }
        }
        if (delivered == 0) { active = false; return false }
        lastDelivered = delivered
        lastPushedAt = System.currentTimeMillis()
        // 回读：证明位置已进入系统 LocationManager（部分厂商会吞掉 TestProvider）。
        try {
            val first = installed.firstOrNull()
            val got = if (first != null) lm.getLastKnownLocation(first) else null
            lastReadback = if (got == null) "无回读" else "%.5f,%.5f".format(got.latitude, got.longitude)
        } catch (_: Exception) {}
        lastError = null
        return true
    }

    fun stop() {
        for (p in installed.toList()) {
            try { lm.setTestProviderEnabled(p, false) } catch (_: Exception) {}
            try { lm.removeTestProvider(p); installed.remove(p) } catch (_: Exception) {}
        }
        active = false
    }
}
