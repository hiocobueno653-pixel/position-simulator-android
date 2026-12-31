# WaySpace 架构与分层依赖

本文记录 `flutter_app/`（Dart/Flutter 主线）的模块依赖梳理结果、分层规则与本次解耦重构的落点。
分层规则由 [`test/architecture_test.dart`](../flutter_app/test/architecture_test.dart) 自动守卫。

## 1. 重构前的依赖问题

主线代码原本已有 `core / platform / state / ui` 四个目录，但边界存在三处穿透：

| # | 问题 | 具体表现 | 影响 |
|---|------|----------|------|
| 1 | 平台层反向依赖 UI 层 | `platform/amap.dart` 同时放了 `AmapSettings`（状态）和 `AmapView` / `requestMapConsent` / `showAmapSettings`（Widget / 弹窗），并 `import '../ui/amap_settings_page.dart'`、`ui/prism_kit.dart`、`ui/prism_glyphs.dart`；而 `ui/amap_settings_page.dart` 又 `import '../platform/amap.dart'` | 平台层无法脱离 Flutter UI 复用/单测，并与设置页形成循环依赖 |
| 2 | 通用 UI 组件库耦合业务状态 | `ui/prism_kit.dart` 依赖 `state/app_state.dart`：`AppStateListener` 与 `triggerPrismHaptic(AppState state)` 直接写在组件库里 | 22 个 UI 文件只要 `import prism_kit.dart` 就隐式拉入 AppState / 原生桥；设计系统无法独立复用 |
| 3 | 全局状态是“上帝对象” | `state/app_state.dart` 2158 行，一个 `ChangeNotifier` 同时承担：模拟编排、原生桥同步、路线库、运行记录、NFC/HCE、Health Connect 写入队列、外观偏好、文本格式化、错误文案 | 任一关注点修改都要改动同一文件；纯数据逻辑无法脱离 `AppState` 单测 |

`core/` 层本身是干净的：`models / geo / route_geometry / engine / motion_sim / gpx / nfc_card` 只依赖 `dart:*` 与 `xml` 包，无 Flutter、无平台依赖、无 IO。

重构前的层间依赖（`→` 表示 import）：

```
ui/* ──────────────→ state/app_state.dart ──→ platform/{amap,elevation,native_bridge} ──→ core/*
 │                        ↑
 ├─→ platform/amap.dart ──┘   （platform 反向依赖 ui，与 ui/amap_settings_page 循环）
 └─→ ui/prism_kit.dart ──→ state/app_state.dart   （通用组件库耦合全局状态）
```

## 2. 分层规则（重构后）

依赖只能自上而下，禁止反向或跨层回指：

```
┌─────────────────────────────────────────────────────────────┐
│ ui/        表现层：页面、弹窗、地图视图、通用组件               │
│   ├─ ui/amap_view.dart        AmapView / AmapController      │
│   ├─ ui/amap_consent.dart     requestMapConsent 弹窗          │
│   ├─ ui/amap_settings_page.dart AmapSettingsPage + showAmapSettings │
│   ├─ ui/app_state_listener.dart AppStateListener（唯一感知 AppState 的监听适配件）│
│   └─ ui/prism_kit.dart 等设计系统基础件（不依赖 state / platform）│
└───────────────┬──────────────────────┬──────────────────────┘
                │                      │（允许读取模型 / 少量平台无状态调用）
                ▼                      ▼
┌──────────────────────────────┐  ┌──────────────────────────────┐
│ state/   应用状态与用例编排层   │  │ core/   纯 Dart 领域层         │
│   app_state.dart  (门面/编排)  │→ │  models / geo / route_geometry│
│   ui_preferences.dart         │  │  engine / motion_sim / gpx    │
│   route_store.dart            │  │  nfc_card / formatting         │
│   record_store.dart           │  └──────────────────────────────┘
│   nfc_card_store.dart         │              ▲
│   health_step_writer.dart     │              │
└───────────────┬──────────────┘              │
                ▼                             │
┌─────────────────────────────────────────────┴───────────────┐
│ platform/  平台适配层（原生桥、外部服务，不含 Widget）          │
│   native_bridge.dart   elevation.dart   amap.dart(仅 AmapSettings) │
└─────────────────────────────────────────────────────────────┘
```

硬性规则（`test/architecture_test.dart` 校验）：

- `core/` 只能依赖 `dart:*`、`package:xml` 与 `core/` 内部文件，**禁止** Flutter / 插件 / 上层。
- `platform/` 禁止依赖 `state/`、`ui/`，禁止引入 `prism_ui` 与 Flutter Widget 框架。
- `state/` 禁止依赖 `ui/`，禁止引入 `prism_ui` / Widget 框架。
- 设计系统基础件（`prism_kit.dart`、`prism_glyphs.dart`、`prism_l10n.dart`、`routes_search_bar.dart`）禁止依赖 `state/`、`platform/`、`shared_preferences`、`dart:io`。
- `lib/` 内模块导入图必须无环。
- 允许的方向：`ui → state`、`ui → core`、`ui → platform`（抽屉/文件选择/打开系统设置等无状态原生调用仍由页面直达 bridge）、`state → platform / core`、`platform → core`。

## 3. 本次解耦的具体改动

### 3.1 拆分 `platform/amap.dart`

| 原位置 | 新位置 | 内容 |
|--------|--------|------|
| `platform/amap.dart` | `platform/amap.dart` | 只保留 `AmapSettings`、`AmapSettingsException`、`AmapMapStatus`（配置状态 + 原生读写，无 Widget） |
| `platform/amap.dart` | `ui/amap_view.dart` | `AmapController`、`AmapView`（PlatformView 地图组件） |
| `platform/amap.dart` | `ui/amap_consent.dart` | `requestMapConsent` 隐私同意弹窗 |
| `platform/amap.dart` | `ui/amap_settings_page.dart` | 追加 `showAmapSettings` 导航入口（与页面同文件，避免相互 import 成环） |

调用方（`amap_editor_page`、`console_page`、`settings_page`、`setup_guide`、`amap_settings_page`）改为从 `ui/` 引入视图与弹窗；`AmapSettings` 等状态类型仍从 `platform/amap.dart` 引入，既有测试导入路径不变。

### 3.2 解除 `ui/prism_kit.dart` 对 `AppState` 的依赖

- `triggerPrismHaptic` 签名由 `(AppState state, ...)` 改为 `(bool enabled, ...)`，调用方传入 `state.hapticFeedback`（共 15 个 UI 文件、50 余处调用）。
- `AppStateListener` 从 `prism_kit.dart` 迁出到 `ui/app_state_listener.dart`；使用它的页面显式 import。
- `prism_kit.dart` 现在零 `state/`、零 `platform/` 依赖，只依赖 Flutter 基础库与 `prism_ui`。

### 3.3 拆分 `state/app_state.dart`（2158 行 → 约 1630 行）

`AppState` 保留为唯一对外可观察门面（`ChangeNotifier`，现有 getter/setter/方法全部保持兼容，UI 与 12 个既有测试文件无需改调用方式），内部组合 5 个职责单一的协作组件：

| 新文件 | 职责 | 与原 `AppState` 的衔接 |
|--------|------|------------------------|
| `state/ui_preferences.dart` | 外观/无障碍偏好（主题、色彩风格、玻璃档位、文字缩放、触感、更新渠道等）的字段、默认值、SharedPreferences 键与 setter | `AppState` 通过 getter/`setXxx()` 委托；`onChanged → _notify` |
| `state/route_store.dart` | 路线库持久化（路线列表 + 选中项）、排序、过滤、按 id 查询、id 生成、置顶写入、收藏切换 | `routes` / `selectedId` 改为委托字段；选中路线加载到引擎、抖动距离计算等编排仍留在 `AppState` |
| `state/record_store.dart` | 运行记录的加载/保存、追加裁剪（上限 200）、删除、清空、汇总、安全 CSV 导出 | `records` getter/setter 委托 `items`；`runSummary` / `exportRecordsCsv()` / `deleteRecord()` / `clearRecords()` 直接转发 |
| `state/nfc_card_store.dart` | 已保存 NFC 卡片列表、HCE 关联卡片 id、单调唯一 id 生成、增删改与持久化 | `nfcCards` / `nfcHceCardId` 委托；HCE 原生对账（`_applyHceResult` / `_reconcileHce`）与读卡/写卡流程仍留在 `AppState` |
| `state/health_step_writer.dart` | Health Connect 步数批量写入、10 秒/20 步节流、失败待补写队列、授权自动开启开关、测试写入 | 通过 `totalSteps / cadence / runStartDate` 只读回调读取引擎，不反向依赖引擎；`AppState` 委托全部 health 字段与方法 |
| `core/formatting.dart` | 距离/速度/时长/ETA/配速/区间夹取等纯函数格式化 | `AppState.durationText` 与静态 `fmt*` / `clampNum` 保留为转发，调用方不变 |

依赖方向：`state/*` 只依赖 `core/*`、`platform/*`（`NativeBridge`）与 `shared_preferences`；协作组件之间不互相依赖。

### 3.4 分层守卫测试与文档

- 新增 `flutter_app/test/architecture_test.dart`（6 个用例）：导入解析自检、core 纯度、platform 不依赖 state/ui、state 不依赖 ui、设计系统基础件不依赖 state/platform、全库导入图无环。
- 本文件 `docs/ARCHITECTURE.md`。

## 4. 验证

- `flutter analyze --no-fatal-infos`：0 issue。
- `flutter test`：既有 125 个用例全部通过 + 架构守卫 6 个用例通过 = 131。
- 导入图扫描：`lib/` 内循环依赖数量 0（重构前存在 `platform/amap.dart ↔ ui/amap_settings_page.dart` 环）。

## 5. 后续可演进方向（本次未做）

- UI 层仍有少量直接 `NativeBridge` / `SharedPreferences` 调用（打开 URL、文件选择、系统设置跳转、关于页检查更新渠道），当前规则允许这种向下的无状态调用；若希望 UI 只依赖 `state/`，可收敛为 `AppState` 或独立的 `PlatformActions` 服务。
- `AppState` 仍负责模拟生命周期编排（`startPointSimulation` / `startRouteAfterPointSimulation` / `_tick` / HCE 原生对账），约 1600 行。若继续增长，可在保持门面不变的前提下把模拟编排拆为 `SimulationController`，把 HCE 对账拆为 `HceController`。
- `android/` 目录是早期原生实现，仅作参考，不参与 Flutter 主线分层。
