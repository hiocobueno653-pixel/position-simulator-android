import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/main.dart';
import 'package:position_simulator/src/core/geo.dart';
import 'package:position_simulator/src/core/models.dart';
import 'package:position_simulator/src/core/nfc_card.dart';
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

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
  }

  Future<void> openAmapSettings(WidgetTester tester, {int distance = 160}) async {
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

  testWidgets('NFC menu restores copy-summary and works after the popup has closed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    mockChannel(null);

    final copied = <String>[];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments;
            if (args is Map) copied.add('${args['text'] ?? ''}');
          }
          return null;
        });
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
  });

  // ---------------------------------------------------------------------------
  // NFC 手机模拟（HCE）
  // ---------------------------------------------------------------------------

  testWidgets('HCE card emulation reports success only when native preferred service is registered', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final hceCalls = <dynamic>[];
    var nfcSettingsOpened = 0;
    mockChannel((call) async {
      switch (call.method) {
        case 'getStatus':
          return {...defaultStatus(), 'hasNfc': true, 'nfcEnabled': true, 'hceSupported': true};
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
  });

  testWidgets('HCE activation failure keeps card inactive and surfaces the native reason', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    mockChannel((call) async {
      switch (call.method) {
        case 'getStatus':
          return {...defaultStatus(), 'hasNfc': true, 'nfcEnabled': true, 'hceSupported': true};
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
  });

  testWidgets('HCE is rejected up-front on devices without card emulation support', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var setHceCalls = 0;
    mockChannel((call) async {
      switch (call.method) {
        case 'getStatus':
          return {...defaultStatus(), 'hasNfc': true, 'nfcEnabled': true, 'hceSupported': false};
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
  });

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
          return {...defaultStatus(), 'hasNfc': true, 'nfcEnabled': true, 'hceSupported': true};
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

  testWidgets('Amap key save failure resets loading, keeps input, and retries successfully', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var attempts = 0;
    var fail = true;
    var savedKey = '';
    var consent = false;
    mockChannel((call) async {
      switch (call.method) {
        case 'amapConfig':
          return amapConfig(consent: consent, hasKey: savedKey.length == 32);
        case 'amapSetKey':
          attempts++;
          if (fail) {
            throw PlatformException(
              code: 'NATIVE_ERROR',
              message: '本机存储暂时不可用',
            );
          }
          savedKey = '${call.arguments ?? ''}';
          return amapConfig(consent: consent, hasKey: savedKey.length == 32);
        case 'amapSetConsent':
          consent = call.arguments == true;
          return amapConfig(consent: consent, hasKey: savedKey.length == 32);
        default:
          return null;
      }
    }, consent: false, hasKey: false);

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
  });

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

  testWidgets('Amap consent from settings uses the shared sheet and withdraw asks to confirm', (
    tester,
  ) async {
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
  });

  testWidgets('Amap consent write failure keeps state and shows an error banner', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    mockChannel((call) async {
      switch (call.method) {
        case 'amapConfig':
          return amapConfig(consent: false);
        case 'amapSetConsent':
          throw PlatformException(
            code: 'NATIVE_ERROR',
            message: '隐私授权写入失败',
          );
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
  });

  testWidgets('clearing the Amap key requires confirmation and cancel keeps the key', (
    tester,
  ) async {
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
  });

  testWidgets('Amap config read failure shows retry and recovers', (tester) async {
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
    state.saveRoute('图书馆定点', [
      Geo.wgsToGcj(const Coord(31.2400, 121.4800)),
    ]);
    await tester.pumpWidget(PositionSimulatorApp(state: state));
    await tester.pumpAndSettle();
    await tester.tap(find.text('路线').last);
    await tester.pumpAndSettle();
    return state;
  }

  testWidgets('switching tabs closes route search, clears the query and releases the keyboard', (
    tester,
  ) async {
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
  });

  testWidgets('system back closes route search first and keeps filtering on keyboard submit', (
    tester,
  ) async {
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
  });

  testWidgets('rapid open-then-back mid-animation ends closed without leaving focus behind', (
    tester,
  ) async {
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
  });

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
    mockChannel(null);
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
    final raw = jsonDecode(prefs.getString('position_simulator.routes.v1')!) as List;
    expect(raw, hasLength(3));
    expect(raw.any((e) => (e as Map)['id'] == 'r1'), isTrue);
    expect(raw.any((e) => (e as Map)['id'] == added.id), isTrue);
    s.dispose();
  });

  test('AppState.init starts independent native queries concurrently', () async {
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
  });
}
