import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/src/platform/amap.dart';
import 'package:position_simulator/src/ui/amap_view.dart';
import 'package:position_simulator/src/ui/prism_kit.dart';
import 'package:position_simulator/src/ui/prism_l10n.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const platformViews = MethodChannel('flutter/platform_views');
  const amapCodec = StandardMethodCodec();
  final createdIds = <int>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    createdIds.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(platformViews, (call) async {
          if (call.method == 'create' && call.arguments is Map) {
            final id = (call.arguments as Map)['id'];
            if (id is num) createdIds.add(id.toInt());
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(platformViews, null);
  });

  AmapSettings readySettings() {
    final s = AmapSettings();
    s.config = {
      'consent': true,
      'hasKey': true,
      'keyHint': '893b••••2ff2',
      'package': 'com.wayspace',
      'sha1': 'AA:BB:CC',
    };
    return s;
  }

  Widget host(Widget child) => PrismApp(
    theme: buildPrismTheme(
      seedColor: const Color(0xFF007AFF),
      brightness: Brightness.light,
      style: ColorStyle.vivid,
    ),
    localizationsDelegates: const [AppUiLocalizations.delegate],
    builder: (ctx, c) {
      final size = MediaQuery.sizeOf(ctx);
      return ViewScope(
        size: size,
        isMobile: true,
        child: c ?? const SizedBox.shrink(),
      );
    },
    home: Surface(
      color: const Color(0xFFFFFFFF),
      child: SizedBox(width: 360, height: 300, child: child),
    ),
  );

  Future<void> fromPlatform(int id, String method, [dynamic args]) async {
    final data = amapCodec.encodeMethodCall(MethodCall(method, args));
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage('position_simulator/amap/$id', data, (_) {});
  }

  testWidgets(
    'map load timeout surfaces a retryable error and retry creates a new view',
    (tester) async {
      final settings = readySettings();
      await tester.pumpWidget(host(AmapView(settings: settings)));
      await tester.pump();
      expect(createdIds, isNotEmpty);
      expect(settings.mapStatus, AmapMapStatus.loading);

      // 20 秒内没有 loaded/error：进入超时失败态，界面给出可重试提示。
      await tester.pump(const Duration(seconds: 21));
      expect(settings.mapStatus, AmapMapStatus.error);
      expect(find.textContaining('地图加载超时'), findsOneWidget);

      final beforeRetry = createdIds.length;
      await tester.tap(find.text('重试'));
      await tester.pump();
      expect(createdIds.length, greaterThan(beforeRetry));
      expect(settings.mapStatus, AmapMapStatus.loading);

      final newId = createdIds.last;
      await fromPlatform(newId, 'loaded');
      await tester.pump();
      expect(settings.mapStatus, AmapMapStatus.loaded);
      expect(find.textContaining('地图加载超时'), findsNothing);
      settings.dispose();
    },
  );

  testWidgets(
    'late callbacks from an old map instance are ignored after retry',
    (tester) async {
      final settings = readySettings();
      await tester.pumpWidget(host(AmapView(settings: settings)));
      await tester.pump();
      final oldId = createdIds.last;

      await fromPlatform(oldId, 'error', '旧地图错误');
      await tester.pump();
      expect(settings.mapStatus, AmapMapStatus.error);
      expect(find.text('旧地图错误'), findsOneWidget);

      await tester.tap(find.text('重试'));
      await tester.pump();
      final newId = createdIds.last;
      expect(newId, isNot(oldId));
      expect(settings.mapStatus, AmapMapStatus.loading);

      // 旧实例迟到的 loaded / error 回调不得改变新实例的状态与错误浮层。
      await fromPlatform(oldId, 'loaded');
      await fromPlatform(oldId, 'error', '旧实例迟到错误');
      await tester.pump();
      expect(settings.mapStatus, AmapMapStatus.loading);
      expect(find.text('旧实例迟到错误'), findsNothing);

      await fromPlatform(newId, 'loaded');
      await tester.pump();
      expect(settings.mapStatus, AmapMapStatus.loaded);
      settings.dispose();
    },
  );

  testWidgets(
    'disposing a map view falls back to the remaining live view status',
    (tester) async {
      final settings = readySettings();
      // 首页地图先加载成功，随后编辑页再创建第二个地图视图。
      settings.reportMapStatus(AmapMapStatus.loaded, owner: 'home');
      expect(settings.mapStatus, AmapMapStatus.loaded);

      await tester.pumpWidget(host(AmapView(settings: settings)));
      await tester.pump();
      final id = createdIds.last;
      expect(settings.mapStatus, AmapMapStatus.loading);
      await fromPlatform(id, 'error', '编辑页地图失败');
      await tester.pump();
      expect(settings.mapStatus, AmapMapStatus.error);

      // 编辑页销毁后应回到首页地图的真实状态，而不是卡在错误/加载中。
      await tester.pumpWidget(host(const SizedBox.shrink()));
      await tester.pump();
      expect(settings.mapStatus, AmapMapStatus.loaded);
      expect(settings.mapError, isNull);
      settings.dispose();
    },
  );

  testWidgets('disposed map view ignores late platform callbacks', (
    tester,
  ) async {
    final settings = readySettings();
    await tester.pumpWidget(host(AmapView(settings: settings)));
    await tester.pump();
    final id = createdIds.last;
    await tester.pumpWidget(host(const SizedBox.shrink()));
    await tester.pump();
    expect(settings.mapStatus, AmapMapStatus.idle);

    await fromPlatform(id, 'loaded');
    await fromPlatform(id, 'error', '销毁后迟到错误');
    await tester.pump();
    expect(settings.mapStatus, AmapMapStatus.idle);
    expect(settings.mapError, isNull);
    settings.dispose();
  });
}
