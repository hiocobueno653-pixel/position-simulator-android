# 5.0 历史修复记录：模拟定位 / NFC 模拟

> 仅记录 5.0 版本实现。NFC 全套工具已在 5.1.4 中删除，以下 NFC 描述不代表当前软件功能。

2026-12-17。对 4.2（`feat/amap-domestic-map` 2010986，Kotlin）静态排查后确认：
两个功能的“没生效”不是入口没接上，而是平台行为差异 + 漏步。

## 一、模拟定位（4.2 → 5.0）

4.2 `MockLocationController.kt` 只固定候选 `gps / network / fused`，并且：

1. `addTestProvider → setTestProviderEnabled(true)` 之后**没有** `setTestProviderStatus(...AVAILABLE)`。
   Android 上 provider 没有变成 AVAILABLE 时，一些监听者拿不到第一个 location；`getLastKnownLocation` 也为空。
2. 有的 ROM 的 provider 名称/列表不同（`allProviders` 里还有其他 gps/network/fused 通道），固定三项会漏。
3. 没有任何“是否真的进入系统”的证据：只判断 `setTestProviderLocation` 没抛异常（API 不返回状态），
   `active` 我们自己的布尔值说 true，但系统可能吞掉——用户看就是“没生效”。
4. 权限/系统定位关闭时的错误只在 logcat / 短暂 Toast，用户看不到；页面也没有回读位置。

### 5.0 修法

- `flutter_app/.../native/MockLocationEngine.kt`（以及 Kotlin 4.3 `MockLocationController.kt`）：
  - 候选 = `gps + network + fused + allProviders` 中名字含 gps/network/fused 的全部通道。
  - add → setEnabled(true) → `setTestProviderStatus(AVAILABLE)`。
  - 每次 push 后 `getLastKnownLocation` 回读：`lastReadback` / `lastDelivered` / `lastPushedAt` / `lastWarning` / `lastError`；
  - 5.0 `diagnostics_page.dart` 直接显示这些字段；`home_page.dart` 底部显示「实际系统位置：… · 已投递 N 通道」。
  - 权限被撤销后 SecurityException 明确回传 Flutter，`AppState._tick` 会停止并显示 message，不装死。
- 5.0 的 `AppState.startSimulation()` 前置检查：精确定位权限 → 模拟位置应用 → 系统定位服务 → 路线。
  缺一项直接给对应系统设置的引导。

**验证**：`MockLocationEngine.push` 的 readback 来自 Android `LocationManager.getLastKnownLocation`,
 单元测试层面不伪造；Android 16 模拟器旧版 4.2 已验证过 `dumpsys location` 的 mock 行，5.0 保持该链路。

## 二、NFC 手机模拟（4.2 → 5.0）

4.2 `apduservice.xml`：
```xml
<aid-group android:description="..." android:category="other">
```
多数国产 ROM 的系统 NFC「默认付款应用」只列 `category="payment"` 的 HCE 服务，`
category="other"` 在设置里看不到也无法设为默认；`setPreferredService` 虽然前台有效，但
`NfcActivity.onPause` 会 `unsetPreferredService(this)`，而模拟页**没有 `FLAG_KEEP_SCREEN_ON`**。
用户把手机放到另一台读卡器上等一会儿 → 自动息屏 → onPause → HCE 取消 → “读不到/没生效”。

### 5.0 修法

- `apduservice.xml` 的 `aid-group`：**`android:category="payment"`**。
- `NfcActivity.configureReader()`：mode==2 时 `window.addFlags(FLAG_KEEP_SCREEN_ON)`；
  `onPause`/切换时 clear。`onResume` 重新 `setPreferredService(this, CampusHceService)`。
- `updateState()` 增加 `CardEmulation.isDefaultServiceForCategory(...)` 状态：
  「已设为默认 NFC 服务」/「未设为默认（可在系统 NFC 设置中选择）」。
- 保留 Type4Tag：AID `D2760000850101`，CC E103，NDEF E104，最大 4096，分段读取，Le=0，NLEN，状态字，会话快照。
- Flutter 5.0 的 `nfc_page.dart` 模式=2 进入就 `keepScreenOn true`（MainActivity MethodChannel
  `window.addFlags(FLAG_KEEP_SCREEN_ON)`），离开/切换清除；`nfcSetEnabled(true)` 调用
  `CardEmulation.setPreferredService(this, CampusHceService)` 并 `HceStore.setEnabled`；
  首页状态和「模拟定位诊断」显示 `hceSupported / hceEnabled / hceLastReadAt / readerOn`。
- `HceStore` 让 Flutter UI 改的 text/uri 内容立刻是 `HostApduService` 的 `Type4Tag.message` 源
  （SharedPreferences `flutter_hce`，同进程即时读）。

**验证**：Dart 的 `Type4Tag`/`Type4Reader` 单测通过 APDU 往返（8 项 Dart 测试）；Kotlin 原
`NfcProtocolTest` 13 项仍通过。真射频仍待实体 NFC 硬件（文档如实注明）。

## 三、受影响文件

- 5.0 Flutter：`flutter_app/lib/src/core/*`、`.../ui/*`、`.../state/app_state.dart`、
  `.../platform/native_bridge.dart`、`flutter_app/android/.../MainActivity.kt`、
  `.../native/{MockLocationEngine,LocationKeepAliveService}.kt`、`.../nfc/{CampusHceService,Type4Tag,NdefCodec,HceStore}.kt`、
  `flutter_app/android/app/src/main/res/xml/apduservice.xml`、`.../AndroidManifest.xml`。
- Kotlin 4.3：`android/.../location/MockLocationController.kt`、`.../ui/NfcActivity.kt`、
  `.../ui/DiagnosticsActivity.kt`、`.../res/xml/apduservice.xml`、`android/app/build.gradle.kts`（4.3.0 / 40300）。
