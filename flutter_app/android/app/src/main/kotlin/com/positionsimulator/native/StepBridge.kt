package com.positionsimulator.native

import android.content.Context
import android.content.Intent

/**
 * 步频模拟对外共享：把当前累计步数 / 步频写入 SharedPreferences，并广播变化。
 * 其它应用可通过 [StepSnapshotProvider]（content://com.positionsimulator.steps）或
 * 动态注册 [StepBridge.ACTION] 广播接收器读取。
 */
object StepBridge {
    const val ACTION = "com.positionsimulator.STEP_SNAPSHOT"
    const val PREFS = "step_bridge"
    val COLUMNS = listOf("steps", "cadence", "distance_m", "running", "updated_at")

    fun update(
        context: Context,
        steps: Long,
        cadence: Double,
        distance: Double,
        running: Boolean,
        walking: Boolean = false,
    ) {
        val now = System.currentTimeMillis()
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putLong("steps", steps)
            .putFloat("cadence", cadence.toFloat())
            .putFloat("distance_m", distance.toFloat())
            .putBoolean("running", running)
            .putBoolean("walking", walking)
            .putLong("updated_at", now)
            .apply()
        runCatching {
            context.sendBroadcast(
                Intent(ACTION)
                    .putExtra("steps", steps)
                    .putExtra("cadence", cadence)
                    .putExtra("distance_m", distance)
                    .putExtra("running", running)
                    .putExtra("updated_at", now),
            )
        }
    }
}
