# 位置模拟 · Flutter 重写版 5.0

[![Flutter APK](https://github.com/hiocobueno653-pixel/position-simulator-android/actions/workflows/flutter.yml/badge.svg)](https://github.com/hiocobueno653-pixel/position-simulator-android/actions/workflows/flutter.yml)

原生 Kotlin 4.2 的**全功能 Flutter 重写**。Dart 负责 UI、轨迹引擎、几何计算、NDEF/Type4
协议逻辑；Kotlin 只保留 Android 平台必需桥（TestProvider 定位、前台服务、NFC Reader/HCE）。

**最新发布：[v5.0.2](https://github.com/hiocobueno653-pixel/position-simulator-android/releases/tag/v5.0.2)**
（`position-simulator-flutter-release.apk`，versionName 5.0.1 / versionCode 50001，
SHA-256 `e9d827373ece0bd138249b954c5d1c3ad39a2058ce795f77b653e9cc71e1021d`）。
（v5.0.0 / v5.0.1 是已废弃的 pre-release，勿用。）

## 5.0 修复：模拟定位 / NFC 模拟为什么之前没生效

- **模拟定位**：4.2 只装了 gps/network/fused 三个固定 provider，未 `setTestProviderStatus(AVAILABLE)`，
  也没有系统回读；部分厂商系统会吞掉第一个点或 provider 名不同。
  5.0 枚举 `allProviders` 同类通道 → addTestProvider → setEnabled → setStatus(AVAILABLE)
  → 每 tick 回读 `getLastKnownLocation`，并在首页/「模拟定位诊断」显示 `lastReadback`、
  `lastDelivered`、通道列表、`lastError`。
- **NFC 手机模拟**：4.2 的 HCE `aid-group` 是 `category="other"`（系统 NFC 的「默认付款应用」
  看不到）；且模拟页未保持屏幕常亮，息屏 onPause 即 `unsetPreferredService`。
  5.0 改 `category="payment"`，模拟页 `FLAG_KEEP_SCREEN_ON`，显示是否已设为默认 NFC 服务，
  保留标准 Type 4 NDEF 协议（AID D2760000850101 / CC E103 / NDEF E104 / 分段 / NLEN / 状态字）。

详细：[Flutter 重写说明](docs/FLUTTER_REWRITE.md) · [5.0 修复记录](docs/FIX_5.0.md)

## 目录

- `flutter_app/` — **5.0 Flutter 源码（主线）**：`lib/src/core/` 纯 Dart 引擎 + `lib/src/ui/` 全套页面 +
  `android/.../MainActivity.kt` 平台桥。
- `android/` — 4.3 修复版 Kotlin 原实现（参考 / 回退，仍可构建）。
- `docs/` — 逆向报告、功能矩阵、NFC 协议、验证记录、截图。
- `analysis/` — 早期 iOS 插件逆向的材料（`听海校园跑`）。

## 功能

- **模拟定位**（5.0 重写）：GPS 速度 0.5–20 m/s、步频 40–300、圈数、海拔、精度 1–100m、
  位置微扰 0–10m；闭合循环/单程到终点/定点；暂停继续；打卡点停顿；速度/步频自适应。
- **路线**：路线库（保存/重命名/删除）、坐标新建（WGS-84/GCJ-02/BD-09）、GPX 文本导入、
  默认 36 点环、地图画布点选（点按加点 / 长按改删 / 撤销重做）。
- **记录**：最近 200 条（距离/步数/圈数/时长/原因），CSV 复制。
- **NFC**：读取（普通 NDEF 与另一台手机 HCE）、写入（确认/容量/读回）、手机模拟
  （Type 4 NDEF 文字/网址 HCE，payment 类别 + 屏幕常亮）。
- **传感器 / 计步**：应用内预览（不跨应用）。
- **无卡密、无账号、无授权服务器**；第三方应用可识别 Mock 标记并拒绝，本应用不绕过。

## 构建（GitHub Actions 出 APK，不本地打包）

推送到 `main` / `v*` 标签 → `.github/workflows/flutter.yml`：

1. `flutter pub get` → `flutter analyze --no-fatal-infos` → `flutter test`
2. `flutter build apk --debug` / `flutter build apk --release`（签名从 GitHub Secrets 注入）
3. 上传 artifact：`position-simulator-flutter-release.apk`、`-debug.apk`、`SHA256SUMS.txt`
4. `v*` 标签：`release` job 用 `gh release create` 发布 GitHub Release

本地只做测试：`cd flutter_app && flutter test`（Flutter 3.47.6 / Dart 3.13.5 / JDK 17+ /
Android SDK platform 36）。

## 文档

- [Flutter 重写说明与功能对照](docs/FLUTTER_REWRITE.md)
- [5.0 修复记录](docs/FIX_5.0.md)
- [验证记录](docs/VERIFICATION.md) · [4.2 功能范围](docs/FEATURE_MATRIX.md) · [NFC 协议](docs/NFC.md)
- [听海校园跑 iOS 逆向报告](docs/REVERSE_ENGINEERING_REPORT.md)

## 历史

- 4.0/4.1：Kotlin 原版，定位 + NFC。
- 4.2：接入高德标准/卫星地图与精确坐标编辑（draft PR）。
- 4.3：Kotlin 版模拟定位 / NFC 修复（同步为 Flutter 5.0 的平台桥实现）。
- **5.0：Flutter 全量重写（当前主线）。**
