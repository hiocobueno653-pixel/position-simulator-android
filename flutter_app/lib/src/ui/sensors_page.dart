import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../state/app_state.dart';
import 'prism_kit.dart';

/// 传感器与计步预览页（纯 `prism_ui`）。
class SensorsPage extends StatelessWidget {
  final AppState state;
  const SensorsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return PrismScaffold(
      bar: buildPrismBar(
        title: '传感器与计步预览',
        rootPage: false,
        leading: prismBackButton(context),
      ),
      body: ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final m = state.motion;
          final a = m.acceleration;
          final r = m.rotationRate;
          return PrismScrollBody(
            startsWithSection: true,
            includeDockInset: false,
            children: [
              generateSection(
                title: '步频模拟 · 跨应用步数共享',
                footer:
                    'Health Connect 是 Android 官方跨应用健康数据平台，其他应用获授权后可读取这里的 StepsRecord。\n'
                    '也可读取 content://com.positionsimulator.steps/current（列：steps、cadence、distance_m、running、updated_at），'
                    '运行中每 1 秒发出 com.positionsimulator.STEP_SNAPSHOT 广播。',
                items: [
                  PrismGroupedCard(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '对外步数快照',
                                style: AppTextStyle.headline.of(context),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '累计 ${state.engine.totalStepsIntValue()} 步 · 当前步频 ${state.engine.effectiveCadence().toStringAsFixed(0)} 步/分 · ${state.engine.totalDistance.toStringAsFixed(0)} 米',
                                style: AppTextStyle.caption1
                                    .of(context)
                                    .copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  PrismRowCard(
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
                    title: '其他应用读取入口',
                    subtitle: 'ContentProvider: content://com.positionsimulator.steps/current · 广播: com.positionsimulator.STEP_SNAPSHOT',
                  ),
                ],
              ),
              generateSection(
                title: '预览设置',
                footer: '以下为应用内传感器波形预览，不写入系统 SensorManager（Android 不允许普通应用直接改硬件传感器）；对外共享请用上方的跨应用通道。',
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
                  PrismRowCard(
                    title: '幅度档位',
                    valueText: m.profileTitle,
                    showChevron: true,
                    onPressed: () {
                      triggerPrismHaptic(state);
                      m.profile = (m.profile + 1) % 4;
                      state.touch();
                    },
                  ),
                  PrismRowCard(title: '已派发', valueText: '${m.pulseCount} 组'),
                ],
              ),
              generateSection(
                title: 'DeviceMotion / 陀螺仪 / 加速度计',
                footer:
                    '步频设定 ${state.engine.cadence.toStringAsFixed(0)} 步/分 · 实际 ${state.engine.effectiveCadence().toStringAsFixed(0)} 步/分 · 步长 ${state.engine.strideLength().toStringAsFixed(2)} 米',
                items: [
                  PrismGroupedCard(
                    padding: const EdgeInsets.all(16),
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
