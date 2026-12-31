# WaySpace 6.1.3 界面调整记录

基线：`v6.1.2`（`5fa4a87`）。

## 变更

- 高德地图隐私同意弹窗（`requestMapConsent`，开始页地图占位 / 高德地图设置 / 保存 Key 后共用）由底部抽屉（`showFormSheet` + `PrismScaffold` + 卡片）改为与「删除 NFC 卡片」等确认弹窗一致的 `prism_ui` `AlertDialog` 浮层样式：
  - 标题「使用高德地图」，正文沿用原有隐私说明文案（保留「地图服务与隐私说明」小标题、两段说明与「查看高德隐私政策」链接）；
  - 底部两个操作按钮「暂不使用」「同意并继续」，点击遮罩/返回等同「暂不使用」，写入失败仍以横幅提示且不改变授权状态。
  - 内容由 `AlertDialog` 内部滚动承载，适配横屏与大字体验证。
- 文件：`flutter_app/lib/src/platform/amap.dart`、`flutter_app/test/review_fixes_test.dart`（新增 1 个样式/横屏 1.3× 文本回归测试，共 125 个 Flutter 测试）。
- 版本升级至 `6.1.3+60103`，包名、签名体系、存储键与 6.1.x 用户数据保持兼容。

## 验证

- 本地：`flutter analyze --no-pub` 无问题；`flutter test --no-pub` 125 个测试全部通过。
- GitHub Actions 验证运行 [52879270427](https://github.com/hiocobueno653-pixel/position-simulator-android/actions/runs/52879270427)（`workflow_dispatch`，分支 `style/amap-consent-dialog`）：**全部步骤通过**——Flutter analyze + 125 个测试、Kotlin 编译 + 21 个原生单元测试、debug/release/arm64-v8a 签名构建与 APK 脚本校验。正式发布由 `v6.1.3` 标签工作流执行并创建 GitHub Release `WaySpace v6.1.3`（产物未下载到本地）。
- 真机 NFC/高德地图/Health Connect/悬浮窗与真机性能仍未验证（同前）。
