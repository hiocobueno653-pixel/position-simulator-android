import 'dart:math' as math;

import 'geo.dart';
import 'models.dart';

/// 路线几何缓存（对应 Kotlin RouteGeometry，支持闭路/单程）。
class RouteGeometry {
  final List<Coord> points;
  final List<double> distances;
  final double openLength;
  final double closedLength;
  final bool closed;

  RouteGeometry(
    this.points,
    this.distances,
    this.openLength,
    this.closedLength, [
    this.closed = true,
  ]);

  int get count => points.length;
  double get length => closed ? closedLength : openLength;

  Coord coordinateAt(double distance) {
    if (points.isEmpty) return Coord.zero;
    if (points.length == 1 || closedLength <= 0 || !distance.isFinite) {
      return points[0];
    }
    if (!closed && distance >= openLength) return points.last;
    if (!closed && distance <= 0) return points.first;
    var d = distance % closedLength;
    if (d < 0) d += closedLength;
    var acc = 0.0;
    for (var i = 0; i < points.length; i++) {
      final seg = distances[i];
      if (d <= acc + seg || i == points.length - 1) {
        final t = seg <= 0 ? 0.0 : ((d - acc) / seg).clamp(0.0, 1.0);
        final a = points[i];
        final b = points[(i + 1) % points.length];
        final dl = ((b.lng - a.lng + 540.0) % 360.0) - 180.0;
        final lng = ((a.lng + dl * t + 540.0) % 360.0) - 180.0;
        final altitude = a.altitude != null && b.altitude != null
            ? a.altitude! + (b.altitude! - a.altitude!) * t
            : a.altitude ?? b.altitude;
        return Coord(a.lat + (b.lat - a.lat) * t, lng, altitude: altitude);
      }
      acc += seg;
    }
    return points[0];
  }

  double headingAt(double distance) {
    if (points.length < 2 || closedLength <= 0 || !distance.isFinite) {
      return 0.0;
    }
    if (!closed && distance >= openLength) {
      for (var i = points.length - 2; i >= 0; i--) {
        if (distances[i] > 1e-9) {
          return Geo.bearing(points[i], points[i + 1]);
        }
      }
      return 0.0;
    }
    if (!closed && distance <= 0) {
      for (var i = 0; i < points.length - 1; i++) {
        if (distances[i] > 1e-9) {
          return Geo.bearing(points[i], points[i + 1]);
        }
      }
      return 0.0;
    }
    var d = distance % closedLength;
    if (d < 0) d += closedLength;
    var acc = 0.0;
    for (var i = 0; i < points.length; i++) {
      final seg = distances[i];
      acc += seg;
      if (seg > 1e-9 && d <= acc) {
        return Geo.bearing(points[i], points[(i + 1) % points.length]);
      }
    }
    for (var i = points.length - 1; i >= 0; i--) {
      if (distances[i] > 1e-9) {
        return Geo.bearing(points[i], points[(i + 1) % points.length]);
      }
    }
    return 0.0;
  }

  double curvatureAt(double distance) {
    if (closedLength <= 0 || !distance.isFinite) return 0.0;
    final h1 = headingAt(distance - 4.0);
    final h2 = headingAt(distance + 4.0);
    var dh = h2 - h1;
    while (dh > 180.0) {
      dh -= 360.0;
    }
    while (dh < -180.0) {
      dh += 360.0;
    }
    return dh * math.pi / 180.0 / 8.0;
  }

  /// 累计爬升与累计下降（米），用于路线详情与统计展示。
  static ({double gain, double loss}) elevationStats(
    List<Coord> points, {
    bool closed = false,
  }) {
    if (points.length < 2) return (gain: 0.0, loss: 0.0);
    var gain = 0.0;
    var loss = 0.0;
    final segCount = closed ? points.length : points.length - 1;
    for (var i = 0; i < segCount; i++) {
      final a = points[i].altitude;
      final b = points[(i + 1) % points.length].altitude;
      if (a == null || b == null) continue;
      final diff = b - a;
      if (diff > 0) {
        gain += diff;
      } else if (diff < 0) {
        loss += -diff;
      }
    }
    return (gain: gain, loss: loss);
  }

  /// Ramer–Douglas–Peucker 路线抽稀，保留起终点并去除冗余共线点。
  static List<Coord> simplify(
    List<Coord> points, {
    double toleranceMeters = 3.0,
  }) {
    if (points.length <= 2 ||
        !toleranceMeters.isFinite ||
        toleranceMeters <= 0) {
      return List.of(points);
    }
    var maxDist = 0.0;
    var index = 0;
    final first = points.first;
    final last = points.last;
    for (var i = 1; i < points.length - 1; i++) {
      final d = _perpendicularMeters(points[i], first, last);
      if (d > maxDist) {
        maxDist = d;
        index = i;
      }
    }
    if (maxDist > toleranceMeters) {
      final left = simplify(
        points.sublist(0, index + 1),
        toleranceMeters: toleranceMeters,
      );
      final right = simplify(
        points.sublist(index),
        toleranceMeters: toleranceMeters,
      );
      return [...left.take(left.length - 1), ...right];
    }
    return [first, last];
  }

  static double _perpendicularMeters(Coord p, Coord a, Coord b) {
    final ab = Geo.distance(a, b);
    if (ab < 1e-6) return Geo.distance(p, a);
    final cosLat = math
        .cos(a.lat * math.pi / 180.0)
        .abs()
        .clamp(1e-6, double.infinity);
    final ax = 0.0, ay = 0.0;
    final bx = (b.lng - a.lng) * 111320.0 * cosLat;
    final by = (b.lat - a.lat) * 111320.0;
    final px = (p.lng - a.lng) * 111320.0 * cosLat;
    final py = (p.lat - a.lat) * 111320.0;
    final dx = bx - ax;
    final dy = by - ay;
    final lenSq = dx * dx + dy * dy;
    if (lenSq <= 1e-9) return math.sqrt(px * px + py * py);
    final t = ((px * dx + py * dy) / lenSq).clamp(0.0, 1.0);
    final projX = t * dx;
    final projY = t * dy;
    return math.sqrt((px - projX) * (px - projX) + (py - projY) * (py - projY));
  }

  static RouteGeometry build(List<Coord> points, {bool closed = true}) {
    if (points.isEmpty) {
      return RouteGeometry(const [], const [], 0.0, 0.0, closed);
    }
    final dist = <double>[];
    var open = 0.0;
    for (var i = 0; i < points.length; i++) {
      final d = (i == points.length - 1 && !closed)
          ? 0.0
          : Geo.distance(points[i], points[(i + 1) % points.length]);
      dist.add(d);
      if (i < points.length - 1) open += d;
    }
    return RouteGeometry(
      List.of(points),
      dist,
      open,
      dist.fold(0.0, (a, b) => a + b),
      closed,
    );
  }
}
