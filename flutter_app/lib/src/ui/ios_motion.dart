import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// iOS 风格动画时长常量（参照 UIKit / SwiftUI 默认节奏）。
class IosDurations {
  static const Duration instant = Duration(milliseconds: 120);
  static const Duration quick = Duration(milliseconds: 220);
  static const Duration medium = Duration(milliseconds: 360);
  static const Duration slow = Duration(milliseconds: 560);
  static const Duration ripple = Duration(milliseconds: 680);
  static const Duration droplet = Duration(milliseconds: 900);
}

/// 解析阻尼弹簧曲线：模拟 UIKit `UISpringTimingParameters` 的
/// 欠阻尼 / 临界阻尼二阶系统，使过渡带有自然的回弹与收尾。
class SpringCurve extends Curve {
  final double stiffness;
  final double damping;
  final double mass;

  const SpringCurve({
    this.stiffness = 300,
    this.damping = 28,
    this.mass = 1,
  });

  double get _w0 => math.sqrt(stiffness / mass);

  double get _zeta => damping / (2 * math.sqrt(stiffness * mass));

  @override
  double transformInternal(double t) {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    final w0 = _w0;
    final zeta = _zeta;
    // 使 99.9% 稳定下来的时间，映射到曲线 0..1 时长。
    final settle = math.log(1000) / (zeta * w0);
    final time = t * settle;
    if (zeta < 1) {
      final wd = w0 * math.sqrt(1 - zeta * zeta);
      final env = math.exp(-zeta * w0 * time);
      return 1 - env * (math.cos(wd * time) + (zeta * w0 / wd) * math.sin(wd * time));
    }
    if (zeta == 1) {
      final env = math.exp(-w0 * time);
      return 1 - env * (1 + w0 * time);
    }
    final root = w0 * math.sqrt(zeta * zeta - 1);
    final a = -zeta * w0 + root;
    final b = -zeta * w0 - root;
    final c2 = -a / (b - a);
    final c1 = 1 - c2;
    return 1 - (c1 * math.exp(a * time) + c2 * math.exp(b * time));
  }
}

/// 常用弹簧与时长，覆盖 iOS 的轻快、弹性、水滴回弹等动效。
class IosMotion {
  static const Curve snappy = SpringCurve(stiffness: 520, damping: 36);
  static const Curve standard = SpringCurve(stiffness: 300, damping: 28);
  static const Curve bouncy = SpringCurve(stiffness: 380, damping: 21);
  static const Curve fluid = SpringCurve(stiffness: 180, damping: 18);
  static const Curve droplet = SpringCurve(stiffness: 420, damping: 14);
  static const Curve gentle = SpringCurve(stiffness: 140, damping: 20);

  static const Duration tab = Duration(milliseconds: 520);
  static const Duration sheet = Duration(milliseconds: 420);
  static const Duration dialog = Duration(milliseconds: 260);
}

/// 是否应遵守系统“减少动画”设置。
bool reduceMotionOf(BuildContext context) {
  final mq = MediaQuery.maybeOf(context);
  return mq?.disableAnimations ?? false;
}
