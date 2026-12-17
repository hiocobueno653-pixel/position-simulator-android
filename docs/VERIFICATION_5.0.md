# 位置模拟 5.0（Flutter 重写）验证记录

日期：2026-12-17　环境：Windows / Flutter 3.47.6 / Dart 3.13.5 / Android SDK 36 / JDK 17

## 1. Dart 层

- `flutter pub get` → ok（shared_preferences 2.5.6）。
- `flutter analyze --no-fatal-infos` → exit 0；剩余 30 条为 info（curly braces、unnecessary
  string interpolation、deprecated `DropdownButtonFormField.value`），无 error/warning。
- `flutter test` → **8/8 passed**：
  - Haversine 1° 纬度 ≈111.2km
  - WGS→GCJ→WGS 往返 <1m
  - RouteGeometry 方形闭合长度 / 插值
  - 引擎默认 2.49 m/s、170 步/分、loop=1、36 点环线
  - 1s tick 后 traveled/totalSteps/totalDistance >0
  - 跑满圈数 `已跑满设定圈数`
  - NDEF Text header 0xD1 / type T / `CAMPUS-RUN`
  - Type4Tag APDU 往返（Type4Reader 完整读回）

## 2. Flutter APK 本地编译验证（不发布）

`cd flutter_app && flutter build apk --debug --no-pub` → **√ Built build\app\outputs\flutter-apk\app-debug.apk**

- 大小 154,779,268 字节（debug 含全部 ABI + Flutter engine）。
- `aapt2 dump badging`：`package: name='com.tinghai.campusrun' versionCode='50000' versionName='5.0.0'`，
  minSdk 26, target/compile 36，权限含 ACCESS_FINE_LOCATION / ACCESS_MOCK_LOCATION /
  SYSTEM_ALERT_WINDOW / FOREGROUND_SERVICE_LOCATION / NFC 等。
- 本机第一次 build 遇到 Windows 跨盘符 Kotlin 增量缓存
  `IllegalArgumentException: this and base files have different roots`（C: pub cache vs E: 工程），
  在 `flutter_app/android/gradle.properties` 加 `kotlin.incremental=false` 后通过；Linux CI 无此问题。
- 官方正式 APK **不在本地打包**，由推送 GitHub 后的 `Flutter APK` workflow 产出并发布（见 VERIFICATION 下文 run 记录）。

## 3. 5.0 修复的代码级验收

- `flutter_app/android/.../MockLocationEngine.kt`：候选包含所有 gps/network/fused 通道；
  setTestProviderStatus(AVAILABLE)；每 push 回读 lastReadback/lastDelivered。
- `flutter_app/android/.../nfc/` + `apduservice.xml`：category payment；
  `MainActivity` nfcSetEnabled → CardEmulation.setPreferredService；nfc_page keepScreenOn。
- 旧 Kotlin 4.3：`./gradlew testDebugUnitTest` BUILD SUCCESSFUL（原 60 项 Junit 全部通过）。
