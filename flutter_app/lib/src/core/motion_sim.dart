import 'dart:math' as math;

/// 应用内传感器数值预览（不修改系统 SensorManager 数据）。
class MotionSimulator {
  bool enabled = false;
  int profile = 0; // 0 自然摆臂 1 平稳固定 2 手持晃动 3 自动
  double phase = 0;
  int pulseCount = 0;
  double _lastSpeed = 0;

  static const profileNames = [
    '自然摆臂（手拿 / 裤兜）',
    '平稳固定（臂包 / 腰包）',
    '手持晃动（边走边刷）',
    '自动判断（按配速自己选）',
  ];

  String get profileTitle => profileNames[profile.clamp(0, 3)];

  double _amp() {
    switch (profile.clamp(0, 3)) {
      case 0:
        return 0.16;
      case 1:
        return 0.045;
      case 2:
        return 0.32;
      default:
        // 自动档按当前速度动态匹配摆幅
        if (_lastSpeed <= 0.05) return 0.015;
        if (_lastSpeed < 1.8) return 0.11;
        if (_lastSpeed < 4.5) return 0.20;
        return 0.28;
    }
  }

  void tick(double dt, double cadence, {double? speed}) {
    if (!enabled) return;
    if (!dt.isFinite || dt <= 0 || !cadence.isFinite || cadence < 0) return;
    if (speed != null && speed.isFinite) _lastSpeed = speed.clamp(0.0, 50.0);
    phase += dt * (cadence / 60.0) * 2 * math.pi;
    if (phase > 2 * math.pi) phase %= 2 * math.pi;
    pulseCount++;
  }

  List<double> get acceleration {
    final a = _amp();
    return [
      a * math.sin(phase),
      a * 0.6 * math.cos(phase * 2),
      a * 0.8 * math.sin(phase * 0.5),
    ];
  }

  List<double> get rotationRate {
    final a = _amp();
    return [
      a * 0.3 * math.sin(phase),
      a * 0.5 * math.cos(phase),
      0.05 + a * 0.8 * math.sin(phase * 0.5),
    ];
  }

  List<double> get gravity => const [0.0, -0.35, -0.94];
  List<double> get magneticField => [18.0 + math.sin(phase) * 1.5, -0.6, -43.0];
  List<double> get attitude => [
    0.03 * math.sin(phase),
    0.02 * math.cos(phase),
    0.01 * math.sin(phase * 0.5),
  ];
}
