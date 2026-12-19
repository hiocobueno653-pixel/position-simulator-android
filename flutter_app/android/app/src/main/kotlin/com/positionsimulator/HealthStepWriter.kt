package com.positionsimulator

import android.app.Activity
import android.content.Context
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.metadata.Metadata
import kotlinx.coroutines.runBlocking
import java.time.Instant
import java.time.ZoneOffset

/**
 * 把模拟步数写入 Health Connect —— Android 官方的跨应用健康/步数数据平台。
 * 其他应用（Google 健身、健康连接授权的计步/运动应用）可通过 READ_STEPS 权限读到这些 StepsRecord。
 * 该通道无需 root，也不依赖 Samsung/小米等厂商私有计步接口。
 */
object HealthStepWriter {
    const val REQUEST_CODE = 7441

    fun sdkStatus(context: Context): Int = try {
        HealthConnectClient.getSdkStatus(context)
    } catch (_: Throwable) {
        1
    }

    fun hasPermission(context: Context): Boolean = try {
        val client = HealthConnectClient.getOrCreate(context)
        val granted = runBlocking { client.permissionController.getGrantedPermissions() }
        granted.contains(HealthPermission.getWritePermission(StepsRecord::class))
    } catch (_: Throwable) {
        false
    }

    fun requestPermission(activity: Activity) {
        try {
            val contract = PermissionController.createRequestPermissionResultContract()
            val perms = setOf(HealthPermission.getWritePermission(StepsRecord::class))
            activity.startActivityForResult(contract.createIntent(activity, perms), REQUEST_CODE)
        } catch (_: Throwable) {
            // Health Connect 不可用时静默忽略，界面通过 sdkStatus 给出提示。
        }
    }

    fun writeSteps(context: Context, steps: Long, startMs: Long, endMs: Long): Boolean {
        if (steps <= 0 || endMs <= startMs) return false
        return try {
            val client = HealthConnectClient.getOrCreate(context)
            val offset = ZoneOffset.systemDefault().rules.getOffset(Instant.ofEpochMilli(endMs))
            runBlocking {
                client.insertRecords(
                    listOf(
                        StepsRecord(
                            startTime = Instant.ofEpochMilli(startMs),
                            endTime = Instant.ofEpochMilli(endMs),
                            startZoneOffset = offset,
                            endZoneOffset = offset,
                            count = steps,
                            metadata = Metadata.manualEntry(),
                        ),
                    ),
                )
            }
            true
        } catch (_: Throwable) {
            false
        }
    }
}
