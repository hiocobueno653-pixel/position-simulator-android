import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/engine.dart';
import '../core/models.dart';
import '../state/app_state.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';
import 'sensors_page.dart';

/// 二级页：运动参数配置（`ConnectedButtonGroup` 速度预设、原生带气泡滑块、步频、循环次数与路线模式）。
/// 滑块拖动采用本地 setState，避免高频后台 tick 引发滑块闪动。
class MotionSettingsPage extends StatefulWidget {
  final AppState state;
  const MotionSettingsPage({super.key, required this.state});

  @override
  State<MotionSettingsPage> createState() => _MotionSettingsPageState();
}

class _MotionSettingsPageState extends State<MotionSettingsPage> {
  AppState get state => widget.state;

  void _redraw() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final e = state.engine;
    return PrismScaffold(
      bar: buildPrismBar(
        title: '运动参数',
        rootPage: false,
        leading: prismBackButton(context),
      ),
      body: PrismScrollBody(
        startsWithSection: true,
        includeDockInset: false,
        children: [
          generateSection(
            title: '速度与步频',
            atTop: true,
            items: [_speedBlock(context), _cadenceBlock(context)],
          ),
          generateSection(
            title: '路线与循环方式',
            items: [
              _routeModeBlock(context),
              _loopStepper(context),
              PrismRowCard(
                title: '定点模式',
                subtitle: e.fixedMode
                    ? '仅保持起点定位'
                    : '先模拟起点，再开始路线',
                trailing: Switch(
                  value: e.fixedMode,
                  onChanged: e.running
                      ? null
                      : (v) {
                          triggerPrismHaptic(state.hapticFeedback);
                          e.fixedMode = v;
                          state.saveSettings();
                          state.touch();
                          _redraw();
                        },
                ),
              ),
            ],
          ),
          generateSection(
            title: '扩展预览',
            last: true,
            footer: '步频与步数共享见「步频与计步」。',
            items: [
              PrismRowCard(
                leading: const GlyphBadge(
                  glyph: AppGlyphs.sensors,
                  tone: GlyphTone.settings,
                ),
                title: '步频与计步',
                subtitle: state.motion.enabled
                    ? '已开启 · ${state.motion.profileTitle}'
                    : '波形与步数共享',
                showChevron: true,
                onPressed: () async {
                  await pushPrismPage(context, SensorsPage(state: state));
                  _redraw();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _speedBlock(BuildContext context) {
    final e = state.engine;
    final cs = context.colorScheme;
    final activePreset = state.activeSpeedPreset;
    final presets = SpeedPreset.all;
    return PrismGroupedCard(
      padding: EdgeInsets.fromLTRB(
        context.listInsets.leading,
        14,
        context.listInsets.leading,
        12,
      ),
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
          const SizedBox(height: 12),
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
                      _redraw();
                    },
                    builder: (fg) => SizedBox(
                      height: 40,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            presets[i].label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.caption1
                                .of(context, emphasized: true)
                                .copyWith(color: fg),
                          ),
                          Text(
                            '${presets[i].speedKmh.toStringAsFixed(0)}k',
                            maxLines: 1,
                            style: AppTextStyle.caption2
                                .of(context)
                                .copyWith(
                                  color: fg.withValues(alpha: 0.8),
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Slider(
            value: e.speed.clamp(0.5, 20.0),
            min: 0.5,
            max: 20.0,
            label: AppState.fmtSpeedKmh(e.speed),
            onChanged: (v) {
              e.speed = v;
              _redraw();
            },
            onChangeEnd: (_) {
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
                    .copyWith(
                      color: cs.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
              const Spacer(),
              Text(
                AppState.fmtSpeedKmh(e.speed),
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(
                      color: cs.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ],
          ),
          if (e.activityMode == 'run' && e.closedRoute) ...[
            const SizedBox(height: 8),
            Text(
              '闭合路线自动自然变速',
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
    return PrismGroupedCard(
      padding: EdgeInsets.fromLTRB(
        context.listInsets.leading,
        12,
        context.listInsets.leading,
        12,
      ),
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
                child: ListenableBuilder(
                  listenable: state,
                  builder: (context, _) => Text(
                    e.cadenceAdvice(),
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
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
            label: e.cadence.toStringAsFixed(0),
            onChanged: (v) {
              e.cadence = v;
              _redraw();
            },
            onChangeEnd: (_) {
              state.saveSettings();
              state.touch();
            },
          ),
          ListenableBuilder(
            listenable: state,
            builder: (context, _) => Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    '设定 ${e.cadence.toStringAsFixed(0)} · 实时 ${e.effectiveCadence().toStringAsFixed(0)} ${e.activityMode == 'cycle' ? '转/分' : '步/分'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(
                          color: cs.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '最低 100 步/分',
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
          ),
        ],
      ),
    );
  }

  Widget _routeModeBlock(BuildContext context) {
    final e = state.engine;
    final cs = context.colorScheme;
    return PrismGroupedCard(
      padding: EdgeInsets.fromLTRB(
        context.listInsets.leading,
        12,
        context.listInsets.leading,
        12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('路线模式', style: AppTextStyle.headline.of(context)),
              const Spacer(),
              Text(
                e.routeMode.title,
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(
              vertical: segmentedControlOverhangY / 2,
            ),
            child: SegmentedControl<RouteMode>(
              segments: const [
                (RouteMode.closedLoop, '闭合循环'),
                (RouteMode.oneWay, '单程路线'),
                (RouteMode.pingPong, '往返折返'),
              ],
              value: e.routeMode,
              onChanged: (mode) {
                if (e.running) {
                  showPrismBanner(
                    context,
                    '请先停止模拟再切换路线模式',
                    level: BannerLevel.warning,
                  );
                  return;
                }
                triggerPrismHaptic(state.hapticFeedback);
                e.routeMode = mode;
                state.saveSettings();
                state.touch();
                _redraw();
              },
            ),
          ),
          const SizedBox(height: 6),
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

  Widget _loopStepper(BuildContext context) {
    final e = state.engine;
    final cs = context.colorScheme;
    return PrismRowCard(
      title: '循环次数',
      subtitle: e.loopCount == 0 ? '无限循环' : '跑满设定次数停止',
      trailing: TonalButtonGroup(
        size: TonalButtonSize.compact,
        children: [
          IconButton(
            tooltip: '减少',
            onPressed: () {
              triggerPrismHaptic(state.hapticFeedback);
              if (e.loopCount > 0) e.loopCount--;
              state.saveSettings();
              state.touch();
              _redraw();
            },
            icon: GlyphIcon(AppGlyphs.minus, size: 17, color: cs.onSurface),
          ),
          SizedBox(
            width: 52,
            child: Center(
              child: Text(
                e.loopCount == 0 ? '无限' : '${e.loopCount} 次',
                style: AppTextStyle.subheadline
                    .of(context, emphasized: true)
                    .copyWith(
                      color: cs.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ),
          ),
          IconButton(
            tooltip: '增加',
            onPressed: () {
              triggerPrismHaptic(state.hapticFeedback);
              e.loopCount++;
              state.saveSettings();
              state.touch();
              _redraw();
            },
            icon: GlyphIcon(AppGlyphs.add, size: 17, color: cs.onSurface),
          ),
        ],
      ),
    );
  }
}
