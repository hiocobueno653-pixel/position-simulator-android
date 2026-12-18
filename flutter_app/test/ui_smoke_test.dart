import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/main.dart';
import 'package:position_simulator/src/core/geo.dart';
import 'package:position_simulator/src/core/models.dart';
import 'package:position_simulator/src/platform/amap.dart';
import 'package:position_simulator/src/state/app_state.dart';
import 'package:position_simulator/src/ui/coordinate_dialog.dart';
import 'package:position_simulator/src/ui/ios_dialog.dart';
import 'package:position_simulator/src/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const channel = MethodChannel('com.positionsimulator/native');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'getStatus':
              return {
                'fineLocation': true,
                'mockAllowed': true,
                'locationEnabled': true,
                'overlayAllowed': true,
                'overlayVisible': true,
              };
            case 'amapConfig':
              return {
                'consent': false,
                'hasKey': false,
                'package': 'com.positionsimulator',
                'sha1': 'AA:BB',
              };
            case 'mockStart':
            case 'mockPush':
              return {'ok': true, 'delivered': 2, 'hasSpeed': true, 'speed': 0.0};
            default:
              return true;
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets(
    'AppShell renders all 4 tabs, LiquidTabBar, speed presets, route modes and settings without overflow on 360x640',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final state = AppState(autoLocate: false);
      await state.init();
      final r = state.saveRoute('测试路线', [
        Geo.wgsToGcj(const Coord(31.2304, 121.4737)),
        Geo.wgsToGcj(const Coord(31.2314, 121.4737)),
      ], note: '公园晨跑');
      state.selectRoute(r);
      state.records = [
        const RunRecord(
          id: 1,
          endedAt: 1700000000000,
          routeName: '测试路线',
          distance: 1200,
          steps: 1500,
          laps: 2,
          duration: 480,
          reason: '已完成往返设定趟数 · 正常结束',
        ),
      ];

      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();

      // Home tab renders Liquid Glass Hero, two-stage start & no checkpoint toggle
      expect(find.text('位置模拟'), findsWidgets);
      expect(find.text('模拟起点'), findsOneWidget);
      expect(find.text('打卡点停顿'), findsNothing);
      expect(find.byType(LiquidTabBar), findsOneWidget);

      // Two-stage start: first click mocks start point, second click starts route
      await tester.tap(find.text('模拟起点'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(state.running, isTrue);
      expect(state.waitingRouteStart, isTrue);
      expect(find.text('开始路线'), findsOneWidget);
      await tester.tap(find.text('开始路线'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(state.running, isTrue);
      expect(state.engine.fixedMode, isFalse);
      expect(find.text('停止模拟'), findsOneWidget);
      await tester.tap(find.text('停止模拟'));
      await tester.pumpAndSettle();
      expect(state.running, isFalse);

      // Switch to Routes tab
      await tester.tap(find.text('路线').first);
      await tester.pumpAndSettle();
      expect(find.text('测试路线'), findsOneWidget);
      expect(find.text('公园晨跑'), findsOneWidget);

      // Open 9-item iOS Action Sheet on compact 360x640 screen (must not overflow)
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      expect(find.text('翻转路线顺序'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      // Switch to History tab (long reason tag must wrap without overflow)
      await tester.tap(find.text('记录').first);
      await tester.pumpAndSettle();
      expect(find.text('总里程 · 公里'), findsOneWidget);
      expect(find.text('已完成往返设定趟数 · 正常结束'), findsOneWidget);

      // Switch to Settings tab: no NFC tool, reduceTransparency & hapticFeedback present
      await tester.tap(find.text('设置').first);
      await tester.pumpAndSettle();
      expect(find.text('NFC 工具'), findsNothing);
      expect(find.text('减少透明效果'), findsOneWidget);
      expect(find.text('触感反馈'), findsOneWidget);
      state.setReduceTransparency(true);
      await tester.pumpAndSettle();
      expect(state.reduceTransparency, isTrue);

      state.dispose();
    },
  );

  testWidgets(
    'showCoordinateDialog and showIosActionSheet render cleanly at 1.3x text scale',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Column(
                children: [
                  ElevatedButton(
                    onPressed: () => showCoordinateDialog(
                      ctx,
                      Geo.wgsToGcj(const Coord(31.2304, 121.4737)),
                    ),
                    child: const Text('coord'),
                  ),
                  ElevatedButton(
                    onPressed: () => showIosSheet<int>(
                      ctx,
                      title: '长菜单测试',
                      items: [
                        for (var i = 0; i < 10; i++)
                          IosSheetOption('操作项 $i', value: i),
                      ],
                    ),
                    child: const Text('sheet'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // Coordinate dialog with 3-segment WGS-84 / GCJ-02 / BD-09
      await tester.tap(find.text('coord'));
      await tester.pumpAndSettle();
      expect(find.text('WGS-84'), findsOneWidget);
      expect(find.text('GCJ-02'), findsOneWidget);
      expect(find.text('BD-09'), findsOneWidget);
      await tester.tap(find.text('GCJ-02'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      // 10-item action sheet at 1.3x font scale on 360x640
      await tester.tap(find.text('sheet'));
      await tester.pumpAndSettle();
      expect(find.text('长菜单测试'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'showAmapSettings requires user-entered 32-hex key with no built-in key wording',
    (tester) async {
      String savedKey = '';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'amapConfig') {
              return {
                'consent': true,
                'hasKey': savedKey.length == 32,
                'keyHint': savedKey.length == 32
                    ? '${savedKey.substring(0, 4)}••••${savedKey.substring(28)}'
                    : '',
                'package': 'com.positionsimulator',
                'sha1': 'AA:BB:CC',
              };
            }
            if (call.method == 'amapSetKey') {
              savedKey = '${call.arguments ?? ''}';
              return {
                'consent': true,
                'hasKey': savedKey.length == 32,
                'keyHint': savedKey.length == 32
                    ? '${savedKey.substring(0, 4)}••••${savedKey.substring(28)}'
                    : '',
                'package': 'com.positionsimulator',
                'sha1': 'AA:BB:CC',
              };
            }
            return true;
          });

      final settings = AmapSettings();
      await settings.refresh();

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showAmapSettings(ctx, settings),
                child: const Text('open_amap'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open_amap'));
      await tester.pumpAndSettle();

      expect(find.text('恢复内置 Key'), findsNothing);
      expect(find.textContaining('未配置（需自行填写）'), findsOneWidget);
      expect(find.text('复制包名/SHA1'), findsOneWidget);

      // Invalid key is rejected
      await tester.enterText(find.byType(CupertinoTextField), 'bad-key');
      await tester.tap(find.text('保存 Key'));
      await tester.pumpAndSettle();
      expect(find.text('请输入有效的 32 位高德 Android SDK Key'), findsOneWidget);
      expect(savedKey, isEmpty);

      // Valid 32-hex user key is saved
      const validKey = '0123456789abcdef0123456789abcdef';
      await tester.enterText(find.byType(CupertinoTextField), validKey);
      await tester.tap(find.text('保存 Key'));
      await tester.pumpAndSettle();
      expect(savedKey, validKey);
      expect(settings.hasKey, isTrue);

      // Re-open shows keyHint and allows clearing user key
      await tester.tap(find.text('open_amap'));
      await tester.pumpAndSettle();
      expect(find.textContaining('0123••••cdef'), findsOneWidget);
      await tester.tap(find.text('清除 Key'));
      await tester.pumpAndSettle();
      expect(savedKey, isEmpty);
      expect(settings.hasKey, isFalse);

      settings.dispose();
    },
  );
}
