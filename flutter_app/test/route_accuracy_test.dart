import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/src/core/engine.dart';
import 'package:position_simulator/src/core/geo.dart';
import 'package:position_simulator/src/core/models.dart';

void main() {
  CampusRunEngine route(int Function() now) => CampusRunEngine(nowProvider: now)
    ..closedRoute = false
    ..checkpointEnabled = false
    ..speed = 3
    ..replaceRoute([
      Geo.wgsToGcj(const Coord(31.2304, 121.4737)),
      Geo.wgsToGcj(const Coord(31.2304, 121.4787)),
      Geo.wgsToGcj(const Coord(31.2344, 121.4787)),
    ]);

  test(
    'system output stays on the selected map path even with legacy jitter',
    () {
      var now = 1000000;
      final e = route(() => now)..jitterMeters = 10;
      e.start(now);
      for (var i = 0; i < 500; i++) {
        now += 250;
        e.tick(now);
        final location = e.makeLocation();
        final mapOutput = Geo.wgsToGcj(Coord(location.lat, location.lng));
        expect(
          Geo.distance(mapOutput, e.currentCoordinate()),
          lessThan(.05),
          reason: 'a mock sample must match the visible route cursor',
        );
      }
    },
  );

  test('a suspended route resumes without a multi-second catch-up jump', () {
    var now = 1000000;
    final e = route(() => now)..start(now);
    now += 250;
    e.tick(now);
    final before = e.currentCoordinate();
    now += 30000;
    e.tick(now);
    expect(
      Geo.distance(before, e.currentCoordinate()),
      lessThanOrEqualTo(3.01),
    );
  });

  test(
    'reported course uses the same WGS frame as Android location output',
    () {
      var now = 1000000;
      final e = route(() => now)..start(now);
      now += 1000;
      e.tick(now);
      final a = Geo.gcjToWgs(e.currentCoordinate());
      final b = Geo.gcjToWgs(e.coordinateAtDistance(e.traveled + .5));
      expect(
        (e.makeLocation().course - Geo.bearing(a, b)).abs(),
        lessThan(.01),
      );
    },
  );
}
