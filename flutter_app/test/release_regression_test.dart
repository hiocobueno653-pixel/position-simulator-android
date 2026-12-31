import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/main.dart';
import 'package:position_simulator/src/core/engine.dart';
import 'package:position_simulator/src/core/geo.dart';
import 'package:position_simulator/src/core/models.dart';
import 'package:position_simulator/src/core/nfc_card.dart';
import 'package:position_simulator/src/core/route_geometry.dart';
import 'package:position_simulator/src/platform/amap.dart';
import 'package:position_simulator/src/platform/native_bridge.dart';
import 'package:position_simulator/src/state/app_state.dart';
import 'package:position_simulator/src/ui/about_page.dart';
import 'package:position_simulator/src/ui/coordinate_dialog.dart';
import 'package:position_simulator/src/ui/prism_kit.dart';
import 'package:position_simulator/src/ui/prism_l10n.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const channel = MethodChannel('com.wayspace/native');

  Map<String, dynamic> status({
    bool fineLocation = true,
    bool mockActive = false,
    bool hasNfc = true,
    bool hceActive = false,
    String hceCardId = '',
    bool hcePreferred = false,
  }) => {
    'fineLocation': fineLocation,
    'mockAllowed': true,
    'locationEnabled': true,
    'overlayAllowed': true,
    'overlayVisible': true,
    'mockActive': mockActive,
    'hasNfc': hasNfc,
    'nfcEnabled': true,
    'hceSupported': true,
    'hceActive': hceActive,
    'hceCardId': hceCardId,
    'hcePreferred': hcePreferred,
  };

  void mockChannel(Future<dynamic> Function(MethodCall call)? handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (handler != null) {
            final handled = await handler(call);
            if (handled != null) return handled;
          }
          switch (call.method) {
            case 'getStatus':
              return status();
            case 'amapConfig':
              return {
                'consent': false,
                'hasKey': false,
                'keyHint': '',
                'package': 'com.wayspace',
                'sha1': 'AA:BB',
              };
            case 'mockStart':
              return {
                'ok': true,
                'providers': ['gps'],
              };
            case 'mockPush':
              return {'ok': true, 'delivered': 1};
            case 'getRealLocation':
              return {'lat': 31.2304, 'lng': 121.4737, 'accuracy': 5};
            default:
              return true;
          }
        });
  }

  setUpAll(() {
    WidgetController.hitTestWarningShouldBeFatal = true;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  List<Coord> twoPointRoute() => [
    Geo.wgsToGcj(const Coord(31.2300, 121.4730)),
    Geo.wgsToGcj(const Coord(31.2310, 121.4740)),
  ];

  // ---------------------------------------------------------------------------
  // 高德隐私弹窗：遮罩关闭 / 系统返回 / 连续点击 / 链接失败
  // ---------------------------------------------------------------------------

  Future<void> openConsentFromConsole(WidgetTester tester) async {
    final scroll = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('启用高德真实地图'),
      120,
      scrollable: scroll,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('启用高德真实地图'));
    await tester.pumpAndSettle();
    expect(find.text('使用高德地图'), findsOneWidget);
  }

  testWidgets(
    'privacy consent barrier dismiss and system back close without granting',
    (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      var consentCalls = 0;
      mockChannel((call) async {
        if (call.method == 'amapSetConsent') {
          consentCalls++;
          return null;
        }
        return null;
      });
      final state = AppState(autoLocate: false);
      await state.init();
      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();

      await openConsentFromConsole(tester);
      // 点击遮罩关闭：视为暂不同意。
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(find.text('使用高德地图'), findsNothing);
      expect(state.maps.consent, isFalse);
      expect(consentCalls, 0);

      await openConsentFromConsole(tester);
      // 系统返回键关闭：同样不写入授权。
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('使用高德地图'), findsNothing);
      expect(state.maps.consent, isFalse);
      expect(consentCalls, 0);
      state.dispose();
    },
  );

  testWidgets(
    'privacy consent rapid double tap submits once and link failure shows guidance',
    (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      var consent = false;
      var setCalls = 0;
      mockChannel((call) async {
        switch (call.method) {
          case 'amapConfig':
            return {
              'consent': consent,
              'hasKey': false,
              'keyHint': '',
              'package': 'com.wayspace',
              'sha1': 'AA:BB',
            };
          case 'amapSetConsent':
            setCalls++;
            await Future<void>.delayed(const Duration(milliseconds: 20));
            consent = call.arguments == true;
            return {
              'consent': consent,
              'hasKey': false,
              'keyHint': '',
              'package': 'com.wayspace',
              'sha1': 'AA:BB',
            };
          case 'openUrl':
            throw PlatformException(
              code: 'NATIVE_ERROR',
              message: 'no browser',
            );
          default:
            return null;
        }
      });
      final state = AppState(autoLocate: false);
      await state.init();
      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();

      await openConsentFromConsole(tester);
      // 连续触发两次「同意并继续」：只提交一次授权，且不会二次 pop 关闭下层页面。
      // （真实 UI 在首次 pop 后按钮已不可命中；这里直接调用回调验证弹窗自身的重入保护。）
      final agreeButton = tester.widget<TextButton>(
        find.ancestor(
          of: find.text('同意并继续'),
          matching: find.byType(TextButton),
        ),
      );
      agreeButton.onPressed!();
      agreeButton.onPressed!();
      await tester.pumpAndSettle();
      expect(setCalls, 1);
      expect(state.maps.consent, isTrue);
      expect(find.text('使用高德地图'), findsNothing);
      // 已同意但尚未填写 Key：自动进入高德设置页并提示填写 Key，而不是宣称地图已启用。
      expect(find.text('高德地图设置'), findsOneWidget);
      expect(find.text('本机 Key：未配置（需自行填写）'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 返回开始页并重置为未同意，验证隐私政策链接打开失败时的提示。
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      consent = false;
      await state.maps.refresh();
      await tester.pumpAndSettle();
      expect(state.maps.consent, isFalse);
      await openConsentFromConsole(tester);
      await tester.tap(find.text('查看高德隐私政策'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('无法打开浏览器'), findsOneWidget);
      expect(
        find.textContaining('https://lbs.amap.com/pages/privacy/'),
        findsWidgets,
      );
      await tester.tap(find.text('暂不使用'));
      await tester.pumpAndSettle();
      expect(state.maps.consent, isFalse);
      state.dispose();
    },
  );

  // ---------------------------------------------------------------------------
  // 坐标弹窗横屏：按钮可达且点击确实关闭弹窗
  // ---------------------------------------------------------------------------

  testWidgets(
    'coordinate dialog works in landscape 640x360 without autofocus keyboard',
    (tester) async {
      tester.view.physicalSize = const Size(640, 360);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      mockChannel(null);
      Coord? result;
      var completed = false;
      await tester.pumpWidget(
        PrismApp(
          theme: buildPrismTheme(
            seedColor: const Color(0xFF007AFF),
            brightness: Brightness.light,
            style: ColorStyle.vivid,
          ),
          localizationsDelegates: const [AppUiLocalizations.delegate],
          builder: (ctx, child) {
            final size = MediaQuery.sizeOf(ctx);
            return ViewScope(
              size: size,
              isMobile: false,
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: Builder(
            builder: (ctx) => Surface(
              color: const Color(0xFFFFFFFF),
              child: Center(
                child: FilledButton(
                  onPressed: () async {
                    result = await showCoordinateDialog(
                      ctx,
                      Geo.wgsToGcj(const Coord(31.2304, 121.4737)),
                    );
                    completed = true;
                  },
                  child: const Text('open_coord'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open_coord'));
      await tester.pumpAndSettle();
      expect(find.text('输入坐标'), findsOneWidget);
      // 短屏不自动聚焦，避免键盘把表单压缩到不可用。
      expect(
        tester.widget<TextField>(find.byType(TextField).first).autofocus,
        isFalse,
      );
      expect(tester.takeException(), isNull);
      // 滚动到操作栏并点击取消：必须真正关闭弹窗并返回 null。
      await tester.scrollUntilVisible(
        find.text('取消'),
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('输入坐标'), findsNothing);
      expect(completed, isTrue);
      expect(result, isNull);
    },
  );

  // ---------------------------------------------------------------------------
  // 后台服务异步启动失败 → 回滚；首次定位失败不写空记录；多次启停
  // ---------------------------------------------------------------------------

  test('foreground service failure (async ok:false) rolls back providers and reports reason', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final calls = <String>[];
    mockChannel((call) async {
      switch (call.method) {
        case 'mockStart':
          calls.add('mockStart');
          return {
            'ok': true,
            'providers': ['gps'],
          };
        case 'startKeepAlive':
          calls.add('startKeepAlive');
          return {'ok': false, 'error': '系统限制在后台启动定位服务，请回到应用内再试'};
        case 'mockStop':
          calls.add('mockStop');
          return true;
        case 'stopKeepAlive':
          calls.add('stopKeepAlive');
          return true;
        default:
          return null;
      }
    });
    final s = AppState(autoLocate: false);
    await s.init();
    s.selectRoute(s.saveRoute('测试路线', twoPointRoute()));
    final ok = await s.startPointSimulation();
    expect(ok, isFalse);
    expect(s.message, contains('系统限制在后台启动定位服务'));
    expect(s.running, isFalse);
    expect(s.records, isEmpty);
    expect(
      calls,
      containsAllInOrder([
        'mockStart',
        'startKeepAlive',
        'stopKeepAlive',
        'mockStop',
      ]),
    );
    s.dispose();
  });

  test(
    'failed first location push does not save an empty run record',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      mockChannel((call) async {
        if (call.method == 'mockPush') {
          return {'ok': false, 'error': '系统定位已关闭，模拟已停止'};
        }
        return null;
      });
      final s = AppState(autoLocate: false);
      await s.init();
      s.selectRoute(s.saveRoute('测试路线', twoPointRoute()));
      expect(await s.startPointSimulation(), isFalse);
      expect(s.records, isEmpty);
      expect(s.running, isFalse);
      // 失败后的停止不应补写一条 0 秒空记录。
      await s.stopSimulation();
      expect(s.records, isEmpty);
      s.dispose();
    },
  );

  test(
    'multiple start / pause / resume / stop / restart cycles stay consistent',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      var mockStartCalls = 0;
      var mockStopCalls = 0;
      mockChannel((call) async {
        switch (call.method) {
          case 'mockStart':
            mockStartCalls++;
            return {
              'ok': true,
              'providers': ['gps'],
            };
          case 'mockStop':
            mockStopCalls++;
            return true;
          default:
            return null;
        }
      });
      final s = AppState(autoLocate: false);
      await s.init();
      s.selectRoute(s.saveRoute('测试路线', twoPointRoute()));

      for (var round = 1; round <= 2; round++) {
        expect(await s.startPointSimulation(), isTrue);
        expect(s.waitingRouteStart, isTrue);
        expect(await s.startRouteAfterPointSimulation(), isTrue);
        expect(s.running, isTrue);
        s.pauseOrResume();
        expect(s.engine.userPaused, isTrue);
        s.pauseOrResume();
        expect(s.engine.userPaused, isFalse);
        await s.stopSimulation();
        expect(s.running, isFalse);
        expect(s.records, hasLength(round));
        expect(s.records.first.reason, '手动停止');
      }
      expect(mockStartCalls, 2);
      expect(mockStopCalls, 2);
      s.dispose();
    },
  );

  // ---------------------------------------------------------------------------
  // 6.1.3 历史数据迁移兼容
  // ---------------------------------------------------------------------------

  test(
    'loads 6.1.3-era stored routes, records, NFC cards, config and prefs',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final cfg = EngineConfig(
        speed: 3.1,
        cadence: 162,
        loopCount: 2,
        activityMode: 'walk',
        closedRoute: true,
        altitudeMeters: 12,
      );
      final pts = [
        const Coord(31.2304, 121.4737),
        const Coord(31.2314, 121.4737),
      ];
      final saved = SavedRoute(
        id: 'route-1',
        name: '旧版路线',
        points: pts,
        updatedAt: 1700000000000,
        favorite: true,
        note: '旧备注',
      );
      const record = RunRecord(
        id: 1700000001000,
        endedAt: 1700000002000,
        routeName: '旧版路线',
        distance: 1234.5,
        steps: 1800,
        laps: 1,
        duration: 600,
        reason: '手动停止',
        activityMode: 'run',
      );
      final card = NfcCard(
        id: 'nfc_old',
        name: '旧卡片',
        bytes: NdefCodec.uri('https://example.com/old').toList(),
        records: const [NdefRecordView('uri', 'https://example.com/old')],
        uid: 'AA:BB',
        tech: 'Ndef',
        createdAt: 1700000000000,
      );
      SharedPreferences.setMockInitialValues({
        'position_simulator.config.v1': jsonEncode(cfg.toJson()),
        'position_simulator.route.v1': jsonEncode([
          {'lat': pts[0].lat, 'lng': pts[0].lng},
          {'lat': pts[1].lat, 'lng': pts[1].lng},
        ]),
        'position_simulator.routes.v1': jsonEncode([saved.toJson()]),
        'position_simulator.selected.v1': 'route-1',
        'position_simulator.records.v1': jsonEncode([record.toJson()]),
        'position_simulator.nfc.cards.v1': jsonEncode([card.toJson()]),
        'position_simulator.nfc.hceCard.v1': 'nfc_old',
        'position_simulator.motion.enabled': true,
        'position_simulator.motion.profile': 2,
        'position_simulator.health.writeSteps': true,
        'terrain.consent': true,
        'position_simulator.ui.themeMode': 2,
        'position_simulator.ui.colorStyle': 1,
        'position_simulator.ui.seedColor': 0xFF34C759,
        'position_simulator.ui.pureBlackDark': true,
        'position_simulator.ui.textScaleMode': 1,
        'position_simulator.ui.textScaleValue': 1.2,
      });
      mockChannel((call) async {
        if (call.method == 'getStatus') {
          return status(
            hceActive: true,
            hceCardId: 'nfc_old',
            hcePreferred: true,
          );
        }
        return null;
      });
      final s = AppState(autoLocate: false);
      await s.init();
      expect(s.engine.speed, 3.1);
      expect(s.engine.cadence, 162);
      expect(s.engine.loopCount, 2);
      expect(s.engine.activityMode, 'walk');
      expect(s.engine.altitudeMeters, 12);
      expect(s.engine.routeSize, 2);
      expect(s.sortedRoutes.single.name, '旧版路线');
      expect(s.selectedId, 'route-1');
      expect(s.records.single.distance, 1234.5);
      expect(s.nfcCards.single.name, '旧卡片');
      expect(s.nfcHceCardId, 'nfc_old');
      expect(s.motion.enabled, isTrue);
      expect(s.motion.profile, 2);
      expect(s.healthWrite, isTrue);
      expect(s.elevationConsent, isTrue);
      expect(s.themeModeIndex, 2);
      expect(s.colorStyleIndex, 1);
      expect(s.seedColorValue, 0xFF34C759);
      expect(s.pureBlackDark, isTrue);
      expect(s.textScaleValue, 1.2);
      // 6.1.4 新增的待补写键不存在时安全为空。
      expect(s.healthPendingSteps, 0);
      s.dispose();
    },
  );

  test(
    'corrupted single UI preference falls back without discarding other prefs',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({
        'position_simulator.ui.seedColor': 'not-an-int',
        'position_simulator.ui.themeMode': 2,
        'position_simulator.ui.pureBlackDark': true,
        'position_simulator.ui.textScaleValue': 1.3,
      });
      mockChannel(null);
      final s = AppState(autoLocate: false);
      await s.init();
      expect(s.seedColorValue, 0xFF007AFF);
      expect(s.themeModeIndex, 2);
      expect(s.pureBlackDark, isTrue);
      expect(s.textScaleValue, 1.3);
      s.dispose();
    },
  );

  // ---------------------------------------------------------------------------
  // 定点微调几何重建 / 暂停 / 路线编辑
  // ---------------------------------------------------------------------------

  test(
    'fixed-point nudge rebuilds route geometry and pause blocks nudging',
    () {
      final e = CampusRunEngine(nowProvider: () => 0)..fixedMode = true;
      final pts = twoPointRoute();
      e.replaceRoute(pts);
      expect(e.start(0), isTrue);
      e.togglePause(0);
      final pausedStart = e.snapshotRoute().first;
      e.nudgeFixedBy(5, 0);
      expect(e.snapshotRoute().first, pausedStart, reason: '暂停时方向键不应移动位置');
      e.togglePause(0);
      e.nudgeFixedBy(10, 0);
      final moved = e.snapshotRoute().first;
      expect(moved, isNot(pts.first));
      expect(e.beginRouteFromFixed(1000), isTrue);
      // 开始路线后应停留在微调后的新起点，而不是跳回旧起点。
      expect(e.currentCoordinate(), moved);
      expect(
        e.routeLength,
        RouteGeometry.build(e.snapshotRoute(), closed: e.closedRoute).length,
      );
      e.stop();
    },
  );

  test('renaming / duplicating a short closed route still works after switching to one-way', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    mockChannel(null);
    final s = AppState(autoLocate: false);
    await s.init();
    // 两点相距约 16 米：闭合周长约 32 米（≥30 米），开放单程不足 30 米。
    final a = Geo.wgsToGcj(const Coord(31.2300, 121.4730));
    final b = Geo.wgsToGcj(const Coord(31.2300, 121.47316));
    final r = s.saveRoute('短环线', [a, b]);
    s.engine.closedRoute = false; // 切换为单程模式
    final renamed = s.saveRoute('新名字', r.points, id: r.id, note: '新备注');
    expect(renamed.name, '新名字');
    expect(renamed.note, '新备注');
    final copy = s.duplicateRoute(r.id);
    expect(copy, isNotNull);
    expect(copy!.name, '新名字 副本');
    s.dispose();
  });

  // ---------------------------------------------------------------------------
  // 定位在途等待 / 权限拒绝 / 关于页版本比较 / 地图状态聚合 / NFC 写卡迟到结果
  // ---------------------------------------------------------------------------

  test('startPointSimulation waits for an in-flight real location instead of failing immediately', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final gate = Completer<void>();
    var locateCalls = 0;
    mockChannel((call) async {
      if (call.method == 'getRealLocation') {
        locateCalls++;
        await gate.future;
        return {'lat': 31.2304, 'lng': 121.4737, 'accuracy': 5};
      }
      return null;
    });
    final s = AppState(autoLocate: false);
    await s.init();
    final locate = s.locateReal(requestPermission: true);
    await Future<void>.delayed(Duration.zero);
    expect(s.locatingReal, isTrue);
    final start = s.startPointSimulation();
    await Future<void>.delayed(Duration.zero);
    gate.complete();
    expect(await start, isTrue);
    await locate;
    expect(locateCalls, 1);
    expect(s.running, isTrue);
    expect(s.engine.routeSize, 1);
    await s.stopSimulation();
    s.dispose();
  });

  test(
    'denied location permission stops startup and reports a clear message',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      var permissionRequests = 0;
      mockChannel((call) async {
        switch (call.method) {
          case 'getStatus':
            return status(fineLocation: false);
          case 'requestLocationPermission':
            permissionRequests++;
            return {'granted': false, 'permanentlyDenied': true};
          default:
            return null;
        }
      });
      final s = AppState(autoLocate: false);
      await s.init();
      s.selectRoute(s.saveRoute('测试路线', twoPointRoute()));
      expect(await s.startPointSimulation(), isFalse);
      expect(permissionRequests, 1);
      expect(s.running, isFalse);
      expect(s.message, isNotNull);
      s.dispose();
    },
  );

  test('about page version comparison handles prerelease and 4th segment', () {
    expect(AboutPage.isNewerVersion('v6.2.0', '6.2.0-beta.1'), isTrue);
    expect(AboutPage.isNewerVersion('v6.1.4', '6.1.4'), isFalse);
    expect(AboutPage.isNewerVersion('v6.1.4.1', '6.1.4'), isTrue);
    expect(AboutPage.isNewerVersion('v6.1.3', '6.1.4'), isFalse);
    expect(AboutPage.isNewerVersion('v6.1.4-beta.2', '6.1.4-beta.1'), isTrue);
    expect(AboutPage.isNewerVersion('v6.1.4-beta.1', '6.1.4'), isFalse);
  });

  test('AmapSettings aggregates multiple live map views and falls back on unregister', () {
    final s = AmapSettings();
    s.reportMapStatus(AmapMapStatus.loaded, owner: 'home');
    expect(s.mapStatus, AmapMapStatus.loaded);
    s.reportMapStatus(
      AmapMapStatus.error,
      error: 'editor failed',
      owner: 'editor',
    );
    expect(s.mapStatus, AmapMapStatus.error);
    expect(s.mapError, 'editor failed');
    s.unregisterMap('editor');
    expect(s.mapStatus, AmapMapStatus.loaded);
    expect(s.mapError, isNull);
    s.unregisterMap('home');
    expect(s.mapStatus, AmapMapStatus.idle);
    // 兼容旧调用（不传 owner）。
    s.reportMapStatus(AmapMapStatus.loading);
    expect(s.mapStatus, AmapMapStatus.loading);
    s.dispose();
  });

  test('late NFC write result after cancelling is ignored', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    mockChannel((call) async {
      if (call.method == 'nfcPrepareWrite') return {'ok': true};
      return null;
    });
    final s = AppState(autoLocate: false);
    await s.init();
    final res = await s.nfcWriteTag(
      content: 'https://example.com/write',
      uriMode: true,
    );
    expect(res['ok'], isTrue);
    expect(s.nfcWriting, isTrue);
    await s.nfcCancelWrite();
    expect(s.nfcWriting, isFalse);
    expect(s.nfcWriteStatus, '已取消写入');
    NativeBridge.onEvent?.call('nfcWriteResult', {
      'ok': true,
      'message': '写入成功，已读回核验',
    });
    expect(s.nfcWriteStatus, '已取消写入');
    s.dispose();
  });

  // ---------------------------------------------------------------------------
  // 320dp + 1.4x 字号：HCE 激活态卡片行不溢出
  // ---------------------------------------------------------------------------

  testWidgets(
    'active HCE card row does not overflow at 320px width with 1.4x text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final card = NfcCard(
        id: 'nfc_hce',
        name: '一张名称很长而且正在手机模拟的 NFC 卡片',
        bytes: NdefCodec.uri('https://example.com/hce').toList(),
        records: const [NdefRecordView('uri', 'https://example.com/hce')],
      );
      SharedPreferences.setMockInitialValues({
        'position_simulator.nfc.cards.v1': jsonEncode([card.toJson()]),
        'position_simulator.nfc.hceCard.v1': 'nfc_hce',
      });
      mockChannel((call) async {
        if (call.method == 'getStatus') {
          return status(
            hceActive: true,
            hceCardId: 'nfc_hce',
            hcePreferred: true,
          );
        }
        return null;
      });
      final state = AppState(autoLocate: false);
      await state.init();
      state.setTextScaleMode(1);
      state.setTextScaleValue(1.4);
      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();
      await tester.tap(find.text('NFC').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('模拟中'), findsOneWidget);
      expect(find.byTooltip('更多'), findsOneWidget);
      state.dispose();
    },
  );
}
