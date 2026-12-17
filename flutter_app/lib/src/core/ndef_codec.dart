import 'dart:convert';
import 'dart:typed_data';

class NdefEntry {
  final String kind;
  final String value;
  const NdefEntry(this.kind, this.value);
}

/// NDEF well-known Text / URI 记录编解码（与 Kotlin NdefCodec 对齐）。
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
    final payload = Uint8List(1 + lang.length + utf8.encode(value).length);
    payload[0] = lang.length;
    payload.setRange(1, 1 + lang.length, lang);
    payload.setRange(1 + lang.length, payload.length, utf8.encode(value));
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
    final normalized = v;
    var prefix = 0;
    var best = 0;
    for (var i = 1; i < prefixes.length; i++) {
      if (normalized.startsWith(prefixes[i]) && prefixes[i].length > best) {
        prefix = i;
        best = prefixes[i].length;
      }
    }
    final rest = normalized.substring(best);
    final payload = Uint8List(1 + utf8.encode(rest).length);
    payload[0] = prefix;
    payload.setRange(1, payload.length, utf8.encode(rest));
    return _record(0x55, payload);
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

  static List<NdefEntry> decode(Uint8List bytes) {
    if (bytes.length > 65536) throw ArgumentError('NDEF 内容过大');
    var at = 0;
    final out = <NdefEntry>[];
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
          NdefEntry(
            '文字',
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
          NdefEntry(
            '网址',
            (idx < prefixes.length ? prefixes[idx] : '') +
                utf8.decode(payload.sublist(1), allowMalformed: true),
          ),
        );
      } else {
        out.add(NdefEntry('其他 NDEF', '${payload.length} 字节'));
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
