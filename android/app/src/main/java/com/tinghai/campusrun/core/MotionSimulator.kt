package com.tinghai.campusrun.core

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

data class Vec3(val x: Double, val y: Double, val z: Double)
data class MotionAttitude(
    val roll: Double, val pitch: Double, val yaw: Double,
    val quaternion: DoubleArray, val rotationMatrix: DoubleArray
)
data class FakeGyroData(val rotationRate: Vec3, val timestamp: Long)
data class FakeAccelerometerData(val acceleration: Vec3, val timestamp: Long)
data class FakeMagnetometerData(val magneticField: Vec3, val timestamp: Long)
data class FakeDeviceMotion(
    val timestamp: Long, val rotationRate: Vec3, val attitude: MotionAttitude,
    val gravity: Vec3, val userAcceleration: Vec3, val magneticField: Vec3, val heading: Double
)
data class FakeMotionActivity(
    val startDate: Long, val confidence: Int,
    val running: Boolean, val walking: Boolean, val stationary: Boolean,
    val cycling: Boolean = false, val automotive: Boolean = false, val unknown: Boolean = true
)
data class FakePedometerData(
    val startDate: Long, val endDate: Long, val numberOfSteps: Int,
    val distance: Double, val floorsAscended: Int = 0, val floorsDescended: Int = 0,
    val currentCadence: Double = 0.0, val currentPace: Double = 0.0,
    val averageActivePace: Double = 0.0
)

/**
 * 传感器模拟：对应 iOS 的 THMotionSimulator（56 个方法）。
 * 提供 CMDeviceMotion/CMGyroData/CMAccelerometerData/CMMagnetometerData/
 * CMMotionActivity/CMAttitude 等类的替身数据。
 */
class MotionSimulator {
    /** 三种可选手型 + 自动。字符串来自 __thcrypt。 */
    enum class Profile(val title: String, val short: String) {
        NATURAL("自然摆臂（手拿 / 裤兜）", "自然摆臂"),
        STEADY("平稳固定（臂包 / 腰包）", "平稳固定"),
        HANDSHAKE("手持晃动（边走边刷）", "手持晃动"),
        AUTO("自动判断（按配速自己选）", "自动")
    }

    var enabled: Boolean = false
    var profile: Int = 0  // 0=自然摆臂 1=平稳固定 2=手持晃动 3=自动
    var pulseCount: Long = 0
        private set
    var authorizationGeneration: Long = 0
        private set
    val subscriberCount: Int get() = subscribers.size
    private val subscribers = HashSet<Int>()
    private var phase = 0.0

    fun profileTitle(): String = Profile.values().getOrElse(profile) { Profile.NATURAL }.title

    /** 自动判断：按配速（m/s）选一个近似手型。 */
    fun autoDetectedProfile(speed: Double): Profile = when {
        speed < 1.8 -> Profile.NATURAL
        speed < 3.5 -> Profile.STEADY
        else -> Profile.HANDSHAKE
    }

    fun effectiveProfile(speed: Double): Profile =
        if (profile == 3) autoDetectedProfile(speed) else Profile.values().getOrElse(profile) { Profile.NATURAL }

    private fun amp(p: Profile): Double = when (p) {
        Profile.NATURAL -> 0.16; Profile.STEADY -> 0.045; Profile.HANDSHAKE -> 0.32; else -> 0.16
    }

    fun tick(dt: Double, cadence: Double, speed: Double) {
        if (!enabled) return
        phase += dt * (cadence / 60.0) * 2 * PI
        if (phase > 2 * PI) phase %= 2 * PI
    }

    fun currentGravity(): Vec3 = Vec3(0.0, -0.35, -0.94)

    fun currentUserAcceleration(speed: Double = 2.49): Vec3 {
        val a = amp(effectiveProfile(speed))
        return Vec3(a * sin(phase), a * 0.6 * cos(phase * 2), a * 0.8 * sin(phase * 0.5))
    }

    fun currentRotationRate(speed: Double = 2.49): Vec3 {
        val a = amp(effectiveProfile(speed))
        return Vec3(a * 0.3 * sin(phase), a * 0.5 * cos(phase), 0.05 + a * 0.8 * sin(phase * 0.5))
    }

    fun currentAttitude(): MotionAttitude {
        val roll = 0.03 * sin(phase)
        val pitch = 0.02 * cos(phase)
        val yaw = 0.01 * sin(phase * 0.5)
        val cr = cos(roll / 2); val sr = sin(roll / 2); val cp = cos(pitch / 2); val sp = sin(pitch / 2)
        val cy = cos(yaw / 2); val sy = sin(yaw / 2)
        val q = doubleArrayOf(sr * cp * cy - cr * sp * sy, cr * sp * cy + sr * cp * sy,
            cr * cp * sy - sr * sp * cy, cr * cp * cy + sr * sp * sy)
        val m = doubleArrayOf(1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0)
        return MotionAttitude(roll, pitch, yaw, q, m)
    }

    fun currentMagneticField(): Vec3 = Vec3(18.0 + sin(phase) * 1.5, -0.6, -43.0)
    fun currentHeading(): Double = (phase * 57.29578) % 360.0

    fun deviceMotionSample(speed: Double = 2.49): FakeDeviceMotion = FakeDeviceMotion(
        System.currentTimeMillis(), currentRotationRate(speed), currentAttitude(),
        currentGravity(), currentUserAcceleration(speed), currentMagneticField(), currentHeading()
    )
    fun gyroSample(speed: Double = 2.49) = FakeGyroData(currentRotationRate(speed), System.currentTimeMillis())
    fun accelerometerSample(speed: Double = 2.49): FakeAccelerometerData {
        val u = currentUserAcceleration(speed); val g = currentGravity()
        return FakeAccelerometerData(Vec3(g.x + u.x, g.y + u.y, g.z + u.z), System.currentTimeMillis())
    }
    fun magnetometerSample() = FakeMagnetometerData(currentMagneticField(), System.currentTimeMillis())
    fun activitySample(speed: Double = 2.49): FakeMotionActivity =
        FakeMotionActivity(System.currentTimeMillis(), 2, running = speed > 1.2, walking = speed <= 1.2, stationary = speed == 0.0)

    fun subscribe(owner: Int, interval: Double): Boolean {
        subscribers.add(owner); return true
    }
    fun unsubscribe(owner: Int) { subscribers.remove(owner) }
    fun notifyPulse() { pulseCount++; authorizeGenerationIfNeeded() }
    private fun authorizeGenerationIfNeeded() { authorizationGeneration = pulseCount / 100 }
    fun resetClock() { phase = 0.0; pulseCount = 0 }
}
