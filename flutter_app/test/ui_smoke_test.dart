import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/main.dart';
import 'package:position_simulator/src/core/geo.dart';
import 'package:position_simulator/src/core/models.dart';
import 'package:position_simulator/src/core/nfc_card.dart';
import 'package:position_simulator/src/platform/amap.dart';
import 'package:position_simulator/src/platform/native_bridge.dart';
import 'package:position_simulator/src/state/app_state.dart';
import 'package:position_simulator/src/ui/coordinate_dialog.dart';
import 'package:position_simulator/src/ui/prism_kit.dart';
import 'package:position_simulator/src/ui/prism_l10n.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const channel = MethodChannel('com.wayspace/native');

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
                'consent': true,
                'hasKey': true,
                'package': 'com.wayspace',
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

      // 开始页控制台：PrismApp + NavigationDock + 二段式模拟
      expect(find.byType(PrismApp), findsOneWidget);
      expect(find.byType(NavigationDock), findsOneWidget);
      expect(find.text('WaySpace'), findsOneWidget);
      expect(find.text('模拟起点'), findsOneWidget);
      expect(find.text('打卡点停顿'), findsNothing);
      // 环境已就绪（权限、高德 Key、悬浮窗全部满足）时不显示准备清单
      expect(find.textContaining('开始前还差'), findsNothing);

      // 速度档位：直接集成在控制卡内，应用内随时切换
      expect(find.text('快跑'), findsOneWidget);
      await tester.ensureVisible(find.text('快跑'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('快跑'));
      await tester.pumpAndSettle();
      expect(state.engine.speed, closeTo(4.2, 0.01));
      expect(state.activeSpeedPreset?.label, '快跑');
      await tester.tap(find.text('慢跑'));
      await tester.pumpAndSettle();
      expect(state.engine.speed, closeTo(2.5, 0.01));
      expect(state.engine.cadence, 170.0);

      // 二段式启动：第一次点击模拟起点，第二次点击模拟路线
      await tester.ensureVisible(find.text('模拟起点'));
      await tester.pumpAndSettle();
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
      await tester.ensureVisible(find.text('停止模拟'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('停止模拟'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(state.running, isFalse);

      // 配置类入口统一收在「设置」页，首页不再重复出现运动参数 / 权限等入口
      expect(find.text('循环次数'), findsNothing);
      expect(find.text('运动参数'), findsNothing);
      await tester.tap(find.text('设置').last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('运动参数'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('运动参数'));
      await tester.pumpAndSettle();
      expect(find.text('速度'), findsOneWidget);
      expect(find.text('循环次数'), findsOneWidget);
      expect(find.text('路线模式'), findsOneWidget);
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('权限与定位环境'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('权限与定位环境'));
      await tester.pumpAndSettle();
      expect(find.text('精确定位权限'), findsOneWidget);
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      // 回到「开始」标签页继续后续检查
      await tester.tap(find.text('开始').last);
      await tester.pumpAndSettle();

      // 路线 tab
      await tester.tap(find.text('路线').last);
      await tester.pumpAndSettle();
      expect(find.text('测试路线'), findsOneWidget);
      expect(find.textContaining('公园晨跑'), findsOneWidget);

      // NFC tab：一级入口
      await tester.tap(find.text('NFC').last);
      await tester.pumpAndSettle();
      expect(find.text('读取 NFC 标签'), findsOneWidget);
      expect(find.text('还没有保存的 NFC 卡片'), findsOneWidget);

      // 设置 tab：按任务分组，入口全部下钻至二级页（保留上次滚动位置，先回到顶部）
      await tester.tap(find.text('设置').last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('外观与主题'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('外观与主题'), findsOneWidget);
      expect(find.text('外观模式'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('高德地图设置'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('高德地图设置'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('步频模拟'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('步频模拟'), findsOneWidget);
      expect(find.textContaining('免 root'), findsNothing);

      // 设置 → 运行记录（二级页）
      await tester.scrollUntilVisible(
        find.text('运行记录'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('运行记录'));
      await tester.pumpAndSettle();
      expect(find.text('总里程 · 公里'), findsOneWidget);
      expect(find.text('已完成往返设定趟数 · 正常结束'), findsOneWidget);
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
      expect(find.text('主题模式'), findsOneWidget);
      expect(find.text('纯黑模式'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('主题色彩'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.text('主题色彩'), findsOneWidget);
      expect(find.text('配色风格'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('液态玻璃'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.text('液态玻璃'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('文本缩放'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.text('文本缩放'), findsOneWidget);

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
                'package': 'com.wayspace',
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
                'package': 'com.wayspace',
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

      // 底部「NFC」标签页
      await tester.tap(find.text('NFC').last);
      await tester.pumpAndSettle();
      expect(find.text('碰一下'), findsOneWidget);
      // 列表只显示简短类型，不把 NDEF 原始内容铺到前台
      expect(find.text('网址 · 点按运行'), findsOneWidget);
      expect(find.textContaining('https://example.com/open'), findsNothing);

      // ⋯ → 删除 → 取消：卡片保留（弹出菜单带有打开动画）
      await tester.tap(find.byTooltip('更多'));
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.binding.transientCallbackCount, greaterThan(0));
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

  testWidgets('saving an Amap key without privacy consent automatically opens the consent sheet', (
    tester,
  ) async {
    var savedKey = '';
    var consent = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          Map<String, dynamic> config() => {
            'consent': consent,
            'hasKey': savedKey.length == 32,
            'keyHint': savedKey.length == 32
                ? '${savedKey.substring(0, 4)}••••${savedKey.substring(28)}'
                : '',
            'package': 'com.wayspace',
            'sha1': 'AA:BB:CC',
          };
          switch (call.method) {
            case 'amapConfig':
              return config();
            case 'amapSetKey':
              savedKey = '${call.arguments ?? ''}';
              return config();
            case 'amapSetConsent':
              consent = call.arguments == true;
              return config();
            default:
              return true;
          }
        });

    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState(autoLocate: false);
    await state.init();
    await tester.pumpWidget(PositionSimulatorApp(state: state));
    await tester.pumpAndSettle();

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('高德地图设置'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('高德地图设置'));
    await tester.pumpAndSettle();
    expect(find.text('本机 Key：未配置（需自行填写）'), findsOneWidget);

    const validKey = '0123456789abcdef0123456789abcdef';
    await tester.enterText(find.byType(TextField), validKey);
    await tester.tap(find.text('保存 Key'));
    await tester.pumpAndSettle();
    expect(savedKey, validKey);
    expect(state.maps.hasKey, isTrue);
    expect(state.maps.consent, isFalse);

    // 保存 Key 后自动弹出高德隐私协议，同意后地图立即启用
    expect(find.text('使用高德地图'), findsOneWidget);
    expect(find.text('地图服务与隐私说明'), findsOneWidget);
    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();
    expect(consent, isTrue);
    expect(state.maps.consent, isTrue);
    expect(state.maps.ready, isTrue);
    expect(find.text('地图服务与隐私说明'), findsNothing);
    state.dispose();
  });

  test(
    'stepSpeedPreset cycles through presets and responds to overlay speed events',
    () async {
      SharedPreferences.setMockInitialValues({});
      final s = AppState(autoLocate: false);
      await s.init();
      s.applySpeedPreset(SpeedPreset.walk);
      expect(s.stepSpeedPreset(1).label, '慢跑');
      expect(s.engine.cadence, 170.0);
      expect(s.stepSpeedPreset(1).label, '快跑');
      expect(s.stepSpeedPreset(-1).label, '慢跑');

      // 已到最慢档时继续减速保持不变
      s.applySpeedPreset(SpeedPreset.walk);
      expect(s.stepSpeedPreset(-1).label, '步行');
      expect(s.engine.speed, closeTo(SpeedPreset.walk.speedMps, 0.01));

      // 模拟原生悬浮窗「加速」广播 → speedUp 事件
      NativeBridge.onEvent?.call('speedUp', null);
      expect(s.activeSpeedPreset?.label, '慢跑');
      NativeBridge.onEvent?.call('speedDown', null);
      expect(s.activeSpeedPreset?.label, '步行');
      s.dispose();
    },
  );

  testWidgets(
    'incomplete setup shows one compact hint on home and the full checklist only in the guide sheet',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getStatus') {
              return {
                'fineLocation': true,
                'mockAllowed': true,
                'locationEnabled': true,
                'overlayAllowed': false,
                'overlayVisible': false,
              };
            }
            if (call.method == 'amapConfig') {
              return {
                'consent': false,
                'hasKey': false,
                'package': 'com.wayspace',
                'sha1': 'AA:BB',
              };
            }
            return true;
          });

      final state = AppState(autoLocate: false);
      await state.init();
      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();

      // 首页只显示一行提示，完整清单不重复铺在首页
      expect(find.text('开始前还差 2 项'), findsOneWidget);
      expect(find.textContaining('缺少：高德地图 Key、悬浮窗权限'), findsOneWidget);
      expect(find.text('3 / 5'), findsOneWidget);
      expect(find.text('精确定位权限'), findsNothing);

      // 点按提示打开「使用说明」抽屉，里面才显示完整准备清单
      await tester.tap(find.text('开始前还差 2 项'));
      await tester.pumpAndSettle();
      expect(find.text('使用说明'), findsOneWidget);
      expect(find.text('精确定位权限'), findsOneWidget);
      expect(find.text('高德地图 Key'), findsOneWidget);
      state.dispose();
    },
  );

  testWidgets(
    'about page shows version, license, update channel and project links',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final state = AppState(autoLocate: false);
      await state.init();
      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();
      await tester.tap(find.text('设置').last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('关于'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('关于'));
      await tester.pumpAndSettle();
      expect(find.text('WaySpace'), findsOneWidget);
      expect(find.text('检查更新'), findsOneWidget);
      expect(find.text('自动检查更新'), findsOneWidget);
      expect(find.text('更新渠道'), findsOneWidget);
      expect(find.text('GPL-3.0'), findsOneWidget);
      expect(find.text('v6.1.0'), findsOneWidget);
      state.dispose();
    },
  );

  test('appearance settings persist glass level, nav bar, tab motion and text scale', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState(autoLocate: false);
    await s.init();
    expect(s.glassLevel, 1);
    s.setGlassLevel(0);
    expect(s.reduceTransparency, isTrue);
    expect(s.glassLevel, 0);
    s.setGlassLevel(2);
    expect(s.reduceTransparency, isFalse);
    expect(s.ultraGlass, isTrue);
    expect(s.glassLevel, 2);
    s.setGlassLevel(1);
    expect(s.glassLevel, 1);
    s.setFixedNavBar(true);
    expect(s.fixedNavBar, isTrue);
    s.setTabTransitionIndex(1);
    expect(s.tabTransitionIndex, 1);
    s.setTextScaleMode(1);
    s.setTextScaleValue(1.25);
    expect(s.textScaleMode, 1);
    expect(s.textScaleValue, closeTo(1.25, 1e-9));
    s.setUpdateChannelIndex(1);
    expect(s.updateChannelIndex, 1);
    s.dispose();
  });

  testWidgets('pick row menu opens right next to its row and applies the choice', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState(autoLocate: false);
    await state.init();
    await tester.pumpWidget(PositionSimulatorApp(state: state));
    await tester.pumpAndSettle();

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观与主题'));
    await tester.pumpAndSettle();

    final scrollable = find.byType(Scrollable).last;
    final scrollState = tester.state<ScrollableState>(scrollable);
    await tester.scrollUntilVisible(
      find.text('配色风格'),
      200,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
    // 滚到页面中段（非 0 偏移），验证弹窗打开与关闭期间列表绝不复位到顶部。
    final targetScroll = (scrollState.position.maxScrollExtent * 0.5).clamp(
      120.0,
      scrollState.position.maxScrollExtent,
    );
    scrollState.position.jumpTo(targetScroll);
    await tester.pumpAndSettle();
    final scrollBefore = scrollState.position.pixels;
    expect(scrollBefore, greaterThan(100.0));
    final rowBefore = tester.getRect(find.byType(PrismPickRow));
    final anchorBefore = tester.getRect(find.byType(PopupAnchor));
    expect(rowBefore.bottom, lessThanOrEqualTo(800));

    // 直接点右侧选择按钮（鲜明 ⌃⌄）展开菜单。
    await tester.tap(find.byType(PopupAnchor));
    await tester.pumpAndSettle();
    // 弹窗打开时页面本身绝不能卸载/重建，滚动位置与按钮锚点必须保持不变。
    expect(scrollState.mounted, isTrue);
    expect(scrollState.position.pixels, closeTo(scrollBefore, 0.5));
    final anchorWhileOpen = tester.getRect(find.byType(PopupAnchor));
    final menu = tester.getRect(find.byType(PopupMenuCard));
    expect(anchorWhileOpen.top, closeTo(anchorBefore.top, 0.5));
    // 采用 prism_ui 原生 PopupAnchor(overAnchorEnd)：菜单右缘与右侧选择按钮对齐，紧贴按钮处展开。
    expect(menu.right, closeTo(anchorWhileOpen.right, 2.0));
    expect(menu.top, greaterThanOrEqualTo(0));
    expect(menu.bottom, lessThanOrEqualTo(800));
    expect((menu.top - (anchorWhileOpen.top - 8.0)).abs(), lessThan(24.0));

    await tester.tap(find.text('柔和'));
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuCard), findsNothing);
    expect(state.colorStyleIndex, 2);
    expect(scrollState.mounted, isTrue);
    expect(scrollState.position.pixels, closeTo(scrollBefore, 0.5));

    // 点整行左侧文字再次打开菜单后触发返回键：滚动不复位、先关菜单且不退出主题页。
    await tester.tap(find.text('配色风格'));
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuCard), findsOneWidget);
    expect(scrollState.mounted, isTrue);
    expect(scrollState.position.pixels, closeTo(scrollBefore, 0.5));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuCard), findsNothing);
    expect(find.text('配色风格'), findsOneWidget);
    expect(scrollState.mounted, isTrue);
    expect(scrollState.position.pixels, closeTo(scrollBefore, 0.5));
    state.dispose();
  });

  testWidgets('sensors page hides root wording and invokes Health Connect authorization', (
    tester,
  ) async {
    var healthRequested = 0;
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
            case 'healthState':
              return {'status': 3, 'granted': false};
            case 'healthRequestPermission':
              healthRequested++;
              return {'ok': true, 'status': 3, 'method': 'permission_controller'};
            case 'amapConfig':
              return {
                'consent': true,
                'hasKey': true,
                'package': 'com.wayspace',
                'sha1': 'AA:BB',
              };
            default:
              return true;
          }
        });

    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState(autoLocate: false);
    await state.init();
    await tester.pumpWidget(PositionSimulatorApp(state: state));
    await tester.pumpAndSettle();

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('步频模拟'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('步频模拟'));
    await tester.pumpAndSettle();

    expect(find.textContaining('免 root'), findsNothing);
    expect(find.textContaining('免root'), findsNothing);
    expect(find.text('授权 Health Connect 步数权限'), findsOneWidget);
    await tester.tap(find.text('授权 Health Connect 步数权限'));
    await tester.pumpAndSettle();
    expect(healthRequested, 1);
    state.dispose();
  });

  testWidgets('route more menu actions still work after the popup has closed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState(autoLocate: false);
    await state.init();
    state.saveRoute('操场环线', [
      Geo.wgsToGcj(const Coord(31.2300, 121.4730)),
      Geo.wgsToGcj(const Coord(31.2310, 121.4740)),
    ]);
    await tester.pumpWidget(PositionSimulatorApp(state: state));
    await tester.pumpAndSettle();

    await tester.tap(find.text('路线').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多').first);
    await tester.pumpAndSettle();

    // 行尾「更多」菜单由 PopupAnchor 弹出。真机上它的菜单项回调在收起动画结束、
    // 弹窗子树卸载之后才执行；widget 测试的 pump 会在两帧阶段之间提前冲刷微任务，
    // 掩盖失效的弹窗 context，所以这里先等弹窗完全关闭，再直接触发菜单项回调。
    final menu = tester.widget<PopupMenu>(find.byType(PopupMenu));
    final delete = menu.items.firstWhere((item) => item.label == '删除路线');
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenu), findsNothing);
    expect(find.byType(PopupMenuCard), findsNothing);

    delete.onPressed!();
    await tester.pumpAndSettle();

    expect(find.text('确定要删除「操场环线」吗？此操作无法撤销。'), findsOneWidget);
    expect(state.routes.length, 1);

    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();

    expect(state.routes, isEmpty);
    expect(find.text('操场环线'), findsNothing);
    expect(find.text('暂无已保存路线'), findsOneWidget);
    state.dispose();
  });

  testWidgets('tall route more menu fits inside short viewport without clipping', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 540);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState(autoLocate: false);
    await state.init();
    state.saveRoute('操场环线', [
      Geo.wgsToGcj(const Coord(31.2300, 121.4730)),
      Geo.wgsToGcj(const Coord(31.2310, 121.4740)),
    ]);
    await tester.pumpWidget(PositionSimulatorApp(state: state));
    await tester.pumpAndSettle();

    await tester.tap(find.text('路线').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多').first);
    await tester.pumpAndSettle();

    final rect = tester.getRect(find.byType(PopupMenuCard));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(540));
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(360));
    state.dispose();
  });

  testWidgets('background mock session after restart surfaces stop control and stops native engine', (
    tester,
  ) async {
    var mockActive = true;
    var stopCalls = 0;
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
                'notificationsAllowed': false,
                'batteryOptimizationIgnored': false,
                'mockActive': mockActive,
              };
            case 'mockStop':
              mockActive = false;
              stopCalls++;
              return true;
            case 'amapConfig':
              return {
                'consent': true,
                'hasKey': true,
                'package': 'com.wayspace',
                'sha1': 'AA:BB',
              };
            default:
              return true;
          }
        });

    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState(autoLocate: false);
    await state.init();
    expect(state.backgroundMockRunning, isTrue);
    expect(state.notificationsAllowed, isFalse);
    expect(state.batteryOptimizationIgnored, isFalse);

    await tester.pumpWidget(PositionSimulatorApp(state: state));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('后台模拟运行中'), findsOneWidget);
    expect(find.text('停止后台模拟'), findsOneWidget);
    await tester.tap(find.text('停止后台模拟'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(stopCalls, 1);
    expect(state.backgroundMockRunning, isFalse);
    state.dispose();
  });

  testWidgets('settings groups entries by task and help row opens the usage guide', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState(autoLocate: false);
    await state.init();
    await tester.pumpWidget(PositionSimulatorApp(state: state));
    await tester.pumpAndSettle();

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    final scrollable = find.byType(Scrollable).first;
    expect(find.text('外观与交互'), findsOneWidget);
    expect(find.text('外观与主题'), findsOneWidget);
    for (final title in [
      '模拟与定位',
      '地图与海拔',
      '步频与计步',
      '权限与系统',
      '数据与隐私',
      '帮助与关于',
      '使用说明',
    ]) {
      await tester.scrollUntilVisible(find.text(title), 160, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
    }

    await tester.tap(find.text('使用说明'));
    await tester.pumpAndSettle();
    expect(find.text('使用流程'), findsOneWidget);
    expect(find.text('1. 准备权限与高德 Key'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('使用流程'), findsNothing);
    state.dispose();
  });

  testWidgets('history record delete asks for confirmation and removes the record', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState(autoLocate: false);
    await state.init();
    state.records = [
      const RunRecord(
        id: 7,
        endedAt: 1700000000000,
        routeName: '晨跑环线',
        distance: 1200,
        steps: 1500,
        laps: 2,
        duration: 480,
        reason: '已完成往返设定趟数 · 正常结束',
      ),
    ];
    await tester.pumpWidget(PositionSimulatorApp(state: state));
    await tester.pumpAndSettle();

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('运行记录'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('运行记录'));
    await tester.pumpAndSettle();
    expect(find.text('总里程 · 公里'), findsOneWidget);

    // 取消删除：记录保留
    await tester.tap(find.byTooltip('删除记录'));
    await tester.pumpAndSettle();
    expect(find.text('删除这条记录？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(state.records, hasLength(1));

    // 确认删除：记录移除并回到空状态
    await tester.tap(find.byTooltip('删除记录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(state.records, isEmpty);
    expect(find.text('暂无运行记录'), findsOneWidget);
    expect(find.text('总里程 · 公里'), findsNothing);
    state.dispose();
  });

  testWidgets('NFC card detail page shows NDEF content and supports rename', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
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

    await tester.tap(find.text('NFC').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('卡片详情'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('卡片详情'));
    await tester.pumpAndSettle();

    expect(find.text('卡片详情'), findsOneWidget);
    expect(find.text('卡片内容（1 条记录）'), findsOneWidget);
    expect(find.textContaining('https://example.com/open'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('重命名'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('重命名'));
    await tester.pumpAndSettle();
    expect(find.text('重命名 NFC 卡片'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '地铁卡');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(state.nfcCards.first.name, '地铁卡');
    expect(find.text('地铁卡'), findsOneWidget);
    state.dispose();
  });

  testWidgets('route detail page shows points and manages the route', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState(autoLocate: false);
    await state.init();
    state.saveRoute('操场环线', [
      Geo.wgsToGcj(const Coord(31.2300, 121.4730)),
      Geo.wgsToGcj(const Coord(31.2305, 121.4735)),
      Geo.wgsToGcj(const Coord(31.2310, 121.4740)),
    ], note: '公园晨跑');
    await tester.pumpWidget(PositionSimulatorApp(state: state));
    await tester.pumpAndSettle();

    await tester.tap(find.text('路线').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('路线详情'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('路线详情'));
    await tester.pumpAndSettle();

    expect(find.text('路线详情'), findsOneWidget);
    expect(find.text('起点'), findsOneWidget);
    expect(find.text('途经点 1'), findsOneWidget);
    expect(find.text('终点'), findsOneWidget);
    expect(find.textContaining('GCJ-02'), findsOneWidget);
    expect(find.text('设为当前路线'), findsOneWidget);

    // 详情页内重命名
    await tester.scrollUntilVisible(
      find.text('重命名'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('重命名'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '新环线');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(state.routes.first.name, '新环线');
    await tester.scrollUntilVisible(
      find.text('新环线'),
      -160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('新环线'), findsOneWidget);

    // 详情页内删除：确认后删除并返回路线库空状态
    await tester.scrollUntilVisible(
      find.text('删除路线'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除路线').last);
    await tester.pumpAndSettle();
    expect(find.text('确定要删除「新环线」吗？此操作无法撤销。'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(state.routes, isEmpty);
    expect(find.text('暂无已保存路线'), findsOneWidget);
    state.dispose();
  });

  testWidgets('detail pages render in dark mode with 1.3x text on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState(autoLocate: false);
    await state.init();
    state.setThemeModeIndex(2);
    state.setTextScaleMode(1);
    state.setTextScaleValue(1.3);
    state.saveRoute('操场环线 · 傍晚慢跑训练路线', [
      Geo.wgsToGcj(const Coord(31.2300, 121.4730)),
      Geo.wgsToGcj(const Coord(31.2305, 121.4735)),
      Geo.wgsToGcj(const Coord(31.2310, 121.4740)),
    ], note: '公园晨跑与傍晚散步共用的一条较长备注文字，用来验证换行与截断');
    state.addNfcCard(
      name: '碰一下 · 地铁进站快捷卡片',
      bytes: NdefCodec.uri('https://example.com/open/long/path?from=wayspace').toList(),
      records: const [
        NdefRecordView('uri', 'https://example.com/open/long/path?from=wayspace'),
      ],
      uid: '04A1B2C3D4E5F6',
      tech: 'NfcA',
    );
    await tester.pumpWidget(PositionSimulatorApp(state: state));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    Future<void> sweep() async {
      for (var i = 0; i < 4; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -360));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    }

    // 路线详情
    await tester.tap(find.text('路线').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('路线详情'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('路线详情'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await sweep();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    // NFC 卡片详情
    await tester.tap(find.text('NFC').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('卡片详情'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('卡片详情'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await sweep();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    // 高德地图设置
    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('高德地图设置'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('高德地图设置'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await sweep();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    state.dispose();
  });
}
