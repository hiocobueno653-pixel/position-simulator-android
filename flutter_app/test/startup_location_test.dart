import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/src/core/geo.dart';
import 'package:position_simulator/src/core/models.dart';
import 'package:position_simulator/src/platform/native_bridge.dart';
import 'package:position_simulator/src/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.positionsimulator/native');
  final calls = <String>[];
  final pushArgs = <Map<String, dynamic>>[];
  bool active = false;
  Map<String, dynamic> bgProgress = const {'advanced': 0.0};
  Completer<dynamic>? realFix;
  setUp(() {
    calls.clear();
    pushArgs.clear();
    active = false;
    bgProgress = const {'advanced': 0.0};
    realFix = null;
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          switch (call.method) {
            case 'getStatus':
              return {
                'fineLocation': true,
                'locationEnabled': true,
                'mockAllowed': true,
                'mockActive': active,
              };
            case 'mockRouteProgress':
              final out = bgProgress;
              bgProgress = const {'advanced': 0.0};
              return out;
            case 'getRealLocation':
              return realFix == null
                  ? {
                      'lat': 39.9042,
                      'lng': 116.4074,
                      'altitude': 44,
                      'accuracy': 3,
                    }
                  : realFix!.future;
            case 'mockStart':
              active = true;
              return {'ok': true};
            case 'mockPush':
              active = true;
              if (call.arguments is Map) {
                pushArgs.add(Map<String, dynamic>.from(call.arguments as Map));
              }
              return {'ok': true};
            case 'mockStop':
              active = false;
              return true;
            default:
              return null;
          }
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );
  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test(
    'startup obtains real coordinates without enabling mock providers',
    () async {
      final s = AppState();
      await s.init();
      await settle();
      expect(s.realLocation, const Coord(39.9042, 116.4074, altitude: 44));
      expect(s.showingTarget, isFalse);
      expect(calls, isNot(contains('mockStart')));
      s.dispose();
    },
  );
  test(
    'returning to a running mock session never replaces it with a real fix',
    () async {
      final s = AppState(autoLocate: false);
      await s.init();
      await settle();
      s.selectRoute(s.saveRoute('test', [const Coord(31.23, 121.47)]));
      await s.startSimulation();
      calls.clear();
      NativeBridge.onEvent?.call('onResume', null);
      await settle();
      expect(s.running, isTrue);
      expect(calls, isNot(contains('getRealLocation')));
      await s.stopSimulation();
      s.dispose();
    },
  );
  test(
    'late real fix cannot overwrite a position selected during lookup',
    () async {
      realFix = Completer<dynamic>();
      final s = AppState();
      await s.init();
      await settle();
      expect(s.locatingReal, isTrue);
      s.selectRoute(s.saveRoute('chosen', [const Coord(31.23, 121.47)]));
      realFix!.complete({'lat': 39.9042, 'lng': 116.4074});
      await settle();
      expect(s.showingTarget, isTrue);
      expect(s.realLocation, isNull);
      s.dispose();
    },
  );
  test(
    'overlay startSimulation triggers two-stage start in place without relaunching app',
    () async {
      final s = AppState(autoLocate: false);
      await s.init();
      await settle();
      s.selectRoute(
        s.saveRoute('two-stage', [
          Geo.wgsToGcj(const Coord(31.2300, 121.4730)),
          Geo.wgsToGcj(const Coord(31.2300, 121.4740)),
          Geo.wgsToGcj(const Coord(31.2310, 121.4740)),
        ]),
      );
      calls.clear();
      // 首次点按悬浮窗：仅在起点开启定点模拟
      NativeBridge.onEvent?.call('startSimulation', null);
      await settle();
      expect(s.running, isTrue);
      expect(s.engine.fixedMode, isTrue);
      expect(s.waitingRouteStart, isTrue);
      expect(calls, isNot(contains('takeOverlayStart')));

      // 再次点按悬浮窗：开始沿路线移动并同步路线到后台原生引擎
      NativeBridge.onEvent?.call('startSimulation', null);
      await settle();
      expect(s.running, isTrue);
      expect(s.engine.fixedMode, isFalse);
      expect(s.waitingRouteStart, isFalse);
      expect(calls, contains('mockSetRoute'));

      // 切回前台时吸收后台服务推进的里程
      bgProgress = {
        'advanced': 85.0,
        'traveled': 85.0,
        'reversing': false,
        'laps': 0,
      };
      NativeBridge.onEvent?.call('onResume', null);
      await settle();
      expect(s.engine.traveled, greaterThanOrEqualTo(85.0));

      await s.stopSimulation();
      s.dispose();
    },
  );
  test(
    'startPointSimulation immediately primes exact start point and cancels late real fix',
    () async {
      realFix = Completer<dynamic>();
      final s = AppState();
      await s.init();
      await settle();
      final startWgs = const Coord(31.2300, 121.4730);
      final startMap = Geo.wgsToGcj(startWgs);
      s.engine.replaceRoute([
        startMap,
        Geo.wgsToGcj(const Coord(31.2310, 121.4740)),
      ]);
      // 模拟刚启动时仍处于真实定位展示态，且真实定位请求尚未返回
      s.previewSelectedRoute = false;
      calls.clear();
      pushArgs.clear();

      final ok = await s.startPointSimulation();
      // 模拟真实定位回调在点击模拟起点后迟到返回
      realFix!.complete({'lat': 39.9042, 'lng': 116.4074, 'accuracy': 3});
      await settle();

      expect(ok, isTrue);
      expect(s.running, isTrue);
      expect(s.showingTarget, isTrue);
      expect(s.waitingRouteStart, isTrue);
      expect(s.realLocation, isNull);
      expect(calls, contains('cancelRealLocation'));
      expect(pushArgs, isNotEmpty);
      expect(pushArgs.first['prime'], isTrue);
      expect(
        Geo.distance(
          startWgs,
          Coord(
            (pushArgs.first['lat'] as num).toDouble(),
            (pushArgs.first['lng'] as num).toDouble(),
          ),
        ),
        lessThan(0.5),
      );
      await s.stopSimulation();
      s.dispose();
    },
  );
}
