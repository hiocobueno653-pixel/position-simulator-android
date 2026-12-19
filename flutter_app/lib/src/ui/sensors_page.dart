import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../state/app_state.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 传感器与计步预览页：原生 `LineChart` 实时步态波形 + 跨应用步数共享 + LSPosed 注入说明。
class SensorsPage extends StatelessWidget {
  final AppState state;
  const SensorsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      bar: buildPrismBar(
        title: '传感器与计步预览',
        rootPage: false,
        leading: prismBackButton(context),
      ),
      body: AppStateListener(
        state: state,
        builder: (context) {
          final cs = context.colorScheme;
          final m = state.motion;
          final e = state.engine;
          final a = m.acceleration;
          final r = m.rotationRate;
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
                          glyph: AppGlyphs.sensors,
                          tone: GlyphTone.settings,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '对外步数与步态波形',
                                style: AppTextStyle.headline.of(context),
                              ),
                              Text(
                                m.enabled
                                    ? '波形采样中 · ${m.profileTitle}'
                                    : '波形预览未开启 · 可在下方开关启用',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.caption1
                                    .of(context)
                                    .copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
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
                          value: e.effectiveCadence().toStringAsFixed(0),
                          unit: '步/分',
                        ),
                        PrismMetricTile(
                          label: '里程',
                          value: e.totalDistance.toStringAsFixed(0),
                          unit: '米',
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Surface(
                      color: SurfaceLevel.block.colorOf(cs),
                      shape: AppShape.lg,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  '合成加速度幅值波形',
                                  style: AppTextStyle.caption1
                                      .of(context, emphasized: true)
                                      .copyWith(color: cs.onSurfaceVariant),
                                ),
                                const Spacer(),
                                Text(
                                  '步长 ${e.strideLength().toStringAsFixed(2)} 米',
                                  style: AppTextStyle.caption2
                                      .of(context)
                                      .copyWith(
                                        color: cs.onSurfaceVariant,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            SizedBox(
                              height: 76,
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
                    ),
                  ],
                ),
              ),
              generateSection(
                title: '步频模拟 · 跨应用步数共享',
                footer:
                    'Health Connect 是 Android 官方跨应用健康数据平台，其他应用获授权后可读取这里的 StepsRecord。\n'
                    '也可读取 content://com.positionsimulator.steps/current（列：steps、cadence、distance_m、running、updated_at），'
                    '运行中每 1 秒发出 com.positionsimulator.STEP_SNAPSHOT 广播。',
                items: [
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.speed,
                      tone: GlyphTone.data,
                    ),
                    title: '写入 Health Connect 步数',
                    subtitle: switch (state.healthStatus) {
                      3 =>
                        state.healthGranted
                            ? '已授权 · 其他应用可读取 StepsRecord'
                            : '可用但未授权 · 点按下方授权',
                      2 => 'Health Connect 需要更新后才能使用',
                      _ => '此设备未安装 Health Connect（Android 14+ 已内置）',
                    },
                    trailing: Switch(
                      value: state.healthWrite,
                      onChanged: (v) {
                        triggerPrismHaptic(state);
                        state.setHealthWrite(v);
                        if (v && !state.healthGranted) {
                          state.requestHealthPermission();
                        }
                      },
                    ),
                  ),
                  PrismRowCard(
                    title: '授权 Health Connect 步数权限',
                    subtitle:
                        '授予写入 StepsRecord 权限（Android 14+ 系统内置 Health Connect）',
                    showChevron: true,
                    onPressed: state.requestHealthPermission,
                  ),
                  PrismRowCard(
                    title: '复制跨应用读取入口',
                    subtitle: 'content://com.positionsimulator.steps/current · STEP_SNAPSHOT',
                    showChevron: true,
                    onPressed: () {
                      Clipboard.setData(
                        const ClipboardData(
                          text: 'content://com.positionsimulator.steps/current\ncom.positionsimulator.STEP_SNAPSHOT',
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
                title: 'LSPosed 步频传感器注入',
                footer:
                    '本 APK 内置 LSPosed 模块 com.positionsimulator.StepSensorHook（assets/xposed_init）。'
                    '在 LSPosed 模块列表启用「位置模拟」，作用域勾选目标校园跑 App，强制停止并重开目标 App 后即可生效。',
                items: [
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
                        Text('如何生效', style: AppTextStyle.headline.of(context)),
                        const SizedBox(height: 6),
                        Text(
                          '1. 在 LSPosed 中启用「位置模拟」并将目标 App 加入作用域\n'
                          '2. 目标 App 注册加速度计时，模块按当前步频输出正弦步态波形\n'
                          '3. 同步按步频合成 STEP_DETECTOR / STEP_COUNTER 事件\n'
                          '4. 实时数据来自 content://com.positionsimulator.steps/current',
                          style: AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              generateSection(
                title: '预览设置',
                footer: '以下为应用内传感器波形预览，不写入系统 SensorManager（Android 不允许普通应用直接改硬件传感器）；对外共享请用上方通道。',
                items: [
                  PrismRowCard(
                    title: '启用传感器模拟预览',
                    trailing: Switch(
                      value: m.enabled,
                      onChanged: (v) {
                        triggerPrismHaptic(state);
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
                              triggerPrismHaptic(state);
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
                    '步频设定 ${e.cadence.toStringAsFixed(0)} 步/分 · 实际 ${e.effectiveCadence().toStringAsFixed(0)} 步/分 · 步长 ${e.strideLength().toStringAsFixed(2)} 米',
                items: [
                  PrismGroupedCard(
                    padding: EdgeInsets.all(context.listInsets.leading),
                    child: Column(
                      children: [
                        _axisRow(context, '加速度', a),
                        const SizedBox(height: 12),
                        _axisRow(context, '旋转率', r),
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
          );
        },
      ),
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
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(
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
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(
                color: cs.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
        ),
      ),
    ],
  );
}
