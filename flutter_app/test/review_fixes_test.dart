import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/main.dart';
import 'package:position_simulator/src/core/geo.dart';
import 'package:position_simulator/src/core/gpx.dart';
import 'package:position_simulator/src/core/models.dart';
import 'package:position_simulator/src/core/nfc_card.dart';
import 'package:position_simulator/src/core/route_geometry.dart';
import 'package:position_simulator/src/platform/amap.dart';
import 'package:position_simulator/src/platform/native_bridge.dart';
import 'package:position_simulator/src/state/app_state.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const channel = MethodChannel('com.wayspace/native');

  Map<String, dynamic> defaultStatus() => {
    'fineLocation': true,
    'mockAllowed': true,
    'locationEnabled': true,
    'overlayAllowed': true,
    'overlayVisible': true,
  };

  Map<String, dynamic> amapConfig({
    bool consent = true,
    bool hasKey = true,
    String hint = '893b••••2ff2',
  }) => {
    'consent': consent,
    'hasKey': hasKey,
    'keyHint': hasKey ? hint : '',
    'package': 'com.wayspace',
    'sha1': 'AA:BB:CC',
  };

  void mockChannel(
    Future<dynamic> Function(MethodCall call)? handler, {
    bool consent = true,
    bool hasKey = true,
  }) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (handler != null) {
            final handled = await handler(call);
            if (handled != null) return handled;
          }
          switch (call.method) {
            case 'getStatus':
              return defaultStatus();
            case 'amapConfig':
              return amapConfig(consent: consent, hasKey: hasKey);
            default:
              return true;
          }
        });
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  setUpAll(() {
    // 任何非预期点击未命中都直接判定测试失败；需要验证禁用态点击的用例显式传 warnIfMissed: false。
    WidgetController.hitTestWarningShouldBeFatal = true;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
  }

  Future<void> openAmapSettings(
    WidgetTester tester, {
    int distance = 160,
  }) async {
    await tester.scrollUntilVisible(
      find.text('高德地图设置'),
      distance.toDouble(),
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('高德地图设置'));
    await tester.pumpAndSettle();
  }

  // ---------------------------------------------------------------------------
  // NFC 复制摘要
  // ---------------------------------------------------------------------------

  testWidgets(
    'NFC menu restores copy-summary and works after the popup has closed',
    (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      mockChannel(null);

      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments;
            if (args is Map) copied.add('${args['text'] ?? ''}');
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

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

      // 长按卡片弹出上下文菜单：保留「复制摘要」入口，文案与提示一致。
      await tester.longPress(find.text('碰一下'));
      await tester.pumpAndSettle();
      expect(find.text('复制摘要'), findsOneWidget);
      await tester.tap(find.text('复制摘要'));
      await tester.pumpAndSettle();
      final summary = state.nfcCards.first.summary;
      expect(summary, contains('https://example.com/open'));
      expect(copied, [summary]);
      expect(find.text('已复制卡片摘要'), findsOneWidget);

      // 真机时序：⋮ 菜单收起动画结束、弹窗子树卸载后才执行菜单项回调。
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      final menu = tester.widget<PopupMenu>(find.byType(PopupMenu));
      expect(
        menu.items.map((e) => e.label),
        containsAll(['复制摘要', '重命名', '手机模拟此卡片（HCE）', '删除']),
      );
      final copy = menu.items.firstWhere((i) => i.label == '复制摘要');
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(find.byType(PopupMenu), findsNothing);
      expect(find.byType(PopupMenuCard), findsNothing);

      copy.onPressed!();
      await tester.pumpAndSettle();
      expect(copied, [summary, summary]);
      expect(find.text('已复制卡片摘要'), findsOneWidget);
      state.dispose();
    },
  );

  // ---------------------------------------------------------------------------
  // NFC 手机模拟（HCE）
  // ---------------------------------------------------------------------------

  testWidgets(
    'HCE card emulation reports success only when native preferred service is registered',
    (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final hceCalls = <dynamic>[];
      var nfcSettingsOpened = 0;
      mockChannel((call) async {
        switch (call.method) {
          case 'getStatus':
            return {
              ...defaultStatus(),
              'hasNfc': true,
              'nfcEnabled': true,
              'hceSupported': true,
            };
          case 'nfcSetHce':
            hceCalls.add(call.arguments);
            if (call.arguments == null) return {'ok': true};
            return {'ok': true, 'preferred': true};
          case 'nfcStopReader':
            return true;
          case 'openNfcSettings':
            nfcSettingsOpened++;
            return true;
          default:
            return null;
        }
      });

      final state = AppState(autoLocate: false);
      await state.init();
      state.addNfcCard(
        name: '门禁卡',
        bytes: NdefCodec.uri('https://example.com/gate').toList(),
        records: const [NdefRecordView('uri', 'https://example.com/gate')],
      );
      final card = state.nfcCards.first;
      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();
      await tester.tap(find.text('NFC').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('手机模拟此卡片（HCE）'));
      await tester.pumpAndSettle();

      expect(hceCalls, hasLength(1));
      expect((hceCalls.single as Map)['bytes'], card.bytes);
      expect(state.nfcHceCardId, card.id);
      expect(find.text('模拟中'), findsOneWidget);
      expect(find.textContaining('已设为手机模拟 NFC 卡片：门禁卡'), findsOneWidget);
      // 明确告知前台生效条件，并提供系统 NFC 设置入口。
      expect(find.textContaining('另一台设备贴靠背面即可读取'), findsOneWidget);
      expect(find.text('手机模拟提示'), findsOneWidget);
      await tester.tap(find.text('手机模拟提示'));
      await tester.pumpAndSettle();
      expect(nfcSettingsOpened, 1);

      // 再次打开菜单应变为「停止手机模拟」，停止后卡片恢复普通状态。
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      expect(find.text('停止手机模拟'), findsOneWidget);
      await tester.tap(find.text('停止手机模拟'));
      await tester.pumpAndSettle();
      expect(hceCalls, hasLength(2));
      expect(hceCalls.last, isNull);
      expect(state.nfcHceCardId, isNull);
      expect(find.text('模拟中'), findsNothing);
      expect(find.text('手机模拟提示'), findsNothing);
      expect(find.text('已停止手机模拟 NFC 卡片'), findsOneWidget);
      state.dispose();
    },
  );

  testWidgets(
    'HCE activation failure keeps card inactive and surfaces the native reason',
    (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      mockChannel((call) async {
        switch (call.method) {
          case 'getStatus':
            return {
              ...defaultStatus(),
              'hasNfc': true,
              'nfcEnabled': true,
              'hceSupported': true,
            };
          case 'nfcSetHce':
            return {
              'ok': false,
              'error': '无法激活手机模拟：请确认 NFC 已开启并保持 WaySpace 在前台后重试',
            };
          default:
            return null;
        }
      });

      final state = AppState(autoLocate: false);
      await state.init();
      state.addNfcCard(
        name: '门禁卡',
        bytes: NdefCodec.uri('https://example.com/gate').toList(),
        records: const [NdefRecordView('uri', 'https://example.com/gate')],
      );
      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();
      await tester.tap(find.text('NFC').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('手机模拟此卡片（HCE）'));
      await tester.pumpAndSettle();

      expect(state.nfcHceCardId, isNull);
      expect(find.text('模拟中'), findsNothing);
      expect(find.textContaining('无法激活手机模拟'), findsOneWidget);
      state.dispose();
    },
  );

  testWidgets(
    'HCE is rejected up-front on devices without card emulation support',
    (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var setHceCalls = 0;
      mockChannel((call) async {
        switch (call.method) {
          case 'getStatus':
            return {
              ...defaultStatus(),
              'hasNfc': true,
              'nfcEnabled': true,
              'hceSupported': false,
            };
          case 'nfcSetHce':
            setHceCalls++;
            return {'ok': false, 'error': '此设备不支持 NFC 卡模拟（HCE）'};
          default:
            return null;
        }
      });

      final state = AppState(autoLocate: false);
      await state.init();
      state.addNfcCard(
        name: '门禁卡',
        bytes: NdefCodec.uri('https://example.com/gate').toList(),
        records: const [NdefRecordView('uri', 'https://example.com/gate')],
      );
      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();
      await tester.tap(find.text('NFC').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('手机模拟此卡片（HCE）'));
      await tester.pumpAndSettle();
      expect(setHceCalls, 0);
      expect(find.text('此设备不支持手机模拟标签（HCE）'), findsOneWidget);
      state.dispose();
    },
  );

  testWidgets('enabling HCE while reading stops reader mode in UI and native', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var stopReaderCalls = 0;
    mockChannel((call) async {
      switch (call.method) {
        case 'getStatus':
          return {
            ...defaultStatus(),
            'hasNfc': true,
            'nfcEnabled': true,
            'hceSupported': true,
          };
        case 'nfcStartReader':
          return true;
        case 'nfcStopReader':
          stopReaderCalls++;
          return true;
        case 'nfcSetHce':
          return {'ok': true, 'preferred': true};
        default:
          return null;
      }
    });

    final state = AppState(autoLocate: false);
    await state.init();
    state.addNfcCard(
      name: '门禁卡',
      bytes: NdefCodec.uri('https://example.com/gate').toList(),
      records: const [NdefRecordView('uri', 'https://example.com/gate')],
    );
    await tester.pumpWidget(PositionSimulatorApp(state: state));
    await tester.pumpAndSettle();
    await tester.tap(find.text('NFC').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('开始读取 NFC 标签'));
    // 读取中界面带循环呼吸动画，不能使用 pumpAndSettle；用定长 pump 推进动画。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('等待贴卡'), findsOneWidget);

    await tester.tap(find.byTooltip('更多'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('手机模拟此卡片（HCE）'));
    await tester.pump();
    // 弹出菜单收起并执行回调后再进入模拟态；循环推进直到状态变化，随后界面不再有循环动画。
    for (var i = 0; i < 30 && state.nfcHceCardId == null; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(state.nfcHceCardId, isNotNull);
    await tester.pumpAndSettle();

    expect(stopReaderCalls, greaterThanOrEqualTo(1));
    expect(find.text('等待贴卡'), findsNothing);
    expect(find.text('模拟中'), findsOneWidget);
    expect(find.textContaining('手机模拟中'), findsOneWidget);
    state.dispose();
  });

  // ---------------------------------------------------------------------------
  // 高德 Key 保存 / 隐私授权
  // ---------------------------------------------------------------------------

  testWidgets(
    'Amap key save failure resets loading, keeps input, and retries successfully',
    (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var attempts = 0;
      var fail = true;
      var savedKey = '';
      var consent = false;
      mockChannel(
        (call) async {
          switch (call.method) {
            case 'amapConfig':
              return amapConfig(
                consent: consent,
                hasKey: savedKey.length == 32,
              );
            case 'amapSetKey':
              attempts++;
              if (fail) {
                throw PlatformException(
                  code: 'NATIVE_ERROR',
                  message: '本机存储暂时不可用',
                );
              }
              savedKey = '${call.arguments ?? ''}';
              return amapConfig(
                consent: consent,
                hasKey: savedKey.length == 32,
              );
            case 'amapSetConsent':
              consent = call.arguments == true;
              return amapConfig(
                consent: consent,
                hasKey: savedKey.length == 32,
              );
            default:
              return null;
          }
        },
        consent: false,
        hasKey: false,
      );

      final state = AppState(autoLocate: false);
      await state.init();
      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();
      await openSettings(tester);
      await openAmapSettings(tester);

      const validKey = '0123456789abcdef0123456789abcdef';
      await tester.enterText(find.byType(TextField), validKey);
      await tester.tap(find.text('保存 Key'));
      await tester.pumpAndSettle();

      // 第一次保存失败：按钮恢复可点击、错误内联展示、输入内容保留供重试。
      expect(attempts, 1);
      expect(find.text('本机存储暂时不可用'), findsOneWidget);
      expect(find.text('保存 Key'), findsOneWidget);
      expect(find.byType(ActivityIndicator), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        validKey,
      );
      expect(state.maps.hasKey, isFalse);
      expect(find.text('使用高德地图'), findsNothing);

      // 修复后直接再次点按保存：成功并自动弹出统一的隐私同意表单。
      fail = false;
      await tester.tap(find.text('保存 Key'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(savedKey, validKey);
      expect(state.maps.hasKey, isTrue);
      expect(find.text('高德 Key 已保存'), findsOneWidget);
      expect(find.text('使用高德地图'), findsOneWidget);
      expect(find.text('地图服务与隐私说明'), findsOneWidget);

      await tester.tap(find.text('同意并继续'));
      await tester.pumpAndSettle();
      expect(consent, isTrue);
      expect(state.maps.consent, isTrue);
      expect(state.maps.ready, isTrue);
      expect(find.text('地图服务与隐私说明'), findsNothing);
      state.dispose();
    },
  );

  testWidgets('Amap key save ignores repeated taps while a save is in flight', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var calls = 0;
    final gate = Completer<void>();
    var savedKey = '';
    mockChannel((call) async {
      switch (call.method) {
        case 'amapConfig':
          return amapConfig(consent: true, hasKey: savedKey.length == 32);
        case 'amapSetKey':
          calls++;
          await gate.future;
          savedKey = '${call.arguments ?? ''}';
          return amapConfig(consent: true, hasKey: savedKey.length == 32);
        default:
          return null;
      }
    }, hasKey: false);

    final state = AppState(autoLocate: false);
    await state.init();
    await tester.pumpWidget(PositionSimulatorApp(state: state));
    await tester.pumpAndSettle();
    await openSettings(tester);
    await openAmapSettings(tester);

    const validKey = '0123456789abcdef0123456789abcdef';
    await tester.enterText(find.byType(TextField), validKey);
    await tester.tap(find.text('保存 Key'));
    await tester.pump();
    expect(calls, 1);
    // 保存进行中再次点按不应重复发起请求。
    await tester.tap(find.text('保存 Key'), warnIfMissed: false);
    await tester.pump();
    expect(calls, 1);

    gate.complete();
    await tester.pumpAndSettle();
    expect(savedKey, validKey);
    expect(state.maps.hasKey, isTrue);
    expect(find.text('保存 Key'), findsOneWidget);
    state.dispose();
  });

  testWidgets(
    'Amap consent from settings uses the shared sheet and withdraw asks to confirm',
    (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var consent = false;
      mockChannel((call) async {
        switch (call.method) {
          case 'amapConfig':
            return amapConfig(consent: consent);
          case 'amapSetConsent':
            consent = call.arguments == true;
            return amapConfig(consent: consent);
          default:
            return null;
        }
      }, consent: false);

      final state = AppState(autoLocate: false);
      await state.init();
      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();
      await openSettings(tester);
      await openAmapSettings(tester);

      expect(find.text('未同意 · 地图功能不可用'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('同意隐私说明'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('同意隐私说明'));
      await tester.pumpAndSettle();
      // 与开始页 / 保存 Key 后共用同一套隐私说明表单。
      expect(find.text('地图服务与隐私说明'), findsOneWidget);
      await tester.tap(find.text('同意并继续'));
      await tester.pumpAndSettle();
      expect(consent, isTrue);
      expect(state.maps.consent, isTrue);
      expect(find.text('已同意 · 地图功能已授权'), findsOneWidget);
      expect(find.text('已同意高德隐私说明，地图已启用'), findsOneWidget);

      // 撤回需二次确认：取消不改变授权状态。
      await tester.tap(find.text('撤回隐私同意'));
      await tester.pumpAndSettle();
      expect(find.text('撤回高德隐私同意'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(state.maps.consent, isTrue);

      await tester.tap(find.text('撤回隐私同意'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('撤回'));
      await tester.pumpAndSettle();
      expect(consent, isFalse);
      expect(state.maps.consent, isFalse);
      expect(find.text('未同意 · 地图功能不可用'), findsOneWidget);
      state.dispose();
    },
  );

  testWidgets(
    'Amap consent write failure keeps state and shows an error banner',
    (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      mockChannel((call) async {
        switch (call.method) {
          case 'amapConfig':
            return amapConfig(consent: false);
          case 'amapSetConsent':
            throw PlatformException(code: 'NATIVE_ERROR', message: '隐私授权写入失败');
          default:
            return null;
        }
      }, consent: false);

      final state = AppState(autoLocate: false);
      await state.init();
      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();
      await openSettings(tester);
      await openAmapSettings(tester);
      await tester.scrollUntilVisible(
        find.text('同意隐私说明'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('同意隐私说明'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('同意并继续'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(state.maps.consent, isFalse);
      expect(find.text('隐私授权写入失败'), findsOneWidget);
      expect(find.text('同意隐私说明'), findsOneWidget);
      state.dispose();
    },
  );

  testWidgets(
    'clearing the Amap key requires confirmation and cancel keeps the key',
    (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var savedKey = '0123456789abcdef0123456789abcdef';
      mockChannel((call) async {
        switch (call.method) {
          case 'amapConfig':
            return amapConfig(hasKey: savedKey.isNotEmpty);
          case 'amapSetKey':
            savedKey = '${call.arguments ?? ''}';
            return amapConfig(hasKey: savedKey.isNotEmpty);
          default:
            return null;
        }
      });

      final state = AppState(autoLocate: false);
      await state.init();
      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();
      await openSettings(tester);
      await openAmapSettings(tester);

      await tester.tap(find.text('清除 Key'));
      await tester.pumpAndSettle();
      expect(find.text('清除本机高德 Key'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(savedKey, isNotEmpty);
      expect(state.maps.hasKey, isTrue);

      await tester.tap(find.text('清除 Key'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('清除'));
      await tester.pumpAndSettle();
      expect(savedKey, isEmpty);
      expect(state.maps.hasKey, isFalse);
      expect(find.text('已清除本机 Key'), findsOneWidget);
      expect(find.textContaining('未配置（需自行填写）'), findsOneWidget);
      state.dispose();
    },
  );

  testWidgets('Amap config read failure shows retry and recovers', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var failRead = true;
    var reads = 0;
    mockChannel((call) async {
      if (call.method == 'amapConfig') {
        reads++;
        if (failRead) {
          throw PlatformException(code: 'NATIVE_ERROR', message: '读取失败');
        }
        return amapConfig(consent: true, hasKey: true);
      }
      return null;
    });

    final state = AppState(autoLocate: false);
    await state.init();
    expect(state.maps.loadError, isNotNull);
    await tester.pumpWidget(PositionSimulatorApp(state: state));
    await tester.pumpAndSettle();
    await openSettings(tester);
    await openAmapSettings(tester);

    expect(find.text('未能读取本机地图配置，请重试'), findsOneWidget);
    final before = reads;
    failRead = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(reads, greaterThan(before));
    expect(state.maps.loadError, isNull);
    expect(find.text('未能读取本机地图配置，请重试'), findsNothing);
    expect(find.textContaining('本机 Key：已配置'), findsOneWidget);
    state.dispose();
  });

  // ---------------------------------------------------------------------------
  // 路线搜索：切页 / 返回 / 快速收起
  // ---------------------------------------------------------------------------

  Future<AppState> pumpRoutesApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    mockChannel(null);
    final state = AppState(autoLocate: false);
    await state.init();
    state.saveRoute('操场环线', [
      Geo.wgsToGcj(const Coord(31.2300, 121.4730)),
      Geo.wgsToGcj(const Coord(31.2310, 121.4740)),
    ], note: '公园晨跑');
    state.saveRoute('图书馆定点', [Geo.wgsToGcj(const Coord(31.2400, 121.4800))]);
    await tester.pumpWidget(PositionSimulatorApp(state: state));
    await tester.pumpAndSettle();
    await tester.tap(find.text('路线').last);
    await tester.pumpAndSettle();
    return state;
  }

  testWidgets(
    'switching tabs closes route search, clears the query and releases the keyboard',
    (tester) async {
      final state = await pumpRoutesApp(tester);

      await tester.tap(find.byTooltip('搜索路线'));
      await tester.pumpAndSettle();
      expect(find.byType(SearchField), findsOneWidget);
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.enterText(find.byType(TextField), '公园');
      await tester.pumpAndSettle();
      expect(find.text('图书馆定点'), findsNothing);

      // 切到「开始」：后台的路线页必须静默收起搜索并释放焦点/键盘。
      await tester.tap(find.text('开始').last);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.byType(SearchField), findsNothing);

      // 切回「路线」：恢复普通顶栏与完整列表，而不是停留在过滤结果。
      await tester.tap(find.text('路线').last);
      await tester.pumpAndSettle();
      expect(find.text('操场环线'), findsOneWidget);
      expect(find.text('图书馆定点'), findsOneWidget);
      expect(find.byTooltip('搜索路线'), findsOneWidget);
      expect(find.byTooltip('新建路线'), findsOneWidget);
      expect(find.byType(SearchField), findsNothing);
      state.dispose();
    },
  );

  testWidgets(
    'system back closes route search first and keeps filtering on keyboard submit',
    (tester) async {
      final state = await pumpRoutesApp(tester);

      await tester.tap(find.byTooltip('搜索路线'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '公园');
      await tester.pumpAndSettle();
      expect(find.text('图书馆定点'), findsNothing);

      // 键盘搜索键：收起软键盘但保留已输入的过滤结果。
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.byType(SearchField), findsOneWidget);
      expect(find.text('图书馆定点'), findsNothing);

      // 系统返回：先关闭搜索并清空关键词，仍停留在路线页。
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SearchField), findsNothing);
      expect(find.byTooltip('搜索路线'), findsOneWidget);
      expect(find.text('操场环线'), findsOneWidget);
      expect(find.text('图书馆定点'), findsOneWidget);
      state.dispose();
    },
  );

  testWidgets(
    'rapid open-then-back mid-animation ends closed without leaving focus behind',
    (tester) async {
      final state = await pumpRoutesApp(tester);

      await tester.tap(find.byTooltip('搜索路线'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.byType(GooSurface), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SearchField), findsNothing);
      expect(find.byTooltip('搜索路线'), findsOneWidget);
      expect(find.byTooltip('新建路线'), findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse);

      // 再次展开仍能正常聚焦与输入（说明上次收起没有留下脏状态）。
      await tester.tap(find.byTooltip('搜索路线'));
      await tester.pumpAndSettle();
      expect(find.byType(SearchField), findsOneWidget);
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.enterText(find.byType(TextField), '图书');
      await tester.pumpAndSettle();
      expect(find.text('图书馆定点'), findsOneWidget);
      expect(find.text('操场环线'), findsNothing);
      state.dispose();
    },
  );

  // ---------------------------------------------------------------------------
  // 路线删除确认取消
  // ---------------------------------------------------------------------------

  testWidgets('cancelling route deletion keeps the route and its selection', (
    tester,
  ) async {
    final state = await pumpRoutesApp(tester);
    expect(find.text('操场环线'), findsOneWidget);
    // 列表按收藏 / 最近更新排序，取第一行对应的路线做删除确认校验。
    final target = state.sortedRoutes.first;

    await tester.tap(find.byTooltip('更多').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除路线'));
    await tester.pumpAndSettle();
    expect(find.text('确定要删除「${target.name}」吗？此操作无法撤销。'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(state.routes, hasLength(2));
    expect(state.routes.any((r) => r.id == target.id), isTrue);
    expect(find.text(target.name), findsOneWidget);

    // 确认删除后才真正移除。
    await tester.tap(find.byTooltip('更多').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除路线'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(state.routes, hasLength(1));
    expect(state.routes.any((r) => r.id == target.id), isFalse);
    expect(find.text(target.name), findsNothing);
    state.dispose();
  });

  // ---------------------------------------------------------------------------
  // 旧版本数据保留
  // ---------------------------------------------------------------------------

  test('upgrading from v6.1.0 keeps routes, selection, records, config, NFC and UI prefs', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    mockChannel((call) async {
      if (call.method == 'getStatus') {
        // 真实设备升级：原生 HCE 存储与 Dart 侧卡片 id 一致且处于启用状态。
        return {
          ...defaultStatus(),
          'hasNfc': true,
          'nfcEnabled': true,
          'hceSupported': true,
          'hceActive': true,
          'hceCardId': 'nfc_1',
          'hcePreferred': true,
        };
      }
      return null;
    });
    SharedPreferences.setMockInitialValues({
      'position_simulator.routes.v1': jsonEncode([
        {
          'id': 'r1',
          'name': '旧版环线',
          'updatedAt': 1700000001000,
          'favorite': true,
          'note': '旧备注',
          'points': [
            {'lat': 31.2304, 'lng': 121.4737, 'altitude': 12.5},
            {'lat': 31.2314, 'lng': 121.4747},
          ],
        },
        {
          'id': 'r2',
          'name': '旧版定点',
          'updatedAt': 1700000000000,
          'points': [
            {'lat': 31.2400, 'lng': 121.4800},
          ],
        },
      ]),
      'position_simulator.selected.v1': 'r1',
      'position_simulator.records.v1': jsonEncode([
        {
          'id': 1680000000000,
          'end': 1680000123000,
          'route': '旧版环线',
          'distance': 1234.5,
          'steps': 2000,
          'laps': 2,
          'duration': 123,
          'reason': '已完成 2 圈 · 正常结束',
          'activityMode': 'walk',
        },
      ]),
      'position_simulator.config.v1': jsonEncode({
        'speed': 4.2,
        'cadence': 180.0,
        'loop': 2,
        'fusion': true,
        'fixedMode': false,
        'closedRoute': false,
        'roundTrip': true,
        'altitudeMeters': 15.0,
        'terrainAltitude': false,
        'accuracyMeters': 3.0,
        'activityMode': 'walk',
      }),
      'position_simulator.route.v1': jsonEncode([
        {'lat': 31.2304, 'lng': 121.4737, 'altitude': 12.5},
        {'lat': 31.2314, 'lng': 121.4747, 'altitude': 14.0},
      ]),
      'position_simulator.motion.enabled': true,
      'position_simulator.motion.profile': 2,
      'position_simulator.ui.themeMode': 2,
      'position_simulator.ui.colorStyle': 1,
      'position_simulator.ui.seedColor': 0xFF34C759,
      'position_simulator.ui.pureBlackDark': true,
      'position_simulator.ui.textScaleMode': 1,
      'position_simulator.ui.textScaleValue': 1.2,
      'position_simulator.ui.fixedNavBar': true,
      'position_simulator.nfc.cards.v1': jsonEncode([
        {
          'id': 'nfc_1',
          'name': '旧版卡片',
          'bytes': NdefCodec.uri('https://example.com/old').toList(),
          'records': [
            {'kind': 'uri', 'value': 'https://example.com/old'},
          ],
          'uid': '04A1B2',
          'tech': 'Ndef',
          'createdAt': 1700000002000,
        },
      ]),
      'position_simulator.nfc.hceCard.v1': 'nfc_1',
      'position_simulator.health.writeSteps': true,
      'terrain.consent': true,
    });

    final s = AppState(autoLocate: false);
    await s.init();

    expect(s.routes.map((r) => r.id), ['r1', 'r2']);
    final restored = s.routes.first;
    expect(restored.name, '旧版环线');
    expect(restored.favorite, isTrue);
    expect(restored.note, '旧备注');
    expect(restored.points.first.altitude, 12.5);
    expect(s.selectedId, 'r1');
    expect(s.records, hasLength(1));
    expect(s.records.first.routeName, '旧版环线');
    expect(s.records.first.distance, 1234.5);
    expect(s.records.first.activityMode, 'walk');
    expect(s.records.first.reason, '已完成 2 圈 · 正常结束');

    // 引擎配置与上次路线原样恢复。
    expect(s.engine.speed, 4.2);
    expect(s.engine.cadence, 180.0);
    expect(s.engine.loopCount, 2);
    expect(s.engine.closedRoute, isFalse);
    expect(s.engine.roundTrip, isTrue);
    expect(s.engine.activityMode, 'walk');
    expect(s.engine.terrainAltitude, isFalse);
    expect(s.engine.accuracyMeters, 3.0);
    expect(s.engine.routeSize, 2);
    expect(s.engine.snapshotRoute().first.altitude, 12.5);

    expect(s.motion.enabled, isTrue);
    expect(s.motion.profile, 2);
    expect(s.themeModeIndex, 2);
    expect(s.colorStyleIndex, 1);
    expect(s.seedColorValue, 0xFF34C759);
    expect(s.pureBlackDark, isTrue);
    expect(s.textScaleMode, 1);
    expect(s.textScaleValue, closeTo(1.2, 1e-9));
    expect(s.fixedNavBar, isTrue);
    expect(s.nfcCards, hasLength(1));
    expect(s.nfcCards.first.name, '旧版卡片');
    expect(s.nfcCards.first.uid, '04A1B2');
    expect(s.nfcHceCardId, 'nfc_1');
    expect(s.healthWrite, isTrue);
    expect(s.elevationConsent, isTrue);

    // 升级后产生的新写入仍沿用同一批存储键，不破坏旧数据。
    final added = s.saveRoute('升级后路线', [
      const Coord(31.25, 121.49),
      const Coord(31.251, 121.49),
    ]);
    expect(s.routes, hasLength(3));
    final prefs = await SharedPreferences.getInstance();
    final raw =
        jsonDecode(prefs.getString('position_simulator.routes.v1')!) as List;
    expect(raw, hasLength(3));
    expect(raw.any((e) => (e as Map)['id'] == 'r1'), isTrue);
    expect(raw.any((e) => (e as Map)['id'] == added.id), isTrue);
    s.dispose();
  });

  test(
    'AppState.init starts independent native queries concurrently',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final started = <String>[];
      final ended = <String>[];
      mockChannel((call) async {
        if (call.method == 'getStatus') {
          started.add('status');
          await Future<void>.delayed(const Duration(milliseconds: 30));
          ended.add('status');
          return defaultStatus();
        }
        if (call.method == 'amapConfig') {
          started.add('amap');
          await Future<void>.delayed(const Duration(milliseconds: 30));
          ended.add('amap');
          return amapConfig();
        }
        if (call.method == 'appVersion') {
          started.add('version');
          await Future<void>.delayed(const Duration(milliseconds: 30));
          ended.add('version');
          return '6.1.0';
        }
        return null;
      });
      final s = AppState(autoLocate: false);
      await s.init();
      // 三个请求都在任一请求结束前发起（并行而非串行）。
      expect(started.toSet(), {'status', 'amap', 'version'});
      expect(ended.length, 3);
      expect(s.appVersion, '6.1.0');
      expect(s.initialized, isTrue);
      s.dispose();
    },
  );

  // ---------------------------------------------------------------------------
  // HCE 状态一致性：切换失败回滚、停止失败、假成功拦截、并发、重启对账
  // ---------------------------------------------------------------------------

  Map<String, dynamic> hceStatus({
    bool active = false,
    String cardId = '',
    bool preferred = false,
    bool nfcEnabled = true,
    bool supported = true,
  }) => {
    ...defaultStatus(),
    'hasNfc': true,
    'nfcEnabled': nfcEnabled,
    'hceSupported': supported,
    'hceActive': active,
    'hceCardId': cardId,
    'hcePreferred': preferred,
  };

  NfcCard makeCard(String id, String name, String url) => NfcCard(
    id: id,
    name: name,
    bytes: NdefCodec.uri(url).toList(),
    records: [NdefRecordView('uri', url)],
  );

  test(
    'HCE switch failure restores previous card snapshot and reports error',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final calls = <dynamic>[];
      late String aId;
      late String bId;
      mockChannel((call) async {
        switch (call.method) {
          case 'getStatus':
            return hceStatus();
          case 'nfcSetHce':
            calls.add(call.arguments);
            final arg = call.arguments as Map?;
            if (arg != null && arg['cardId'] == bId) {
              // 原生已回滚到 A 并恢复首选服务，但本次切换失败。
              return {
                'ok': false,
                'error': '无法激活手机模拟：请确认 NFC 已开启并保持 WaySpace 在前台后重试',
                'active': true,
                'cardId': aId,
                'preferred': true,
              };
            }
            return {
              'ok': true,
              'active': true,
              'cardId': arg?['cardId'],
              'preferred': true,
            };
          default:
            return null;
        }
      });
      final s = AppState(autoLocate: false);
      await s.init();
      final a = s.addNfcCard(
        name: 'A 卡',
        bytes: NdefCodec.uri('https://example.com/a').toList(),
        records: const [NdefRecordView('uri', 'https://example.com/a')],
      );
      final b = s.addNfcCard(
        name: 'B 卡',
        bytes: NdefCodec.uri('https://example.com/b').toList(),
        records: const [NdefRecordView('uri', 'https://example.com/b')],
      );
      aId = a.id;
      bId = b.id;
      final r1 = await s.setNfcHceCard(a);
      expect(r1['ok'], isTrue);
      expect(s.nfcHceCardId, a.id);

      final r2 = await s.setNfcHceCard(b);
      expect(r2['ok'], isFalse);
      expect(r2['error'], contains('无法激活手机模拟'));
      // 失败后 Dart 状态与原生回滚快照保持一致：仍是 A 卡、仍已注册。
      expect(s.nfcHceCardId, a.id);
      expect(s.hceActive, isTrue);
      expect(s.hceNativeCardId, a.id);
      expect(s.hcePreferred, isTrue);
      expect((calls.last as Map)['cardId'], b.id);
      s.dispose();
    },
  );

  test('HCE stop failure keeps card active; deleting active card aborts when stop fails', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    var stopAllowed = false;
    late String aId;
    mockChannel((call) async {
      switch (call.method) {
        case 'getStatus':
          return hceStatus();
        case 'nfcSetHce':
          final arg = call.arguments as Map?;
          if (arg == null) {
            if (!stopAllowed) {
              return {
                'ok': false,
                'error': '无法停止手机模拟，请重试',
                'active': true,
                'cardId': aId,
                'preferred': true,
              };
            }
            return {
              'ok': true,
              'active': false,
              'cardId': '',
              'preferred': false,
            };
          }
          return {
            'ok': true,
            'active': true,
            'cardId': arg['cardId'],
            'preferred': true,
          };
        default:
          return null;
      }
    });
    final s = AppState(autoLocate: false);
    await s.init();
    final a = s.addNfcCard(
      name: 'A 卡',
      bytes: NdefCodec.uri('https://example.com/a').toList(),
      records: const [NdefRecordView('uri', 'https://example.com/a')],
    );
    aId = a.id;
    expect((await s.setNfcHceCard(a))['ok'], isTrue);

    final stop = await s.setNfcHceCard(null);
    expect(stop['ok'], isFalse);
    expect(stop['error'], contains('无法停止手机模拟'));
    expect(s.nfcHceCardId, a.id);
    expect(s.hceActive, isTrue);

    // 停止失败时删除卡片必须中止，避免出现卡片已删但原生仍模拟的孤儿状态。
    expect(await s.deleteNfcCard(a.id), isFalse);
    expect(s.nfcCards, hasLength(1));
    expect(s.nfcHceCardId, a.id);

    stopAllowed = true;
    expect(await s.deleteNfcCard(a.id), isTrue);
    expect(s.nfcCards, isEmpty);
    expect(s.nfcHceCardId, isNull);
    expect(s.hceActive, isFalse);
    s.dispose();
  });

  test('HCE rejects inconsistent fake-success snapshots', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    var mode = 'inactive';
    late String bId;
    mockChannel((call) async {
      switch (call.method) {
        case 'getStatus':
          return hceStatus();
        case 'nfcSetHce':
          if (mode == 'inactive') {
            // 声称成功但快照是未启用 → 假成功。
            return {
              'ok': true,
              'active': false,
              'cardId': '',
              'preferred': false,
            };
          }
          // 请求 A 却返回 B 处于激活 → 状态不一致。
          return {'ok': true, 'active': true, 'cardId': bId, 'preferred': true};
        default:
          return null;
      }
    });
    final s = AppState(autoLocate: false);
    await s.init();
    final a = s.addNfcCard(
      name: 'A 卡',
      bytes: NdefCodec.uri('https://example.com/a').toList(),
      records: const [NdefRecordView('uri', 'https://example.com/a')],
    );
    final b = s.addNfcCard(
      name: 'B 卡',
      bytes: NdefCodec.uri('https://example.com/b').toList(),
      records: const [NdefRecordView('uri', 'https://example.com/b')],
    );
    bId = b.id;
    final r1 = await s.setNfcHceCard(a);
    expect(r1['ok'], isFalse);
    expect(r1['error'], contains('状态未确认'));
    expect(s.nfcHceCardId, isNull);
    expect(s.hceActive, isFalse);

    mode = 'other';
    final r2 = await s.setNfcHceCard(a);
    expect(r2['ok'], isFalse);
    expect(r2['error'], contains('状态未确认'));
    // 同步到原生真实激活的卡片 B，而不是错误地标成 A。
    expect(s.nfcHceCardId, b.id);
    expect(s.hceActive, isTrue);
    s.dispose();
  });

  test(
    'HCE ignores concurrent/repeated switch requests while one is in flight',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final gate = Completer<void>();
      var calls = 0;
      mockChannel((call) async {
        switch (call.method) {
          case 'getStatus':
            return hceStatus();
          case 'nfcSetHce':
            calls++;
            await gate.future;
            final arg = call.arguments as Map?;
            return {
              'ok': true,
              'active': true,
              'cardId': arg?['cardId'],
              'preferred': true,
            };
          default:
            return null;
        }
      });
      final s = AppState(autoLocate: false);
      await s.init();
      final a = s.addNfcCard(
        name: 'A 卡',
        bytes: NdefCodec.uri('https://example.com/a').toList(),
        records: const [NdefRecordView('uri', 'https://example.com/a')],
      );
      final b = s.addNfcCard(
        name: 'B 卡',
        bytes: NdefCodec.uri('https://example.com/b').toList(),
        records: const [NdefRecordView('uri', 'https://example.com/b')],
      );
      final first = s.setNfcHceCard(a);
      await Future<void>.delayed(Duration.zero);
      final second = await s.setNfcHceCard(b);
      expect(second['ok'], isFalse);
      expect(second['error'], contains('正在切换手机模拟'));
      expect(calls, 1);
      gate.complete();
      final ra = await first;
      expect(ra['ok'], isTrue);
      expect(s.nfcHceCardId, a.id);
      s.dispose();
    },
  );

  test(
    'restart clears stale Dart HCE id when native snapshot is inactive',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final card = makeCard('card-a', 'A 卡', 'https://example.com/a');
      SharedPreferences.setMockInitialValues({
        'position_simulator.nfc.cards.v1': jsonEncode([card.toJson()]),
        'position_simulator.nfc.hceCard.v1': 'card-a',
      });
      final calls = <String>[];
      mockChannel((call) async {
        calls.add(call.method);
        if (call.method == 'getStatus') return hceStatus();
        return null;
      });
      final s = AppState(autoLocate: false);
      await s.init();
      expect(s.nfcCards, hasLength(1));
      expect(s.nfcHceCardId, isNull);
      expect(s.hceActive, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('position_simulator.nfc.hceCard.v1'), isNull);
      expect(calls, isNot(contains('nfcSetHce')));
      s.dispose();
    },
  );

  test('restart adopts the native active card id and persists it', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final a = makeCard('card-a', 'A 卡', 'https://example.com/a');
    final b = makeCard('card-b', 'B 卡', 'https://example.com/b');
    SharedPreferences.setMockInitialValues({
      'position_simulator.nfc.cards.v1': jsonEncode([a.toJson(), b.toJson()]),
      'position_simulator.nfc.hceCard.v1': 'card-a',
    });
    mockChannel((call) async {
      if (call.method == 'getStatus') {
        return hceStatus(active: true, cardId: 'card-b', preferred: true);
      }
      return null;
    });
    final s = AppState(autoLocate: false);
    await s.init();
    expect(s.nfcHceCardId, 'card-b');
    expect(s.hcePreferred, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('position_simulator.nfc.hceCard.v1'), 'card-b');
    s.dispose();
  });

  test(
    'restart backfills legacy native HCE content that has no card id',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final a = makeCard('card-a', 'A 卡', 'https://example.com/a');
      SharedPreferences.setMockInitialValues({
        'position_simulator.nfc.cards.v1': jsonEncode([a.toJson()]),
        'position_simulator.nfc.hceCard.v1': 'card-a',
      });
      final backfill = <dynamic>[];
      mockChannel((call) async {
        switch (call.method) {
          case 'getStatus':
            return hceStatus(active: true, cardId: '', preferred: true);
          case 'nfcSetHce':
            backfill.add(call.arguments);
            final arg = call.arguments as Map?;
            return {
              'ok': true,
              'active': true,
              'cardId': arg?['cardId'],
              'preferred': true,
            };
          default:
            return null;
        }
      });
      final s = AppState(autoLocate: false);
      await s.init();
      expect(backfill, hasLength(1));
      expect((backfill.single as Map)['cardId'], 'card-a');
      expect((backfill.single as Map)['bytes'], a.bytes);
      expect(s.nfcHceCardId, 'card-a');
      expect(s.hceNativeCardId, 'card-a');
      s.dispose();
    },
  );

  test(
    'restart disables orphan native HCE whose card no longer exists',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final a = makeCard('card-a', 'A 卡', 'https://example.com/a');
      SharedPreferences.setMockInitialValues({
        'position_simulator.nfc.cards.v1': jsonEncode([a.toJson()]),
        'position_simulator.nfc.hceCard.v1': 'card-a',
      });
      final calls = <dynamic>[];
      var nativeActive = true;
      mockChannel((call) async {
        switch (call.method) {
          case 'getStatus':
            return hceStatus(
              active: nativeActive,
              cardId: nativeActive ? 'ghost-card' : '',
              preferred: nativeActive,
            );
          case 'nfcSetHce':
            calls.add(call.arguments);
            nativeActive = false;
            return {
              'ok': true,
              'active': false,
              'cardId': '',
              'preferred': false,
            };
          default:
            return null;
        }
      });
      final s = AppState(autoLocate: false);
      await s.init();
      await Future<void>.delayed(Duration.zero);
      expect(calls, [null]);
      expect(s.nfcHceCardId, isNull);
      expect(s.hceActive, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('position_simulator.nfc.hceCard.v1'), isNull);
      s.dispose();
    },
  );

  test('orphan HCE cleanup waits for native close and stays honest when close fails', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final a = makeCard('card-a', 'A 卡', 'https://example.com/a');
    SharedPreferences.setMockInitialValues({
      'position_simulator.nfc.cards.v1': jsonEncode([a.toJson()]),
      'position_simulator.nfc.hceCard.v1': 'card-a',
    });
    final calls = <dynamic>[];
    mockChannel((call) async {
      switch (call.method) {
        case 'getStatus':
          return hceStatus(active: true, cardId: 'ghost-card', preferred: true);
        case 'nfcSetHce':
          calls.add(call.arguments);
          return {
            'ok': false,
            'error': '无法停止手机模拟，请重试',
            'active': true,
            'cardId': 'ghost-card',
            'preferred': true,
          };
        default:
          return null;
      }
    });
    final s = AppState(autoLocate: false);
    await s.init();
    // init 必须等待原生关闭结果后再返回；关闭失败时绝不能把界面状态假报为已关闭。
    expect(calls, isNotEmpty);
    expect(calls.first, isNull);
    expect(s.hceActive, isTrue);
    expect(s.hceNativeCardId, 'ghost-card');
    expect(s.nfcHceCardId, isNull);
    expect(s.native['hceActive'], isTrue);
    expect(s.message, contains('无法关闭残留的手机模拟'));
    s.dispose();
  });

  test(
    'HCE reconcile keeps saved association when status refresh fails',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final a = makeCard('card-a', 'A 卡', 'https://example.com/a');
      SharedPreferences.setMockInitialValues({
        'position_simulator.nfc.cards.v1': jsonEncode([a.toJson()]),
        'position_simulator.nfc.hceCard.v1': 'card-a',
      });
      mockChannel((call) async {
        if (call.method == 'getStatus') {
          throw PlatformException(
            code: 'NATIVE_ERROR',
            message: 'status unavailable',
          );
        }
        return null;
      });
      final s = AppState(autoLocate: false);
      await s.init();
      // 读取状态失败 ≠ 原生未启用：不能据此删除 Dart 侧持久化的 HCE 关联。
      expect(s.nfcHceCardId, 'card-a');
      expect(s.native.containsKey('hceActive'), isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('position_simulator.nfc.hceCard.v1'), 'card-a');
      s.dispose();
    },
  );

  test(
    'HCE switch exception refreshes native truth and syncs the active card',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final a = makeCard('card-a', 'A 卡', 'https://example.com/a');
      final b = makeCard('card-b', 'B 卡', 'https://example.com/b');
      SharedPreferences.setMockInitialValues({
        'position_simulator.nfc.cards.v1': jsonEncode([a.toJson(), b.toJson()]),
      });
      var nativeActive = false;
      var nativeCard = '';
      mockChannel((call) async {
        switch (call.method) {
          case 'getStatus':
            return hceStatus(
              active: nativeActive,
              cardId: nativeCard,
              preferred: nativeActive,
            );
          case 'nfcSetHce':
            // 原生实际已切换到 B 卡，但 MethodChannel 响应丢失并抛出平台异常。
            nativeActive = true;
            nativeCard = b.id;
            throw PlatformException(code: 'NATIVE_ERROR', message: '响应丢失');
          default:
            return null;
        }
      });
      final s = AppState(autoLocate: false);
      await s.init();
      final r = await s.setNfcHceCard(a);
      expect(r['ok'], isFalse);
      expect(r['error'], '响应丢失');
      // 超时/异常后以刷新到的原生真实快照为准，而不是错误地保留或清空 Dart 关联。
      expect(s.nfcHceCardId, b.id);
      expect(s.hceActive, isTrue);
      expect(s.hceNativeCardId, b.id);
      s.dispose();
    },
  );

  test('deleting NFC card refuses during HCE switch and stops orphan native simulation first', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final a = makeCard('card-a', 'A 卡', 'https://example.com/a');
    final b = makeCard('card-b', 'B 卡', 'https://example.com/b');
    SharedPreferences.setMockInitialValues({
      'position_simulator.nfc.cards.v1': jsonEncode([a.toJson(), b.toJson()]),
      'position_simulator.nfc.hceCard.v1': 'card-a',
    });
    final gate = Completer<void>();
    var nativeActive = true;
    var nativeCard = 'card-a';
    var stopCalls = 0;
    mockChannel((call) async {
      switch (call.method) {
        case 'getStatus':
          return hceStatus(
            active: nativeActive,
            cardId: nativeCard,
            preferred: nativeActive,
          );
        case 'nfcSetHce':
          final arg = call.arguments as Map?;
          if (arg == null) {
            stopCalls++;
            nativeActive = false;
            nativeCard = '';
            return {
              'ok': true,
              'active': false,
              'cardId': '',
              'preferred': false,
            };
          }
          await gate.future;
          nativeActive = true;
          nativeCard = '${arg['cardId']}';
          return {
            'ok': true,
            'active': true,
            'cardId': arg['cardId'],
            'preferred': true,
          };
        default:
          return null;
      }
    });
    final s = AppState(autoLocate: false);
    await s.init();
    expect(s.nfcHceCardId, 'card-a');
    final switching = s.setNfcHceCard(b);
    await Future<void>.delayed(Duration.zero);
    // 切换在途时删除任何卡片都必须拒绝，避免启用一张已被删除的卡片形成孤儿。
    expect(await s.deleteNfcCard(b.id), isFalse);
    expect(s.nfcCards, hasLength(2));
    gate.complete();
    expect((await switching)['ok'], isTrue);
    expect(s.nfcHceCardId, b.id);

    // 原生处于激活但 Dart 关联丢失时，删除对应卡片前必须先停止原生模拟并确认真实结果。
    s.nfcHceCardId = null;
    expect(await s.deleteNfcCard(b.id), isTrue);
    expect(stopCalls, 1);
    expect(s.hceActive, isFalse);
    expect(s.nfcCards.map((c) => c.id), [a.id]);
    s.dispose();
  });

  testWidgets('cancelled NFC read ignores late tag and error callbacks', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    mockChannel((call) async {
      switch (call.method) {
        case 'getStatus':
          return hceStatus();
        case 'nfcStartReader':
        case 'nfcStopReader':
          return true;
        default:
          return null;
      }
    });
    final state = AppState(autoLocate: false);
    await state.init();
    await tester.pumpWidget(PositionSimulatorApp(state: state));
    await tester.pumpAndSettle();
    await tester.tap(find.text('NFC').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('开始读取 NFC 标签'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('等待贴卡'), findsOneWidget);
    await tester.tap(find.text('点按停止读取'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('开始读取 NFC 标签'), findsOneWidget);

    // 取消读卡后到达的迟到标签与迟到错误都必须被丢弃。
    NativeBridge.onEvent?.call('nfcTag', {
      'bytes': NdefCodec.uri('https://example.com/late').toList(),
      'uid': 'AA',
      'tech': 'Ndef',
    });
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('保存 NFC 卡片'), findsNothing);
    expect(state.nfcLastRead, isNull);
    NativeBridge.onEvent?.call('nfcError', '标签已离开，请保持贴近后重试');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('标签已离开，请保持贴近后重试'), findsNothing);
    expect(find.text('保存 NFC 卡片'), findsNothing);
    state.dispose();
  });

  testWidgets(
    'HCE card shows NFC-off and pending-activation states truthfully',
    (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final a = makeCard('card-a', 'A 卡', 'https://example.com/a');
      SharedPreferences.setMockInitialValues({
        'position_simulator.nfc.cards.v1': jsonEncode([a.toJson()]),
        'position_simulator.nfc.hceCard.v1': 'card-a',
      });
      var nfcOn = false;
      var preferred = false;
      mockChannel((call) async {
        if (call.method == 'getStatus') {
          return hceStatus(
            active: true,
            cardId: 'card-a',
            preferred: preferred,
            nfcEnabled: nfcOn,
          );
        }
        return null;
      });
      final state = AppState(autoLocate: false);
      await state.init();
      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();
      await tester.tap(find.text('NFC').last);
      await tester.pumpAndSettle();

      expect(find.text('NFC 未开启'), findsOneWidget);
      expect(find.text('NFC 已关闭 · 开启 NFC 后恢复手机模拟'), findsOneWidget);
      expect(find.text('模拟中'), findsNothing);

      // NFC 已开启但首选服务尚未注册（例如刚回到前台尚未刷新完）：显示待激活，不冒充模拟中。
      nfcOn = true;
      await state.refreshStatus();
      await tester.pumpAndSettle();
      expect(find.text('待前台激活'), findsOneWidget);
      expect(find.text('手机模拟待激活 · 请保持本应用在前台'), findsOneWidget);

      preferred = true;
      await state.refreshStatus();
      await tester.pumpAndSettle();
      expect(find.text('模拟中'), findsOneWidget);
      expect(find.text('手机模拟中 · 保持本应用在前台，另一台设备贴靠背面即可读取'), findsOneWidget);
      state.dispose();
    },
  );

  // ---------------------------------------------------------------------------
  // 高德：配置状态与地图实际加载状态
  // ---------------------------------------------------------------------------

  test(
    'AmapSettings separates consent, key, loading, loaded and error states',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      mockChannel((call) async {
        switch (call.method) {
          case 'amapConfig':
            return amapConfig(consent: true, hasKey: true);
          case 'amapSetKey':
            final k = '${call.arguments ?? ''}';
            return amapConfig(consent: true, hasKey: k.length == 32);
          case 'amapSetConsent':
            return amapConfig(consent: call.arguments == true, hasKey: true);
          default:
            return null;
        }
      });
      final s = AmapSettings();
      await s.refresh();
      expect(s.ready, isTrue);
      expect(s.mapLoaded, isFalse);
      expect(s.mapStatus, AmapMapStatus.idle);
      expect(s.stateLabel, '已配置 · 等待进入地图');

      s.reportMapStatus(AmapMapStatus.loading);
      expect(s.stateLabel, '正在加载地图…');
      expect(s.mapLoaded, isFalse);

      s.reportMapStatus(AmapMapStatus.loaded);
      expect(s.stateLabel, '地图可用');
      expect(s.mapLoaded, isTrue);

      s.reportMapStatus(AmapMapStatus.error, error: '网络不可用');
      expect(s.stateLabel, '地图加载失败：网络不可用');
      expect(s.mapLoaded, isFalse);

      // 清除 Key 后配置不再可用，地图状态回到未加载，避免遗留“地图可用”。
      await s.setKey('');
      expect(s.ready, isFalse);
      expect(s.mapStatus, AmapMapStatus.idle);
      expect(s.stateLabel, '未配置 Key');

      await s.setKey('0123456789abcdef0123456789abcdef');
      expect(s.ready, isTrue);
      expect(s.mapStatus, AmapMapStatus.idle);

      await s.setConsent(false);
      expect(s.ready, isFalse);
      expect(s.mapStatus, AmapMapStatus.idle);
      expect(s.stateLabel, '未同意隐私说明');
      s.dispose();
    },
  );

  testWidgets(
    'Amap settings page reflects the real map load status and error',
    (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      mockChannel(null);
      final state = AppState(autoLocate: false);
      await state.init();
      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();
      await openSettings(tester);
      await openAmapSettings(tester);

      state.maps.reportMapStatus(AmapMapStatus.loading);
      await tester.pumpAndSettle();
      expect(find.text('正在加载地图…'), findsOneWidget);

      state.maps.reportMapStatus(AmapMapStatus.loaded);
      await tester.pumpAndSettle();
      expect(find.text('地图可用'), findsOneWidget);

      state.maps.reportMapStatus(AmapMapStatus.error, error: 'Key 无效');
      await tester.pumpAndSettle();
      expect(find.text('地图加载失败：Key 无效'), findsOneWidget);
      expect(find.text('地图可用'), findsNothing);
      state.dispose();
    },
  );

  // ---------------------------------------------------------------------------
  // 路线长度缓存失效
  // ---------------------------------------------------------------------------

  testWidgets(
    'route list length cache refreshes after edits and closed-route changes',
    (tester) async {
      final state = await pumpRoutesApp(tester);
      final r = state.routes.firstWhere((e) => e.name == '操场环线');
      final firstLen = RouteGeometry.build(
        r.points,
        closed: state.engine.closedRoute,
      ).length;
      expect(
        find.textContaining('${firstLen.toStringAsFixed(0)} 米'),
        findsOneWidget,
      );

      // 编辑同一 id 的点位：新实例应使缓存失效并显示新长度。
      final updated = state.saveRoute(
        '操场环线',
        [
          Geo.wgsToGcj(const Coord(31.2300, 121.4730)),
          Geo.wgsToGcj(const Coord(31.2320, 121.4730)),
          Geo.wgsToGcj(const Coord(31.2320, 121.4760)),
        ],
        id: r.id,
        favorite: r.favorite,
        note: r.note,
      );
      await tester.pumpAndSettle();
      final newLen = RouteGeometry.build(
        updated.points,
        closed: state.engine.closedRoute,
      ).length;
      expect(newLen, isNot(closeTo(firstLen, 1.0)));
      expect(
        find.textContaining('${newLen.toStringAsFixed(0)} 米'),
        findsOneWidget,
      );

      // 切换闭路/单程：同一路线实例也要按 closed 标志重新计算。
      state.engine.closedRoute = false;
      state.touch();
      await tester.pumpAndSettle();
      final openLen = RouteGeometry.build(updated.points, closed: false).length;
      expect(openLen, isNot(closeTo(newLen, 1.0)));
      expect(
        find.textContaining('${openLen.toStringAsFixed(0)} 米'),
        findsOneWidget,
      );

      // 删除全部路线后清空状态；再次新建不会读到旧缓存。
      for (final route in List<SavedRoute>.of(state.routes)) {
        state.deleteRoute(route.id);
      }
      await tester.pumpAndSettle();
      expect(find.text('暂无已保存路线'), findsOneWidget);
      final again = state.saveRoute('新路线', [
        Geo.wgsToGcj(const Coord(31.2500, 121.4900)),
        Geo.wgsToGcj(const Coord(31.2510, 121.4900)),
      ]);
      await tester.pumpAndSettle();
      final againLen = RouteGeometry.build(again.points, closed: false).length;
      expect(
        find.textContaining('${againLen.toStringAsFixed(0)} 米'),
        findsOneWidget,
      );
      state.dispose();
    },
  );

  // ---------------------------------------------------------------------------
  // 原生桥超时与响应式布局
  // ---------------------------------------------------------------------------

  test(
    'NativeBridge call and tryCall time out when native never responds',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      mockChannel((call) async {
        if (call.method == 'neverReturns') {
          await Completer<void>().future;
        }
        return null;
      });
      await expectLater(
        NativeBridge.call(
          'neverReturns',
          null,
          const Duration(milliseconds: 40),
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(
        await NativeBridge.tryCall(
          'neverReturns',
          null,
          const Duration(milliseconds: 40),
        ),
        isNull,
      );
    },
  );

  // ---------------------------------------------------------------------------
  // 第三轮补充：NFC 错误不重放旧标签、GPX 格式错误提示
  // ---------------------------------------------------------------------------

  testWidgets(
    'NFC read error after an earlier successful read does not reopen the stale save dialog',
    (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      mockChannel((call) async {
        switch (call.method) {
          case 'getStatus':
            return hceStatus();
          case 'nfcStartReader':
          case 'nfcStopReader':
            return true;
          default:
            return null;
        }
      });
      final state = AppState(autoLocate: false);
      await state.init();
      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();
      await tester.tap(find.text('NFC').last);
      await tester.pumpAndSettle();

      // 第一次读取成功 → 弹出保存框，取消。
      await tester.tap(find.text('开始读取 NFC 标签'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('等待贴卡'), findsOneWidget);
      NativeBridge.onEvent?.call('nfcTag', {
        'bytes': NdefCodec.uri('https://example.com/old').toList(),
        'uid': 'AA',
        'tech': 'Ndef',
      });
      await tester.pumpAndSettle();
      expect(find.text('保存 NFC 卡片'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('保存 NFC 卡片'), findsNothing);
      expect(state.nfcLastRead, isNotNull);

      // 再次开始读取后发生错误：应提示错误，而不是把上一次的旧标签当作本次结果再次弹保存框。
      await tester.tap(find.text('开始读取 NFC 标签'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('等待贴卡'), findsOneWidget);
      NativeBridge.onEvent?.call('nfcError', '标签已离开，请保持贴近后重试');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('保存 NFC 卡片'), findsNothing);
      expect(find.text('标签已离开，请保持贴近后重试'), findsOneWidget);
      expect(state.nfcLastRead, isNull);
      expect(state.nfcCards, isEmpty);

      // 停止读取，结束循环动画后再结束测试。
      await tester.tap(find.text('点按停止读取'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('开始读取 NFC 标签'), findsOneWidget);
      state.dispose();
    },
  );

  test('GPX parse maps malformed XML to a friendly format error', () {
    expect(
      () => GpxFiles.parse('<gpx><trk><name>broken'),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('GPX 文件格式错误'),
        ),
      ),
    );
  });

  testWidgets(
    'Amap consent uses the shared alert-dialog style and fits landscape with large text',
    (tester) async {
      tester.view.physicalSize = const Size(640, 360);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      var consent = false;
      mockChannel(
        (call) async {
          switch (call.method) {
            case 'amapConfig':
              return amapConfig(consent: consent, hasKey: false);
            case 'amapSetConsent':
              consent = call.arguments == true;
              return amapConfig(consent: consent, hasKey: false);
            default:
              return null;
          }
        },
        consent: false,
        hasKey: false,
      );
      final state = AppState(autoLocate: false);
      await state.init();
      state.setTextScaleMode(1);
      state.setTextScaleValue(1.3);
      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();
      expect(state.maps.consent, isFalse);

      final consoleScroll = find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('启用高德真实地图'),
        120,
        scrollable: consoleScroll,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('启用高德真实地图'));
      await tester.pumpAndSettle();

      // 与「删除 NFC 卡片」等确认弹窗相同的 AlertDialog 浮层样式，而不是底部抽屉。
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('使用高德地图'), findsOneWidget);
      expect(find.text('地图服务与隐私说明'), findsOneWidget);
      expect(find.text('暂不使用'), findsOneWidget);
      expect(find.text('同意并继续'), findsOneWidget);
      expect(find.text('查看高德隐私政策'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('暂不使用'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(state.maps.consent, isFalse);

      await tester.scrollUntilVisible(
        find.text('启用高德真实地图'),
        120,
        scrollable: consoleScroll,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('启用高德真实地图'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('同意并继续'));
      await tester.pumpAndSettle();
      expect(state.maps.consent, isTrue);
      expect(tester.takeException(), isNull);
      state.dispose();
    },
  );

  testWidgets(
    'all four primary tabs render at 320px width with large text and in landscape',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      mockChannel(null);
      final state = AppState(autoLocate: false);
      await state.init();
      state.setTextScaleMode(1);
      state.setTextScaleValue(1.4);
      state.setThemeModeIndex(2);
      state.saveRoute('长名称测试路线用于检查窄屏溢出', [
        Geo.wgsToGcj(const Coord(31.2300, 121.4730)),
        Geo.wgsToGcj(const Coord(31.2310, 121.4740)),
      ], note: '备注文字很长用于验证路线行在窄屏和大字号下不会溢出');
      state.records = [
        const RunRecord(
          id: 9,
          endedAt: 1700000000000,
          routeName: '晨跑环线',
          distance: 1200,
          steps: 1500,
          laps: 2,
          duration: 480,
          reason: '已完成往返设定趟数 · 正常结束',
        ),
      ];
      state.addNfcCard(
        name: '一张名字比较长的 NFC 卡片',
        bytes: NdefCodec.uri('https://example.com/open').toList(),
        records: const [NdefRecordView('uri', 'https://example.com/open')],
      );

      await tester.pumpWidget(PositionSimulatorApp(state: state));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 每个标签页切换后必须确认目标页面真正显示，而不是只断言“没有异常”。
      final markers = <String, Finder>{
        'NFC': find.byTooltip('刷新 NFC 状态'),
        '路线': find.byTooltip('搜索路线'),
        '设置': find.text('外观与交互'),
        '开始': find.byTooltip('悬浮控制窗'),
      };
      for (final tab in ['NFC', '路线', '设置', '开始']) {
        await tester.tap(find.text(tab).last);
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: '320x568 1.4x 文本下 $tab 页不应溢出',
        );
        expect(markers[tab], findsOneWidget, reason: '点击「$tab」后应切换到对应页面');
      }

      // 横屏 640x360：宽度 ≥ 600 时切换为折叠侧边栏，标签文字被裁切不可点击，
      // 必须点击真实的侧边栏按钮（ValueKey 由目的地标签提供），并确认页面确实切换。
      tester.view.physicalSize = const Size(640, 360);
      await tester.pumpAndSettle();
      for (final tab in ['NFC', '路线', '设置', '开始']) {
        await tester.tap(find.byKey(ValueKey(tab)));
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: '横屏 640x360 下 $tab 页不应溢出',
        );
        expect(markers[tab], findsOneWidget, reason: '横屏点击侧边栏「$tab」后应切换到对应页面');
      }
      state.dispose();
    },
  );
}
