# 位置模拟 · Android

[![Android APK](https://github.com/hiocobueno653-pixel/position-simulator-android/actions/workflows/android.yml/badge.svg)](https://github.com/hiocobueno653-pixel/position-simulator-android/actions/workflows/android.yml)

原生 Kotlin 定位与 NFC 工具，支持 Android 8.0 及以上。浅色界面参考 Apple Liquid Glass，保留 Android 的权限、返回手势和文件选择流程。**无需卡密、账号或作者的授权服务器。**

[下载最新正式版 APK](https://github.com/hiocobueno653-pixel/position-simulator-android/releases/latest/download/position-simulator-release.apk) · [全部发行版本](https://github.com/hiocobueno653-pixel/position-simulator-android/releases) · [自动构建](https://github.com/hiocobueno653-pixel/position-simulator-android/actions)

<p>
  <img src="docs/screenshots/v4.1/01-home-satellite.png" width="280" alt="浅色首页和真实卫星地图">
  <img src="docs/screenshots/v4.1/02-nfc-reader.png" width="280" alt="NFC 标签读取页面">
</p>

## 功能

- **真实地图**：OpenStreetMap 标准地图与 Esri 卫星／航空影像；首页和路线编辑均可切换，支持平移、缩放、点位调整、地点搜索和 WGS-84 坐标输入。影像不是实时画面。
- **位置模拟**：定点、闭合循环、单程到终点停止；速度、圈数、海拔、报告精度、可选位置微扰；暂停继续、路线点停顿、通知与悬浮窗控制。
- **后台运行**：标准 Android location 前台服务，单调时钟计时，运行期间续期的唤醒锁，权限或系统定位被关闭时停止；正常结束会移除模拟提供器。
- **路线与记录**：路线库、编辑、重命名、删除、GPX 导入导出；最近 200 条记录、CSV 导出、每 5 秒会话检查点。批量载入路线一次重建几何缓存。
- **NFC 读取**：普通 NDEF 文字／网址标签，显示类型、UID 与内容；ISO-DEP 兼容读取另一台手机的 HCE 标签。读取网址不会自动跳转。
- **NFC 写入**：确认后才写入，检查只读与容量，已格式化标签写入后读回核验；支持可格式化的 NDEF 标签。不把标签永久锁定。
- **手机模拟标签**：只读 NFC Forum Type 4 NDEF 文字／网址；正确的 APDU 选择状态、分段读取、NLEN、状态字和会话快照。不支持 NFC／HCE 的设备会明确禁用相应功能。
- **界面与适配**：浅色分组、悬浮玻璃导航、系统字体与按压反馈、减少透明效果；大字体、键盘／系统栏避让、宽屏侧栏。

## 首次使用

1. 安装正式版，允许精确定位，开启系统定位。
2. 系统开发者选项 → **选择模拟位置信息应用 → 位置模拟**。开发者选项通常需在“关于手机”连续点按版本号开启。
3. 路线 → 新建路线，搜索地点或输入 `纬度,经度`。单点保存为定点位置；移动路线至少两个点且有效长度 30 米。也可导入 GPX。
4. 首页选择定点或移动模式，选择单程／闭合，配置速度与圈数后开始。闭合圈数 0 表示无限；单程到达最后一点后停止。
5. 可在应用、运行通知或可选悬浮窗暂停／继续／停止。设置里可允许通知、悬浮窗和后台运行。

NFC：顶部 NFC 按钮或设置 → NFC 工具，选择读取、写入或手机模拟。写入会覆盖所贴标签原有的 NDEF 内容，必须先在页面确认。模拟时保存内容并开启开关，保持屏幕点亮解锁。另一台手机如读取不到，可启用“读取另一台手机的模拟标签”。

## 使用边界与隐私

- 系统输出带有正常的 **Mock 标记**，第三方应用可以拒绝模拟位置。本项目不绕过第三方风控。应用内步数／传感器预览不会修改第三方传感器数据。
- NFC 仅支持标准 NDEF 读写和只读 HCE；不复制门禁、银行卡、身份证、加密内容或 UID。实际射频兼容性受手机、标签和系统策略影响。
- 地图与地名搜索需要联网，服务方会获知请求区域与搜索词；路线、标签内容和运行记录保存在本机，不上传到作者服务器。默认服务与授权说明见 [地图服务](docs/MAP_SERVICES.md)。
- 公共地图服务没有可用性保证；设置可更换兼容 HTTPS 服务。地名搜索以系统 Geocoder 为先，后备搜索手动提交并缓存，不自动补全、不批量请求。多用户部署需使用满足服务条款的供应商／代理。
- 厂商省电策略仍可能停止后台应用；强行停止或关机不自动重启模拟。停止后系统获取真实定位可能需要等待。运行中撤销模拟位置授权时，Android 可能同时拒绝清理模拟通道；应用会停止输出，并在重新授权后自动清理。
- 本地 4.0 正式版与本仓库 CI 正式版使用同一签名，可正常升级。旧调试版与正式版签名不同，需先导出路线再切换。CI 调试 APK 仅供测试，长期更新请使用正式版。

## 构建

需要 JDK 17+（建议 21）、Android SDK platform 36。Android Studio 打开 `android/`。

```powershell
.\build.ps1                 # 单元测试、lint、签名 release APK
.\build.ps1 -DebugBuild     # 调试 APK
```

```bash
cd android
bash gradlew testDebugUnitTest lintDebug assembleDebug
```

首次运行 Windows release 构建脚本会创建本地签名密钥；请备份 `android/keystore/position-release.jks` 和 `android/signing.properties`，不要提交它们。

## GitHub 自动生成 APK

- 推送到 `main`：测试、lint、调试包和正式签名包，保存于 Actions 的 `position-simulator-apks`。
- 推送 `v*` 标签：上述检查通过后，自动创建 GitHub Release，附带 APK 与 SHA-256 文件。
- Pull request：运行测试／lint／调试构建，不恢复正式签名密钥。
- Actions 页面可手动运行 `Android APK` 工作流。

Fork 后要构建正式版，在仓库 Actions Secrets 设置 `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`。它们通过受限步骤恢复，构建结束清理，不会作为制品上传。依赖的 Actions 固定到完整提交 SHA，Gradle Wrapper 配有发行文件 SHA-256。

## 验证与参考

[验证记录](docs/VERIFICATION.md) · [功能范围](docs/FEATURE_MATRIX.md) · [NFC 协议与真机验收](docs/NFC.md) · [开源参考及许可](NOTICE.md)

仓库只发布 Android 软件源码、文档和选定测试截图；原始第三方安装包、逆向样本、个人日志、签名密钥及本机缓存均不在公开仓库中。
