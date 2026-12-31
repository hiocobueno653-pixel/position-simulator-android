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
import 'app_state_listener.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';
import 'route_actions.dart';
import 'routes_search_bar.dart';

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
  bool _active = true; // 当前是否处于前台标签页（IndexedStack 中其他页仍保持挂载）

  /// 路线列表长度缓存：键为路线 id，命中要求同一 SavedRoute 实例与闭路状态一致。
  /// 避免每秒状态刷新或搜索输入时对每条路线重复执行 RouteGeometry.build。
  final Map<String, ({SavedRoute route, bool closed, double length})>
  _lengthCache = {};

  /// 路线行组件缓存：仅当同一路线实例、选中状态与闭路模式都未变化时复用同一个 Widget 实例。
  /// Flutter 对 identical widget 会跳过整棵子树重建，使搜索输入、秒级状态刷新等操作不必重排队列表。
  final Map<String, ({SavedRoute route, bool selected, bool closed, Widget widget})>
  _rowCache = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = PageActivityScope.isActiveOf(context);
    if (active == _active) return;
    _active = active;
    if (!active && _searching) {
      // 切到其他标签页时静默收起搜索：释放焦点避免软键盘残留，
      // 同时清空关键词，防止返回路线页时仍停留在过滤结果，返回键也不再被后台页拦截。
      _resetSearch();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _openSearch() {
    if (_searching || !_active) return;
    triggerPrismHaptic(state.hapticFeedback);
    setState(() => _searching = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 快速「展开后立刻关闭/切页」时回调可能晚于收起执行，必须再次确认仍处于搜索态。
      if (mounted && _searching && _active && !_searchFocus.hasFocus) {
        _searchFocus.requestFocus();
      }
    });
  }

  void _resetSearch() {
    _searchFocus.unfocus();
    if (_search.text.isNotEmpty) _search.clear();
    if (_searching && mounted) {
      setState(() => _searching = false);
    } else {
      _searching = false;
    }
  }

  void _closeSearch() {
    if (!_searching) return;
    triggerPrismHaptic(state.hapticFeedback);
    _resetSearch();
  }

  double _routeLength(SavedRoute r) {
    if (r.isFixedPoint) return 0.0;
    final closed = state.engine.closedRoute;
    final hit = _lengthCache[r.id];
    if (hit != null && identical(hit.route, r) && hit.closed == closed) {
      return hit.length;
    }
    final len = RouteGeometry.build(r.points, closed: closed).length;
    _lengthCache[r.id] = (route: r, closed: closed, length: len);
    return len;
  }

  void _pruneLengthCache() {
    if (_lengthCache.length > state.routes.length) {
      final ids = {for (final r in state.routes) r.id};
      _lengthCache.removeWhere((id, _) => !ids.contains(id));
    }
    if (_rowCache.length > state.routes.length) {
      final ids = {for (final r in state.routes) r.id};
      _rowCache.removeWhere((id, _) => !ids.contains(id));
    }
  }

  /// 路线页只关心路线库、选中项与闭路模式；模拟运行时的位置/计时通知不触发整页重建。
  String _routesSignature() {
    final b = StringBuffer(
      '${state.selectedId}|${state.engine.closedRoute ? 1 : 0}|${state.routes.length}',
    );
    for (final r in state.routes) {
      final first = r.points.isEmpty ? null : r.points.first;
      final last = r.points.isEmpty ? null : r.points.last;
      b
        ..write('|')
        ..write(r.id)
        ..write(':')
        ..write(r.updatedAt)
        ..write(r.favorite ? 'f' : '-')
        ..write(':')
        ..write(r.name.hashCode)
        ..write(':')
        ..write(r.note.hashCode)
        ..write(':')
        ..write(r.points.length)
        ..write(':')
        ..write(first.hashCode)
        ..write(':')
        ..write(last.hashCode);
    }
    return b.toString();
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
    // 顶栏在「标题 + 搜索/新建」与「搜索胶囊 + 关闭」之间做连续形变过渡
    // （RoutesSearchBar，基于 prism_ui 的 GooSurface / GooPane 与弹簧曲线）；
    // 列表区域不额外占用搜索行。
    final pageContext = context;
    final glass = LiquidGlassScope.of(pageContext);
    Widget themedAction(Widget action) => TonalButtonTheme(
      glass: glass,
      size: TonalButtonSize.bar,
      child: ElasticPress(child: action),
    );
    final bar = buildPrismCustomBar(
      listenable: state,
      builder: (context) => AppBar(
        titleSpacing: 0,
        title: RoutesSearchBar(
          controller: _search,
          focusNode: _searchFocus,
          onChanged: (_) => setState(() {}),
          active: _searching,
          onOpenSearch: _openSearch,
          onCloseSearch: _closeSearch,
          searchAction: themedAction(
            AppBarActionButton(
              data: IconButtonData(
                glyph: Glyphs.search,
                tooltip: '搜索路线',
                onPressed: _openSearch,
              ),
            ),
          ),
          addAction: themedAction(
            AppBarActionButton(
              data: IconButtonData(
                glyph: AppGlyphs.add,
                tooltip: '新建路线',
                onPressed: () => _newMap(pageContext),
                menuItems: () => [
                  PopupMenuItem(
                    label: '地图新建路线',
                    glyph: AppGlyphs.map,
                    onPressed: () => _newMap(pageContext),
                  ),
                  PopupMenuItem(
                    label: '坐标新建定点',
                    glyph: AppGlyphs.compass,
                    onPressed: () => _newByCoord(pageContext),
                  ),
                  PopupMenuItem(
                    label: '导入 GPX 文件',
                    glyph: AppGlyphs.importDoc,
                    section: const PopupMenuSection(),
                    onPressed: () => _importGpx(pageContext),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return PopScope(
      // 只有路线页在前台且处于搜索态时才拦截返回键；后台标签页不得劫持系统返回。
      canPop: !(_searching && _active),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searching && _active) _closeSearch();
      },
      child: PrismScaffold(
        bar: bar,
        body: AppStateListener(
          state: state,
          signatureBuilder: _routesSignature,
          builder: (context) {
            _pruneLengthCache();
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
                      triggerPrismHaptic(state.hapticFeedback);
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
                              triggerPrismHaptic(state.hapticFeedback);
                              _searchFocus.unfocus();
                              _search.clear();
                              setState(() {
                                _filter = 0;
                                _searching = false;
                              });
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
                    items: [for (final r in routes) _cachedRouteRow(context, r)],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _cachedRouteRow(BuildContext context, SavedRoute r) {
    final selected = r.id == state.selectedId;
    final closed = state.engine.closedRoute;
    final hit = _rowCache[r.id];
    if (hit != null &&
        identical(hit.route, r) &&
        hit.selected == selected &&
        hit.closed == closed) {
      return hit.widget;
    }
    final widget = _routeRow(context, r);
    _rowCache[r.id] = (
      route: r,
      selected: selected,
      closed: closed,
      widget: widget,
    );
    return widget;
  }

  Widget _routeRow(BuildContext context, SavedRoute r) {
    final cs = context.colorScheme;
    final selected = r.id == state.selectedId;
    final len = _routeLength(r);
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
          triggerPrismHaptic(state.hapticFeedback);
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
                  triggerPrismHaptic(state.hapticFeedback);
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
      showPrismBanner(context, friendlyErrorMessage(e), level: BannerLevel.error);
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
      showPrismBanner(context, friendlyErrorMessage(e), level: BannerLevel.error);
    }
  }

  Future<void> _importGpx(BuildContext context) async {
    if (state.busy) {
      showPrismBanner(context, '请先停止模拟再导入 GPX', level: BannerLevel.warning);
      return;
    }
    try {
      final xml = await NativeBridge.call('openGpxDocument');
      if (!context.mounted) return;
      if (xml == null) {
        // 用户在系统文件选择器中取消。
        showPrismBanner(context, '已取消导入', level: BannerLevel.info);
        return;
      }
      if (xml is! String || xml.trim().isEmpty) {
        showPrismBanner(context, '导入失败：所选文件为空', level: BannerLevel.error);
        return;
      }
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
        showPrismBanner(
          context,
          '导入失败：${friendlyErrorMessage(e)}',
          level: BannerLevel.error,
        );
      }
    }
  }
}
