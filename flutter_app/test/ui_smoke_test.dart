import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/main.dart';
import 'package:position_simulator/src/core/geo.dart';
import 'package:position_simulator/src/core/models.dart';
import 'package:position_simulator/src/core/nfc_card.dart';
import 'package:position_simulator/src/platform/amap.dart';
import 'package:position_simulator/src/state/app_state.dart';
import 'package:position_simulator/src/ui/coordinate_dialog.dart';
import 'package:position_simulator/src/ui/prism_kit.dart';
import 'package:position_simulator/src/ui/prism_l10n.dart';
import 'package:prism_ui/prism_ui.dart';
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
              return {
                'ok': true,
                'delivered': 2,
                'hasSpeed': true,
                'speed': 0.0,
              };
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
    'PrismApp & NavigationDock render all 4 tabs, two-stage start, and theme controls without overflow on 360x640',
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

      // Home tab uses PrismApp + NavigationDock, two-stage start & no checkpoint toggle
      expect(find.byType(PrismApp), findsOneWidget);
      expect(find.byType(NavigationDock), findsOneWidget);
      expect(find.text('位置模拟'), findsOneWidget);
      expect(find.text('模拟起点'), findsOneWidget);
      expect(find.text('打卡点停顿'), findsNothing);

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

      // Tuning lives on level-2 pages reached from Home, not stacked on it
      expect(find.text('速度'), findsNothing);
      expect(find.text('循环次数'), findsNothing);
      await tester.ensureVisible(find.text('运动参数'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('运动参数'));
      await tester.pumpAndSettle();
      expect(find.text('速度'), findsOneWidget);
      expect(find.text('循环次数'), findsOneWidget);
      expect(find.text('路线模式'), findsOneWidget);
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('定位输出与海拔'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('定位输出与海拔'));
      await tester.pumpAndSettle();
      expect(find.text('报告精度'), findsOneWidget);
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('权限与定位环境'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('权限与定位环境'));
      await tester.pumpAndSettle();
      expect(find.text('精确定位权限'), findsOneWidget);
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();

      // Switch to Routes tab via NavigationDock
      await tester.tap(find.text('路线').last);
      await tester.pumpAndSettle();
      expect(find.text('测试路线'), findsOneWidget);
      expect(find.textContaining('公园晨跑'), findsOneWidget);

      // Switch to History tab
      await tester.tap(find.text('记录').last);
      await tester.pumpAndSettle();
      expect(find.text('总里程 · 公里'), findsOneWidget);
      expect(find.text('已完成往返设定趟数 · 正常结束'), findsOneWidget);

      // Switch to Settings tab: it is a hub of level-2 entries, not a dumping ground
      await tester.tap(find.text('设置').last);
      await tester.pumpAndSettle();
      expect(find.text('NFC 工具'), findsNothing);
      expect(find.text('外观与主题'), findsOneWidget);
      expect(find.text('高德地图设置'), findsOneWidget);
      expect(find.text('地形海拔数据'), findsOneWidget);
      expect(find.text('外观模式'), findsNothing);

      // NFC 卡片入口 → 二级 NFC 页面
      expect(find.text('NFC 卡片'), findsOneWidget);
      await tester.ensureVisible(find.text('NFC 卡片'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('NFC 卡片'));
      await tester.pumpAndSettle();
      expect(find.text('读取 NFC 标签'), findsOneWidget);
      expect(find.text('还没有保存的 NFC 卡片'), findsOneWidget);
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();

      // Drill into the level-2 appearance page
      await tester.scrollUntilVisible(
        find.text('外观与主题'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('外观与主题'));
      await tester.pumpAndSettle();
      expect(find.text('外观模式'), findsOneWidget);
      expect(find.text('色彩风格'), findsOneWidget);
      expect(find.text('主题主色'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('减少透明效果'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.text('减少透明效果'), findsOneWidget);

      state.setThemeModeIndex(2); // dark mode
      state.setColorStyleIndex(1); // tinted style
      state.setReduceTransparency(true);
      await tester.pumpAndSettle();
      expect(state.themeModeIndex, 2);
      expect(state.colorStyleIndex, 1);
      expect(state.reduceTransparency, isTrue);

      state.dispose();
    },
  );

  testWidgets(
    'showCoordinateDialog renders cleanly under PrismApp at 1.3x text scale',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        PrismApp(
          theme: buildPrismTheme(
            seedColor: const Color(0xFF007AFF),
            brightness: Brightness.light,
            style: ColorStyle.vivid,
          ),
          textScale: 1.3,
          localizationsDelegates: const [AppUiLocalizations.delegate],
          builder: (ctx, child) {
            final size = MediaQuery.sizeOf(ctx);
            return ViewScope(size: size, isMobile: true, child: child!);
          },
          home: Builder(
            builder: (ctx) => Surface(
              color: ctx.colorScheme.surface,
              child: Center(
                child: FilledButton(
                  onPressed: () => showCoordinateDialog(
                    ctx,
                    Geo.wgsToGcj(const Coord(31.2304, 121.4737)),
                  ),
                  child: const Text('coord'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('coord'));
      await tester.pumpAndSettle();
      expect(find.text('WGS-84'), findsOneWidget);
      expect(find.text('GCJ-02'), findsOneWidget);
      expect(find.text('BD-09'), findsOneWidget);
      await tester.tap(find.text('GCJ-02'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'showAmapSettings requires user-entered 32-hex key with no built-in key wording',
    (tester) async {
      var savedKey = '';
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
        PrismApp(
          theme: buildPrismTheme(
            seedColor: const Color(0xFF007AFF),
            brightness: Brightness.light,
            style: ColorStyle.vivid,
          ),
          localizationsDelegates: const [AppUiLocalizations.delegate],
          builder: (ctx, child) {
            final size = MediaQuery.sizeOf(ctx);
            return ViewScope(size: size, isMobile: true, child: child!);
          },
          home: Builder(
            builder: (ctx) => Surface(
              color: ctx.colorScheme.surface,
              child: Center(
                child: FilledButton(
                  onPressed: () => showAmapSettings(ctx, settings),
                  child: const Text('open_amap'),
                ),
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
      await tester.enterText(find.byType(TextField), 'bad-key');
      await tester.tap(find.text('保存 Key'));
      await tester.pumpAndSettle();
      expect(find.text('请输入有效的 32 位高德 Android SDK Key'), findsOneWidget);
      expect(savedKey, isEmpty);

      // Valid 32-hex user key is saved
      const validKey = '0123456789abcdef0123456789abcdef';
      await tester.enterText(find.byType(TextField), validKey);
      await tester.tap(find.text('保存 Key'));
      await tester.pumpAndSettle();
      expect(savedKey, validKey);
      expect(settings.hasKey, isTrue);

      settings.dispose();
    },
  );

  testWidgets(
    'NFC card delete asks for confirmation and removes the card after confirming',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final state = AppState(autoLocate: false);
      await state.init();
      state.addNfcCard(
        name: '碰一下',
        bytes: NdefCodec.uri('https://example.com/open').toList(),
        records: const [NdefRecordView('uri', 'https://example.com/open')],
      );

      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();

      // 设置 → NFC 卡片
      await tester.tap(find.text('设置').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('NFC 卡片'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('NFC 卡片'));
      await tester.pumpAndSettle();
      expect(find.text('碰一下'), findsOneWidget);

      // ⋯ → 删除 → 取消：卡片保留
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(find.text('删除 NFC 卡片'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(state.nfcCards, hasLength(1));

      // 再次删除并确认：卡片移除，回到空状态
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(state.nfcCards, isEmpty);
      expect(state.nfcHceCardId, isNull);
      expect(find.text('还没有保存的 NFC 卡片'), findsOneWidget);

      state.dispose();
    },
  );
}
