import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/engine.dart';
import '../core/models.dart';
import '../platform/amap.dart';
import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 首页：基于 `prism_ui` 的 `PrismScaffold`、超椭圆分组卡片、`SegmentedControl`、
/// `Slider`、`Switch`、`Chip` 与 `LiquidGlass` 实时状态控制中心。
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
    final cs = context.colorScheme;
    final bottomInset = BottomInsetScope.of(context);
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
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              16,
              (FloatingBarScope.of(context) ?? 0) + 6,
              16,
              bottomInset + 20,
            ),
            sliver: SliverList.list(
              children: [
                _heroCard(context),
                const SizedBox(height: 14),
                _mapCard(context),
                // ---------- 权限与模拟位置 ----------
                generateSection(
                  title: '权限与模拟位置',
                  items: [
                    _permissionRow(
                      context,
                      glyph: AppGlyphs.crosshair,
                      tone: PrismGlyphTone.connection,
                      title: '精确定位权限',
                      subtitle: state.fineLocation ? '已允许' : '未允许 · 点按申请',
                      ok: state.fineLocation,
                      onPressed: () =>
                          NativeBridge.call('requestLocationPermission'),
                    ),
                    _permissionRow(
                      context,
                      glyph: AppGlyphs.phone,
                      tone: PrismGlyphTone.settings,
                      title: '模拟位置应用',
                      subtitle: state.mockAllowed
                          ? '已选择位置模拟'
                          : '去开发者选项选择「位置模拟」',
                      ok: state.mockAllowed,
                      onPressed: () =>
                          NativeBridge.call('openDeveloperSettings'),
                    ),
                    _permissionRow(
                      context,
                      glyph: AppGlyphs.layers,
                      tone: PrismGlyphTone.data,
                      title: '悬浮控制窗',
                      subtitle: state.overlayVisible
                          ? '已显示 · 点按关闭'
                          : state.overlayAllowed
                          ? '已授权 · 点按显示悬浮窗'
                          : '点按授权并显示悬浮窗',
                      ok: state.overlayVisible,
                      onPressed: () => state.callNative('toggleOverlay'),
                    ),
                    _permissionRow(
                      context,
                      glyph: AppGlyphs.homePin,
                      tone: PrismGlyphTone.system,
                      title: '系统定位服务',
                      subtitle: state.locationEnabled ? '已开启' : '未开启',
                      ok: state.locationEnabled,
                      onPressed: () =>
                          NativeBridge.call('openLocationSettings'),
                    ),
                  ],
                ),
                // ---------- 速度与步频 ----------
                generateSection(
                  title: '运动参数',
                  items: [
                    _speedBlock(context),
                    _cadenceBlock(context),
                    _loopStepper(context),
                    _routeModeBlock(context),
                    Card(
                      inert: true,
                      child: ListRow(
                        title: const Text('定点模式'),
                        subtitle: Text(
                          e.fixedMode
                              ? '仅保持起点定位 · 速度/步数为 0'
                              : '先模拟起点，确认后再次点击开始路线',
                        ),
                        trailing: Switch(
                          value: e.fixedMode,
                          onChanged: e.running
                              ? null
                              : (v) {
                                  triggerPrismHaptic(state);
                                  e.fixedMode = v;
                                  state.saveSettings();
                                  state.touch();
                                },
                        ),
                      ),
                    ),
                  ],
                ),
                // ---------- 输出质量 ----------
                generateSection(
                  title: '输出质量',
                  footer:
                      '实际系统位置：${state.lastReadback.isEmpty ? '—' : state.lastReadback} · 已投递 ${state.lastDelivered} 通道\n系统模拟位置保留标准 Mock 标记；第三方应用可能使用自身定位策略。',
                  items: [
                    PrismRowCard(
                      title: '海拔',
                      subtitle: '−500 ～ 10000 · 点按修改',
                      valueText: '${e.currentAltitude().toStringAsFixed(1)} 米',
                      showChevron: true,
                      onPressed: () async {
                        final v = await showPrismNumberDialog(
                          context,
                          title: '海拔',
                          current: e.altitudeMeters,
                          min: -500,
                          max: 10000,
                        );
                        if (v != null) {
                          e.altitudeMeters = v;
                          e.terrainAltitude = false;
                          state.saveSettings();
                          state.touch();
                        }
                      },
                    ),
                    Card(
                      inert: true,
                      child: ListRow(
                        title: const Text('自动海拔'),
                        subtitle: Text(
                          e.snapshotRoute().any((p) => p.altitude != null)
                              ? '按已获取的地形高程随路线平滑变化'
                              : '在地图选点后获取地面海拔；缺失时使用手动值',
                        ),
                        trailing: Switch(
                          value: e.terrainAltitude,
                          onChanged: (v) {
                            triggerPrismHaptic(state);
                            e.terrainAltitude = v;
                            state.saveSettings();
                            state.touch();
                          },
                        ),
                      ),
                    ),
                    PrismRowCard(
                      title: '报告精度',
                      subtitle: '1 ～ 100 · 点按修改',
                      valueText: '${e.accuracyMeters.toStringAsFixed(0)} 米',
                      showChevron: true,
                      onPressed: () async {
                        final v = await showPrismNumberDialog(
                          context,
                          title: '报告精度',
                          current: e.accuracyMeters,
                          min: 1,
                          max: 100,
                        );
                        if (v != null) {
                          e.accuracyMeters = v;
                          state.saveSettings();
                          state.touch();
                        }
                      },
                    ),
                    Card(
                      inert: true,
                      child: ListRow(
                        title: const Text('轨迹贴合'),
                        subtitle: Text(
                          '已移除打卡点停顿与横向微扰，输出严格贴合所选路线',
                          style: TextStyle(color: cs.onSurfaceVariant),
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
                ? '真实定位精度 ${state.realAccuracy?.toStringAsFixed(0) ?? '—'} 米 · 海拔 ${state.realLocation!.altitude?.toStringAsFixed(1) ?? '—'} 米'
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
          if (e.fixedMode && e.routeSize > 0) ...[
            const SizedBox(height: 14),
            _FixedJoystick(state: state),
          ],
          if (!state.showingTarget && e.routeSize > 0) ...[
            const SizedBox(height: 12),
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
                    '待模拟：${state.currentRouteName} · 在「路线」中选择或修改',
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
                      ? '刷新状态'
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
              glyph: AppGlyphs.crosshair,
              label: state.locatingReal ? '获取中…' : '真实位置',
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

  // ---------------- 权限行 ----------------

  Widget _permissionRow(
    BuildContext context, {
    required Glyph glyph,
    required PrismGlyphTone tone,
    required String title,
    required String subtitle,
    required bool ok,
    required VoidCallback onPressed,
  }) {
    final cs = context.colorScheme;
    return PrismRowCard(
      leading: PrismGlyphBadge(glyph: glyph, tone: tone),
      title: title,
      subtitle: subtitle,
      subtitleColor: ok ? cs.success : null,
      trailing: ok
          ? GlyphIcon(Glyphs.check, size: 19, color: cs.success)
          : GlyphIcon(
              Glyphs.chevronForward,
              size: 16,
              color: cs.onSurfaceVariant.opacity60,
            ),
      onPressed: () {
        triggerPrismHaptic(state);
        onPressed();
      },
    );
  }

  // ---------------- 参数块 ----------------

  Widget _speedBlock(BuildContext context) {
    final e = state.engine;
    final cs = context.colorScheme;
    final activePreset = state.activeSpeedPreset;
    return Card(
      inert: true,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('速度', style: AppTextStyle.headline.of(context)),
              const Spacer(),
              Text(
                '${e.speed.toStringAsFixed(2)} m/s · ${AppState.fmtPace(e.speed)}',
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(
                      color: cs.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 8,
              children: [
                for (final p in SpeedPreset.all)
                  Chip(
                    label: '${p.label} ${p.speedKmh.toStringAsFixed(0)}km/h',
                    selected: activePreset?.id == p.id,
                    onPressed: () {
                      triggerPrismHaptic(state);
                      state.applySpeedPreset(p);
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Slider(
            value: e.speed.clamp(0.5, 20.0),
            min: 0.5,
            max: 20.0,
            onChanged: (v) {
              e.speed = v;
              state.saveSettings();
              state.touch();
            },
          ),
          Row(
            children: [
              Text(
                '${e.speed.toStringAsFixed(2)} m/s',
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
              const Spacer(),
              Text(
                AppState.fmtSpeedKmh(e.speed),
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
          if (e.activityMode == 'run' && e.closedRoute) ...[
            const SizedBox(height: 6),
            Text(
              '跑步闭合路线自动启用自然变速：每圈平缓加减速，单圈均速校正接近设定值',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: cs.primary),
            ),
          ],
        ],
      ),
    );
  }

  Widget _cadenceBlock(BuildContext context) {
    final e = state.engine;
    final cs = context.colorScheme;
    return Card(
      inert: true,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                e.activityMode == 'cycle' ? '踏频' : '步频',
                style: AppTextStyle.headline.of(context),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  e.cadenceAdvice(),
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Slider(
            value: e.cadence.clamp(
              CampusRunEngine.minCadence,
              CampusRunEngine.maxCadence,
            ),
            min: CampusRunEngine.minCadence,
            max: CampusRunEngine.maxCadence,
            onChanged: (v) {
              e.cadence = v;
              state.saveSettings();
              state.touch();
            },
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  '设定 ${e.cadence.toStringAsFixed(0)} · 实时 ${e.effectiveCadence().toStringAsFixed(0)} ${e.activityMode == 'cycle' ? '转/分' : '步/分'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '最低 100 · 自然波动',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: cs.primary),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _loopStepper(BuildContext context) {
    final e = state.engine;
    final cs = context.colorScheme;
    return Card(
      inert: true,
      child: ListRow(
        title: const Text('循环次数'),
        subtitle: Text(e.loopCount == 0 ? '无限循环直到手动停止' : '跑满设定次数后自动停止'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: '减少',
              onPressed: () {
                triggerPrismHaptic(state);
                if (e.loopCount > 0) e.loopCount--;
                state.saveSettings();
                state.touch();
              },
              icon: GlyphIcon(AppGlyphs.minus, size: 18, color: cs.onSurface),
            ),
            SizedBox(
              width: 56,
              child: Text(
                e.loopCount == 0 ? '无限' : '${e.loopCount} 次',
                textAlign: TextAlign.center,
                style: AppTextStyle.headline
                    .of(context, emphasized: true)
                    .copyWith(color: cs.onSurface),
              ),
            ),
            IconButton(
              tooltip: '增加',
              onPressed: () {
                triggerPrismHaptic(state);
                e.loopCount++;
                state.saveSettings();
                state.touch();
              },
              icon: GlyphIcon(AppGlyphs.add, size: 18, color: cs.primary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _routeModeBlock(BuildContext context) {
    final e = state.engine;
    final cs = context.colorScheme;
    return Card(
      inert: true,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('路线模式', style: AppTextStyle.headline.of(context)),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(
              vertical: kSegmentedOverhang / 2,
            ),
            child: SegmentedControl<RouteMode>(
              segments: const [
                (RouteMode.closedLoop, '闭合'),
                (RouteMode.oneWay, '单程'),
                (RouteMode.pingPong, '往返'),
              ],
              value: e.routeMode,
              onChanged: (mode) {
                triggerPrismHaptic(state);
                if (e.running) {
                  showPrismBanner(
                    context,
                    '请先停止模拟再切换路线模式',
                    level: BannerLevel.warning,
                  );
                  return;
                }
                try {
                  state.setRouteMode(mode);
                } catch (err) {
                  showPrismBanner(context, '$err', level: BannerLevel.error);
                }
              },
            ),
          ),
          const SizedBox(height: 8),
          Text(
            e.routeMode.subtitle,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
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
          '1. 允许精确定位权限，并开启系统定位。\n'
          '2. 在开发者选项 → 选择模拟位置信息应用 → 选「位置模拟」。\n'
          '3. 在「路线」中选点保存，单点为定点，多点路线需 ≥30 米。\n'
          '4. 首页点击「模拟起点」自动锁定起点，确认后再次点击「开始路线」开始移动。\n'
          '5. 跑步闭合路线默认开启自然变速：每圈随机平缓加减速，均速校正接近设定值。\n'
          '6. 退到后台时前台定位服务持续推进；悬浮窗可在后台直接控制且不会跳回应用。\n'
          '7. 可在「设置」自由切换 Prism 主题色、四套色彩风格、深色模式与液态玻璃效果。\n\n'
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
    final bearing = (math.atan2(_knob.dx, -_knob.dy) * 180 / math.pi + 360) % 360;
    final intensity = (_knob.distance / _radius).clamp(0.0, 1.0);
    state.applyJoystickStep(bearing, intensity, dtSeconds: dt);
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Surface(
      color: cs.surfaceContainerHigh,
      shape: AppShape.lg,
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
                  color: cs.surfaceContainerLowest,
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
    );
  }
}
