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

## 交互与动效细节（5.5.0 后续打磨）

- **切页过渡**：主壳四个一级页切换时新页面淡入并轻微上浮（240ms），尊重系统「移除动画」设置；保留 `IndexedStack` 页面状态。
- **悬浮控制窗**：出现／消失改为缩放 + 淡入过渡（`AnimatedSwitcher`）。
- **首页刷新**：未运行时第二按钮改为「刷新定位」，真正重新获取真实位置（与地图卡片一致），定位中禁用并显示「定位中…」，失败时用横幅提示原因。
- **定点摇杆**：外圈边框颜色与宽度平滑过渡，松手后摇杆用 `easeOutBack` 回弹；拖动开始触发轻震动；方向步进按钮 650ms 后自动取消高亮。
- **NFC 页面**：等待贴卡时状态旁显示呼吸指示点；保存卡片触发震动反馈；删除卡片前弹出危险操作确认框（与路线、记录一致）；跳转进行中忽略重复点按。
- **模拟定位主按钮**：启动中禁用次要按钮；无路线直接启动时，真实定位失败的原因（权限／定位关闭）原样显示；悬浮窗主按钮与首页按钮文案一致（模拟起点／开始模拟／开始路线／暂停／继续）。
- **悬浮窗开关与按钮**：顶栏「悬浮控制窗」图标随开关即时高亮；开启／关闭有横幅反馈，未授权时提示先允许悬浮窗权限；开关状态写入改为同步落盘，不再出现 `stopService` 异步销毁期间状态仍显示“已开启”；应用内悬浮球操作失败时弹出横幅，后台原生悬浮球操作失败时用系统 Toast 说明原因。
- **悬浮窗停止按钮竞态修复**：原生悬浮球与通知栏的「停止」不再先于 Dart 直接停掉模拟引擎（此前下一帧推送会把记录原因误写成“模拟定位中断”），改为广播通知 Dart 有序收尾，1.5 秒无响应再兜底强停；悬浮窗主按钮在启动中忽略重复触发。
- **悬浮窗主按钮二段式启动**：原生悬浮球主按钮始终发送 START 交给 Dart 按状态决策，与首页主按钮一致——首次点按「模拟位置」（起点定点，不移动），再次点按「模拟路线」（开始沿路线移动），路线运行中暂停／继续；后台二段切换与停止时用 Toast 提示当前阶段（“已在起点模拟位置，再次点击开始模拟路线”／“已开始模拟路线”／“模拟已停止”）。

## 兼容性

- 保留 `AppState` / `CampusRunEngine` / Android 原生桥全部既有功能接口。
- `flutter analyze` 0 issue；全部 Dart 测试通过；Android Debug ARM64 APK 构建通过。
- 版本：`5.5.0+50500`。
