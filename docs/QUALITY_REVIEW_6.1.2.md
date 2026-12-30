# WaySpace 6.1.2 补充修复记录

基线：`v6.1.1`（`702d8e8`）。6.1.2 是发现并修复以下真实边界问题后的补丁版本，包名、签名体系、存储键与 6.1.0/6.1.1 用户数据保持兼容。

## 修复的问题

| 级别 | 问题与根因 | 修复 |
| --- | --- | --- |
| 高 | NFC 读取错误事件（`nfcError`）只递增序号并写入错误文案，没有清空上一次成功读取的 `nfcLastRead`。NfcPage 在任一 `nfcReadSeq` 变化后若发现 `nfcLastRead != null` 就会弹出保存框，因此先成功读过一张卡、之后再贴卡失败/标签离开时，会把**上一次的旧标签内容**当作本次结果重新弹出保存框，同时真实错误只被吞掉；旧内容甚至可能被再次保存为新卡片 | `AppState` 收到 `nfcError` 时清空 `nfcLastRead`；页面按错误分支只显示错误横幅。新增回归测试：成功读取并取消保存 → 再次进入读取态 → 触发 `nfcError` → 断言不弹保存框、显示错误文案、不新增卡片 |
| 中 | `AmapView` 的 PlatformView 通道回调在页面销毁后才到达 `PlatformException`/错误时，仍会调用 `settings.reportMapStatus(error)` 污染全局地图状态 | `_reportError` 在 `!mounted` 时直接返回，不再上报迟到的错误 |
| 低 | `GpxFiles.parse` 直接调用 `XmlDocument.parse`，损坏/非 XML 文件抛出 `XmlParserException`，界面显示 `导入失败：XmlParserException: ...` 原始英文栈式信息 | 解析异常统一转为 `FormatException('GPX 文件格式错误，请确认选择了正确的 GPX 文件')`，由导入流程显示可读中文，并补充单元测试 |

## 文件

- `flutter_app/lib/src/state/app_state.dart`（`nfcError` 事件处理；版本默认值 `6.1.2`）
- `flutter_app/lib/src/platform/amap.dart`（`_reportError` 挂载检查）
- `flutter_app/lib/src/core/gpx.dart`（XML 解析错误中文化）
- `flutter_app/test/review_fixes_test.dart`（新增 2 个回归测试，共 124 个 Flutter 测试）
- `flutter_app/test/ui_smoke_test.dart`、`flutter_app/pubspec.yaml`、`README.md`（版本 6.1.2+60102）

## 验证

- 本地：`flutter analyze --no-pub` 无问题；`flutter test --no-pub` 全部通过（共 124 个测试，其中 `review_fixes_test.dart` 33 个）。
- Kotlin 原生无改动；GitHub Actions 仍会重新编译 Kotlin、运行 21 个原生单元测试、构建签名 APK 并执行脚本校验。
- GitHub Actions 验证运行 [52863969614](https://github.com/hiocobueno653-pixel/position-simulator-android/actions/runs/52863969614)（`workflow_dispatch`，分支 `fix/quality-review-6.1.2`）：**全部步骤通过**——Flutter analyze + 124 个测试、Kotlin 编译 + 21 个原生单元测试、debug/release/arm64-v8a 签名构建、APK 脚本校验 `version 6.1.2 / code 60102`、通用包 ABI `arm64-v8a, armeabi-v7a, x86_64`、地图渲染库 `arm64-v8a, armeabi-v7a`、`map_key_configured: false`、`apksigner` v2 签名通过、`zipalign -c -P 16 4` 通过。
- 正式发布：合并到 `main` 并推送标签 `v6.1.2`，由 `.github/workflows/flutter.yml` 创建 GitHub Release `WaySpace v6.1.2`（通用 release APK、arm64-v8a release APK、debug APK、`SHA256SUMS.txt`）。发布产物未下载到本地。
- 真机 NFC/高德/Health Connect/悬浮窗与真机性能仍未验证（与 6.1.1 记录相同）。
