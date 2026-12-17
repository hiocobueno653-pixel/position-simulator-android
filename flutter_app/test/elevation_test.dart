import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/src/core/geo.dart';
import 'package:position_simulator/src/core/models.dart';
import 'package:position_simulator/src/core/engine.dart';
import 'package:position_simulator/src/core/gpx.dart';
import 'package:position_simulator/src/core/route_geometry.dart';
import 'package:position_simulator/src/platform/elevation.dart';

void main() {
  const gps = Coord(31.2304, 121.4737);
  test(
    'terrain requests use WGS84 instead of shifted map coordinates',
    () async {
      final service = ElevationService(
        fetch: (points) async {
          expect(Geo.distance(gps, points.single), lessThan(.1));
          return [5];
        },
      );
      expect(await service.lookup([Geo.wgsToGcj(gps)]), [5]);
    },
  );
  test('terrain cache avoids repeated requests for the same point', () async {
    var calls = 0;
    final service = ElevationService(
      fetch: (points) async {
        calls++;
        return List.filled(points.length, 45.5);
      },
    );
    final p = Geo.wgsToGcj(gps);
    await service.lookup([p, p]);
    await service.lookup([p]);
    expect(calls, 1);
  });
  test('terrain requests batch at most 100 coordinates', () async {
    final batches = <int>[];
    final service = ElevationService(
      fetch: (points) async {
        batches.add(points.length);
        return List.filled(points.length, 12);
      },
    );
    final result = await service.lookup([
      for (var i = 0; i < 205; i++) Geo.wgsToGcj(Coord(31 + i * .001, 121)),
    ]);
    expect(batches, [100, 100, 5]);
    expect(result.length, 205);
  });
  test('terrain failures never substitute a fake default height', () async {
    final service = ElevationService(fetch: (_) async => [double.nan]);
    await expectLater(service.lookup([gps]), throwsFormatException);
    final network = ElevationService(
      fetch: (_) async => throw Exception('offline'),
    );
    await expectLater(network.lookup([gps]), throwsException);
  });
  test('terrain heights interpolate along a route and manual height overrides them', () {
    final a = Geo.wgsToGcj(const Coord(31, 121, altitude: 100));
    final b = Geo.wgsToGcj(const Coord(31.001, 121, altitude: 200));
    final g = RouteGeometry.build([a, b], closed: false);
    expect(g.coordinateAt(g.length / 2).altitude, closeTo(150, .001));
    final e = CampusRunEngine();
    e.closedRoute = false;
    e.replaceRoute([a, b]);
    e.traveled = e.routeLength / 2;
    expect(e.makeLocation().altitude, closeTo(150, .001));
    e.terrainAltitude = false;
    e.altitudeMeters = 123.75;
    expect(e.makeLocation().altitude, 123.75);
  });
  test('saved route and GPX preserve point elevations across restarts', () {
    final r = SavedRoute(
      id: 'height',
      name: 'height & route',
      points: [Geo.wgsToGcj(const Coord(31, 121, altitude: 123.75))],
    );
    expect(SavedRoute.fromJson(r.toJson()).points.single.altitude, 123.75);
    expect(
      GpxFiles.parse(GpxFiles.export(r.name, r.points)).points.single.altitude,
      123.75,
    );
  });
  test('manual negative decimal altitude and auto mode survive configuration persistence', () {
    final e = CampusRunEngine();
    e.terrainAltitude = false;
    e.altitudeMeters = -123.75;
    final restored = CampusRunEngine();
    restored.applyConfig(EngineConfig.fromJson(e.toConfig().toJson()));
    expect(restored.altitudeMeters, -123.75);
    expect(restored.terrainAltitude, isFalse);
  });
  test('invalid elevation metadata is rejected before route replacement', () {
    final e = CampusRunEngine();
    e.replaceRoute([gps]);
    expect(
      () => e.replaceRoute([const Coord(31, 121, altitude: double.nan)]),
      throwsArgumentError,
    );
    expect(e.snapshotRoute(), [gps]);
  });
}
