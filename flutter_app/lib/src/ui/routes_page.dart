import 'package:flutter/material.dart';

import '../core/geo.dart';
import '../core/models.dart';
import '../core/gpx.dart';
import '../platform/native_bridge.dart';
import 'coordinate_dialog.dart';
import '../state/app_state.dart';
import 'amap_editor_page.dart';
import 'ios_dialog.dart';
import 'theme.dart';

class RoutesPage extends StatefulWidget {
  final AppState state;
  const RoutesPage({super.key, required this.state});

  @override
  State<RoutesPage> createState() => _RoutesPageState();
}

class _RoutesPageState extends State<RoutesPage> {
  AppState get state => widget.state;
  final _search = TextEditingController();
  bool _favoritesOnly = false;
  int _filter = 0; // 0 all, 1 fixed, 2 route

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final routes = state.filterRoutes(
      _search.text,
      favoritesOnly: _favoritesOnly,
      fixedOnly: _filter == 1 ? true : (_filter == 2 ? false : null),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 124),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      children: [
        const IosPageHeader(
          title: '路线',
          subtitle: '在地图上选点，保存为可重复使用的路线；单个点保存为定点位置。',
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: row2(
            PillButton(
              label: '地图新建',
              icon: Icons.map_outlined,
              primary: true,
              onTap: () => _newMap(context),
            ),
            PillButton(
              label: '坐标新建',
              icon: Icons.pin_drop_outlined,
              onTap: () => _newByCoord(context),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: row2(
            PillButton(
              label: '导入 GPX',
              icon: Icons.file_open_outlined,
              onTap: () => _importGpx(context),
            ),
            PillButton(
              label: '默认环形',
              icon: Icons.donut_large_outlined,
              onTap: () => _useDefaultRing(context),
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (state.routes.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: '搜索路线名称或备注',
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: Palette.secondaryLabel,
                  size: 20,
                ),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: Palette.secondaryLabel,
                        ),
                        onPressed: () {
                          _search.clear();
                          setState(() {});
                        },
                      ),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: IosSegmentedControl<int>(
                    values: const [0, 1, 2],
                    labels: const ['全部', '定点', '路线'],
                    selected: _filter,
                    onChanged: (v) => setState(() => _filter = v),
                  ),
                ),
                const SizedBox(width: 8),
                _FavoriteFilterButton(
                  active: _favoritesOnly,
                  onTap: () =>
                      setState(() => _favoritesOnly = !_favoritesOnly),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        if (state.routes.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 60),
            child: Column(
              children: [
                Icon(
                  Icons.alt_route_rounded,
                  size: 42,
                  color: Palette.gray3,
                ),
                const SizedBox(height: 10),
                const Text('还没有路线', style: IosText.headline),
                const SizedBox(height: 4),
                const Text(
                  '点「地图新建」或「坐标新建」创建第一条路线',
                  style: IosText.footnote,
                ),
              ],
            ),
          )
        else if (routes.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 50),
            child: Center(
              child: Text('没有符合筛选条件的路线', style: IosText.footnote),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                for (final r in routes) _routeCard(context, r),
              ],
            ),
          ),
      ],
    );
  }

  Widget _routeCard(BuildContext context, SavedRoute r) {
    final active = state.selectedId == r.id;
    final len = RouteGeometryHelper.length(
      r.points,
      closed: state.engine.closedRoute,
    );
    final subtitle = r.isFixedPoint
        ? '定点 · ${Geo.mapToSystem(r.points.first)}'
        : '${r.points.length} 个点 · ${len.toStringAsFixed(0)} 米';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        color: active ? const Color(0xFFE8F2FF) : null,
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: active
                    ? Palette.primary
                    : Palette.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                r.isFixedPoint
                    ? Icons.place_rounded
                    : Icons.route_rounded,
                color: active ? Colors.white : Palette.primary,
                size: 21,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          r.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: IosText.headline.copyWith(fontSize: 16),
                        ),
                      ),
                      if (r.favorite)
                        const Padding(
                          padding: EdgeInsets.only(left: 4),
                          child: Icon(
                            Icons.star_rounded,
                            color: Palette.orange,
                            size: 16,
                          ),
                        ),
                    ],
                  ),
                  Text(
                    active ? '$subtitle · 当前' : subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosText.caption,
                  ),
                  if (r.note.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        r.note,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosText.caption.copyWith(
                          color: Palette.secondaryLabel,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (!active)
              TextButton(
                onPressed: state.busy
                    ? null
                    : () {
                        try {
                          state.selectRoute(r);
                        } catch (e) {
                          _toast('$e');
                        }
                      },
                child: const Text('选择'),
              ),
            IconButton(
              tooltip: '更多',
              icon: const Icon(
                Icons.more_horiz_rounded,
                color: Palette.secondaryLabel,
              ),
              onPressed: () => _menu(context, r),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _menu(BuildContext context, SavedRoute r) async {
    final action = await showIosSheet<String>(
      context,
      title: r.name,
      items: const [
        IosSheetOption('编辑', value: 'edit'),
        IosSheetOption('重命名', value: 'rename'),
        IosSheetOption('编辑备注', value: 'note'),
        IosSheetOption('收藏 / 取消收藏', value: 'favorite'),
        IosSheetOption('复制路线', value: 'duplicate'),
        IosSheetOption('翻转路线顺序', value: 'reverse'),
        IosSheetOption('查看 GPX', value: 'gpx'),
        IosSheetOption('导出 GPX 文件', value: 'export'),
        IosSheetOption('删除路线', value: 'delete', destructive: true),
      ],
    );
    if (action == null || !context.mounted) return;
    if (state.busy && !['gpx', 'export', 'favorite'].contains(action)) {
      _toast('请先停止模拟再编辑路线');
      return;
    }
    switch (action) {
      case 'export':
        await NativeBridge.call('saveDocument', {
          'name': '${r.name}.gpx',
          'mime': 'application/gpx+xml',
          'content': GpxFiles.export(r.name, r.points),
        });
        break;
      case 'favorite':
        final now = state.toggleFavoriteRoute(r.id);
        _toast(now ? '已收藏「${r.name}」' : '已取消收藏');
        break;
      case 'duplicate':
        try {
          final copy = state.duplicateRoute(r.id);
          if (copy != null) _toast('已复制为「${copy.name}」');
        } catch (e) {
          _toast('$e');
        }
        break;
      case 'reverse':
        try {
          final rev = state.reverseRoute(r.id);
          if (rev != null) _toast(r.isFixedPoint ? '定点无需翻转' : '已翻转路线顺序');
        } catch (e) {
          _toast('$e');
        }
        break;
      case 'note':
        final c = TextEditingController(text: r.note);
        final note = await showIosDialog<String>(
          context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setS) => IosDialog(
              title: '编辑备注',
              content: TextField(
                controller: c,
                maxLines: 3,
                maxLength: 120,
                decoration: const InputDecoration(hintText: '为这条路线添加备注'),
              ),
              actions: IosDialogButtons(
                confirmLabel: '保存',
                onCancel: () => Navigator.pop(ctx),
                onConfirm: () => Navigator.pop(ctx, c.text.trim()),
              ),
            ),
          ),
        );
        WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
        if (note != null) {
          try {
            state.saveRoute(r.name, r.points, id: r.id, note: note);
          } catch (e) {
            _toast('$e');
          }
        }
        break;
      case 'edit':
        try {
          final pts = await Navigator.push<List<Coord>>(
            context,
            IosPageRoute(
              builder: (_) => AmapEditorPage(
                state: state,
                initial: r.points,
                initialName: r.name,
              ),
            ),
          );
          if (pts != null) {
            try {
              final saved = state.saveRoute(
                r.name,
                pts,
                id: r.id,
                favorite: r.favorite,
                note: r.note,
              );
              state.selectRoute(saved);
            } catch (e) {
              _toast('$e');
            }
          }
        } catch (e) {
          _toast('$e');
        }
        break;
      case 'rename':
        final c = TextEditingController(text: r.name);
        final name = await showIosDialog<String>(
          context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setS) => IosDialog(
              title: '重命名路线',
              content: TextField(
                controller: c,
                autofocus: true,
                decoration: const InputDecoration(hintText: '路线名称'),
                onChanged: (_) => setS(() {}),
              ),
              actions: IosDialogButtons(
                confirmLabel: '保存',
                onCancel: () => Navigator.pop(ctx),
                onConfirm: c.text.trim().isEmpty
                    ? () {}
                    : () => Navigator.pop(ctx, c.text.trim()),
              ),
            ),
          ),
        );
        WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
        if (name != null && name.trim().isNotEmpty) {
          try {
            state.saveRoute(name, r.points, id: r.id);
          } catch (e) {
            _toast('$e');
          }
        }
        break;
      case 'delete':
        final ok = await showIosConfirm(
          context,
          title: '删除这条路线？',
          message: r.name,
          confirmLabel: '删除',
          destructive: true,
        );
        if (ok) {
          try {
            state.deleteRoute(r.id);
          } catch (e) {
            _toast('$e');
          }
        }
        break;
      case 'gpx':
        final gpx = _gpx(r);
        if (context.mounted) {
          await showIosDialog<void>(
            context,
            builder: (ctx) => IosDialog(
              title: r.name,
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: SingleChildScrollView(
                  child: SelectableText(
                    gpx,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
              actions: IosDialogAction(
                label: '关闭',
                bold: true,
                onTap: () => Navigator.pop(ctx),
              ),
            ),
          );
        }
        break;
    }
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _newMap(BuildContext context) async {
    if (state.running) {
      _toast('请先停止模拟再新建路线');
      return;
    }
    try {
      final pts = await Navigator.push<List<Coord>>(
        context,
        IosPageRoute(
          builder: (_) => AmapEditorPage(state: state, initial: const []),
        ),
      );
      if (pts != null && pts.isNotEmpty) {
        final r = state.saveRoute('路线 ${state.routes.length + 1}', pts);
        state.selectRoute(r);
      }
    } catch (e) {
      _toast('$e');
    }
  }

  Future<void> _newByCoord(BuildContext context) async {
    if (state.running) {
      _toast('请先停止模拟再新建路线');
      return;
    }
    final point = await showCoordinateDialog(
      context,
      Geo.wgsToGcj(const Coord(31.230416, 121.473701)),
      title: '坐标新建',
      confirm: '保存定点',
    );
    if (point != null) {
      try {
        final r = state.saveRoute('定点位置', [point]);
        state.selectRoute(r);
      } catch (e) {
        _toast('$e');
      }
    }
    return;
  }

  Future<void> _importGpx(BuildContext context) async {
    if (state.running) {
      _toast('请先停止模拟再导入路线');
      return;
    }
    try {
      final text = await NativeBridge.call('openGpxDocument');
      if (text is! String || !context.mounted) return;
      final parsed = GpxFiles.parse(text);
      final r = state.saveRoute(parsed.name, parsed.points);
      state.selectRoute(r);
    } catch (e) {
      if (context.mounted) _toast('导入失败：$e');
    }
    return;
  }

  Future<void> _useDefaultRing(BuildContext context) async {
    if (state.running) {
      _toast('请先停止模拟再创建路线');
      return;
    }
    try {
      final e = state.engine;
      e.buildDefaultRouteAround(const Coord(31.230416, 121.473701), 40);
      final r = state.saveRoute('默认环形路线', e.snapshotRoute());
      state.selectRoute(r);
    } catch (e) {
      _toast('$e');
    }
  }

  String _gpx(SavedRoute r) {
    return GpxFiles.export(r.name, r.points);
  }
}

class _FavoriteFilterButton extends StatelessWidget {
  final bool active;
  final VoidCallback onTap;
  const _FavoriteFilterButton({required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) => LiquidPressable(
    onTap: onTap,
    radius: 12,
    pressedScale: 0.92,
    splashes: false,
    child: AnimatedContainer(
      duration: IosDurations.quick,
      curve: IosMotion.snappy,
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: active ? Palette.orange : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: active ? Palette.orange : Palette.separator,
          width: 0.7,
        ),
      ),
      child: Icon(
        active ? Icons.star_rounded : Icons.star_border_rounded,
        size: 21,
        color: active ? Colors.white : Palette.secondaryLabel,
      ),
    ),
  );
}

class RouteGeometryHelper {
  static double length(List<Coord> points, {bool closed = true}) {
    if (points.length < 2) return 0;
    var s = 0.0;
    for (var i = 0; i < points.length - (closed ? 0 : 1); i++) {
      s += Geo.distance(points[i], points[(i + 1) % points.length]);
    }
    return s;
  }
}
