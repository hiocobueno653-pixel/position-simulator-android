import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/src/core/models.dart';
import 'package:position_simulator/src/platform/native_bridge.dart';
import 'package:position_simulator/src/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.tinghai.campusrun/native');
  final calls = <String>[];
  bool active = false, overlayStart = false;
  Completer<dynamic>? realFix;
  setUp(() {
    calls.clear();
    active = false;
    overlayStart = false;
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
            case 'takeOverlayStart':
              final pending = overlayStart;
              overlayStart = false;
              return pending;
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
            case 'mockPush':
              active = true;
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
  test('floating start consumes its launch request only once', () async {
    final s = AppState(autoLocate: false);
    await s.init();
    await settle();
    s.selectRoute(s.saveRoute('floating', [const Coord(31.23, 121.47)]));
    calls.clear();
    overlayStart = true;
    NativeBridge.onEvent?.call('onResume', null);
    await settle();
    expect(s.running, isTrue);
    expect(calls.where((c) => c == 'mockStart').length, 1);
    NativeBridge.onEvent?.call('onResume', null);
    await settle();
    expect(calls.where((c) => c == 'mockStart').length, 1);
    await s.stopSimulation();
    s.dispose();
  });
}
