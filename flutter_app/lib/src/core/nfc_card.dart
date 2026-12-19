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

  /// 可自动执行的动作：网址 → 打开链接（含 deeplink 应用跳转）；应用 → 直接拉起。
  /// 顺序：真实 deeplink（带目标包名）→ 应用记录（直接拉起）→ 原 HTTPS 链接（兜底）。
  List<Map<String, String>> get autoActions {
    final deepLinks = <Map<String, String>>[];
    final packages = <Map<String, String>>[];
    final urls = <Map<String, String>>[];
    final appPackages = [
      for (final r in records)
        if (r.kind == 'app' && r.value.trim().isNotEmpty) r.value.trim(),
    ];
    for (final r in records) {
      if (r.kind == 'uri' && r.value.trim().isNotEmpty) {
        final v = r.value.trim();
        // 支付宝等「碰一下」NFC 标签的网址带 ?scheme=alipay%3A%2F%2F...，其真实深链在 scheme 参数里。
        // 先尝试该深链直接打开对应 App（同时带上同卡的应用包名，只让对应 App 处理）。
        final deep = _deepLinkFromUri(v);
        if (deep != null) {
          deepLinks.add({
            'type': 'uri',
            'value': deep,
            if (appPackages.isNotEmpty) 'package': appPackages.first,
          });
        }
        urls.add({'type': 'uri', 'value': v});
      } else if (r.kind == 'app' && r.value.trim().isNotEmpty) {
        packages.add({'type': 'package', 'value': r.value.trim()});
      } else if (r.kind == 'text') {
        final v = r.value.trim();
        final u = Uri.tryParse(v);
        if (u != null &&
            (u.scheme == 'http' || u.scheme == 'https') &&
            u.host.isNotEmpty) {
          urls.add({'type': 'uri', 'value': v});
        }
      }
    }
    return [...deepLinks, ...packages, ...urls];
  }

  static String? _deepLinkFromUri(String value) {
    try {
      final uri = Uri.tryParse(value);
      if (uri == null) return null;
      for (final key in ['scheme', 'url', 'target']) {
        final candidate = uri.queryParameters[key]?.trim();
        if (candidate == null || candidate.isEmpty) continue;
        final u = Uri.tryParse(candidate);
        if (u != null &&
            u.scheme.isNotEmpty &&
            u.scheme != 'http' &&
            u.scheme != 'https') {
          return candidate;
        }
      }
    } catch (_) {
      // 非法 URL 不应让整张卡片无法运行
    }
    return null;
  }

  bool get canAutoRun => autoActions.isNotEmpty;

  String get actionSummary {
    final list = <String>[];
    for (final r in records) {
      if (r.kind == 'uri') list.add('打开链接');
      if (r.kind == 'app') list.add('启动 ${r.value}');
    }
    return list.isEmpty ? '仅查看文字' : list.join(' → ');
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
    final uri = Uri.tryParse(v);
    if (uri == null ||
        (uri.scheme.toLowerCase() != 'http' &&
            uri.scheme.toLowerCase() != 'https') ||
        uri.host.isEmpty) {
      throw ArgumentError('请输入有效的 http 或 https 网址');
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
