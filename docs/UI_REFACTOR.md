# 位置模拟 5.2.2 · 原生 Cupertino 与液态玻璃 UI 重构

## 目标

- 整款软件（不只是首页）统一为 Flutter 原生 Cupertino 外观与交互。
- 底部导航栏改为真正的液态玻璃：不是半透明白底 + 高斯模糊，而是对页面内容做着色器级别的折射、色散、放大与高光。
- 重新设计首页布局与动效，减少拥挤、突兀的自绘动画与多层重建。

## 技术选择

1. **原生 Cupertino 优先**：页面使用 `CupertinoPageScaffold`、`CupertinoSliverNavigationBar`、`CupertinoListSection.insetGrouped`、`CupertinoListTile`、`CupertinoSwitch`、`CupertinoSlider`、`CupertinoSlidingSegmentedControl`、`CupertinoSearchTextField`、`CupertinoButton`、`CupertinoAlertDialog`、`CupertinoActionSheet`、`CupertinoTextField`。页面转场统一为 `CupertinoPageRoute`。
2. **真正的液态玻璃底栏**：使用 `fluid_glass` 的 `LiquidBottomTabs`；页面内容包装在 `BackdropLayer` 中，标签栏通过 `LayerBackdrop` 实时采样页面像素，选中胶囊对下方内容做折射与放大，支持拖动切换与按压膨胀。Android 默认 Impeller 支持运行时着色器；不支持时 `fluid_glass` 自动回退为高斯模糊 + 色调，不会崩溃。
3. **评估 prism_ui**：`chen08209/prism_ui` 是一款完整的 iOS 风格 Flutter 组件库（自绘组件，不基于 Cupertino/Material），但其主题、组件和导航体系需要整站替换，与“能用 Flutter 原生就用原生”的目标冲突；因此未引入，而是保留原生 Cupertino + 着色器玻璃的组合。

## 首页布局

- 原生大标题导航栏（滚动折叠），地图卡片与状态卡优先展示。
- 状态卡：状态点、坐标、海拔、进度、距离／步数／时间、二段式主操作。
- 权限、速度、步频、路线模式、输出质量使用原生分组列表。
- 定点摇杆仅在定点模式出现；切换路线模式时以原生分段控件和开关呈现。
- 动效改为原生按钮按压、分段控件滑片、进度条隐式动画与克制的状态脉冲；移除全页高频闪烁动画。

## 兼容与验证

- 保持 AppState / CampusRunEngine 接口与二段式启动、自然变速、后台定位、悬浮窗行为不变。
- `flutter analyze` 0 issue；全部 59 项测试通过（含 360×640 小屏、1.3 倍字体、液态玻璃标签栏与高德 Key 自填测试）。
- 版本：`5.2.2+50202`。
