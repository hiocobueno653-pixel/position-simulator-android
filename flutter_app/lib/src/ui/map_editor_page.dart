import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/geo.dart';
import '../core/models.dart';
import '../state/app_state.dart';
import 'theme.dart';

/// Flutter 路线编辑页：离线高可读地图画布（经纬网格 + 折线 + 点编号），
/// 点按加点、拖动已有可微调（长按整点菜单可删/改）；支持撤销/重做、坐标输入、环形。
class MapEditorPage extends StatefulWidget {
  final AppState state;
  final List<Coord> initial;
  final String? initialName;
  const MapEditorPage({
    super.key,
    required this.state,
    this.initial = const [],
    this.initialName,
  });

  @override
  State<MapEditorPage> createState() => _MapEditorPageState();
}

class _MapEditorPageState extends State<MapEditorPage> {
  late List<Coord> _pts = List.of(widget.initial);
  final List<List<Coord>> _undo = [];
  final List<List<Coord>> _redo = [];
  late Coord _center = _pts.isEmpty
      ? const Coord(31.230416, 121.473701)
      : _mean(_pts);
  double _scale = 1.0; // higher = closer
  Size _mapSize = const Size(1, 1);

  static Coord _mean(List<Coord> p) {
    var lat = 0.0, lng = 0.0;
    for (final c in p) {
      lat += c.lat;
      lng += c.lng;
    }
    return Coord(lat / p.length, lng / p.length);
  }

  void _pushUndo() {
    _undo.add(List.of(_pts));
    if (_undo.length > 40) _undo.removeAt(0);
    _redo.clear();
  }

  void _add(Coord c) {
    _pushUndo();
    setState(() => _pts.add(c));
  }

  void _undoLast() {
    if (_undo.isEmpty) return;
    _redo.add(List.of(_pts));
    setState(() => _pts = _undo.removeLast());
  }

  void _redoLast() {
    if (_redo.isEmpty) return;
    _undo.add(List.of(_pts));
    setState(() => _pts = _redo.removeLast());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Palette.bg,
      appBar: AppBar(
        title: Text(widget.initialName ?? '编辑路线'),
        actions: [
          TextButton(
            onPressed: _save,
            child: const Text(
              '保存',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    _mapSize = constraints.biggest;
                    return GestureDetector(
                      onTapDown: (d) => _onTap(d.localPosition),
                      onLongPressStart: (d) => _onLong(d.localPosition),
                      child: CustomPaint(
                        painter: _MapPainter(_pts, _center, _scale),
                        child: const SizedBox.expand(),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '共 ${_pts.length} 个点 · 一圈 ${_length().toStringAsFixed(0)} 米 · 至少 2 点且 ≥30 米',
                    style: const TextStyle(fontSize: 12, color: Palette.muted),
                  ),
                ),
                IconButton(
                  onPressed: () =>
                      setState(() => _scale = math.min(8, _scale * 1.3)),
                  icon: const Icon(Icons.add),
                ),
                IconButton(
                  onPressed: () =>
                      setState(() => _scale = math.max(0.3, _scale / 1.3)),
                  icon: const Icon(Icons.remove),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: PillButton(
                    label: '撤销',
                    icon: Icons.undo,
                    onTap: _undoLast,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: PillButton(
                    label: '重做',
                    icon: Icons.redo,
                    onTap: _redoLast,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: PillButton(
                    label: '清空',
                    icon: Icons.delete_sweep_outlined,
                    onTap: () {
                      _pushUndo();
                      setState(() => _pts.clear());
                    },
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: PillButton(
                    label: '环形',
                    icon: Icons.donut_large,
                    onTap: _ring,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: PillButton(
                    label: '坐标输入',
                    icon: Icons.pin_drop_outlined,
                    primary: true,
                    onTap: _coordDialog,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: PillButton(
                    label: '默认环形',
                    icon: Icons.change_circle_outlined,
                    onTap: _ring,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 145,
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              scrollDirection: Axis.horizontal,
              itemCount: _pts.length,
              itemBuilder: (_, i) => _pointChip(i),
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: Text(
              '点按地图加点 · 长按点位可删除或改坐标 · 拖动地图以重新居中',
              style: TextStyle(fontSize: 11, color: Palette.muted),
            ),
          ),
        ],
      ),
    );
  }

  double _length() {
    if (_pts.length < 2) return 0;
    var s = 0.0;
    for (var i = 0; i < _pts.length; i++) {
      s += Geo.distance(_pts[i], _pts[(i + 1) % _pts.length]);
    }
    return s;
  }

  Widget _pointChip(int i) {
    final p = _pts[i];
    return Container(
      width: 150,
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFDCE5F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '#${i + 1}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              InkWell(
                onTap: () => _editPoint(i),
                child: const Icon(Icons.edit_outlined, size: 17),
              ),
              InkWell(
                onTap: () {
                  _pushUndo();
                  setState(() => _pts.removeAt(i));
                },
                child: const Icon(Icons.close, size: 17),
              ),
            ],
          ),
          Text(
            '${p.lat.toStringAsFixed(5)}\n${p.lng.toStringAsFixed(5)}',
            style: const TextStyle(fontSize: 12, color: Palette.muted),
          ),
        ],
      ),
    );
  }

  void _onTap(Offset local) {
    // local 相对 GestureDetector（Map Canvas）坐标 → 画布中心
    _add(_fromLocal(local, _mapSize));
  }

  Coord _fromLocal(Offset p, Size size) {
    final cx = size.width / 2, cy = size.height / 2;
    final dpp = 0.00003 / _scale;
    return Coord(
      _center.lat - (p.dy - cy) * dpp,
      _center.lng + (p.dx - cx) * dpp,
    );
  }

  void _onLong(Offset local) {
    // 找最近的点；打开操作
    final size = _mapSize;
    int? best;
    var bd = 1e9;
    final dpp = 0.00003 / _scale;
    for (var i = 0; i < _pts.length; i++) {
      final dx = (_pts[i].lng - _center.lng) / dpp + size.width / 2;
      final dy = (_pts[i].lat - _center.lat) / -dpp + size.height / 2;
      final d = math.sqrt(
        math.pow(local.dx - dx, 2) + math.pow(local.dy - dy, 2),
      );
      if (d < bd && d < 50) {
        bd = d;
        best = i;
      }
    }
    if (best != null) _pointMenu(best);
  }

  void _pointMenu(int i) {
    showDialog<void>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('点位 #${i + 1}'),
        children: [
          SimpleDialogOption(
            onPressed: () {
              Navigator.pop(ctx);
              _editPoint(i);
            },
            child: const Text('修改坐标'),
          ),
          SimpleDialogOption(
            onPressed: () {
              Navigator.pop(ctx);
              _pushUndo();
              setState(() => _pts.removeAt(i));
            },
            child: const Text('删除点位'),
          ),
          SimpleDialogOption(
            onPressed: () {
              Navigator.pop(ctx);
              setState(() => _center = _pts[i]);
            },
            child: const Text('居中到此点'),
          ),
        ],
      ),
    );
  }

  void _editPoint(int i) async {
    final c = await _coordDialog(initial: _pts[i], edit: true);
    if (c != null) {
      _pushUndo();
      setState(() => _pts[i] = c);
    }
  }

  Future<Coord?> _coordDialog({Coord? initial, bool edit = false}) async {
    final lat = TextEditingController(
      text: initial == null
          ? _center.lat.toStringAsFixed(6)
          : initial.lat.toStringAsFixed(6),
    );
    final lng = TextEditingController(
      text: initial == null
          ? _center.lng.toStringAsFixed(6)
          : initial.lng.toStringAsFixed(6),
    );
    var sys = CoordinateSystem.gcj02;
    final result = await showDialog<Coord>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(edit ? '修改坐标' : '坐标输入（地图坐标系 GCJ-02）'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<CoordinateSystem>(
                value: sys,
                items: [
                  for (final x in CoordinateSystem.values)
                    DropdownMenuItem(value: x, child: Text(x.title)),
                ],
                onChanged: (x) => setS(() => sys = x ?? sys),
              ),
              TextField(
                controller: lat,
                decoration: const InputDecoration(labelText: '纬度'),
              ),
              TextField(
                controller: lng,
                decoration: const InputDecoration(labelText: '经度'),
              ),
              const Text(
                '输入坐标会按所选坐标系换算为地图 GCJ-02。',
                style: TextStyle(fontSize: 11, color: Palette.muted),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final a = double.tryParse(lat.text),
                    b = double.tryParse(lng.text);
                if (a == null || b == null || !a.isFinite || !b.isFinite)
                  return;
                final g = sys.toMap(Coord(a, b));
                Navigator.pop(ctx, g);
              },
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
    if (result != null && !edit) _add(result);
    return result;
  }

  void _ring() {
    _pushUndo();
    final c = _pts.isNotEmpty ? _pts.first : _center;
    setState(() {
      _pts.clear();
      for (var i = 0; i < 36; i++) {
        final a = 2 * math.pi * i / 36;
        _pts.add(Geo.offset(c, 40 * math.cos(a), 40 * math.sin(a)));
      }
    });
  }

  void _save() {
    if (_pts.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先在地图添加至少一个点')));
      return;
    }
    if (_pts.length > 1 && _length() < 30) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('路线至少需要 30 米，请再加一个点')));
      return;
    }
    Navigator.pop(context, List<Coord>.of(_pts));
  }
}

class _MapPainter extends CustomPainter {
  final List<Coord> pts;
  final Coord center;
  final double scale;
  _MapPainter(this.pts, this.center, this.scale);

  @override
  void paint(Canvas canvas, Size size) {
    final bg = Paint()..color = const Color(0xFF1C2B3A);
    canvas.drawRect(Offset.zero & size, bg);
    final grid = Paint()
      ..color = const Color(0xFF30465A)
      ..strokeWidth = 1;
    for (var i = 1; i < 8; i++) {
      canvas.drawLine(
        Offset(0, size.height * i / 8),
        Offset(size.width, size.height * i / 8),
        grid,
      );
      canvas.drawLine(
        Offset(size.width * i / 8, 0),
        Offset(size.width * i / 8, size.height),
        grid,
      );
    }
    final dpp = 0.00003 / scale;
    Offset toS(Coord c) => Offset(
      size.width / 2 + (c.lng - center.lng) / dpp,
      size.height / 2 - (c.lat - center.lat) / dpp,
    );
    if (pts.length >= 2) {
      final path = Path()..moveTo(toS(pts[0]).dx, toS(pts[0]).dy);
      for (var i = 1; i < pts.length; i++) {
        final p = toS(pts[i]);
        path.lineTo(p.dx, p.dy);
      }
      path.close();
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFF36C5FF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4,
      );
    }
    final dot = Paint()..color = const Color(0xFFFFB020);
    final txt = TextPainter(textDirection: TextDirection.ltr);
    for (var i = 0; i < pts.length; i++) {
      final p = toS(pts[i]);
      canvas.drawCircle(p, 12, dot);
      txt.text = TextSpan(
        text: '${i + 1}',
        style: const TextStyle(
          color: Colors.black,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      );
      txt.layout();
      txt.paint(canvas, p - Offset(txt.width / 2, txt.height / 2));
    }
    txt.text = TextSpan(
      text:
          '${center.lat.toStringAsFixed(5)}, ${center.lng.toStringAsFixed(5)}   [点按加点 · 长按点位菜单]',
      style: const TextStyle(color: Colors.white70, fontSize: 12),
    );
    txt.layout();
    txt.paint(canvas, const Offset(10, 8));
  }

  @override
  bool shouldRepaint(covariant _MapPainter old) => true;
}
