import 'dart:math' as math;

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
    expect(e.activityMode, 'run');
    expect(e.routeVariationMeters, 4);
  });

  test(
    'activity presets provide stored walking, running and cycling values',
    () {
      final e = CampusRunEngine();
      e.applyActivityPreset('walk');
      expect(e.activityMode, 'walk');
      expect(e.speed, closeTo(1.39, .001));
      expect(e.cadence, 112);
      e.applyActivityPreset('cycle');
      expect(e.activityMode, 'cycle');
      expect(e.speed, closeTo(5.56, .001));
      expect(e.cadence, 90);
      e.applyActivityPreset('run');
      expect(e.speed, closeTo(2.49, .001));
      expect(e.cadence, 170);
    },
  );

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

  test('route can start after a fixed mock start point', () {
    var now = 0;
    final e = CampusRunEngine(nowProvider: () => now)
      ..fixedMode = true
      ..loopCount = 2;
    e.replaceRoute([
      const Coord(31.2300, 121.4730),
      const Coord(31.2300, 121.4740),
      const Coord(31.2310, 121.4740),
    ]);
    expect(e.start(0), isTrue);
    now = 1000;
    e.tick(now);
    expect(e.traveled, 0);
    expect(e.beginRouteFromFixed(5000), isTrue);
    expect(e.fixedMode, isFalse);
    expect(e.elapsedMillis, 0);
    now = 6000;
    e.tick(now);
    expect(e.traveled, greaterThan(0));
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

  test(
    'running pace varies gradually but keeps the configured lap average',
    () {
      var now = 0;
      const configuredSpeed = 2.49;
      final e = CampusRunEngine(nowProvider: () => now)
        ..speed = configuredSpeed
        ..loopCount = 1;
      e.replaceRoute([
        const Coord(31.2300, 121.4730),
        const Coord(31.2300, 121.4740),
        const Coord(31.2310, 121.4740),
        const Coord(31.2310, 121.4730),
      ]);
      expect(e.start(0), isTrue);

      var minSpeed = double.infinity;
      var maxSpeed = 0.0;
      var maxChangePerSample = 0.0;
      var previousSpeed = configuredSpeed;
      for (var i = 0; i < 4000 && e.running; i++) {
        now += 250;
        e.tick(now);
        final speed = e.sampleSpeed();
        minSpeed = math.min(minSpeed, speed);
        maxSpeed = math.max(maxSpeed, speed);
        maxChangePerSample = math.max(
          maxChangePerSample,
          (speed - previousSpeed).abs(),
        );
        previousSpeed = speed;
      }

      final averageSpeed = e.totalDistance / (e.elapsedMillis / 1000);
      expect(e.lastStopReason, '已跑满设定圈数');
      expect(maxSpeed - minSpeed, greaterThan(configuredSpeed * .08));
      expect(maxChangePerSample, lessThan(.12));
      expect(averageSpeed, closeTo(configuredSpeed, .04));
    },
  );

  test(
    'closed loops use a bounded, different, live adjustable route offset',
    () {
      var now = 0;
      final e = CampusRunEngine(nowProvider: () => now)
        ..speed = 5
        ..loopCount = 0
        ..routeVariationMeters = 20;
      e.replaceRoute([
        const Coord(31.2300, 121.4730),
        const Coord(31.2300, 121.4740),
        const Coord(31.2310, 121.4740),
        const Coord(31.2310, 121.4730),
      ]);
      expect(e.start(0), isTrue);

      final offsets = <double>[];
      final positions = <Coord>[];
      for (var i = 0; i < 1000 && positions.length < 2; i++) {
        now += 1000;
        e.tick(now);
        if (e.traveled >= 40 &&
            e.traveled <= 50 &&
            (positions.isEmpty ? e.laps == 0 : e.laps == 1)) {
          final base = e.geometry!.coordinateAt(e.traveled);
          offsets.add(Geo.distance(base, e.currentCoordinate()));
          positions.add(e.currentCoordinate());
        }
      }

      expect(positions, hasLength(2));
      expect(offsets[0], greaterThan(0.5));
      expect(offsets[0], lessThanOrEqualTo(20.1));
      expect(offsets[1], greaterThan(0.5));
      expect(offsets[1], lessThanOrEqualTo(20.1));
      expect(Geo.distance(positions[0], positions[1]), greaterThan(0.5));

      final before = offsets.last;
      e.routeVariationMeters = 0;
      final unchangedBeforeNextTick = Geo.distance(
        e.geometry!.coordinateAt(e.traveled),
        e.currentCoordinate(),
      );
      expect(unchangedBeforeNextTick, closeTo(before, 0.2));
      now += 1000;
      e.tick(now);
      final afterOneSecond = Geo.distance(
        e.geometry!.coordinateAt(e.traveled),
        e.currentCoordinate(),
      );
      expect(afterOneSecond, lessThan(unchangedBeforeNextTick));
      expect(afterOneSecond, greaterThanOrEqualTo(0));
    },
  );
}
