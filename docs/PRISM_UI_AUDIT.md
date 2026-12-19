# prism_ui 一致性核查（5.4.0 发布前）

- 依赖：`flutter_app/pubspec.yaml` → `prism_ui: { path: third_party/prism_ui }`
- vendored 包：`flutter_app/third_party/prism_ui`，`pubspec.yaml`：`version: 0.1.3`，`repository: https://github.com/chen08209/prism_ui`
- 上游：https://github.com/chen08209/prism_ui 的 tag `v0.1.3`（commit `7831ade349ede896aedb8a5757dc9c3fe88081d5`）。逐文件对比 152 个同名文件，除下列 2 个文件外正文一致（换行 CRLF/LF 归一后）：
  - `lib/prism_list.dart`
  - `lib/route_motion_hold.dart`
  两文件仅比 tag 多一行 `import 'package:flutter/rendering.dart' show ScrollCacheExtent;`（Flutter 3.47.6 编译所需）。
  上游 v0.1.3 tag 中的测试、analysis_options 等 43 个非运行时文件未随包 vendored。
- 上游 `main` 在 tag 之后仍有提交（最新 `56c7cded`，2026-12-17）；本应用按发布版 v0.1.3 的 API 使用。
- 业务 `flutter_app/lib/**/*.dart` 的 package 导入：`prism_ui` 32 处、`flutter` 31 处、`shared_preferences` 2 处、`xml` 1 处；无 `package:flutter/material.dart`、无 `package:flutter/cupertino.dart`。
- 全站页面使用 `PrismApp`、`PrismScaffold`、`Surface`、`Card`、`ListRow`、`SegmentedControl`、`Slider`、`Switch`、`Chip`、`LiquidGlass`、`NavigationDock` 等 prism_ui 组件；自定义 `prism_kit.dart` 仅组合 prism_ui 组件与 `flutter/widgets.dart`。
