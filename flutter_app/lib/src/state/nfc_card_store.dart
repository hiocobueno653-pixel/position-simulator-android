import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/nfc_card.dart';

/// 已保存 NFC 卡片与 HCE 关联卡片 id 的本地仓储。
class NfcCardStore {
  static const _kCards = 'position_simulator.nfc.cards.v1';
  static const _kHceCard = 'position_simulator.nfc.hceCard.v1';

  SharedPreferences? _prefs;
  List<NfcCard> cards = [];
  String? hceCardId;
  int _lastId = 0;

  void load(SharedPreferences? p) {
    _prefs = p;
    if (p == null) return;
    try {
      final rawNfc = p.getString(_kCards);
      if (rawNfc != null && rawNfc.isNotEmpty) {
        final decoded = jsonDecode(rawNfc);
        if (decoded is List) {
          final restored = <NfcCard>[];
          for (final item in decoded) {
            if (item is! Map) continue;
            final c = NfcCard.fromJson(Map<String, dynamic>.from(item));
            if (c != null && c.id.isNotEmpty) restored.add(c);
          }
          cards = restored;
        }
      }
    } catch (_) {}

    try {
      final hid = p.getString(_kHceCard);
      hceCardId = byId(hid) != null ? hid : null;
    } catch (_) {}
  }

  void save() {
    _prefs?.setString(
      _kCards,
      jsonEncode([for (final c in cards) c.toJson()]),
    );
    if (hceCardId == null) {
      _prefs?.remove(_kHceCard);
    } else {
      _prefs?.setString(_kHceCard, hceCardId!);
    }
  }

  NfcCard? byId(String? id) {
    if (id == null) return null;
    for (final c in cards) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// 新建卡片并置于最前；毫秒/微秒时钟粒度较粗时仍保证 id 单调唯一。
  NfcCard add({
    required String name,
    required List<int> bytes,
    required List<NdefRecordView> records,
    String uid = '',
    String tech = '',
  }) {
    var now = DateTime.now().microsecondsSinceEpoch;
    if (now <= _lastId) now = _lastId + 1;
    _lastId = now;
    final card = NfcCard(
      id: 'nfc_$now',
      name: name.trim().isEmpty ? 'NFC 卡片' : name.trim(),
      bytes: List<int>.unmodifiable(bytes),
      records: List<NdefRecordView>.unmodifiable(records),
      uid: uid,
      tech: tech,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    cards.insert(0, card);
    save();
    return card;
  }

  void rename(String id, String name) {
    for (final c in cards) {
      if (c.id == id) c.name = name.trim().isEmpty ? 'NFC 卡片' : name.trim();
    }
    save();
  }

  /// 从库中移除卡片并解除 HCE 关联（HCE 原生状态由调用方先行处理）。
  void remove(String id) {
    cards.removeWhere((c) => c.id == id);
    if (hceCardId == id) hceCardId = null;
    save();
  }
}
