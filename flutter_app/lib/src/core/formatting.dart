import 'dart:math' as math;

/// 展示层通用格式化（纯 Dart，不依赖 Flutter）。
/// 状态层与界面层共用同一套文案格式，避免格式化逻辑散落在各页面。
class Formats {
  const Formats._();

  static String duration(int seconds) {
    final safe = math.max(0, seconds);
    final h = safe ~/ 3600;
    final m = (safe % 3600) ~/ 60;
    final s = safe % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  static String distance(double meters) => meters.toStringAsFixed(0);

  static String speedKmh(double speed) =>
      '${(speed * 3.6).toStringAsFixed(1)} km/h';

  static String eta(int? seconds) {
    if (seconds == null || seconds <= 0) return '--';
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    if (h > 0) return '$h 时 $m 分';
    if (m > 0) return '$m 分 $s 秒';
    return '$s 秒';
  }

  static String pace(double speed) {
    if (speed <= 0) return '--';
    final sec = (1000 / speed).round();
    return '${sec ~/ 60}\'${(sec % 60).toString().padLeft(2, '0')}"';
  }

  static double clamp(double v, double lo, double hi) =>
      math.min(math.max(v, lo), hi);
}
