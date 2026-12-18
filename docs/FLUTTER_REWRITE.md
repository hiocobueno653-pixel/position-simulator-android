# 位置模拟 5.0 · Flutter 重写版（历史实现）

> 本文记录 5.0 的实现，NFC 相关页面和代码已在 5.1.4 中删除。

> 最终发布：GitHub Release `v5.0.2`（APK versionName 5.0.1/50001，`position-simulator-flutter-release.apk`）。

> 2026-12-17：主线应用改为 **Flutter 3.47 / Dart 3.13** 重写（`flutter_app/`）。
> 原 Kotlin 4.2 保留在 `android/` 作为参考实现与回退；其 4.3 修复版仍可单独构建。

**5.0 重点：修复 4.2 中「模拟定位没生效」「NFC 模拟没生效」两处问题，并把整套 UI、引擎、
路线、记录、NFC 协议逻辑重写为 Dart。** 原生 Kotlin 只保留 Android 必需的三块平台能力：
TestProvider 定位、前台保活、NFC ReaderMode/HCE。

## 5.0 改了什么

### 模拟定位（之前没生效）——5.0 修复

4.2 的 `MockLocationController` 只安装 gps / network / fused 三个固定 provider，并且
`addTestProvider` 后没有调用 `setTestProviderStatus(AVAILABLE)`、没有对系统回读。
在 Android 16 模拟器可用，但部分厂商系统会吞掉首个点或 provider 名称不同：

- 5.0 的 `MockLocationEngine` 遍历 `LocationManager.allProviders`，把名字带 gps / network /
  fused 的通道全部纳入（`gps, network, fused, ...`）。
- `addTestProvider` → `setTestProviderEnabled(true)` → `setTestProviderStatus(AVAILABLE)`。
- 每 1s 的 `mockPush` 后 `getLastKnownLocation` 回读并把 `lastReadback` / `lastDelivered`
  显示在首页与「模拟定位诊断」页；不再“跑了但不知道有没有进系统”。
- 权限被撤销时把错误明确传回 Flutter，不静默丢。
- Flutter 侧在开始前检查 `fineLocation` / `mockAllowed` / `locationEnabled`，缺什么直接引导到
  对应系统页面；开始一瞬失败就把 `lastError` 显示出来。

### NFC 手机模拟（之前没生效）——5.0 修复

4.2 的 HCE aid-group 是 `category="other"`；多数国产系统只在「默认付款应用」里列出
`category="payment"` 的 HCE 服务，同时手机模拟页未保持屏幕常亮，息屏即 `onPause` →
`unsetPreferredService`，外部读卡器什么都读不到。5.0 的修复：

- `apduservice.xml` 的 `aid-group` 改成 **`category="payment"`**，系统 NFC 设置的
  「默认付款应用」可以选「位置模拟」；页内同时显示是否已设为默认服务。
- 模拟页进入即 `FLAG_KEEP_SCREEN_ON`（离开清除），不会因息屏触发 `onPause` 取消
  `setPreferredService`。
- `CardEmulation.setPreferredService` 在 Activity 进入模拟页/开关打开时设置，离开时取消。
- HCE 仍是标准 NFC Forum Type 4 NDEF 文字/网址标签：AID `D2760000850101`，CC E103，
  NDEF E104，分段读取 / NLEN / 状态字 / 会话快照 全部保留。
- 读取另一台手机的模拟标签时自动 `FLAG_READER_NFC_A | SKIP_NDEF_CHECK` + `IsoDep`
  `Type4Reader`，可跨手机读 HCE。
- 顶部显示「上次被读取」时间 + 刷新，便于确认外部设备是否读到。
- 同样修复在 Kotlin 4.3 的 `NfcActivity` / `apduservice.xml` 里（双实现一致）。

## 工程结构（flutter_app/）

```
flutter_app/
  pubspec.yaml                       Flutter 项目，version 5.0.1+50001，package com.positionsimulator
  lib/main.dart
  lib/src/core/                     纯 Dart：可独立单测，无 Flutter/Android 依赖
    geo.dart                        Haversine、WGS-84/GCJ-02/BD-09 互转
    route_geometry.dart             闭路/单程几何缓存、距离插值、曲率
    engine.dart                     CampusRunEngine：CampusRunEngine 4.2 的 Dart 逐方法移植
    ndef_codec.dart                 NDEF Text/URI 编解码
    type4_tag.dart                  Type-4 NDEF Tag APDU 状态机 + Type4Reader
    motion_sim.dart                 传感器/计步预览
  lib/src/state/app_state.dart      AppState(ChangeNotifier) + shared_preferences 持久化
  lib/src/platform/native_bridge.dart  MethodChannel com.positionsimulator/native
  lib/src/ui/                       Flutter UI 全套页面
    app_shell.dart                  4 Tab 玻璃底栏（首页 / 路线 / 记录 / 设置）
    home_page.dart                  状态、指标、权限、速度/步频/圈数/参数、开始/暂停/停止
    routes_page.dart                路线库、坐标新建、GPX、默认环
    map_editor_page.dart            画布选点、点编号、撤销/重做、坐标输入、环形
    history_page.dart               最近 200 条记录、CSV 复制
    settings_page.dart
    nfc_page.dart                   读取 / 写入 / 手机模拟
    sensors_page.dart               传感器数值预览
    diagnostics_page.dart           模拟定位诊断
  android/app/src/main/kotlin/com/tinghai/campusrun/
    MainActivity.kt                  FlutterActivity + MethodChannel 全部方法 + NFC reader
    native/MockLocationEngine.kt     gps/network/fused/厂商通道 + 回读证据
    native/LocationKeepAliveService.kt 前台 location 服务 + WakeLock
    nfc/CampusHceService.kt + Type4Tag.kt + NdefCodec.kt + HceStore.kt
```

## 功能对照（5.0 Flutter ↔ 4.2 Kotlin）

| 4.2 功能 | 5.0 Flutter 实现 |
|---|---|
| 首页状态 / 距离 / 步数 / 时间 / 开始 / 暂停 / 停止 | `ui/home_page.dart` + `state/app_state.dart` |
| 速度 0.5–20、步频 40–300、圈数、海拔、精度、微扰 | 同参数，`home_page.dart` + `engine.dart` |
| 闭合 / 单程 / 定点模式 | `engine.dart`（closedRoute/fixedMode） |
| 路线库、重命名、删除、GPX 查看、导出文本 | `routes_page.dart` |
| 地图编辑：点选加点、撤销/重做、坐标输入、环形 | `map_editor_page.dart` + 自绘 Canvas |
| WGS-84/GCJ-02/BD-09 换算 | `core/geo.dart`、`CoordinateSystem` |
| 轨迹几何、距离插值、曲率 | `core/route_geometry.dart` |
| 步态/步频自适应、历史采样 | `core/engine.dart` |
| 记录（最近 200 条、CSV） | `history_page.dart` |
| 后台服务 / 通知 | `LocationKeepAliveService` 前台服务 + 通知 |
| 悬浮窗 | Flutter 版暂不提供悬浮窗（4.2 保留）|
| 模拟定位 | `MockLocationEngine` + `home_page.dart` + `diagnostics_page.dart`（**5.0 重写并修复**）|
| NFC 读取（普通 NDEF / 兼容 HCE） | `MainActivity.onTagDiscovered` + `nfc_page.dart` |
| NFC 写入（确认 / 容量 / 读回） | `MainActivity.writeTag` + `nfc_page.dart` |
| NFC 手机模拟 HCE Type 4 | `CampusHceService` + `Type4Tag` + `nfc_page.dart`（**5.0 修复**）|
| 传感器 / 计步预览 | `MotionSimulator` + `sensors_page.dart` |
| 设置 / 权限入口 | `settings_page.dart` + NativeBridge |
| 高德原生地图 + POI 搜索 | Flutter 版为离线 Canvas 地图画布（无证书依赖）；4.2 Kotlin 版保留 |
| 卡密 / 授权服务器 / 公告 | 4.2 已删除，5.0 同样没有 |

## 构建

需要 JDK 17+、Android SDK platform 36、Flutter 3.47.6 / Dart 3.13.5。
本地验证（不生成发布产物）：

```bash
cd flutter_app
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build apk --debug        # 仅本地编译验证；正式 APK 由 GitHub Actions 产出
```

**APK 不本地打包**：推送到 GitHub 后，`.github/workflows/flutter.yml` 在 Linux runner 上
`flutter test` → `flutter build apk --debug` → `flutter build apk --release`（签名来自
Secrets）→ 上传 artifact；推 `v*` 标签时 `release` job 用 `gh release create` 发布
`position-simulator-flutter-release.apk`、`-debug.apk`、`SHA256SUMS.txt`。

## 非目标 / 已知限制

- 高德 SDK 地图与在线 POI 搜索没有进入 Flutter 5.0（把 70MB 原生 SDK 拉进 Flutter 会破掉纯重写的意义，
  且 Key 绑定签名）；Flutter 版改用离线经纬网格 Canvas，读写同一套经纬坐标。
- 传感器/计步仍只是应用内预览，不跨应用改系统 SensorManager。
- 5.0 仍在 Android 16 模拟器编译验证；NFC 射频、实体手机和 Android 8–15 的真机验收未做。
- 系统仍会给 mock 位置打 Mock 标记；第三方风控可拒绝，本应用不绕过。
