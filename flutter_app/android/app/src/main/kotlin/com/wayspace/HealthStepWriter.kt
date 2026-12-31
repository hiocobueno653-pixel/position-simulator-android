package com.wayspace

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.StepsCadenceRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.metadata.Device
import androidx.health.connect.client.records.metadata.Metadata
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import java.time.Instant
import java.time.ZoneOffset
import kotlin.math.max
import kotlin.math.min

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

    /**
     * 同时写入 Health Connect 的步数（StepsRecord）与步频（StepsCadenceRecord，同属 WRITE_STEPS 权限）。
     * 模拟步数如实标记为 manualEntry（由应用生成、并非设备传感器自动采集），不伪装成手机自动记录；
     * 传入稳定的 clientRecordId 时由 Health Connect 按记录 ID 幂等覆盖，超时重试不会重复累计。
     * 返回结构化结果与失败原因。
     */
    fun writeSteps(
        context: Context,
        steps: Long,
        startMs: Long,
        endMs: Long,
        cadence: Double = 0.0,
        clientRecordId: String? = null,
    ): Map<String, Any?> {
        if (steps <= 0 || endMs <= startMs) {
            return mapOf("ok" to false, "error" to "无效的步数或时间区间")
        }
        return try {
            val client = HealthConnectClient.getOrCreate(context)
            val startInstant = Instant.ofEpochMilli(startMs)
            val endInstant = Instant.ofEpochMilli(endMs)
            val startOffset = ZoneOffset.systemDefault().rules.getOffset(startInstant)
            val endOffset = ZoneOffset.systemDefault().rules.getOffset(endInstant)
            val device = Device(
                type = Device.TYPE_PHONE,
                manufacturer = Build.MANUFACTURER?.takeIf { it.isNotBlank() },
                model = Build.MODEL?.takeIf { it.isNotBlank() },
            )
            // 稳定的 clientRecordId（同一时间窗补写复用同一 ID）+ manualEntry 来源标识。
            val recordId = clientRecordId?.trim()?.takeIf { it.isNotEmpty() }
            val meta = if (recordId != null) {
                Metadata.manualEntry(recordId, 1L, device)
            } else {
                Metadata.manualEntry(device)
            }
            val stepsRecord = StepsRecord(
                startTime = startInstant,
                endTime = endInstant,
                startZoneOffset = startOffset,
                endZoneOffset = endOffset,
                count = steps,
                metadata = meta,
            )
            val durationMs = max(1L, endMs - startMs)
            val derivedRate = steps * 60_000.0 / durationMs
            val rate = (if (cadence.isFinite() && cadence > 1.0) cadence else derivedRate)
                .coerceIn(1.0, 400.0)
            val sampleCount = min(12, max(1, (durationMs / 5000L).toInt()))
            val samples = buildList {
                for (i in 0 until sampleCount) {
                    val t = if (sampleCount == 1) {
                        startMs + durationMs / 2
                    } else {
                        startMs + (durationMs * i) / (sampleCount - 1)
                    }.coerceIn(startMs, endMs)
                    add(StepsCadenceRecord.Sample(Instant.ofEpochMilli(t), rate))
                }
            }
            val cadenceRecord = StepsCadenceRecord(
                startTime = startInstant,
                endTime = endInstant,
                startZoneOffset = startOffset,
                endZoneOffset = endOffset,
                samples = samples,
                metadata = meta,
            )
            runBlocking {
                try {
                    // 10 秒超时早于 Dart 侧 15 秒超时，超时后返回结构化失败并依靠 clientRecordId 幂等补写。
                    withTimeout(WRITE_TIMEOUT_MS) {
                        client.insertRecords(listOf<Record>(stepsRecord, cadenceRecord))
                    }
                } catch (_: IllegalArgumentException) {
                    // 极少数旧版实现不支持 StepsCadenceRecord 时退回仅写步数，不阻断步数入库。
                    withTimeout(WRITE_TIMEOUT_MS) {
                        client.insertRecords(listOf<Record>(stepsRecord))
                    }
                }
            }
            mapOf("ok" to true, "steps" to steps, "cadence" to rate)
        } catch (e: Throwable) {
            val raw = e.message.orEmpty()
            val msg = when {
                e is TimeoutCancellationException -> "写入健康连接超时，稍后自动补写"
                e is SecurityException &&
                    (raw.contains("background", ignoreCase = true) ||
                        raw.contains("foreground", ignoreCase = true)) ->
                    "系统限制后台写入健康连接，回到前台后自动补写"
                e is SecurityException -> "缺少 Health Connect 步数写入权限"
                else -> raw.ifBlank { e.javaClass.simpleName }
            }
            mapOf("ok" to false, "error" to msg)
        }
    }

    private const val WRITE_TIMEOUT_MS = 10_000L
}
