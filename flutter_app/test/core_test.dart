import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/src/core/engine.dart';
import 'package:position_simulator/src/core/geo.dart';
import 'package:position_simulator/src/core/models.dart';
import 'package:position_simulator/src/core/route_geometry.dart';

void main() {
  test('Haversine one degree latitude', () {
    expect(
      Geo.distance(const Coord(0, 0), const Coord(1, 0)),
      closeTo(111195, 500),
    );
  });

  test('WGS/GCJ round trip under 1m', () {
    const w = Coord(31.230416, 121.473701);
    final g = Geo.wgsToGcj(w);
    expect(Geo.distance(w, g), greaterThan(100));
    expect(Geo.distance(w, Geo.gcjToWgs(g)), lessThan(1));
  });

  test('Route geometry square and closed length', () {
    final pts = [
      const Coord(0, 0),
      const Coord(0, 0.001),
      const Coord(0.001, 0.001),
      const Coord(0.001, 0),
    ];
    final g = RouteGeometry.build(pts);
    expect(g.closedLength, greaterThan(300));
    expect(g.coordinateAt(0).lat, closeTo(0, 1e-8));
  });

  test('engine defaults and default ring', () {
    final e = CampusRunEngine();
    expect(e.speed, 2.49);
    expect(e.cadence, 170.0);
    expect(e.loopCount, 1);
    expect(e.fusionEnabled, isTrue);
    e.buildDefaultRouteAround(const Coord(31.230416, 121.473701), 40.0);
    expect(e.routeSize, 36);
    expect(e.routeLength, greaterThan(200));
  });

  test('engine ticks and counts steps', () {
    var now = 0;
    final e = CampusRunEngine(nowProvider: () => now);
    e.buildDefaultRouteAround(const Coord(31.230416, 121.473701), 40.0);
    expect(e.start(0), isTrue);
    now = 1000;
    e.tick(now);
    expect(e.traveled, greaterThan(0));
    expect(e.totalStepsIntValue(), greaterThan(0));
    expect(e.totalDistance, greaterThan(0));
    e.stop();
    expect(e.running, isFalse);
    expect(e.lastStopReason, '手动停止');
  });

  test('engine stops after configured laps', () {
    var now = 0;
    final e = CampusRunEngine(nowProvider: () => now);
    e.buildDefaultRouteAround(const Coord(31.230416, 121.473701), 40.0);
    e.loopCount = 1;
    e.start(0);
    for (var i = 1; i <= 2000 && e.running; i++) {
      now += 1000;
      e.tick(now);
    }
    expect(e.running, isFalse);
    expect(e.lastStopReason, '已跑满设定圈数');
  });
}
