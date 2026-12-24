import 'dart:convert';
import 'dart:typed_data';

/// 解码后的 NDEF 记录视图。kind: text / uri / app / mime / other。
class NdefRecordView {
  final String kind;
  final String value;
  final String? mimeType;
  const NdefRecordView(this.kind, this.value, {this.mimeType});

  String get label => switch (kind) {
    'text' => '文字',
    'uri' => '网址',
    'app' => '应用',
    'mime' => 'MIME',
    _ => '其他 NDEF',
  };

  String get display =>
      kind == 'mime' ? '$mimeType · ${value.isEmpty ? '（空）' : value}' : value;

  Map<String, dynamic> toJson() => {
    'kind': kind,
    'value': value,
    if (mimeType != null) 'mime': mimeType,
  };

  static NdefRecordView fromJson(Map<String, dynamic> j) => NdefRecordView(
    (j['kind'] ?? 'other').toString(),
    (j['value'] ?? '').toString(),
    mimeType: j['mime']?.toString(),
  );
}

/// 保存下来的 NFC 卡片：原始 NDEF 字节 + 解码摘要。点击后直接运行，无需再次读卡。
class NfcCard {
  final String id;
  String name;
  final List<int> bytes;
  final List<NdefRecordView> records;
  final String uid;
  final String tech;
  final int createdAt;

  NfcCard({
    required this.id,
    required this.name,
    required this.bytes,
    required this.records,
    this.uid = '',
    this.tech = '',
    this.createdAt = 0,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'bytes': bytes,
    'records': [for (final r in records) r.toJson()],
    'uid': uid,
    'tech': tech,
    'createdAt': createdAt,
  };

  static NfcCard? fromJson(Map<String, dynamic> j) {
    try {
      final raw = (j['bytes'] as List?)
          ?.map((e) => (e as num).toInt())
          .toList();
      if (raw == null || raw.isEmpty) return null;
      final rec = <NdefRecordView>[];
      for (final x in (j['records'] as List? ?? const [])) {
        if (x is Map) {
          rec.add(NdefRecordView.fromJson(Map<String, dynamic>.from(x)));
        }
      }
      if (rec.isEmpty) rec.addAll(NdefCodec.decode(Uint8List.fromList(raw)));
      return NfcCard(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? 'NFC 卡片').toString(),
        bytes: raw,
        records: rec,
        uid: (j['uid'] ?? '').toString(),
        tech: (j['tech'] ?? '').toString(),
        createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  String get summary {
    if (records.isEmpty) return '空 NDEF 卡片';
    return records.map((r) => '${r.label} · ${r.display}').join('  |  ');
  }

  /// 列表里使用的简短类型摘要（详细 NDEF 内容留在卡片详情页）。
  String get kindSummary {
    if (records.isEmpty) return '空 NDEF 卡片';
    return records.map((r) => r.label).toSet().join(' + ');
  }

  /// 可自动执行的动作（按“最可能打开应用内指定页面”的顺序排列）：
  /// 1. 系统 NFC 标签直达：对 URI 记录以 ACTION_NDEF_DISCOVERED 启动（附带同卡 AAR 包名与原始 NDEF 消息），
  ///    与贴卡时系统 NFC 服务的派发方式一致——支付宝“碰一下”等标签只认这个入口；
  /// 2. 原始 URI 的 ACTION_VIEW（App Link / 网页 / 自定义 Scheme）；
  /// 3. 从跳转参数中解析出的深链（如包装 URL 里的 scheme=alipay://...）与文字记录中的链接；
  /// 4. 同卡 Android Application Record 包名，仅在链接全部不可用时启动应用首页兜底。
  List<Map<String, String>> get autoActions {
    final uriRecords = <String>[];
    final wrappedDeepLinks = <String>[];
    final wrappedWebLinks = <String>[];
    final textLinks = <String>[];
    final appPackages = [
      for (final r in records)
        if (r.kind == 'app' && r.value.trim().isNotEmpty) r.value.trim(),
    ];
    final packageHint = appPackages.length == 1 ? appPackages.first : null;

    void extractWrappedLinks(String value) {
      final uri = Uri.tryParse(value);
      if (uri == null) return;
      const keys = [
        'scheme',
        'deeplink',
        'deep_link',
        'deepLink',
        'applink',
        'open_url',
        'openUrl',
        'target',
        'url',
        'redirect',
        'redirect_url',
        'redirectUrl',
        'fallback',
      ];
      for (final entry in uri.queryParametersAll.entries) {
        final key = keys.firstWhere(
          (k) => k.toLowerCase() == entry.key.toLowerCase(),
          orElse: () => '',
        );
        if (key.isEmpty) continue;
        for (final candidate in entry.value) {
          final trimmed = candidate.trim();
          final parsed = Uri.tryParse(trimmed);
          if (parsed == null || !_isLaunchableUri(trimmed)) continue;
          final scheme = parsed.scheme.toLowerCase();
          // 查询参数里的自定义 Scheme / intent:// 是应用内页面入口，但只是兜底：
          // 包装 URL 本身通常才是目标应用真正注册的入口（如支付宝碰一下）。
          if (scheme != 'http' && scheme != 'https') {
            wrappedDeepLinks.add(trimmed);
          } else if (trimmed != value) {
            wrappedWebLinks.add(trimmed);
          }
        }
      }
    }

    for (final r in records) {
      if (r.kind == 'uri' && r.value.trim().isNotEmpty) {
        final v = r.value.trim();
        extractWrappedLinks(v);
        if (_isLaunchableUri(v)) uriRecords.add(v);
      } else if (r.kind == 'text') {
        final v = r.value.trim();
        if (!_isLaunchableUri(v)) continue;
        extractWrappedLinks(v);
        textLinks.add(v);
      }
    }

    final actions = <Map<String, String>>[];
    final seen = <String>{};
    void addAction(Map<String, String> action) {
      final key =
          '${action['type']}|${action['value']}|${action['package'] ?? ''}';
      if (seen.add(key)) actions.add(action);
    }

    for (final link in uriRecords) {
      addAction({'type': 'ndef', 'value': link, 'package': ?packageHint});
    }
    for (final link in uriRecords) {
      addAction({'type': 'uri', 'value': link, 'package': ?packageHint});
    }
    for (final link in wrappedDeepLinks) {
      addAction({'type': 'uri', 'value': link, 'package': ?packageHint});
    }
    for (final link in textLinks) {
      addAction({'type': 'uri', 'value': link, 'package': ?packageHint});
    }
    for (final link in wrappedWebLinks) {
      addAction({'type': 'uri', 'value': link, 'package': ?packageHint});
    }
    for (final pkg in appPackages) {
      addAction({'type': 'package', 'value': pkg});
    }
    return actions;
  }

  static const _blockedSchemes = {
    'file',
    'content',
    'javascript',
    'data',
    'blob',
    'about',
    'android.resource',
  };

  static bool _isLaunchableUri(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed.length > 8192) return false;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return false;
    final scheme = uri.scheme.toLowerCase();
    if (scheme.isEmpty || _blockedSchemes.contains(scheme)) return false;
    if (scheme == 'http' || scheme == 'https') return uri.host.isNotEmpty;
    if (scheme == 'intent') {
      return trimmed.toLowerCase().endsWith(';end');
    }
    return RegExp(r'^[a-z][a-z0-9+.-]*$').hasMatch(scheme);
  }

  bool get canAutoRun => autoActions.isNotEmpty;

  String get actionSummary {
    final actions = autoActions;
    if (actions.isEmpty) return '仅查看内容';
    final hasNdef = actions.any((a) => a['type'] == 'ndef');
    final hasDirect = actions.any(
      (a) =>
          a['type'] == 'uri' &&
          !a['value']!.startsWith('http://') &&
          !a['value']!.startsWith('https://'),
    );
    final hasWeb = actions.any(
      (a) =>
          a['type'] == 'uri' &&
          (a['value']!.startsWith('http://') ||
              a['value']!.startsWith('https://')),
    );
    final hasApp = actions.any((a) => a['type'] == 'package');
    final parts = <String>[
      if (hasNdef) 'NFC 标签直达',
      if (hasDirect) '应用内页面',
      if (hasWeb) hasNdef || hasDirect ? '网页兜底' : '打开链接 / App Link',
      if (hasApp) hasNdef || hasWeb || hasDirect ? '应用首页兜底' : '启动应用',
    ];
    return parts.join(' → ');
  }

  String get sizeText => '${bytes.length} 字节 NDEF';
}

/// NDEF 消息编解码（Text / URI / Android Application Record / MIME）。
class NdefCodec {
  static const prefixes = [
    '',
    'http://www.',
    'https://www.',
    'http://',
    'https://',
    'tel:',
    'mailto:',
    'ftp://anonymous:anonymous@',
    'ftp://ftp.',
    'ftps://',
    'sftp://',
    'smb://',
    'nfs://',
    'ftp://',
    'dav://',
    'news:',
    'telnet://',
    'imap:',
    'rtsp://',
    'urn:',
    'pop:',
    'sip:',
    'sips:',
    'tftp:',
    'btspp://',
    'btl2cap://',
    'btgoep://',
    'tcpobex://',
    'irdaobex://',
    'file://',
    'urn:epc:id:',
    'urn:epc:tag:',
    'urn:epc:pat:',
    'urn:epc:raw:',
    'urn:epc:',
    'urn:nfc:',
  ];

  static Uint8List text(String value, [String language = 'zh']) {
    final lang = ascii.encode(language);
    if (lang.length > 63) throw ArgumentError('语言代码过长');
    final body = utf8.encode(value);
    final payload = Uint8List(1 + lang.length + body.length);
    payload[0] = lang.length;
    payload.setRange(1, 1 + lang.length, lang);
    payload.setRange(1 + lang.length, payload.length, body);
    return _record(0x54, payload);
  }

  static Uint8List uri(String value) {
    final v = value.trim();
    if (!NfcCard._isLaunchableUri(v)) {
      throw ArgumentError('请输入有效的 http/https 网址、应用深链或 Android Intent URI');
    }
    var best = 0;
    for (var i = 1; i < prefixes.length; i++) {
      if (v.startsWith(prefixes[i]) && prefixes[i].length > best) best = i;
    }
    final rest = v.substring(prefixes[best].length);
    final payload = Uint8List(1 + utf8.encode(rest).length);
    payload[0] = best;
    payload.setRange(1, payload.length, utf8.encode(rest));
    return _record(0x55, payload);
  }

  /// Android Application Record（TNF=4 external, type=android.com:pkg）。
  static Uint8List application(String packageName) {
    final type = utf8.encode('android.com:pkg');
    final payload = utf8.encode(packageName);
    final out = BytesBuilder();
    out.addByte(0xD4); // MB + ME + SR + TNF=4
    out.addByte(type.length);
    out.addByte(payload.length);
    out.add(type);
    out.add(payload);
    return out.toBytes();
  }

  static Uint8List _record(int type, Uint8List payload) {
    final short = payload.length <= 255;
    final out = BytesBuilder();
    out.addByte(short ? 0xD1 : 0xC1);
    out.addByte(1);
    if (short) {
      out.addByte(payload.length);
    } else {
      out.addByte((payload.length >> 24) & 0xFF);
      out.addByte((payload.length >> 16) & 0xFF);
      out.addByte((payload.length >> 8) & 0xFF);
      out.addByte(payload.length & 0xFF);
    }
    out.addByte(type);
    out.add(payload);
    return out.toBytes();
  }

  static List<NdefRecordView> decode(Uint8List bytes) {
    if (bytes.length > 65536) throw ArgumentError('NDEF 内容过大');
    var at = 0;
    final out = <NdefRecordView>[];
    var ended = false;

    int next() {
      if (at >= bytes.length) throw ArgumentError('NDEF 数据不完整');
      return bytes[at++];
    }

    Uint8List take(int n) {
      if (n < 0 || n > bytes.length - at) throw ArgumentError('NDEF 数据长度无效');
      final r = bytes.sublist(at, at + n);
      at += n;
      return r;
    }

    while (at < bytes.length) {
      final flags = next();
      if ((flags & 0x20) != 0) throw ArgumentError('暂不支持分块 NDEF 记录');
      if ((out.isEmpty && (flags & 0x80) == 0) ||
          (out.isNotEmpty && (flags & 0x80) != 0)) {
        throw ArgumentError('NDEF 消息起始标记无效');
      }
      final typeLength = next();
      var length = 0;
      if ((flags & 0x10) != 0) {
        length = next();
      } else {
        for (var i = 0; i < 4; i++) {
          length = (length << 8) | next();
        }
      }
      if (length > 65536) throw ArgumentError('NDEF 记录过大');
      final idLength = (flags & 8) != 0 ? next() : 0;
      final type = take(typeLength);
      take(idLength);
      final payload = take(length);
      final tnf = flags & 7;
      if (tnf == 1 && type.length == 1 && type[0] == 0x54) {
        if (payload.isEmpty) throw ArgumentError('文字记录为空');
        final langLength = payload[0] & 63;
        if (payload.length < 1 + langLength) throw ArgumentError('文字语言标记无效');
        out.add(
          NdefRecordView(
            'text',
            (payload[0] & 0x80) == 0
                ? utf8.decode(
                    payload.sublist(1 + langLength),
                    allowMalformed: true,
                  )
                : _utf16(payload.sublist(1 + langLength)),
          ),
        );
      } else if (tnf == 1 && type.length == 1 && type[0] == 0x55) {
        if (payload.isEmpty) throw ArgumentError('网址记录为空');
        final idx = payload[0];
        out.add(
          NdefRecordView(
            'uri',
            (idx < prefixes.length ? prefixes[idx] : '') +
                utf8.decode(payload.sublist(1), allowMalformed: true),
          ),
        );
      } else if (tnf == 4 &&
          utf8.decode(type, allowMalformed: true) == 'android.com:pkg') {
        out.add(
          NdefRecordView('app', utf8.decode(payload, allowMalformed: true)),
        );
      } else if (tnf == 2) {
        final mime = utf8.decode(type, allowMalformed: true);
        out.add(
          NdefRecordView(
            'mime',
            mime.startsWith('text/')
                ? utf8.decode(payload, allowMalformed: true)
                : '${payload.length} 字节',
            mimeType: mime,
          ),
        );
      } else {
        out.add(NdefRecordView('other', '${payload.length} 字节'));
      }
      if ((flags & 0x40) != 0) {
        ended = true;
        break;
      }
    }
    if (!ended || at != bytes.length) throw ArgumentError('NDEF 消息结束标记无效');
    return out;
  }

  static String _utf16(List<int> bytes) {
    if (bytes.length.isOdd) throw ArgumentError('UTF-16 文字记录长度无效');
    var offset = 0;
    var little = false;
    if (bytes.length >= 2 && bytes[0] == 0xff && bytes[1] == 0xfe) {
      little = true;
      offset = 2;
    } else if (bytes.length >= 2 && bytes[0] == 0xfe && bytes[1] == 0xff) {
      offset = 2;
    }
    return String.fromCharCodes([
      for (var i = offset; i < bytes.length; i += 2)
        little
            ? bytes[i] | (bytes[i + 1] << 8)
            : (bytes[i] << 8) | bytes[i + 1],
    ]);
  }
}

/// 一次 NFC 读取的结果（尚未保存）。
class NfcReadResult {
  final List<int> bytes;
  final List<NdefRecordView> records;
  final String uid;
  final String tech;
  const NfcReadResult({
    required this.bytes,
    required this.records,
    this.uid = '',
    this.tech = '',
  });
}
