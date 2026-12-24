import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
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

/// 一级页「位置模拟」：实时定位控制台、交互地图预览与二级配置入口。
class HomePage extends StatelessWidget {
  final AppState state;
  const HomePage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final busyListenable = _DerivedBoolListenable(
      state,
      () => state.locatingReal || state.starting,
    );
    return PrismScaffold(
      bar: buildPrismBar(
        title: '位置模拟',
        listenable: state,
        loading: busyListenable,
        groupActions: true,
        actions: [
          // 顶栏动作随 AppState 重建，悬浮窗开关后图标选中态立即同步。
          ListenableBuilder(
            listenable: state,
            builder: (context, _) => AppBarActionButton(
              data: IconButtonData(
                glyph: AppGlyphs.layers,
                tooltip: '悬浮控制窗',
                isSelected: state.overlayVisible,
                onPressed: () => _toggleOverlay(context),
              ),
            ),
          ),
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
          final wide = MediaQuery.sizeOf(context).width >= 780;
          final readyCount = [
            state.fineLocation,
            state.mockAllowed,
            state.locationEnabled,
            state.overlayAllowed,
          ].where((ok) => ok).length;
          return PrismScrollBody(
            maxWidth: wide ? 920 : 720,
            children: [
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 16,
                  children: [
                    Expanded(flex: 11, child: _heroCard(context)),
                    Expanded(flex: 10, child: _mapCard(context, height: 320)),
                  ],
                )
              else ...[
                _heroCard(context),
                const SizedBox(height: 14),
                _mapCard(context, height: 236),
              ],
              generateSection(
                title: '配置与检查',
                last: true,
                items: [
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.speed,
                      tone: GlyphTone.connection,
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
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.terrain,
                      tone: GlyphTone.data,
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
                    leading: GlyphBadge(
                      glyph: AppGlyphs.diagnostics,
                      tone: readyCount == 4
                          ? GlyphTone.data
                          : GlyphTone.settings,
                    ),
                    title: '权限与定位环境',
                    subtitle: readyCount == 4
                        ? '4 / 4 项就绪 · 精确定位、模拟位置、定位服务与悬浮窗'
                        : '$readyCount / 4 项就绪 · 点按补齐缺失项',
                    subtitleColor: readyCount == 4 ? cs.success : cs.warning,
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

  Future<void> _toggleOverlay(BuildContext context) async {
    triggerPrismHaptic(state);
    final enabling = !state.overlayVisible;
    if (enabling && !state.overlayAllowed) {
      showPrismBanner(
        context,
        '请允许「位置模拟」的悬浮窗权限，授权返回后自动开启',
        level: BannerLevel.info,
      );
    }
    await state.callNative('toggleOverlay');
    if (!context.mounted) return;
    if (state.overlayVisible) {
      showPrismBanner(
        context,
        '悬浮控制窗已开启：切到后台后显示贴边悬浮球',
        level: BannerLevel.success,
      );
    } else if (!enabling && state.overlayAllowed) {
      showPrismBanner(context, '已关闭悬浮控制窗', level: BannerLevel.info);
    }
  }

  // ---------------- 实时状态 Hero 卡片 ----------------

  Widget _heroCard(BuildContext context) {
    final e = state.engine;
    final cs = context.colorScheme;
    final running = e.running;
    final accent = running ? cs.successFill : cs.primary;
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
        ? cs.successFill
        : cs.errorFill;
    final primaryFg = !running
        ? cs.onPrimary
        : state.waitingRouteStart
        ? cs.onSuccessFill
        : cs.onErrorFill;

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
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.title3
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurface),
                ),
              ),
              const SizedBox(width: 8),
              if (running && e.paceVariationActive)
                TonalChip(
                  label: '自然变速',
                  color: cs.primaryContainer,
                  foregroundColor: cs.onPrimaryContainer,
                )
              else
                TonalChip(
                  label: e.fixedMode ? '定点' : e.activityTitle,
                  color: cs.secondaryContainer,
                  foregroundColor: cs.onSecondaryContainer,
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
          const SizedBox(height: 14),
          PrismMetricTray(
            tiles: [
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
                  .copyWith(
                    color: cs.primary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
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
                  size: 15,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '待模拟：${state.currentRouteName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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
                      ? (state.locatingReal ? '定位中…' : '刷新定位')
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
                  onPressed: !running && (state.locatingReal || state.starting)
                      ? null
                      : () async {
                          triggerPrismHaptic(state);
                          if (!running) {
                            await state.locateReal(requestPermission: true);
                            if (state.realLocationError != null &&
                                context.mounted) {
                              showPrismBanner(
                                context,
                                state.realLocationError!,
                                level: BannerLevel.warning,
                              );
                            }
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

  Widget _mapCard(BuildContext context, {required double height}) {
    final e = state.engine;
    final cs = context.colorScheme;
    Widget badgePill({
      required Glyph glyph,
      required String label,
      required Color color,
      VoidCallback? onTap,
    }) => PrismGlassPill(
      onTap: onTap,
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

    return SizedBox(
      height: height,
      child: LiquidGlassGroup(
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
                color: state.showingTarget ? cs.primary : cs.successFill,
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
                    : () async {
                        triggerPrismHaptic(state);
                        await state.locateReal(requestPermission: true);
                        if (state.realLocationError != null &&
                            context.mounted) {
                          showPrismBanner(
                            context,
                            state.realLocationError!,
                            level: BannerLevel.warning,
                          );
                        }
                      },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showHelp(BuildContext context) {
    showFormSheet<void>(
      context: context,
      builder: (ctx) => PrismScaffold(
        bar: buildPrismSheetBar(
          title: '开始使用位置模拟',
          actions: [prismCloseButton(ctx)],
        ),
        body: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            ctx.listInsets.margin,
            ctx.sectionsTopPadding,
            ctx.listInsets.margin,
            MediaQuery.paddingOf(ctx).bottom + 24,
          ),
          child: generateSection(
            atTop: true,
            last: true,
            footer: '悬浮控制窗可在后台随时暂停、继续或停止，且点按不会跳回本应用。',
            items: const [
              PrismRowCard(
                leading: GlyphBadge(
                  glyph: AppGlyphs.diagnostics,
                  tone: GlyphTone.settings,
                ),
                title: '1. 授予权限与模拟位置',
                subtitle: '在「权限与定位环境」允许精确定位，并在系统开发者选项中选择「位置模拟」。',
              ),
              PrismRowCard(
                leading: GlyphBadge(
                  glyph: AppGlyphs.routePath,
                  tone: GlyphTone.connection,
                ),
                title: '2. 创建路线或定点',
                subtitle: '在「路线」中选点保存：单点为定点位置，多点移动路线需不少于 30 米。',
              ),
              PrismRowCard(
                leading: GlyphBadge(
                  glyph: AppGlyphs.play,
                  tone: GlyphTone.data,
                ),
                title: '3. 两段式平稳启动',
                subtitle: '点击「模拟起点」锁定起点，确认后再次点击「开始路线」开始沿轨迹移动。',
              ),
              PrismRowCard(
                leading: GlyphBadge(
                  glyph: AppGlyphs.speed,
                  tone: GlyphTone.system,
                ),
                title: '4. 速度、海拔与扩展能力',
                subtitle: '参数可在首页下钻调整；NFC 卡片、高德 Key 与外观主题均位于「设置」。',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DerivedBoolListenable implements ValueListenable<bool> {
  final Listenable source;
  final bool Function() getter;
  const _DerivedBoolListenable(this.source, this.getter);

  @override
  bool get value => getter();

  @override
  void addListener(VoidCallback listener) => source.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => source.removeListener(listener);
}

/// 360° 虚拟摇杆：配合 `ConnectedButtonGroup` 快速步进控制，精准微调定点坐标。
class _FixedJoystick extends StatefulWidget {
  final AppState state;
  const _FixedJoystick({required this.state});

  @override
  State<_FixedJoystick> createState() => _FixedJoystickState();
}

class _FixedJoystickState extends State<_FixedJoystick> {
  Offset _knob = Offset.zero;
  bool _dragging = false;
  Timer? _timer;
  Timer? _nudgeTimer;
  int _lastNudge = -1;
  static const double _radius = 35;
  static const double _travel = _radius; // 摇杆中心到最外圈的可移动距离

  @override
  void dispose() {
    _timer?.cancel();
    _nudgeTimer?.cancel();
    super.dispose();
  }

  void _update(Offset local) {
    const center = Offset(52, 52);
    final delta = local - center;
    final dist = delta.distance;
    final clamped = dist > _radius ? delta * (_radius / dist) : delta;
    if (!_dragging) triggerPrismHaptic(widget.state, selection: false);
    setState(() {
      _knob = clamped;
      _dragging = true;
    });
    _timer ??= Timer.periodic(const Duration(milliseconds: 220), (_) {
      final mag = _knob.distance / _radius;
      if (mag < 0.12) return;
      final step = math.max(0.8, widget.state.engine.speed * 0.22 * mag);
      final nx = _knob.dx / _radius;
      final ny = -_knob.dy / _radius;
      widget.state.nudgePosition(ny * step, nx * step);
    });
  }

  void _release() {
    _timer?.cancel();
    _timer = null;
    setState(() {
      _knob = Offset.zero;
      _dragging = false;
    });
  }

  void _nudge(int idx, double dNorth, double dEast) {
    triggerPrismHaptic(widget.state);
    setState(() => _lastNudge = idx);
    // 方向步进只做短暂高亮，避免按钮看起来一直处于选中态。
    _nudgeTimer?.cancel();
    _nudgeTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _lastNudge = -1);
    });
    widget.state.nudgePosition(dNorth, dEast);
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final reduceMotion = context.disableAnimations;
    const dirs = [
      (label: '北', dn: 5.0, de: 0.0),
      (label: '南', dn: -5.0, de: 0.0),
      (label: '东', dn: 0.0, de: 5.0),
      (label: '西', dn: 0.0, de: -5.0),
    ];
    return Surface(
      color: SurfaceLevel.block.colorOf(cs),
      shape: AppShape.lg,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            GestureDetector(
              onPanStart: (d) => _update(d.localPosition),
              onPanUpdate: (d) => _update(d.localPosition),
              onPanEnd: (_) => _release(),
              onPanCancel: _release,
              child: AnimatedContainer(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                width: 104,
                height: 104,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: SurfaceLevel.card.colorOf(cs),
                  border: Border.all(
                    color: _dragging ? cs.primary : cs.outlineVariant,
                    width: _dragging ? 2.0 : 1.0,
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 62,
                      height: 62,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: cs.outlineVariant.withValues(alpha: 0.5),
                          width: 0.8,
                        ),
                      ),
                    ),
                    Positioned(
                      top: 6,
                      child: Text(
                        'N',
                        style: AppTextStyle.caption2
                            .of(context, emphasized: true)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                    Positioned(
                      bottom: 5,
                      child: Text(
                        'S',
                        style: AppTextStyle.caption2
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant.opacity60),
                      ),
                    ),
                    AnimatedAlign(
                      alignment: Alignment(
                        _knob.dx / _travel,
                        _knob.dy / _travel,
                      ),
                      duration: reduceMotion || _dragging
                          ? Duration.zero
                          : const Duration(milliseconds: 240),
                      curve: Curves.easeOutBack,
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: cs.primary,
                          boxShadow: [
                            BoxShadow(
                              color: cs.primary.withValues(
                                alpha: _dragging ? 0.42 : 0.32,
                              ),
                              blurRadius: _dragging ? 14 : 10,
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
                  Text('360° 定位微调摇杆', style: AppTextStyle.headline.of(context)),
                  const SizedBox(height: 3),
                  Text(
                    '拖动按当前速度连续平移，或点按下方步进 5 米。',
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 10),
                  ConnectedButtonGroup(
                    children: [
                      for (var i = 0; i < dirs.length; i++)
                        Expanded(
                          child: ConnectedButton(
                            selected: _lastNudge == i,
                            first: i == 0,
                            last: i == dirs.length - 1,
                            outer: AppCorner.full,
                            inner: AppCorner.xs,
                            background: SurfaceLevel.card.colorOf(cs),
                            semanticLabel: '${dirs[i].label} +5m',
                            onTap: () => _nudge(i, dirs[i].dn, dirs[i].de),
                            builder: (fg) => SizedBox(
                              height: 34,
                              child: Center(
                                child: Text(
                                  dirs[i].label,
                                  style: AppTextStyle.footnote
                                      .of(context, emphasized: true)
                                      .copyWith(color: fg),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
