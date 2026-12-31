# WaySpace 6.1.4 质量审查与发布记录

基线：`v6.1.3`（`2ee2dd2`，含 6.1.3 之后的 `refactor: 分层解耦平台层、UI 基础组件与全局状态`）。
目标版本：`6.1.4+6010400`。包名 `com.wayspace`、正式签名体系、存储键与 6.1.x 用户数据保持兼容。

本次审查按「项目基线 → P0 版本升级兼容性 → P1 核心功能（NFC/HCE、Health Connect、高德地图与隐私、后台定位/悬浮窗）→ 全功能与 UI/交互 → 性能/代码质量 → 测试与构建验证 → 独立复审」推进，修改前先复现基线问题（`flutter analyze --no-pub` 0 issue；`flutter test --no-pub` 131 个测试通过，但出现 5 次点击未命中警告，与 CI 日志一致）。

---

## 1. 最高优先级（P0）：安装包升级兼容性

### 1.1 已确认根因

| 版本 | 通用正式包（`--target-platform android-arm,android-arm64`） | ARM64 独立包（`--split-per-abi`） |
| --- | --- | --- |
| 6.1.2 | 60102 | 62102（Flutter 自动叠加 arm64-v8a +2000） |
| 6.1.3 | 60103 | 62103（+2000） |

- Android 只比较 `versionCode`（必须 ≥ 已安装版本）。旧 ARM64 包（62103）高于同版本通用包（60103），而 6.1.4 若沿用旧写法通用包只有 60104，已装 6.1.3 ARM64 包的设备无法覆盖升级到新通用包。
- `tools/verify_android_apk.py` 之前用 `allowed_codes = {code, code+2000}` 反而**放行**了分 ABI 偏移，且未校验包名、未拒绝偏移，也没有防回退逻辑。
- 构建流程对 ARM64 独立包使用 `--split-per-abi --target-platform android-arm64`，必然产生 +2000 偏移；`build.gradle.kts` 只透传 `flutter.versionCode`，没有任何公式或回退校验；应用内 `appVersion` 默认值硬编码在 `app_state.dart`。

### 1.2 修复（长期策略）

- **长期公式**（详见 [`docs/VERSIONING.md`](VERSIONING.md)）：`versionCode = major * 1_000_000 + minor * 10_000 + patch * 100`（末两位保留，正式版为 `00`；minor、patch 不超过 99）。
  - 6.1.4 = `6010400`（> 62103）；6.1.5 = `6010500`；6.2.0 = `6020000`；7.0.0 = `7000000`。
  - **同一版本所有 ABI 共用同一个 versionCode**：ARM64 独立正式包改用 `flutter build apk --release --target-platform android-arm64`（不再使用 `--split-per-abi`），产物仍只含 `arm64-v8a` 原生库。通用包与 ARM64 包可互相覆盖，任意后续版本都严格高于此前所有已发布版本（含历史 62103）。
- **单一事实来源**：新增 `tools/version_policy.py`（公式、基线、配对校验）与 `tools/version_code_baseline.json`（`highest_released_version=6.1.3`、`highest_released_version_code=62103`）。
- **源码/构建期守卫**：
  - `flutter_app/pubspec.yaml`：`6.1.4+6010400`。
  - `flutter_app/android/app/build.gradle.kts`：按 `flutter.versionName` 重算公式并断言等于 `flutter.versionCode`，不一致直接让 Gradle 构建失败。
  - `flutter_app/test/version_policy_test.dart`（6 个用例）：公式、基线不回退、6.1.4 起高于历史 62103、后续版本单调递增、app 默认版本一致、工作流未回退到 `--split-per-abi`。
  - `tools/test_version_policy.py`（10 个 unittest）：公式与越界、ARM64 +2000 偏移拒绝、配对一致、基线回退/Code 回退/描述不一致拒绝等负向用例。
- **实际 APK 校验**（`tools/verify_android_apk.py` 重写）：
  - 用 `aapt2 dump badging` 读取**实际 APK** 的包名（必须 `com.wayspace`）、versionName、versionCode；严格断言 `versionCode == 公式值`（显式提示并拒绝 +1000/+2000 偏移）且不低于历史基线、新版本必须严格高于基线。
  - `--kind universal|arm64|debug` 校验精确 ABI 集（通用包需含 `arm64-v8a` 与 `armeabi-v7a`，ARM64 包只能含 `arm64-v8a`）与高德 ARM64/ARMv7 渲染库；`--release-pair universal.apk arm64.apk` 同时校验两个正式包并断言 versionCode 相等；`--check-policy` 校验源码策略；ZIP 完整性、禁止签名/配置文件、禁止内置高德 Key。
- **CI（`.github/workflows/flutter.yml`）**：
  - 新增 `Verify version policy`（`--check-policy` + `python3 -m unittest discover -s tools`）。
  - ARM64 正式包改为非 split 单 ABI 构建，构建后立即复制到 `artifacts/`（避免覆盖通用包 `app-release.apk`）。
  - 正式包使用 `--release-pair` 校验跨架构 versionCode 一致且高于历史基线，再执行 apksigner 与 `zipalign -c -P 16 4`。
- **独立 ABI 实际裁剪**：CI 首次运行发现，未启用 `--split-per-abi` 时 Flutter Gradle 插件会把 `abiFilters` 重置为全部默认 ABI，高德 SDK 自带的 `armeabi-v7a` 等原生库仍会进入 `--target-platform android-arm64` 构建产物（ARM64 独立包实际含 `arm64-v8a, armeabi-v7a, x86_64`，被校验脚本拒绝；通用包已通过全部校验）。随后在 `build.gradle.kts` 的 `defaultConfig` 中按 Gradle 属性 `target-platform`（单 ABI 且非 split 时）精确裁剪 `abiFilters`，使 ARM64 独立正式包仅包含 `arm64-v8a` 原生库与高德 arm64 渲染库，versionCode 仍为 `6010400`（commit `2d44e04`）。
- **应用内版本**：`AppState.appVersion` 默认值、关于页测试、README 同步为 `6.1.4`；更新检查（GitHub Release 标签）逻辑保留并修复了预发布/第 4 段版本号比较（见 §5）。

---

## 2. 高风险核心功能（P1）

### 2.1 NFC 与 HCE

| 缺陷（基线已确认） | 修复 |
| --- | --- |
| `_reconcileHce()` 清理孤立原生 HCE 时用 `unawaited(tryCall('nfcSetHce', null))` 发起关闭，随即把界面置为未启用并删除 Dart 关联；原生关闭失败/超时也显示“已关闭”，且不受 `_hceBusy` 约束 | 改为 `await NativeBridge.call('nfcSetHce', null, 6s)` 并以原生返回快照同步；关闭成功才清空，失败时保留 `hceActive=true`/真实 `cardId` 并提示“无法关闭残留的手机模拟… ”；与 `setNfcHceCard` 共用 `_hceBusy` 串行门 |
| `refreshStatus` 失败时 `native={}` 被当作“原生未启用”，一次瞬时查询失败即删除 Dart 侧 HCE 关联并把有 NFC 的手机显示成“无硬件”；刷新后也不再对账 | `refreshStatus()` 返回是否拿到有效快照；`_reconcileHce` 在快照缺少 `hceActive` 时直接返回；新增 `refreshNfcStatus()`（刷新 + 对账）供 NFC 页刷新按钮使用；`setNfcHceCard` 的超时/异常/非 Map 分支改为刷新后按真实快照同步 Dart 关联（新增 `_hceErrorAfterRefresh`） |
| `nfcSetHce` 返回 `active:true` 但卡片不在 Dart 库中时，`_applyHceResult` 把 `native.hceActive` 改写成 false，界面假关闭 | `_applyHceResult` 以原生 `active/cardId/preferred` 为准保存真实快照（`nfcHceCardId` 仅指向仍存在的卡片），并兼容只返回 `ok` 的旧版原生/测试桩 |
| 取消/停止读卡后，在途 `onTagDiscovered` 仍可回传 `nfcTag`/`nfcError` 弹保存框或错误横幅 | 原生增加 `nfcReaderGeneration`（开始/停止/取消/切 HCE/离开前台/写卡完成递增），`onTagDiscovered` 读卡完成后校验代次与 `nfcReaderOn` 才回传；Dart 增加 `_nfcReaderActive` 读卡会话门控，未在读卡时的迟到事件直接丢弃；开始读卡时清空旧结果 |
| 已取消写入后迟到的 `nfcWriteResult` 仍改写界面 | `nfcWriteResult` 仅在 `nfcWriting==true` 时处理 |
| 前台切换系统 NFC 开关不会恢复 HCE 首选服务/读卡模式，`hcePreferred` 在 NFC 关闭时仍报 true | `MainActivity` 注册 `ACTION_ADAPTER_STATE_CHANGED`（系统保护广播，API 33+ 使用 `RECEIVER_EXPORTED`）：开启时恢复读卡模式或 `setNfcPreferred()`，关闭时重置；`status()` 的 `hcePreferred` 叠加 `nfcAdapter.isEnabled`，并可在前台查询时自愈恢复首选服务；变化后通知 Flutter 执行 `refreshNfcStatus` |
| “仅前台生效”只靠注销 preferred，后台/锁屏时系统仍可能按 AID 默认路由绑定 `CampusHceService` | `CampusHceService.foreground` 由 `MainActivity.onResume/onPause/onDestroy` 维护；后台/锁屏时 `processCommandApdu` 直接返回 `6985`，`Type4Tag` 的 enabled 同样要求前台 |
| HCE 启用失败后回滚也失败（磁盘仍启用新卡）时仍返回普通失败，下次回到前台会被自动注册并模拟“失败”的卡片 | `HceController.restore()` 返回是否已安全恢复到未启用/旧卡；回滚失败时返回明确错误“未能恢复到启用前状态…请手动停止”；新增 Kotlin 单测 `rollbackFailureAfterRegisterFailureReportsStillActiveCardHonestly` |
| `deleteNfcCard` 只看 Dart `nfcHceCardId`，切换在途或 Dart 关联缺失时可删除原生仍在模拟的卡片 | `_hceBusy` 时拒绝删除；只要 `nfcHceCardId==id` 或原生 active 且 `hceCardId` 等于该 id / 为空，就先 `setNfcHceCard(null)` 并确认真实停止后再删除 |

### 2.2 Health Connect 与步数记录

| 缺陷（基线已确认） | 修复 |
| --- | --- |
| `flush()` 在 `_writing==true` 时对 `force:true` 也立即返回；`finishRun()` 随后重置 `_session/_lastMs/_lastSteps` 并强置 `_writing=false`：写入在途时停止会丢失尾段；成功则 `writtenSteps` 少计，失败则整批不入队 | `health_step_writer.dart` 重写为串行 Future 链（`_withLock`）；`flush` 在调用时刻捕获快照（steps/now/runStart/cadence/runId），强制冲刷排队等待在途写入后按快照计算尾段；`finishRun` 等在途与尾段完成后才清时间窗；`resetAnchor`/`setWrite` 同样按调用时刻捕获基线并入队，解决“暂停→继续→停止”快速操作漏写/重写 |
| `_writing` 被 `setWrite`/`finishRun` 强制清零、`retryPending` 无重入保护，可并发写入 | 移除布尔锁，所有写入/补写/锚点重置统一经 `_withLock` 串行；`_scheduledFlushes`/`_retryScheduled` 只做合流 |
| 关闭写入开关后 `retryPending` 仍继续写入队列剩余分段 | 循环条件每次迭代都重新检查 `write && granted && !_disposed` |
| 15s 超时/无响应被当作确定失败重试，且没有 `clientRecordId`，重试可能重复累计 | 每段带确定性 `clientRecordId`（`wayspace-steps-<startMs>-<endMs>`）；原生 `HealthStepWriter.kt` 改为 `Metadata.manualEntry(device, clientRecordId, 1L)`（如实标记模拟数据来源）并 `withTimeout(10s)`；超时/无响应标记为“不确定”，补写复用同一 ID 幂等覆盖 |
| 待补写队列仅存内存，进程回收即丢失 | 队列持久化到 `position_simulator.health.pending.v1`（入队/出队/合并均落盘），`load()` 启动恢复后自动重试；超过 64 段仅合并“确定失败”的旧分段，不确定分段保持独立以免丢步 |
| 模拟步数被标记为 `autoRecorded + Device.TYPE_PHONE`，来源失实 | 改为 `manualEntry`（保留设备信息与稳定 `clientRecordId`）；README 与 `docs/STEP_BRIDGE.md` 同步说明 |
| 旧会话 pending 补写计入新会话 `writtenSteps`；权限撤回期间的尾段被静默丢弃 | 分段记录 `runId`，`writtenSteps` 只统计当前/刚结束会话；`finishRun` 在 `write && !granted` 时把尾段入持久化队列，重新授权后自动补写 |
| “测试写入”静默开启并持久化写入开关、计入本次统计 | `testWrite` 不再修改 `write/_writeConfigured/prefs`，也不计入 `writtenSteps` |
| 二段启动从定点切路线时重置引擎步数与健康锚点前未冲刷/口径不一致 | `beginRouteFromFixed` 保留累计步数（定点摇杆步数属于同一次运行）；`startRouteAfterPointSimulation` 先 `flush(force:true)` 再 `resetAnchor(resetWritten:false)`；运行记录、Health Connect 与界面统计同一口径 |
| `healthState` 权限查询与写入共用单线程队列，写入挂起时状态刷新被阻塞 | 拆分独立 `healthStateExecutor` 处理 `healthState` 与授权结果查询 |
| 权限撤回/重新授权后恢复 | 审核 `refreshState` 逻辑保留：撤回时不写入、保留 pending；重新授权自动补写并清除权限类错误；`flush` 在 `!granted` 时不推进锚点，避免步骤静默消失 |

新增 `flutter_app/test/health_writer_test.dart`（7 个用例）：在途写入 + 强制冲刷尾段、暂停-继续-停止并发不重不漏、在途失败入队/持久化/跨进程恢复幂等补写（断言 `clientRecordId`）、关闭写入开关终止补写、权限撤回尾段入队与重新授权补写、测试写入不改开关/不计统计、旧会话 pending 不污染新会话统计。

### 2.3 高德地图与隐私授权

| 缺陷（基线已确认） | 修复 |
| --- | --- |
| `AmapAccess.setConsent/setKey` 用 `apply()` 提前报成功，未确认落盘、无失败返回；清除 Key 也未校验 `hasKey==false` | 改为 `commit()` + 读回校验并返回布尔；`MainActivity` 在独立 `amapExecutor` 落盘，成功回传真实配置、失败回传可读错误；撤回同意先确认 `consent=false` 落盘再关闭 SDK 隐私同意；Dart `setKey('')` 增加清除失败校验 |
| 地图初始化只有一次性 `onMapLoaded` 回调，没有超时/加载失败通道，异常时永久停在“正在加载地图…” | `AmapView` 增加与实例代际绑定的 20 秒加载超时，超时进入可重试错误浮层；`loaded/error` 取消计时器 |
| 多个存活 `AmapView`（首页 + 编辑页）共用单一 `mapStatus`，退出编辑页后状态卡死在加载中/错误 | `AmapSettings` 按视图 `owner` 登记状态并聚合（最近上报者优先），`unregisterMap(owner)` 在视图销毁时回退到仍存活视图（如首页地图）状态 |
| `AmapView` 缺少实例代际隔离：重建/重试后旧通道迟到 `loaded/error`、旧 `_update` 异常、旧 handler 仍可污染新地图 | 引入 `_generation` 与 `_invalidateInstance()`：`_created/重试/配置 revision 或 ready 变化/dispose` 均解绑旧通道、取消计时器并递增代际；回调、`_update` 异常、`_reportError` 均校验代际与通道一致性；Key/同意变化在 build 阶段同步清旧错误并延迟到帧后上报 loading/idle |
| 无 Key 同意隐私却提示“地图已启用”；准备清单在“已同意未填 Key”时仍说填写 Key | 设置页按 `hasKey` 区分提示（“请继续填写高德 Key”/“地图已启用”）；使用说明步骤待办改为“同意隐私说明并填写 Key”/“填写高德 Android SDK Key” |
| 隐私弹窗内“查看高德隐私政策”打开失败无反馈 | 改为 `await tryCall('openUrl', url, 5s)`，失败弹横幅并提供可手动访问的 HTTPS 地址 |
| 异步入口与弹窗按钮无重入保护：`showAmapSettings` 刷新期间连点叠加多个设置页；隐私弹窗连点可重复提交/二次 pop | `AmapSettings.beginOpen/endOpen` 防重入；`consentBusy` 保证同一时间只有一个同意流程；弹窗按钮加 `finished` 一次性关闭保护 |
| 地形海拔授权乐观更新且忽略 `setBool` 返回值，撤回无确认 | `allowElevation/revokeElevation` 改为只有确认写入成功才更新状态并返回 `bool`；设置页撤回前二次确认、处理失败横幅并禁用重复切换 |

新增 `flutter_app/test/amap_view_test.dart`（4 个用例）：加载超时→错误→重试→新实例 loaded；重试后旧实例迟到 `loaded/error` 被忽略；编辑页销毁回到首页地图状态；销毁后迟到回调被忽略。`test/release_regression_test.dart` 增加隐私弹窗遮罩/系统返回/连点/链接失败、无 Key 同意提示、`AmapSettings` 聚合测试。

### 2.4 后台定位与悬浮窗

| 缺陷（基线已确认） | 修复 |
| --- | --- |
| `startKeepAlive` 发起 `startForegroundService` 后立即返回成功；服务 `onCreate` 中 `startForeground` 失败被吞掉且不通知 Dart，`onDestroy` 还无条件停止共享模拟引擎 | 新增启动握手：`LocationKeepAliveService.awaitStart/deliverStart` 在成功进入前台（通知+WakeLock+工作线程就绪）或失败（含“系统限制在后台启动定位服务”等原因）时回调；`MainActivity` 等待结果（4.5s 超时）后才 `success/error`；`onDestroy` 仅当本次成功进入前台才停引擎，避免启动失败误停刚安装的 TestProvider |
| `startKeepAlive` 超时/异常回滚只 `mockStop` 不 `stopKeepAlive`；`pulse` 依赖 `lastSampleAt>0`，首点未推送时 FGS/WakeLock/250ms 循环无限泄漏；`forceStop` 在引擎已停时不自退 | Dart 回滚同时调用 `stopKeepAlive` + `mockStop` 并检查原生返回的 `ok`；`pulse` 连续 3 个周期发现引擎不活跃即 `stopSelf`；`forceStop` 无条件 `stopSelf`；`MockLocationEngine.stop()` 重置 `lastSampleAt/lastPushedMono` 等状态 |
| 原生后台 `maintain()` 推进的里程/圈数会被下一次 Dart `mockPush` 无条件覆盖并清零 `bgAdvancedMeters`，造成轨迹回跳与里程丢失 | 原生 `push()` 检测“Dart 进度落后且存在未消费后台增量”，此时保留原生进度、按原生进度的路线位置采样，并通过 `mockPush` 结果回传 `advanced/traveled/reversing/laps`；Dart `_tick` 收到增量后 `syncFromBackground`（扣除本次 tick 已推进的距离防重复计数）；Dart 增补 `_resuming/_stopping` 守卫与代次校验，防止恢复对账/停止收尾期间的在途 tick 覆盖状态 |
| Dart 以 GCJ-02 计算路线弧长，原生以 WGS-84 计算，长期后台推进的 `traveled`/圈数边界漂移 | `_nativeRoutePayload` 附带 Dart `length`，原生 `setRoute` 按比例缩放 `cumDist/totalLength` 到同一里程基准 |
| `maintain()` 用 wall clock 节流，系统时间回拨时后台推进停摆 | 新增 `lastPushedMono`（`elapsedRealtime`）节流与 `lastPushedAt` 诊断字段分离 |
| `stopSimulation` 在等待 `mockRouteProgress` 期间无 `_stopping` 守卫，悬浮窗/主界面可并发开始/暂停，计时器也未立即取消 | 入口设置 `_stopping`、递增代次并取消计时器；`startSimulation/startPointSimulation/startRouteAfterPointSimulation/pauseOrResume/handleOverlayPrimaryAction/_requestImmediatePush/_tick` 在 `_stopping`（或 `_resuming`）期间直接返回；`finally` 复位并通知 |
| 首次 `mockPush` 失败/启动取消也会写入 0 米 0 秒的 `RunRecord` | 新增 `_sessionStarted`（首次 push 成功后才置真）；`_finishRun` 只在已开始会话时写入记录；`_startSafely` 异常分支复位 `_lastRunNotified/_sessionStarted` |
| `RealLocationLookup` 流式回调未校验位置时效，可能回放旧缓存 | 提取 `fresh()`（0–15s）并同时用于缓存与流式回调 |
| `openGpxDocument/saveDocument` 在 Activity 销毁时 `documentResult` 悬挂；通知/读卡权限请求结果未真实返回 | `onDestroy` 结算并清理 `documentResult`/`keepAliveResult`/`locationPermissionResult`；`requestLocationPermission` 改为等待 `onRequestPermissionsResult` 返回 `{granted, permanentlyDenied}`，权限页/使用说明/启动流程据此给出明确反馈（授权成功时本次启动直接继续） |

新增/更新测试：`release_regression_test.dart`（启动握手失败回滚、首次定位失败不写空记录、多轮启动-暂停-继续-停止）、`step_bridge_test.dart`（按新口径调整测试写入断言）。

---

## 3. 全项目功能完整性（已修复项）

| 问题 | 修复 |
| --- | --- |
| 定点微调（摇杆/方向键）只改 `_routePoints[0]` 未重建 `RouteGeometry`，点“开始路线”后位置跳回旧起点且下发给原生的路线与界面不一致 | `nudgeFixedBy` 修改后 `rebuildCache()`；暂停时禁止移动（此前暂停仍可被方向键移动，与“位置保持不动”矛盾） |
| 真实定位在途时点“开始模拟”立即报“请先获取真实位置” | `locateReal` 复用并返回在途 Future（`_locateTask`），`startPointSimulation` 等待其完成 |
| 高德编辑页：拒绝海拔授权后每次保存仍重复弹框；无需联网也先弹框；保存被海拔网络查询阻塞；授权后缺少 `mounted` 检查 | 先计算缺失海拔再决定是否询问；`_terrainDeclined` 生效；保存最多等待 3 秒后按现有海拔保存；补全 `mounted` 检查；搜索/坐标/保存前释放焦点；软键盘弹出时隐藏底部面板；`_length` 缓存避免每次 build 重算几何 |
| 运行记录页顶栏“导出/清空”按钮在记录变化后不刷新，且每秒重建 200 张卡片与图表 | 页面顶层包 `AppStateListener(signatureBuilder: 记录集合签名)`，顶栏与正文同帧响应记录增删 |
| 切换单程/往返后，短闭合路线的重命名/备注/复制/翻转被“至少 30 米”拒绝 | 点集未变化时跳过长度校验；新路线长度按 `max(闭合, 开放)` 判定 |
| 定位权限被拒绝/永久拒绝后权限页与使用说明无反馈 | 原生返回真实授权结果；权限页与使用说明显示“未授予…可再次点按授权”或“请到系统应用详情中手动开启精确定位权限” |
| 无限循环（圈数 0）运行时首页显示“剩余 0 米 · 预计 --” | 改为“无限循环 · 已行进 X 米” |
| 首页 NFC 快捷区“仅查看”卡片点击无任何反馈 | 显示说明横幅，引导到 NFC 页查看/设为手机模拟 |
| 关于页/更新弹窗链接失败无反馈；更新检查缺少整体超时；版本比较无法识别预发布→正式版与第 4 段版本号 | `_openUrl` 失败横幅；`_fetchLatestRelease` 15s 整体超时与各阶段超时；`AboutPage.isNewerVersion` 支持 `major.minor.patch[.build][-prerelease]` 语义比较并补单测 |
| 高德设置页 `showAmapSettings` 刷新期间连点可叠加多个页面；保存/清除前键盘未收起 | `beginOpen/endOpen` 重入保护；弹窗/清除前释放焦点 |
| `UiPreferences.load` 用一个 try 包住全部键，单个键类型异常会丢弃其余偏好（运动偏好同理） | 逐键安全读取，仅该键回退默认值；补测试 |
| 权限页用户主动关闭悬浮窗/打开外链等操作失败仅有全局 message（多数页面不可见） | `_call` 与 `AppState.callNative` 对定位权限结果给出横幅反馈；关于页外链失败横幅；其余系统跳转保留原有错误横幅路径 |

---

## 4. UI 与交互优化

- **坐标输入弹窗**：手机紧凑抽屉把“取消 / 定位”固定在抽屉底部（`PrismScaffold.footActions`），正文只滚动表单；小屏 + 1.3x 字号下按钮不再被挤出屏幕（修复原 `ui_smoke_test.dart` 中「取消」点击未命中的真实 UI 缺陷）。横屏/短屏（高度 < 480）不再自动聚焦，避免键盘把表单压扁。横屏滚动到操作栏后可正常取消并返回 `null`。
- **横屏 640x360 导航**：确认原 4 次点击未命中源于折叠侧边栏的标签文字被裁切（`find.text(tab).last` 命中不可见的侧边栏/隐藏页文本），属于测试定位问题；测试改为点击真实侧边栏按钮（`ValueKey(label)`，与 `NavigationSidebar` 真实按钮一一对应），并断言目标页面 marker 出现；`WidgetController.hitTestWarningShouldBeFatal = true` 纳入 `ui_smoke_test.dart` 与 `review_fixes_test.dart`，任何非预期点击未命中都会直接使测试失败（仅保留“保存中再次点击禁用按钮”的显式 `warnIfMissed: false` 用例）。
- **固定底栏安全区**：`AppShell` 固定底栏模式的底部占位由 `80` 改为 `80 + MediaQuery.padding.bottom`，不再让最后一行被系统手势/导航条遮挡。
- **NFC 页**：去掉错误的 `startsWithSection: true`（首卡不再过高侵入顶栏按钮区）；HCE 激活态行尾胶囊包 `Flexible`，320dp + 1.4x 字号下不再溢出并保留 ⋯ 按钮；补对应 320px/1.4x 回归测试。
- **后台标签动画**：`IndexedStack` 的每个一级页包 `TickerMode(enabled: 当前标签)`，运行脉冲/读卡指示等动画不在不可见标签继续 60fps 调度。
- **键盘与焦点**：高德设置保存/清除、地图编辑搜索/选点、坐标弹窗、保存路线等弹窗前释放焦点；地图编辑页软键盘弹出时隐藏底部面板。
- **地图占位/准备提示**：同意隐私后的提示按是否已有 Key 区分；准备清单待办文案与真实阻塞条件一致。
- **地形海拔设置页**：撤回授权增加二次确认（与高德隐私撤回一致），写入失败横幅提示并禁用重复切换。
- **首页地图不重建**：`ConsolePage` 的 hero/地图/NFC 区域添加稳定 key，准备提示消失或布局切换时按 key 复用，不再销毁重建原生高德地图视图。

---

## 5. 性能与代码质量

- **文本缩放滑块**：拖动期间只更新本地值，松手（`onChangeEnd`）才持久化并通知全应用，避免每个拖动步进重建 `PrismApp`；`PositionSimulatorApp` 按配色/纯黑签名缓存两套 `ThemeData`，仅文本缩放变化时复用同一实例，避免整屏截图交叉淡入与重复 HCT 生成。
- **状态刷新合流**：`refreshStatus()` 并发调用合并为同一次原生查询，减少启动/恢复时重复 `getStatus`。
- **步频桥**：`_publishStepBridge` 仅当 steps/cadence/distance/running 变化时才调用原生更新与广播。
- **运行记录页**：按记录签名 gating，不再在模拟运行时每秒重建长列表与图表。
- **地图编辑器**：`_length` 按 `_pts` 身份与闭合状态缓存，避免每次 build/保存重复 `RouteGeometry.build`。
- **启动/恢复去重**：`init` → `_resumeNative` 的重复刷新由合流吸收；HCE 对账与切换共用 `_hceBusy`。
- **可测试性与可维护性**：版本策略集中到 `tools/version_policy.py` / `version_code_baseline.json` / `docs/VERSIONING.md`；`HealthStepWriter` 改为显式串行队列与快照模型；`AmapSettings` 支持多视图 owner 聚合；`MockLocationEngine` 增加后台进度快照协议；`CampusHceService.foreground`、`LocationKeepAliveService` 启动回调集中管理；`AboutPage.isNewerVersion` 暴露为可测静态方法；`STEP_BRIDGE.md`、README 同步更新。

---

## 6. 测试与验证结果（如实记录）

### 6.1 本地已执行并通过

| 项目 | 命令 | 结果 |
| --- | --- | --- |
| Flutter 静态分析 | `flutter analyze --no-pub --no-fatal-infos` | **No issues found** |
| Flutter 测试 | `flutter test --no-pub` | **169 个测试全部通过**（基线 131 → +38），运行日志**无点击未命中警告** |
| 版本策略 Python 单测 | `python -m unittest discover -s tools -p "test_*.py"` | **10 个测试全部通过** |
| 版本策略脚本 | `python tools/verify_android_apk.py --check-policy` | `version=6.1.4, versionCode=6010400, baseline=6.1.3/62103, ok=true` |

新增/扩充的 Flutter 测试（38 个）：
- `test/version_policy_test.dart`（6）：公式、基线、单调性、app 版本、CI 工作流守卫。
- `test/health_writer_test.dart`（7）：并发停止/尾段/持久化/幂等/开关/权限撤回/跨会话统计。
- `test/amap_view_test.dart`（4）：加载超时与重试、旧实例迟到回调、跨视图状态回退、销毁后迟到回调。
- `test/release_regression_test.dart`（16）：隐私弹窗遮罩/返回/连点/链接失败、横屏坐标弹窗、服务启动失败回滚、首点失败不写空记录、多轮启停、6.1.3 数据迁移、损坏偏好隔离、定点微调几何与暂停、短路线重命名/复制、在途定位等待、权限拒绝、版本比较、地图状态聚合、迟到写卡结果、320px HCE 行。
- `test/review_fixes_test.dart` 新增 5 个 HCE/NFC 回归（孤儿关闭失败状态诚实、刷新失败保留关联、切换异常后同步真实卡、切换中拒绝删除与孤儿停止、取消读卡忽略迟到事件），并强化横屏/320px 切页 marker 断言。
- `test/nfc_card_test.dart`：读卡会话门控与迟到标签丢弃；`test/step_bridge_test.dart`：测试写入新口径；`test/ui_smoke_test.dart`：坐标弹窗按钮可见/可点、版本 `v6.1.4`；`test/review_fixes_test.dart` 文本 `v6.1.4` 相关更新。

### 6.2 本地未执行的项目（按用户要求“不需要本地构建”与工具链限制）

- `flutter pub get`：本机 Pub 缓存位于 C: 而工程在 E:，跨盘重命名失败（`OS Error 17`），因此使用既有 `.dart_tool` 的 `--no-pub` 完成 analyze/test。
- `./gradlew testDebugUnitTest` 与 APK 构建（debug / release / arm64）、`lintRelease`、apksigner、zipalign、APK SHA256：未在本地执行，已由 GitHub Actions 完成（见 §6.3）。
- 真机（OnePlus Ace 5 / Android 17）验证尚未进行。

### 6.3 GitHub Actions 验证与正式发布（已执行）

- **main 首次验证 run 52901655290（commit `4b1b6e0`）**：Flutter analyze/test、版本策略校验、Kotlin 编译 + 22 个原生单测、debug/通用/ARM64 正式包签名构建均通过；`Package APKs and verify signature` 失败——实际 APK 校验发现 ARM64 独立包仍含 `arm64-v8a, armeabi-v7a, x86_64`（Flutter 非 split 模式将 `abiFilters` 设为全部默认 ABI，高德 SDK 库未被裁剪）。通用包已通过全部校验（`6.1.4 / 6010400`）。
- **修复 commit `2d44e04`**：`build.gradle.kts` 按 `target-platform` 单 ABI 精确裁剪 `abiFilters`。
- **main 复验 run 52903029094（commit `2d44e04`）**：**全部步骤通过**。Flutter analyze 0 issue + 169 个测试；版本策略 `--check-policy` 与 10 个 Python 单测通过；Kotlin 编译 + 22 个原生单元测试（`testDebugUnitTest` BUILD SUCCESSFUL）；debug / 通用 release / ARM64 独立 release 签名构建成功；实际 APK 校验：
  - 通用正式包：`com.wayspace / 6.1.4 / versionCode 6010400`，ABI `arm64-v8a, armeabi-v7a, x86_64`，高德渲染库 `arm64-v8a, armeabi-v7a`，`map_key_configured=false`；
  - ARM64 独立正式包：`com.wayspace / 6.1.4 / versionCode 6010400`，ABI `arm64-v8a`，高德渲染库 `arm64-v8a`，`map_key_configured=false`；
  - `apksigner verify` 与 `zipalign -c -P 16 4` 均通过；上传 3 个 APK 与 `SHA256SUMS.txt`。
- **正式发布 run 52904311877（tag `v6.1.4`，commit `2d44e04`）**：build 与 release 两个 job **全部步骤通过**，已创建 GitHub Release [WaySpace v6.1.4](https://github.com/hiocobueno653-pixel/position-simulator-android/releases/tag/v6.1.4)（2026-12-31T05:01:56Z 发布，draft=false、prerelease=false）。Release 产物（4 项）：
  - `position-simulator-flutter-release.apk`（104,883,026 字节）SHA256 `5e77769b3ddc0a663185a08c7b1ee590dfc12355fad6f64c8c52c3320cbb1b32`
  - `position-simulator-flutter-release-arm64-v8a.apk`（64,620,105 字节）SHA256 `c784c696951a5445861069fa1138eb0dc987387a1f5f9ca0f034e65aaea617d8`
  - `position-simulator-flutter-debug.apk`（126,775,213 字节）SHA256 `494590e8474908b3c2eb0169276b594409f2aa0587201309081029de53b7c696`
  - `SHA256SUMS.txt`（323 字节）


---

## 7. 残余风险与未覆盖项

1. **Kotlin 改动已由 CI 编译与单测验证，但未经真机**：`MainActivity.kt`（启动握手、权限结果、NFC 代际、广播接收器）、`LocationKeepAliveService.kt`、`MockLocationEngine.kt`、`HealthStepWriter.kt`（`withTimeout` / `Metadata.manualEntry`）、`AmapAccess.kt` 等在 CI 中编译通过、22 个原生单测通过并成功打入签名 APK；运行时行为仍需真机复验。
2. **Health Connect 真机**：`clientRecordId` 幂等覆盖、`manualEntry` 在第三方运动应用中的展示/过滤行为、后台写入限制与重新授权补写未能真机验证；相关 UI/协议行为已有单元测试覆盖 mock 路径。
3. **HCE / NFC 真机**：`ACTION_ADAPTER_STATE_CHANGED` 在目标 ROM 上的广播接收、前台标记对 APDU 的拦截、`setPreferredService` 失败场景与“回滚双失败”需真机复验；`CampusHceService.foreground` 依赖 Activity 生命周期，应用被系统杀死后服务默认不响应。
4. **后台定位**：Android 14+ 从后台（悬浮球）启动位置型前台服务的系统限制现以失败回滚 + 明确提示处理，未引入 `ACCESS_BACKGROUND_LOCATION`；若用户需要“完全后台启动”，需后续产品决策与权限引导。悬浮窗/通知控制在 Activity 被彻底销毁（Back 退出导致 FlutterEngine 销毁）后仍无法驱动 Dart 会话，本次未做原生控制器下沉，属于已知架构限制。
5. **后台/前台切换边界**：原生 `push()` 已保护后台推进不被覆盖，以及恢复/停止期间的 tick 守卫；`syncFromBackground` 在“tick 已推进 ≤1s 后又收到后台增量”的极端时刻仍可能对 `totalDistance` 有 ≤1s 的轻微重复计距（traveled/位置/Laps 以绝对值为准，不会回跳），未做真机高频切换验证。
6. **版本策略基线**：`v6.1.4` 正式发布后已按 `docs/VERSIONING.md` 将 `tools/version_code_baseline.json` 更新为 `6.1.4 / 6010400`；后续开发版本（如 6.1.5 = `6010500`）的 versionCode 必须严格大于 6010400，6.1.4 源码本身仍可通过“等于基线”的发布后校验。
7. **背包项**：`MotionSettings` 的“定点模式”开关仍会被两段启动/路线选择覆盖（现有产品行为，未改）；自定义取色器的无障碍语义、若干 28–36dp 小触控目标、表单抽屉顶部 2dp 细节、`AlertDialog` 极短视口与 `FormSheet` 横屏键盘的 prism_ui 级布局优化未在本次实施；`AmapPlatformView` 折线/标记重建优化、`mockPush` 主线程执行与 `HceStore` 主线程 commit 未改。
8. **未涉及**：`android/` 目录为早期原生参考实现，不在本次范围；未改动签名密钥与敏感配置；未提交、未推送、未创建 Release。

---

## 8. 真机最小复验清单（OnePlus Ace 5 / Android 17）

1. **覆盖升级**：从 `v6.1.3` 通用包（60103）与 `arm64-v8a` 独立包（62103）分别直接安装 `v6.1.4` 通用包（6010400）与 ARM64 独立包（6010400），均无需卸载且数据保留；再用 6.1.4 ARM64 包覆盖 6.1.4 通用包（及反向），确认同版本互装成功；`设置 → 关于` 显示 `v6.1.4`。
2. **NFC 读取**：开始读取 → 贴卡成功 → 取消保存；再次读取后立即点停止读卡，再贴卡确认无保存框；读卡失败（移开标签）不重放旧标签；打开保存框时连续贴卡只提示不叠框；切换系统 NFC 开关后读卡/HCE 状态自动恢复。
3. **HCE**：启用卡片 → 另一台设备读卡成功；锁屏/切后台后贴靠应失败（不模拟）；取消读卡/停止后界面与原生状态一致；删除正在模拟的卡片会先停止再删除；NFC 关闭时显示真实状态。
4. **Health Connect**：授权后开启写入 → 跑一段路线中暂停/继续/停止，在健康连接中核对总步数与“本次已写入”一致且无重复记录；连续快速启停两次确认无跨会话重复/污染；开启飞行模式或拒绝后台写入后回到前台确认补写；撤回权限再授权确认恢复；关闭写入开关后“测试写入”不自动打开开关。
5. **高德地图与隐私**：开始页/设置页/保存 Key 后三处入口验证同意、暂不使用、点遮罩、系统返回、连续点击；断网/错误 Key 下等待加载超时出现可重试错误；重试后新地图正常加载；首页→编辑页→返回后首页地图状态不被编辑页错误覆盖；撤回隐私同意后地图立即不可用；隐私政策链接失败有提示。
6. **后台定位与悬浮窗**：应用内开始 → 切后台/锁屏观察前台服务通知与位置持续更新；悬浮窗开始/暂停/继续/变速/停止；后台期间（节流时）恢复前台确认位置连续、里程/圈数不跳变；快速启动→停止、启动中按悬浮球操作、从悬浮球在后台启动（Android 17 应给出明确失败提示并回滚）；停止后确认通知消失、无残留 WakeLock/模拟提供器；NFC/权限在运行中变化时提示正确。
7. **二段启动与定点微调**：选路线 → 模拟起点 → 摇杆/方向键微调起点 → 开始路线，确认从微调后的起点出发、轨迹连续；暂停时方向键不移动；旋转/横屏 640×360 下四个主标签与坐标弹窗按钮可点、无遮挡。
8. **运行记录/UI**：完成多轮运行后查看记录、删除、清空、导出 CSV；首页无限循环模式显示“无限循环”；320dp + 1.4x 字号下 NFC 激活态卡片、设置页、记录页无溢出；固定底栏模式下末行不被手势条遮挡。
9. **数据迁移**：保留 6.1.3 的路线、记录、NFC 卡片、外观/健康/地形授权后升级，逐项确认不丢失、不重置；首次安装流程与权限拒绝/永久拒绝引导正常。

---

## 9. 发布条件判断

- **代码审查**：已完成（含独立复审）。
- **代码修改**：已完成并提交（`4b1b6e0` 主改动、`2d44e04` 独立 ABI 裁剪修复；提交到本地并推送至 `origin/main`）。
- **自动化测试（Dart/Flutter + Python）**：本地与 CI 均通过——`flutter analyze` 0 issue，169 个 Flutter 测试，10 个 Python 版本策略测试。
- **Android 原生编译/单元测试/APK 构建与校验**：**CI 已通过**（run 52903029094 / 52904311877）——Kotlin 编译 + 22 个原生单测、debug/通用/ARM64 构建、实际 APK versionCode 6010400 配对校验、高德渲染库与无内置 Key 校验、apksigner、16 KB zipalign。
- **正式发布**：**已完成**——tag `v6.1.4`，GitHub Release [WaySpace v6.1.4](https://github.com/hiocobueno653-pixel/position-simulator-android/releases/tag/v6.1.4) 已发布，产物与 SHA256 见 §6.3。
- **真机验证**：**尚未进行**（发布后按 §8 最小复验清单补测）。

结论：**6.1.4 已完成本地提交、CI 全流程验证并发布正式 Release；真机 NFC/HCE、Health Connect、高德地图、后台定位/悬浮窗与覆盖升级仍为发布后待复验项，复验发现的问题需在后续补丁版本修复。**
