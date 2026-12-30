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
import 'route_actions.dart';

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
  final _searchFocus = FocusNode();
  int _filter = 0; // 0: 全部, 1: 收藏, 2: 路线, 3: 定点
  bool _searching = false; // 搜索框默认收起，点顶栏搜索图标后展开

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    triggerPrismHaptic(state);
    setState(() {
      _searching = !_searching;
      if (!_searching) _search.clear();
    });
    if (_searching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.requestFocus();
      });
    } else {
      _searchFocus.unfocus();
    }
  }

  /// 菜单项统一使用页面行的 context：PopupAnchor 的菜单项在收起动画结束、
  /// 弹窗子树卸载后才执行回调，弹窗自己的 ctx 此时已失效，会导致操作无反应。
  List<PopupMenuItem> _menuItemsFor(BuildContext context, SavedRoute r) => [
    PopupMenuItem(
      label: '地图编辑',
      glyph: AppGlyphs.map,
      onPressed: () => editRouteOnMap(context, state, r),
    ),
    PopupMenuItem(
      label: '重命名',
      glyph: AppGlyphs.edit,
      onPressed: () => renameRoute(context, state, r),
    ),
    PopupMenuItem(
      label: '编辑备注',
      glyph: AppGlyphs.compass,
      onPressed: () => editRouteNote(context, state, r),
    ),
    PopupMenuItem(
      label: r.favorite ? '取消收藏' : '设为收藏',
      glyph: AppGlyphs.star,
      onPressed: () => toggleRouteFavorite(context, state, r),
    ),
    PopupMenuItem(
      label: '复制路线',
      glyph: AppGlyphs.copy,
      section: const PopupMenuSection(),
      onPressed: () => duplicateRoute(context, state, r),
    ),
    if (!r.isFixedPoint)
      PopupMenuItem(
        label: '翻转路线顺序',
        glyph: AppGlyphs.swap,
        onPressed: () => reverseRoute(context, state, r),
      ),
    PopupMenuItem(
      label: '导出 GPX',
      glyph: AppGlyphs.exportDoc,
      onPressed: () => exportRouteGpx(context, state, r),
    ),
    PopupMenuItem(
      label: '删除路线',
      glyph: AppGlyphs.trash,
      danger: true,
      section: const PopupMenuSection(),
      onPressed: () => deleteRoute(context, state, r),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    // 搜索态：顶栏整体切换为搜索输入框 + 关闭按钮（标题、新建等按钮暂时隐藏），
    // 关闭后恢复原顶栏并清空关键词；列表区域不再额外插入搜索行。
    // 两种顶栏使用同一个 FadeThroughBox（transitionKey），切换时播放 prism_ui
    // 原生 shared-axis 淡出淡入过渡动画。
    final bar = _searching
        ? buildPrismBar(
            title: '',
            transitionKey: const ValueKey('routes-search'),
            titleWidget: SearchField(
              controller: _search,
              focusNode: _searchFocus,
              autofocus: true,
              fill: SurfaceLevel.card.colorOf(context.colorScheme),
              hintText: '搜索路线名称或备注',
              onChanged: (_) => setState(() {}),
            ),
            actions: [
              AppBarActionButton(
                data: IconButtonData(
                  glyph: Glyphs.close,
                  tooltip: '关闭搜索',
                  onPressed: _toggleSearch,
                ),
              ),
            ],
          )
        : buildPrismBar(
            title: '路线',
            transitionKey: const ValueKey('routes-normal'),
            actions: [
              AppBarActionButton(
                data: IconButtonData(
                  glyph: Glyphs.search,
                  tooltip: '搜索路线',
                  onPressed: _toggleSearch,
                ),
              ),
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
          );
    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searching) _toggleSearch();
      },
      child: PrismScaffold(
        bar: bar,
        body: AppStateListener(
          state: state,
          builder: (context) {
            final routes = state.filterRoutes(
              _search.text,
              favoritesOnly: _filter == 1,
              fixedOnly: _filter == 3 ? true : (_filter == 2 ? false : null),
            );
            final isFiltering = _search.text.trim().isNotEmpty || _filter != 0;
            return PrismScrollBody(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: segmentedControlOverhangY / 2,
                  ),
                  child: SegmentedControl<int>(
                    segments: const [
                      (0, '全部'),
                      (1, '收藏'),
                      (2, '路线'),
                      (3, '定点'),
                    ],
                    value: _filter,
                    onChanged: (v) {
                      triggerPrismHaptic(state);
                      setState(() => _filter = v);
                    },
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
                    footer: '点按切换 · 长按或 ⋯ 更多操作',
                    items: [for (final r in routes) _routeRow(context, r)],
                  ),
              ],
            );
          },
        ),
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
    // 菜单项统一使用页面行的 context：PopupAnchor 的菜单项在收起动画结束、
    // 弹窗子树卸载后才执行回调，弹窗自己的 ctx 此时已失效，会导致操作无反应。
    return ContextMenuRegion(
      menuBuilder: (_) => _menuItemsFor(context, r),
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
            ElasticPress(
              child: IconButton(
                tooltip: r.favorite ? '取消收藏' : '收藏',
                onPressed: () {
                  triggerPrismHaptic(state);
                  toggleRouteFavorite(context, state, r);
                },
                icon: GlyphIcon(
                  AppGlyphs.star,
                  size: 19,
                  fill: r.favorite ? 1 : 0,
                  color: r.favorite ? cs.warningFill : cs.onSurfaceVariant,
                ),
              ),
            ),
            ElasticPress(
              child: PopupAnchor(
                bare: true,
                placement: PopupPlacement.overAnchorEnd,
                targetBuilder: (open) => IconButton(
                  tooltip: '更多',
                  onPressed: open,
                  icon: GlyphIcon(
                    Glyphs.more,
                    size: 19,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                popupBuilder: (_) =>
                    PopupMenu(items: _menuItemsFor(context, r)),
              ),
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
        '已导入「${saved.name}」（${parsed.points.length} 点）',
        level: BannerLevel.success,
      );
    } catch (e) {
      if (context.mounted) {
        showPrismBanner(context, '导入失败：$e', level: BannerLevel.error);
      }
    }
  }
}
