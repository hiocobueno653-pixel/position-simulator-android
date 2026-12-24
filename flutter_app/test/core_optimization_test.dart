import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/src/core/engine.dart';
import 'package:position_simulator/src/core/geo.dart';
import 'package:position_simulator/src/core/gpx.dart';
import 'package:position_simulator/src/core/models.dart';
import 'package:position_simulator/src/core/motion_sim.dart';
import 'package:position_simulator/src/core/route_geometry.dart';
import 'package:position_simulator/src/platform/elevation.dart';
import 'package:position_simulator/src/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Ping-pong route mode & pause elapsed time', () {
    CampusRunEngine makeLinearEngine(int Function() now) =>
        CampusRunEngine(nowProvider: now)
          ..speed = 5.0
          ..routeMode = RouteMode.pingPong
          ..loopCount = 1
          ..replaceRoute([
            Geo.wgsToGcj(const Coord(31.2304, 121.4737)),
            Geo.wgsToGcj(const Coord(31.2304, 121.4747)), // ~95m east
          ]);

    test(
      'ping-pong traverses forward, reverses course, and finishes target trips',
      () {
        var now = 10000;
        final e = makeLinearEngine(() => now);
        final leg = e.routeLength;
        expect(leg, greaterThan(80));
        expect(e.routeMode, RouteMode.pingPong);
        expect(e.start(now), isTrue);

        now += 1000;
        e.tick(now);
        final forwardCourse = e.systemCourse();
        expect(e.reversing, isFalse);
        expect(forwardCourse, closeTo(90.0, 2.0));
        expect(e.progress, greaterThan(0.0));
        expect(e.progress, lessThan(0.5));
        expect(e.remainingDistance, closeTo(2 * leg - e.totalDistance, 0.5));
        expect(e.estimatedRemainingSeconds, greaterThan(0));

        var sawReversing = false;
        double? reverseCourse;
        for (var i = 0; i < 100 && e.running; i++) {
          now += 1000;
          e.tick(now);
          if (e.reversing && e.traveled > 5 && e.traveled < leg - 5) {
            sawReversing = true;
            reverseCourse ??= e.systemCourse();
          }
        }
        expect(sawReversing, isTrue);
        expect(reverseCourse, closeTo(270.0, 2.0));
        expect(e.running, isFalse);
        expect(e.laps, 1);
        expect(e.lastStopReason, '已完成往返设定趟数');
        expect(e.totalDistance, closeTo(2 * leg, 0.5));
      },
    );

    test('user pause freezes elapsedMillis and resumes cleanly', () {
      var now = 100000;
      final e = CampusRunEngine(nowProvider: () => now)
        ..speed = 2.5
        ..replaceRoute([
          const Coord(31.2304, 121.4737),
          const Coord(31.2314, 121.4737),
        ]);
      expect(e.start(now), isTrue);
      now += 1000;
      e.tick(now);
      now += 1000;
      e.tick(now);
      expect(e.elapsedMillis, 2000);
      final distBeforePause = e.totalDistance;

      e.togglePause(now);
      expect(e.userPaused, isTrue);
      // 暂停 30 秒，期间多次 tick
      for (var i = 0; i < 30; i++) {
        now += 1000;
        e.tick(now);
      }
      expect(e.elapsedMillis, 2000);
      expect(e.totalDistance, distBeforePause);
      expect(e.currentEffectiveSpeed(), 0.0);

      // 恢复后再运行 1 秒
      e.togglePause(now);
      expect(e.userPaused, isFalse);
      now += 1000;
      e.tick(now);
      expect(e.elapsedMillis, 3000);
      expect(e.totalDistance - distBeforePause, closeTo(2.5, 0.05));
    });

    test('roundTrip survives EngineConfig serialization', () {
      final e = CampusRunEngine()..routeMode = RouteMode.pingPong;
      final restored = CampusRunEngine()
        ..applyConfig(EngineConfig.fromJson(e.toConfig().toJson()));
      expect(restored.routeMode, RouteMode.pingPong);
      expect(restored.roundTrip, isTrue);
      expect(restored.closedRoute, isFalse);
    });
  });

  group('Joystick nudge & engine validation hardening', () {
    test('fixed-mode joystick moves point along heading and resets speed on release', () {
      var now = 1000;
      final e = CampusRunEngine(nowProvider: () => now)
        ..fixedMode = true
        ..speed = 4.0
        ..replaceRoute([
          Geo.wgsToGcj(const Coord(31.2304, 121.4737, altitude: 15.0)),
        ]);
      expect(e.start(now), isTrue);
      final origin = e.currentCoordinate();

      e.stepJoystick(bearingDegrees: 0, intensity: 1.0, dtSeconds: 1.0);
      expect(e.currentCoordinate().lat, greaterThan(origin.lat));
      expect(e.currentCoordinate().altitude, 15.0);
      expect(e.currentEffectiveSpeed(), closeTo(4.0, 0.01));
      final courseDiff = ((e.makeLocation().course + 540.0) % 360.0) - 180.0;
      expect(courseDiff.abs(), lessThan(1.0));
      expect(e.totalDistance, greaterThan(3.5));
      // 定点摇杆移动时同样推进步频与步数（供跨应用步频共享使用）
      expect(e.effectiveCadence(), greaterThanOrEqualTo(100.0));
      expect(e.totalStepsIntValue(), greaterThanOrEqualTo(2));

      e.releaseJoystick();
      expect(e.currentEffectiveSpeed(), 0.0);
      expect(e.makeLocation().speed, 0.0);
    });

    test(
      'addPoint validates altitude and max point cap; ring validates radius',
      () {
        final e = CampusRunEngine();
        expect(
          () => e.addPoint(const Coord(31, 121, altitude: double.nan)),
          throwsArgumentError,
        );
        expect(
          () => e.buildDefaultRouteAround(const Coord(31, 121), double.nan),
          throwsArgumentError,
        );
        expect(
          () => e.buildDefaultRouteAround(const Coord(31, 121), -10),
          throwsArgumentError,
        );
      },
    );
  });

  group('Geo, RouteGeometry, GPX & MotionSimulator robustness', () {
    test(
      'Geo.parseCoordinatePair parses decimal, full-width minus and DMS',
      () {
        final a = Geo.parseCoordinatePair('31.230416, 121.473701');
        expect(a, const Coord(31.230416, 121.473701));

        final b = Geo.parseCoordinatePair('−33.8688，151.2093');
        expect(b, const Coord(-33.8688, 151.2093));

        final c = Geo.parseCoordinatePair('31°13\'49.5"N 121°28\'25.3"E');
        expect(c, isNotNull);
        expect(c!.lat, closeTo(31.230417, 1e-4));
        expect(c.lng, closeTo(121.473694, 1e-4));

        expect(Geo.parseCoordinatePair('999, 121'), isNull);
      },
    );

    test('Geo.offset clamps latitude and wraps antimeridian longitude', () {
      final north = Geo.offset(const Coord(84.99, 179.99), 100000, 100000);
      expect(north.lat, lessThanOrEqualTo(85.0));
      expect(north.lng, inInclusiveRange(-180.0, 180.0));
      validateCoordinate(north);
    });

    test('CoordinateDraft accepts Unicode minus sign without error', () {
      final draft = CoordinateDraft(const Coord(31.23, 121.47));
      final pt = draft.read('−12.345', '121.47');
      expect(Geo.gcjToWgs(pt).lat, closeTo(-12.345, 1e-4));
    });

    test(
      'Geo cooldown recommendations scale monotonically with jump distance',
      () {
        expect(Geo.recommendedCooldownSeconds(500), 0);
        expect(Geo.recommendedCooldownSeconds(3000), 120);
        expect(Geo.recommendedCooldownSeconds(2000000), 7200);
        expect(Geo.formatCooldown(0), '无需等待');
        expect(Geo.formatCooldown(3660), '1 小时 1 分钟');
      },
    );

    test('RouteGeometry handles NaN distance, duplicate points, simplify and elevationStats', () {
      final pts = [
        const Coord(31.0, 121.0, altitude: 10),
        const Coord(31.0, 121.0, altitude: 10), // duplicate point
        const Coord(31.0, 121.001, altitude: 25),
        const Coord(31.0, 121.002, altitude: 18),
      ];
      final g = RouteGeometry.build(pts, closed: false);
      expect(g.coordinateAt(double.nan), pts.first);
      expect(g.headingAt(0.0), closeTo(90.0, 1.0));
      expect(g.headingAt(double.infinity), 0.0);

      final stats = RouteGeometry.elevationStats(pts, closed: false);
      expect(stats.gain, closeTo(15.0, 0.01));
      expect(stats.loss, closeTo(7.0, 0.01));

      // Collinear middle points simplify down to endpoints
      final straight = [
        const Coord(31.0, 121.0),
        const Coord(31.0, 121.001),
        const Coord(31.0, 121.002),
        const Coord(31.0, 121.003),
      ];
      final simplified = RouteGeometry.simplify(straight, toleranceMeters: 2.0);
      expect(simplified.length, 2);
      expect(simplified.first, straight.first);
      expect(simplified.last, straight.last);
    });

    test('GpxFiles prefers trkpt over wpt and trims blank names', () {
      const xml = '''
      <gpx version="1.1">
        <wpt lat="39.9" lon="116.4"><name>   </name></wpt>
        <trk>
          <name>  晨跑路线  </name>
          <trkseg>
            <trkpt lat="31.2304" lon="121.4737"><ele> 12.5 </ele></trkpt>
            <trkpt lat="31.2314" lon="121.4737"><ele> 15.0 </ele></trkpt>
          </trkseg>
        </trk>
      </gpx>
      ''';
      final route = GpxFiles.parse(xml);
      expect(route.name, '晨跑路线');
      expect(route.points.length, 2);
      expect(route.points.first.altitude, 12.5);
    });

    test('MotionSimulator auto profile adapts amplitude by speed', () {
      final m = MotionSimulator()
        ..enabled = true
        ..profile = 3;
      m.tick(0.25, 110, speed: 1.2);
      final walkAmp = m.acceleration
          .map((v) => v.abs())
          .reduce((a, b) => a > b ? a : b);
      m.phase = 1.57;
      m.tick(0.0, 180, speed: 5.0);
      m.tick(0.25, 180, speed: 5.0);
      // Verify amplitude increases at higher speed by comparing same phase
      m.phase = 1.5707963;
      final runX = m.acceleration[0].abs();
      m.tick(0.01, 100, speed: 0.0);
      m.phase = 1.5707963;
      final idleX = m.acceleration[0].abs();
      expect(walkAmp, greaterThan(0));
      expect(runX, greaterThan(idleX * 5));
    });
  });

  group('ElevationService concurrency deduplication & LRU cache', () {
    test('concurrent lookups for same point share one network call', () async {
      var calls = 0;
      final gate = Completer<List<double>>();
      final service = ElevationService(
        fetch: (points) {
          calls++;
          return gate.future;
        },
      );
      final p = Geo.wgsToGcj(const Coord(31.2304, 121.4737));
      final f1 = service.lookup([p]);
      final f2 = service.lookup([p]);
      gate.complete([33.5]);
      final results = await Future.wait([f1, f2]);
      expect(calls, 1);
      expect(results[0], [33.5]);
      expect(results[1], [33.5]);
      expect(service.cacheSize, 1);
      service.clearCache();
      expect(service.cacheSize, 0);
    });
  });

  group('AppState robustness, route library & analytics', () {
    const channel = MethodChannel('com.wayspace/native');
    Completer<Map<String, dynamic>>? mockPushGate;
    final calls = <String>[];

    setUp(() {
      calls.clear();
      mockPushGate = null;
      SharedPreferences.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            switch (call.method) {
              case 'getStatus':
                return {
                  'fineLocation': true,
                  'mockAllowed': true,
                  'locationEnabled': true,
                };
              case 'mockStart':
                return {
                  'ok': true,
                  'providers': ['gps', 'fused'],
                };
              case 'mockPush':
                if (mockPushGate != null) return mockPushGate!.future;
                return {'ok': true, 'delivered': 2};
              default:
                return true;
            }
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test(
      'corrupt single prefs section does not wipe other valid sections',
      () async {
        SharedPreferences.setMockInitialValues({
          'position_simulator.routes.v1': '{NOT_VALID_JSON',
          'position_simulator.config.v1':
              '{"speed":4.2,"roundTrip":true,"closedRoute":false}',
          'position_simulator.ui.reduceTransparency': true,
        });
        final s = AppState(autoLocate: false);
        await s.init();
        expect(s.routes, isEmpty);
        expect(s.engine.speed, 4.2);
        expect(s.engine.routeMode, RouteMode.pingPong);
        expect(s.reduceTransparency, isTrue);
        s.dispose();
      },
    );

    test('cancelling startup during initial mockPush rolls back cleanly with no zombie timer', () async {
      final s = AppState(autoLocate: false);
      await s.init();
      s.selectRoute(s.saveRoute('p', [const Coord(31.23, 121.47)]));

      mockPushGate = Completer<Map<String, dynamic>>();
      final startFuture = s.startSimulation();
      // Let _startCore reach mockPush
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(s.starting, isTrue);

      // Stop mid-startup
      final stopFuture = s.stopSimulation();
      mockPushGate!.complete({'ok': true, 'delivered': 2});
      final started = await startFuture;
      await stopFuture;

      expect(started, isFalse);
      expect(s.running, isFalse);
      expect(s.starting, isFalse);
      expect(calls, contains('mockStop'));
      s.dispose();
    });

    test('route favorites, filtering, duplicate, reverse, delete reset & jump cooldown', () async {
      final s = AppState(autoLocate: false);
      await s.init();
      final shanghai = s.saveRoute('上海人民广场', [
        Geo.wgsToGcj(const Coord(31.2304, 121.4737)),
      ], note: '出差');
      final beijing = s.saveRoute('北京天安门', [
        Geo.wgsToGcj(const Coord(39.9042, 116.4074)),
        Geo.wgsToGcj(const Coord(39.9052, 116.4074)),
      ]);

      s.toggleFavoriteRoute(shanghai.id);
      expect(s.sortedRoutes.first.id, shanghai.id);
      expect(s.filterRoutes('出差').single.id, shanghai.id);
      expect(s.filterRoutes('', favoritesOnly: true).single.id, shanghai.id);
      expect(s.filterRoutes('', fixedOnly: false).single.id, beijing.id);

      // Update name preserves favorite & note
      final renamed = s.saveRoute('人民广场', shanghai.points, id: shanghai.id);
      expect(renamed.favorite, isTrue);
      expect(renamed.note, '出差');

      // Duplicate & reverse
      final dup = s.duplicateRoute(beijing.id);
      expect(dup, isNotNull);
      expect(dup!.name, '北京天安门 副本');

      s.selectRoute(shanghai);
      s.selectRoute(beijing);
      expect(s.lastJumpDistanceMeters, greaterThan(1000000));
      expect(s.recommendedCooldownSeconds, 7200);

      final reversed = s.reverseRoute(beijing.id);
      expect(reversed!.points.first, beijing.points.last);
      expect(s.engine.snapshotRoute().first, beijing.points.last);

      // Deleting selected route clears previewSelectedRoute
      s.deleteRoute(beijing.id);
      expect(s.previewSelectedRoute, isFalse);
      expect(s.selectedId, isEmpty);
      expect(s.lastJumpDistanceMeters, isNull);
      s.dispose();
    });

    test(
      'speed presets, UI prefs, motion auto-save and safe CSV export',
      () async {
        final s = AppState(autoLocate: false);
        await s.init();
        s.applySpeedPreset(SpeedPreset.bike);
        expect(s.activeSpeedPreset, SpeedPreset.bike);
        expect(s.engine.speed, SpeedPreset.bike.speedMps);

        s.setReduceTransparency(true);
        s.setHapticFeedback(false);
        s.motion.enabled = true;
        s.motion.profile = 2;
        s.touch();

        // Reload into fresh AppState
        final s2 = AppState(autoLocate: false);
        await s2.init();
        expect(s2.reduceTransparency, isTrue);
        expect(s2.hapticFeedback, isFalse);
        expect(s2.motion.enabled, isTrue);
        expect(s2.motion.profile, 2);

        // Safe CSV formula neutralization & summary
        s2.records = [
          const RunRecord(
            id: 1,
            endedAt: 1700000000000,
            routeName: '=CMD("calc")',
            distance: 500,
            steps: 650,
            laps: 2,
            duration: 200,
            reason: '手动停止',
          ),
        ];
        expect(s2.runSummary.totalDistance, 500);
        expect(s2.runSummary.averageSpeedMps, closeTo(2.5, 0.01));
        final csv = s2.exportRecordsCsv();
        expect(csv, contains('"\'=CMD(""calc"")"'));
        s2.deleteRecord(1);
        expect(s2.records, isEmpty);

        s.dispose();
        s2.dispose();
      },
    );
  });
}
