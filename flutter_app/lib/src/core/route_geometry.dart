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
    if (points.length == 1 || closedLength <= 0) return points[0];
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
    if (points.length < 2 || closedLength <= 0) return 0.0;
    if (!closed && distance >= openLength) {
      return Geo.bearing(points[points.length - 2], points.last);
    }
    if (!closed && distance <= 0) return Geo.bearing(points[0], points[1]);
    var d = distance % closedLength;
    if (d < 0) d += closedLength;
    var acc = 0.0;
    for (var i = 0; i < points.length; i++) {
      acc += distances[i];
      if (d <= acc) {
        return Geo.bearing(points[i], points[(i + 1) % points.length]);
      }
    }
    return Geo.bearing(points.last, points[0]);
  }

  double curvatureAt(double distance) {
    if (closedLength <= 0) return 0.0;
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
