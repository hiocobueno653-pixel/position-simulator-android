# 步频模拟与计步（免 root）

入口：开始页「更多设置 → 步频与计步」，或 设置 → 步频与计步。

步频模拟**不需要 root、不需要 LSPosed，也不需要刷任何模块**。应用在模拟运行时按设定步频产生步数，并通过下面三条标准通道对外共享（Android 不允许普通应用直接改写系统 `SensorManager` 的硬件传感器数据）。

## 步频与步数的产生

- 运行路线时按设定步频（最低 100 步/分，叠加配速变化与自然节律）持续推进步频与累计步数。
- 定点模式下拖动 360° 摇杆移动时同样按设定步频推进步数与累计里程；定点静止、暂停、停止时步频输出为 0。
- 步频在「开始 → 速度切换」（步行 115 / 慢跑 170 / 快跑 188 / 骑行 100 / 驾车 100 对应踏频）、「运动参数」或悬浮窗切换速度档位时同步更新。

## 1. Health Connect 的 StepsRecord（推荐）

- 开关：「步频与计步 → 写入 Health Connect 步数」；首次使用点「授权 Health Connect 步数权限」。
- 权限：`android.permission.health.WRITE_STEPS`（Manifest 已声明）。
- 运行时：约每 1 秒把新增步数写成一条 `StepsRecord(startTime, endTime, count, metadata)` 插入 Health Connect；每 10 秒或满 20 步批量写入，暂停/结束时强制冲刷尾段。
- 来源标识：模拟步数使用 `Metadata.manualEntry(device, clientRecordId, version)`，如实标记为应用生成（非设备传感器自动采集），不伪装成手机自动记录。
- 幂等与补写：每段带确定性 `clientRecordId`（`wayspace-steps-<startMs>-<endMs>`），超时重试会被 Health Connect 视为同一条记录而覆盖，不会重复累计；失败/超时/权限撤回期间的待补写分段持久化在本机 `position_simulator.health.pending.v1`，重新授权或回到前台后自动补写，进程回收不丢步。
- 统计口径：界面「本次已写入」只统计当前（或刚结束的）运行会话；测试写入不会修改开关或计入本次统计。
- 其他应用读取：申请 Health Connect 的 `READ_STEPS` 即可看到这些步数记录（Android 14+ Health Connect 系统内置；旧系统需安装 Health Connect App）。

## 2. 只读 ContentProvider（其他应用直接 query）

```
ContentResolver.query(Uri.parse("content://com.wayspace.steps/current"), null, null, null, null)
```

单行，列：

| 列 | 含义 |
|---|---|
| steps | 当前模拟累计步数 |
| cadence | 当前步频（步/分；暂停或静止时为 0） |
| distance_m | 累计距离（米） |
| running | 1 运行中 / 0 未运行或已暂停 |
| updated_at | 更新时间（ms） |

声明：`<provider android:name=".native.StepSnapshotProvider" android:authorities="com.wayspace.steps" android:exported="true" />`

## 3. 广播（运行中每 1 秒）

动态注册 `BroadcastReceiver` 监听 `com.wayspace.STEP_SNAPSHOT`，Intent extras：
`steps`(long)、`cadence`(double)、`distance_m`(double)、`running`(boolean)、`updated_at`(long)。

## 实现位置

- `flutter_app/lib/src/state/app_state.dart` 的 `stepBridgeSnapshot` / `_publishStepBridge()`：`_tick()` 每 4 个 tick（1s）调用一次 `stepBridgeUpdate`；`healthWrite` 开启且有授权时发送 `healthWriteSteps`。暂停／继续时立即重新发布，暂停或静止（含起点定点等待）时 `cadence` 输出 0、`running` 为 false。
- `flutter_app/android/app/src/main/kotlin/com/wayspace/native/StepBridge.kt`（写 SharedPreferences + 发广播）
- `flutter_app/android/app/src/main/kotlin/com/wayspace/native/StepSnapshotProvider.kt`（ContentProvider）
- `flutter_app/android/app/src/main/kotlin/com/wayspace/HealthStepWriter.kt`（Health Connect）

## 限制

- 应用内「步态波形预览」的加速度／旋转率数值只是应用内波形，不会写入硬件传感器。
- 如果目标应用既不读 Health Connect 步数、也不读 ContentProvider／广播，而是只读设备硬件计步传感器，则非 root 应用无法改写其传感器数据；本应用不再内置任何 Xposed／LSPosed 注入模块。
- 对外共享的是步数、步频与距离；步频数据以「步/分」为单位。
