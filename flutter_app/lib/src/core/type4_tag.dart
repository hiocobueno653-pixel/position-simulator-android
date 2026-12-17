import 'dart:typed_data';

/// NFC Forum Type 4 NDEF 应用（只读）——与 Kotlin Type4Tag 的协议状态机一致。
class Type4Tag {
  static final Uint8List aid = Uint8List.fromList([
    0xD2,
    0x76,
    0x00,
    0x00,
    0x85,
    0x01,
    0x01,
  ]);
  final Uint8List Function() message;
  final bool Function() enabled;
  int _selected = 0;
  int _file = 0;
  Uint8List _snapshot = Uint8List(0);
  bool _completed = false;
  int completedReads = 0;

  Type4Tag(this.message, {bool Function()? enabled})
    : enabled = enabled ?? (() => true);

  final List<int> _cc = [
    0x00,
    0x0F,
    0x20,
    0x00,
    0xFF,
    0x00,
    0xFF,
    0x04,
    0x06,
    0xE1,
    0x04,
    0x10,
    0x00,
    0x00,
    0xFF,
  ];

  void reset() {
    _selected = 0;
    _file = 0;
    _snapshot = Uint8List(0);
    _completed = false;
  }

  static Uint8List _status(int code) =>
      Uint8List.fromList([(code >> 8) & 0xFF, code & 0xFF]);

  Uint8List process(Uint8List? command) {
    if (!enabled()) {
      reset();
      return _status(0x6985);
    }
    if (command == null || command.length < 4) return _status(0x6700);
    int u(int i) => command[i];
    if (u(0) != 0) return _status(0x6E00);
    final ins = u(1);
    if (ins == 0xA4) {
      if (command.length < 5) return _status(0x6700);
      final length = u(4);
      if (length == 0 ||
          command.length < 5 + length ||
          command.length > 6 + length) {
        return _status(0x6700);
      }
      final data = command.sublist(5, 5 + length);
      if (u(2) == 4 && (u(3) == 0 || u(3) == 12)) {
        reset();
        if (!_equal(data, aid)) return _status(0x6A82);
        late Uint8List ndef;
        try {
          ndef = message();
        } catch (_) {
          return _status(0x6A84);
        }
        if (ndef.isEmpty || ndef.length > 4094) return _status(0x6A84);
        _snapshot = Uint8List(2 + ndef.length);
        _snapshot[0] = (ndef.length >> 8) & 0xFF;
        _snapshot[1] = ndef.length & 0xFF;
        _snapshot.setRange(2, _snapshot.length, ndef);
        _selected = 1;
        return _status(0x9000);
      }
      if ((u(2) != 0 && u(2) != 2) || (u(3) != 0 && u(3) != 12)) {
        return _status(0x6A86);
      }
      if (_selected == 0) return _status(0x6985);
      if (data.length != 2) return _status(0x6700);
      final id = (data[0] << 8) | data[1];
      _file = id == 0xE103 ? 1 : (id == 0xE104 ? 2 : 0);
      return _status(_file == 0 ? 0x6A82 : 0x9000);
    }
    if (ins == 0xB0) {
      if (command.length != 5) return _status(0x6700);
      if (_selected == 0 || _file == 0) return _status(0x6986);
      final offset = u(2) * 256 + u(3);
      final length = u(4) == 0 ? 256 : u(4);
      final bytes = _file == 1 ? Uint8List.fromList(_cc) : _snapshot;
      if (offset > bytes.length) return _status(0x6B00);
      final end = (offset + length < bytes.length)
          ? offset + length
          : bytes.length;
      if (_file == 2 && end == bytes.length && offset < end && !_completed) {
        completedReads++;
        _completed = true;
      }
      final out = Uint8List(end - offset + 2);
      out.setRange(0, end - offset, bytes.sublist(offset, end));
      final sw = offset + length > bytes.length ? 0x6282 : 0x9000;
      out[end - offset] = sw >> 8;
      out[end - offset + 1] = sw & 0xFF;
      return out;
    }
    if (ins == 0xD6) return _status(0x6986);
    return _status(0x6D00);
  }

  static bool _equal(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class Type4Reader {
  static Uint8List read(Uint8List Function(Uint8List) exchange) {
    Uint8List command(Uint8List bytes) {
      final result = exchange(bytes);
      if (result.length < 2) throw StateError('NFC 响应不完整');
      final sw = (result[result.length - 2] << 8) | result.last;
      if (sw != 0x9000 && sw != 0x6282) {
        throw StateError('NFC 标签不支持此命令（${sw.toRadixString(16)}）');
      }
      return result.sublist(0, result.length - 2);
    }

    command(Uint8List.fromList([0, 0xA4, 4, 0, 7, ...Type4Tag.aid, 0]));
    command(Uint8List.fromList([0, 0xA4, 0, 12, 2, 0xE1, 3]));
    final cc = command(Uint8List.fromList([0, 0xB0, 0, 0, 15]));
    if (cc.length < 15 || cc[7] != 4 || cc[13] != 0) {
      throw StateError('标签未提供可读取的 NDEF 文件');
    }
    final max = (((cc[3] << 8) | cc[4])).clamp(1, 240);
    command(Uint8List.fromList([0, 0xA4, 0, 12, 2, cc[9], cc[10]]));
    final nlen = command(Uint8List.fromList([0, 0xB0, 0, 0, 2]));
    final size = (nlen[0] << 8) | nlen[1];
    final cap = (cc[11] << 8) | cc[12];
    if (size < 1 || size > 32766 || size > cap - 2) {
      throw StateError('NDEF 内容为空或超出标签声明的容量');
    }
    final out = <int>[];
    var offset = 2;
    while (out.length < size) {
      final count = (max < size - out.length) ? max : size - out.length;
      final data = command(
        Uint8List.fromList([0, 0xB0, offset >> 8, offset & 0xFF, count]),
      );
      if (data.length != count) throw StateError('NDEF 内容读取不完整，请保持贴近');
      out.addAll(data);
      offset += data.length;
    }
    return Uint8List.fromList(out);
  }
}
