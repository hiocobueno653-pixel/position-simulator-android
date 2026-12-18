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

  test('engine defaults, activity presets and default ring', () {
    final e = CampusRunEngine();
    expect(e.speed, 2.49);
    expect(e.cadence, 170.0);
    expect(e.loopCount, 1);
    expect(e.fusionEnabled, isTrue);
    expect(e.activityMode, 'run');
    e.applyActivityPreset('walk');
    expect(e.activityMode, 'walk');
    expect(e.speed, closeTo(1.39, .001));
    expect(e.cadence, 115);
    e.applyActivityPreset('cycle');
    expect(e.activityMode, 'cycle');
    expect(e.speed, closeTo(5.56, .001));
    expect(e.cadence, 100);
    e.applyActivityPreset('run');
    expect(e.activityMode, 'run');
    expect(e.speed, closeTo(2.49, .001));
    expect(e.cadence, 170);
    e.buildDefaultRouteAround(const Coord(31.230416, 121.473701), 40.0);
    expect(e.routeSize, 36);
    expect(e.routeLength, greaterThan(200));
  });

  test('engine ticks and counts steps without checkpoint pauses', () {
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
    'running pace varies smoothly, regenerates each lap, and keeps configured lap average',
    () {
      var now = 0;
      const configuredSpeed = 2.49;
      final e = CampusRunEngine(nowProvider: () => now, random: math.Random(42))
        ..speed = configuredSpeed
        ..loopCount = 2;
      e.replaceRoute([
        const Coord(31.2300, 121.4730),
        const Coord(31.2300, 121.4740),
        const Coord(31.2310, 121.4740),
        const Coord(31.2310, 121.4730),
      ]);
      expect(e.start(0), isTrue);
      final lap1Profile = List<double>.of(e.currentPaceProfile);
      List<double>? lap2Profile;

      var minSpeed = double.infinity;
      var maxSpeed = 0.0;
      var maxChangePerSample = 0.0;
      var previousSpeed = e.sampleSpeed();
      for (var i = 0; i < 8000 && e.running; i++) {
        now += 250;
        e.tick(now);
        if (e.laps == 1 && lap2Profile == null) {
          lap2Profile = List<double>.of(e.currentPaceProfile);
        }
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
      expect(lap2Profile, isNotNull);
      expect(lap2Profile, isNot(equals(lap1Profile)));
      expect(maxSpeed - minSpeed, greaterThan(configuredSpeed * 0.08));
      expect(maxChangePerSample, lessThan(0.12));
      expect(averageSpeed, closeTo(configuredSpeed, 0.05));
    },
  );

  test('syncFromBackground advances progress and stops when laps finish', () {
    var now = 0;
    final e = CampusRunEngine(nowProvider: () => now)
      ..speed = 3.0
      ..loopCount = 1;
    e.replaceRoute([
      const Coord(31.2300, 121.4730),
      const Coord(31.2300, 121.4740),
      const Coord(31.2310, 121.4740),
      const Coord(31.2310, 121.4730),
    ]);
    expect(e.start(0), isTrue);
    e.syncFromBackground(
      traveledMeters: 120.0,
      reversingState: false,
      completedLaps: 0,
      addedDistance: 120.0,
      now: 40000,
    );
    expect(e.traveled, closeTo(120.0, 1e-6));
    expect(e.totalDistance, closeTo(120.0, 1e-6));
    expect(e.running, isTrue);

    e.syncFromBackground(
      traveledMeters: 5.0,
      reversingState: false,
      completedLaps: 1,
      addedDistance: e.routeLength - 115.0,
      now: 150000,
    );
    expect(e.running, isFalse);
    expect(e.lastStopReason, '已跑满设定圈数');
  });

  test(
    'realistic cadence enforces >= 100 spm floor and varies smoothly with pace',
    () {
      for (final p in SpeedPreset.all) {
        expect(p.recommendedCadence, greaterThanOrEqualTo(100.0));
      }

      var now = 0;
      final e = CampusRunEngine(
        nowProvider: () => now,
        random: math.Random(7),
      )
        ..speed = 2.8
        ..cadence = 60.0 // below floor: must clamp to 100
        ..loopCount = 2;
      expect(e.cadence, 100.0);
      e.buildDefaultRouteAround(const Coord(31.230416, 121.473701), 60.0);
      expect(e.start(0), isTrue);

      // Even at minimum setting (100 spm) during startup ramp, effective cadence never drops below 100
      for (var i = 0; i < 40; i++) {
        now += 250;
        e.tick(now);
        expect(e.effectiveCadence(), greaterThanOrEqualTo(100.0));
      }
      e.stop();

      // Standard running cadence (172 spm): varies naturally and smoothly without abrupt jumps
      e.cadence = 172.0;
      now = 100000;
      expect(e.start(now), isTrue);
      var minCad = double.infinity;
      var maxCad = 0.0;
      var prevCad = e.effectiveCadence();
      var maxStepDelta = 0.0;
      for (var i = 0; i < 240; i++) {
        now += 250;
        e.tick(now);
        final c = e.effectiveCadence();
        expect(c, greaterThanOrEqualTo(100.0));
        minCad = math.min(minCad, c);
        maxCad = math.max(maxCad, c);
        if (i > 0) {
          maxStepDelta = math.max(maxStepDelta, (c - prevCad).abs());
        }
        prevCad = c;
      }
      // Natural non-constant cadence fluctuation (at least 3 spm spread) with smooth inertia
      expect(maxCad - minCad, greaterThan(3.0));
      expect(maxStepDelta, lessThan(4.5));
      expect(e.totalStepsIntValue(), greaterThan(150));
    },
  );
}
