# 位置模拟

[![Flutter APK](https://github.com/hiocobueno653-pixel/position-simulator-android/actions/workflows/flutter.yml/badge.svg)](https://github.com/hiocobueno653-pixel/position-simulator-android/actions/workflows/flutter.yml)

Android 8.0+ 位置模拟与 NFC 工具（包名 `com.positionsimulator`，当前 5.5.1）。整站基于最新 [prism_ui](https://github.com/chen08209/prism_ui)（上游提交 `56c7cde`）重做，采用纯 Flutter + GLSL 液态玻璃底部导航（`NavigationDock`）、宽屏自适应 `NavigationSidebar`、4 套 HCT 动态色彩风格、纯黑深色与超精细玻璃，内置高德真实地图，数据保存在本机，无卡密、账号或自建授权服务器。

**[下载最新 APK](https://github.com/hiocobueno653-pixel/position-simulator-android/releases/latest)** · [iOS 原生 UI 与流体玻璃重构](docs/UI_REFACTOR.md)

## 功能

- 高德标准／卫星地图、地点搜索、点按选点、拖动标记、坐标精确输入、撤销／重做。
- WGS-84、GCJ-02、BD-09 坐标输入。地图内部使用 GCJ-02，Android 系统输出使用 WGS-84。
- 定点、闭合循环、单程与往返路线；两段式启动（首次点按仅模拟起点，再次点按开始路线）；无打卡点停顿与横向偏移。
- 跑步闭合路线自然变速与真实步频模拟：每圈随机安排平缓加减速段并校正单圈均速；步频最低严格达标 100 步/分，结合配速变化、多频自然节律与 1.2s 生物力学惯性平滑波动。
- NFC 普通标签读写：支持文字、HTTP(S) 网址、应用自定义 Scheme、Android `intent://` 深链读取与写入，写入前检查只读／容量并读回核验；已保存卡片点击时优先按系统 NFC 标签方式（`ACTION_NDEF_DISCOVERED` + 原始 NDEF 消息 + AAR 包名）直达目标应用页面，其次 App Link / Scheme / Intent URI，链接全部不可用时才启动应用首页兜底，并明确提示是否命中页面入口。已保存卡片还可设为手机模拟（HCE，只读 Type 4 NDEF 标签）。
- 步频模拟跨应用共享：运行中把累计步数按步频写入 Health Connect 的 StepsRecord（Android 14+ 内置），并开放 `content://com.positionsimulator.steps/current` 只读 ContentProvider 与 `com.positionsimulator.STEP_SNAPSHOT` 广播，其他应用可直接读取 steps / cadence / distance_m / running / updated_at。
- 内置 LSPosed 步频传感器注入模块：在 LSPosed 启用「位置模拟」并勾选目标 App 作用域后，直接改写目标 App 的加速度计 / 步数传感器回调为按步频的模拟波形（`StepSensorHook`，见 `docs/STEP_BRIDGE.md`）。
- 后台持续生效：独立前台定位服务（`FOREGROUND_SERVICE_TYPE_LOCATION` + `HandlerThread` + `PARTIAL_WAKE_LOCK`）在应用退到后台时沿 WGS-84 路线持续推进并投递位置。
- 可拖动悬浮控制窗与前台通知控制：应用内显示 Liquid Glass 气泡、切到后台自动切换为系统贴边图标悬浮窗，点按直接在后台控制模拟，不会跳回应用。
- 启动获取真实位置，运行中的会话保持模拟位置；可手动刷新真实定位。
- 选点自动查询地面海拔，路线中插值；可手动覆盖。查询失败会明确提示，保留手动值。
- 路线库（收藏、搜索、备注、复制、翻转）、GPX 文件导入／导出（含海拔）、本地运行记录与 CSV 导出。
- Prism UI 风格界面：基于最新 `prism_ui` 的 `PrismApp` / `PrismScaffold` / `NavigationDock` / `NavigationSidebar` / `ConnectedButtonGroup` / `ProportionBar` / `LineChart` / `EmptyIllustration` / `showFormSheet` / `ContextMenuRegion` / `GlyphBadge` / `GlyphTone` 色板与 GLSL 液态玻璃，支持浅色／深色／跟随系统、纯黑 OLED、4 套色彩风格（鲜明／浸染／柔和／纯净）、8 款主题主色与玻璃渲染精度切换。

步频模拟通过 Health Connect、ContentProvider 与广播向其他应用公开（见 `docs/STEP_BRIDGE.md`）；应用内传感器波形预览不写入硬件 SensorManager（Android 不允许普通应用直接改写硬件传感器）。NFC 卡片说明见 `docs/NFC.md`。

## 开始使用

1. 允许精确定位并开启系统定位服务。首次打开会获取真实位置，室内无定位时可到开阔处重试。
2. 系统开发者选项 → 选择模拟位置信息应用 → 选择“位置模拟”。
3. 在“路线”中选点并保存。单点是定点位置，多点路线至少 30 米。地图连线就是模拟行进路径，不会自动生成道路导航路线。
4. 选择位置／路线后首次点击“模拟起点”在起点生效，确认无误后再次点击“开始路线”开始移动。可在应用、通知栏、悬浮窗直接暂停或停止。
5. 首页“悬浮控制窗”授权后即可启用；点击面板“×”可关闭悬浮窗。关闭面板不会停止正在运行的模拟，点按悬浮窗不会跳回应用。悬浮窗主按钮与首页一致：首次点按在起点模拟位置（定点），再次点按开始模拟路线，路线运行中暂停／继续。

第三方应用可能使用自己的网络定位、缓存或拒绝 Android 模拟位置；系统成功回读不代表所有第三方应用都会采用。诊断页展示实际通道、系统坐标、海拔和投递状态。本应用保留标准 Mock 标记，不提供绕过机制。

## 地图与海拔

地图由高德 Android SDK 提供。本应用**不内置**任何高德 Key：初次使用需同意地图隐私说明，并在“高德地图设置”中自行填写绑定当前包名与签名 SHA1 的 32 位高德 Android SDK Key（仅保存在本机）。

海拔来自 [Open-Meteo Elevation API](https://open-meteo.com/en/docs/elevation-api) / Copernicus DEM GLO-90，约 90 米分辨率，是地面估算，不能推断楼层高度。首次查询需单独同意发送点位坐标，可在设置撤回。服务可用性及使用范围以供应商条款为准，无需自建服务器。

## 构建与发布

主线源码位于 `flutter_app/`，Dart 负责界面和轨迹，Kotlin 负责高德视图、LocationManager、前台保活服务与悬浮控制。`android/` 保留早期原生实现作参考。

GitHub Actions 在 `main`、PR、`v*` 标签和手动触发时运行：

1. Flutter 静态检查和全部测试。
2. ARM64 调试包；可信分支／标签构建 ARMv7 + ARM64 通用正式包，并额外产出独立 arm64-v8a 分架构正式包（`position-simulator-flutter-release-arm64-v8a.apk`）。
3. 校验 APK 版本与源码版本、真实地图渲染库、禁止内置地图 Key、签名及 16 KB ZIP 对齐。
4. 上传 APK 和 SHA256；`v*` 标签自动发布 Release。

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
```

本地调试无需配置文件：安装后在应用内「高德地图设置」复制包名（`com.positionsimulator`）与 SHA1，填写自己申请的 32 位高德 Android SDK Key 即可启用地图。高德 SDK 的渲染库仅含 ARM，x86 模拟器需支持 ARM 转译并安装 ARM64 APK。正式安装包由 GitHub Actions 签名和发布。
