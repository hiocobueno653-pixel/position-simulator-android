import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../platform/amap.dart';
import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import 'ios_dialog.dart';
import 'theme.dart';

class HomePage extends StatefulWidget {
  final AppState state;
  const HomePage({super.key, required this.state});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  AppState get state => widget.state;

  @override
  Widget build(BuildContext context) {
    final e = state.engine;
    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 124),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      children: [
        IosPageHeader(
          title: '位置模拟',
          subtitle: '${state.appVersion} · 地图与位置工具',
          actions: [
            IconButton(
              tooltip: '使用说明',
              icon: const Icon(
                Icons.help_outline_rounded,
                color: Palette.primary,
              ),
              onPressed: () => _showHelp(context),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _statusHero(context),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _mapCard(context),
        ),
        // ---------- 权限 ----------
        const SectionTitle('权限与模拟位置'),
        IosGroupedSection(
          children: [
            _permissionRow(
              Icons.my_location_rounded,
              Palette.primary,
              '精确定位权限',
              state.fineLocation ? '已允许' : '未允许 · 点按申请',
              state.fineLocation,
              () => NativeBridge.call('requestLocationPermission'),
            ),
            _permissionRow(
              Icons.phone_android_rounded,
              Palette.indigo,
              '模拟位置应用',
              state.mockAllowed ? '已选择位置模拟' : '去开发者选项选择「位置模拟」',
              state.mockAllowed,
              () => NativeBridge.call('openDeveloperSettings'),
            ),
            _permissionRow(
              Icons.layers_rounded,
              Palette.teal,
              '悬浮控制窗',
              state.overlayVisible
                  ? '已显示 · 点按关闭'
                  : state.overlayAllowed
                  ? '已授权 · 点按显示悬浮窗'
                  : '点按授权并显示悬浮窗',
              state.overlayVisible,
              () => state.callNative('toggleOverlay'),
            ),
            _permissionRow(
              Icons.location_on_rounded,
              Palette.orange,
              '系统定位服务',
              state.locationEnabled ? '已开启' : '未开启',
              state.locationEnabled,
              () => NativeBridge.call('openLocationSettings'),
            ),
          ],
        ),
        // ---------- 参数 ----------
        const SectionTitle('当前参数'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _speedCard(context),
        ),
        const SizedBox(height: 10),
        IosGroupedSection(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('步频', style: IosText.headline),
                      const Spacer(),
                      Flexible(
                        child: Text(
                          '${e.cadence.toStringAsFixed(0)} 步/分 · ${e.cadenceAdvice()}',
                          textAlign: TextAlign.end,
                          style: IosText.footnote,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: e.cadence.clamp(40, 300),
                    min: 40,
                    max: 300,
                    onChanged: (v) {
                      e.cadence = v;
                      state.saveSettings();
                      state.touch();
                    },
                  ),
                ],
              ),
            ),
            _loopStepper(context),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('路线模式', style: IosText.subhead),
                  const SizedBox(height: 8),
                  IosSegmentedControl<RouteMode>(
                    values: RouteMode.values,
                    labels: const ['闭合', '单程', '往返'],
                    selected: e.routeMode,
                    onChanged: e.running
                        ? (_) {
                            _toast('请先停止模拟再切换路线模式');
                          }
                        : (mode) {
                            try {
                              state.setRouteMode(mode);
                            } catch (err) {
                              _toast('$err');
                            }
                          },
                  ),
                  const SizedBox(height: 6),
                  Text(e.routeMode.subtitle, style: IosText.caption),
                ],
              ),
            ),
          ],
        ),
        IosGroupedSection(
          margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          children: [
            _switchRow(
              title: '定点模式',
              subtitle: e.fixedMode
                  ? '仅保持起点定位 · 速度/步数为 0'
                  : '先模拟起点，确认后再次点击开始路线',
              value: e.fixedMode,
              onChanged: e.running
                  ? null
                  : (v) {
                      e.fixedMode = v;
                      state.saveSettings();
                      state.touch();
                    },
            ),
          ],
        ),
        // ---------- 输出质量 ----------
        const SectionTitle('输出质量'),
        IosGroupedSection(
          children: [
            IosListRow(
              title: '海拔',
              value: '${e.currentAltitude().toStringAsFixed(1)} 米',
              subtitle: '−500 ～ 10000 · 点按修改',
              showChevron: true,
              onTap: () => _editNumber(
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
            IosListRow(
              title: '自动海拔',
              subtitle: e.snapshotRoute().any((p) => p.altitude != null)
                  ? '按已获取的地形高程随路线平滑变化'
                  : '在地图选点后获取地面海拔；缺失时使用手动值',
              trailing: IosSwitch(
                value: e.terrainAltitude,
                onChanged: (v) {
                  e.terrainAltitude = v;
                  state.saveSettings();
                  state.touch();
                },
              ),
            ),
            IosListRow(
              title: '报告精度',
              value: '${e.accuracyMeters.toStringAsFixed(0)} 米',
              subtitle: '1 ～ 100 · 点按修改',
              showChevron: true,
              onTap: () => _editNumber(
                context,
                '报告精度',
                e.accuracyMeters,
                1,
                100,
                (v) => e.accuracyMeters = v,
              ),
            ),
            const IosListRow(
              title: '路线位置偏移',
              subtitle: '已关闭随机横向微扰，模拟位置与地图游标保持一致',
            ),
          ],
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '实际系统位置：${state.lastReadback.isEmpty ? '—' : state.lastReadback} · 已投递 ${state.lastDelivered} 通道',
                style: IosText.caption,
              ),
              const SizedBox(height: 4),
              Text(
                '系统模拟位置保留标准 Mock 标记；第三方应用可能使用自身定位策略。',
                style: IosText.caption.copyWith(color: Palette.tertiaryLabel),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------- 状态 Hero 卡片 ----------------

  Widget _statusHero(BuildContext context) {
    final e = state.engine;
    final running = e.running;
    final accent = running ? Palette.ok : Palette.primary;
    final progress = e.fixedMode ? 0.0 : e.progress.clamp(0.0, 1.0);
    return GlassCard(
      radius: 26,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _StatusPulse(color: accent, active: running),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  state.statusLabel,
                  style: IosText.title3.copyWith(
                    fontSize: 19,
                    color: running ? Palette.ink : Palette.ink,
                  ),
                ),
              ),
              if (state.starting)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            state.formattedCoordinate,
            style: IosText.footnote.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            !state.showingTarget && state.realLocation != null
                ? '真实定位精度 ${state.realAccuracy?.toStringAsFixed(0) ?? '—'} 米 · 海拔 ${state.realLocation!.altitude?.toStringAsFixed(1) ?? '—'} 米'
                : '海拔 ${e.currentAltitude().toStringAsFixed(1)} 米 · ${e.terrainAltitude && e.currentCoordinate().altitude != null ? '自动地形' : '手动设定'}',
            style: IosText.footnote,
          ),
          if (running || progress > 0) ...[
            const SizedBox(height: 14),
            _ProgressDroplet(value: progress, active: running),
            const SizedBox(height: 6),
            Row(
              children: [
                Text(
                  state.durationText(e.elapsedMillis ~/ 1000),
                  style: IosText.caption,
                ),
                const Spacer(),
                Text(
                  '${(progress * 100).toStringAsFixed(0)}%${e.reversing ? ' · 折返中' : ''}',
                  style: IosText.caption,
                ),
              ],
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Text(
                  '剩余 ${(e.remainingDistance ?? 0).toStringAsFixed(0)} 米',
                  style: IosText.caption,
                ),
                const Spacer(),
                Text(
                  '预计 ${AppState.fmtEta(e.estimatedRemainingSeconds)}',
                  style: IosText.caption,
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              _metric('距离', e.totalDistance.toStringAsFixed(0), '米'),
              _metric('步数', '${e.totalStepsIntValue()}', '步'),
              _metric('时间', state.durationText(e.elapsedMillis ~/ 1000), ''),
            ],
          ),
          if (state.lastJumpDistanceMeters != null &&
              state.recommendedCooldownSeconds > 0) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(
                  Icons.hourglass_bottom_rounded,
                  size: 15,
                  color: Palette.orange,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    '已切换 ${state.lastJumpDistanceMeters!.toStringAsFixed(0)} 米 · 参考冷却 ${state.recommendedCooldownSeconds} 秒',
                    style: IosText.caption.copyWith(color: Palette.orange),
                  ),
                ),
              ],
            ),
          ],
          if (e.fixedMode && e.routeSize > 0) ...[
            const SizedBox(height: 12),
            _FixedJoystick(state: state),
          ],
          const SizedBox(height: 16),
          if (!state.showingTarget && e.routeSize > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  const Icon(
                    Icons.alt_route_rounded,
                    size: 16,
                    color: Palette.muted,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '待模拟：${state.currentRouteName} · 在「路线」中选择或修改',
                      style: IosText.caption,
                    ),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: _StartSimulationButton(
                  label: !running
                      ? (state.hasMovableRoute ? '模拟起点' : '开始模拟')
                      : state.waitingRouteStart
                      ? '开始路线'
                      : '停止模拟',
                  icon: !running
                      ? Icons.my_location_rounded
                      : state.waitingRouteStart
                      ? Icons.route_rounded
                      : Icons.stop_rounded,
                  color: !running
                      ? Palette.primary
                      : state.waitingRouteStart
                      ? Palette.ok
                      : Palette.error,
                  busy: state.starting,
                  onTap: () async {
                    if (!e.running) {
                      final ok = await state.startPointSimulation();
                      if (!ok && state.message != null && mounted) {
                        _toast(state.message!);
                      }
                    } else if (state.waitingRouteStart) {
                      final ok = await state.startRouteAfterPointSimulation();
                      if (!ok && state.message != null && mounted) {
                        _toast(state.message!);
                      }
                    } else {
                      await state.stopSimulation();
                    }
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: PillButton(
                  label: !running
                      ? '刷新状态'
                      : state.waitingRouteStart
                      ? '停止'
                      : (e.userPaused ? '继续' : '暂停'),
                  icon: !running
                      ? Icons.refresh_rounded
                      : state.waitingRouteStart
                      ? Icons.stop_rounded
                      : (e.userPaused
                            ? Icons.play_arrow_rounded
                            : Icons.pause_rounded),
                  danger: state.waitingRouteStart,
                  onTap: !running
                      ? state.refreshStatus
                      : state.waitingRouteStart
                      ? state.stopSimulation
                      : state.pauseOrResume,
                ),
              ),
            ],
          ),
          if (running && e.paceVariationActive) ...[
            const SizedBox(height: 10),
            Text(
              '自然变速中 · 实时 ${e.sampleSpeed().toStringAsFixed(2)} m/s（设定 ${e.speed.toStringAsFixed(2)} m/s）',
              style: IosText.caption,
            ),
          ],
        ],
      ),
    );
  }

  Widget _metric(String label, String value, String unit) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                  color: Palette.ink,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (unit.isNotEmpty)
              Text(
                ' $unit',
                style: const TextStyle(fontSize: 11, color: Palette.muted),
              ),
          ],
        ),
        Text(label, style: IosText.caption2),
      ],
    ),
  );

  // ---------------- 地图卡片 ----------------

  Widget _mapCard(BuildContext context) {
    final e = state.engine;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A000000),
            blurRadius: 24,
            offset: Offset(0, 10),
            spreadRadius: -6,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: SizedBox(
          height: 244,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AmapView(
                settings: state.maps,
                points: state.showingTarget ? e.snapshotRoute() : const [],
                position: state.showingTarget && e.routeSize > 0
                    ? e.currentCoordinate()
                    : state.realMapCoordinate,
                center: state.showingTarget ? null : state.realMapCoordinate,
                closed: e.closedRoute,
              ),
              Positioned(
                left: 12,
                top: 12,
                child: _MapChip(
                  icon: state.showingTarget
                      ? Icons.gps_fixed_rounded
                      : Icons.my_location_rounded,
                  label: state.showingTarget ? '模拟位置' : '真实位置',
                  color: state.showingTarget ? Palette.primary : Palette.ok,
                ),
              ),
              Positioned(
                right: 12,
                bottom: 12,
                child: _MapGlassButton(
                  icon: state.locatingReal
                      ? Icons.hourglass_top_rounded
                      : Icons.my_location_rounded,
                  label: state.locatingReal ? '获取中…' : '真实位置',
                  onTap: e.running || state.locatingReal
                      ? null
                      : () => state.locateReal(requestPermission: true),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------- 控制卡片（速度/步频/圈数） ----------------

  Widget _speedCard(BuildContext context) {
    final e = state.engine;
    final currentPreset = SpeedPreset.all.firstWhere(
      (p) => (p.speedMps - e.speed).abs() < 0.02,
      orElse: () => SpeedPreset.all.first,
    );
    final matched = (currentPreset.speedMps - e.speed).abs() < 0.02;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('速度', style: IosText.headline),
              const Spacer(),
              Text(
                '${e.speed.toStringAsFixed(2)} 米/秒 · ${AppState.fmtPace(e.speed)}',
                style: IosText.footnote,
              ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: Row(
              children: [
                for (final p in SpeedPreset.all)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _PresetChip(
                      label: p.label,
                      detail: '${p.speedKmh.toStringAsFixed(1)} km/h',
                      active: matched && currentPreset.id == p.id,
                      onTap: () {
                        state.applySpeedPreset(p);
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Slider(
            value: e.speed.clamp(0.5, 20),
            min: 0.5,
            max: 20,
            onChanged: (v) {
              e.speed = v;
              state.saveSettings();
              state.touch();
            },
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Text('${e.speed.toStringAsFixed(2)} m/s', style: IosText.caption),
              const Spacer(),
              Text(
                '${(e.speed * 3.6).toStringAsFixed(1)} km/h',
                style: IosText.caption,
              ),
            ],
          ),
          if (e.activityMode == 'run' && e.closedRoute) ...[
            const SizedBox(height: 6),
            Text(
              '跑步闭合路线自动启用自然变速：每圈平缓加减速，单圈均速校正接近设定值',
              style: IosText.caption.copyWith(color: Palette.primary),
            ),
          ],
        ],
      ),
    );
  }

  Widget _loopStepper(BuildContext context) {
    final e = state.engine;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
      child: Row(
        children: [
          const Expanded(child: Text('循环次数', style: IosText.headline)),
          IconButton(
            tooltip: '减少',
            visualDensity: VisualDensity.compact,
            onPressed: () {
              if (e.loopCount > 0) e.loopCount--;
              state.saveSettings();
              state.touch();
            },
            icon: const Icon(
              Icons.remove_circle_outline_rounded,
              color: Palette.gray2,
            ),
          ),
          SizedBox(
            width: 64,
            child: Text(
              e.loopCount == 0 ? '无限' : '${e.loopCount} 次',
              textAlign: TextAlign.center,
              style: IosText.headline.copyWith(fontSize: 16),
            ),
          ),
          IconButton(
            tooltip: '增加',
            visualDensity: VisualDensity.compact,
            onPressed: () {
              e.loopCount++;
              state.saveSettings();
              state.touch();
            },
            icon: const Icon(
              Icons.add_circle_outline_rounded,
              color: Palette.primary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _switchRow({
    required String title,
    required String subtitle,
    required bool value,
    ValueChanged<bool>? onChanged,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: IosText.headline),
              const SizedBox(height: 1),
              Text(subtitle, style: IosText.footnote),
            ],
          ),
        ),
        const SizedBox(width: 8),
        IosSwitch(value: value, onChanged: onChanged),
      ],
    ),
  );

  Widget _permissionRow(
    IconData icon,
    Color color,
    String title,
    String sub,
    bool ok,
    VoidCallback onTap,
  ) => IosListRow(
    leading: IosIconBadge(icon: icon, color: ok ? Palette.ok : color),
    title: title,
    subtitle: sub,
    subtitleColor: ok ? Palette.ok : null,
    trailing: ok
        ? const Icon(
            Icons.check_circle_rounded,
            color: Palette.ok,
            size: 21,
          )
        : null,
    showChevron: !ok,
    onTap: onTap,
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
    final value = await showIosDialog<double>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => IosDialog(
          title: title,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '有效范围：$min – $max',
                textAlign: TextAlign.center,
                style: IosText.caption,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: c,
                autofocus: true,
                decoration: InputDecoration(labelText: title, errorText: error),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
              ),
            ],
          ),
          actions: IosDialogButtons(
            confirmLabel: '保存',
            onCancel: () => Navigator.pop(ctx),
            onConfirm: () {
              final v = double.tryParse(c.text.trim());
              if (v != null && v.isFinite && v >= min && v <= max) {
                Navigator.pop(ctx, v);
              } else {
                setS(() => error = '请输入 $min ～ $max 之间的有效数值');
              }
            },
          ),
        ),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
    if (value != null) {
      apply(value);
      state.saveSettings();
      state.touch();
    }
  }

  void _toast(String text) {
    iosHaptic(context, selection: false);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _showHelp(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: false,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFF7F7FA),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 5,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Palette.gray3,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const Text('开始使用位置模拟', style: IosText.title3),
              const SizedBox(height: 10),
              const SizedBox(
                height: 360,
                child: SingleChildScrollView(
                  physics: BouncingScrollPhysics(),
                  child: Text(
                    '1. 允许精确定位权限，并开启系统定位。\n'
                    '2. 在开发者选项 → 选择模拟位置信息应用 → 选「位置模拟」。\n'
                    '3. 路线 → 新建路线，添加至少 2 个点（≥30 米）；单点保存为定点位置。\n'
                    '4. 首页点击「模拟起点」先在起点生效，确认位置无误后再点击「开始路线」开始移动。\n'
                    '5. 跑步闭合路线默认开启自然变速：每圈随机平缓加减速，单圈平均速度自动校正至接近设定值。\n'
                    '6. 退到后台或锁屏时由前台定位服务持续推进；悬浮控制窗可在后台直接操作且不会跳回应用。\n'
                    '7. 地图选点可自动获取地面海拔，来源为 Open-Meteo / Copernicus DEM；支持手动海拔覆盖。\n\n'
                    '第三方应用可识别 Mock 标记并拒绝，本应用不绕过系统风控。',
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.6,
                      color: Palette.ink,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              PillButton(
                label: '知道了',
                primary: true,
                expand: true,
                onTap: () => Navigator.pop(ctx),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 状态脉冲圆点：运行时柔和呼吸。
class _StatusPulse extends StatefulWidget {
  final Color color;
  final bool active;
  const _StatusPulse({required this.color, required this.active});

  @override
  State<_StatusPulse> createState() => _StatusPulseState();
}

class _StatusPulseState extends State<_StatusPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _StatusPulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!widget.active && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotionOf(context);
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = reduce ? 0.0 : _c.value;
        return Stack(
          alignment: Alignment.center,
          children: [
            if (widget.active)
              Container(
                width: 18 + 10 * t,
                height: 18 + 10 * t,
                decoration: BoxDecoration(
                  color: widget.color.withValues(alpha: 0.18 * (1 - t)),
                  shape: BoxShape.circle,
                ),
              ),
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: widget.color,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: widget.color.withValues(alpha: 0.5),
                    blurRadius: 6,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 进度条：圆头细条 + 水滴形滑块。
class _ProgressDroplet extends StatelessWidget {
  final double value;
  final bool active;
  const _ProgressDroplet({required this.value, this.active = false});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final x = (w - 16) * value.clamp(0.0, 1.0);
        return SizedBox(
          height: 18,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: 5,
                decoration: BoxDecoration(
                  color: Palette.gray5,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              TweenAnimationBuilder<double>(
                tween: Tween(end: value.clamp(0.0, 1.0)),
                duration: const Duration(milliseconds: 380),
                curve: Curves.easeOutCubic,
                builder: (context, v, _) => Container(
                  width: math.max(5, w * v),
                  height: 5,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Palette.primary.withValues(alpha: 0.75),
                        Palette.primary,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              AnimatedPositioned(
                duration: const Duration(milliseconds: 380),
                curve: Curves.easeOutCubic,
                left: x,
                child: Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Palette.primary.withValues(alpha: 0.85),
                      width: 2.5,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x26007AFF),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 主操作按钮：带水滴涟漪和弹簧缩放。
class _StartSimulationButton extends StatefulWidget {
  final String label;
  final IconData icon;
  final Color color;
  final bool busy;
  final VoidCallback onTap;
  const _StartSimulationButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.busy,
    required this.onTap,
  });

  @override
  State<_StartSimulationButton> createState() => _StartSimulationButtonState();
}

class _StartSimulationButtonState extends State<_StartSimulationButton> {
  Offset? _ripple;
  int _rippleKey = 0;

  @override
  Widget build(BuildContext context) {
    final bg = widget.color;
    final label = widget.label;
    final icon = widget.icon;
    return LayoutBuilder(
      builder: (context, constraints) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            children: [
              LiquidPressable(
                radius: 16,
                onTap: widget.busy
                    ? null
                    : () {
                        setState(() {
                          _ripple = Offset(constraints.maxWidth / 2, 25);
                          _rippleKey++;
                        });
                        widget.onTap();
                      },
                child: AnimatedContainer(
                  duration: IosDurations.quick,
                  curve: IosMotion.standard,
                  height: 52,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color.lerp(bg, Colors.white, 0.14)!,
                        bg,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: bg.withValues(alpha: 0.34),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                        spreadRadius: -4,
                      ),
                    ],
                  ),
                  child: Center(
                    child: widget.busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Colors.white,
                            ),
                          )
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(icon, color: Colors.white, size: 21),
                              const SizedBox(width: 6),
                              Text(
                                label,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.1,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
              if (_ripple != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DropletRipple(
                      key: ValueKey(_rippleKey),
                      origin: _ripple,
                      color: Colors.white,
                      maxRadius: 130,
                      onCompleted: () {
                        if (mounted) setState(() => _ripple = null);
                      },
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _PresetChip extends StatelessWidget {
  final String label;
  final String detail;
  final bool active;
  final VoidCallback onTap;
  const _PresetChip({
    required this.label,
    required this.detail,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return LiquidPressable(
      onTap: onTap,
      radius: 14,
      pressedScale: 0.93,
      splashes: false,
      child: AnimatedContainer(
        duration: IosDurations.quick,
        curve: IosMotion.snappy,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active ? Palette.primary : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active ? Palette.primary : Palette.separator,
            width: 0.7,
          ),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: Palette.primary.withValues(alpha: 0.25),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: active ? Colors.white : Palette.ink,
              ),
            ),
            Text(
              detail,
              style: TextStyle(
                fontSize: 10,
                color: active
                    ? Colors.white.withValues(alpha: 0.82)
                    : Palette.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  const _MapChip({required this.icon, required this.label, required this.color});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.9),
      borderRadius: BorderRadius.circular(20),
      boxShadow: const [
        BoxShadow(
          color: Color(0x1A000000),
          blurRadius: 10,
          offset: Offset(0, 3),
        ),
      ],
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Palette.ink,
          ),
        ),
      ],
    ),
  );
}

class _MapGlassButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  const _MapGlassButton({
    required this.icon,
    required this.label,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return LiquidPressable(
      onTap: onTap,
      radius: 18,
      pressedScale: 0.92,
      splashes: false,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white, width: 0.8),
          boxShadow: const [
            BoxShadow(
              color: Color(0x22000000),
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: Palette.primary),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Palette.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 定点模式下的 360° 虚拟摇杆（借鉴 GPS JoyStick / iAnyGo）。
/// 按住拖动即可让模拟位置按方向与力度平移；松手立即停止推进。
class _FixedJoystick extends StatefulWidget {
  final AppState state;
  const _FixedJoystick({required this.state});

  @override
  State<_FixedJoystick> createState() => _FixedJoystickState();
}

class _FixedJoystickState extends State<_FixedJoystick> {
  static const double _radius = 46.0;
  Offset _knob = Offset.zero;
  bool _dragging = false;
  int? _lastStepMs;
  Timer? _holdTimer;

  AppState get state => widget.state;

  @override
  void dispose() {
    _holdTimer?.cancel();
    if (_dragging) {
      state.engine.releaseJoystick();
    }
    super.dispose();
  }

  void _onPanStart(DragStartDetails d) {
    _holdTimer?.cancel();
    setState(() {
      _dragging = true;
      _lastStepMs = DateTime.now().millisecondsSinceEpoch;
    });
    _holdTimer = Timer.periodic(
      const Duration(milliseconds: 200),
      (_) => _advance(),
    );
  }

  void _onPanUpdate(DragUpdateDetails d) {
    final next = _knob + d.delta;
    final len = next.distance;
    setState(() {
      _knob = len > _radius ? next / len * _radius : next;
    });
    _advance();
  }

  void _onPanEnd(DragEndDetails d) {
    _holdTimer?.cancel();
    _holdTimer = null;
    setState(() {
      _dragging = false;
      _knob = Offset.zero;
    });
    _lastStepMs = null;
    state.releaseJoystick();
  }

  void _advance() {
    final len = _knob.distance;
    if (len < 6) {
      state.releaseJoystick();
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final dt = _lastStepMs == null
        ? 0.0
        : ((now - _lastStepMs!) / 1000.0).clamp(0.0, 0.5);
    _lastStepMs = now;
    if (dt <= 0) return;
    // 屏幕坐标：x 向右为东，y 向下为南 → 正北顺时针方位角
    final intensity = (len / _radius).clamp(0.0, 1.0);
    final bearing = (math.atan2(_knob.dx, -_knob.dy) * 180 / math.pi + 360) %
        360;
    state.applyJoystickStep(bearing, intensity, dtSeconds: dt);
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: _onPanStart,
        onPanUpdate: _onPanUpdate,
        onPanEnd: _onPanEnd,
        onPanCancel: () => _onPanEnd(DragEndDetails()),
        child: SizedBox(
          width: _radius * 2 + 8,
          height: _radius * 2 + 8,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: _radius * 2 + 8,
                height: _radius * 2 + 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Palette.gray6,
                  border: Border.all(color: Palette.separator, width: 0.8),
                ),
              ),
              // 十字刻度
              Container(width: 1, height: _radius * 2, color: Palette.gray4),
              Container(width: _radius * 2, height: 1, color: Palette.gray4),
              AnimatedContainer(
                duration: _dragging
                    ? Duration.zero
                    : const Duration(milliseconds: 260),
                curve: IosMotion.bouncy,
                transform: Matrix4.translationValues(_knob.dx, _knob.dy, 0),
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color.lerp(Palette.primary, Colors.white, 0.28)!,
                      Palette.primary,
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Palette.primary.withValues(alpha: 0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.drag_indicator_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '定点摇杆',
              style: IosText.headline.copyWith(fontSize: 15),
            ),
            const SizedBox(height: 2),
            Text(
              _dragging ? '拖动中 · 松手停止移动' : '按住拖动可 360° 微移模拟位置，力度越大移动越快',
              style: IosText.caption,
            ),
          ],
        ),
      ),
    ],
  );
}
