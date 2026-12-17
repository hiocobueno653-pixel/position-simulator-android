import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/src/core/engine.dart';
import 'package:position_simulator/src/core/geo.dart';
import 'package:position_simulator/src/core/models.dart';
import 'package:position_simulator/src/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.tinghai.campusrun/native');
  final calls = <String>[];
  var failService = false;
  setUp(() {
    calls.clear();
    failService = false;
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          if (call.method == 'getStatus') {
            return {
              'fineLocation': true,
              'mockAllowed': true,
              'locationEnabled': true,
            };
          }
          if (call.method == 'mockStart' || call.method == 'mockPush') {
            return {'ok': true};
          }
          if (call.method == 'startKeepAlive' && failService) {
            throw PlatformException(code: 'DENIED', message: 'service denied');
          }
          return true;
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );

  test('invalid replacement does not corrupt an existing route', () {
    final e = CampusRunEngine();
    const point = Coord(31, 121);
    e.replaceRoute([point]);
    expect(
      () => e.replaceRoute([const Coord(double.nan, 121)]),
      throwsArgumentError,
    );
    expect(e.snapshotRoute(), [point]);
  });
  test('fixed mode without a point never starts Android providers', () async {
    final s = AppState();
    await s.init();
    s.engine.fixedMode = true;
    final ok = await s.startSimulation();
    await s.stopSimulation();
    expect(ok, isFalse);
    expect(calls, isNot(contains('mockStart')));
    s.dispose();
  });
  test(
    'first system location is delivered before start reports success',
    () async {
      final s = AppState();
      await s.init();
      s.selectRoute(
        s.saveRoute('fixed', [Geo.wgsToGcj(const Coord(31.2304, 121.4737))]),
      );
      final ok = await s.startSimulation();
      final pushed = calls.contains('mockPush');
      await s.stopSimulation();
      expect(ok, isTrue);
      expect(pushed, isTrue);
      s.dispose();
    },
  );
  test('failed foreground service startup rolls back providers and returns an error', () async {
    final s = AppState();
    await s.init();
    s.selectRoute(s.saveRoute('fixed', [const Coord(31, 121)]));
    failService = true;
    bool? ok;
    Object? error;
    try {
      ok = await s.startSimulation();
    } catch (e) {
      error = e;
    }
    final cleaned = calls.contains('mockStop');
    await s.stopSimulation();
    expect(error, isNull);
    expect(ok, isFalse);
    expect(cleaned, isTrue);
    s.dispose();
  });
  test('route library rejects invalid coordinates before persisting', () async {
    final s = AppState();
    await s.init();
    s.saveRoute('good', [const Coord(31, 121)]);
    expect(
      () => s.saveRoute('bad', [const Coord(999, 121)]),
      throwsArgumentError,
    );
    expect(s.routes.map((r) => r.name), ['good']);
    s.dispose();
  });
}
