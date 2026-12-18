# 位置模拟 5.0（Flutter 重写）验证记录（历史）

> 本文中的 NFC 验证只适用于 5.0；当前版本已移除 NFC 功能。

日期：2026-12-17　环境：Windows / Flutter 3.47.6 / Dart 3.13.5 / Android SDK 36 / JDK 17

## 1. Dart 层

- `flutter pub get` → ok（shared_preferences 2.5.6）。
- `flutter analyze --no-fatal-infos` → exit 0；剩余 30 条为 info（curly braces、unnecessary
  string interpolation、deprecated `DropdownButtonFormField.value`），无 error/warning。
- `flutter test` → **9/9 passed**（8 个 core 测试 + AppState saveRoute/selectRoute/default ring）：
  - Haversine 1° 纬度 ≈111.2km
  - WGS→GCJ→WGS 往返 <1m
  - RouteGeometry 方形闭合长度 / 插值
  - 引擎默认 2.49 m/s、170 步/分、loop=1、36 点环线
  - 1s tick 后 traveled/totalSteps/totalDistance >0
  - 跑满圈数 `已跑满设定圈数`
  - NDEF Text header 0xD1 / type T / `CAMPUS-RUN`
  - Type4Tag APDU 往返（Type4Reader 完整读回）
  - AppState.saveRoute → selectRoute → 默认环形 36 点（回归：AppShell 重建 bug）

## 2. Flutter APK 本地编译验证（不发布）

`cd flutter_app && flutter build apk --debug --no-pub` → **√ Built build\app\outputs\flutter-apk\app-debug.apk**

- 大小约 154.7 MB（debug 含全部 ABI + Flutter engine）。
- `aapt2 dump badging`：`package: name='com.positionsimulator' versionCode='50001' versionName='5.0.1'`，
  minSdk 26, target/compile 36，权限含 ACCESS_FINE_LOCATION / ACCESS_MOCK_LOCATION /
  SYSTEM_ALERT_WINDOW / FOREGROUND_SERVICE_LOCATION / NFC 等。
- 本机第一次 build 遇到 Windows 跨盘符 Kotlin 增量缓存
  `IllegalArgumentException: this and base files have different roots`（C: pub cache vs E: 工程），
  在 `flutter_app/android/gradle.properties` 加 `kotlin.incremental=false` 后通过；Linux CI 无此问题。
- 官方正式 APK **不在本地打包**，由推送 GitHub 后的 `Flutter APK` workflow 产出并发布。

## 3. 5.0 修复的代码级验收

- `flutter_app/android/.../MockLocationEngine.kt`：候选包含所有 gps/network/fused 通道；
  setTestProviderStatus(AVAILABLE)；每 push 回读 lastReadback/lastDelivered。
- `flutter_app/android/.../nfc/` + `apduservice.xml`：category payment；
  `MainActivity` nfcSetEnabled → CardEmulation.setPreferredService；nfc_page keepScreenOn。
- 旧 Kotlin 4.3：`./gradlew testDebugUnitTest` BUILD SUCCESSFUL（原 60 项 Junit 全部通过）。

## 4. GitHub Actions 构建与 Release（最终）

- PR run `50064620780`（feat/amap-domestic-map，pull_request）→ success；`Flutter APK` workflow 全通过。
- `v5.0.0` → 首次发布后手工实测发现 Flutter AppShell 的 AnimatedBuilder 在 build() 外缓存
  pages，state.notify 后页面不刷新（点“用默认环形”无反应）→ 已废弃并标 pre-release。
- `0621a72` 修复 AppShell：把 pages 构造挪进 AnimatedBuilder builder → 重新安装 debug →
  点“用默认环形”立即出现「默认环形路线 · 36 个点 · 251 米 · 当前」。
- 修复后实测模拟定位：点开始模拟 → `dumpsys location` 显示 gps/network/fused 三通道
  `last location=Location[... 31.232692,121.469267 ... mock]`，界面“模拟定位运行中 · 0 圈”，
  3 秒 7 米 / 7 步 / 00:03。
- **最终 Release：v5.0.2**，run `50071237636` → build + release job success；
  `https://github.com/hiocobueno653-pixel/position-simulator-android/releases/tag/v5.0.2`
  - `position-simulator-flutter-release.apk` 51,796,644 B
    SHA-256 `e9d827373ece0bd138249b954c5d1c3ad39a2058ce795f77b653e9cc71e1021d`
  - `position-simulator-flutter-debug.apk` 154,711,852 B
  - SHA256SUMS.txt 208 B
  - aapt2: `package: name='com.positionsimulator' versionCode='50001' versionName='5.0.1'`
  - `v5.0.1` 标签误打在版本增量提交前（APK versionName 还是 5.0.0），已标 pre-release；
    请以 v5.0.2 为准。
