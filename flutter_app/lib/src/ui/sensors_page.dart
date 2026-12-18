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
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('传感器数值预览')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Android 不提供普通应用伪造系统硬件传感器的接口。这里的加速度计、陀螺仪和踏频／步频数值只供本应用预览。',
                    style: TextStyle(fontSize: 12, color: Palette.muted),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('启用传感器模拟预览'),
                    value: m.enabled,
                    onChanged: (v) {
                      m.enabled = v;
                      state.touch();
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('幅度档位'),
                    subtitle: Text(m.profileTitle),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      m.profile = (m.profile + 1) % 4;
                      state.touch();
                    },
                  ),
                  Text(
                    '已派发 ${m.pulseCount} 组',
                    style: const TextStyle(fontSize: 12, color: Palette.muted),
                  ),
                ],
              ),
            ),
            const SectionTitle('DeviceMotion / 陀螺仪 / 加速度计'),
            GlassCard(
              child: Text(
                '加速度  x=${a[0].toStringAsFixed(3)}  y=${a[1].toStringAsFixed(3)}  z=${a[2].toStringAsFixed(3)}\n'
                '旋转率  x=${r[0].toStringAsFixed(3)}  y=${r[1].toStringAsFixed(3)}  z=${r[2].toStringAsFixed(3)}\n'
                '重力    ${m.gravity.map((x) => x.toStringAsFixed(2)).join(' / ')}\n'
                '磁场    ${m.magneticField.map((x) => x.toStringAsFixed(1)).join(' / ')}\n'
                '姿态    roll=${m.attitude[0].toStringAsFixed(3)} pitch=${m.attitude[1].toStringAsFixed(3)} yaw=${m.attitude[2].toStringAsFixed(3)}',
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              state.engine.activityMode == 'cycle'
                  ? '踏频设定 ${state.engine.cadence.toStringAsFixed(0)} 转/分 · 当前 ${state.engine.effectiveCadence().toStringAsFixed(0)} 转/分'
                  : '步频设定 ${state.engine.cadence.toStringAsFixed(0)} 步/分 · 实际 ${state.engine.effectiveCadence().toStringAsFixed(0)} 步/分 · 步长 ${state.engine.strideLength().toStringAsFixed(2)} 米',
              style: const TextStyle(fontSize: 12, color: Palette.muted),
            ),
          ],
        ),
      ),
    );
  }
}
