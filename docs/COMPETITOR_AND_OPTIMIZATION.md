# 竞品调研与核心逻辑／体验优化方案

> 面向 `position-simulator-android`（Flutter 5.1.2 主线）的系统性竞品调研、核心引擎与状态层优化说明，以及面向 Apple iOS 26 Liquid Glass 风格重构的交互建议。

## 一、竞品与参考体系调研

调研覆盖 Android/iOS 主流定位模拟竞品与 Apple 最新系统交互规范：

| 产品／规范 | 定位 | 核心亮点（可借鉴项） |
|---|---|---|
| **Fake Location（Lerist）** | 国内标杆 Android 虚拟定位 | 步行／跑步／骑行／驾车多档速度预设、摇杆控制、收藏与历史快速切换、步频联动 |
| **GPS JoyStick（The App Ninjas）** | 国际免 Root 标杆 | 360° 悬浮摇杆与自定义透明度、循环／**往返折返（Reverse）**路线、路线收藏分组、GPX 导入导出、跳跃距离与冷却参考 |
| **iAnyGo / AnyTo / LocaChange** | 跨端商业定位工具 | 地图优先的浮层卡片布局、多点／两点／摇杆模式清晰切换、**智能冷却时间提示**、速度档位滑块、收藏夹与搜索 |
| **Lockito** | 开发者与测试路线工具 | 路线播放进度条与 ETA（预计剩余时间）、海拔／爬升统计、精确参数可控 |
| **Apple iOS 26 Liquid Glass & Apple Maps / Fitness** | 官方设计语言参考 | 内容（地图）全屏优先，浮层控制使用折射／高光／毛玻璃玻璃材质；水滴按压弹性回弹与悬浮胶囊导航；设置提供「减少透明效果」与触感反馈开关；暂停即冻结计时与统计 |

### 本项目 5.1.2 现状与竞品差距

1. **路线播放模式单一**：仅有「闭合循环」与「单程停止」，缺少长距离直道／往返跑刚需的**往返折返（Ping-Pong）**模式。
2. **缺少快捷预设与路线管理能力**：无速度档位预设（步行／慢跑／快跑／骑行／驾车），路线库不支持收藏置顶、搜索过滤、一键复制与一键反向。
3. **缺少进度、ETA 与跨区跳跃冷却参考**：运行中只有累计距离／时间，没有进度百分比、剩余距离／预计完成时间，切换跨城市定位时缺少参考冷却提示。
4. **定点模式不支持微移／摇杆步进**：选定点位后只能回到编辑页改坐标，缺少 360° 摇杆步进与米级微调接口。
5. **核心逻辑与边界健壮性隐患**：
   - 用户暂停期间 `elapsedMillis` 仍随挂钟增长，导致暂停 5 分钟后记录时长虚高。
   - `AppState._readAll()` 用单一 `try/catch` 包裹全部配置键，任意一条损坏数据会导致后续路线／记录／设置全部丢失。
   - `startSimulation()` 在 `mockPush` 异步期间若被 `stopSimulation()` 打断，未再次检查 `generation` 导致定时器泄漏；`dispose()` 后异步回调直接调用 `notifyListeners()` 可能抛出异常。
   - `pauseOrResume()` 恰逢 `_tickBusy == true` 时会丢失立即下发 `speed=0` 的推送。
   - `deleteRoute()` 删除当前选中路线时未重置 `previewSelectedRoute`，导致地图无法切回真实位置。
   - `AmapView.build()` 在每次重绘时无条件调用 `_update()`，产生冗余 MethodChannel 通信；`showAmapSettings` 在弹窗关闭动画同帧 `dispose` 控制器。
   - `GpxFiles.parse()` 同时存在 `<wpt>` 与 `<trkpt>` 时混拼成一条折线，造成轨迹来回跳变。
   - `CampusRunEngine.updateCadenceForTick()` 误用步长而非速度分段，且 `addPoint()` 遗漏海拔校验与点数上限；`MotionSimulator` 自动档未按速度自适应，且 `SensorsPage` 修改未持久化。

---

## 二、本次核心层与状态层落地优化

所有改动严格保持现有公开 API 与持久化格式向后兼容（零破坏性变更），并严格遵守 5.1.2 路线精度原则（**不引入随机横向偏移**，系统坐标与地图游标严格一致）。

### 1. 数据模型与地理计算（`core/models.dart`、`core/geo.dart`、`core/route_geometry.dart`、`core/gpx.dart`）
- 新增 **`RouteMode`**（`closedLoop` / `oneWay` / `pingPong`）、**`SpeedPreset`**（步行 1.4 / 慢跑 2.5 / 快跑 4.2 / 骑行 6.5 / 驾车 15.0 m/s）、**`RunSummary`**（历史记录汇总）。
- `SavedRoute` 扩展 `favorite`（收藏）、`note`（备注）、`isFixedPoint`、`copyWith`，JSON 完全向后兼容；`EngineConfig` 扩展 `roundTrip`；`RunRecord.fromJson` 增加非负与有限值保护。
- `Geo` 新增：
  - `offset()` 纬度安全限幅（−85°～85°）与跨越 ±180° 经度归一化。
  - `parseCoordinatePair()` 支持小数逗号／中文逗号／空格、全角负号以及度分秒（DMS，如 `31°13'49.5"N 121°28'25.3"E`）解析。
  - `recommendedCooldownSeconds()` / `formatCooldown()` 提供跨区跳跃冷却参考。
  - `CoordinateDraft.read()` 兼容 Unicode 负号 `−` 与全角 `－`。
- `RouteGeometry`：
  - 修复连续重复点（零长度段）导致 `headingAt()` 返回 0° 的问题；为 `coordinateAt` / `headingAt` / `curvatureAt` 增加 `NaN`／`Infinity` 保护。
  - 新增 `RouteGeometry.simplify()`（Douglas-Peucker 抽稀）与 `RouteGeometry.elevationStats()`（累计爬升／下降）。
- `GpxFiles.parse()`：优先读取 `<trkpt>` → `<rtept>` → `<wpt>` 避免混合跳点；忽略空白 `<name>` 并校验非空 `<ele>` 格式。

### 2. 模拟引擎与运动预览（`core/engine.dart`、`core/motion_sim.dart`）
- **往返折返模式**：支持 `roundTrip` / `routeMode`，到终点平滑折返（`reversing = true`），`systemCourse()` / `currentCourse()` 自动反向计算航向，双向支持打卡点停顿与趟数上限。
- **精准暂停计时**：追踪 `_userPausedMillis`，用户暂停期间 `elapsedMillis` 冻结，恢复后无追赶跳变。
- **360° 摇杆与定点微移**：新增 `nudgeFixedBy(north, east)`、`stepJoystick(bearingDegrees, intensity, dtSeconds)`、`releaseJoystick()`，支持定点自由漫游并在松杆时即时归零速度。
- **进度与 ETA**：新增 `progress`（0.0–1.0）、`remainingDistance`、`estimatedRemainingSeconds`。
- **步频与边界加固**：按速度分段计算合理步长上下限；`addPoint()` 统一使用 `validateCoordinate()` 与 2000 点上限；`buildDefaultRouteAround()` 校验半径范围；`MotionSimulator` 自动档随实际速度动态调节振幅。

### 3. 状态管理与平台桥（`state/app_state.dart`、`platform/amap.dart`、`platform/elevation.dart`、`platform/native_bridge.dart`）
- **并发与生命周期加固**：
  - 引入 `starting` / `busy` 状态与安全 `_notify()`（防止 `dispose()` 后通知崩溃）；`_startCore()` 每次 `await`（含首次 `mockPush`）后均校验 `generation` 与 `_disposed`，杜绝取消后残留定时器。
  - 引入 `_pendingImmediatePush`，确保暂停／恢复或摇杆操作遇到 `_tickBusy` 时不会丢失即时推送。
  - `NativeBridge.tryCall()` 安全包装非关键状态同步调用，避免测试或非 Android 环境抛出未捕获异步异常。
- **持久化隔离与自动保存**：`_readAll()` 按键独立隔离并逐条容错；自动清理悬空 `selectedId`；`touch()` 与 `saveSettings()` 自动持久化传感器预览设置；新增 `reduceTransparency`（减少透明效果）与 `hapticFeedback`（触感反馈）持久化偏好。
- **路线库与记录增强**：
  - `saveRoute()` 统一校验海拔与当前路线模式（闭环／单程）长度 ≥30 米，更新已有路线时保留收藏与备注。
  - `deleteRoute()` 删除当前路线时同步重置 `previewSelectedRoute` 与跳跃距离。
  - 新增 `toggleFavoriteRoute()`、`sortedRoutes`、`filterRoutes()`、`duplicateRoute()`、`reverseRoute()`、`applySpeedPreset()`、`setRouteMode()`、`applyJoystickStep()`、`releaseJoystick()`、`nudgePosition()`、`deleteRecord()`、`runSummary`、`exportRecordsCsv()`（含 CSV 公式注入中和）以及 `fmtSpeedKmh()` / `fmtEta()`。
- **高德视图与高程服务**：
  - 移除 `AmapView.build()` 中冗余 `_update()`，改为监听 `settings.satellite` 变更按需更新；修复 `controller` 切换绑定与 `showAmapSettings` 弹窗 `TextEditingController` 过早释放问题。
  - `ElevationService` 升级为 O(1) LRU 缓存（上限 2500），新增并发同点请求去重与超时／断网中文提示。

---

## 三、供 UI 层（Apple iOS 26 Liquid Glass）直接调用的新能力清单

UI 层可直接复用以下已落地并经测试验证的状态／方法，无需自行维护状态或本地存储：

- **无障碍与触感**：`state.reduceTransparency` / `state.setReduceTransparency(v)`、`state.hapticFeedback` / `state.setHapticFeedback(v)`
- **速度预设胶囊**：`SpeedPreset.all`、`state.activeSpeedPreset`、`state.applySpeedPreset(preset)`、`AppState.fmtSpeedKmh(speed)`
- **三段路线模式切换**：`RouteMode.values`、`state.engine.routeMode`、`state.setRouteMode(mode)`
- **运行进度与 ETA**：`state.engine.progress`、`state.engine.remainingDistance`、`AppState.fmtEta(state.engine.estimatedRemainingSeconds)`、`state.starting`
- **跳跃冷却参考徽章**：`state.lastJumpDistanceMeters`、`state.recommendedCooldownSeconds`、`Geo.formatCooldown(sec)`
- **路线收藏／筛选／快捷操作**：`state.sortedRoutes`、`state.filterRoutes(q, favoritesOnly: ..., fixedOnly: ...)`、`state.toggleFavoriteRoute(id)`、`state.duplicateRoute(id)`、`state.reverseRoute(id)`
- **定点 360° 虚拟摇杆**：`state.applyJoystickStep(bearing, intensity)`、`state.releaseJoystick()`、`state.nudgePosition(north, east)`
- **历史统计汇总与单条删除／安全导出**：`state.runSummary`、`state.deleteRecord(id)`、`state.exportRecordsCsv()`
