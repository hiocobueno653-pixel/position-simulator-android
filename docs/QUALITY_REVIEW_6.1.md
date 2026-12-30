# WaySpace 6.1.0 产品质量审查与修复记录

本轮审查基于 `main`（`8b6aa19`）在保留现有功能、设计风格、包名 `com.wayspace` 与全部用户数据键的前提下进行，不新增功能入口、不恢复已删除的路线/NFC 详情页与「写入普通标签」，未发布新版本。

## 一、发现的问题（按严重程度）

| 级别 | 问题 | 影响 |
| --- | --- | --- |
| 高 | NFC 卡片移除详情页后丢失「复制摘要」入口（长按菜单与 ⋮ 菜单均无该项，提示文案却仍在引导用户“长按可复制摘要”） | 已保存卡片的 NDEF 摘要无法再复制 |
| 高 | 高德 Key 保存未捕获原生异常：`amapSetKey` 抛错时 `_saving` 永远为 true，按钮卡在加载态，无错误提示也无法重试；原生返回未含 `hasKey` 也当作成功 | 地图设置页可能永久卡死，用户只能杀进程 |
| 高 | 高德隐私同意流程不统一：设置页「同意隐私说明」直接切换、不经隐私说明表单；撤回无确认；`amapSetConsent` 抛错未处理；保存 Key 后拒绝隐私表单没有任何结果提示 | 合规流程不一致，失败时静默 |
| 高 | 路线搜索在前台页之外的 IndexedStack 标签页中仍保持搜索态：`PopScope.canPop` 被隐藏的路线页拦截系统返回；切到其它标签页后软键盘与焦点残留，返回时仍停留在过滤结果 | 其它标签页按返回键被隐藏页面“吃掉” |
| 高 | 高德地图原生初始化失败只画原生 TextView，Flutter 侧不知道；读卡时开启 HCE 后页面仍显示“等待贴卡”；HCE 首选服务注册结果被 `runCatching` 吞掉，失败也报“已设为手机模拟” | 界面状态与真实能力不一致 |
| 中 | 搜索展开的 post-frame `requestFocus` 未校验仍处于搜索态/前台页，快速展开后立即返回会留下焦点；键盘搜索键无效 | 偶发键盘/焦点残留 |
| 中 | 高德 Key 清除无确认、连点无保护；隐私政策/申请指南直接 `NativeBridge.call('openUrl')` 未捕获异常 | 误触清 Key；无浏览器时未处理异常 |
| 中 | `amapConfig` 读取失败被静默吞掉，页面显示为“未配置”，无法区分读取失败与未配置 | 误导用户重复填写 Key |
| 中 | 路线重命名/改备注无 try/catch（弹窗回调里抛错会到框架）；GPX 导入导出、CSV 导出失败直接拼接原始异常文本；取消导出无反馈；GPX 导出文件名未过滤路径保留字符 | 错误提示不可读或静默 |
| 中 | 权限页、设置页、使用说明抽屉直接 `NativeBridge.call(...)` 打开系统设置，未捕获 `NATIVE_ERROR` | 无法跳转时按钮无反应且异常上抛 |
| 中 | 路线列表每次重建都对每条路线重算 `RouteGeometry.build`（每秒状态刷新、每次搜索输入都会触发） | 大路线库时列表页周期性掉帧 |
| 中 | 启动时 `getStatus`、`amapConfig`、`appVersion` 三个互不依赖的原生调用串行等待 | 首帧前白屏时间变长 |
| 中 | NFC 保存弹窗未防重入，连续贴卡可叠出多个弹窗；NFC 解码/跳转/HCE 错误直接拼接原始异常 | 弹窗堆叠、错误文案不可读 |
| 中 | HCE 协议与状态：CC 声明 MLe=255，单次响应 257 字节可能超过 ISO-DEP 单帧；NDEF 容量 4096 与 Dart 上限 4096 不一致（4096 字节消息实际放不下 2 字节 NLEN）；`reset` 未同步；读取端在系统 NDEF 技术存在但读取失败时不回退 ISO-DEP；HCE 持久化用 `apply` 异步落盘 | 部分读卡器/手机上手机模拟读不出来或被误报成功 |
| 低 | 路由编辑器搜索只捕获 `PlatformException`，保存时 `_loadTerrain` 异常会使 `_saving` 卡住，保存中仍可触发退出确认 | 边界场景卡状态 |

## 二、修复内容

### NFC 复制摘要与菜单回调
- `flutter_app/lib/src/ui/nfc_page.dart`
  - 恢复长按 / ⋮ 菜单首项「复制摘要」：复制 `card.summary`，成功横幅「已复制卡片摘要」，失败「复制失败，请重试」；与空卡片提示“长按可复制摘要或设为手机模拟”及历史记录的「已复制记录摘要」文案体系一致。
  - 卡片菜单回调继续走页面 State 方法（不依赖弹窗自身 context），并新增弹窗关闭后回调仍生效的回归测试。
  - NFC 保存弹窗增加 `_saveDialogOpen` 防重入（try/finally 复位）；`_toggleHce` 同步读取态。

### 高德 Key / 隐私授权 / 异常与重试
- `flutter_app/lib/src/platform/amap.dart`
  - 新增 `AmapSettingsException`；`setKey` / `setConsent` 捕获 `PlatformException` / `MissingPluginException`，校验返回配置（`hasKey`、`consent`），失败抛出可直接展示的中文消息。
  - `refresh` 失败记录 `loadError`（不再静默当作未配置）。
  - `requestMapConsent` 统一为返回 `Future<bool>` 的唯一隐私同意表单，写入失败给横幅；开始页地图占位、设置页、保存 Key 后三处共用。
  - `AmapView` 处理原生 `error` 事件，地图初始化失败时 Flutter 侧同样显示错误浮层。
- `flutter_app/lib/src/ui/amap_settings_page.dart`
  - 保存失败：`_saving` 复位、内联错误提示、保留输入内容直接重试；重复点击/加载中不重复提交；成功后自动弹出同意表单，拒绝时提示「尚未同意隐私说明，地图暂未启用」。
  - 同意隐私说明改为打开统一表单；撤回隐私同意、清除 Key 均先确认；开启/撤回有 busy 防连点。
  - 读取配置失败时显示警告行 + 「重试」按钮。
  - 外部链接改用 `tryCall` + 失败横幅。
- `flutter_app/lib/src/ui/console_page.dart`：开始页地图未就绪入口按 `consent / hasKey` 显示真实状态，先走统一隐私表单，同意后仅在仍缺 Key 时进入设置页。
- `flutter_app/android/app/src/main/kotlin/com/wayspace/maps/AmapPlatformView.kt`：初始化失败延后向 Flutter 发送 `error` 事件。

### 路线搜索状态
- `flutter_app/lib/src/ui/routes_page.dart`
  - 监听 `PageActivityScope`：路线页切到后台标签时静默收起搜索、清空关键词、释放焦点；`PopScope` 仅在「路线页在前台且搜索中」时拦截返回，后台页不再劫持系统返回。
  - `_openSearch` 的 post-frame 聚焦回调校验 `mounted && _searching && _active`，消除快速展开→关闭的焦点竞态。
  - 「重置筛选」同时退出搜索态并释放焦点。
- `flutter_app/lib/src/ui/routes_search_bar.dart`：键盘搜索键收起软键盘并保留过滤结果。

### 数据一致性与异常反馈
- `flutter_app/lib/src/ui/prism_kit.dart`：新增 `friendlyErrorMessage`，统一把 `PlatformException / FormatException / Bad state / Invalid argument` 转为可读中文。
- `flutter_app/lib/src/ui/route_actions.dart`：重命名/备注/复制/翻转/导出统一 try/catch 与可读错误；导出取消显示「已取消导出」；GPX 文件名过滤 `\/:*?"<>|` 等保留字符。
- `flutter_app/lib/src/ui/routes_page.dart`：新建/定点/导入 GPX 错误可读化；用户取消文件选择显示「已取消导入」，空文件明确报错；路线长度按实例缓存。
- `flutter_app/lib/src/ui/history_page.dart`：CSV 导出失败可读化、取消有反馈。
- `flutter_app/lib/src/ui/amap_editor_page.dart`：地点搜索捕获全部异常（含超时/插件缺失）；保存时海拔查询异常不再卡住 `_saving`；保存中阻止退出确认。
- `flutter_app/lib/src/ui/permissions_page.dart`、`settings_page.dart`、`setup_guide.dart`：系统设置/权限申请调用统一捕获并横幅提示。
- `flutter_app/lib/src/state/app_state.dart`：NFC 解码/动作/HCE 异常文案可读化；`setNfcHceCard` 本地校验空内容与 8190 字节上限；启动时并行执行三个独立原生查询。

### 手机模拟（HCE）专项优化
- `flutter_app/android/app/src/main/kotlin/com/wayspace/MainActivity.kt`
  - `setNfcPreferred()` 返回注册结果；`nfcSetHce` 校验容量（8190 字节），注册失败时回滚 `HceStore` 并返回明确错误，成功返回 `{ok: true, preferred: true}`；新增 `openNfcSettings`。
  - 读取标签抽出 `readNdefBytes`：系统 NDEF 技术缺失、读取异常或内容为空时自动回退 ISO-DEP + Type 4 APDU 读取；`TagLostException`/IO 异常给出中文提示。
- `flutter_app/android/app/src/main/kotlin/com/wayspace/nfc/Type4Tag.kt`
  - CC 改为 MLe/MLc = `0x00F0`（240，单帧响应 242 字节，安全低于 ISO-DEP 256 字节帧上限），NDEF 文件容量 `0x2000`（8192 字节，最大 NDEF 8190 字节），与 Dart 上限一致。
  - `reset` 同步化、`completedReads` 加 `@Volatile`，文件 ID 拼接加显式括号。
- `flutter_app/android/app/src/main/kotlin/com/wayspace/nfc/HceStore.kt`：HCE 开关与内容改为 `commit()` 同步落盘。
- `flutter_app/lib/src/state/app_state.dart` / `lib/src/ui/nfc_page.dart`
  - 开启 HCE 前读取态同步停止并收起“等待贴卡”；无 HCE 硬件能力时直接提示不调用原生。
  - 卡片状态 Chip 按真实状态显示「模拟中 / 读取中暂停」；底部说明与「手机模拟提示」入口明确告知“仅在本应用前台生效”、提供系统 NFC 设置入口。
  - 启用成功横幅补充“保持本应用在前台，另一台设备贴靠即可读取”。

## 三、性能数据

以下为本机 Flutter 3.47.6（Dart 3.13.5，Windows）测试 VM 实测，脚本为临时基准、测量后已移除：

| 项目 | 数据 | 说明 |
| --- | --- | --- |
| `RouteGeometry.build` 全量列表（60 条 × 2000 点） | 约 **14.5 ms / 次**（5 轮共 72 ms） | 修复前路线页每次重建都会全量重算；缓存后仅新建或翻转闭路状态时计算一次 |
| `AppState.init` 三个原生调用（各 40 ms 延迟） | **59 ms** | 串行至少 120 ms；改为 `Future.wait` 并行 |
| 模拟 tick 通知频率 | 不变（每 4 次 tick 通知一次，即 1 Hz） | 现有节流已合理，未新增缓存 |

未发现需要引入新依赖或大规模重构的瓶颈；长列表（路线/记录）在真实大样本下的滚动帧率需真机 Profile 模式复测。

## 四、验证结果

- 基线（修改前）：`flutter analyze --no-pub` 无问题；`flutter test --no-pub` **91 个测试全部通过**。
- 修改后：`flutter analyze --no-pub` 无问题；`flutter test --no-pub` **108 个测试全部通过**（新增 `test/review_fixes_test.dart` 17 个测试）：
  - NFC 长按/⋮ 菜单「复制摘要」（含弹窗关闭后回调）、剪贴板内容与横幅；
  - HCE 成功需原生确认注册、失败回滚并展示原因、无 HCE 能力前置拦截、读卡中开启 HCE 同步停止读卡；
  - 高德 Key 保存失败恢复与重试、飞行中重复点击只提交一次、统一隐私表单、撤回二次确认、同意写入失败横幅、清除 Key 二次确认、配置读取失败重试；
  - 路线搜索切页自动收起并释放键盘、系统返回先关搜索、键盘搜索键仅收起键盘并保留过滤、展开动画中返回不残留焦点；
  - 路线删除取消保留路线与选中状态；
  - v6.1.0 → 当前版本升级后路线/选中/记录/引擎配置/上次路线/动效/主题偏好/NFC 卡片与 HCE 选中/Health Connect/海拔授权全部保留，写入仍沿用原存储键；
  - 启动原生查询并发发起。
- `pub get`：因本机 Pub 缓存目录跨盘重命名失败，使用已有 `.dart_tool/package_config.json` 以 `--no-pub` 运行；依赖版本未变。

## 五、未验证项与风险

- **Android 构建与 APK 校验未执行**：当前环境没有 Android SDK、JDK、Gradle，`flutter doctor -v` 报 “Unable to locate Android SDK”；`tools/verify_android_apk.py` 依赖 SDK 内 `aapt2` 且本机无 Python。因此 Kotlin 改动（`MainActivity.kt`、`Type4Tag.kt`、`HceStore.kt`、`AmapPlatformView.kt`）**未经编译验证**，需在具备工具链的机器或 GitHub Actions 上运行 `flutter analyze --no-fatal-infos`、`flutter test`、`flutter build apk` 与 APK 校验（版本、真实地图渲染库、ABI、16 KiB 对齐、签名）。
- `dist-6.1.0/` 下的 APK 为修改前旧产物，未重新打包、未上传，不含本轮修复。
- **真机能力全部未实测**：HCE 手机模拟需两台 NFC 手机验证（建议分别测试：前台开启后贴靠读取、读卡器 App 关闭“兼容读取”、兼容读取开启、停止模拟后读取失败、切后台后读取按提示不可用）、高德真实地图渲染与 Key 绑定、实体标签读写、Health Connect、悬浮窗、前台保活。
- HCE 首选服务在应用进入后台/锁屏后会被 Android 回收，这是系统限制；本轮通过如实提示与系统 NFC 设置入口处理，未引入绕过机制，也未承诺后台持续模拟。
- 大面积 HCE 内容（接近 8190 字节）在慢速读卡器上的单次交互耗时未实测。
- 新测试中 HCE 相关用例依赖 mock 原生返回，只能证明 Flutter 侧状态机与文案；APDU 协议改动需配合真机或原生单测复核。
