import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/src/core/models.dart';
import 'package:position_simulator/src/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('AppState saveRoute / selectRoute / default ring', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.init();
    final r = s.saveRoute('r', [
      const Coord(31.230416, 121.473701),
      const Coord(31.231416, 121.473701),
    ]);
    s.selectRoute(r);
    expect(s.routes.length, 1);
    expect(s.engine.routeSize, 2);
    s.engine.buildDefaultRouteAround(const Coord(31.230416, 121.473701), 40.0);
    final r2 = s.saveRoute('默认环形路线', s.engine.snapshotRoute());
    s.selectRoute(r2);
    expect(s.routes.length, 2);
    expect(s.engine.routeSize, 36);
    expect(s.engine.routeLength, greaterThan(200));
  });
}
