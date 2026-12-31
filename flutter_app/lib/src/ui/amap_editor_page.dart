import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/geo.dart';
import '../core/models.dart';
import '../core/route_geometry.dart';
import 'amap_settings_page.dart';
import 'amap_view.dart';
import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import 'coordinate_dialog.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 交互式高德地图路线编辑器（纯 `prism_ui` `PrismScaffold` + `LiquidGlass` 浮层工具栏）。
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
  final _undo = <List<Coord>>[];
  final _redo = <List<Coord>>[];
  final _map = AmapController();
  final _search = TextEditingController();
  late Coord _center = _pts.isEmpty
      ? widget.state.realMapCoordinate ??
            Geo.wgsToGcj(const Coord(31.230416, 121.473701))
      : _pts.first;
  bool _searching = false;
  bool _allowExit = false;
  Timer? _terrainTimer;
  Future<void>? _terrainTask;
  bool _terrainBusy = false;
  bool _terrainDeclined = false;
  bool _saving = false;
  String _terrainStatus = '选点后自动获取地面海拔';

  bool get _changed => !_same(_pts, widget.initial);

  bool _same(List<Coord> a, List<Coord> b) =>
      a.length == b.length &&
      List.generate(a.length, (i) => a[i] == b[i]).every((v) => v);

  double _lengthValue = 0;
  List<Coord>? _lengthPts;
  bool? _lengthClosed;

  double get _length {
    if (_pts.length < 2) return 0;
    final closed = widget.state.engine.closedRoute;
    if (identical(_lengthPts, _pts) && _lengthClosed == closed) {
      return _lengthValue;
    }
    _lengthPts = _pts;
    _lengthClosed = closed;
    _lengthValue = RouteGeometry.build(_pts, closed: closed).length;
    return _lengthValue;
  }

  @override
  void dispose() {
    _search.dispose();
    _terrainTimer?.cancel();
    super.dispose();
  }

  void _change(List<Coord> next) {
    try {
      validateRoute(next);
    } catch (_) {
      showPrismBanner(
        context,
        '路线最多 2000 个点，请使用有效经纬度',
        level: BannerLevel.warning,
      );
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

  Future<void> _loadTerrain() async {
    if (_terrainTask != null) {
      await _terrainTask;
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
    // 先计算缺失海拔：所有点都已有海拔时无需联网，也不应弹出隐私授权确认。
    final missing = <int>[];
    for (var i = 0; i < _pts.length; i++) {
      if (_pts[i].altitude == null) missing.add(i);
    }
    if (missing.isEmpty) {
      if (mounted) setState(() => _terrainStatus = '已获取全部点位海拔');
      return;
    }
    if (!widget.state.elevationConsent) {
      // 用户已拒绝过且未在设置页重新授权：不再反复弹窗打扰。
      if (_terrainDeclined) return;
      final agreed = await showPrismConfirmDialog(
        context,
        title: '自动获取地面海拔',
        message: '将所选路线点的坐标发送至 Open-Meteo，查询 Copernicus DEM 地形高程（约 90 米分辨率）。不会发送姓名或路线名称，查询失败可重试或改用手动海拔。',
        cancelLabel: '暂用手动海拔',
        confirmLabel: '同意并获取',
      );
      if (!mounted) return;
      if (!agreed) {
        _terrainDeclined = true;
        setState(() => _terrainStatus = '自动海拔未启用 · 使用手动海拔');
        return;
      }
      final saved = await widget.state.allowElevation();
      if (!mounted) return;
      if (!saved) {
        _terrainDeclined = true;
        setState(() => _terrainStatus = '无法保存海拔授权 · 使用手动海拔');
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      _terrainBusy = true;
      _terrainStatus = '正在获取地面海拔…';
    });
    final snap = [for (final i in missing) _pts[i]];
    try {
      final alts = await widget.state.elevation.lookup(snap);
      if (!mounted) return;
      final updated = List<Coord>.of(_pts);
      var filled = 0;
      for (var k = 0; k < missing.length; k++) {
        final idx = missing[k];
        if (idx < updated.length && updated[idx] == snap[k]) {
          updated[idx] = updated[idx].copyWith(altitude: alts[k]);
          filled++;
        }
      }
      setState(() {
        _pts = updated;
        _terrainBusy = false;
        _terrainStatus = filled > 0
            ? '地形海拔已更新（${updated.where((p) => p.altitude != null).length}/${updated.length}）'
            : '已获取地面海拔';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _terrainBusy = false;
        _terrainStatus = '地形海拔获取失败 · 可重试或用手动值';
      });
    }
  }

  Future<void> _searchPlace() async {
    final q = _search.text.trim();
    if (q.isEmpty || _searching) return;
    // 触摸点按不一定会收起键盘：搜索/弹窗前主动释放焦点，避免横屏下键盘遮挡结果弹窗。
    FocusManager.instance.primaryFocus?.unfocus();
    if (!widget.state.maps.ready) {
      await showAmapSettings(context, widget.state.maps);
      return;
    }
    setState(() => _searching = true);
    try {
      final raw = await NativeBridge.call('amapSearch', {
        'query': q,
        'lat': _center.lat,
        'lng': _center.lng,
      }, const Duration(seconds: 15));
      if (!mounted) return;
      final items = (raw as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (items.isEmpty) {
        showPrismBanner(context, '未找到「$q」相关地点', level: BannerLevel.warning);
        return;
      }
      final picked = await showFloatingDialog<Map<String, dynamic>>(
        context: context,
        child: AlertDialog(
          title: '选择地点',
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              generateGroup([
                for (final item in items.take(8))
                  DecorationListItem(
                    onPressed: () => Navigator.of(context).pop(item),
                    title: Text('${item['name'] ?? ''}'),
                    subtitle: '${item['address'] ?? ''}'.isEmpty
                        ? null
                        : Text('${item['address']}'),
                  ),
              ]),
            ],
          ),
        ),
      );
      if (picked != null && mounted) {
        final p = Coord(
          (picked['lat'] as num).toDouble(),
          (picked['lng'] as num).toDouble(),
        );
        await _map.center(p);
        if (!mounted) return;
        _change([..._pts, p]);
        showPrismBanner(
          context,
          '已添加「${picked['name']}」',
          level: BannerLevel.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showPrismBanner(
          context,
          friendlyErrorMessage(e),
          level: BannerLevel.error,
        );
      }
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _coordinate(Coord initial, {int? index}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final coord = await showCoordinateDialog(context, initial);
    if (coord == null || !mounted) return;
    final next = List<Coord>.of(_pts);
    if (index == null) {
      next.add(coord);
    } else if (index >= 0 && index < next.length) {
      next[index] = coord;
    }
    _change(next);
    await _map.center(coord);
  }

  Future<void> _pointActions(int index) async {
    if (index < 0 || index >= _pts.length) return;
    final action = await showFloatingDialog<String>(
      context: context,
      child: AlertDialog(
        title: '点位 ${index + 1}${index == 0 ? ' · 起点' : ''}',
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
        child: generateGroup([
          PrismRowCard(
            title: '精确修改坐标',
            onPressed: () => Navigator.of(context).pop('edit'),
          ),
          PrismRowCard(
            title: '定位到此点',
            onPressed: () => Navigator.of(context).pop('center'),
          ),
          PrismRowCard(
            title: '复制 GPS 坐标',
            onPressed: () => Navigator.of(context).pop('copy'),
          ),
          if (index > 0 && widget.state.engine.closedRoute)
            PrismRowCard(
              title: '设为起点',
              onPressed: () => Navigator.of(context).pop('start'),
            ),
          PrismRowCard(
            title: '删除此点',
            titleColor: context.colorScheme.destructive,
            onPressed: () => Navigator.of(context).pop('delete'),
          ),
        ]),
      ),
    );
    if (!mounted || action == null) return;
    final next = List<Coord>.of(_pts);
    switch (action) {
      case 'edit':
        await _coordinate(_pts[index], index: index);
      case 'center':
        await _map.center(_pts[index]);
      case 'copy':
        await Clipboard.setData(
          ClipboardData(text: Geo.mapToSystem(_pts[index]).toString()),
        );
        if (mounted) {
          showPrismBanner(context, '已复制 WGS-84 坐标', level: BannerLevel.success);
        }
      case 'start':
        _change([...next.sublist(index), ...next.sublist(0, index)]);
      case 'delete':
        next.removeAt(index);
        _change(next);
    }
  }

  Future<void> _generateRing() async {
    final radius = await showPrismNumberDialog(
      context,
      title: '生成环形跑道（米）',
      current: 60,
      min: 5,
      max: 5000,
    );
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

  Future<void> _confirmExit() async {
    if (_saving) {
      showPrismBanner(context, '正在保存，请稍候', level: BannerLevel.info);
      return;
    }
    if (!_changed) {
      Navigator.of(context).pop();
      return;
    }
    final discard = await showPrismConfirmDialog(
      context,
      title: '放弃未保存的修改？',
      message: '当前点位尚未保存。',
      cancelLabel: '继续编辑',
      confirmLabel: '放弃修改',
      destructive: true,
    );
    if (discard && mounted) {
      setState(() => _allowExit = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop();
      });
    }
  }

  Future<void> _save() async {
    if (widget.state.running) {
      showPrismBanner(context, '请先停止模拟再保存路线', level: BannerLevel.warning);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _terrainTimer?.cancel();
    setState(() => _saving = true);
    try {
      // 海拔查询不阻塞保存：最多等待 3 秒，超时后按当前已有海拔保存；
      // 失败/被拒绝状态已显示在底部面板。
      if (!_pts.any((p) => p.altitude == null) ||
          widget.state.elevationConsent) {
        await _loadTerrain().timeout(const Duration(seconds: 3));
      }
    } catch (_) {}
    if (!mounted) return;
    if (_pts.isEmpty || (_pts.length > 1 && _length < 30)) {
      setState(() => _saving = false);
      showPrismBanner(
        context,
        '请保存一个定点，或至少 30 米的移动路线',
        level: BannerLevel.warning,
      );
      return;
    }
    final defaultName =
        widget.initialName ??
        (_pts.length == 1 ? '定点位置' : '路线 ${_length.toStringAsFixed(0)}m');
    final name = await showPrismTextDialog(
      context,
      title: '保存路线',
      initial: defaultName,
      hint: '输入路线名称',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (name == null) return;
    setState(() => _allowExit = true);
    Navigator.of(context).pop((name: name, points: List<Coord>.of(_pts)));
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final glass = LiquidGlassScope.of(context);
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final panelChild = Padding(
      padding: EdgeInsets.fromLTRB(14, 12, 14, math.max(12, bottomPad)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _pts.isEmpty
                      ? '轻点地图添加点位 · 拖动标记调整'
                      : _pts.length == 1
                      ? '定点模式 · 1 个点'
                      : '${_pts.length} 个点 · 约 ${_length.toStringAsFixed(0)} 米',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.subheadline
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurface),
                ),
              ),
              const SizedBox(width: 10),
              if (_terrainBusy) ...[
                ActivityIndicator(size: 12, color: cs.primary),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  _terrainBusy ? '获取海拔…' : _terrainStatus,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 8,
              children: [
                TonalButton(
                  glyph: AppGlyphs.add,
                  label: '加中心点',
                  onPressed: () => _change([..._pts, _center]),
                ),
                TonalButton(
                  glyph: AppGlyphs.compass,
                  label: '坐标选点',
                  onPressed: () => _coordinate(_center),
                ),
                TonalButton(
                  glyph: AppGlyphs.routePath,
                  label: '生成环形',
                  onPressed: _generateRing,
                ),
                TonalButton(
                  glyph: AppGlyphs.undo,
                  label: '撤销',
                  onPressed: _undo.isEmpty
                      ? null
                      : () {
                          _redo.add(List.of(_pts));
                          setState(() => _pts = _undo.removeLast());
                        },
                ),
                TonalButton(
                  glyph: AppGlyphs.redo,
                  label: '重做',
                  onPressed: _redo.isEmpty
                      ? null
                      : () {
                          _undo.add(List.of(_pts));
                          if (_undo.length > 40) _undo.removeAt(0);
                          setState(() => _pts = _redo.removeLast());
                        },
                ),
                TonalButton(
                  glyph: AppGlyphs.trash,
                  label: '清空',
                  onPressed: _pts.isEmpty ? null : () => _change(const []),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return PopScope(
      canPop: _allowExit || !_changed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExit();
      },
      child: PrismScaffold(
        bar: buildPrismBar(
          title: widget.initialName == null ? '地图选点' : '编辑路线',
          rootPage: false,
          leading: AppBarActionButton(
            data: IconButtonData(
              glyph: Glyphs.chevronBack,
              tooltip: '返回',
              onPressed: _confirmExit,
            ),
          ),
          actions: [
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? '保存中…' : '保存'),
            ),
          ],
        ),
        body: Builder(
          builder: (innerContext) {
            final barTop = innerContext.appBarInset;
            final searchField = SearchField(
              controller: _search,
              fill: glass ? null : SurfaceLevel.floatingOf(cs).colorOf(cs),
              hintText: '搜索地点（如操场、公园）',
              onSubmitted: _searchPlace,
            );
            final searchPill = glass
                ? LiquidGlass(
                    style: LiquidGlassStyle.regular(cs),
                    child: searchField,
                  )
                : searchField;
            return LiquidGlassGroup(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AmapView(
                    settings: widget.state.maps,
                    controller: _map,
                    points: _pts,
                    editable: true,
                    closed: widget.state.engine.closedRoute,
                    rounded: false,
                    controlsTopInset: barTop + 64,
                    center: _pts.isEmpty ? _center : null,
                    onTap: (p) => _change([..._pts, p]),
                    onCamera: (c) => _center = c,
                    onMove: (i, p) {
                      if (i < 0 || i >= _pts.length) return;
                      final next = List<Coord>.of(_pts);
                      next[i] = p;
                      _change(next);
                    },
                    onPoint: _pointActions,
                    onPoi: (name, p) {
                      _change([..._pts, p]);
                      showPrismBanner(context, '已添加「$name」');
                    },
                  ),
                  Positioned(
                    top: barTop + 8,
                    left: 14,
                    right: 14,
                    child: Row(
                      children: [
                        Expanded(child: searchPill),
                        const SizedBox(width: 8),
                        TonalButtonTheme(
                          glass: glass,
                          size: TonalButtonSize.bar,
                          child: ElasticPress(
                            enabled: !_searching,
                            child: FilledButton(
                              onPressed: _searching ? null : _searchPlace,
                              child: Text(_searching ? '搜索中' : '搜索'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // 软键盘弹出时隐藏底部面板，避免横屏/短屏下与顶部搜索栏重叠。
                  if (MediaQuery.viewInsetsOf(context).bottom <= 0)
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 12,
                      child: glass
                          ? LiquidGlass(
                              style: LiquidGlassStyle.regular(cs),
                              borderRadius: AppRadius.xl,
                              child: panelChild,
                            )
                          : Surface(
                              color: SurfaceLevel.floatingOf(cs).colorOf(cs),
                              shape: AppShape.xl,
                              child: panelChild,
                            ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
