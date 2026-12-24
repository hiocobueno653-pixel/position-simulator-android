import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/src/core/geo.dart';
import 'package:position_simulator/src/core/models.dart';
import 'package:position_simulator/src/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.wayspace/native');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'getStatus':
              return {
                'fineLocation': true,
                'locationEnabled': true,
                'mockAllowed': true,
                'mockActive': false,
              };
            case 'mockStart':
            case 'mockPush':
              return {'ok': true, 'delivered': 1};
            case 'getRealLocation':
              return {'lat': 31.2304, 'lng': 121.4737, 'accuracy': 5};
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
    'stepBridgeSnapshot publishes cadence only while moving and not paused',
    () async {
      final s = AppState(autoLocate: false);
      await s.init();

      // 待机：不输出步频与运行状态
      expect(s.stepBridgeSnapshot.running, isFalse);
      expect(s.stepBridgeSnapshot.cadence, 0.0);

      s.selectRoute(
        s.saveRoute('环线', [
          Geo.wgsToGcj(const Coord(31.2300, 121.4730)),
          Geo.wgsToGcj(const Coord(31.2300, 121.4740)),
          Geo.wgsToGcj(const Coord(31.2310, 121.4740)),
        ]),
      );

      // 第一次点按：起点定点（静止），不输出步频，步数为 0
      expect(await s.startPointSimulation(), isTrue);
      expect(s.waitingRouteStart, isTrue);
      expect(s.stepBridgeSnapshot.running, isTrue);
      expect(s.stepBridgeSnapshot.cadence, 0.0);
      expect(s.stepBridgeSnapshot.steps, 0);

      // 第二次点按：开始路线移动，输出实际步频
      expect(await s.startRouteAfterPointSimulation(), isTrue);
      final moving = s.stepBridgeSnapshot;
      expect(moving.running, isTrue);
      expect(moving.cadence, greaterThanOrEqualTo(100.0));

      // 暂停：立即停止输出步频与运行状态，避免目标应用继续收到模拟步态
      s.pauseOrResume();
      final paused = s.stepBridgeSnapshot;
      expect(paused.running, isFalse);
      expect(paused.cadence, 0.0);

      // 继续：恢复输出
      s.pauseOrResume();
      expect(s.stepBridgeSnapshot.running, isTrue);
      expect(s.stepBridgeSnapshot.cadence, greaterThanOrEqualTo(100.0));

      await s.stopSimulation();
      expect(s.stepBridgeSnapshot.running, isFalse);
      expect(s.stepBridgeSnapshot.cadence, 0.0);
      s.dispose();
    },
  );

  test('healthWriteSteps flushes accumulated steps cleanly on stop', () async {
    final writes = <Map<String, dynamic>>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'getStatus':
              return {
                'fineLocation': true,
                'locationEnabled': true,
                'mockAllowed': true,
                'mockActive': false,
              };
            case 'healthState':
              return {'status': 3, 'granted': true};
            case 'healthWriteSteps':
              writes.add(Map<String, dynamic>.from(call.arguments as Map));
              return true;
            case 'mockStart':
            case 'mockPush':
              return {'ok': true, 'delivered': 1};
            case 'getRealLocation':
              return {'lat': 31.2304, 'lng': 121.4737, 'accuracy': 5};
            default:
              return true;
          }
        });

    final s = AppState(autoLocate: false);
    await s.init();
    s.setHealthWrite(true);
    await s.refreshHealthState();
    expect(s.healthGranted, isTrue);

    s.selectRoute(
      s.saveRoute('短跑', [
        Geo.wgsToGcj(const Coord(31.2300, 121.4730)),
        Geo.wgsToGcj(const Coord(31.2310, 121.4740)),
      ]),
    );
    expect(await s.startPointSimulation(), isTrue);
    expect(await s.startRouteAfterPointSimulation(), isTrue);
    // 用定点摇杆模式前进一步产生步数，并确保结束时把不足批量的尾段步数冲刷到 Health Connect。
    s.engine.fixedMode = true;
    for (var i = 1; i <= 6; i++) {
      s.engine.stepJoystick(bearingDegrees: 0, intensity: 1.0, dtSeconds: 0.25);
    }
    expect(s.engine.totalStepsIntValue(), greaterThan(0));
    await s.stopSimulation();

    expect(writes, isNotEmpty);
    final totalWritten = writes.fold<int>(
      0,
      (sum, w) => sum + ((w['steps'] as num?)?.toInt() ?? 0),
    );
    expect(totalWritten, s.engine.totalStepsIntValue());
    s.dispose();
  });
}
