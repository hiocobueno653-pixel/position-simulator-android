import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/geo.dart';
import '../core/gpx.dart';
import '../core/models.dart';
import '../core/route_geometry.dart';
import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import 'amap_editor_page.dart';
import 'coordinate_dialog.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 路线库页面：原生 `SearchField` + `SegmentedControl` + `ContextMenuRegion` + `EmptyIllustration`。
class RoutesPage extends StatefulWidget {
  final AppState state;
  const RoutesPage({super.key, required this.state});

  @override
  State<RoutesPage> createState() => _RoutesPageState();
}

class _RoutesPageState extends State<RoutesPage> {
  AppState get state => widget.state;
  final _search = TextEditingController();
  int _filter = 0; // 0: 全部, 1: 收藏, 2: 路线, 3: 定点

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<PrismMenuEntry> _menuEntriesFor(BuildContext context, SavedRoute r) => [
    PrismMenuEntry(
      label: '地图编辑',
      glyph: AppGlyphs.map,
      onPressed: () => _editMap(context, r),
    ),
    PrismMenuEntry(
      label: '重命名',
      glyph: AppGlyphs.edit,
      onPressed: () => _renameRoute(context, r),
    ),
    PrismMenuEntry(
      label: '编辑备注',
      glyph: AppGlyphs.compass,
      onPressed: () => _editNote(context, r),
    ),
    PrismMenuEntry(
      label: r.favorite ? '取消收藏' : '设为收藏',
      glyph: AppGlyphs.star,
      onPressed: () => state.toggleFavoriteRoute(r.id),
    ),
    PrismMenuEntry(
      label: '复制路线',
      glyph: AppGlyphs.copy,
      sectionStart: true,
      onPressed: () => _duplicateRoute(context, r),
    ),
    if (!r.isFixedPoint)
      PrismMenuEntry(
        label: '翻转路线顺序',
        glyph: AppGlyphs.swap,
        onPressed: () => _reverseRoute(context, r),
      ),
    PrismMenuEntry(
      label: '导出 GPX',
      glyph: AppGlyphs.exportDoc,
      onPressed: () => _exportGpx(context, r),
    ),
    PrismMenuEntry(
      label: '删除路线',
      glyph: AppGlyphs.trash,
      danger: true,
      sectionStart: true,
      onPressed: () => _deleteRoute(context, r),
    ),
  ];

  List<PopupMenuItem> _menuItemsFor(BuildContext context, SavedRoute r) => [
    for (final e in _menuEntriesFor(context, r))
      PopupMenuItem(
        label: e.label,
        glyph: e.glyph,
        danger: e.danger,
        section: e.sectionStart ? const PopupMenuSection() : null,
        onPressed: e.onPressed,
      ),
  ];

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      bar: buildPrismBar(
        title: '路线',
        actions: [
          AppBarActionButton(
            data: IconButtonData(
              glyph: AppGlyphs.add,
              tooltip: '新建路线',
              onPressed: () => _newMap(context),
              menuItems: () => [
                PopupMenuItem(
                  label: '地图新建路线',
                  glyph: AppGlyphs.map,
                  onPressed: () => _newMap(context),
                ),
                PopupMenuItem(
                  label: '坐标新建定点',
                  glyph: AppGlyphs.compass,
                  onPressed: () => _newByCoord(context),
                ),
                PopupMenuItem(
                  label: '导入 GPX 文件',
                  glyph: AppGlyphs.importDoc,
                  section: const PopupMenuSection(),
                  onPressed: () => _importGpx(context),
                ),
              ],
            ),
          ),
        ],
      ),
      body: AppStateListener(
        state: state,
        builder: (context) {
          final cs = context.colorScheme;
          final routes = state.filterRoutes(
            _search.text,
            favoritesOnly: _filter == 1,
            fixedOnly: _filter == 3 ? true : (_filter == 2 ? false : null),
          );
          final isFiltering = _search.text.trim().isNotEmpty || _filter != 0;
          return PrismScrollBody(
            children: [
              SearchField(
                controller: _search,
                fill: SurfaceLevel.card.colorOf(cs),
                hintText: '搜索路线名称或备注',
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: segmentedControlOverhangY / 2,
                ),
                child: SegmentedControl<int>(
                  segments: const [(0, '全部'), (1, '收藏'), (2, '路线'), (3, '定点')],
                  value: _filter,
                  onChanged: (v) {
                    triggerPrismHaptic(state);
                    setState(() => _filter = v);
                  },
                ),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: 8,
                  children: [
                    TonalButton(
                      glyph: AppGlyphs.map,
                      label: '地图新建',
                      onPressed: () => _newMap(context),
                    ),
                    TonalButton(
                      glyph: AppGlyphs.compass,
                      label: '坐标新建',
                      onPressed: () => _newByCoord(context),
                    ),
                    TonalButton(
                      glyph: AppGlyphs.importDoc,
                      label: '导入 GPX',
                      onPressed: () => _importGpx(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (routes.isEmpty)
                PrismEmptyCard(
                  illustration: isFiltering
                      ? Illustration.search
                      : AppIllustration.route,
                  title: isFiltering ? '没有匹配的路线' : '暂无已保存路线',
                  description: isFiltering
                      ? '试试清空搜索关键词或切换其他筛选分类。'
                      : '在地图上点选路径可保存为循环路线，单个点位自动保存为定点位置。',
                  action: isFiltering
                      ? TonalButton(
                          label: '重置筛选',
                          onPressed: () {
                            _search.clear();
                            setState(() => _filter = 0);
                          },
                        )
                      : TonalButton(
                          glyph: AppGlyphs.map,
                          label: '地图新建',
                          onPressed: () => _newMap(context),
                        ),
                )
              else
                generateSection(
                  title: '已保存（${routes.length}）',
                  atTop: true,
                  last: true,
                  footer: '点按切换 · 长按更多操作',
                  items: [for (final r in routes) _routeRow(context, r)],
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _routeRow(BuildContext context, SavedRoute r) {
    final cs = context.colorScheme;
    final selected = r.id == state.selectedId;
    final len = r.isFixedPoint
        ? 0.0
        : RouteGeometry.build(
            r.points,
            closed: state.engine.closedRoute,
          ).length;
    final meta = r.isFixedPoint
        ? '定点 · ${r.points.first}'
        : '${r.points.length} 点 · ${len.toStringAsFixed(0)} 米';
    return ContextMenuRegion(
      menuBuilder: (ctx) => _menuItemsFor(ctx, r),
      child: DecorationListItem(
        isSelected: selected,
        onPressed: () {
          if (state.busy) {
            showPrismBanner(context, '请先停止模拟再切换路线', level: BannerLevel.warning);
            return;
          }
          triggerPrismHaptic(state);
          state.selectRoute(r);
          showPrismBanner(
            context,
            '已选择「${r.name}」',
            level: BannerLevel.success,
          );
        },
        leading: GlyphBadge(
          glyph: r.isFixedPoint ? AppGlyphs.homePin : AppGlyphs.routePath,
          tone: selected ? GlyphTone.connection : GlyphTone.data,
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            if (selected) ...[
              const SizedBox(width: 6),
              const SelectionBadge(size: 18, tonal: true),
            ],
          ],
        ),
        subtitle: Text(
          r.note.isEmpty ? meta : '${r.note} · $meta',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: r.favorite ? '取消收藏' : '收藏',
              onPressed: () {
                triggerPrismHaptic(state);
                state.toggleFavoriteRoute(r.id);
              },
              icon: GlyphIcon(
                AppGlyphs.star,
                size: 19,
                fill: r.favorite ? 1 : 0,
                color: r.favorite ? cs.warningFill : cs.onSurfaceVariant,
              ),
            ),
            PrismMenuAnchor(
              alignEnd: true,
              targetBuilder: (context, open) => IconButton(
                tooltip: '更多',
                onPressed: open,
                icon: GlyphIcon(
                  Glyphs.more,
                  size: 19,
                  color: cs.onSurfaceVariant,
                ),
              ),
              menuBuilder: (ctx) => _menuEntriesFor(ctx, r),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _newMap(BuildContext context) async {
    if (state.busy) {
      showPrismBanner(context, '请先停止模拟再新建路线', level: BannerLevel.warning);
      return;
    }
    final res = await pushPrismPage<({String name, List<Coord> points})>(
      context,
      AmapEditorPage(state: state),
    );
    if (res == null || !context.mounted) return;
    try {
      final saved = state.saveRoute(res.name, res.points);
      state.selectRoute(saved);
      showPrismBanner(
        context,
        '已保存并选中「${saved.name}」',
        level: BannerLevel.success,
      );
    } catch (e) {
      showPrismBanner(context, '$e', level: BannerLevel.error);
    }
  }

  Future<void> _editMap(BuildContext context, SavedRoute r) async {
    if (state.busy) {
      showPrismBanner(context, '请先停止模拟再编辑路线', level: BannerLevel.warning);
      return;
    }
    final res = await pushPrismPage<({String name, List<Coord> points})>(
      context,
      AmapEditorPage(state: state, initial: r.points, initialName: r.name),
    );
    if (res == null || !context.mounted) return;
    try {
      final saved = state.saveRoute(
        res.name,
        res.points,
        id: r.id,
        favorite: r.favorite,
        note: r.note,
      );
      if (state.selectedId == saved.id) state.selectRoute(saved);
      showPrismBanner(
        context,
        '已更新「${saved.name}」',
        level: BannerLevel.success,
      );
    } catch (e) {
      showPrismBanner(context, '$e', level: BannerLevel.error);
    }
  }

  Future<void> _newByCoord(BuildContext context) async {
    if (state.busy) {
      showPrismBanner(context, '请先停止模拟再新建定点', level: BannerLevel.warning);
      return;
    }
    final initial =
        state.realMapCoordinate ??
        Geo.wgsToGcj(const Coord(31.230416, 121.473701));
    final coord = await showCoordinateDialog(context, initial);
    if (coord == null || !context.mounted) return;
    final name = await showPrismTextDialog(
      context,
      title: '保存定点位置',
      initial: '定点位置',
      hint: '输入定点名称',
    );
    if (name == null || !context.mounted) return;
    try {
      final saved = state.saveRoute(name, [coord]);
      state.selectRoute(saved);
      showPrismBanner(
        context,
        '已保存定点「${saved.name}」',
        level: BannerLevel.success,
      );
    } catch (e) {
      showPrismBanner(context, '$e', level: BannerLevel.error);
    }
  }

  Future<void> _renameRoute(BuildContext context, SavedRoute r) async {
    if (state.busy) {
      showPrismBanner(context, '请先停止模拟再编辑路线', level: BannerLevel.warning);
      return;
    }
    final next = await showPrismTextDialog(
      context,
      title: '重命名路线',
      initial: r.name,
      hint: '路线名称',
    );
    if (next == null || !context.mounted) return;
    state.saveRoute(
      next,
      r.points,
      id: r.id,
      favorite: r.favorite,
      note: r.note,
    );
    showPrismBanner(context, '已重命名为「$next」', level: BannerLevel.success);
  }

  Future<void> _editNote(BuildContext context, SavedRoute r) async {
    if (state.busy) {
      showPrismBanner(context, '请先停止模拟再编辑备注', level: BannerLevel.warning);
      return;
    }
    final next = await showPrismTextDialog(
      context,
      title: '编辑路线备注',
      initial: r.note,
      hint: '例如：东操场 400m 标准跑道',
      allowEmpty: true,
    );
    if (next == null || !context.mounted) return;
    state.saveRoute(
      r.name,
      r.points,
      id: r.id,
      favorite: r.favorite,
      note: next,
    );
    showPrismBanner(context, '备注已更新', level: BannerLevel.success);
  }

  void _duplicateRoute(BuildContext context, SavedRoute r) {
    try {
      final copy = state.duplicateRoute(r.id);
      if (copy != null) {
        showPrismBanner(
          context,
          '已复制「${copy.name}」',
          level: BannerLevel.success,
        );
      }
    } catch (e) {
      showPrismBanner(context, '$e', level: BannerLevel.warning);
    }
  }

  void _reverseRoute(BuildContext context, SavedRoute r) {
    try {
      state.reverseRoute(r.id);
      showPrismBanner(context, '已翻转「${r.name}」顺序', level: BannerLevel.success);
    } catch (e) {
      showPrismBanner(context, '$e', level: BannerLevel.warning);
    }
  }

  Future<void> _deleteRoute(BuildContext context, SavedRoute r) async {
    if (state.busy) {
      showPrismBanner(context, '请先停止模拟再删除路线', level: BannerLevel.warning);
      return;
    }
    final ok = await showPrismConfirmDialog(
      context,
      title: '删除路线',
      message: '确定要删除「${r.name}」吗？此操作无法撤销。',
      confirmLabel: '删除',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    state.deleteRoute(r.id);
    showPrismBanner(context, '已删除「${r.name}」');
  }

  Future<void> _importGpx(BuildContext context) async {
    if (state.busy) {
      showPrismBanner(context, '请先停止模拟再导入 GPX', level: BannerLevel.warning);
      return;
    }
    try {
      final xml = await NativeBridge.call('openGpxDocument');
      if (xml is! String || xml.trim().isEmpty || !context.mounted) return;
      final parsed = GpxFiles.parse(xml);
      final saved = state.saveRoute(parsed.name, parsed.points);
      state.selectRoute(saved);
      showPrismBanner(
        context,
        '已导入「${saved.name}」（${saved.points.length} 点）',
        level: BannerLevel.success,
      );
    } catch (e) {
      if (context.mounted) {
        showPrismBanner(context, '导入失败：$e', level: BannerLevel.error);
      }
    }
  }

  Future<void> _exportGpx(BuildContext context, SavedRoute r) async {
    try {
      final xml = GpxFiles.export(r.name, r.points);
      final ok = await NativeBridge.call('saveDocument', {
        'name': '${r.name}.gpx',
        'mime': 'application/gpx+xml',
        'content': xml,
      });
      if (ok == true && context.mounted) {
        showPrismBanner(
          context,
          '已导出「${r.name}.gpx」',
          level: BannerLevel.success,
        );
      }
    } catch (e) {
      if (context.mounted) {
        showPrismBanner(context, '导出失败：$e', level: BannerLevel.error);
      }
    }
  }
}
