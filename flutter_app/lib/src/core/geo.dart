import 'dart:math' as math;

import 'models.dart';

/// 经纬度工具：Haversine 距离、方位角、WGS-84/GCJ-02/BD-09 互转。
class Geo {
  static const double earthRadiusM = 6371000.0;
  static const double _a = 6378245.0;
  static const double _ee = 0.00669342162296594323;

  static double _rad(double d) => d * math.pi / 180.0;

  static double distance(Coord a, Coord b) {
    final dLat = _rad(b.lat - a.lat);
    final dLng = _rad(b.lng - a.lng);
    final lat1 = _rad(a.lat);
    final lat2 = _rad(b.lat);
    final h =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * earthRadiusM * math.asin(math.sqrt(h).clamp(0.0, 1.0));
  }

  static double bearing(Coord a, Coord b) {
    final lat1 = _rad(a.lat);
    final lat2 = _rad(b.lat);
    final dLng = _rad(b.lng - a.lng);
    final y = math.sin(dLng) * math.cos(lat2);
    final x =
        math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLng);
    return (math.atan2(y, x) * 180 / math.pi + 360.0) % 360.0;
  }

  static bool isInChina(Coord c) =>
      c.lng >= 73.66 && c.lng <= 135.05 && c.lat >= 3.86 && c.lat <= 53.55;

  static double _transformLat(double x, double y) {
    var ret =
        -100.0 +
        2.0 * x +
        3.0 * y +
        0.2 * y * y +
        0.1 * x * y +
        0.2 * math.sqrt(x.abs());
    ret +=
        (20.0 * math.sin(6.0 * x * math.pi) +
            20.0 * math.sin(2.0 * x * math.pi)) *
        2.0 /
        3.0;
    ret +=
        (20.0 * math.sin(y * math.pi) + 40.0 * math.sin(y / 3.0 * math.pi)) *
        2.0 /
        3.0;
    ret +=
        (160.0 * math.sin(y / 12.0 * math.pi) +
            320.0 * math.sin(y * math.pi / 30.0)) *
        2.0 /
        3.0;
    return ret;
  }

  static double _transformLng(double x, double y) {
    var ret =
        300.0 +
        x +
        2.0 * y +
        0.1 * x * x +
        0.1 * x * y +
        0.1 * math.sqrt(x.abs());
    ret +=
        (20.0 * math.sin(6.0 * x * math.pi) +
            20.0 * math.sin(2.0 * x * math.pi)) *
        2.0 /
        3.0;
    ret +=
        (20.0 * math.sin(x * math.pi) + 40.0 * math.sin(x / 3.0 * math.pi)) *
        2.0 /
        3.0;
    ret +=
        (150.0 * math.sin(x / 12.0 * math.pi) +
            300.0 * math.sin(x / 30.0 * math.pi)) *
        2.0 /
        3.0;
    return ret;
  }

  static Coord _delta(Coord c) {
    final dLat = _transformLat(c.lng - 105.0, c.lat - 35.0);
    final dLng = _transformLng(c.lng - 105.0, c.lat - 35.0);
    final radLat = c.lat / 180.0 * math.pi;
    var magic = math.sin(radLat);
    magic = 1 - _ee * magic * magic;
    final sqrtMagic = math.sqrt(magic);
    final mLat =
        (dLat * 180.0) / ((_a * (1 - _ee)) / (magic * sqrtMagic) * math.pi);
    final mLng = (dLng * 180.0) / (_a / sqrtMagic * math.cos(radLat) * math.pi);
    return Coord(mLat, mLng);
  }

  static Coord wgsToGcj(Coord c) {
    if (!isInChina(c)) return c;
    final d = _delta(c);
    return Coord(c.lat + d.lat, c.lng + d.lng, altitude: c.altitude);
  }

  static Coord gcjToWgs(Coord c) {
    if (!isInChina(c)) return c;
    var w = c;
    for (var i = 0; i < 3; i++) {
      final g = wgsToGcj(w);
      w = Coord(
        w.lat + (c.lat - g.lat),
        w.lng + (c.lng - g.lng),
        altitude: c.altitude,
      );
    }
    return w;
  }

  static Coord gcjToBd(Coord c) {
    final z =
        math.sqrt(c.lng * c.lng + c.lat * c.lat) +
        0.00002 * math.sin(c.lat * math.pi * 3000.0 / 180.0);
    final theta =
        math.atan2(c.lat, c.lng) +
        0.000003 * math.cos(c.lng * math.pi * 3000.0 / 180.0);
    return Coord(
      z * math.sin(theta) + 0.006,
      z * math.cos(theta) + 0.0065,
      altitude: c.altitude,
    );
  }

  static Coord bdToGcj(Coord c) {
    final x = c.lng - 0.0065;
    final y = c.lat - 0.006;
    final z =
        math.sqrt(x * x + y * y) -
        0.00002 * math.sin(y * math.pi * 3000.0 / 180.0);
    final theta =
        math.atan2(y, x) - 0.000003 * math.cos(x * math.pi * 3000.0 / 180.0);
    return Coord(
      z * math.sin(theta),
      z * math.cos(theta),
      altitude: c.altitude,
    );
  }

  static Coord wgsToBd(Coord c) => gcjToBd(wgsToGcj(c));
  static Coord mapToSystem(Coord c) => gcjToWgs(c);
  static Coord mapFromSystem(Coord c) => wgsToGcj(c);

  /// center 北/东方向 meters 米的局部平面近似坐标。
  static Coord offset(Coord center, double northMeters, double eastMeters) {
    if (!northMeters.isFinite || !eastMeters.isFinite) {
      throw ArgumentError('偏移距离必须为有限数值');
    }
    final dLat = northMeters / 111320.0;
    final dLng =
        eastMeters /
        (111320.0 *
            math.cos(_rad(center.lat)).abs().clamp(1e-6, double.infinity));
    final lat = (center.lat + dLat).clamp(-85.0, 85.0);
    var lng = ((center.lng + dLng + 180.0) % 360.0 + 360.0) % 360.0 - 180.0;
    if (lng == -180.0 && center.lng + dLng > 0) lng = 180.0;
    return Coord(lat, lng);
  }

  /// 解析常见经纬度输入：支持小数逗号/空格分隔与度分秒（DMS）格式。
  /// 返回原始坐标（未做坐标系转换），调用方结合 [CoordinateSystem] 转为地图坐标。
  static Coord? parseCoordinatePair(String raw) {
    final cleaned = _normalizeNumberText(raw).trim();
    if (cleaned.isEmpty) return null;

    final dec = RegExp(
      r'^([+-]?\d+(?:\.\d+)?)\s*[,，;；\s]+\s*([+-]?\d+(?:\.\d+)?)$',
    ).firstMatch(cleaned);
    if (dec != null) {
      final lat = double.tryParse(dec.group(1)!);
      final lng = double.tryParse(dec.group(2)!);
      if (lat == null || lng == null) return null;
      final c = Coord(lat, lng);
      try {
        validateCoordinate(c);
        return c;
      } catch (_) {
        return null;
      }
    }

    final dms = RegExp(
      r'''([NSns])?\s*(\d{1,3})\s*[°度]\s*(\d{1,2})\s*[′'分]\s*(\d{1,2}(?:\.\d+)?)\s*[″"秒]?\s*([NSns])?\s*[,，;；\s]+\s*([EWew])?\s*(\d{1,3})\s*[°度]\s*(\d{1,2})\s*[′'分]\s*(\d{1,2}(?:\.\d+)?)\s*[″"秒]?\s*([EWew])?''',
    ).firstMatch(cleaned);
    if (dms != null) {
      final latHem = (dms.group(1) ?? dms.group(5) ?? 'N').toUpperCase();
      final lngHem = (dms.group(6) ?? dms.group(10) ?? 'E').toUpperCase();
      final latDeg = double.parse(dms.group(2)!);
      final latMin = double.parse(dms.group(3)!);
      final latSec = double.parse(dms.group(4)!);
      final lngDeg = double.parse(dms.group(7)!);
      final lngMin = double.parse(dms.group(8)!);
      final lngSec = double.parse(dms.group(9)!);
      if (latMin >= 60 || latSec >= 60 || lngMin >= 60 || lngSec >= 60) {
        return null;
      }
      var lat = latDeg + latMin / 60.0 + latSec / 3600.0;
      var lng = lngDeg + lngMin / 60.0 + lngSec / 3600.0;
      if (latHem == 'S') lat = -lat;
      if (lngHem == 'W') lng = -lng;
      final c = Coord(lat, lng);
      try {
        validateCoordinate(c);
        return c;
      } catch (_) {
        return null;
      }
    }

    return null;
  }

  /// 跨位置切换的参考冷却时长（秒），供用户评估长距离切换间隔。
  static int recommendedCooldownSeconds(double distanceMeters) {
    if (!distanceMeters.isFinite || distanceMeters <= 0) return 0;
    final km = distanceMeters / 1000.0;
    if (km < 1) return 0;
    if (km < 2) return 60;
    if (km < 5) return 120;
    if (km < 10) return 420;
    if (km < 25) return 660;
    if (km < 65) return 1320;
    if (km < 100) return 1800;
    if (km < 250) return 2700;
    if (km < 500) return 3600;
    if (km < 1000) return 5400;
    return 7200;
  }

  static String formatCooldown(int seconds) {
    if (seconds <= 0) return '无需等待';
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    if (h > 0 && m > 0) return '$h 小时 $m 分钟';
    if (h > 0) return '$h 小时';
    return '$m 分钟';
  }

  static String _normalizeNumberText(String text) =>
      text.replaceAll('\u2212', '-').replaceAll('\uFF0D', '-');
}

enum CoordinateSystem {
  wgs84('WGS-84 · GPS／GPX'),
  gcj02('GCJ-02 · 高德'),
  bd09('BD-09 · 百度坐标');

  final String title;
  const CoordinateSystem(this.title);

  Coord toMap(Coord value) {
    validateCoordinate(value);
    switch (this) {
      case CoordinateSystem.wgs84:
        return Geo.wgsToGcj(value);
      case CoordinateSystem.gcj02:
        return value;
      case CoordinateSystem.bd09:
        return Geo.bdToGcj(value);
    }
  }

  Coord fromMap(Coord value) {
    validateCoordinate(value);
    switch (this) {
      case CoordinateSystem.wgs84:
        return Geo.gcjToWgs(value);
      case CoordinateSystem.gcj02:
        return value;
      case CoordinateSystem.bd09:
        return Geo.gcjToBd(value);
    }
  }
}

/// Keep a precise canonical map point while the user switches display systems.
class CoordinateDraft {
  Coord anchor;
  CoordinateSystem system;
  late String latitude, longitude;
  CoordinateDraft(this.anchor, [this.system = CoordinateSystem.wgs84]) {
    validateCoordinate(anchor);
    _display();
  }
  void _display() {
    final c = system.fromMap(anchor);
    latitude = c.lat.toStringAsFixed(7);
    longitude = c.lng.toStringAsFixed(7);
  }

  Coord read(String lat, String lng) {
    final normLat = Geo._normalizeNumberText(lat).trim();
    final normLng = Geo._normalizeNumberText(lng).trim();
    final point = Coord(
      double.tryParse(normLat) ?? double.nan,
      double.tryParse(normLng) ?? double.nan,
    );
    validateCoordinate(point);
    return point == Coord(double.parse(latitude), double.parse(longitude))
        ? anchor
        : system.toMap(point);
  }

  void switchTo(CoordinateSystem next, String lat, String lng) {
    final point = read(lat, lng);
    next.fromMap(point);
    anchor = point;
    system = next;
    _display();
  }
}
