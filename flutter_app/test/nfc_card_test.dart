import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/src/core/nfc_card.dart';
import 'package:position_simulator/src/platform/native_bridge.dart';
import 'package:position_simulator/src/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('NDEF text / uri / application records decode correctly', () {
    final text = NdefCodec.decode(NdefCodec.text('你好 NFC'));
    expect(text.single.kind, 'text');
    expect(text.single.value, '你好 NFC');

    final uri = NdefCodec.decode(
      NdefCodec.uri('https://example.com/check-in?a=1'),
    );
    expect(uri.single.kind, 'uri');
    expect(uri.single.value, 'https://example.com/check-in?a=1');

    final app = NdefCodec.decode(
      NdefCodec.application('com.example.campusrun'),
    );
    expect(app.single.kind, 'app');
    expect(app.single.value, 'com.example.campusrun');
  });

  test(
    'URI NDEF supports custom app schemes and rejects unsafe local URIs',
    () {
      final bytes = NdefCodec.uri('campus://checkin?spot=gate-2');
      expect(
        NdefCodec.decode(bytes).single.value,
        'campus://checkin?spot=gate-2',
      );
      expect(
        () => NdefCodec.uri('file:///sdcard/private.txt'),
        throwsArgumentError,
      );
      expect(() => NdefCodec.uri('javascript:alert(1)'), throwsArgumentError);
    },
  );

  test('NDEF multi-record message merges text and application records', () {
    final a = NdefCodec.text('CAMPUS-RUN');
    final b = NdefCodec.application('com.example.campusrun');
    final first = Uint8List.fromList(a)..[0] &= ~0x40; // clear ME
    final second = Uint8List.fromList(b)
      ..[0] &= ~0x80; // clear MB on the continuation record
    final merged = Uint8List.fromList([...first, ...second]);
    final records = NdefCodec.decode(merged);
    expect(records.length, 2);
    expect(records[0].kind, 'text');
    expect(records[1].kind, 'app');
    expect(records[1].value, 'com.example.campusrun');
  });

  test('NfcCard kindSummary lists record kinds only', () {
    final card = NfcCard(
      id: 'c-kind',
      name: '卡',
      bytes: const [],
      records: const [
        NdefRecordView('uri', 'https://example.com/a?b=c'),
        NdefRecordView('app', 'com.example.app'),
      ],
    );
    expect(card.kindSummary, '网址 + 应用');
    expect(card.summary, contains('https://example.com/a?b=c'));
  });

  test('NfcCard autoActions includes ndef, uri and package jumps', () {
    final card = NfcCard(
      id: 'c1',
      name: '教学楼 NFC',
      bytes: [...NdefCodec.uri('https://example.com/open')],
      records: NdefCodec.decode(NdefCodec.uri('https://example.com/open')),
    );
    expect(card.canAutoRun, isTrue);
    final actions = card.autoActions;
    expect(actions.first, {
      'type': 'ndef',
      'value': 'https://example.com/open',
    });
    expect(actions.any((a) => a['type'] == 'uri'), isTrue);
  });

  test('NfcCard keeps the original tag URL ahead of the query-param scheme deep link', () {
    const url =
        'https://render.alipay.com/p/s/ulink/qd?s=dc&scheme=alipay%3A%2F%2Fnfc%2Fapp%3Fid%3D12345';
    final card = NfcCard(
      id: 'c-deep',
      name: '支付宝碰一下',
      bytes: [
        ...NdefCodec.uri(url),
        ...NdefCodec.application('com.eg.android.AlipayGphone'),
      ],
      records: [
        ...NdefCodec.decode(NdefCodec.uri(url)),
        ...NdefCodec.decode(
          NdefCodec.application('com.eg.android.AlipayGphone'),
        ),
      ],
    );
    final actions = card.autoActions;
    // 系统贴卡时派发的是 ACTION_NDEF_DISCOVERED + 原始 URL，必须排在最前；
    // 直接打开 alipay://nfc/app 只会命中一个立即退出的中转页（真机实测无反应）。
    expect(actions[0], {
      'type': 'ndef',
      'value': url,
      'package': 'com.eg.android.AlipayGphone',
    });
    expect(actions[1], {
      'type': 'uri',
      'value': url,
      'package': 'com.eg.android.AlipayGphone',
    });
    expect(actions[2], {
      'type': 'uri',
      'value': 'alipay://nfc/app?id=12345',
      'package': 'com.eg.android.AlipayGphone',
    });
    expect(actions.last, {
      'type': 'package',
      'value': 'com.eg.android.AlipayGphone',
    });
  });

  test(
    'direct custom-scheme URI is used for the in-app page before AAR launch',
    () {
      final card = NfcCard(
        id: 'c-scheme',
        name: '校园打卡标签',
        bytes: const [],
        records: const [
          NdefRecordView('uri', 'campus://checkin?spot=gate-2'),
          NdefRecordView('app', 'com.example.campus'),
        ],
      );
      final actions = card.autoActions;
      expect(actions[0], {
        'type': 'ndef',
        'value': 'campus://checkin?spot=gate-2',
        'package': 'com.example.campus',
      });
      expect(actions[1], {
        'type': 'uri',
        'value': 'campus://checkin?spot=gate-2',
        'package': 'com.example.campus',
      });
      expect(actions.last, {'type': 'package', 'value': 'com.example.campus'});
      expect(card.actionSummary, 'NFC 标签直达 → 应用内页面 → 应用首页兜底');
    },
  );

  test('App Link page is tried before package home fallback', () {
    final card = NfcCard(
      id: 'c-applink',
      name: '操场签到',
      bytes: const [],
      records: const [
        NdefRecordView('uri', 'https://campus.example.edu/checkin?place=track'),
        NdefRecordView('app', 'com.example.campus'),
      ],
    );
    final actions = card.autoActions;
    expect(actions.first['type'], 'ndef');
    expect(
      actions.first['value'],
      'https://campus.example.edu/checkin?place=track',
    );
    expect(actions.first['package'], 'com.example.campus');
    expect(actions.last['type'], 'package');
  });

  test(
    'text deep links work while dangerous local URI schemes are ignored',
    () {
      final card = NfcCard(
        id: 'c-text',
        name: '文字深链',
        bytes: const [],
        records: const [
          NdefRecordView('text', 'campus://library/book/42'),
          NdefRecordView('uri', 'file:///sdcard/private.txt'),
          NdefRecordView('uri', 'javascript:alert(1)'),
        ],
      );
      final actions = card.autoActions;
      expect(actions, [
        {'type': 'uri', 'value': 'campus://library/book/42'},
      ]);
    },
  );

  test('NfcCard json roundtrip keeps bytes and records', () {
    final card = NfcCard(
      id: 'c2',
      name: '测试卡片',
      bytes: [...NdefCodec.text('hello')],
      records: NdefCodec.decode(NdefCodec.text('hello')),
      uid: 'AA:BB:CC',
      tech: 'Ndef',
      createdAt: 12345,
    );
    final restored = NfcCard.fromJson(card.toJson());
    expect(restored, isNotNull);
    expect(restored!.name, '测试卡片');
    expect(restored.bytes, card.bytes);
    expect(restored.records.single.value, 'hello');
    expect(restored.uid, 'AA:BB:CC');
  });

  test('AppState handles nfcTag event, saves and deletes a card', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    const channel = MethodChannel('com.wayspace/native');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'getStatus':
              return {'hasNfc': true, 'nfcEnabled': true};
            case 'nfcStartReader':
            case 'nfcStopReader':
              return true;
            default:
              return true;
          }
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final s = AppState(autoLocate: false);
    await s.init();
    // 未开始读卡时的标签事件（包括取消后的迟到回调）不应被处理。
    final bytes = NdefCodec.uri('https://example.com/checkin').toList();
    NativeBridge.onEvent?.call('nfcTag', {
      'bytes': bytes,
      'uid': 'AA:BB',
      'tech': 'Ndef',
    });
    expect(s.nfcLastRead, isNull);
    expect(await s.nfcStartReader(), isTrue);
    NativeBridge.onEvent?.call('nfcTag', {
      'bytes': bytes,
      'uid': 'AA:BB',
      'tech': 'Ndef',
    });
    expect(s.nfcLastRead, isNotNull);
    expect(s.nfcLastRead!.records.single.kind, 'uri');
    final c = s.addNfcCard(
      name: '操场签到',
      bytes: s.nfcLastRead!.bytes,
      records: s.nfcLastRead!.records,
      uid: s.nfcLastRead!.uid,
      tech: s.nfcLastRead!.tech,
    );
    expect(s.nfcCards.length, 1);
    expect(s.nfcCards.first.name, '操场签到');
    s.renameNfcCard(c.id, '操场 NFC');
    expect(s.nfcCards.first.name, '操场 NFC');
    await s.nfcStopReader();
    // 停止读卡后再次到达的迟到事件必须被丢弃，不得覆盖/清空本次结果。
    NativeBridge.onEvent?.call('nfcTag', {
      'bytes': NdefCodec.uri('https://example.com/late').toList(),
      'uid': 'CC:DD',
      'tech': 'Ndef',
    });
    expect(s.nfcLastRead!.records.single.value, 'https://example.com/checkin');
    await s.deleteNfcCard(c.id);
    expect(s.nfcCards, isEmpty);
    s.dispose();
  });

  test(
    'AppState starts NFC writing and reflects native write completion',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      const channel = MethodChannel('com.wayspace/native');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method == 'getStatus') {
              return {'hasNfc': true, 'nfcEnabled': true};
            }
            if (call.method == 'nfcPrepareWrite') return {'ok': true};
            return true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final s = AppState(autoLocate: false);
      await s.init();
      final res = await s.nfcWriteTag(
        content: 'https://example.com/campus/checkin',
        uriMode: true,
      );
      expect(res['ok'], isTrue);
      expect(s.nfcWriting, isTrue);
      expect(calls.any((c) => c.method == 'nfcPrepareWrite'), isTrue);
      NativeBridge.onEvent?.call('nfcWriteResult', {
        'ok': true,
        'message': '写入成功，已读回核验',
      });
      expect(s.nfcWriting, isFalse);
      expect(s.nfcWriteStatus, contains('写入成功'));
      await s.nfcCancelWrite();
      expect(s.nfcWriting, isFalse);
      s.dispose();
    },
  );

  test(
    'AppState runNfcCard sends actions with raw NDEF bytes to native',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      const channel = MethodChannel('com.wayspace/native');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method == 'nfcRunActions') {
              return {'ok': 1, 'exact': true, 'launchedBy': 'ndef'};
            }
            return true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final s = AppState(autoLocate: false);
      await s.init();
      final bytes = [
        ...NdefCodec.uri('https://render.alipay.com/p/s/ulink/qd?s=dc'),
        ...NdefCodec.application('com.eg.android.AlipayGphone'),
      ];
      final card = s.addNfcCard(
        name: '碰一下',
        bytes: bytes,
        records: const [
          NdefRecordView('uri', 'https://render.alipay.com/p/s/ulink/qd?s=dc'),
          NdefRecordView('app', 'com.eg.android.AlipayGphone'),
        ],
      );
      final res = await s.runNfcCard(card);
      expect(res['ok'], 1);
      final call = calls.singleWhere((c) => c.method == 'nfcRunActions');
      final args = Map<String, dynamic>.from(call.arguments as Map);
      expect(args['bytes'], bytes);
      final actions = (args['actions'] as List).cast<Map>();
      expect(actions.first['type'], 'ndef');
      expect(actions.first['package'], 'com.eg.android.AlipayGphone');
      s.dispose();
    },
  );
}
