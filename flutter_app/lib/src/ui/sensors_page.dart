import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../state/app_state.dart';
import 'app_state_listener.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 二级页「步频与计步」：前台呈现步频统计与跨应用步数共享；
/// 应用内步态波形与实时传感器读数收进「步态波形与实时读数」抽屉。
class SensorsPage extends StatelessWidget {
  final AppState state;
  const SensorsPage({super.key, required this.state});

  Future<void> _requestHealthPermission(BuildContext context) async {
    triggerPrismHaptic(state.hapticFeedback);
    final res = await state.requestHealthPermission();
    if (!context.mounted) return;
    if (res['ok'] != true) {
      showPrismBanner(
        context,
        '${res['error'] ?? '无法打开 Health Connect 授权页面'}',
        level: BannerLevel.warning,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      bar: buildPrismBar(
        title: '步频与计步',
        rootPage: false,
        leading: prismBackButton(context),
      ),
      body: AppStateListener(
        state: state,
        builder: (context) {
          final cs = context.colorScheme;
          final e = state.engine;
          final m = state.motion;
          return PrismScrollBody(
            includeDockInset: false,
            children: [
              Card(
                inert: true,
                radius: AppCorner.xl,
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const GlyphBadge(
                          glyph: AppGlyphs.speed,
                          tone: GlyphTone.connection,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '步频模拟',
                                style: AppTextStyle.headline.of(context),
                              ),
                              Text(
                                e.running
                                    ? '运行中 · 当前${e.activityMode == 'cycle' ? '踏频' : '步频'} ${e.effectiveCadence().toStringAsFixed(0)} ${e.activityMode == 'cycle' ? '转/分' : '步/分'}'
                                    : '运行中按步频产生步数',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.caption1
                                    .of(context)
                                    .copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        TonalChip(
                          label: e.running ? '运行中' : '待机',
                          color: e.running
                              ? cs.successContainer
                              : cs.surfaceContainerHighest,
                          foregroundColor: e.running
                              ? cs.onSuccessContainer
                              : cs.onSurfaceVariant,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    PrismMetricTray(
                      tiles: [
                        PrismMetricTile(
                          label: '累计步数',
                          value: '${e.totalStepsIntValue()}',
                          unit: '步',
                        ),
                        PrismMetricTile(
                          label: '当前步频',
                          value: e.running && !e.userPaused
                              ? e.effectiveCadence().toStringAsFixed(0)
                              : '0',
                          unit: '步/分',
                        ),
                        PrismMetricTile(
                          label: '里程',
                          value: e.totalDistance.toStringAsFixed(0),
                          unit: '米',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              generateSection(
                title: '跨应用步数共享',
                footer: '同时写入步数与步频到 Health Connect；后台受限时回到前台自动补写。',
                items: [
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.haptic,
                      tone: GlyphTone.data,
                    ),
                    title: '写入 Health Connect 步数',
                    subtitle: switch (state.healthStatus) {
                      3 => !state.healthGranted
                          ? '未授权'
                          : !state.healthWrite
                          ? '已授权 · 开关未开启'
                          : state.healthLastError != null
                          ? state.healthLastError!
                          : state.healthPendingSteps > 0
                          ? '已写入 ${state.healthWrittenSteps} 步 · 待补写 ${state.healthPendingSteps} 步'
                          : state.healthWrittenSteps > 0
                          ? '已开启 · 本次已写入 ${state.healthWrittenSteps} 步'
                          : '已授权 · 运行路线时自动写入',
                      2 => '需要更新 Health Connect',
                      _ => '未安装 Health Connect',
                    },
                    subtitleColor: state.healthLastError != null
                        ? cs.warning
                        : (state.healthGranted && state.healthWrite
                              ? cs.success
                              : null),
                    trailing: Switch(
                      value: state.healthWrite,
                      onChanged: (v) {
                        triggerPrismHaptic(state.hapticFeedback);
                        state.setHealthWrite(v);
                        if (v && !state.healthGranted) {
                          _requestHealthPermission(context);
                        }
                      },
                    ),
                  ),
                  PrismRowCard(
                    title: '授权 Health Connect 步数权限',
                    subtitle: state.healthGranted ? '已授权' : '点按前往授权写入步数',
                    subtitleColor: state.healthGranted ? cs.success : null,
                    showChevron: true,
                    onPressed: () => _requestHealthPermission(context),
                  ),
                  if (state.healthGranted)
                    PrismRowCard(
                      title: '测试写入步数与步频',
                      subtitle: '立即写入 10 步并核验健康连接通道',
                      showChevron: true,
                      onPressed: () async {
                        triggerPrismHaptic(state.hapticFeedback);
                        final res = await state.testHealthWrite();
                        if (!context.mounted) return;
                        showPrismBanner(
                          context,
                          res['ok'] == true
                              ? '已写入 10 步与步频记录，可在「健康连接」中查看'
                              : '${res['error'] ?? '写入失败'}',
                          level: res['ok'] == true
                              ? BannerLevel.success
                              : BannerLevel.warning,
                        );
                      },
                    ),
                  PrismRowCard(
                    title: '复制跨应用读取入口',
                    subtitle: 'ContentProvider 与广播',
                    showChevron: true,
                    onPressed: () {
                      Clipboard.setData(
                        const ClipboardData(
                          text:
                              'content://com.wayspace.steps/current\ncom.wayspace.STEP_SNAPSHOT',
                        ),
                      );
                      showPrismBanner(
                        context,
                        '已复制 ContentProvider URI 与广播名',
                        level: BannerLevel.success,
                      );
                    },
                  ),
                ],
              ),
              generateSection(
                title: '预览',
                last: true,
                items: [
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.sensors,
                      tone: GlyphTone.settings,
                    ),
                    title: '步态波形与实时读数',
                    subtitle: m.enabled ? '已开启 · ${m.profileTitle}' : '波形与实时读数',
                    showChevron: true,
                    onPressed: () => _showWaveSheet(context),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  void _showWaveSheet(BuildContext context) {
    showTallFormSheet<void>(
      context: context,
      builder: (ctx) => PrismScaffold(
        bar: buildPrismSheetBar(
          title: '步态波形与实时读数',
          actions: [prismCloseButton(ctx)],
        ),
        body: _WaveSheet(state: state),
      ),
    );
  }
}

class _WaveSheet extends StatelessWidget {
  final AppState state;
  const _WaveSheet({required this.state});

  @override
  Widget build(BuildContext context) {
    return AppStateListener(
      state: state,
      builder: (context) {
        final cs = context.colorScheme;
        final m = state.motion;
        final e = state.engine;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            context.listInsets.margin,
            sheetBodyTopPadding(context),
            context.listInsets.margin,
            MediaQuery.paddingOf(context).bottom + 24,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                inert: true,
                radius: AppCorner.xl,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            m.enabled
                                ? '合成加速度幅值 · ${m.profileTitle}'
                                : '波形预览未开启',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.caption1
                                .of(context, emphasized: true)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '步长 ${e.strideLength().toStringAsFixed(2)} 米',
                          style: AppTextStyle.caption2.of(context).copyWith(
                            color: cs.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 96,
                      child: LineChart(
                        values: state.sensorWaveSamples,
                        revision: state.sensorWaveRevision,
                        capacity: 36,
                        minScale: 0.35,
                        color: m.enabled ? cs.primary : cs.outline,
                        baselineRatio: 0.92,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              generateSection(
                title: '预览设置',
                items: [
                  PrismRowCard(
                    title: '启用传感器模拟预览',
                    subtitle: '仅应用内预览',
                    trailing: Switch(
                      value: m.enabled,
                      onChanged: (v) {
                        triggerPrismHaptic(state.hapticFeedback);
                        m.enabled = v;
                        state.touch();
                      },
                    ),
                  ),
                  PrismGroupedCard(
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
                            Text(
                              '幅度档位',
                              style: AppTextStyle.headline.of(context),
                            ),
                            const Spacer(),
                            Flexible(
                              child: Text(
                                m.profileTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.caption1
                                    .of(context)
                                    .copyWith(color: cs.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: segmentedControlOverhangY / 2,
                          ),
                          child: SegmentedControl<int>(
                            segments: const [
                              (0, '自然'),
                              (1, '平稳'),
                              (2, '晃动'),
                              (3, '自动'),
                            ],
                            value: m.profile.clamp(0, 3),
                            onChanged: (v) {
                              triggerPrismHaptic(state.hapticFeedback);
                              m.profile = v;
                              state.touch();
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  PrismRowCard(title: '已派发采样', valueText: '${m.pulseCount} 组'),
                ],
              ),
              generateSection(
                title: '实时向量读数',
                last: true,
                footer:
                    '设定 ${e.cadence.toStringAsFixed(0)} · 实际 ${e.effectiveCadence().toStringAsFixed(0)} 步/分 · 步长 ${e.strideLength().toStringAsFixed(2)} 米',
                items: [
                  PrismGroupedCard(
                    padding: EdgeInsets.all(context.listInsets.leading),
                    child: Column(
                      children: [
                        _axisRow(context, '加速度', m.acceleration),
                        const SizedBox(height: 12),
                        _axisRow(context, '旋转率', m.rotationRate),
                        const SizedBox(height: 12),
                        _vectorRow(context, '重力', m.gravity, cs),
                        const SizedBox(height: 10),
                        _vectorRow(context, '磁场', m.magneticField, cs),
                        const SizedBox(height: 10),
                        _vectorRow(context, '姿态', m.attitude, cs),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _axisRow(BuildContext context, String label, List<double> v) {
    final cs = context.colorScheme;
    return Row(
      children: [
        SizedBox(
          width: 58,
          child: Text(
            label,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
          ),
        ),
        Expanded(child: _axis(context, 'X', v[0], cs.destructive)),
        Expanded(child: _axis(context, 'Y', v[1], cs.success)),
        Expanded(child: _axis(context, 'Z', v[2], cs.primary)),
      ],
    );
  }

  Widget _axis(BuildContext context, String name, double value, Color color) {
    final cs = context.colorScheme;
    return Column(
      children: [
        Text(
          name,
          style: AppTextStyle.caption2
              .of(context, emphasized: true)
              .copyWith(color: color),
        ),
        Text(
          value.toStringAsFixed(3),
          maxLines: 1,
          overflow: TextOverflow.fade,
          softWrap: false,
          style: AppTextStyle.caption1.of(context).copyWith(
            color: cs.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _vectorRow(
    BuildContext context,
    String label,
    List<double> v,
    ColorScheme cs,
  ) => Row(
    children: [
      SizedBox(
        width: 58,
        child: Text(
          label,
          style: AppTextStyle.footnote
              .of(context)
              .copyWith(color: cs.onSurfaceVariant),
        ),
      ),
      Expanded(
        child: Text(
          v.map((x) => x.toStringAsFixed(3)).join('  /  '),
          maxLines: 1,
          overflow: TextOverflow.fade,
          softWrap: false,
          textAlign: TextAlign.end,
          style: AppTextStyle.caption1.of(context).copyWith(
            color: cs.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    ],
  );
}
