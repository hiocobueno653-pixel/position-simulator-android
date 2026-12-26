package com.wayspace

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Build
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

    /**
     * 拉起 Health Connect 步数写入授权页；优先使用官方 PermissionController 授权弹窗，
     * 部分机型无法拉起时依次兜底到系统健康连接应用权限页与健康连接设置页，并返回结构化结果。
     */
    fun requestPermission(activity: Activity): Map<String, Any?> {
        val status = sdkStatus(activity)
        val perms = setOf(HealthPermission.getWritePermission(StepsRecord::class))
        if (status == HealthConnectClient.SDK_AVAILABLE) {
            try {
                val contract = PermissionController.createRequestPermissionResultContract()
                val intent = contract.createIntent(activity, perms)
                activity.startActivityForResult(intent, REQUEST_CODE)
                return mapOf("ok" to true, "status" to status, "method" to "permission_controller")
            } catch (_: Throwable) {
                // 继续尝试下方系统兜底入口。
            }
        }
        val fallbacks = buildList<Pair<String, Intent>> {
            if (Build.VERSION.SDK_INT >= 34) {
                add(
                    "manage_permissions" to Intent("android.health.connect.action.MANAGE_HEALTH_PERMISSIONS")
                        .putExtra(Intent.EXTRA_PACKAGE_NAME, activity.packageName),
                )
            }
            add("health_settings" to Intent(HealthConnectClient.ACTION_HEALTH_CONNECT_SETTINGS))
            if (Build.VERSION.SDK_INT >= 34) {
                add("health_home" to Intent("android.health.connect.action.HEALTH_HOME_SETTINGS"))
            }
        }
        for ((method, intent) in fallbacks) {
            try {
                activity.startActivityForResult(intent, REQUEST_CODE)
                return mapOf("ok" to true, "status" to status, "method" to method)
            } catch (_: Throwable) {
                // 尝试下一个兜底入口。
            }
        }
        val error = when (status) {
            HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED ->
                "请先在系统或应用商店更新 Health Connect（健康连接）"
            else -> "当前设备未启用 Health Connect，请检查系统健康连接设置"
        }
        return mapOf("ok" to false, "status" to status, "error" to error)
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
