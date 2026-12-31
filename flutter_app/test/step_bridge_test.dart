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
    expect(s.healthWrittenSteps, s.engine.totalStepsIntValue());
    expect(
      (writes.first['cadence'] as num?)?.toDouble() ?? 0.0,
      greaterThan(0),
    );
    s.dispose();
  });

  test('granting Health Connect permission auto-enables healthWrite and failed background writes retry on resume', () async {
    var granted = false;
    var failWrite = true;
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
              return {'status': 3, 'granted': granted};
            case 'healthRequestPermission':
              granted = true;
              return {
                'ok': true,
                'status': 3,
                'method': 'permission_controller',
              };
            case 'healthWriteSteps':
              final args = Map<String, dynamic>.from(call.arguments as Map);
              if (failWrite) {
                return {'ok': false, 'error': '系统限制后台写入健康连接，回到前台后自动补写'};
              }
              writes.add(args);
              return {'ok': true, 'steps': args['steps']};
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
    expect(s.healthGranted, isFalse);
    expect(s.healthWrite, isFalse);

    // 完成授权后自动开启 healthWrite，无需再手动拨开关。
    await s.requestHealthPermission();
    expect(s.healthGranted, isTrue);
    expect(s.healthWrite, isTrue);

    s.selectRoute(
      s.saveRoute('补写测试', [
        Geo.wgsToGcj(const Coord(31.2300, 121.4730)),
        Geo.wgsToGcj(const Coord(31.2310, 121.4740)),
      ]),
    );
    expect(await s.startPointSimulation(), isTrue);
    expect(await s.startRouteAfterPointSimulation(), isTrue);
    s.engine.fixedMode = true;
    for (var i = 1; i <= 6; i++) {
      s.engine.stepJoystick(bearingDegrees: 0, intensity: 1.0, dtSeconds: 0.25);
    }
    final expectedSteps = s.engine.totalStepsIntValue();
    expect(expectedSteps, greaterThan(0));

    // 后台写入失败时进入待补写队列并记录错误，不丢步数。
    await s.stopSimulation();
    expect(writes, isEmpty);
    expect(s.healthPendingSteps, expectedSteps);
    expect(s.healthLastError, contains('后台写入'));

    // 回到前台恢复写入后，刷新状态自动补写队列。
    failWrite = false;
    await s.refreshHealthState();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(s.healthPendingSteps, 0);
    expect(s.healthWrittenSteps, expectedSteps);
    expect(s.healthLastError, isNull);
    expect(writes, hasLength(1));

    // 一键测试写入 10 步与步频：只写入测试记录，不计入“本次已写入”统计。
    final testRes = await s.testHealthWrite();
    expect(testRes['ok'], isTrue);
    expect(s.healthWrittenSteps, expectedSteps);
    expect(writes, hasLength(2));
    expect(writes.last['steps'], 10);
    s.dispose();
  });
}
