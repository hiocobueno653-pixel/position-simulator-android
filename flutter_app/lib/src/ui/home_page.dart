import 'package:flutter/material.dart';

import '../core/engine.dart';
import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import '../platform/amap.dart';
import 'theme.dart';

class HomePage extends StatelessWidget {
  final AppState state;
  const HomePage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final e = state.engine;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '位置模拟',
                    style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${state.appVersion} · 地图与位置工具',
                    style: const TextStyle(fontSize: 12, color: Palette.muted),
                  ),
                ],
              ),
            ),
            _statusBadge(e.running, e.userPaused),
            const SizedBox(width: 4),
            IconButton(
              icon: const Icon(Icons.help_outline_rounded),
              onPressed: () => _showHelp(context),
            ),
          ],
        ),
        const SizedBox(height: 12),
        GlassCard(
          padding: EdgeInsets.zero,
          radius: 26,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: SizedBox(
              height: 240,
              child: AmapView(
                settings: state.maps,
                points: state.showingTarget ? e.snapshotRoute() : const [],
                position: state.showingTarget && e.routeSize > 0
                    ? e.currentCoordinate()
                    : state.realMapCoordinate,
                center: state.showingTarget ? null : state.realMapCoordinate,
                closed: e.closedRoute,
              ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: e.running || state.locatingReal
                ? null
                : () => state.locateReal(requestPermission: true),
            icon: const Icon(Icons.my_location, size: 18),
            label: Text(state.locatingReal ? '正在获取真实位置…' : '定位到真实位置'),
          ),
        ),
        if (state.realLocationError != null && !state.showingTarget)
          Text(
            state.realLocationError!,
            style: const TextStyle(color: Palette.muted, fontSize: 12),
          ),
        const SizedBox(height: 12),
        GlassCard(
          radius: 26,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: e.running
                          ? const Color(0xFFE7F8EE)
                          : const Color(0xFFEAF3FF),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(
                      e.running
                          ? Icons.near_me_rounded
                          : Icons.location_on_rounded,
                      color: e.running ? Palette.ok : Palette.primary,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      state.statusLabel,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: e.running ? Palette.ok : Palette.ink,
                      ),
                    ),
                  ),
                  if (e.running)
                    _sessionPill(
                      e.userPaused ? '已暂停' : '定位中',
                      e.userPaused ? Palette.muted : Palette.ok,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                state.formattedCoordinate,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: .1,
                  color: Palette.ink,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                !state.showingTarget && state.realLocation != null
                    ? '真实定位精度 ${state.realAccuracy?.toStringAsFixed(0) ?? '—'} 米 · 海拔 ${state.realLocation!.altitude?.toStringAsFixed(1) ?? '—'} 米'
                    : '海拔 ${e.currentAltitude().toStringAsFixed(1)} 米 · ${e.terrainAltitude && e.currentCoordinate().altitude != null ? '自动地形' : '手动设定'}',
                style: const TextStyle(fontSize: 13, color: Palette.muted),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _metric(
                    Icons.route_rounded,
                    '距离',
                    state.engine.totalDistance.toStringAsFixed(0),
                    '米',
                  ),
                  _metric(
                    Icons.speed_rounded,
                    e.activityMode == 'cycle' ? '实时速度' : '实时配速',
                    _paceValue(e),
                    e.activityMode == 'cycle' ? 'km/h' : '',
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Row(
                children: [
                  _metric(
                    e.activityMode == 'cycle'
                        ? Icons.pedal_bike_rounded
                        : Icons.directions_walk_rounded,
                    e.activityMode == 'cycle' ? '踏圈' : '步数',
                    '${e.totalStepsIntValue()}',
                    e.activityMode == 'cycle' ? '圈' : '步',
                  ),
                  _metric(
                    Icons.timer_outlined,
                    '时间',
                    state.durationText(e.elapsedMillis ~/ 1000),
                    '',
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (!state.showingTarget && e.routeSize > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    '待模拟：${state.currentRouteName} · 在“路线”中选择或修改',
                    style: const TextStyle(fontSize: 12, color: Palette.muted),
                  ),
                ),
              if (e.running && e.fixedMode)
                row2(
                  PillButton(
                    label: '开始路线',
                    icon: Icons.route_rounded,
                    primary: true,
                    onTap: () async {
                      final ok = await state.startRouteAfterPointSimulation();
                      if (!ok && state.message != null && context.mounted) {
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(state.message!)));
                      }
                    },
                  ),
                  PillButton(
                    label: '停止模拟',
                    icon: Icons.stop_rounded,
                    danger: true,
                    onTap: state.stopSimulation,
                  ),
                )
              else if (e.running)
                row2(
                  PillButton(
                    label: '停止模拟',
                    icon: Icons.stop_rounded,
                    danger: true,
                    onTap: state.stopSimulation,
                  ),
                  PillButton(
                    label: e.userPaused ? '继续' : '暂停',
                    icon: e.userPaused ? Icons.play_arrow : Icons.pause,
                    onTap: state.pauseOrResume,
                  ),
                )
              else ...[
                _startSimulationButton(context),
                const Padding(
                  padding: EdgeInsets.only(top: 7),
                  child: Center(
                    child: Text(
                      '先固定模拟起点，再点「开始路线」沿路线移动',
                      style: TextStyle(fontSize: 11, color: Palette.muted),
                    ),
                  ),
                ),
                Center(
                  child: TextButton.icon(
                    onPressed: state.refreshStatus,
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('刷新系统状态'),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SectionTitle('权限与模拟位置'),
        GlassCard(
          child: Column(
            children: [
              _permissionRow(
                Icons.my_location_rounded,
                '精确定位权限',
                state.fineLocation ? '已允许' : '未允许 · 点按申请',
                state.fineLocation,
                () => NativeBridge.call('requestLocationPermission'),
              ),
              const Divider(height: 1),
              _permissionRow(
                Icons.phone_android_rounded,
                '模拟位置应用',
                state.mockAllowed ? '已选择位置模拟' : '去开发者选项选择「位置模拟」',
                state.mockAllowed,
                () => NativeBridge.call('openDeveloperSettings'),
              ),
              const Divider(height: 1),
              _permissionRow(
                Icons.layers_rounded,
                '悬浮控制窗',
                state.overlayVisible
                    ? '已显示 · 点按关闭'
                    : state.overlayAllowed
                    ? '已授权 · 点按显示悬浮窗'
                    : '点按授权并显示悬浮窗',
                state.overlayVisible,
                () => state.callNative('toggleOverlay'),
              ),
              const Divider(height: 1),
              _permissionRow(
                Icons.location_on_rounded,
                '系统定位服务',
                state.locationEnabled ? '已开启' : '未开启',
                state.locationEnabled,
                () => NativeBridge.call('openLocationSettings'),
              ),
            ],
          ),
        ),
        const SectionTitle('当前参数'),
        GlassCard(
          child: Column(
            children: [
              _activityPresetSelector(state),
              const SizedBox(height: 14),
              _slider(
                '速度',
                e.activityMode == 'cycle'
                    ? '${(e.speed * 3.6).toStringAsFixed(1)} 公里/时 · ${e.speed.toStringAsFixed(2)} 米/秒'
                    : '${e.speed.toStringAsFixed(2)} 米/秒 · ${AppState.fmtPace(e.speed)} /km',
                e.speed,
                0.5,
                20,
                (v) {
                  e.speed = v;
                  state.saveSettings();
                  state.touch();
                },
              ),
              _slider(
                e.activityMode == 'cycle' ? '踏频' : '步频',
                e.activityMode == 'cycle'
                    ? '${e.cadence.toStringAsFixed(0)} 转/分 · ${e.cadenceAdvice()}'
                    : '${e.cadence.toStringAsFixed(0)} 步/分 · ${e.cadenceAdvice()}',
                e.cadence,
                40,
                300,
                (v) {
                  e.cadence = v;
                  state.saveSettings();
                  state.touch();
                },
              ),
              _slider(
                '每圈随机偏移',
                '±${e.routeVariationMeters.toStringAsFixed(1)} 米 · 0 为关闭',
                e.routeVariationMeters,
                0,
                20,
                (v) {
                  e.routeVariationMeters = v;
                  state.saveSettings();
                  state.touch();
                },
              ),
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '仅闭合多圈路线生效；运行中会平滑调节。',
                    style: TextStyle(fontSize: 11, color: Palette.muted),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Text(
                    '循环次数',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () {
                      if (e.loopCount > 0) e.loopCount--;
                      state.saveSettings();
                      state.touch();
                    },
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  Text(
                    e.loopCount == 0 ? '无限循环' : '${e.loopCount} 次',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  IconButton(
                    onPressed: () {
                      e.loopCount++;
                      state.saveSettings();
                      state.touch();
                    },
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
              const Divider(),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('闭合路线'),
                subtitle: Text(
                  e.closedRoute ? '闭合循环（跑满圈数停止）' : '单程到终点停止',
                  style: const TextStyle(fontSize: 12, color: Palette.muted),
                ),
                value: e.closedRoute,
                onChanged: e.running
                    ? null
                    : (v) {
                        e.closedRoute = v;
                        state.saveSettings();
                        state.touch();
                      },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('定点模式'),
                subtitle: Text(
                  e.fixedMode ? '位置保持不动 · 速度/步数为 0' : '按路线模拟',
                  style: const TextStyle(fontSize: 12, color: Palette.muted),
                ),
                value: e.fixedMode,
                onChanged: e.running
                    ? null
                    : (v) {
                        e.fixedMode = v;
                        state.saveSettings();
                        state.touch();
                      },
              ),
              const ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('精确跟随路线'),
                subtitle: Text(
                  '位置与方向统一转换后输出；暂停时保持当前位置',
                  style: TextStyle(fontSize: 12, color: Palette.muted),
                ),
                trailing: Icon(Icons.route, color: Palette.primary),
              ),
            ],
          ),
        ),
        const SectionTitle('输出质量'),
        GlassCard(
          child: Column(
            children: [
              _numberRow(
                '海拔',
                '${e.currentAltitude().toStringAsFixed(1)} 米',
                '−500 ～ 10000',
                () => _editNumber(
                  context,
                  '海拔',
                  e.altitudeMeters,
                  -500,
                  10000,
                  (v) {
                    e.altitudeMeters = v;
                    e.terrainAltitude = false;
                  },
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('自动海拔'),
                subtitle: Text(
                  e.snapshotRoute().any((p) => p.altitude != null)
                      ? '按已获取的地形高程随路线平滑变化'
                      : '在地图选点后获取地面海拔；缺失时使用手动值',
                  style: const TextStyle(fontSize: 12, color: Palette.muted),
                ),
                value: e.terrainAltitude,
                onChanged: (v) {
                  e.terrainAltitude = v;
                  state.saveSettings();
                  state.touch();
                },
              ),
              _numberRow(
                '报告精度',
                '${e.accuracyMeters.toStringAsFixed(0)} 米',
                '1 ～ 100',
                () => _editNumber(
                  context,
                  '报告精度',
                  e.accuracyMeters,
                  1,
                  100,
                  (v) => e.accuracyMeters = v,
                ),
              ),
              const ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('路线位置偏移'),
                subtitle: Text(
                  '已关闭随机横向微扰，模拟位置与地图游标保持一致',
                  style: TextStyle(fontSize: 12, color: Palette.muted),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '实际系统位置：${state.lastReadback.isEmpty ? '—' : state.lastReadback} · 已投递 ${state.lastDelivered} 通道',
          style: const TextStyle(fontSize: 12, color: Palette.muted),
        ),
      ],
    );
  }

  Widget _statusBadge(bool running, bool paused) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: running
          ? const Color(0xFFE8F7EE)
          : Colors.white.withValues(alpha: .8),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: Colors.white),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: running
                ? (paused ? Palette.muted : Palette.ok)
                : Palette.muted,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          running ? (paused ? '已暂停' : '运行中') : '就绪',
          style: TextStyle(
            fontSize: 11,
            color: running && !paused ? Palette.ok : Palette.muted,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );

  Widget _sessionPill(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .09),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w700),
    ),
  );

  String _paceValue(CampusRunEngine engine) {
    if (engine.activityMode == 'cycle') {
      final speed = engine.running
          ? engine.currentEffectiveSpeed()
          : engine.speed;
      return (speed * 3.6).toStringAsFixed(1);
    }
    if (engine.running && (engine.fixedMode || engine.userPaused)) return '—';
    final speed = engine.running
        ? engine.currentEffectiveSpeed()
        : engine.speed;
    return AppState.fmtPace(speed);
  }

  Widget _activityPresetSelector(AppState state) {
    final engine = state.engine;
    const presets = [
      ('run', '跑步', Icons.directions_run_rounded),
      ('walk', '步行', Icons.directions_walk_rounded),
      ('cycle', '骑行', Icons.pedal_bike_rounded),
    ];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F4F9),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          for (final preset in presets)
            Expanded(
              child: Semantics(
                button: true,
                selected: engine.activityMode == preset.$1,
                label: preset.$2,
                child: GestureDetector(
                  onTap: engine.running
                      ? null
                      : () => state.applyActivityPreset(preset.$1),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: engine.activityMode == preset.$1
                          ? Colors.white
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: engine.activityMode == preset.$1
                          ? const [
                              BoxShadow(
                                color: Color(0x100D3158),
                                blurRadius: 8,
                                offset: Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          preset.$3,
                          size: 17,
                          color: engine.activityMode == preset.$1
                              ? Palette.primary
                              : Palette.muted,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          preset.$2,
                          style: TextStyle(
                            fontSize: 12,
                            color: engine.activityMode == preset.$1
                                ? Palette.ink
                                : Palette.muted,
                            fontWeight: engine.activityMode == preset.$1
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _metric(IconData icon, String label, String value, String unit) =>
      Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
          decoration: BoxDecoration(
            color: const Color(0xFFF2F6FB).withValues(alpha: .9),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 14, color: Palette.primary),
                  const SizedBox(width: 4),
                  Text(
                    label,
                    style: const TextStyle(fontSize: 10, color: Palette.muted),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      value,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.5,
                        color: Palette.ink,
                      ),
                    ),
                    if (unit.isNotEmpty)
                      Text(
                        ' $unit',
                        style: const TextStyle(
                          fontSize: 10,
                          color: Palette.muted,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  Widget _startSimulationButton(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 56,
    child: Semantics(
      button: true,
      label: '模拟起点',
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(19),
        child: Ink(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF2387FF), Color(0xFF0864E8)],
            ),
            borderRadius: BorderRadius.circular(19),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33236FE0),
                blurRadius: 16,
                offset: Offset(0, 7),
              ),
            ],
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(19),
            onTap: () async {
              final ok = await state.startPointSimulation();
              if (!ok && state.message != null && context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(state.message!)));
              }
            },
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.location_searching_rounded,
                  color: Colors.white,
                  size: 21,
                ),
                SizedBox(width: 8),
                Text(
                  '模拟起点',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    letterSpacing: .2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _permissionRow(
    IconData icon,
    String title,
    String sub,
    bool ok,
    VoidCallback onTap,
  ) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Icon(icon, size: 22, color: ok ? Palette.ok : Palette.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  sub,
                  style: TextStyle(
                    fontSize: 12,
                    color: ok ? Palette.ok : Palette.muted,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            ok ? Icons.check_circle : Icons.chevron_right,
            color: ok ? Palette.ok : Palette.muted,
            size: 20,
          ),
        ],
      ),
    ),
  );

  Widget _slider(
    String label,
    String value,
    double current,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(fontSize: 12, color: Palette.muted),
            ),
          ),
        ],
      ),
      Slider(
        value: current.clamp(min, max),
        min: min,
        max: max,
        onChanged: onChanged,
      ),
    ],
  );

  Widget _numberRow(
    String title,
    String value,
    String range,
    VoidCallback onTap,
  ) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(width: 4),
          Text(
            range,
            style: const TextStyle(fontSize: 11, color: Palette.muted),
          ),
          const Icon(Icons.chevron_right, size: 18),
        ],
      ),
    ),
  );

  Future<void> _editNumber(
    BuildContext context,
    String title,
    double current,
    double min,
    double max,
    ValueChanged<double> apply,
  ) async {
    final c = TextEditingController(text: current.toString());
    String? error;
    final value = await showDialog<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '有效范围：$min – $max',
                style: const TextStyle(fontSize: 12, color: Palette.muted),
              ),
              TextField(
                controller: c,
                decoration: InputDecoration(labelText: title, errorText: error),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final v = double.tryParse(c.text);
                if (v != null && v.isFinite && v >= min && v <= max) {
                  Navigator.pop(ctx, v);
                } else {
                  setS(() => error = '请输入 $min ～ $max 之间的有效数值');
                }
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (value != null) {
      apply(value);
      state.saveSettings();
      state.touch();
    }
  }

  void _showHelp(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('开始使用位置模拟'),
        content: const SingleChildScrollView(
          child: Text(
            '1. 允许精确定位权限，并开启系统定位。\n'
            '2. 在开发者选项 → 选择模拟位置信息应用 → 选「位置模拟」。\n'
            '3. 路线 → 新建路线，添加至少 2 个点（≥30 米）；单点保存为定点位置。\n'
            '4. 首页设置速度、圈数后开始，可在通知栏暂停／继续或停止。\n'
            '5. 地图选点可自动获取地面海拔，来源为 Open-Meteo / Copernicus DEM。支持手动海拔覆盖。\n'
            '第三方应用可识别 Mock 标记并拒绝，本应用不绕过系统风控。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }
}
