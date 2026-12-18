import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/geo.dart';
import '../core/models.dart';
import '../core/route_geometry.dart';
import '../platform/amap.dart';
import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import 'coordinate_dialog.dart';
import 'ios_dialog.dart';
import 'theme.dart';

class AmapEditorPage extends StatefulWidget {
  final AppState state;
  final List<Coord> initial;
  final String? initialName;
  const AmapEditorPage({
    super.key,
    required this.state,
    this.initial = const [],
    this.initialName,
  });
  @override
  State<AmapEditorPage> createState() => _AmapEditorPageState();
}

class _AmapEditorPageState extends State<AmapEditorPage> {
  late List<Coord> _pts = List.of(widget.initial);
  final _undo = <List<Coord>>[], _redo = <List<Coord>>[];
  final _map = AmapController(), _search = TextEditingController();
  late Coord _center = _pts.isEmpty
      ? widget.state.realMapCoordinate ??
            Geo.wgsToGcj(const Coord(31.230416, 121.473701))
      : _pts.first;
  bool _searching = false, _allowExit = false;
  Timer? _terrainTimer;
  Future<void>? _terrainTask;
  bool _terrainBusy = false, _terrainDeclined = false, _saving = false;
  String _terrainStatus = '选点后自动获取地面海拔';
  bool get _changed => !_same(_pts, widget.initial);
  bool _same(List<Coord> a, List<Coord> b) =>
      a.length == b.length &&
      List.generate(a.length, (i) => a[i] == b[i]).every((v) => v);
  void _change(List<Coord> next) {
    try {
      validateRoute(next);
    } catch (e) {
      _message('路线最多 2000 个点，请使用有效经纬度');
      return;
    }
    if (_same(next, _pts)) return;
    _undo.add(List.of(_pts));
    if (_undo.length > 40) _undo.removeAt(0);
    _redo.clear();
    setState(() => _pts = List.of(next));
    _terrainTimer?.cancel();
    if (!_terrainDeclined && _pts.isNotEmpty) {
      _terrainTimer = Timer(const Duration(milliseconds: 450), _loadTerrain);
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  @override
  void dispose() {
    _search.dispose();
    _terrainTimer?.cancel();
    super.dispose();
  }

  double get _length => _pts.length < 2
      ? 0
      : RouteGeometry.build(
          _pts,
          closed: widget.state.engine.closedRoute,
        ).length;

  Future<void> _loadTerrain() async {
    if (_terrainTask != null) {
      await _terrainTask;
      // Points may have changed while the previous network request was pending.
      if (mounted) await _loadTerrain();
      return;
    }
    final task = _fetchTerrain();
    _terrainTask = task;
    try {
      await task;
    } finally {
      _terrainTask = null;
    }
  }

  Future<void> _fetchTerrain() async {
    if (_pts.isEmpty) return;
    if (!widget.state.elevationConsent) {
      final agreed = await showIosDialog<bool>(
        context,
        builder: (ctx) => IosDialog(
          title: '自动获取地面海拔',
          message:
              '将所选路线点的坐标发送至 Open-Meteo，查询 Copernicus DEM 地形高程（约 90 米分辨率）。不会发送姓名、路线名称或标签内容。数据为地面估算，不包含建筑楼层高度。查询失败时可重试或手动设置海拔。',
          actions: IosDialogButtons(
            cancelLabel: '暂用手动海拔',
            confirmLabel: '同意并获取',
            onCancel: () => Navigator.pop(ctx, false),
            onConfirm: () => Navigator.pop(ctx, true),
          ),
        ),
      );
      if (!mounted) return;
      if (agreed != true) {
        _terrainDeclined = true;
        setState(() => _terrainStatus = '自动海拔未启用 · 使用手动海拔');
        return;
      }
      await widget.state.allowElevation();
    }
    final missing = _pts.where((p) => p.altitude == null).toList();
    if (missing.isEmpty) return;
    setState(() {
      _terrainBusy = true;
      _terrainStatus = '正在查询地面海拔…';
    });
    try {
      final heights = await widget.state.elevation.lookup(missing);
      if (!mounted) return;
      final resolved = {
        for (var i = 0; i < missing.length; i++)
          '${missing[i].lat},${missing[i].lng}': heights[i],
      };
      setState(() {
        _pts = _pts.map((p) {
          final h = resolved['${p.lat},${p.lng}'];
          return p.altitude != null || h == null
              ? p
              : Coord(p.lat, p.lng, altitude: h);
        }).toList();
        final count = _pts.where((p) => p.altitude != null).length;
        _terrainStatus =
            '地面海拔 ${_pts.isNotEmpty && _pts.last.altitude != null ? _pts.last.altitude!.toStringAsFixed(1) : '—'} 米 · 已获取 $count/${_pts.length} 个点';
      });
    } catch (e) {
      if (mounted) setState(() => _terrainStatus = '海拔查询失败，请检查网络后重试或手动设置');
    } finally {
      if (mounted) setState(() => _terrainBusy = false);
    }
  }

  Future<void> _coordinate(
    Coord point, {
    int? index,
    String title = '坐标选点',
  }) async {
    final result = await showCoordinateDialog(
      context,
      point,
      title: title,
      confirm: index == null ? '添加点位' : '应用修改',
      onLocate: _map.center,
    );
    if (result == null || !mounted) return;
    final next = List<Coord>.of(_pts);
    if (index == null) {
      next.add(result);
    } else {
      next[index] = result;
    }
    _change(next);
    _map.center(result);
  }

  Future<void> _find() async {
    final query = _search.text.trim();
    if (query.isEmpty || _searching) return;
    FocusScope.of(context).unfocus();
    final pair = RegExp(r'^\s*([+-]?[\d.]+)\s*[,，;； ]\s*([+-]?[\d.]+)\s*$')
        .firstMatch(query);
    if (pair != null) {
      try {
        final p = CoordinateSystem.wgs84.toMap(
          Coord(double.parse(pair[1]!), double.parse(pair[2]!)),
        );
        await _map.center(p);
        if (mounted) await _coordinate(p);
      } catch (e) {
        _message('请输入有效的 WGS-84 纬度、经度');
      }
      return;
    }
    if (!widget.state.maps.consent) {
      await requestMapConsent(context, widget.state.maps);
      if (!mounted) return;
    }
    if (!widget.state.maps.ready) {
      await showAmapSettings(context, widget.state.maps);
      return;
    }
    setState(() => _searching = true);
    try {
      final raw = await NativeBridge.call('amapSearch', {
        'query': query,
        'lat': _center.lat,
        'lng': _center.lng,
      });
      if (!mounted) return;
      final found = (raw as List).cast<Map>();
      if (found.isEmpty) {
        _message('没有找到地点，请输入详细地址或坐标');
        return;
      }
      final selected = await showModalBottomSheet<Map>(
        context: context,
        showDragHandle: false,
        backgroundColor: const Color(0xFFF7F7FA),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 5,
                margin: const EdgeInsets.only(top: 8),
                decoration: BoxDecoration(
                  color: Palette.gray3,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 14, 20, 8),
                child: Row(
                  children: [
                    Text('选择搜索结果', style: IosText.title3),
                  ],
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  itemCount: found.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (ctx, i) {
                    final item = found[i];
                    return LiquidPressable(
                      radius: 14,
                      pressedScale: 0.985,
                      onTap: () => Navigator.pop(ctx, item),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            const IosIconBadge(
                              icon: Icons.place_rounded,
                              color: Palette.primary,
                              size: 32,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${item['name']}',
                                    style: IosText.headline.copyWith(fontSize: 15.5),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${item['address']}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: IosText.footnote,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
      if (selected != null && mounted) {
        final p = Coord(
          (selected['lat'] as num).toDouble(),
          (selected['lng'] as num).toDouble(),
        );
        await _map.center(p);
        if (mounted) await _coordinate(p, title: '${selected['name']}');
      }
    } on PlatformException catch (e) {
      if (mounted) _message(e.message ?? '搜索失败，请检查网络和地图设置');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _pointMenu(int index) async {
    if (index < 0 || index >= _pts.length) return;
    final action = await showIosSheet<String>(
      context,
      title: '点位 ${index + 1}${index == 0 ? ' · 起点' : ''}',
      items: [
        for (final entry in {
          'edit': '精确修改坐标',
          'center': '定位到此点',
          'copy': '复制 GPS 坐标',
          if (index > 0) 'up': '向前移动一位',
          if (index < _pts.length - 1) 'down': '向后移动一位',
          if (index > 0 && widget.state.engine.closedRoute)
            'start': '将此点作为起点',
          'delete': '删除点位',
        }.entries)
          IosSheetOption(
            entry.value,
            value: entry.key,
            destructive: entry.key == 'delete',
          ),
      ],
    );
    if (!mounted || action == null) return;
    final next = List<Coord>.of(_pts);
    switch (action) {
      case 'edit':
        await _coordinate(
          _pts[index],
          index: index,
          title: '编辑点位 ${index + 1}',
        );
        return;
      case 'center':
        await _map.center(_pts[index]);
        return;
      case 'copy':
        await Clipboard.setData(
          ClipboardData(text: Geo.mapToSystem(_pts[index]).toString()),
        );
        if (mounted) _message('已复制 WGS-84 坐标');
        return;
      case 'delete':
        next.removeAt(index);
      case 'up':
        next[index] = next[index - 1];
        next[index - 1] = _pts[index];
      case 'down':
        next[index] = next[index + 1];
        next[index + 1] = _pts[index];
      case 'start':
        _change([..._pts.skip(index), ..._pts.take(index)]);
        return;
    }
    _change(next);
  }

  Future<void> _points() async {
    final index = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: false,
      backgroundColor: const Color(0xFFF7F7FA),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 5,
              margin: const EdgeInsets.only(top: 8),
              decoration: BoxDecoration(
                color: Palette.gray3,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 14, 20, 8),
              child: Row(children: [Text('点位列表', style: IosText.title3)]),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _pts.length,
                itemBuilder: (ctx, i) => Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: LiquidPressable(
                    radius: 14,
                    pressedScale: 0.985,
                    onTap: () => Navigator.pop(ctx, i),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          IosIconBadge(
                            icon: i == 0
                                ? Icons.flag_rounded
                                : Icons.place_rounded,
                            color: i == 0 ? Palette.ok : Palette.primary,
                            size: 30,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '点位 ${i + 1}${i == 0 ? ' · 起点' : ''}',
                                  style: IosText.headline.copyWith(fontSize: 15),
                                ),
                                Text(
                                  'WGS-84  ${Geo.mapToSystem(_pts[i])} · 海拔 ${_pts[i].altitude?.toStringAsFixed(1) ?? '未获取'}${_pts[i].altitude == null ? '' : ' 米'}',
                                  style: IosText.caption,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (index != null && mounted) _pointMenu(index);
  }

  Future<void> _ring() async {
    final c = TextEditingController(text: '40');
    String? error;
    final radius = await showIosDialog<double>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => IosDialog(
          title: '生成环形路线',
          content: TextField(
            controller: c,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: '半径（5～5000 米）',
              errorText: error,
            ),
          ),
          actions: IosDialogButtons(
            confirmLabel: '生成',
            onCancel: () => Navigator.pop(ctx),
            onConfirm: () {
              final r = double.tryParse(c.text);
              if (r == null || !r.isFinite || r < 5 || r > 5000) {
                setS(() => error = '请输入 5～5000 米');
                return;
              }
              Navigator.pop(ctx, r);
            },
          ),
        ),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
    if (radius == null || !mounted) return;
    _change([
      for (var i = 0; i < 36; i++)
        Geo.offset(
          _center,
          radius * math.cos(2 * math.pi * i / 36),
          radius * math.sin(2 * math.pi * i / 36),
        ),
    ]);
    WidgetsBinding.instance.addPostFrameCallback((_) => _map.fit());
  }

  Future<void> _exit() async {
    final discard = await showIosDialog<bool>(
      context,
      builder: (ctx) => IosDialog(
        title: '放弃未保存的修改？',
        message: '当前点位尚未保存。',
        actions: IosDialogButtons(
          cancelLabel: '继续编辑',
          confirmLabel: '放弃修改',
          destructive: true,
          onCancel: () => Navigator.pop(ctx, false),
          onConfirm: () => Navigator.pop(ctx, true),
        ),
      ),
    );
    if (discard == true && mounted) {
      setState(() => _allowExit = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pop(context);
      });
    }
  }

  Future<void> _save() async {
    if (widget.state.running) {
      _message('请先停止模拟再保存路线');
      return;
    }
    _terrainTimer?.cancel();
    setState(() => _saving = true);
    await _loadTerrain();
    if (!mounted) return;
    if (widget.state.elevationConsent && _pts.any((p) => p.altitude == null)) {
      final proceed = await showIosDialog<bool>(
        context,
        builder: (ctx) => IosDialog(
          title: '部分海拔未获取',
          message: '可以返回重试，或先保存路线。没有地形高程的点位将使用首页设置的手动海拔。',
          actions: IosDialogButtons(
            cancelLabel: '返回重试',
            confirmLabel: '仍然保存',
            onCancel: () => Navigator.pop(ctx, false),
            onConfirm: () => Navigator.pop(ctx, true),
          ),
        ),
      );
      if (!mounted) return;
      if (proceed != true) {
        setState(() => _saving = false);
        return;
      }
    }
    if (_pts.isEmpty || _pts.length > 1 && _length < 30) {
      setState(() => _saving = false);
      _message('请保存一个定点，或至少 30 米的移动路线');
      return;
    }
    setState(() => _allowExit = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, List<Coord>.of(_pts));
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _allowExit || !_changed,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) _exit();
    },
    child: Scaffold(
      backgroundColor: Palette.bg,
      appBar: AppBar(
        title: Text(widget.initialName ?? '编辑路线'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () {
            if (_allowExit || !_changed) {
              Navigator.pop(context);
            } else {
              _exit();
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? '保存中…' : '保存路线'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _find(),
                      decoration: const InputDecoration(
                        hintText: '搜索地点或 WGS-84 纬度,经度',
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          color: Palette.secondaryLabel,
                        ),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  TextButton(
                    onPressed: _searching ? null : _find,
                    child: Text(_searching ? '搜索中' : '搜索'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: AmapView(
                  settings: widget.state.maps,
                  controller: _map,
                  points: List.of(_pts),
                  center: _pts.isEmpty ? widget.state.realMapCoordinate : null,
                  editable: true,
                  closed: widget.state.engine.closedRoute,
                  onTap: (p) => _change([..._pts, p]),
                  onLongPress: (p) => _coordinate(p, title: '长按选点'),
                  onPoi: (name, p) => _coordinate(p, title: name),
                  onPoint: _pointMenu,
                  onMove: (i, p) {
                    if (i >= 0 && i < _pts.length) {
                      if (p.lat == _pts[i].lat && p.lng == _pts[i].lng) return;
                      final next = List<Coord>.of(_pts);
                      next[i] = p;
                      _change(next);
                    }
                  },
                  onCamera: (p) => _center = p,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_pts.length} 个点 · ${widget.state.engine.closedRoute ? '一圈' : '单程'} ${_length.toStringAsFixed(0)} 米',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    tooltip: '缩小地图',
                    onPressed: () => _map.zoom(-1),
                    icon: const Icon(Icons.remove),
                  ),
                  IconButton(
                    tooltip: '放大地图',
                    onPressed: () => _map.zoom(1),
                    icon: const Icon(Icons.add),
                  ),
                  TextButton(onPressed: _map.fit, child: const Text('全览')),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 3,
                children: [
                  TextButton.icon(
                    onPressed: _undo.isEmpty
                        ? null
                        : () {
                            _redo.add(List.of(_pts));
                            setState(() => _pts = _undo.removeLast());
                          },
                    icon: const Icon(Icons.undo, size: 18),
                    label: const Text('撤销'),
                  ),
                  TextButton.icon(
                    onPressed: _redo.isEmpty
                        ? null
                        : () {
                            _undo.add(List.of(_pts));
                            setState(() => _pts = _redo.removeLast());
                          },
                    icon: const Icon(Icons.redo, size: 18),
                    label: const Text('重做'),
                  ),
                  TextButton(
                    onPressed: _pts.isEmpty
                        ? null
                        : () async {
                            final yes = await showIosConfirm(
                              context,
                              title: '清空当前点位？',
                              message: '清空后仍可撤销。',
                              confirmLabel: '清空',
                              destructive: true,
                            );
                            if (yes == true && mounted) _change([]);
                          },
                    child: const Text('清空'),
                  ),
                  TextButton(
                    onPressed: () => _coordinate(_center),
                    child: const Text('坐标加点'),
                  ),
                  TextButton(
                    onPressed: _pts.isEmpty ? null : _points,
                    child: const Text('点位列表'),
                  ),
                  TextButton(onPressed: _ring, child: const Text('环形')),
                  TextButton(
                    onPressed: _terrainBusy || _pts.isEmpty
                        ? null
                        : () {
                            _terrainDeclined = false;
                            _loadTerrain();
                          },
                    child: Text(_terrainBusy ? '海拔查询中' : '获取海拔'),
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                '点按加点 · 长按精确选点 · 点按标记编辑 · 长按标记拖动',
                style: TextStyle(fontSize: 11, color: Palette.muted),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Text(
                '$_terrainStatus\n高程：Open-Meteo / Copernicus DEM · 90 米地面估算',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: Palette.muted),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
