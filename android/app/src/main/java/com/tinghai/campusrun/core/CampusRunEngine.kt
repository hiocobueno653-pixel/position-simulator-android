package com.tinghai.campusrun.core

import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.random.Random

/**
 * 「听海校园跑」仿真引擎的 Kotlin 移植。
 *
 * 对应 iOS libSystemSettings.dylib 的 THSimEngine 类（93 个实例方法 / 49 个 ivar）。
 * 方法名与 ivar 名基本逐一对齐，方便和原插件做行为比对：
 *   - 路线：addPoint:/removeLastPoint/clearRoute/movePointAtIndex:toCoordinate:/
 *           routeCenter/prepareCustomRouteEdit/setDefaultRouteAround:radius:/
 *           buildDefaultRouteAround:radius:/rebuildCache/rebuildCheckpoints/routeLength/
 *           routeIsCustom/routeValues
 *   - 仿真：start/stop/stopWithReason:/resetProgress/tick/nextCheckpointDistanceAhead:/
 *           distanceAtIndex:/headingAtDistance:/bearingFrom:to:/rawCurvature/
 *           updateCurvature/currentCurvature/currentYawRateDegrees/currentLateralAccel/
 *           coordinateAtDistance:/currentCoordinate/currentCourse/currentAltitude/
 *           jitteredMapCoordinate/sampleSpeed/locationFromMapCoordinate:speed:at:/
 *           makeLocation/makeAMapLocation
 *   - 步态：cadenceJitterAt:/updateCadenceForTick:at:/currentEffectiveSpeed/
 *           advanceGaitBy:/effectiveCadence/strideLength/totalSteps/totalDistance/
 *           cadenceAdjusted/gaitPhaseRadians/cadenceAdvice
 *   - 历史：recordSampleAt:steps:dist:/sampleAt:steps:dist:/stepsSinceDate:/
 *           distanceSinceDate:/stepsFrom:to:/distanceFrom:to:/averageCadenceFrom:to:
 *   - 持久化：saveConfig/loadConfig
 *
 * 纯 Kotlin、无 Android 依赖，可直接在 JVM 单元测试里跑。
 */
class CampusRunEngine(
    private val nowProvider: () -> Long = { System.currentTimeMillis() }
) {
    // ---- config (THCampusRun.config.v1) ----
    var speed: Double = 2.49
        set(v) { field = if (v.isFinite()) v.coerceIn(0.5, 20.0) else 2.49; if (running) cadenceDirty = true }
    var cadence: Double = 170.0
        set(v) { field = if (v.isFinite()) v.coerceIn(40.0, 300.0) else 170.0; cadenceEff = field; cadenceTarget = field }
    var loopCount: Int = 1
        set(v) { field = v.coerceIn(0, 9999) }
    var hideNfc: Boolean = false
    var fusionEnabled: Boolean = true
    var checkpointEnabled: Boolean = true
    var fixedMode: Boolean = false
    var closedRoute: Boolean = true
        set(value) { check(!running) { "请先停止模拟再改变路线方式" }; field = value; rebuildCache() }
    var jitterMeters: Double = 0.0
        set(value) { field = if (value.isFinite()) value.coerceIn(0.0, 10.0) else 0.0 }
    var altitudeMeters: Double = 8.0
        set(value) { field = if (value.isFinite()) value.coerceIn(-500.0, 10000.0) else 8.0 }
    var accuracyMeters: Double = 5.0
        set(value) { field = if (value.isFinite()) value.coerceIn(1.0, 100.0) else 5.0 }

    // ---- route ----
    private val routePoints = ArrayList<Coord>()
    var geometry: RouteGeometry? = null
        private set
    private var _routeIsCustom = false
    private var routeRequiresRoute = false
    private var restrictedBackup: List<Coord>? = null

    // ---- simulation state ----
    var running: Boolean = false
        private set
    var traveled: Double = 0.0
        private set
    var laps: Int = 0
        private set
    val routeLength: Double get() = geometry?.length ?: 0.0
    val elapsedMillis: Long get() = max(0L, lastTick - startDate)
    val routeIsCustom: Boolean get() = _routeIsCustom
    var startDate: Long = 0L
        private set
    var paused: Boolean = false
        private set
    var userPaused: Boolean = false
        private set
    var pauseElapsed: Double = 0.0
        private set
    var pauseDuration: Double = 0.0
        private set
    var pauseCount: Int = 0
        private set
    private var checkpointCountValue: Int = 0
    val checkpointCount: Int get() = checkpointCountValue
    private var visitedCheckpoints: MutableSet<Int> = HashSet()
    private val checkpoints: MutableSet<Int> = HashSet()

    // ---- cadence / gait ----
    var cadenceEff: Double = 170.0
        private set
    var cadenceTarget: Double = 170.0
    var cadenceAdjusted: Boolean = false
        private set
    private var cadenceClipped: Boolean = false
    private var stepAcc: Double = 0.0
    private var totalSteps: Double = 0.0
    private var totalStepsInt: Long = 0L
    var totalDistance: Double = 0.0
        private set
    private var phaseBase: Double = 0.0
    private var phaseBaseTime: Double = 0.0
    private var resumeRamp: Double = 0.0
    private val jitterPh = DoubleArray(3) { Random.nextDouble(0.0, 6.283185) }
    private val gpsJitPh = DoubleArray(2) { Random.nextDouble(0.0, 6.283185) }
    private var lastTick: Long = 0L
    private var curvSmooth: Double = 0.0
    private var cadenceDirty = false

    // ---- history ring ----
    private data class Hist(val t: Long, val steps: Double, val dist: Double, val cadence: Double)
    private val hist = ArrayDeque<Hist>()
    private var histCap: Int = CampusRunConstants.HIST_CAP

    // ---- misc ----
    var lastStopReason: String? = null
        private set
    var stepHandler: (() -> Unit)? = null
    var onChange: (() -> Unit)? = null
    private var simulationSessionActive = false

    init {
        // 与 -init 中 0x4000f5c28f5c28f6 / 0x4065400000000000 的 immed 一致
        speed = 2.49
        cadence = 170.0
        loopCount = 1
        hideNfc = false
        fusionEnabled = true
        checkpointEnabled = true
    }

    // ===================== route =====================

    fun snapshotRoute(): List<Coord> = routePoints.toList()
    val routeSize: Int get() = routePoints.size

    fun addPoint(c: Coord) {
        check(!running) { "请先停止模拟再编辑路线" }
        require(c.lat.isFinite() && c.lng.isFinite() && c.lat in -85.0..85.0 && c.lng in -180.0..180.0) { "坐标超出有效范围" }
        routePoints.add(c)
        _routeIsCustom = true
        rebuildCache()
    }

    fun replaceRoute(points: List<Coord>) {
        check(!running) { "请先停止模拟再编辑路线" }
        require(points.size <= 2000 && points.all { it.lat.isFinite() && it.lng.isFinite() && it.lat in -85.0..85.0 && it.lng in -180.0..180.0 }) { "坐标超出有效范围或点位过多" }
        routePoints.clear(); routePoints.addAll(points); _routeIsCustom = true; resetProgress(); rebuildCache()
    }

    fun removeLastPoint() {
        check(!running) { "请先停止模拟再编辑路线" }
        if (routePoints.isNotEmpty()) routePoints.removeAt(routePoints.size - 1)
        _routeIsCustom = true
        rebuildCache()
    }

    fun clearRoute() {
        check(!running) { "请先停止模拟再编辑路线" }
        routePoints.clear()
        geometry = null
        checkpointCountValue = 0
        _routeIsCustom = true
        postChange()
    }

    fun movePointAtIndex(index: Int, c: Coord) {
        check(!running) { "请先停止模拟再编辑路线" }
        require(c.lat.isFinite() && c.lng.isFinite() && c.lat in -85.0..85.0 && c.lng in -180.0..180.0) { "坐标超出有效范围" }
        if (index !in routePoints.indices) return
        routePoints[index] = c
        _routeIsCustom = true
        rebuildCache()
    }

    fun routeCenter(): Coord {
        if (routePoints.isEmpty()) return Coord(CampusRunConstants.DEFAULT_CENTER_LAT, CampusRunConstants.DEFAULT_CENTER_LNG)
        var lat = 0.0; var lng = 0.0
        for (p in routePoints) { lat += p.lat; lng += p.lng }
        return Coord(lat / routePoints.size, lng / routePoints.size)
    }

    fun prepareCustomRouteEdit(): List<Coord> = routePoints.toList()

    fun setDefaultRouteAround(center: Coord, radius: Double = 40.0) {
        buildDefaultRouteAround(center, radius)
    }

    /** iOS -buildDefaultRouteAround:radius:：36 个点，按 2π 均匀分布（用经纬度偏移近似圆）。 */
    fun buildDefaultRouteAround(center: Coord, radius: Double = 40.0) {
        routePoints.clear()
        val r = max(radius, CampusRunConstants.MIN_ROUTE_LENGTH / (2 * Math.PI))
        for (i in 0 until CampusRunConstants.DEFAULT_ROUTE_POINTS) {
            val angle = 2.0 * Math.PI * i / CampusRunConstants.DEFAULT_ROUTE_POINTS
            routePoints.add(Geo.offset(center, r * cos(angle), r * sin(angle)))
        }
        _routeIsCustom = false
        rebuildCache()
    }

    fun rebuildCache() {
        geometry = if (routePoints.size >= 2) RouteGeometry.build(routePoints, closedRoute) else null
        rebuildCheckpoints()
        postChange()
    }

    /**
     * -rebuildCheckpoints：route<4 或 <60m 不设点。
     * 原实现按 routeLength 分档（60/700/1200）决定每圈停顿点数量和间隔；这里取
     * 常用档：60~700m 约每 200m 一个，最多 6 个；>1200m 取 6 个。
     */
    fun rebuildCheckpoints() {
        checkpoints.clear(); visitedCheckpoints.clear()
        val n = routePoints.size
        val len = routeLength
        // 原版 UI 文案「每圈 4 处，停下掏手机再起步」；rebuildCheckpoints 按
        // routeCount/长度分档（反编译 60/700/1200 米），常态取 4 处。
        checkpointCountValue = if (n < 4 || len < 60.0) 0 else 4
        if (checkpointCountValue > 0) {
            for (i in 0 until checkpointCountValue) checkpoints.add(i)
        }
    }

    fun routeValues(): Map<String, Double> = mapOf(
        "length" to routeLength,
        "openLength" to (geometry?.openLength ?: 0.0),
        "closedLength" to (geometry?.closedLength ?: 0.0),
        "points" to routePoints.size.toDouble()
    )

    // ===================== start / stop =====================

    fun start(now: Long = nowProvider()): Boolean {
        if (running) return true
        if (fixedMode && routePoints.isEmpty()) { markStopReason("请先选择一个位置"); return false }
        if (!fixedMode && (routePoints.size < 2 || routeLength < CampusRunConstants.MIN_ROUTE_LENGTH)) {
            val c = if (routePoints.isNotEmpty()) routePoints[0] else Coord(
                CampusRunConstants.DEFAULT_CENTER_LAT, CampusRunConstants.DEFAULT_CENTER_LNG
            )
            buildDefaultRouteAround(c, 40.0)
        }
        resetProgress()
        running = true
        paused = false
        userPaused = false
        simulationSessionActive = true
        startDate = now
        lastTick = now
        lastStopReason = null
        stepHandler?.invoke()
        postChange()
        return true
    }

    fun stop() = stopWithReason("手动停止")

    fun stopWithReason(reason: String) {
        if (!running) return
        running = false
        userPaused = false
        paused = false
        lastStopReason = reason
        simulationSessionActive = false
        postChange()
    }

    fun resetProgress() {
        startDate = 0L
        lastTick = 0L
        traveled = 0.0
        laps = 0
        paused = false
        userPaused = false
        pauseElapsed = 0.0
        pauseDuration = 0.0
        pauseCount = 0
        totalSteps = 0.0
        totalStepsInt = 0L
        totalDistance = 0.0
        stepAcc = 0.0
        phaseBase = 0.0
        phaseBaseTime = 0.0
        resumeRamp = 0.0
        curvSmooth = 0.0
        visitedCheckpoints.clear()
        hist.clear()
        lastStopReason = null
    }

    fun togglePause(now: Long = nowProvider()) {
        if (!running) return
        userPaused = !userPaused
        lastTick = now
        postChange()
    }

    // ===================== tick =====================

    /**
     * 由外部计时器以约 1 Hz 调用。dt 的原始语义来自反编译：
     * `dt = now - _lastTick; if (dt <= 0) dt = 1.0; if (dt > 10.0) dt = 10.0`
     */
    fun tick(now: Long = nowProvider()) {
        if (!running) return
        var dt = (now - lastTick) / 1000.0
        if (dt <= 0.0) return
        if (dt > 10.0) dt = 10.0
        lastTick = now

        if (userPaused || fixedMode) return

        if (paused) {
            pauseElapsed += dt
            curvSmooth *= 0.8
            if (pauseElapsed >= pauseDuration) {
                paused = false
                pauseElapsed = 0.0
                pauseDuration = 0.0
            }
            recordSampleAt(now, totalSteps, totalDistance)
            stepHandler?.invoke()
            postChange()
            return
        }

        updateCadenceForTick(dt, elapsedSeconds())
        val v = currentEffectiveSpeed()
        var distance = v * dt
        if (!closedRoute) distance = min(distance, max(0.0, routeLength - totalDistance))
        else if (loopCount > 0) distance = min(distance, max(0.0, loopCount * routeLength - totalDistance))
        if (checkpointEnabled && checkpointCountValue > 0) {
            val next = (0 until checkpointCountValue).firstOrNull {
                it !in visitedCheckpoints && routeLength / checkpointCountValue * (it + 0.5) >= traveled - 0.001
            }
            if (next != null) {
                val ahead = routeLength / checkpointCountValue * (next + 0.5) - traveled
                if (ahead <= distance) {
                    distance = max(0.0, ahead)
                    visitedCheckpoints.add(next)
                    paused = true
                    pauseElapsed = 0.0
                    pauseDuration = 4.2 + Random.nextDouble(0.0, 3.2)
                    pauseCount++
                }
            }
        }
        advanceGaitBy(if (v > 0) distance / v else 0.0)
        totalDistance += distance
        traveled += distance
        while (closedRoute && routeLength > 0 && traveled >= routeLength - 0.000001) {
            traveled = max(0.0, traveled - routeLength)
            laps++
            visitedCheckpoints.clear()
        }
        updateCurvature()
        recordSampleAt(now, totalSteps, totalDistance)
        if (!closedRoute && traveled >= routeLength - 0.000001) {
            traveled = routeLength; laps = 1; stopWithReason("已到达路线终点"); return
        }
        if (loopCount > 0 && laps >= loopCount) {
            stopWithReason("已跑满设定圈数")
            return
        }
        stepHandler?.invoke()
        postChange()
    }

    private fun elapsedSeconds(): Double = elapsedMillis / 1000.0

    /** 距下一个还没停过的 checkpoint 还有多远；没有返回 -1。 */
    fun nextCheckpointDistanceAhead(d: Double): Double {
        if (checkpointCountValue <= 0 || routeLength <= 0.0) return -1.0
        val step = routeLength / checkpointCountValue
        for (i in 0 until checkpointCountValue) {
            val at = step * (i + 0.5)
            val delta = ((at - d) % routeLength + routeLength) % routeLength
            if (delta > 0.05 && delta < routeLength / checkpointCountValue && i !in visitedCheckpoints) return delta
        }
        return -1.0
    }

    fun distanceAtIndex(i: Int): Double {
        val g = geometry ?: return 0.0
        return g.distances.getOrElse(i) { 0.0 }
    }

    fun postChange() { onChange?.invoke() }

    // ===================== geometry readouts =====================

    fun headingAtDistance(d: Double): Double = geometry?.headingAt(d) ?: 0.0
    fun bearingFrom(a: Coord, to: Coord): Double = Geo.bearing(a, to)
    fun rawCurvature(): Double = geometry?.curvatureAt(traveled) ?: 0.0
    fun updateCurvature() {
        curvSmooth = curvSmooth * 0.9 + rawCurvature() * 0.1
    }
    fun currentCurvature(): Double = curvSmooth
    fun currentYawRateDegrees(): Double = Math.toDegrees(currentCurvature() * currentEffectiveSpeed())
    fun currentLateralAccel(): Double = currentEffectiveSpeed().pow(2) * currentCurvature()
    fun pauseProgress(): Double = if (pauseDuration <= 0.0) 0.0 else (pauseElapsed / pauseDuration).coerceIn(0.0, 1.0)
    fun pauseRemaining(): Double = max(0.0, pauseDuration - pauseElapsed)
    fun forceResume() { if (paused) { paused = false; pauseElapsed = 0.0; pauseDuration = 0.0 } }

    fun coordinateAtDistance(d: Double): Coord = geometry?.coordinateAt(d) ?: Coord.ZERO
    fun currentCoordinate(): Coord = if (fixedMode) routePoints.firstOrNull() ?: Coord.ZERO else coordinateAtDistance(traveled)
    fun currentCourse(): Double = headingAtDistance(traveled)
    fun currentAltitude(): Double = altitudeMeters

    /** 轻微的地图抖动（原 _gpsJitPh[2] 双相位、米级噪声）。 */
    fun jitteredMapCoordinate(): Coord {
        if (jitterMeters == 0.0) return currentCoordinate()
        val t = nowProvider() / 1000.0
        val n = sin(t * 1.37 + gpsJitPh[0]) * 0.6 + sin(t * 0.61 + gpsJitPh[1]) * 0.3
        val e = cos(t * 1.11 + gpsJitPh[1]) * 0.5 + sin(t * 0.73 + gpsJitPh[0]) * 0.3
        val scale = jitterMeters / max(1.0, kotlin.math.hypot(n, e))
        return Geo.offset(currentCoordinate(), n * scale, e * scale)
    }

    fun sampleSpeed(): Double = speed

    fun locationFromMapCoordinate(c: Coord, spd: Double, at: Long): SimLocation {
        // 地图坐标(GCJ-02)→系统坐标(WGS-84)，与原 _mapToSystem 的用途一致。
        val w = Geo.mapToSystem(c)
        return SimLocation(w.lat, w.lng, currentAltitude(), accuracyMeters, 3.0, currentCourse(), spd, at)
    }

    fun makeLocation(): SimLocation = locationFromMapCoordinate(if (paused || userPaused || fixedMode) currentCoordinate() else jitteredMapCoordinate(), currentEffectiveSpeed(), nowProvider())
    fun makeAMapLocation(): SimLocation = locationFromMapCoordinate(currentCoordinate(), currentEffectiveSpeed(), nowProvider())

    fun markStopReason(reason: String) { lastStopReason = reason }

    // ===================== cadence / gait =====================

    fun cadenceJitterAt(t: Double): Double {
        val base = sin(t * 1.9 + jitterPh[0]) * 0.016 + sin(t * 0.47 + jitterPh[1]) * 0.011
        return 1.0 + base
    }

    /**
     * 步频自适应：把「步长 = speed*60/cadence」约束在人类合理范围并做平滑；
     * 常量来自反编译（v24 分档 0.8 / 1.8 / 6.5，步长区间 0.3–0.8 / 0.4–1.05 / 0.5–2.7 / 0.5–1.95，
     * 起步 40 秒内用 speed*32+98 的经验公式，钳制 105–212，最后 35–265 步/分）。
     */
    fun updateCadenceForTick(dt: Double, t: Double): Double {
        val target = cadence
        cadenceAdjusted = false
        val stride = if (cadence <= 0.0) 0.0 else speed * 60.0 / cadence
        val maxStride: Double
        val minStride: Double
        when {
            stride < 0.05 -> { maxStride = Double.MAX_VALUE; minStride = 0.0 }
            stride < 0.8 -> { maxStride = 0.8; minStride = 0.3 }
            stride < 1.8 -> { maxStride = 1.05; minStride = 0.4 }
            stride < 6.5 -> { maxStride = 2.7; minStride = 0.5 }
            else -> { maxStride = 1.95; minStride = 0.5 }
        }
        var v = target
        if (stride > maxStride && maxStride > 0.0) { v = speed * 60.0 / maxStride; cadenceAdjusted = true }
        if (stride < minStride && minStride > 0.0) { v = speed * 60.0 / minStride; cadenceAdjusted = true }
        v = v.coerceIn(35.0, 265.0)
        resumeRamp = (t / 2.5).coerceIn(0.0, 1.0)
        cadenceEff = v * (resumeRamp * 0.45 + 0.55) * cadenceJitterAt(t)
        cadenceEff = cadenceEff.coerceIn(35.0, 265.0)
        return cadenceEff
    }

    fun currentEffectiveSpeed(): Double = if (paused || userPaused || fixedMode || !running) 0.0 else sampleSpeed()
    fun effectiveCadence(): Double = cadenceEff
    fun strideLength(): Double = if (cadenceEff <= 0.0) 0.0 else currentEffectiveSpeed() * 60.0 / cadenceEff

    /** 累计步数：`_totalSteps`（double 累加） / `_totalStepsInt`（取整后的总数）。 */
    fun totalSteps(): Double = totalSteps
    fun totalStepsIntValue(): Long = totalStepsInt

    /**
     * `advanceGaitBy:`：把 cadenceEff/60 * dt 累进 `_stepAcc`，每满 1 记一步；
     * 同时把 `_totalDistance` 加上 cadence*dt（原实现四次展开的量）。
     */
    fun advanceGaitBy(dt: Double): Long {
        if (dt <= 0.0) return totalStepsInt
        val stepsPerSec = max(cadenceEff, 0.0) / 60.0
        val add = stepsPerSec * dt
        stepAcc += add
        while (stepAcc >= 1.0) {
            stepAcc -= 1.0
            totalStepsInt += 1
        }
        totalSteps += add
        phaseBase = (phaseBase + add) % 2.0
        phaseBaseTime = nowProvider() / 1000.0
        return totalStepsInt
    }

    fun cadenceAdvice(): String {
        val stride = strideLength()
        return when {
            cadenceEff <= 0.0 || speed <= 0.0 -> "速度是 0，没有步"
            stride > 1.05 -> "步长 %.2f 米超人体上限 → 自动抬到 %.0f 步/分".format(stride, speed * 60.0 / 1.05)
            stride < 0.4 -> "步长 %.2f 米太小 → 自动降到 %.0f 步/分".format(stride, speed * 60.0 / 0.4)
            else -> "步长 %.2f 米 · %s · 已跑 %d 步".format(stride, "正常", totalStepsInt)
        }
    }

    fun gaitPhaseRadians(): Double = (phaseBase * Math.PI) % (2 * Math.PI)

    // ===================== history =====================

    private fun recordSampleAt(t: Long, steps: Double, dist: Double) {
        if (hist.isEmpty() || t - hist.last().t >= 1000L) {
            hist.addLast(Hist(t, steps, dist, cadenceEff))
            while (hist.size > histCap) hist.removeFirst()
        }
    }

    fun sampleAt(t: Long, steps: Double, dist: Double) = recordSampleAt(t, steps, dist)

    fun stepsSinceDate(since: Long): Double {
        val first = hist.firstOrNull { it.t >= since } ?: return 0.0
        return totalSteps - first.steps
    }
    fun distanceSinceDate(since: Long): Double {
        val first = hist.firstOrNull { it.t >= since } ?: return 0.0
        return totalDistance - first.dist
    }
    fun stepsFrom(from: Long, to: Long): Double {
        val a = hist.firstOrNull { it.t >= from }?.steps ?: return 0.0
        val b = hist.lastOrNull { it.t <= to }?.steps ?: return 0.0
        return b - a
    }
    fun distanceFrom(from: Long, to: Long): Double {
        val a = hist.firstOrNull { it.t >= from }?.dist ?: return 0.0
        val b = hist.lastOrNull { it.t <= to }?.dist ?: return 0.0
        return b - a
    }
    fun averageCadenceFrom(from: Long, to: Long): Double {
        val n = hist.count { it.t in from..to }
        if (n == 0) return 0.0
        return hist.filter { it.t in from..to }.sumOf { it.cadence } / n
    }

    // ===================== config =====================

    fun applyConfig(c: EngineConfig) {
        speed = c.speed; cadence = c.cadence; loopCount = c.loopCount
        hideNfc = c.hideNfc; fusionEnabled = c.fusionEnabled; checkpointEnabled = c.checkpointEnabled
        fixedMode = c.fixedMode
        closedRoute = c.closedRoute; jitterMeters = c.jitterMeters; altitudeMeters = c.altitudeMeters; accuracyMeters = c.accuracyMeters
    }

    fun toConfig(): EngineConfig = EngineConfig(
        speed = speed, cadence = cadence, loopCount = loopCount, hideNfc = hideNfc,
        fusionEnabled = fusionEnabled, checkpointEnabled = checkpointEnabled, fixedMode = fixedMode,
        closedRoute = closedRoute, jitterMeters = jitterMeters, altitudeMeters = altitudeMeters, accuracyMeters = accuracyMeters
    )

    fun saveConfig(): EngineConfig = toConfig()
    fun loadConfig(c: EngineConfig) = applyConfig(c)
}
