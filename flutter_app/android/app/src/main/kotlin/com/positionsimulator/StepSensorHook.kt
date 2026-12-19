package com.positionsimulator

import android.content.Context
import android.database.ContentObserver
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.Uri
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import de.robv.android.xposed.IXposedHookLoadPackage
import de.robv.android.xposed.XC_MethodHook
import de.robv.android.xposed.XposedBridge
import de.robv.android.xposed.XposedHelpers
import de.robv.android.xposed.callbacks.XC_LoadPackage
import java.util.Collections
import java.util.IdentityHashMap
import kotlin.math.cos
import kotlin.math.sin

/**
 * LSPosed 步频注入模块（与主应用同一 APK）。
 *
 * Android 的普通应用无法写系统 SensorManager；网上通用的做法是 LSPosed/Xposed 在目标 App 进程内
 * hook 传感器回调。本模块在 LSPosed 中启用「位置模拟」并勾选目标 App 作用域后生效：
 *  - 拦截目标 App 注册的 SensorEventListener.onSensorChanged：把加速度计 / 线性加速度事件
 *    改写成当前「步频」的正弦步态波形（每步一个峰）；
 *  - 同时按步频合成 TYPE_STEP_DETECTOR / TYPE_STEP_COUNTER 事件；
 *  - 数据来源是主应用的只读 ContentProvider: content://com.positionsimulator.steps/current
 *    （steps / cadence / distance_m / running）。
 */
class StepSensorHook : IXposedHookLoadPackage {
    override fun handleLoadPackage(lpparam: XC_LoadPackage.LoadPackageParam) {
        if (lpparam.packageName == "com.positionsimulator") return
        try {
            XposedBridge.log("StepSensorHook: loading in ${lpparam.packageName}")
            SensorStepInjector.install(lpparam.classLoader)
        } catch (t: Throwable) {
            XposedBridge.log("StepSensorHook: install failed: $t")
        }
    }
}

object SensorStepInjector {
    private const val PROVIDER = "content://com.positionsimulator.steps/current"

    private val sessions = Collections.synchronizedList(ArrayList<Session>())
    private val hookedClasses: MutableSet<Class<*>> =
        Collections.synchronizedSet(Collections.newSetFromMap(IdentityHashMap()))

    private class Session(
        val listener: SensorEventListener,
        val sensor: Sensor,
    ) {
        var phase = 0.0
        var detectorAcc = 0.0
        var lastCounterEmit = 0L
        var lastEvent: SensorEvent? = null
    }

    @Volatile private var cadence = 0.0
    @Volatile private var steps = 0L
    @Volatile private var running = false
    @Volatile private var lastPoll = 0L

    private var worker: HandlerThread? = null
    private var handler: Handler? = null
    private var started = false

    @Synchronized
    private fun ensureLoop() {
        if (started) return
        started = true
        val t = HandlerThread("StepSensorHook").also { it.start() }
        worker = t
        handler = Handler(t.looper).also { it.postDelayed(::tick, 20) }
    }

    fun install(classLoader: ClassLoader) {
        val sm = XposedHelpers.findClass("android.hardware.SensorManager", classLoader)

        XposedBridge.hookAllMethods(sm, "registerListener", object : XC_MethodHook() {
            override fun afterHookedMethod(param: XC_MethodHook.MethodHookParam) {
                try {
                    val args = param.args
                    val listener = args.firstOrNull { it is SensorEventListener } as? SensorEventListener
                        ?: return
                    val sensor = args.firstOrNull { it is Sensor } as? Sensor ?: return
                    val type = sensor.type
                    if (type != Sensor.TYPE_ACCELEROMETER &&
                        type != Sensor.TYPE_LINEAR_ACCELERATION &&
                        type != Sensor.TYPE_STEP_DETECTOR &&
                        type != Sensor.TYPE_STEP_COUNTER
                    ) return
                    addSession(listener, sensor)
                } catch (t: Throwable) {
                    XposedBridge.log("StepSensorHook register hook: $t")
                }
            }
        })

        XposedBridge.hookAllMethods(sm, "unregisterListener", object : XC_MethodHook() {
            override fun afterHookedMethod(param: XC_MethodHook.MethodHookParam) {
                val listener = param.args.firstOrNull { it is SensorEventListener } as? SensorEventListener
                    ?: return
                synchronized(sessions) { sessions.removeAll { it.listener === listener } }
            }
        })
    }

    private fun addSession(listener: SensorEventListener, sensor: Sensor) {
        synchronized(sessions) {
            if (sessions.any { it.listener === listener && it.sensor === sensor }) return
            sessions.add(Session(listener, sensor))
        }
        ensureLoop()
        try {
            hookListenerClass(listener.javaClass)
        } catch (t: Throwable) {
            XposedBridge.log("StepSensorHook listener hook: $t")
        }
    }

    private fun hookListenerClass(clazz: Class<*>) {
        if (!hookedClasses.add(clazz)) return
        val m = XposedHelpers.findMethodBestMatch(clazz, "onSensorChanged", SensorEvent::class.java)
        XposedBridge.hookMethod(m, object : XC_MethodHook() {
            override fun beforeHookedMethod(param: XC_MethodHook.MethodHookParam) {
                try {
                    val ev = param.args[0] as? SensorEvent ?: return
                    val sensor = ev.sensor ?: return
                    val type = sensor.type
                    val session = synchronized(sessions) { sessions.firstOrNull { it.listener.javaClass == clazz } }
                    if (type == Sensor.TYPE_ACCELEROMETER || type == Sensor.TYPE_LINEAR_ACCELERATION) {
                        if (!isActive()) return
                        fillAccel(ev, type == Sensor.TYPE_ACCELEROMETER)
                        session?.lastEvent = ev
                    } else if (type == Sensor.TYPE_STEP_DETECTOR || type == Sensor.TYPE_STEP_COUNTER) {
                        session?.lastEvent = ev
                    }
                } catch (t: Throwable) {
                    XposedBridge.log("StepSensorHook onSensorChanged: $t")
                }
            }
        })
    }

    private fun isActive(): Boolean {
        pollIfNeeded()
        return running && cadence > 0.0
    }

    private fun pollIfNeeded() {
        val now = SystemClock.elapsedRealtime()
        if (now - lastPoll < 500) return
        lastPoll = now
        try {
            val app = XposedHelpers.callStaticMethod(
                XposedHelpers.findClass("android.app.ActivityThread", null),
                "currentApplication",
            ) as? Context
            val context = app ?: return
            val cursor = context.contentResolver.query(Uri.parse(PROVIDER), null, null, null, null) ?: return
            cursor.use {
                if (it.moveToFirst()) {
                    val iSteps = it.getColumnIndex("steps")
                    val iCad = it.getColumnIndex("cadence")
                    val iRun = it.getColumnIndex("running")
                    if (iSteps >= 0) steps = it.getLong(iSteps)
                    if (iCad >= 0) cadence = it.getDouble(iCad)
                    if (iRun >= 0) running = it.getInt(iRun) == 1
                }
            }
        } catch (_: Throwable) {
            // 主应用未运行 / provider 不可达时保持静默，不打断目标 App
        }
    }

    private fun tick() {
        try {
            pollIfNeeded()
            if (running && cadence > 0.0) {
                val now = SystemClock.elapsedRealtime()
                for (s in synchronized(sessions) { sessions.toList() }) {
                    when (s.sensor.type) {
                        Sensor.TYPE_STEP_DETECTOR -> {
                            // 步频：每步一个事件
                            s.detectorAcc += 0.02 * cadence / 60.0
                            while (s.detectorAcc >= 1.0) {
                                s.detectorAcc -= 1.0
                                emit(s, 1f)
                            }
                        }
                        Sensor.TYPE_STEP_COUNTER -> {
                            if (now - s.lastCounterEmit >= 500) {
                                s.lastCounterEmit = now
                                emit(s, steps.toFloat())
                            }
                        }
                    }
                }
            }
            handler?.postDelayed(::tick, 20)
        } catch (_: Throwable) {
            handler?.postDelayed(::tick, 20)
        }
    }

    private fun emit(s: Session, value: Float) {
        try {
            val ev = newEvent(s.sensor, 1) ?: return
            ev.values[0] = value
            ev.timestamp = System.nanoTime()
            s.listener.onSensorChanged(ev)
        } catch (_: Throwable) {}
    }

    private fun fillAccel(ev: SensorEvent, withGravity: Boolean) {
        val t = SystemClock.elapsedRealtime() / 1000.0
        val phase = (t * cadence / 60.0) * 2.0 * Math.PI
        val a = 0.55
        ev.values[0] = (a * sin(phase)).toFloat()
        ev.values[1] = (0.28 * cos(phase * 2.0)).toFloat()
        ev.values[2] = (if (withGravity) 9.80665 + 0.45 * sin(phase) else 0.45 * sin(phase)).toFloat()
        ev.accuracy = 3
        ev.timestamp = System.nanoTime()
    }

    private fun newEvent(sensor: Sensor, size: Int): SensorEvent? {
        return try {
            val c = SensorEvent::class.java.getDeclaredConstructor(Int::class.javaPrimitiveType)
            c.isAccessible = true
            val ev = c.newInstance(size)
            XposedHelpers.setObjectField(ev, "sensor", sensor)
            ev
        } catch (_: Throwable) {
            null
        }
    }
}
