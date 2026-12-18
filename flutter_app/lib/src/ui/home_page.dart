import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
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
    return CupertinoPageScaffold(
      backgroundColor: Palette.bg,
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: const Text('位置模拟'),
            border: null,
            backgroundColor: Palette.bg.withValues(alpha: 0.92),
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(40, 36),
              onPressed: () => _showHelp(context),
              child: const Icon(
                CupertinoIcons.info_circle,
                color: Palette.primary,
                size: 23,
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(0, 0, 0, 140),
            sliver: SliverList.list(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: _statusCard(context),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _mapCard(context),
                ),
                const SizedBox(height: 4),
                const SectionTitle('权限与模拟位置'),
                IosGroupedSection(
                  children: [
                    _permissionRow(
                      CupertinoIcons.location_fill,
                      Palette.primary,
                      '精确定位权限',
                      state.fineLocation ? '已允许' : '未允许 · 点按申请',
                      state.fineLocation,
                      () => NativeBridge.call('requestLocationPermission'),
                    ),
                    _permissionRow(
                      CupertinoIcons.phone,
                      Palette.indigo,
                      '模拟位置应用',
                      state.mockAllowed ? '已选择位置模拟' : '去开发者选项选择「位置模拟」',
                      state.mockAllowed,
                      () => NativeBridge.call('openDeveloperSettings'),
                    ),
                    _permissionRow(
                      CupertinoIcons.layers,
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
                      CupertinoIcons.location,
                      Palette.orange,
                      '系统定位服务',
                      state.locationEnabled ? '已开启' : '未开启',
                      state.locationEnabled,
                      () => NativeBridge.call('openLocationSettings'),
                    ),
                  ],
                ),
                const SectionTitle('速度与路线'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _speedCard(context),
                ),
                const SizedBox(height: 10),
                IosGroupedSection(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Text('步频', style: IosText.headline),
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
                          CupertinoSlider(
                            value: e.cadence.clamp(40.0, 300.0),
                            min: 40,
                            max: 300,
                            activeColor: Palette.primary,
                            onChanged: (v) {
                              e.cadence = v;
                              state.touch();
                            },
                            onChangeEnd: (_) => state.saveSettings(),
                          ),
                        ],
                      ),
                    ),
                    _loopStepper(context),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Text('路线模式', style: IosText.headline),
                              const Spacer(),
                              Text(e.routeMode.title, style: IosText.footnote),
                            ],
                          ),
                          const SizedBox(height: 8),
                          IgnorePointer(
                            ignoring: e.running,
                            child: Opacity(
                              opacity: e.running ? 0.45 : 1,
                              child: IosSegmentedControl<RouteMode>(
                                values: RouteMode.values,
                                labels: const ['闭合', '单程', '往返'],
                                selected: e.routeMode,
                                onChanged: (mode) {
                                  try {
                                    state.setRouteMode(mode);
                                  } catch (err) {
                                    _toast('$err');
                                  }
                                },
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(e.routeMode.subtitle, style: IosText.caption),
                          if (e.activityMode == 'run' && e.closedRoute) ...[
                            const SizedBox(height: 4),
                            Text(
                              '跑步闭合路线自动启用自然变速：每圈平缓加减速，单圈均速校正接近设定值',
                              style: IosText.caption.copyWith(
                                color: Palette.primary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    IosListRow(
                      title: '定点模式',
                      subtitle: e.fixedMode
                          ? '仅保持起点定位 · 速度/步数为 0'
                          : '先模拟起点，确认后再次点击开始路线',
                      trailing: IosSwitch(
                        value: e.fixedMode,
                        onChanged: e.running
                            ? null
                            : (v) {
                                e.fixedMode = v;
                                state.saveSettings();
                                state.touch();
                              },
                      ),
                    ),
                  ],
                ),
                const SectionTitle('输出质量'),
                IosGroupedSection(
                  children: [
                    IosListRow(
                      title: '海拔',
                      value: '${e.currentAltitude().toStringAsFixed(1)} 米',
                      subtitle: '−500 ～ 10000 · 点按修改',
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
                      showChevron: true,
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
                      onTap: () => _editNumber(
                        context,
                        '报告精度',
                        e.accuracyMeters,
                        1,
                        100,
                        (v) => e.accuracyMeters = v,
                      ),
                      showChevron: true,
                    ),
                    const IosListRow(
                      title: '位置输出',
                      subtitle: '模拟位置与地图游标严格一致，不添加随机偏移',
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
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
                        style: IosText.caption.copyWith(
                          color: Palette.tertiaryLabel,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------- 状态 / 控制卡 ----------------

  Widget _statusCard(BuildContext context) {
    final e = state.engine;
    final running = e.running;
    final progress = e.fixedMode ? 0.0 : e.progress.clamp(0.0, 1.0);
    final primaryLabel = !running
        ? (state.hasMovableRoute ? '模拟起点' : '开始模拟')
        : state.waitingRouteStart
        ? '开始路线'
        : '停止模拟';
    final primaryIcon = !running
        ? CupertinoIcons.location_fill
        : state.waitingRouteStart
        ? CupertinoIcons.map
        : CupertinoIcons.stop_fill;
    final primaryColor = !running
        ? Palette.primary
        : state.waitingRouteStart
        ? Palette.ok
        : Palette.error;
    return GlassCard(
      radius: 20,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _StatusPulse(
                color: running ? Palette.ok : Palette.primary,
                active: running,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AnimatedSwitcher(
                  duration: IosDurations.quick,
                  switchInCurve: IosMotion.standard,
                  child: Text(
                    state.statusLabel,
                    key: ValueKey(state.statusLabel),
                    style: IosText.title3.copyWith(fontSize: 18),
                  ),
                ),
              ),
              if (state.starting)
                const CupertinoActivityIndicator(radius: 9),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            state.formattedCoordinate,
            style: IosText.footnote.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            !state.showingTarget && state.realLocation != null
                ? '真实定位精度 ${state.realAccuracy?.toStringAsFixed(0) ?? '—'} 米 · 海拔 ${state.realLocation!.altitude?.toStringAsFixed(1) ?? '—'} 米'
                : '海拔 ${e.currentAltitude().toStringAsFixed(1)} 米 · ${e.terrainAltitude && e.currentCoordinate().altitude != null ? '自动地形' : '手动设定'}',
            style: IosText.footnote,
          ),
          if (running || progress > 0) ...[
            const SizedBox(height: 12),
            _ProgressBar(value: progress),
            const SizedBox(height: 5),
            Row(
              children: [
                Text(
                  state.durationText(e.elapsedMillis ~/ 1000),
                  style: IosText.caption.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const Spacer(),
                Text(
                  '${(progress * 100).toStringAsFixed(0)}%${e.reversing ? ' · 折返中' : ''}',
                  style: IosText.caption,
                ),
              ],
            ),
            if (!e.fixedMode)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(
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
              ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              _metric('距离', e.totalDistance.toStringAsFixed(0), '米'),
              _metric('步数', '${e.totalStepsIntValue()}', '步'),
              _metric('时间', state.durationText(e.elapsedMillis ~/ 1000), ''),
            ],
          ),
          if (state.lastJumpDistanceMeters != null &&
              state.recommendedCooldownSeconds > 0) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(
                  CupertinoIcons.hourglass,
                  size: 13,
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
          const SizedBox(height: 14),
          if (!state.showingTarget && e.routeSize > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  const Icon(
                    CupertinoIcons.map,
                    size: 14,
                    color: Palette.muted,
                  ),
                  const SizedBox(width: 5),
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
                child: CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 52),
                  pressedOpacity: state.starting ? 1 : 0.65,
                  borderRadius: BorderRadius.circular(14),
                  color: primaryColor,
                  onPressed: state.starting
                      ? null
                      : () async {
                          if (!e.running) {
                            final ok = await state.startPointSimulation();
                            if (!ok &&
                                state.message != null &&
                                context.mounted) {
                              _toast(state.message!);
                            }
                          } else if (state.waitingRouteStart) {
                            final ok =
                                await state.startRouteAfterPointSimulation();
                            if (!ok &&
                                state.message != null &&
                                context.mounted) {
                              _toast(state.message!);
                            }
                          } else {
                            await state.stopSimulation();
                          }
                        },
                  child: SizedBox(
                    height: 52,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (state.starting)
                          const CupertinoActivityIndicator(
                            radius: 9,
                            color: Colors.white,
                          )
                        else ...[
                          Icon(primaryIcon, color: Colors.white, size: 20),
                          const SizedBox(width: 6),
                          Text(
                            primaryLabel,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 52),
                  pressedOpacity: 0.6,
                  borderRadius: BorderRadius.circular(14),
                  color: Palette.surface,
                  onPressed: !running
                      ? state.refreshStatus
                      : state.waitingRouteStart
                      ? state.stopSimulation
                      : state.pauseOrResume,
                  child: SizedBox(
                    height: 52,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          !running
                              ? CupertinoIcons.refresh
                              : state.waitingRouteStart
                              ? CupertinoIcons.stop
                              : (e.userPaused
                                    ? CupertinoIcons.play_fill
                                    : CupertinoIcons.pause_fill),
                          color: state.waitingRouteStart
                              ? Palette.error
                              : Palette.primary,
                          size: 18,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          !running
                              ? '刷新'
                              : state.waitingRouteStart
                              ? '停止'
                              : (e.userPaused ? '继续' : '暂停'),
                          style: TextStyle(
                            color: state.waitingRouteStart
                                ? Palette.error
                                : Palette.primary,
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (running && e.paceVariationActive) ...[
            const SizedBox(height: 8),
            Text(
              '自然变速中 · 实时 ${e.sampleSpeed().toStringAsFixed(2)} m/s（设定 ${e.speed.toStringAsFixed(2)} m/s）',
              style: IosText.caption.copyWith(color: Palette.primary),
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
                  fontSize: 24,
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

  // ---------------- 地图 ----------------

  Widget _mapCard(BuildContext context) {
    final e = state.engine;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 18,
            offset: Offset(0, 6),
            spreadRadius: -4,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          height: 236,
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
                left: 10,
                top: 10,
                child: _MapChip(
                  icon: state.showingTarget
                      ? CupertinoIcons.location_solid
                      : CupertinoIcons.location,
                  label: state.showingTarget ? '模拟位置' : '真实位置',
                  color: state.showingTarget ? Palette.primary : Palette.ok,
                ),
              ),
              Positioned(
                right: 10,
                bottom: 10,
                child: CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 36),
                  pressedOpacity: 0.6,
                  borderRadius: BorderRadius.circular(18),
                  color: Colors.white.withValues(alpha: 0.92),
                  onPressed: e.running || state.locatingReal
                      ? null
                      : () => state.locateReal(requestPermission: true),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          state.locatingReal
                              ? CupertinoIcons.hourglass
                              : CupertinoIcons.location_fill,
                          size: 14,
                          color: Palette.primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          state.locatingReal ? '获取中…' : '真实位置',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: Palette.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------- 速度卡 ----------------

  Widget _speedCard(BuildContext context) {
    final e = state.engine;
    final active = state.activeSpeedPreset;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('活动类型', style: IosText.headline),
              const Spacer(),
              Text(
                '${e.activityTitle} · ${e.speed.toStringAsFixed(2)} m/s',
                style: IosText.footnote,
              ),
            ],
          ),
          const SizedBox(height: 8),
          CupertinoSlidingSegmentedControl<String>(
            groupValue: active?.id,
            backgroundColor: Palette.fill,
            thumbColor: Colors.white,
            padding: const EdgeInsets.all(2),
            onValueChanged: (id) {
              if (id == null) return;
              final preset = SpeedPreset.all.firstWhere((p) => p.id == id);
              iosHaptic(context);
              state.applySpeedPreset(preset);
            },
            children: {
              for (final p in SpeedPreset.all)
                p.id: Text(
                  p.label,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
            },
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Text('速度', style: IosText.headline),
              const Spacer(),
              Text(
                '${e.speed.toStringAsFixed(2)} m/s · ${AppState.fmtSpeedKmh(e.speed)} · ${AppState.fmtPace(e.speed)}',
                style: IosText.footnote,
              ),
            ],
          ),
          CupertinoSlider(
            value: e.speed.clamp(0.5, 20.0),
            min: 0.5,
            max: 20,
            activeColor: Palette.primary,
            onChanged: (v) {
              e.speed = v;
              state.touch();
            },
            onChangeEnd: (_) => state.saveSettings(),
          ),
        ],
      ),
    );
  }

  Widget _loopStepper(BuildContext context) {
    final e = state.engine;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 10, 6),
      child: Row(
        children: [
          const Expanded(child: Text('循环次数', style: IosText.headline)),
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(40, 40),
            onPressed: () {
              if (e.loopCount > 0) e.loopCount--;
              state.saveSettings();
              state.touch();
            },
            child: const Icon(
              CupertinoIcons.minus_circle,
              color: Palette.secondaryLabel,
              size: 22,
            ),
          ),
          SizedBox(
            width: 56,
            child: Text(
              e.loopCount == 0 ? '无限' : '${e.loopCount} 次',
              textAlign: TextAlign.center,
              style: IosText.headline.copyWith(fontSize: 15),
            ),
          ),
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(40, 40),
            onPressed: () {
              e.loopCount++;
              state.saveSettings();
              state.touch();
            },
            child: const Icon(
              CupertinoIcons.plus_circle,
              color: Palette.primary,
              size: 22,
            ),
          ),
        ],
      ),
    );
  }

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
            CupertinoIcons.checkmark_circle_fill,
            color: Palette.ok,
            size: 20,
          )
        : const CupertinoListTileChevron(),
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
    final value = await showCupertinoDialog<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => CupertinoAlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('有效范围：$min – $max', style: IosText.caption),
              const SizedBox(height: 8),
              CupertinoTextField(
                controller: c,
                autofocus: true,
                placeholder: title,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 6),
                Text(
                  error!,
                  style: IosText.caption.copyWith(color: Palette.error),
                ),
              ],
            ],
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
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
    showIosDialog<void>(
      context,
      builder: (ctx) => IosDialog(
        title: '开始使用位置模拟',
        message:
            '1. 允许精确定位权限，并开启系统定位。\n'
            '2. 在开发者选项 → 选择模拟位置信息应用 → 选「位置模拟」。\n'
            '3. 路线 → 新建路线，添加至少 2 个点（≥30 米）；单点保存为定点位置。\n'
            '4. 首页点击「模拟起点」先在起点生效，确认位置无误后再点击「开始路线」开始移动。\n'
            '5. 跑步闭合路线默认开启自然变速：每圈随机平缓加减速，单圈平均速度自动校正至接近设定值。\n'
            '6. 退到后台或锁屏时由前台定位服务持续推进；悬浮控制窗可在后台直接操作且不会跳回应用。\n'
            '7. 地图选点可自动获取地面海拔，来源为 Open-Meteo / Copernicus DEM；支持手动海拔覆盖。\n\n'
            '第三方应用可识别 Mock 标记并拒绝，本应用不绕过系统风控。',
        actions: IosDialogAction(
          label: '知道了',
          bold: true,
          onTap: () => Navigator.pop(ctx),
        ),
      ),
    );
  }
}

/// 状态脉冲圆点：运行时柔和呼吸（原生 Cupertino 配色）。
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
    if (reduceMotionOf(context)) {
      return Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
      );
    }
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => SizedBox(
        width: 22,
        height: 22,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 16 + 6 * _c.value,
              height: 16 + 6 * _c.value,
              decoration: BoxDecoration(
                color: widget.color.withValues(alpha: 0.16 * (1 - _c.value)),
                shape: BoxShape.circle,
              ),
            ),
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: widget.color,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 细进度条。
class _ProgressBar extends StatelessWidget {
  final double value;
  const _ProgressBar({required this.value});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Container(
      height: 5,
      decoration: BoxDecoration(
        color: Palette.gray5,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          width: math.max(5, constraints.maxWidth * value.clamp(0.0, 1.0)),
          height: 5,
          decoration: BoxDecoration(
            color: Palette.primary,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    ),
  );
}

class _MapChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  const _MapChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(16),
      boxShadow: const [
        BoxShadow(
          color: Color(0x14000000),
          blurRadius: 8,
          offset: Offset(0, 2),
        ),
      ],
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: Palette.ink,
          ),
        ),
      ],
    ),
  );
}

/// 定点模式下的 360° 虚拟摇杆（原生 Cupertino 配色）。
class _FixedJoystick extends StatefulWidget {
  final AppState state;
  const _FixedJoystick({required this.state});

  @override
  State<_FixedJoystick> createState() => _FixedJoystickState();
}

class _FixedJoystickState extends State<_FixedJoystick> {
  static const double _radius = 44.0;
  Offset _knob = Offset.zero;
  bool _dragging = false;
  int? _lastStepMs;
  Timer? _holdTimer;

  AppState get state => widget.state;

  @override
  void dispose() {
    _holdTimer?.cancel();
    if (_dragging) state.engine.releaseJoystick();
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
    final intensity = (len / _radius).clamp(0.0, 1.0);
    final bearing =
        (math.atan2(_knob.dx, -_knob.dy) * 180 / math.pi + 360) % 360;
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
              Container(width: 1, height: _radius * 2, color: Palette.gray4),
              Container(width: _radius * 2, height: 1, color: Palette.gray4),
              AnimatedContainer(
                duration: _dragging
                    ? Duration.zero
                    : const Duration(milliseconds: 240),
                curve: IosMotion.bouncy,
                transform: Matrix4.translationValues(_knob.dx, _knob.dy, 0),
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Palette.primary,
                  boxShadow: [
                    BoxShadow(
                      color: Palette.primary.withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: const Icon(
                  CupertinoIcons.location_fill,
                  color: Colors.white,
                  size: 16,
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