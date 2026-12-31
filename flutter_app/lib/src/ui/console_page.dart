import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/models.dart';
import 'amap_consent.dart';
import 'amap_settings_page.dart';
import 'amap_view.dart';
import '../state/app_state.dart';
import 'nfc_actions.dart';
import 'app_state_listener.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';
import 'setup_guide.dart';

/// 一级页「开始」：专注运行控制。
/// 一张主控制卡承载状态、主按钮、速度档位；其下按使用顺序排列
/// 地图预览与 NFC 快捷运行。配置类入口统一收在「设置」页，首页不再重复。
class ConsolePage extends StatelessWidget {
  final AppState state;
  final ValueChanged<int> onSelectTab;
  const ConsolePage({
    super.key,
    required this.state,
    required this.onSelectTab,
  });

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      bar: buildPrismBar(
        title: 'WaySpace',
        listenable: state,
        loading: _BusyListenable(state),
        groupActions: true,
        actions: [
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
              onPressed: () =>
                  showSetupGuide(context, state, onSelectTab: onSelectTab),
            ),
          ),
        ],
      ),
      body: AppStateListener(
        state: state,
        builder: (context) => ListenableBuilder(
          listenable: state.maps,
          builder: (context, _) {
            final wide = MediaQuery.sizeOf(context).width >= 780;
            final setupDone = setupCoreReady(state);
            return PrismScrollBody(
              maxWidth: wide ? 960 : 720,
              children: [
                if (!setupDone) ...[
                  KeyedSubtree(
                    key: const ValueKey('console-setup-hint'),
                    child: _setupHint(context),
                  ),
                  const SizedBox(height: 10),
                ],
                if (wide)
                  KeyedSubtree(
                    key: const ValueKey('console-wide-body'),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 16,
                      children: [
                        Expanded(flex: 11, child: _heroCard(context)),
                        Expanded(
                          flex: 10,
                          child: Column(
                            children: [
                              _mapSection(context, height: 260),
                              const SizedBox(height: 8),
                              _nfcQuickSection(context),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  // 稳定 key：准备提示消失或宽窄布局切换时，地图等子项按 key 复用，
                  // 不会因索引错位销毁并重建原生高德地图视图。
                  KeyedSubtree(
                    key: const ValueKey('console-hero'),
                    child: _heroCard(context),
                  ),
                  const SizedBox(height: 8),
                  KeyedSubtree(
                    key: const ValueKey('console-map'),
                    child: _mapSection(context, height: 172),
                  ),
                  const SizedBox(height: 8),
                  KeyedSubtree(
                    key: const ValueKey('console-nfc'),
                    child: _nfcQuickSection(context),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  // ---------------- 准备提示（一行，完整清单在使用说明抽屉） ----------------

  Widget _setupHint(BuildContext context) {
    final cs = context.colorScheme;
    final titles = pendingSetupTitles(state);
    return PrismGlassRow(
      glyph: AppGlyphs.diagnostics,
      tone: GlyphTone.settings,
      title: '开始前还差 ${titles.length} 项',
      subtitle: '缺少：${titles.join('、')}',
      subtitleColor: cs.warning,
      trailing: TonalChip(
        label: '${setupRequiredCount - titles.length} / $setupRequiredCount',
        color: cs.warningContainer,
        foregroundColor: cs.onWarningContainer,
      ),
      onTap: () => showSetupGuide(context, state, onSelectTab: onSelectTab),
    );
  }

  // ---------------- 悬浮窗开关 ----------------

  Future<void> _toggleOverlay(BuildContext context) async {
    triggerPrismHaptic(state.hapticFeedback);
    final enabling = !state.overlayVisible;
    if (enabling && !state.overlayAllowed) {
      showPrismBanner(
        context,
        '请允许「WaySpace」的悬浮窗权限，授权返回后自动开启',
        level: BannerLevel.info,
      );
    }
    await state.callNative('toggleOverlay');
    if (!context.mounted) return;
    if (state.overlayVisible) {
      showPrismBanner(
        context,
        '悬浮控制窗已开启：退出应用后显示悬浮球',
        level: BannerLevel.success,
      );
    } else if (!enabling && state.overlayAllowed) {
      showPrismBanner(context, '已关闭悬浮控制窗', level: BannerLevel.info);
    }
  }

  // ---------------- 主控制卡 ----------------

  Widget _heroCard(BuildContext context) {
    final e = state.engine;
    final cs = context.colorScheme;
    final running = e.running;
    final bgMock = state.backgroundMockRunning;
    final activeVisual = running || bgMock;
    final accent = activeVisual ? cs.successFill : cs.primary;
    final progress = e.fixedMode ? 0.0 : e.progress.clamp(0.0, 1.0);

    final primaryLabel = bgMock
        ? '停止后台模拟'
        : !running
        ? (state.hasMovableRoute ? '模拟起点' : '开始模拟')
        : state.waitingRouteStart
        ? '开始路线'
        : '停止模拟';
    final primaryGlyph = bgMock
        ? AppGlyphs.stop
        : !running
        ? AppGlyphs.crosshair
        : state.waitingRouteStart
        ? AppGlyphs.play
        : AppGlyphs.stop;
    final primaryBg = bgMock
        ? cs.errorFill
        : !running
        ? cs.primary
        : state.waitingRouteStart
        ? cs.successFill
        : cs.errorFill;
    final primaryFg = bgMock
        ? cs.onErrorFill
        : !running
        ? cs.onPrimary
        : state.waitingRouteStart
        ? cs.onSuccessFill
        : cs.onErrorFill;
    final liveCadence = running ? e.effectiveCadence() : e.cadence;
    final presets = SpeedPreset.all;
    final activePreset = state.activeSpeedPreset;
    final altitude = !state.showingTarget && state.realLocation != null
        ? (state.realLocation!.altitude == null
              ? '—'
              : state.realLocation!.altitude!.toStringAsFixed(1))
        : e.currentAltitude().toStringAsFixed(1);

    return PrismGlassCard(
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PrismStatusDot(color: accent, active: activeVisual),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _heroTitle(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.title3
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurface),
                ),
              ),
              const SizedBox(width: 8),
              TonalChip(
                label: running && e.paceVariationActive
                    ? '自然变速'
                    : (e.fixedMode ? '定点' : e.activityTitle),
                color: running && e.paceVariationActive
                    ? cs.primaryContainer
                    : cs.secondaryContainer,
                foregroundColor: running && e.paceVariationActive
                    ? cs.onPrimaryContainer
                    : cs.onSecondaryContainer,
              ),
            ],
          ),
          if (bgMock) ...[
            const SizedBox(height: 4),
            Text(
              '后台定位服务仍在持续注入，点按下方按钮可立即停止',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: cs.success),
            ),
          ] else if (!running && state.displayMessage != null) ...[
            const SizedBox(height: 4),
            Text(
              state.displayMessage!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: cs.warning),
            ),
          ],
          const SizedBox(height: 2),
          Text(
            '${state.formattedCoordinate} · 海拔 $altitude 米',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(
                  color: cs.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
          if (running && !e.fixedMode) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: progress),
            const SizedBox(height: 4),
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
                    // 无限循环（未设圈数）没有“剩余 0 米”的概念，改为展示无限循环说明。
                    e.remainingDistance == null
                        ? '无限循环 · 已行进 ${e.totalDistance.toStringAsFixed(0)} 米'
                        : '剩余 ${e.remainingDistance!.toStringAsFixed(0)} 米 · 预计 ${AppState.fmtEta(e.estimatedRemainingSeconds)}',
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
          const SizedBox(height: 6),
          _heroMetrics(context),
          if (state.lastJumpDistanceMeters != null &&
              state.recommendedCooldownSeconds > 0) ...[
            const SizedBox(height: 6),
            TonalChip(
              label:
                  '跨距 ${state.lastJumpDistanceMeters!.toStringAsFixed(0)} 米 · 参考冷却 ${state.recommendedCooldownSeconds} 秒',
              color: cs.warningContainer,
              foregroundColor: cs.onWarningContainer,
            ),
          ],
          const SizedBox(height: 6),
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
                  height: 42,
                  onPressed: () async {
                    triggerPrismHaptic(state.hapticFeedback, selection: false);
                    if (bgMock) {
                      await state.stopSimulation();
                    } else if (!e.running) {
                      final ok = await state.startPointSimulation();
                      if (!ok &&
                          state.displayMessage != null &&
                          context.mounted) {
                        showPrismBanner(
                          context,
                          state.displayMessage!,
                          level: BannerLevel.warning,
                        );
                      }
                    } else if (state.waitingRouteStart) {
                      final ok = await state.startRouteAfterPointSimulation();
                      if (!ok &&
                          state.displayMessage != null &&
                          context.mounted) {
                        showPrismBanner(
                          context,
                          state.displayMessage!,
                          level: BannerLevel.warning,
                        );
                      }
                    } else {
                      await state.stopSimulation();
                    }
                  },
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 2,
                child: PrismActionButton(
                  height: 42,
                  label: bgMock
                      ? '刷新状态'
                      : !running
                      ? (state.locatingReal ? '定位中' : '刷新')
                      : state.waitingRouteStart
                      ? '停止'
                      : (e.userPaused ? '继续' : '暂停'),
                  glyph: bgMock || !running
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
                  onPressed:
                      !bgMock &&
                          !running &&
                          (state.locatingReal || state.starting)
                      ? null
                      : () async {
                          triggerPrismHaptic(state.hapticFeedback);
                          if (bgMock) {
                            await state.refreshStatus();
                          } else if (!running) {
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
          const SizedBox(height: 6),
          ConnectedButtonGroup(
            children: [
              for (var i = 0; i < presets.length; i++)
                Expanded(
                  child: ConnectedButton(
                    selected: activePreset?.id == presets[i].id,
                    first: i == 0,
                    last: i == presets.length - 1,
                    outer: AppCorner.full,
                    inner: AppCorner.xs,
                    background: SurfaceLevel.block.colorOf(cs),
                    semanticLabel:
                        '${presets[i].label} ${presets[i].speedKmh.toStringAsFixed(0)} km/h',
                    onTap: () {
                      triggerPrismHaptic(state.hapticFeedback);
                      state.applySpeedPreset(presets[i]);
                    },
                    builder: (fg) => SizedBox(
                      height: 29,
                      child: Center(
                        child: Text(
                          presets[i].label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.caption1
                              .of(context, emphasized: true)
                              .copyWith(color: fg),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${!state.showingTarget && e.routeSize > 0 ? '${state.currentRouteName} · ' : ''}'
                  '${AppState.fmtSpeedKmh(e.speed)} · ${e.activityMode == 'cycle' ? '踏频' : '步频'} ${liveCadence.toStringAsFixed(0)}'
                  '${running && e.paceVariationActive ? ' · 实时 ${e.sampleSpeed().toStringAsFixed(2)} m/s' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(
                        color: running && e.paceVariationActive
                            ? cs.primary
                            : cs.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ),
              if (e.fixedMode && e.routeSize > 0) ...[
                const SizedBox(width: 4),
                _inlineAction(
                  context,
                  glyph: AppGlyphs.crosshair,
                  label: '定点微调',
                  onPressed: () => _showJoystickSheet(context),
                ),
              ] else if (!running && !bgMock && e.routeSize == 0) ...[
                const SizedBox(width: 4),
                _inlineAction(
                  context,
                  glyph: AppGlyphs.routePath,
                  label: '选择路线',
                  onPressed: () {
                    triggerPrismHaptic(state.hapticFeedback);
                    onSelectTab(2);
                  },
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  /// 行内轻量操作按钮：用于卡片底部的「选择路线 / 定点微调」，不额外撑高卡片。
  Widget _inlineAction(
    BuildContext context, {
    required Glyph glyph,
    required String label,
    required VoidCallback onPressed,
  }) {
    final cs = context.colorScheme;
    return TextButton(
      onPressed: onPressed,
      style: ButtonStyle.from(
        foregroundColor: cs.primary,
        textStyle: AppTextStyle.caption1.of(context, emphasized: true),
        padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 4, 4),
        minimumSize: const Size(0, 28),
        tapTargetSize: TapTargetSize.shrinkWrap,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GlyphIcon(glyph, size: 15, fill: 1, color: cs.primary),
          const SizedBox(width: 4),
          Text(label, maxLines: 1),
        ],
      ),
    );
  }

  /// 紧凑指标行：替代大号指标托盘，降低主卡片高度。
  Widget _heroMetrics(BuildContext context) {
    final e = state.engine;
    final cs = context.colorScheme;
    Widget tile(String label, String value, String? unit) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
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
                  style: AppTextStyle.headline
                      .of(context, emphasized: true)
                      .copyWith(
                        color: cs.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ),
              if (unit != null) ...[
                const SizedBox(width: 2),
                Text(
                  unit,
                  style: AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ],
          ),
          Text(
            label,
            style: AppTextStyle.caption2
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
    final divider = SizedBox(
      width: 1,
      child: ColoredBox(color: Divider.colorOf(context)),
    );
    return Surface(
      color: SurfaceLevel.block.colorOf(cs),
      shape: AppShape.lg,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: IntrinsicHeight(
          child: Row(
            children: [
              tile('距离', e.totalDistance.toStringAsFixed(0), '米'),
              divider,
              const SizedBox(width: 8),
              tile('步数', '${e.totalStepsIntValue()}', '步'),
              divider,
              const SizedBox(width: 8),
              tile('时间', state.durationText(e.elapsedMillis ~/ 1000), null),
            ],
          ),
        ),
      ),
    );
  }

  void _showJoystickSheet(BuildContext context) {
    showFormSheet<void>(
      context: context,
      builder: (ctx) => PrismScaffold(
        bar: buildPrismSheetBar(
          title: '定点 360° 微调',
          actions: [prismCloseButton(ctx)],
        ),
        body: AppStateListener(
          state: state,
          builder: (ctx) => SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              ctx.listInsets.margin,
              sheetBodyTopPadding(ctx),
              ctx.listInsets.margin,
              MediaQuery.paddingOf(ctx).bottom + 24,
            ),
            child: _FixedJoystick(state: state),
          ),
        ),
      ),
    );
  }

  // ---------------- NFC 快捷运行 ----------------

  Widget _nfcQuickSection(BuildContext context) {
    final cards = state.nfcCards;
    if (cards.isEmpty) {
      return PrismGlassRow(
        glyph: AppGlyphs.nfc,
        tone: GlyphTone.connection,
        title: 'NFC 快捷运行',
        subtitle: !state.hasNfc
            ? '此设备没有 NFC 硬件'
            : state.nfcOn
            ? '尚未保存卡片 · 点按读取'
            : 'NFC 未开启 · 点按查看',
        onTap: () {
          triggerPrismHaptic(state.hapticFeedback);
          onSelectTab(1);
        },
      );
    }
    return generateSection(
      title: 'NFC 快捷运行',
      items: [
        PrismTileGrid(
          children: [
            for (final card in cards.take(3))
              PrismTile(
                glyph: AppGlyphs.nfc,
                tone: GlyphTone.connection,
                title: card.name,
                subtitle: card.canAutoRun
                    ? '${card.kindSummary} · 点按运行'
                    : '${card.kindSummary} · 仅查看',
                onTap: () async {
                  final handled = await runNfcCardWithFeedback(
                    context,
                    state,
                    card,
                  );
                  if (!handled && context.mounted) {
                    showPrismBanner(
                      context,
                      '「${card.name}」没有可自动跳转的内容，请到 NFC 页查看、复制摘要或设为手机模拟',
                      level: BannerLevel.info,
                    );
                  }
                },
              ),
            PrismTile(
              glyph: AppGlyphs.nfc,
              tone: GlyphTone.data,
              title: '全部卡片',
              subtitle: '${cards.length} 张 · 管理',
              onTap: () {
                triggerPrismHaptic(state.hapticFeedback);
                onSelectTab(1);
              },
            ),
          ],
        ),
      ],
    );
  }

  // ---------------- 地图预览 ----------------

  Widget _mapSection(BuildContext context, {required double height}) {
    if (!state.maps.ready) {
      final consent = state.maps.consent;
      final hasKey = state.maps.hasKey;
      return PrismGlassRow(
        glyph: AppGlyphs.map,
        tone: GlyphTone.connection,
        title: '启用高德真实地图',
        subtitle: !consent
            ? '先阅读并同意隐私说明'
            : (hasKey ? '正在启用地图' : '填写高德 Android SDK Key'),
        onTap: () async {
          // 与高德设置页共用同一套隐私同意表单；同意后再进入 Key 录入页。
          if (!consent) {
            final agreed = await requestMapConsent(context, state.maps);
            if (!agreed || !context.mounted || state.maps.ready) return;
          }
          await showAmapSettings(context, state.maps);
        },
      );
    }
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
              left: 10,
              bottom: 10,
              child: badgePill(
                glyph: state.showingTarget
                    ? AppGlyphs.homePin
                    : AppGlyphs.crosshair,
                label: state.showingTarget ? '模拟位置' : '真实位置',
                color: state.showingTarget ? cs.primary : cs.successFill,
              ),
            ),
            Positioned(
              right: 10,
              bottom: 10,
              child: badgePill(
                glyph: AppGlyphs.refresh,
                label: state.locatingReal ? '定位中…' : '刷新定位',
                color: cs.primary,
                onTap: e.running || state.locatingReal
                    ? null
                    : () async {
                        triggerPrismHaptic(state.hapticFeedback);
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

  String _heroTitle() {
    final e = state.engine;
    final m = state.displayMessage;
    if (state.starting) return '正在启动…';
    if (state.backgroundMockRunning) return '后台模拟运行中';
    if (e.running && e.userPaused) return '已暂停';
    if (state.waitingRouteStart) return '已在起点';
    if (e.running && e.fixedMode) return '定点模拟中';
    if (e.running) {
      if (e.closedRoute) return '${e.activityTitle}中 · ${e.laps} 圈';
      if (e.roundTrip) return '往返中 · ${e.reversing ? '返程' : '去程'}';
      return '${e.activityTitle}中';
    }
    if (m != null && m.isNotEmpty) return '待机';
    if (e.routeSize < 1) return '请先选择路线';
    return '准备就绪';
  }
}

class _BusyListenable implements ValueListenable<bool> {
  final AppState state;
  const _BusyListenable(this.state);

  @override
  bool get value => state.locatingReal || state.starting;

  @override
  void addListener(VoidCallback listener) => state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => state.removeListener(listener);
}

/// 360° 虚拟摇杆：定点模式下按设定速度移动，同时推进步频与步数。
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
  static const double _travel = _radius;

  @override
  void dispose() {
    _timer?.cancel();
    if (_dragging) widget.state.releaseJoystick();
    _nudgeTimer?.cancel();
    super.dispose();
  }

  void _update(Offset local) {
    const center = Offset(52, 52);
    final delta = local - center;
    final dist = delta.distance;
    final clamped = dist > _radius ? delta * (_radius / dist) : delta;
    if (!_dragging) {
      triggerPrismHaptic(widget.state.hapticFeedback, selection: false);
    }
    setState(() {
      _knob = clamped;
      _dragging = true;
    });
    _timer ??= Timer.periodic(const Duration(milliseconds: 220), (_) {
      final mag = (_knob.distance / _radius).clamp(0.0, 1.0);
      if (mag < 0.12) return;
      final bearing =
          (math.atan2(_knob.dx, -_knob.dy) * 180.0 / math.pi + 360.0) % 360.0;
      widget.state.applyJoystickStep(bearing, mag, dtSeconds: 0.22);
    });
  }

  void _release() {
    _timer?.cancel();
    _timer = null;
    widget.state.releaseJoystick();
    setState(() {
      _knob = Offset.zero;
      _dragging = false;
    });
  }

  void _nudge(int idx, double dNorth, double dEast) {
    triggerPrismHaptic(widget.state.hapticFeedback);
    setState(() => _lastNudge = idx);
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
        padding: const EdgeInsets.all(12),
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
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('拖动或点按微调', style: AppTextStyle.headline.of(context)),
                  const SizedBox(height: 3),
                  Text(
                    '拖动按设定速度移动并同步步频步数；点按步进 5 米。',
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
