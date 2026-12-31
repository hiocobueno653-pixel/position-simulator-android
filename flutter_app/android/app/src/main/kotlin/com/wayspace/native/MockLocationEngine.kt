package com.wayspace.native

import android.app.AppOpsManager
import android.content.Context
import android.location.Criteria
import android.location.Location
import android.location.LocationManager
import android.location.provider.ProviderProperties
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Android 标准 TestProvider 定位注入（Flutter 平台侧）。
 *
 * 要点：
 *  - 同时安装 gps / network / fused 以及厂商 getAllProviders() 中可写的同类通道；
 *  - addTestProvider 后补 setTestProviderStatus(AVAILABLE)，让监听者立即收到首个点；
 *  - 每次 push 后回读 getLastKnownLocation，记录坐标/海拔/速度供 UI 诊断；
 *  - 当应用退到后台、Flutter UI 定时器被系统节流时，由前台定位服务的 HandlerThread
 *    通过 maintain() 沿已加载的 WGS-84 路线继续推进并持续投递，切回前台后再同步进度。
 */
class MockLocationEngine(private val ctx: Context) {
    companion object {
        @Volatile private var shared: MockLocationEngine? = null
        fun get(ctx: Context): MockLocationEngine = shared ?: synchronized(this) {
            shared ?: MockLocationEngine(ctx.applicationContext).also { shared = it }
        }
    }

    private data class Sample(
        val lat: Double,
        val lng: Double,
        val altitude: Double,
        val accuracy: Double,
        val speed: Double,
        val bearing: Double,
        val vertical: Double,
    )

    private data class RouteTrack(
        val lats: DoubleArray,
        val lngs: DoubleArray,
        val alts: DoubleArray,
        val hasAlts: BooleanArray,
        val cumDist: DoubleArray,
        val totalLength: Double,
        val closed: Boolean,
        val pingPong: Boolean,
    )

    @Volatile private var sample: Sample? = null
    @Volatile var lastSampleAt: Long = 0
        private set
    @Volatile private var lastPushedMono: Long = 0
    private var routeTrack: RouteTrack? = null
    private var bgLastMaintainAt: Long = 0
    private var bgTraveled: Double = 0.0
    private var bgReversing: Boolean = false
    private var bgLaps: Int = 0
    private var bgAdvancedMeters: Double = 0.0
    private var needsLockIn: Boolean = false
    private var lockInStage: Int = 0
    private var lastTargetLat: Double = Double.NaN
    private var lastTargetLng: Double = Double.NaN

    // 最近一次 push 后回传给 Dart 的进度快照（用于检测并同步后台推进）。
    @Volatile var lastPushAdvanced: Double = 0.0
        private set
    @Volatile var lastPushTraveled: Double = 0.0
        private set
    @Volatile var lastPushReversing: Boolean = false
        private set
    @Volatile var lastPushLaps: Int = 0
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
            lastError = "请在开发者选项中将 WaySpace 设为模拟位置信息应用"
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
        if (installed.isEmpty()) {
            lastError = "当前系统没有可用的模拟定位通道"
            return false
        }
        active = true
        needsLockIn = true
        lockInStage = 0
        lastTargetLat = Double.NaN
        lastTargetLng = Double.NaN
        lastError = null
        return true
    }

    @Synchronized fun setRoute(
        rawPoints: List<Map<*, *>>,
        closed: Boolean,
        pingPong: Boolean,
        traveled: Double,
        reversing: Boolean,
        laps: Int,
        expectedLength: Double = 0.0,
    ) {
        if (rawPoints.size < 2) {
            routeTrack = null
            bgAdvancedMeters = 0.0
            return
        }
        val extra = if (closed) 1 else 0
        val count = rawPoints.size + extra
        val lats = DoubleArray(count)
        val lngs = DoubleArray(count)
        val alts = DoubleArray(count)
        val hasAlts = BooleanArray(count)
        for (i in rawPoints.indices) {
            val pt = rawPoints[i]
            lats[i] = (pt["lat"] as? Number)?.toDouble() ?: return
            lngs[i] = (pt["lng"] as? Number)?.toDouble() ?: return
            val alt = (pt["altitude"] as? Number)?.toDouble()
            hasAlts[i] = alt != null && alt.isFinite()
            alts[i] = alt ?: 0.0
        }
        if (closed) {
            lats[count - 1] = lats[0]
            lngs[count - 1] = lngs[0]
            alts[count - 1] = alts[0]
            hasAlts[count - 1] = hasAlts[0]
        }
        val cum = DoubleArray(count)
        var acc = 0.0
        for (i in 1 until count) {
            acc += haversineMeters(lats[i - 1], lngs[i - 1], lats[i], lngs[i])
            cum[i] = acc
        }
        if (acc <= 0.5) {
            routeTrack = null
            return
        }
        // Dart 侧按地图坐标（GCJ-02）计算路线长度；把原生 WGS-84 弧长缩放到同一基准，
        // 使后台推进的 traveled / 圈数边界与 Dart 引擎一致。
        if (expectedLength.isFinite() && expectedLength > 0.5 && kotlin.math.abs(expectedLength - acc) > 1e-6) {
            val scale = expectedLength / acc
            for (i in cum.indices) cum[i] *= scale
            acc = expectedLength
        }
        routeTrack = RouteTrack(lats, lngs, alts, hasAlts, cum, acc, closed, !closed && pingPong)
        bgTraveled = traveled.coerceIn(0.0, acc)
        bgReversing = !closed && pingPong && reversing
        bgLaps = laps.coerceAtLeast(0)
        bgAdvancedMeters = 0.0
        bgLastMaintainAt = SystemClock.elapsedRealtime()
    }

    @Synchronized fun clearRoute() {
        routeTrack = null
        bgAdvancedMeters = 0.0
    }

    @Synchronized fun consumeRouteProgress(): Map<String, Any> {
        val out = mapOf<String, Any>(
            "advanced" to bgAdvancedMeters,
            "traveled" to bgTraveled,
            "reversing" to bgReversing,
            "laps" to bgLaps,
        )
        bgAdvancedMeters = 0.0
        return out
    }

    @Synchronized fun push(
        lat: Double, lng: Double, altitude: Double, accuracy: Double,
        speed: Double, bearing: Double, accuracyVertical: Double,
        traveled: Double? = null, reversing: Boolean? = null, laps: Int? = null,
        prime: Boolean = false,
    ): Boolean {
        if (!active) return false
        val nowMono = SystemClock.elapsedRealtime()
        val track = routeTrack
        val incomingTraveled = traveled?.takeIf { it.isFinite() }
        // Dart 推送的进度落后于原生后台推进（且存在未消费的后台增量）时保留原生进度：
        // 本次按原生进度采样位置并回传增量，等 Dart 同步后的下一次推送再接受其进度，
        // 避免把后台里程/圈数清零或让轨迹向后跳变。
        val nativeAhead = track != null && incomingTraveled != null &&
            bgAdvancedMeters > 0.5 && incomingTraveled + 0.02 < bgTraveled
        val outLat: Double
        val outLng: Double
        val outAlt: Double
        val outBearing: Double
        if (nativeAhead) {
            val pos = sampleTrack(track!!, bgTraveled, bgReversing, altitude, bearing)
            outLat = pos[0]
            outLng = pos[1]
            outAlt = pos[2]
            outBearing = pos[3]
            lastPushAdvanced = bgAdvancedMeters
            lastPushTraveled = bgTraveled
            lastPushReversing = bgReversing
            lastPushLaps = bgLaps
        } else {
            if (incomingTraveled != null) bgTraveled = incomingTraveled.coerceAtLeast(0.0)
            if (reversing != null) bgReversing = reversing
            if (laps != null && laps >= 0) bgLaps = laps
            bgAdvancedMeters = 0.0
            lastPushAdvanced = 0.0
            lastPushTraveled = bgTraveled
            lastPushReversing = bgReversing
            lastPushLaps = bgLaps
            outLat = lat
            outLng = lng
            outAlt = altitude
            outBearing = bearing
        }
        val jumped = !lastTargetLat.isFinite() ||
            !lastTargetLng.isFinite() ||
            haversineMeters(lastTargetLat, lastTargetLng, outLat, outLng) > 15.0
        val shouldPrime = (prime || needsLockIn || jumped) && speed <= 0.001
        val currentSample = Sample(outLat, outLng, outAlt, accuracy, speed, outBearing, accuracyVertical)
        sample = currentSample
        lastTargetLat = outLat
        lastTargetLng = outLng
        lastSampleAt = nowMono
        bgLastMaintainAt = nowMono
        if (shouldPrime) {
            needsLockIn = false
            lockInStage = 4
            return publishStartPointLockInBurst(currentSample)
        }
        if (speed <= 0.001 && lockInStage > 0) {
            return publishLockInStep(currentSample)
        }
        if (speed > 0.001) {
            needsLockIn = false
            lockInStage = 0
        }
        return publish(outLat, outLng, outAlt, accuracy, speed, outBearing, accuracyVertical)
    }

    @Synchronized fun maintain() {
        if (!active) return
        // 使用单调时钟节流：系统时间被回拨/校正时后台推进仍能正常接管。
        if (lastPushedMono > 0 && SystemClock.elapsedRealtime() - lastPushedMono < 200) return
        val s = sample ?: return
        val nowMono = SystemClock.elapsedRealtime()
        val age = (nowMono - lastSampleAt).coerceAtLeast(0L)
        if (age <= 750L || s.speed <= 0.001) {
            bgLastMaintainAt = nowMono
            if (s.speed <= 0.001 && lockInStage > 0) {
                publishLockInStep(s)
            } else {
                publish(s.lat, s.lng, s.altitude, s.accuracy, s.speed, s.bearing, s.vertical)
            }
            return
        }

        // Flutter UI isolate 在后台可能被系统节流。优先沿 WGS-84 路线推进以保证不偏离轨迹，
        // 若未加载路线则按最后速度与航向平滑外推。
        val track = routeTrack
        if (track != null && track.totalLength > 0.5) {
            val dt = ((nowMono - bgLastMaintainAt).coerceIn(0L, 2000L)) / 1000.0
            bgLastMaintainAt = nowMono
            val step = s.speed.coerceAtLeast(0.0) * dt
            var effectiveSpeed = s.speed
            if (step > 0.0) {
                if (track.closed) {
                    bgTraveled += step
                    bgAdvancedMeters += step
                    while (bgTraveled >= track.totalLength) {
                        bgTraveled -= track.totalLength
                        bgLaps++
                    }
                } else if (track.pingPong) {
                    var rem = step
                    bgAdvancedMeters += step
                    while (rem > 0.0) {
                        if (!bgReversing) {
                            val toEnd = track.totalLength - bgTraveled
                            if (rem >= toEnd) {
                                rem -= toEnd
                                bgTraveled = track.totalLength
                                bgReversing = true
                            } else {
                                bgTraveled += rem
                                rem = 0.0
                            }
                        } else {
                            val toStart = bgTraveled
                            if (rem >= toStart) {
                                rem -= toStart
                                bgTraveled = 0.0
                                bgReversing = false
                                bgLaps++
                            } else {
                                bgTraveled -= rem
                                rem = 0.0
                            }
                        }
                    }
                } else {
                    val remaining = max(0.0, track.totalLength - bgTraveled)
                    val move = min(step, remaining)
                    bgTraveled += move
                    bgAdvancedMeters += move
                    if (bgTraveled >= track.totalLength - 1e-4) {
                        bgTraveled = track.totalLength
                        effectiveSpeed = 0.0
                    }
                }
            }
            val pos = sampleTrack(track, bgTraveled, bgReversing, s.altitude, s.bearing)
            publish(pos[0], pos[1], pos[2], s.accuracy, effectiveSpeed, pos[3], s.vertical)
            return
        }

        val seconds = age / 1000.0
        val distance = s.speed.coerceAtLeast(0.0) * seconds
        val radians = Math.toRadians(s.bearing)
        val north = distance * cos(radians)
        val east = distance * sin(radians)
        val lat = s.lat + north / 111_111.0
        val cosLat = cos(Math.toRadians(s.lat)).coerceAtLeast(1e-6)
        val lng = s.lng + east / (111_111.0 * cosLat)
        publish(
            lat.coerceIn(-90.0, 90.0),
            (((lng + 180.0) % 360.0 + 360.0) % 360.0) - 180.0,
            s.altitude, s.accuracy, s.speed, s.bearing, s.vertical,
        )
    }

    private fun sampleTrack(
        track: RouteTrack,
        distance: Double,
        reversing: Boolean,
        fallbackAlt: Double,
        fallbackBearing: Double,
    ): DoubleArray {
        val d = distance.coerceIn(0.0, track.totalLength)
        var lo = 0
        var hi = track.cumDist.size - 2
        while (lo < hi) {
            val mid = (lo + hi) ushr 1
            if (track.cumDist[mid + 1] < d) lo = mid + 1 else hi = mid
        }
        val segStart = track.cumDist[lo]
        val segLen = (track.cumDist[lo + 1] - segStart).coerceAtLeast(1e-6)
        val t = ((d - segStart) / segLen).coerceIn(0.0, 1.0)
        val lat = track.lats[lo] + (track.lats[lo + 1] - track.lats[lo]) * t
        val lng = track.lngs[lo] + (track.lngs[lo + 1] - track.lngs[lo]) * t
        val alt = if (track.hasAlts[lo] && track.hasAlts[lo + 1]) {
            track.alts[lo] + (track.alts[lo + 1] - track.alts[lo]) * t
        } else {
            fallbackAlt
        }
        val rawBearing = if (segLen > 1e-4) {
            bearingDegrees(track.lats[lo], track.lngs[lo], track.lats[lo + 1], track.lngs[lo + 1])
        } else {
            fallbackBearing
        }
        val bearing = if (reversing) (rawBearing + 180.0) % 360.0 else rawBearing
        return doubleArrayOf(lat, lng, alt, bearing)
    }

    private fun haversineMeters(lat1: Double, lng1: Double, lat2: Double, lng2: Double): Double {
        val r = 6371000.0
        val dLat = Math.toRadians(lat2 - lat1)
        val dLng = Math.toRadians(lng2 - lng1)
        val a = sin(dLat / 2) * sin(dLat / 2) +
            cos(Math.toRadians(lat1)) * cos(Math.toRadians(lat2)) * sin(dLng / 2) * sin(dLng / 2)
        return 2 * r * atan2(sqrt(a), sqrt(max(0.0, 1.0 - a)))
    }

    private fun bearingDegrees(lat1: Double, lng1: Double, lat2: Double, lng2: Double): Double {
        val p1 = Math.toRadians(lat1)
        val p2 = Math.toRadians(lat2)
        val dL = Math.toRadians(lng2 - lng1)
        val y = sin(dL) * cos(p2)
        val x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dL)
        return (Math.toDegrees(atan2(y, x)) + 360.0) % 360.0
    }

    private fun offsetLatLng(lat: Double, lng: Double, northMeters: Double, eastMeters: Double): DoubleArray {
        val nextLat = (lat + northMeters / 111_111.0).coerceIn(-90.0, 90.0)
        val cosLat = cos(Math.toRadians(lat)).coerceAtLeast(1e-6)
        val nextLng = (((lng + eastMeters / (111_111.0 * cosLat) + 180.0) % 360.0 + 360.0) % 360.0) - 180.0
        return doubleArrayOf(nextLat, nextLng)
    }

    /**
     * 模拟起点强锁定收敛脉冲：
     * Android FusedLocationProvider 及第三方定位 SDK 常会过滤首次零位移、零速度的静止模拟点，
     * 直到坐标发生位移后才刷新定位。这里在开启模拟起点时自动注入一组亚米级收敛序列，
     * 前两帧使用严格过去时间戳（-20ms、-10ms）、末帧使用当前时间戳，严格满足 Android 12+
     * elapsedRealtimeNanos <= SystemClock.elapsedRealtimeNanos() 约束。
     */
    private fun publishStartPointLockInBurst(s: Sample): Boolean {
        val lockAccuracy = min(s.accuracy, 1.5)
        val p1 = offsetLatLng(s.lat, s.lng, 1.6, 0.0)
        val p2 = offsetLatLng(s.lat, s.lng, 0.6, 0.0)
        publish(p1[0], p1[1], s.altitude, lockAccuracy, 0.8, 180.0, s.vertical, pastOffsetMs = 20L)
        publish(p2[0], p2[1], s.altitude, lockAccuracy, 0.35, 180.0, s.vertical, pastOffsetMs = 10L)
        return publish(s.lat, s.lng, s.altitude, lockAccuracy, 0.0, 0.0, s.vertical, pastOffsetMs = 0L)
    }

    private fun publishLockInStep(s: Sample): Boolean {
        val stage = lockInStage
        lockInStage = (stage - 1).coerceAtLeast(0)
        val lockAccuracy = min(s.accuracy, 1.5)
        return when (stage) {
            4 -> {
                val p = offsetLatLng(s.lat, s.lng, 0.45, 0.2)
                publish(p[0], p[1], s.altitude, lockAccuracy, 0.25, 204.0, s.vertical)
            }
            3 -> {
                val p = offsetLatLng(s.lat, s.lng, 0.20, 0.08)
                publish(p[0], p[1], s.altitude, lockAccuracy, 0.12, 202.0, s.vertical)
            }
            2 -> {
                val p = offsetLatLng(s.lat, s.lng, 0.06, 0.0)
                publish(p[0], p[1], s.altitude, lockAccuracy, 0.04, 180.0, s.vertical)
            }
            else -> publish(s.lat, s.lng, s.altitude, s.accuracy, 0.0, 0.0, s.vertical)
        }
    }

    private fun publish(
        lat: Double, lng: Double, altitude: Double, accuracy: Double,
        speed: Double, bearing: Double, accuracyVertical: Double,
        pastOffsetMs: Long = 0L,
    ): Boolean {
        if (!active) return false
        val enabled = if (Build.VERSION.SDK_INT >= 28) lm.isLocationEnabled else lm.isProviderEnabled("gps")
        if (!enabled) {
            lastError = "系统定位已关闭"
            stop()
            return false
        }
        if (!lat.isFinite() || !lng.isFinite() || lat !in -90.0..90.0 || lng !in -180.0..180.0) {
            lastError = "拒绝输出无效位置数据"
            stop()
            return false
        }
        // 严格保证 time 与 elapsedRealtimeNanos 绝不超过当前系统时钟，避免 Android 12+ 抛出
        // LocationResult$BadLocationException: location must not have realtime in the future。
        val offsetMs = pastOffsetMs.coerceAtLeast(0L)
        val nowMs = (System.currentTimeMillis() - offsetMs).coerceAtLeast(0L)
        val nowNanos = (SystemClock.elapsedRealtimeNanos() - offsetMs * 1_000_000L).coerceAtLeast(0L)
        var delivered = 0
        for (p in installed.toList()) {
            try {
                val l = Location(p)
                l.latitude = lat
                l.longitude = lng
                l.altitude = altitude
                l.accuracy = accuracy.toFloat()
                l.speed = speed.coerceAtLeast(0.0).toFloat()
                l.bearing = ((bearing % 360 + 360) % 360).toFloat()
                l.time = nowMs
                l.elapsedRealtimeNanos = nowNanos
                l.verticalAccuracyMeters = accuracyVertical.coerceAtLeast(1.0).toFloat()
                l.speedAccuracyMetersPerSecond = 0.1f
                l.bearingAccuracyDegrees = 1f
                l.extras = Bundle().apply { putInt("satellites", 12) }
                if (Build.VERSION.SDK_INT >= 31) l.isMock = true
                lm.setTestProviderLocation(p, l)
                delivered++
            } catch (e: SecurityException) {
                lastError = "模拟位置权限已撤销；重新授权后将自动清理残留定位通道"
                stop()
                return false
            } catch (e: Exception) {
                lastError = e.message
            }
        }
        lastDelivered = delivered
        if (delivered < installed.size) lastWarning = "仅成功投递 $delivered/${installed.size} 个模拟通道，请检查定位诊断"
        lastPushedAt = System.currentTimeMillis()
        lastPushedMono = SystemClock.elapsedRealtime()
        if (delivered == 0) {
            active = false
            return false
        }
        lastError = null
        try {
            val first = installed.firstOrNull()
            val got = if (first != null) lm.getLastKnownLocation(first) else null
            lastReadback = if (got == null) "无回读" else "%.7f,%.7f".format(java.util.Locale.US, got.latitude, got.longitude)
            lastReadbackAltitude = got?.takeIf { it.hasAltitude() }?.altitude
            lastReadbackHasSpeed = got?.hasSpeed() == true
            lastReadbackSpeed = got?.takeIf { it.hasSpeed() }?.speed?.toDouble()
        } catch (_: Exception) {}
        return true
    }

    @Synchronized fun stop() {
        active = false
        sample = null
        routeTrack = null
        bgAdvancedMeters = 0.0
        needsLockIn = false
        lockInStage = 0
        lastTargetLat = Double.NaN
        lastTargetLng = Double.NaN
        lastSampleAt = 0
        lastPushedMono = 0
        lastPushAdvanced = 0.0
        lastPushTraveled = 0.0
        lastPushReversing = false
        lastPushLaps = 0
        for (p in installed.toList()) {
            runCatching { lm.setTestProviderEnabled(p, false) }
            runCatching { lm.removeTestProvider(p); installed.remove(p) }
        }
    }
}
