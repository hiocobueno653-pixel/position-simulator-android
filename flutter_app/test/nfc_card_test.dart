import 'dart:typed_data';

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

  test('NfcCard autoActions includes uri and package jumps', () {
    final card = NfcCard(
      id: 'c1',
      name: '教学楼 NFC',
      bytes: [...NdefCodec.uri('https://example.com/open')],
      records: NdefCodec.decode(NdefCodec.uri('https://example.com/open')),
    );
    expect(card.canAutoRun, isTrue);
    expect(card.autoActions.first['type'], 'uri');
  });

  test('NfcCard derives alipay-style scheme deep link before the https fallback', () {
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
    expect(actions.first['type'], 'uri');
    expect(actions.first['value'], 'alipay://nfc/app?id=12345');
    expect(actions.first['package'], 'com.eg.android.AlipayGphone');
    expect(actions[1], {
      'type': 'package',
      'value': 'com.eg.android.AlipayGphone',
    });
    expect(actions.any((a) => a['value'] == url), isTrue);
    expect(actions.last['value'], url);
  });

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
    final s = AppState(autoLocate: false);
    await s.init();
    final bytes = NdefCodec.uri('https://example.com/checkin').toList();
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
    s.deleteNfcCard(c.id);
    expect(s.nfcCards, isEmpty);
    s.dispose();
  });
}
