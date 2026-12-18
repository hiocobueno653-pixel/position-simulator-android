import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'theme.dart';

class SensorsPage extends StatelessWidget {
  final AppState state;
  const SensorsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final m = state.motion;
    final a = m.acceleration;
    final r = m.rotationRate;
    return Scaffold(
      backgroundColor: Palette.bg,
      body: CupertinoPageScaffold(
        backgroundColor: Palette.bg,
        navigationBar: const CupertinoNavigationBar(
          previousPageTitle: '设置',
          middle: Text('传感器与计步预览'),
        ),
        child: AnimatedBuilder(
          animation: state,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(0, 0, 0, 40),
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            children: [
              IosGroupedSection(
                header: '预览设置',
                footer: '传感器与计步是应用内预览，不会修改系统或其它应用的 SensorManager 数据。',
                children: [
                  IosListRow(
                    title: '启用传感器模拟预览',
                    trailing: IosSwitch(
                      value: m.enabled,
                      onChanged: (v) {
                        m.enabled = v;
                        state.touch();
                      },
                    ),
                  ),
                  IosListRow(
                    title: '幅度档位',
                    value: m.profileTitle,
                    showChevron: true,
                    onTap: () {
                      m.profile = (m.profile + 1) % 4;
                      state.touch();
                    },
                  ),
                  IosListRow(
                    title: '已派发',
                    value: '${m.pulseCount} 组',
                  ),
                ],
              ),
              IosGroupedSection(
                header: 'DeviceMotion / 陀螺仪 / 加速度计',
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Column(
                      children: [
                        _axisRow('加速度', a),
                        const Divider(height: 20),
                        _axisRow('旋转率', r),
                        const Divider(height: 20),
                        _vectorRow('重力', m.gravity),
                        const Divider(height: 20),
                        _vectorRow('磁场', m.magneticField),
                        const Divider(height: 20),
                        _vectorRow('姿态', m.attitude),
                      ],
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
                child: Text(
                  '步频设定 ${state.engine.cadence.toStringAsFixed(0)} 步/分 · 实际 ${state.engine.effectiveCadence().toStringAsFixed(0)} 步/分 · 步长 ${state.engine.strideLength().toStringAsFixed(2)} 米',
                  style: IosText.footnote,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _axisRow(String label, List<double> v) => Row(
    children: [
      SizedBox(
        width: 62,
        child: Text(label, style: IosText.footnote),
      ),
      Expanded(child: _axis('X', v[0], Palette.error)),
      Expanded(child: _axis('Y', v[1], Palette.ok)),
      Expanded(child: _axis('Z', v[2], Palette.primary)),
    ],
  );

  Widget _axis(String name, double value, Color color) => Column(
    children: [
      Text(
        name,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
      Text(
        value.toStringAsFixed(3),
        maxLines: 1,
        overflow: TextOverflow.fade,
        softWrap: false,
        style: const TextStyle(
          fontSize: 12,
          fontFamily: 'monospace',
          color: Palette.ink,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );

  Widget _vectorRow(String label, List<double> v) => Row(
    children: [
      SizedBox(
        width: 62,
        child: Text(label, style: IosText.footnote),
      ),
      Expanded(
        child: Text(
          v.map((x) => x.toStringAsFixed(3)).join('  /  '),
          maxLines: 1,
          overflow: TextOverflow.fade,
          softWrap: false,
          textAlign: TextAlign.end,
          style: const TextStyle(
            fontSize: 12,
            fontFamily: 'monospace',
            color: Palette.ink,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    ],
  );
}
