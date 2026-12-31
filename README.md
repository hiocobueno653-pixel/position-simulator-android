# WaySpace

[![Flutter APK](https://github.com/hiocobueno653-pixel/position-simulator-android/actions/workflows/flutter.yml/badge.svg)](https://github.com/hiocobueno653-pixel/position-simulator-android/actions/workflows/flutter.yml)

WaySpace（位置模拟）：Android 8.0+ 位置模拟与 NFC 工具（包名 `com.wayspace`，当前 6.1.4）。整站基于 [prism_ui](https://github.com/chen08209/prism_ui) 重构，采用纯 Flutter + GLSL 液态玻璃底部导航（`NavigationDock`）、宽屏自适应 `NavigationSidebar`、4 套 HCT 动态色彩风格、纯黑深色与超精细玻璃，内置高德真实地图，数据保存在本机，无卡密、账号或自建授权服务器。

**[下载最新 APK](https://github.com/hiocobueno653-pixel/position-simulator-android/releases/latest)** · [界面与交互设计](docs/UI_REFACTOR.md)

## 使用流程

底部四个标签页：**开始**（运行控制台）· **NFC** · **路线** · **设置**。配置类入口统一收在「设置」，按 外观与交互 / 模拟与定位 / 地图与海拔 / 步频与计步 / 权限与系统 / 数据与隐私 / 帮助与关于 分组。

1. **首次准备**：在「开始」页的「开始前还差 N 项」提示或「使用说明」里依次完成——允许精确定位、在系统开发者选项把「位置模拟」设为模拟位置信息应用、开启系统定位、填写高德 Android SDK Key 并同意隐私说明、授权悬浮窗权限。全部完成后提示自动隐藏。
2. **读取 NFC 卡片**：进入「NFC」页贴卡读取并保存；也可以在首页「NFC 快捷运行」看到已保存卡片。
3. **开启悬浮控制窗**：首页顶栏悬浮窗图标（或 设置 → 权限与系统 → 权限与定位环境），切到后台后显示贴边悬浮球。
4. **点击 NFC 卡片运行**：点按已保存卡片直达对应应用的对应页面（优先按系统 NFC 标签方式 `ACTION_NDEF_DISCOVERED` 直达）；不可自动运行时会给出提示，长按或 ⋮ 菜单可复制摘要、手机模拟、重命名或删除。
5. **第一次点击「模拟起点」**：在首页大按钮或悬浮窗里点按一次，只在路线起点模拟位置，位置保持不动。
6. **第二次点击「开始路线」**：再次点按开始沿路线移动；悬浮窗会 Toast 提示当前阶段。
7. **路线中随时切换速度**：首页速度档位或后台悬浮窗的「− / ＋」在 步行 / 慢跑 / 快跑 / 骑行 / 驾车 之间切换，立即生效。

## 功能

- 高德标准／卫星地图、地点搜索、点按选点、拖动标记、坐标精确输入、撤销／重做。
- WGS-84、GCJ-02、BD-09 坐标输入。地图内部使用 GCJ-02，Android 系统输出使用 WGS-84。
- 定点、闭合循环、单程与往返路线；两段式启动（首次点按仅模拟起点，再次点按开始路线）；无打卡点停顿与横向偏移。
- 跑步闭合路线自然变速与真实步频模拟：每圈随机安排平缓加减速段并校正单圈均速；步频最低严格达标 100 步/分，结合配速变化、多频自然节律与 1.2s 生物力学惯性平滑波动。定点模式下 360° 摇杆移动同样推进步频与步数。
- **步频模拟免 root**：运行中按步频产生步数，写入 Health Connect 的 StepsRecord（Android 14+ 内置，模拟数据以 `manualEntry` 来源如实标记，并带稳定 `clientRecordId` 幂等重试），并开放 `content://com.wayspace.steps/current` 只读 ContentProvider 与 `com.wayspace.STEP_SNAPSHOT` 广播，其他应用可直接读取 steps / cadence / distance_m / running / updated_at。暂停、停止或定点静止时步频输出为 0；待补写队列持久化，进程回收后仍可补写（见 `docs/STEP_BRIDGE.md`）。
- NFC 标签读取：支持文字、HTTP(S) 网址、应用自定义 Scheme、Android `intent://` 深链的读取；已保存卡片点击时优先按系统 NFC 标签方式（`ACTION_NDEF_DISCOVERED` + 原始 NDEF 消息 + AAR 包名）直达目标应用页面，其次 App Link / Scheme / Intent URI，链接全部不可用时才启动应用首页兜底。已保存卡片还可设为手机模拟（HCE，只读 Type 4 NDEF 标签，保持应用在前台时另一台设备贴靠即可读取，注册失败会明确提示），并可在长按或 ⋮ 菜单中复制摘要、重命名或删除。
- 后台持续生效：独立前台定位服务（`FOREGROUND_SERVICE_TYPE_LOCATION` + `HandlerThread` + `PARTIAL_WAKE_LOCK`）在应用退到后台时沿 WGS-84 路线持续推进并投递位置。
- 悬浮控制窗（玻璃悬浮球 + 玻璃胶囊）：开启后**只在退出应用（切到后台）时显示**，应用内不显示；收起时是可拖动、按状态变色的 54dp 圆形玻璃球，点按展开为玻璃胶囊控制条——模拟起点／开始路线、暂停／继续、速度 − 数值 ＋、停止与关闭，点按不会跳回应用；Android 12+ 使用窗口后模糊，其余设备退回半透明渐变玻璃。
- 启动获取真实位置，运行中的会话保持模拟位置；可手动刷新真实定位。
- 选点自动查询地面海拔，路线中插值；可手动覆盖。查询失败会明确提示，保留手动值。
- 路线库（收藏、搜索、备注、复制、翻转）、GPX 文件导入／导出（含海拔）、本地运行记录（设置 → 数据与隐私 → 运行记录，单条删除前确认）与 CSV 导出。
- 高德地图设置独立成页：本机 Key 状态、包名／SHA1 绑定信息一键复制、Key 录入校验、清除 Key、隐私同意与撤回；保存 Key 后若尚未同意隐私说明会自动弹出隐私协议表单。
- Prism UI 界面：`PrismApp` / `PrismScaffold` / `NavigationDock` / `NavigationSidebar` / `ConnectedButtonGroup` / `ProportionBar` / `LineChart` / `EmptyIllustration` / `showFormSheet` / `ContextMenuRegion` / `GlyphBadge` / `GlyphTone` 与 GLSL 液态玻璃，支持浅色／深色／跟随系统、纯黑 OLED、4 套色彩风格（鲜明／浸染／柔和／纯净）、8 款主题主色与玻璃渲染精度切换。

第三方应用可能使用自己的网络定位、缓存或拒绝 Android 模拟位置；系统成功回读不代表所有第三方应用都会采用。本应用保留标准 Mock 标记，不提供绕过机制。

## 地图与海拔

地图由高德 Android SDK 提供。本应用**不内置**任何高德 Key：初次使用需同意地图隐私说明，并在“高德地图设置”中自行填写绑定当前包名与签名 SHA1 的 32 位高德 Android SDK Key（仅保存在本机）。

海拔来自 [Open-Meteo Elevation API](https://open-meteo.com/en/docs/elevation-api) / Copernicus DEM GLO-90，约 90 米分辨率，是地面估算，不能推断楼层高度。首次查询需单独同意发送点位坐标，可在设置撤回。服务可用性及使用范围以供应商条款为准，无需自建服务器。

## 构建与发布

主线源码位于 `flutter_app/`，Dart 负责界面和轨迹，Kotlin 负责高德视图、LocationManager、前台保活服务与悬浮控制。`android/` 保留早期原生实现作参考。分层规则与模块依赖见 [架构说明](docs/ARCHITECTURE.md)。

GitHub Actions 在 `main`、PR、`v*` 标签和手动触发时运行：

1. Flutter 静态检查和全部测试，以及版本号策略校验（`python3 tools/verify_android_apk.py --check-policy`）。
2. ARM64 调试包；可信分支／标签构建 ARMv7 + ARM64 通用正式包，并额外以 `--target-platform android-arm64`（不启用 `--split-per-abi`）产出独立 arm64-v8a 正式包（`position-simulator-flutter-release-arm64-v8a.apk`）。
3. 校验**实际 APK** 的版本号、包名、ABI、真实地图渲染库、禁止内置地图 Key、签名及 16 KB ZIP 对齐：通用正式包与 ARM64 独立正式包必须携带完全相同的策略 versionCode，且高于历史已发布基线。
4. 上传 APK 和 SHA256；`v*` 标签自动发布 Release。

### 版本号策略

`versionCode = major * 1_000_000 + minor * 10_000 + patch * 100`（末两位保留，正式版为 `00`；minor、patch 不超过 99），例如 `6.1.4` → `6010400`。同一版本的所有 ABI 共用同一 versionCode，因此通用包与 ARM64 独立包可以互相覆盖升级，新版本也一定高于历史已发布版本（含 6.1.3 及更早由 `--split-per-abi` 产生的 62103 等带偏移版本号）。策略由 `tools/version_policy.py`、`tools/version_code_baseline.json`、`flutter_app/android/app/build.gradle.kts` 与 `flutter_app/test/version_policy_test.dart` 共同守卫；每次正式发布后把 `tools/version_code_baseline.json` 更新为刚发布的版本与 versionCode。详见 [docs/VERSIONING.md](docs/VERSIONING.md)。


需要以下仓库 Secrets：

- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

PR 不注入签名密钥，不发布正式包。密钥、签名文件和第三方 APK 不应提交到仓库。

本地检查：

```powershell
cd flutter_app
flutter pub get
flutter analyze
flutter test
# 版本号策略与防回退校验（在仓库根目录执行）
python tools/verify_android_apk.py --check-policy
python -m unittest discover -s tools -p "test_*.py"
```

本地调试无需配置文件：安装后在应用内「高德地图设置」复制包名（`com.wayspace`）与 SHA1，填写自己申请的 32 位高德 Android SDK Key 即可启用地图。高德 SDK 的渲染库仅含 ARM，x86 模拟器需支持 ARM 转译并安装 ARM64 APK。正式安装包由 GitHub Actions 签名和发布。
