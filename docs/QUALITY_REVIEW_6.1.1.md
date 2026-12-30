# WaySpace 6.1.1 第二轮质量审查与修复记录

基线：分支 `fix/quality-review-6.1-hce` 提交 `1848dd9`（6.1.0 审查修复）。本轮不改变包名 `com.wayspace`、存储键与既有用户数据，不恢复已移除页面，不引入新依赖；版本升级至 `6.1.1+60101` 以发布修复版本。

## 一、发现的问题（按优先级）

| 级别 | 问题与根因 | 影响 |
| --- | --- | --- |
| P0 | HCE 状态分散在三处：原生 `flutter_hce` 的 `enabled`/`messageHex` 分两次 `apply()` 写入、Dart 的 `nfc_hce_card` 单独持久化、以及仅前台有效的首选服务注册。切换 A→B 失败时原生已经把磁盘内容改成 B 并关闭 enabled，Dart 却仍认为 A 在模拟；停止失败（写入失败）也照样返回成功；重启后若原生未启用，Dart 仍把卡片显示为“模拟中” | 假成功、Dart/原生/磁盘三方不一致、孤儿模拟 |
| P0 | `addNfcCard` 用 `DateTime.now().microsecondsSinceEpoch` 生成 `nfc_<微秒>` id，Windows 等时钟粒度较粗时连续保存两张卡片可能得到相同 id（新回归测试实际复现），导致针对某张卡的 HCE 切换误命中另一张卡 | 卡片相互覆盖、HCE 切换错卡 |
| P1 | 高德地图只区分「已同意」「已配置」，`ready` 被当作“地图可用”；原生地图初始化失败仅显示原生 TextView，Flutter 不知道；失败后没有重试入口 | 配置正确但地图不可用时界面仍显示可用，无法恢复 |
| P1 | `NativeBridge` 所有调用没有超时：`mockPush` 卡住会让 `_tickBusy` 永久为真（模拟冻结）；`healthWriteSteps` / `amapSearch` / `getStatus` 等原生回调在 Activity 销毁时可能永不返回；`AmapController.center/fit` 无超时无异常处理 | 界面/引擎卡死、无反馈 |
| P1 | 路线页 `AppStateListener` 对任意 AppState 通知整体重建；模拟运行每秒 1 次通知都会重新构建所有路线行；路线行与长度仅在上一轮缓存了长度 | 大路线库在频繁状态更新时掉帧 |
| P1 | 控制台 AmapView 每次重建都下发完整 `points`，原生按新列表重建折线与全部标记；实际上模拟运行时每秒只有 `position` 变化 | 长路线模拟时地图每秒重建覆盖物，增加 GC 与耗电 |
| P2 | NFC 页 HCE 相关状态只显示「模拟中」，未区分 NFC 关闭、回去前台待重新注册；删除正在模拟的卡片时未等待原生停止结果 | 状态误导、孤儿状态 |
| P2 | `openUrl`/系统设置跳转、权限申请等原生调用无超时；`locateReal` 遇原生 `PlatformException` 时丢失可读消息；`friendlyErrorMessage` 未处理 `TimeoutException` | 无反馈或提示不可读 |

## 二、修复内容（对应文件）

### HCE 状态机与持久化
- `flutter_app/android/app/src/main/kotlin/com/wayspace/nfc/HceStore.kt`：`snapshot()` 以磁盘为准解析并校验内容（损坏/为空/超容量一律视为未启用）；`activate(bytes, cardId)` 用单次 `commit()` 原子写入「enabled + messageHex + cardId」并读回校验；`deactivate()` 原子清除并确认。
- `flutter_app/android/app/src/main/kotlin/com/wayspace/nfc/HceController.kt`（新增，可纯 JVM 测试）：把磁盘与首选服务注册作为一个整体：
  - 启用/切换先落盘再注册；注册失败回滚到启用前快照（A 卡内容、开关、尝试恢复首选服务）；落盘失败也恢复旧快照；返回值始终包含真实 `{ok, error?, active, cardId, preferred}`。
  - 停止先注销首选服务再清除；清除失败时恢复首选服务并返回失败（保持启用，不假成功）。
  - 前置条件失败（无 NFC、NFC 未开、不支持 HCE、非有效 NDEF）也通过 `failed()` 返回当前真实快照。
- `MainActivity.kt`：`nfcSetHce` 改走 `hceController`（负载 `{bytes, cardId}`）；`setNfcPreferred()`/`unsetNfcPreferred()` 持续维护 `hcePreferredRegistered`；`status()` 增加 `hceCardId`、`hcePreferred`；`onResume/onPause/读卡模式` 同步更新注册状态。
- `flutter_app/lib/src/state/app_state.dart`：
  - `_applyHceResult` 以原生快照为准同步 `nfcHceCardId / hceActive / hceCardId / hcePreferred`；原生 `ok:true` 但快照与请求不符（未启用或返回了别的卡）时改判失败，按真实激活卡同步。
  - `setNfcHceCard` 增加 `_hceBusy` 并发保护与 6 秒超时；`deleteNfcCard` 改为异步，删除正在模拟的卡片前必须先确认停止成功，否则中止删除。
  - `_reconcileHce()` 在启动与每次 `_resumeNative` 对账：Dart 残留但原生未启用 → 清除 Dart；原生启用但卡片不存在 → 尽力关闭原生并清零；旧版本原生启用但无 `cardId` → 用 Dart 卡片自动补齐关联；原生启用了另一张存在卡片 → 以原生为准。
  - `addNfcCard` 的卡片 id 改为单调唯一（修复连续保存撞 id）。
- `flutter_app/lib/src/ui/nfc_page.dart`：Chip 按真实状态显示「模拟中 / 读取中暂停 / NFC 未开启 / 待前台激活」；底部说明与「手机模拟提示」随状态变化；`_toggleHce` 本页 busy 防连点；删除失败明确提示且不删卡片。

### 高德配置与实际地图状态
- `flutter_app/lib/src/platform/amap.dart`：新增 `AmapMapStatus { idle, loading, loaded, error }` 与 `mapLoaded`、`stateLabel`；`AmapView` 在创建/loaded/error/PlatformException 时上报状态；错误浮层新增「重试」按钮，递增 attempt 重建原生视图；地图视图仅 `position` 变化时发送不带 `points` 的 update，不再让原生重建折线/标记；`AmapController` 方法增加 3 秒超时并吞掉已销毁视图的异常；`setKey/setConsent/refresh` 增加超时并在配置失效时重置地图状态。
- `flutter_app/lib/src/ui/amap_settings_page.dart`、`settings_page.dart`：副标题统一展示 `stateLabel`（未同意隐私说明 / 未配置 Key / 已配置·等待进入地图 / 正在加载地图… / 地图可用 / 地图加载失败：原因）并按状态着色。

### 原生桥超时与异步失败
- `flutter_app/lib/src/platform/native_bridge.dart`：`call(method,[args,timeout])`、`tryCall` 支持超时并处理 `TimeoutException`；`getStatus`（5s）、`mockStart`（8s）、`mockPush`（3s）内置超时。
- `app_state.dart`：`getRealLocation` 20s、`healthState` 6s、`healthWriteSteps` 15s、`healthRequestPermission` 20s、`nfcStartReader` 4s、`nfcRunActions` 12s、`mockSetRoute` 3s、`startKeepAlive` 5s、`mockStop/stopKeepAlive` 3s、`callNative` 6s 等补齐超时；`_describeError` 优先展示 `PlatformException.message` 并把超时转为「操作超时，请重试」；`_tick` 超时停止模拟并提示，不再永久占用 `_tickBusy`。
- `prism_kit.dart` `friendlyErrorMessage` 支持 `TimeoutException`；`amap_editor_page.dart` 搜索 15s 超时；`permissions_page/settings_page/setup_guide` 的原生跳转调用加 5s 超时并在失败时给出横幅。

### 长列表与频繁状态更新
- `flutter_app/lib/src/ui/prism_kit.dart`：`AppStateListener` 新增可选 `signatureBuilder`，仅签名变化才重建；回到前台时强制同步一次。
- `flutter_app/lib/src/ui/routes_page.dart`：路线页提供只包含「路线库 + 选中项 + 闭路模式」的签名，模拟 tick / 定位 / 健康状态等通知不再触发路线页整页重建；新增路线行组件缓存（同一 `SavedRoute` 实例 + 选中状态 + 闭路模式命中时复用同一 Widget，Flutter 对 identical widget 跳过子树重建），与原有长度缓存一并在路线删除时清理，缓存大小不超过当前路线数。

### 版本与 CI
- `flutter_app/pubspec.yaml`：`6.1.1+60101`；`AppState.appVersion` 默认值同步。
- `.github/workflows/flutter.yml`：在 APK 构建之后新增 `Android native unit tests`（`./gradlew testDebugUnitTest --no-daemon`），运行 Kotlin 原生单元测试。
- `flutter_app/android/app/build.gradle.kts`：增加 `testImplementation("junit:junit:4.13.2")`。

## 三、测试与验证

### Flutter（本地可运行部分）
- `flutter pub get`（使用本机已有 `D:/tools/pub-cache` 缓存）：成功，依赖版本未变。
- `flutter analyze --no-pub`：无问题。
- `flutter test --no-pub`：**122 个测试全部通过**（上一轮 108 + 本轮新增 14，位于 `test/review_fixes_test.dart`）：
  - HCE 切换 A→B 失败回滚并同步 A、停止失败保持启用、删除模拟中卡片在停止失败时中止、假成功/错卡快照拦截、并发切换去重、NFC 关闭/待激活/模拟中状态展示；
  - 重启对账四种场景（Dart 残留清理、采用原生 cardId、旧版无 cardId 自动补齐、孤儿原生状态关闭）；
  - 高德 `AmapSettings` 状态机（未授权/缺 Key/加载中/已加载/失败/清除 Key 后复位）与设置页展示；
  - 路线长度缓存编辑/闭路切换/删除后失效；
  - `NativeBridge` 超时抛错与 `tryCall` 返回 null；
  - 320px 宽 1.4× 大字号深色 + 横屏 640×360 下四个一级页面无溢出异常。
- 既有 108 个测试（含复制摘要、Key 异常重试、隐私同意、搜索切页/返回、升级数据保留等）全部保持通过。

### Kotlin 原生单元测试
- 新增 `flutter_app/android/app/src/test/kotlin/com/wayspace/nfc/HceControllerTest.kt`（12 个用例）与 `Type4TagTest.kt`（7 个用例）：
  - `HceController`：启用成功、A→B 切换、切换失败回滚并恢复首选、首选无法恢复时如实 reported、落盘失败保持 A、落盘失败且原先未启用则未启用、首次注册失败清除内容、停止、停止失败恢复首选、空/超容量校验、前置失败携带真实快照、重复启用幂等。
  - `Type4Tag`：CC 长度/版本/MLe=240/MLc=240/容量 0x2000/只读位；文本与 URI（含 6000 字节长文本）完整 APDU 往返；8190 字节上限接受与 8191 拒绝；错误 AID/未选文件/错误文件/越界读取状态码；Le=0 与 6282 警告；禁用与 reset；会话快照隔离与写命令拒绝；畸形 APDU 不崩溃。

### 本地 Android 构建尝试（未完成）
- 本机原本没有 Android SDK/JDK。为尽量本地编译，临时下载了便携 JDK 21、Android cmdline-tools、platform 36、build-tools 36 到 `E:/WaySpace/.toolchain`（仓库之外），`flutter doctor` 可识别 Android 工具链并已执行到 Gradle 9.3.1 启动 `assembleDebug`。
- 构建过程需要 NDK 28.2（约 748 MB），本机代理下载速度极慢（约 14–100 KB/s），无法在合理时间内完成，因此本地未产出 APK；改用 GitHub Actions（用户确认）完成 Kotlin 编译、原生单元测试、APK 构建与发布。
- 未修改 `flutter_app/android/app/build.gradle.kts` 的 `ndkVersion` 规避下载；仓库内的构建配置与 CI 保持一致。

### GitHub Actions 验证与发布
- 验证构建（`workflow_dispatch`，分支 `fix/quality-review-6.1-hce`，提交 `b07cf5c`）：运行 [52785037957](https://github.com/hiocobueno653-pixel/position-simulator-android/actions/runs/52785037957) **全部步骤通过**：
  - `Flutter analyze and tests`：`flutter analyze --no-fatal-infos` 无问题，`flutter test` 122 个测试通过。
  - `Restore release signing key` 与 `Build Flutter APKs`：使用仓库 Secrets 签名，构建 ARM64 debug、ARMv7+ARM64 release 通用包与独立 arm64-v8a 分包成功。
  - `Android native unit tests`：`./gradlew testDebugUnitTest --no-daemon` 构建成功，`HceControllerTest`（13 个）与 `Type4TagTest`（8 个）共 21 个 Kotlin 原生单元测试全部通过（首次运行暴露的 `success()` 缺失与 5 个测试断言/前置步骤问题已修复）。
  - `Package APKs and verify signature`：`tools/verify_android_apk.py` 输出 `version 6.1.1 / code 60101`，通用包 ABI `arm64-v8a, armeabi-v7a, x86_64`，地图渲染库 `arm64-v8a, armeabi-v7a`；独立包 ABI `arm64-v8a`；`map_key_configured: false`（未内置 Key）；`apksigner verify` v2 签名通过；`zipalign -c -P 16 4`（16 KiB 页对齐）通过。
- 正式发布：合并到 `main` 并推送标签 `v6.1.1` 后，由 `.github/workflows/flutter.yml` 再次执行同一套检查并创建 GitHub Release `WaySpace v6.1.1`（产物：通用 release APK、arm64-v8a release APK、debug APK 与 `SHA256SUMS.txt`）。本轮未将发布产物下载到本地。

## 四、性能与内存数据（Flutter 3.47.6 测试 VM，Windows，同一台机器测量；脚本为临时基准，已删除）

场景：120 条路线 × 每条 500 个点，全部页面在 `IndexedStack` 中挂载。

| 项目 | 优化前 | 优化后 | 说明 |
| --- | --- | --- | --- |
| 路线页收到 1 次 AppState 刷新（模拟 tick 等价路径，10 次取样） | 平均 384.0 ms / 中位 460.7 ms | 平均 25.3 ms / 中位 26.6 ms | 仅行组件缓存；再加上签名过滤后模拟 tick 不再触发整页重建（若仅签名命中则只做 O(n) 签名计算，通常更低；本次基准用 `state.touch()` 模拟选中项变化触发的重建路径） |
| 原始全量几何计算（120×500 点） | 69 ms | 25–42 ms（同机多次测量波动） | 已由长度缓存消除在重建路径之外，仅首次或路线实例变化时计算 |
| `AppState.init`（同步 mock 原生，10 次去前 2 次预热） | — | 平均 1.80 ms / 中位 1.42 ms | 上一轮已验证 3 个各 40 ms 的原生调用并行后 59 ms（串行 ≥120 ms） |
| 首次渲染（debug 测试 VM） | ~2175–3000 ms | — | 包含四页挂载 + 软件光栅化，仅作参考，不代表真机冷启动 |
| 搜索输入过滤重建（debug 测试 VM） | — | 47–686 ms 波动 | 行组件已复用，主要耗时为测试 VM 软件光栅化布局变化，需真机 Profile 模式复核 |
| 内存（120×500 路线库 + 全页面，ProcessInfo RSS） | — | 数据 +11.1 MB / 总 +140.9 MB | 测试 VM 数值，含引擎与页面；未在真机测量内存峰值 |

缓存有效性：长度缓存与行缓存均以 `SavedRoute` 实例身份 + 闭路模式/选中状态校验，编辑、翻转、收藏切换、删除后旧条目不会被误用，删除路线时 `_pruneLengthCache` 同步清理两类缓存，缓存条目数不超过当前路线数（有回归测试验证编辑/闭路切换/删除后的显示长度正确）。

## 五、遗留风险与未验证项

- **真机能力未验证**：本机无 Android 设备与 NFC 硬件。HCE 双机贴靠（另一台手机读取、读卡器 App、兼容读取开关）、实体 NFC 标签、高德真实地图/Key 绑定与网络错误、Health Connect、悬浮窗、前台保活均需按 `docs/VERIFICATION.md` 在真机复验。
- **Android 侧仅由 CI 编译**：Kotlin 代码（`HceController/HceStore/MainActivity/Type4Tag/AmapPlatformView`）未经本地 Kotlin 编译器验证；以 GitHub Actions 构建结果为准。
- `HceStore` 依赖 Android `SharedPreferences`，其原子提交/读回行为未在 JVM 单元测试覆盖（由 `HceControllerTest` 的假后端覆盖状态机逻辑，`Type4TagTest` 覆盖协议逻辑）。
- HCE 首选服务在应用进入后台/锁屏后会被 Android 回收，这是系统限制；本轮通过真实状态展示与系统 NFC 设置入口处理，未做绕过。
- 接近 8190 字节的大容量 HCE 内容在慢速读卡器上的读取耗时未实测。
- 性能数据来自测试 VM（debug/JIT + 软件光栅化），GO 发布包的冷启动、滚动帧率、地图重建与后台耗电需在真机 Profile 模式测量。
- 升级兼容：版本号从 6.1.0 升至 6.1.1，包名、签名体系、SharedPreferences 键（`position_simulator.*`、`terrain.consent`、`flutter_hce` 等）保持不变；6.1.0 数据升级保留有回归测试覆盖（含 native HCE 已启用场景），HCE 原生存储新增 `cardId` 字段对旧数据缺省为空并自动补齐。

## 六、发布条件评估

- 代码、Flutter 静态检查与 122 个测试、Kotlin 原生编译与单元测试、签名 APK 构建与脚本校验（版本/包名/地图渲染库/禁止内置 Key/ABI/16 KiB 对齐/签名）以 GitHub Actions 结果为准；全部通过后达到“修复版本可发布”条件。
- 真机射频/NFC、高德地图渲染、Health Connect、悬浮窗与真机性能属于发布后仍需人工复验的范围，不能由自动化替代。

## 七、CI 与发布记录

- 失败排查记录：
  - 运行 52782063675：`HceController.kt` 缺少 `success()` 定义，Kotlin 编译失败；补齐后重跑。
  - 运行 52782988092：主工程 Kotlin 编译与 APK 构建通过；新增的原生单元测试 20 个中 5 个失败（回滚逻辑在旧内容仍完整时误清除、测试中漏发 READ BINARY/SELECT EF 步骤、失败文件选择后的状态码断言错误）；修正 `HceController.restore` 与测试后重跑。
- 验证运行：[52785037957](https://github.com/hiocobueno653-pixel/position-simulator-android/actions/runs/52785037957) 全部通过（见上节）。
- 正式发布运行：推送 `v6.1.1` 标签触发的运行结果与 Releases 页面 `WaySpace v6.1.1` 一致。
