# 步频模拟跨应用共享

Android 不允许普通应用直接改写系统 `SensorManager` 的硬件传感器数据。步频模拟通过下面三条通道把**模拟步数 / 步频**交给其他应用读取（入口：设置 → 工具 → 传感器与计步预览 → 步频模拟 · 跨应用步数共享）。

## 1. Health Connect 的 StepsRecord（无需 root）

- 开关：「写入 Health Connect 步数」；首次使用点「授权 Health Connect 步数权限」。
- 权限：`android.permission.health.WRITE_STEPS`（Manifest 已声明）。
- 运行时：模拟进行中，每约 1 秒把新增步数写成一条 `StepsRecord(startTime, endTime, count, metadata)` 插入 Health Connect。
- 其他应用读取：申请 Health Connect 的 `READ_STEPS` 即可看到这些步数记录（Android 14+ Health Connect 系统内置；旧系统需安装 Health Connect App）。

## 2. 只读 ContentProvider（其他应用直接 query）

```
ContentResolver.query(Uri.parse("content://com.positionsimulator.steps/current"), null, null, null, null)
```

单行，列：

| 列 | 含义 |
|---|---|
| steps | 当前模拟累计步数 |
| cadence | 当前步频（步/分） |
| distance_m | 累计距离（米） |
| running | 1 运行中 / 0 未运行 |
| updated_at | 更新时间（ms） |

声明：`<provider android:name=".native.StepSnapshotProvider" android:authorities="com.positionsimulator.steps" android:exported="true" />`

## 3. 广播（运行中每 1 秒）

动态注册 `BroadcastReceiver` 监听 `com.positionsimulator.STEP_SNAPSHOT`，Intent extras：
`steps`(long)、`cadence`(double)、`distance_m`(double)、`running`(boolean)、`updated_at`(long)。

## 实现位置

- `flutter_app/android/app/src/main/kotlin/com/positionsimulator/native/StepBridge.kt`（写 SharedPreferences + 发广播）
- `flutter_app/android/app/src/main/kotlin/com/positionsimulator/native/StepSnapshotProvider.kt`（ContentProvider）
- `flutter_app/android/app/src/main/kotlin/com/positionsimulator/HealthStepWriter.kt`（Health Connect）
- `flutter_app/lib/src/state/app_state.dart` 的 `_publishStepBridge()`：`_tick()` 每 4 个 tick（1s）调用一次 `stepBridgeUpdate`；`healthWrite` 开启且有授权时发送 `healthWriteSteps`。

应用内「传感器预览」的加速度/陀螺仪数值仍只是应用内波形（不可写系统传感器）；对外分享的是步数、步频、距离。

## 4. LSPosed 步频传感器注入（目标 App 直接读 SensorManager 时）

Android 的普通应用没有写 `SensorManager` 的 API；如果目标 App 像多数校园跑一样直接读加速度计 / 计步传感器，
需要本 APK 内置的 LSPosed 模块：

- 入口类 `com.positionsimulator.StepSensorHook`（`flutter_app/android/app/src/main/assets/xposed_init`），
  清单带 `xposedmodule` / `xposeddescription` / `xposedminversion=82` / `xposedscope`（预填 `com.huachenjie.shandong_school`）。
- 使用：LSPosed 模块列表启用「位置模拟」→ 作用域勾选目标 App → 强制停止并重开目标 App → 开始模拟。
- 实现：hook `SensorManager.registerListener` 保存 listener；hook `SensorEventListener.onSensorChanged`：
  `TYPE_ACCELEROMETER` / `TYPE_LINEAR_ACCELERATION` 的 values 改写为
  `phase = elapsed * cadence / 60 * 2π` 的正弦步态波形（每步一个峰，含 9.80665 重力）；
  按步频合成 `TYPE_STEP_DETECTOR`（每步 values[0]=1）与 `TYPE_STEP_COUNTER`（每 500ms values[0]=provider steps）。
  数据从 `content://com.positionsimulator.steps/current` 的 steps / cadence / running 读取。
- 编译：`flutter_app/android/app/libs/api-82.jar`（Xposed API 82）仅 `compileOnly`，不打进 APK。
