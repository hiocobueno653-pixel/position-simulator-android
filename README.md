# 位置模拟

[![Flutter APK](https://github.com/hiocobueno653-pixel/position-simulator-android/actions/workflows/flutter.yml/badge.svg)](https://github.com/hiocobueno653-pixel/position-simulator-android/actions/workflows/flutter.yml)

Android 8.0+ 位置模拟工具。浅色界面，高德真实地图，数据保存在本机，无卡密、账号或自建授权服务器。

**[下载最新 APK](https://github.com/hiocobueno653-pixel/position-simulator-android/releases/latest)** · [5.1.5 UI、模拟参数与图标更新](docs/RELEASE_5.1.5.md)

## 功能

- 高德标准／卫星地图、地点搜索、点按选点、拖动标记、坐标精确输入、撤销／重做。
- WGS-84、GCJ-02、BD-09 坐标输入。地图内部使用 GCJ-02，Android 系统输出使用 WGS-84。
- 定点模拟后可单独启动路线；跑步、步行、骑行预设；闭合循环的路线偏移可实时调节。
- 跑步路线每圈随机缓慢加减速，每圈平均速度保持设定值；配速和系统回读速度可实时查看。
- 启动获取真实位置，运行中的会话保持模拟位置；可手动刷新真实定位。
- 图标式悬浮控制在应用内显示，切到其他应用时转为系统悬浮窗；拖动后贴边收起，点击边缘图标可展开。控制不会拉起主界面。
- Android 应用包名为 `com.positionsimulator`。
- 选点自动查询地面海拔，路线中插值；可手动覆盖。查询失败会明确提示，保留手动值。
- 路线库、GPX 文件导入／导出（含海拔）、本地运行记录。

本应用向 Android 标准模拟位置通道写入速度字段，第三方应用是否采用由其实现决定。普通 Android 应用不能通过公开接口替换其他应用读取到的系统加速度计、陀螺仪等硬件传感器数据；传感器页面只供本应用预览。

## 开始使用

1. 允许精确定位并开启系统定位服务。首次打开会获取真实位置，室内无定位时可到开阔处重试。
2. 系统开发者选项 → 选择模拟位置信息应用 → 选择“位置模拟”。
3. 在“路线”中选点并保存。单点是定点位置，多点路线至少 30 米。地图连线就是模拟行进路径，不会自动生成道路导航路线。
4. 首页点“模拟起点”先固定输出起点，再点“开始路线”开始移动。跑步、步行、骑行预设可按需调整。
5. 开启悬浮控制后，应用内和切到其他应用时都能使用图标面板；拖到屏幕边缘可自动收起。

第三方应用可能使用自己的网络定位、缓存或拒绝 Android 模拟位置；系统成功回读不代表所有第三方应用都会采用。诊断页展示实际通道、系统坐标、海拔和投递状态。本应用保留标准 Mock 标记，不提供绕过机制。

## 地图与海拔

地图由高德 Android SDK 提供。初次使用需同意地图隐私说明，SDK Key 绑定应用包名与签名。正式包由 GitHub Secret `AMAP_ANDROID_KEY` 注入；本机调试包从未跟踪的 `flutter_app/android/amap.properties` 读取。

海拔来自 [Open-Meteo Elevation API](https://open-meteo.com/en/docs/elevation-api) / Copernicus DEM GLO-90，约 90 米分辨率，是地面估算，不能推断楼层高度。首次查询需单独同意发送点位坐标，可在设置撤回。服务可用性及使用范围以供应商条款为准，无需自建服务器。

## 构建与发布

主线源码位于 `flutter_app/`，Dart 负责界面和轨迹，Kotlin 负责高德视图、LocationManager、前台服务和悬浮窗。`android/` 保留早期原生实现作参考。

GitHub Actions 在 `main`、PR、`v*` 标签和手动触发时运行：

1. Flutter 静态检查和全部测试。
2. ARM64 调试包；可信分支／标签构建 ARMv7 + ARM64 正式包。
3. 校验 APK 版本与源码版本、真实地图渲染库和正式包 Key、签名及 16 KB ZIP 对齐。
4. 上传 APK 和 SHA256；`v*` 标签自动发布 Release。

需要以下仓库 Secrets：

- `AMAP_ANDROID_KEY`
- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

PR 不注入签名或地图密钥，不发布正式包。密钥、签名文件和第三方 APK 不应提交到仓库。

高德 Android SDK Key 必须随客户端分发，不能从 APK 中保密。构建只从 `AMAP_ANDROID_KEY` 或未跟踪的本机 `amap.properties` 注入；请在高德控制台限制应用包名和签名 SHA1、仅开放实际使用的服务，并在包名变更后更新限制或轮换 Key。

本地检查：

```powershell
cd flutter_app
flutter pub get
flutter analyze
flutter test
```

本地调试用忽略的 `flutter_app/android/amap.properties`（`androidKey=...`）；注册调试签名后可验证地图。高德 SDK 的渲染库仅含 ARM，x86 模拟器需支持 ARM 转译并安装 ARM64 APK。正式安装包由 GitHub Actions 签名和发布。
