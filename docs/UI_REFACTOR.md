# 位置模拟 5.5.0 · 基于最新 prism_ui 的整站 UI 重做

上游依赖：`https://github.com/chen08209/prism_ui` 提交 `56c7cde`（0.1.3 之后的主线重构），已同步到 `flutter_app/third_party/prism_ui`。为保证当前 Flutter 3.47.9 可编译，在 `prism_list.dart` 与 `route_motion_hold.dart` 中补充 `ScrollCacheExtent` 的显式 `flutter/rendering.dart` 导入。

## 组件与交互升级

- **响应式主壳**：手机端使用 GLSL 液态玻璃 `NavigationDock`；宽度 ≥ 600dp 自动切换为可折叠 `NavigationSidebar`。`PrismApp` 支持纯黑深色、标准／超精细玻璃。
- **首页**：实时状态 Hero 卡 + `PrismMetricTray` + `LiquidGlassGroup` 地图预览；快捷悬浮窗开关；`showFormSheet` 使用说明；360° 定点摇杆改用 `ConnectedButtonGroup`。
- **路线**：原生 `SearchField`、`SegmentedControl`、`ContextMenuRegion` 长按菜单、`EmptyIllustration` 空状态、`DecorationListItem` 列表与下拉菜单。
- **记录**：汇总 `ProportionBar` 活动占比、`LineChart.monotone` 里程趋势、长按上下文菜单与分组记录。
- **设置**：iOS 27 分组入口；外观工作室支持 8 款主题主色、4 套 HCT 风格、纯黑深色、减少透明效果与玻璃精度；运动参数使用 `ConnectedButtonGroup` 速度预设和原生带标签滑块；权限页加入 `ProportionBar` 就绪度。
- **传感器**：实时合成加速度波形改用原生 `LineChart`，保留 Health Connect / ContentProvider / LSPosed 说明。
- **NFC**：原生分段控件、状态胶囊、`EmptyIllustration` 空状态、`showFormSheet` 卡片详情与跳转执行顺序；新增普通标签写入区域。
- **地图编辑器**：`LiquidGlassGroup` 悬浮搜索与底部面板，新增重做按钮，海拔查询使用原生 `ActivityIndicator`；首页顶栏使用 `LoadingBar`。
- **对话框**：坐标输入、地图隐私说明等改为 `showFormSheet`；数值、文本、确认弹窗继续使用 `prism_ui` Liquid Glass `AlertDialog`。

## 兼容性

- 保留 `AppState` / `CampusRunEngine` / Android 原生桥全部既有功能接口。
- `flutter analyze` 0 issue；全部 Dart 测试通过；Android Debug ARM64 APK 构建通过。
- 版本：`5.5.0+50500`。
