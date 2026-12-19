import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../platform/amap.dart';
import '../state/app_state.dart';
import 'motion_settings_page.dart';
import 'output_settings_page.dart';
import 'permissions_page.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 一级页「位置模拟」：只保留实时状态、地图与运行控制，配置项全部下钻二级页。
class HomePage extends StatelessWidget {
  final AppState state;
  const HomePage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      bar: buildPrismBar(
        title: '位置模拟',
        actions: [
          AppBarActionButton(
            data: IconButtonData(
              glyph: AppGlyphs.help,
              tooltip: '使用说明',
              onPressed: () => _showHelp(context),
            ),
          ),
        ],
      ),
      body: AppStateListener(
        state: state,
        builder: (context) {
          final e = state.engine;
          final cs = context.colorScheme;
          final readyCount = [
            state.fineLocation,
            state.mockAllowed,
            state.locationEnabled,
            state.overlayAllowed,
          ].where((ok) => ok).length;
          return PrismScrollBody(
            children: [
              _heroCard(context),
              const SizedBox(height: 14),
              _mapCard(context),
              generateSection(
                title: '配置与检查',
                items: [
                  PrismRowCard(
                    leading: const PrismGlyphBadge(
                      glyph: AppGlyphs.speed,
                      tone: PrismGlyphTone.connection,
                    ),
                    title: '运动参数',
                    subtitle: e.activityMode == 'cycle'
                        ? '${AppState.fmtSpeedKmh(e.speed)} · 踏频 ${e.cadence.toStringAsFixed(0)} · ${e.routeMode.title}'
                        : '${AppState.fmtSpeedKmh(e.speed)} · 步频 ${e.cadence.toStringAsFixed(0)} · ${e.routeMode.title}${e.loopCount == 0 ? ' · 无限圈' : ' · ${e.loopCount} 圈'}',
                    showChevron: true,
                    onPressed: () => pushPrismPage(
                      context,
                      MotionSettingsPage(state: state),
                    ),
                  ),
                  PrismRowCard(
                    leading: const PrismGlyphBadge(
                      glyph: AppGlyphs.terrain,
                      tone: PrismGlyphTone.data,
                    ),
                    title: '定位输出与海拔',
                    subtitle:
                        '海拔 ${e.currentAltitude().toStringAsFixed(1)} 米 · 精度 ${e.accuracyMeters.toStringAsFixed(0)} 米 · ${e.terrainAltitude ? '自动地形' : '手动海拔'}',
                    showChevron: true,
                    onPressed: () => pushPrismPage(
                      context,
                      OutputSettingsPage(state: state),
                    ),
                  ),
                  PrismRowCard(
                    leading: PrismGlyphBadge(
                      glyph: AppGlyphs.diagnostics,
                      tone: readyCount == 4
                          ? PrismGlyphTone.data
                          : PrismGlyphTone.settings,
                    ),
                    title: '权限与定位环境',
                    subtitle: readyCount == 4
                        ? '4 / 4 项就绪 · 精确定位、模拟位置、定位服务与悬浮窗'
                        : '$readyCount / 4 项就绪 · 点按查看缺失项',
                    subtitleColor: readyCount == 4 ? cs.success : null,
                    showChevron: true,
                    onPressed: () =>
                        pushPrismPage(context, PermissionsPage(state: state)),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  // ---------------- 实时状态 Hero 卡片 ----------------

  Widget _heroCard(BuildContext context) {
    final e = state.engine;
    final cs = context.colorScheme;
    final running = e.running;
    final accent = running ? cs.okFill : cs.primary;
    final progress = e.fixedMode ? 0.0 : e.progress.clamp(0.0, 1.0);

    final primaryLabel = !running
        ? (state.hasMovableRoute ? '模拟起点' : '开始模拟')
        : state.waitingRouteStart
        ? '开始路线'
        : '停止模拟';
    final primaryGlyph = !running
        ? AppGlyphs.crosshair
        : state.waitingRouteStart
        ? AppGlyphs.play
        : AppGlyphs.stop;
    final primaryBg = !running
        ? cs.primary
        : state.waitingRouteStart
        ? cs.okFill
        : cs.destructive;
    final primaryFg = !running
        ? cs.onPrimary
        : state.waitingRouteStart
        ? cs.onOkFill
        : cs.onDangerFill;

    return Card(
      inert: true,
      radius: AppCorner.xl,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PrismStatusDot(color: accent, active: running),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  state.statusLabel,
                  style: AppTextStyle.title3
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurface),
                ),
              ),
              if (state.engine.running && state.engine.paceVariationActive)
                TonalChip(
                  label: '自然变速',
                  color: cs.primaryContainer,
                  foregroundColor: cs.onPrimaryContainer,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            state.formattedCoordinate,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(
                  color: cs.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
          const SizedBox(height: 2),
          Text(
            !state.showingTarget && state.realLocation != null
                ? '定位精度 ${state.realAccuracy?.toStringAsFixed(0) ?? '—'} 米 · 海拔 ${state.realLocation!.altitude == null ? '—' : '${state.realLocation!.altitude!.toStringAsFixed(1)} 米'}'
                : '海拔 ${e.currentAltitude().toStringAsFixed(1)} 米 · ${e.terrainAltitude && e.currentCoordinate().altitude != null ? '自动地形' : '手动设定'}',
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
          ),
          if (running && !e.fixedMode) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(value: progress),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    '进度 ${(progress * 100).toStringAsFixed(0)}%${e.reversing ? ' · 折返中' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  flex: 2,
                  child: Text(
                    '剩余 ${(e.remainingDistance ?? 0).toStringAsFixed(0)} 米 · 预计 ${AppState.fmtEta(e.estimatedRemainingSeconds)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              PrismMetricTile(
                label: '距离',
                value: e.totalDistance.toStringAsFixed(0),
                unit: '米',
              ),
              PrismMetricTile(
                label: '步数',
                value: '${e.totalStepsIntValue()}',
                unit: '步',
              ),
              PrismMetricTile(
                label: '时间',
                value: state.durationText(e.elapsedMillis ~/ 1000),
              ),
            ],
          ),
          if (running && e.paceVariationActive) ...[
            const SizedBox(height: 10),
            Text(
              '自然变速中 · 实时 ${e.sampleSpeed().toStringAsFixed(2)} m/s · 实时步频 ${e.effectiveCadence().toStringAsFixed(0)} 步/分',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: cs.primary),
            ),
          ],
          if (state.lastJumpDistanceMeters != null &&
              state.recommendedCooldownSeconds > 0) ...[
            const SizedBox(height: 10),
            TonalChip(
              label:
                  '跨距 ${state.lastJumpDistanceMeters!.toStringAsFixed(0)} 米 · 参考冷却 ${state.recommendedCooldownSeconds} 秒',
              color: cs.warningContainer,
              foregroundColor: cs.onWarningContainer,
            ),
          ],
          if (!state.showingTarget && e.routeSize > 0) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                GlyphIcon(
                  AppGlyphs.routePath,
                  size: 16,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '待模拟：${state.currentRouteName}',
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: PrismActionButton(
                  label: primaryLabel,
                  glyph: primaryGlyph,
                  backgroundColor: primaryBg,
                  foregroundColor: primaryFg,
                  loading: state.starting,
                  onPressed: () async {
                    triggerPrismHaptic(state, selection: false);
                    if (!e.running) {
                      final ok = await state.startPointSimulation();
                      if (!ok && state.message != null && context.mounted) {
                        showPrismBanner(
                          context,
                          state.message!,
                          level: BannerLevel.warning,
                        );
                      }
                    } else if (state.waitingRouteStart) {
                      final ok = await state.startRouteAfterPointSimulation();
                      if (!ok && state.message != null && context.mounted) {
                        showPrismBanner(
                          context,
                          state.message!,
                          level: BannerLevel.warning,
                        );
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
                child: PrismActionButton(
                  label: !running
                      ? '刷新'
                      : state.waitingRouteStart
                      ? '停止'
                      : (e.userPaused ? '继续' : '暂停'),
                  glyph: !running
                      ? AppGlyphs.refresh
                      : state.waitingRouteStart
                      ? AppGlyphs.stop
                      : (e.userPaused ? AppGlyphs.play : AppGlyphs.pause),
                  backgroundColor: state.waitingRouteStart
                      ? cs.errorContainer
                      : cs.surfaceContainerHigh,
                  foregroundColor: state.waitingRouteStart
                      ? cs.onErrorContainer
                      : cs.onSurface,
                  onPressed: () {
                    triggerPrismHaptic(state);
                    if (!running) {
                      state.refreshStatus();
                    } else if (state.waitingRouteStart) {
                      state.stopSimulation();
                    } else {
                      state.pauseOrResume();
                    }
                  },
                ),
              ),
            ],
          ),
          if (e.fixedMode && e.routeSize > 0) ...[
            const SizedBox(height: 14),
            _FixedJoystick(state: state),
          ],
        ],
      ),
    );
  }

  // ---------------- 地图卡片 ----------------

  Widget _mapCard(BuildContext context) {
    final e = state.engine;
    final cs = context.colorScheme;
    final glass = LiquidGlassScope.of(context);
    Widget badgePill({
      required Glyph glyph,
      required String label,
      required Color color,
      VoidCallback? onTap,
    }) {
      final inner = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlyphIcon(glyph, size: 15, fill: 1, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: AppTextStyle.caption1
                  .of(context, emphasized: true)
                  .copyWith(color: cs.onSurface),
            ),
          ],
        ),
      );
      final body = glass
          ? LiquidGlass(style: LiquidGlassStyle.regular(cs), child: inner)
          : Surface(
              color: SurfaceLevel.floatingOf(cs).colorOf(cs),
              shape: AppShape.full,
              child: inner,
            );
      if (onTap == null) return body;
      return ElasticPress(
        child: PressRegion(onTap: onTap, child: body),
      );
    }

    return SizedBox(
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
            bottom: 12,
            child: badgePill(
              glyph: state.showingTarget
                  ? AppGlyphs.homePin
                  : AppGlyphs.crosshair,
              label: state.showingTarget ? '模拟位置' : '真实位置',
              color: state.showingTarget ? cs.primary : cs.okFill,
            ),
          ),
          Positioned(
            right: 12,
            bottom: 12,
            child: badgePill(
              glyph: AppGlyphs.refresh,
              label: state.locatingReal ? '定位中…' : '刷新定位',
              color: cs.primary,
              onTap: e.running || state.locatingReal
                  ? null
                  : () {
                      triggerPrismHaptic(state);
                      state.locateReal(requestPermission: true);
                    },
            ),
          ),
        ],
      ),
    );
  }

  void _showHelp(BuildContext context) {
    showFloatingDialog<void>(
      context: context,
      child: AlertDialog(
        title: '开始使用位置模拟',
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
        child: const Text(
          '1. 在「首页 › 权限与定位环境」中允许精确定位，并在开发者选项选择「位置模拟」。\n'
          '2. 在「路线」中选点保存：单点为定点，多点路线需 ≥30 米。\n'
          '3. 首页点击「模拟起点」锁定起点，确认后再次点击「开始路线」开始移动。\n'
          '4. 速度、步频、循环圈数与路线模式在「首页 › 运动参数」中调整。\n'
          '5. 海拔、报告精度与通道排查在「首页 › 定位输出与海拔」中调整。\n'
          '6. 退到后台时前台定位服务持续推进；悬浮窗可在其他应用界面直接控制。\n'
          '7. 主题色、色彩风格、深色模式与液态玻璃开关在「设置 › 外观与主题」。\n\n'
          '第三方应用可识别标准 Mock 标记，本应用不绕过系统风控。',
        ),
      ),
    );
  }
}

/// 360° 定点模式虚拟摇杆（纯 `prism_ui` 配色与超椭圆美学；安全卸载不触发同步 notifyListeners）。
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
    final dist = next.distance;
    final clamped = dist > _radius ? next / dist * _radius : next;
    setState(() => _knob = clamped);
    _advance();
  }

  void _onPanEnd([DragEndDetails? _]) {
    _holdTimer?.cancel();
    _holdTimer = null;
    if (mounted) {
      setState(() {
        _dragging = false;
        _knob = Offset.zero;
      });
    }
    state.releaseJoystick();
  }

  void _advance() {
    if (!_dragging || _knob.distance < 3) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final dt = _lastStepMs == null
        ? 0.2
        : ((now - _lastStepMs!) / 1000.0).clamp(0.05, 0.5);
    _lastStepMs = now;
    final bearing =
        (math.atan2(_knob.dx, -_knob.dy) * 180 / math.pi + 360) % 360;
    final intensity = (_knob.distance / _radius).clamp(0.0, 1.0);
    state.applyJoystickStep(bearing, intensity, dtSeconds: dt);
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final blockLevel = context.raisedSurfaceLevel;
    return Surface(
      color: blockLevel.colorOf(cs),
      shape: AppShape.lg,
      child: SurfaceScope(
        level: blockLevel,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              GestureDetector(
                onPanStart: _onPanStart,
                onPanUpdate: _onPanUpdate,
                onPanEnd: _onPanEnd,
                onPanCancel: _onPanEnd,
                child: Container(
                  width: _radius * 2 + 20,
                  height: _radius * 2 + 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: SurfaceLevel.card.colorOf(cs),
                    border: Border.all(
                      color: _dragging ? cs.primary : cs.outlineVariant,
                      width: _dragging ? 1.8 : 1.0,
                    ),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned(
                        top: 6,
                        child: Text(
                          'N',
                          style: AppTextStyle.caption2
                              .of(context, emphasized: true)
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                      ),
                      Transform.translate(
                        offset: _knob,
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: cs.primary,
                            boxShadow: [
                              BoxShadow(
                                color: cs.primary.withValues(alpha: 0.32),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Center(
                            child: GlyphIcon(
                              AppGlyphs.crosshair,
                              size: 16,
                              fill: 1,
                              color: cs.onPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '360° 定位微调摇杆',
                      style: AppTextStyle.headline.of(context),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '按住拖动可沿任意方向按设定速度平移定点；也可使用微调步进。',
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Chip(
                          label: '北 +5m',
                          onPressed: () {
                            triggerPrismHaptic(state);
                            state.nudgePosition(5, 0);
                          },
                        ),
                        Chip(
                          label: '南 +5m',
                          onPressed: () {
                            triggerPrismHaptic(state);
                            state.nudgePosition(-5, 0);
                          },
                        ),
                        Chip(
                          label: '东 +5m',
                          onPressed: () {
                            triggerPrismHaptic(state);
                            state.nudgePosition(0, 5);
                          },
                        ),
                        Chip(
                          label: '西 +5m',
                          onPressed: () {
                            triggerPrismHaptic(state);
                            state.nudgePosition(0, -5);
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
