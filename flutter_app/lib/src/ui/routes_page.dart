import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../core/geo.dart';
import '../core/gpx.dart';
import '../core/models.dart';
import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import 'amap_editor_page.dart';
import 'coordinate_dialog.dart';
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
    return CupertinoPageScaffold(
      backgroundColor: Palette.bg,
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: const Text('路线'),
            border: null,
            backgroundColor: Palette.bg.withValues(alpha: 0.92),
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(40, 36),
              onPressed: () => _newMap(context),
              child: const Icon(
                CupertinoIcons.add,
                color: Palette.primary,
                size: 24,
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(0, 0, 0, 140),
            sliver: SliverList.list(
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(24, 0, 24, 3),
                  child: Text(
                    '在地图上选点，保存为可重复使用的路线；单个点保存为定点位置。',
                    style: IosText.footnote,
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: row2(
                    CupertinoButton.tinted(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      borderRadius: BorderRadius.circular(13),
                      onPressed: () => _newMap(context),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(CupertinoIcons.map, size: 18),
                          SizedBox(width: 5),
                          Text('地图新建', style: TextStyle(fontSize: 15)),
                        ],
                      ),
                    ),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(13),
                      onPressed: () => _newByCoord(context),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(CupertinoIcons.pin, size: 18),
                          SizedBox(width: 5),
                          Text('坐标新建', style: TextStyle(fontSize: 15)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: row2(
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(13),
                      onPressed: () => _importGpx(context),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(CupertinoIcons.doc, size: 18),
                          SizedBox(width: 5),
                          Text('导入 GPX', style: TextStyle(fontSize: 15)),
                        ],
                      ),
                    ),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(13),
                      onPressed: () => _useDefaultRing(context),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(CupertinoIcons.arrow_2_circlepath, size: 18),
                          SizedBox(width: 5),
                          Text('默认环形', style: TextStyle(fontSize: 15)),
                        ],
                      ),
                    ),
                  ),
                ),
                if (state.routes.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: CupertinoSearchTextField(
                      controller: _search,
                      placeholder: '搜索路线名称或备注',
                      onChanged: (_) => setState(() {}),
                      onSuffixTap: () {
                        _search.clear();
                        setState(() {});
                      },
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
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(40, 40),
                          borderRadius: BorderRadius.circular(11),
                          color: _favoritesOnly
                              ? Palette.orange
                              : Colors.white,
                          onPressed: () => setState(
                            () => _favoritesOnly = !_favoritesOnly,
                          ),
                          child: Icon(
                            _favoritesOnly
                                ? CupertinoIcons.star_fill
                                : CupertinoIcons.star,
                            size: 20,
                            color: _favoritesOnly
                                ? Colors.white
                                : Palette.secondaryLabel,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                if (state.routes.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 60),
                    child: Column(
                      children: [
                        Icon(
                          CupertinoIcons.map,
                          size: 42,
                          color: Palette.gray3,
                        ),
                        SizedBox(height: 10),
                        Text('还没有路线', style: IosText.headline),
                        SizedBox(height: 4),
                        Text(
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
                      child: Text(
                        '没有符合筛选条件的路线',
                        style: IosText.footnote,
                      ),
                    ),
                  )
                else
                  IosGroupedSection(
                    children: [for (final r in routes) _routeTile(context, r)],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _routeTile(BuildContext context, SavedRoute r) {
    final active = state.selectedId == r.id;
    final len = RouteGeometryHelper.length(
      r.points,
      closed: state.engine.closedRoute,
    );
    final subtitle = r.isFixedPoint
        ? '定点 · ${Geo.mapToSystem(r.points.first)}'
        : '${r.points.length} 个点 · ${len.toStringAsFixed(0)} 米';
    final note = r.note.isEmpty ? null : r.note;
    return CupertinoListTile(
      leading: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: active ? Palette.primary : Palette.primary.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          r.isFixedPoint ? CupertinoIcons.pin : CupertinoIcons.map,
          color: active ? Colors.white : Palette.primary,
          size: 19,
        ),
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              r.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: IosText.headline.copyWith(fontSize: 15.5),
            ),
          ),
          if (r.favorite)
            const Padding(
              padding: EdgeInsets.only(left: 4),
              child: Icon(
                CupertinoIcons.star_fill,
                color: Palette.orange,
                size: 14,
              ),
            ),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            active ? '$subtitle · 当前' : subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: IosText.caption,
          ),
          if (note != null)
            Text(
              note,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: IosText.caption.copyWith(color: Palette.secondaryLabel),
            ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!active)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 32),
              onPressed: state.busy
                  ? null
                  : () {
                      try {
                        state.selectRoute(r);
                      } catch (e) {
                        _toast('$e');
                      }
                    },
              child: const Text('选择', style: TextStyle(fontSize: 14)),
            ),
          Tooltip(
            message: '更多',
            child: CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(34, 34),
              onPressed: () => _menu(context, r),
              child: const Icon(
                CupertinoIcons.ellipsis,
                color: Palette.secondaryLabel,
                size: 20,
              ),
            ),
          ),
        ],
      ),
      onTap: active
          ? null
          : () {
              try {
                state.selectRoute(r);
              } catch (e) {
                _toast('$e');
              }
            },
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
        final note = await _textPrompt(
          context,
          title: '编辑备注',
          controller: c,
          maxLines: 3,
          confirmLabel: '保存',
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
        final name = await _textPrompt(
          context,
          title: '重命名路线',
          controller: c,
          hint: '路线名称',
          confirmLabel: '保存',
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
        final gpx = GpxFiles.export(r.name, r.points);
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

  Future<String?> _textPrompt(
    BuildContext context, {
    required String title,
    required TextEditingController controller,
    String? hint,
    int maxLines = 1,
    String confirmLabel = '保存',
  }) {
    return showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CupertinoTextField(
              controller: controller,
              autofocus: true,
              maxLines: maxLines,
              maxLength: maxLines > 1 ? 120 : null,
              placeholder: hint,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Palette.separator, width: 0.5),
              ),
            ),
          ],
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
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