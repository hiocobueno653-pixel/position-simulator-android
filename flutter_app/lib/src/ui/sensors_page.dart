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
        leading: prismBackButton(context),
      ),
      body: ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final m = state.motion;
          final a = m.acceleration;
          final r = m.rotationRate;
          return CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  (FloatingBarScope.of(context) ?? 0) + 6,
                  16,
                  MediaQuery.paddingOf(context).bottom + 24,
                ),
                sliver: SliverList.list(
                  children: [
                    generateSection(
                      title: '预览设置',
                      footer:
                          '传感器与计步是应用内预览，不会修改系统或其它应用的 SensorManager 数据。',
                      items: [
                        Card(
                          inert: true,
                          child: ListRow(
                            title: const Text('启用传感器模拟预览'),
                            trailing: Switch(
                              value: m.enabled,
                              onChanged: (v) {
                                triggerPrismHaptic(state);
                                m.enabled = v;
                                state.touch();
                              },
                            ),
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
                        PrismRowCard(
                          title: '已派发',
                          valueText: '${m.pulseCount} 组',
                        ),
                      ],
                    ),
                    generateSection(
                      title: 'DeviceMotion / 陀螺仪 / 加速度计',
                      footer:
                          '步频设定 ${state.engine.cadence.toStringAsFixed(0)} 步/分 · 实际 ${state.engine.effectiveCadence().toStringAsFixed(0)} 步/分 · 步长 ${state.engine.strideLength().toStringAsFixed(2)} 米',
                      items: [
                        Card(
                          inert: true,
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
                ),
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
