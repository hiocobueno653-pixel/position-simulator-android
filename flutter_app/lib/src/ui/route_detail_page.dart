import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/models.dart';
import '../core/route_geometry.dart';
import '../state/app_state.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';
import 'route_actions.dart';

/// 二级页「路线详情」：展示路线概况、点位坐标与备注，并集中提供设当前 / 地图编辑 /
/// 重命名 / 编辑备注 / 收藏 / 复制 / 翻转 / 导出 GPX / 删除等管理操作。
class RouteDetailPage extends StatelessWidget {
  final AppState state;
  final String routeId;
  const RouteDetailPage({super.key, required this.state, required this.routeId});

  SavedRoute? _find() {
    for (final r in state.routes) {
      if (r.id == routeId) return r;
    }
    return null;
  }

  void _select(BuildContext context, SavedRoute r) {
    if (state.busy) {
      showPrismBanner(context, '请先停止模拟再切换路线', level: BannerLevel.warning);
      return;
    }
    triggerPrismHaptic(state);
    state.selectRoute(r);
    showPrismBanner(context, '已选择「${r.name}」', level: BannerLevel.success);
  }

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      bar: buildPrismBar(
        title: '路线详情',
        rootPage: false,
        leading: prismBackButton(context),
      ),
      body: AppStateListener(
        state: state,
        builder: (context) {
          final r = _find();
          if (r == null) {
            return PrismScrollBody(
              includeDockInset: false,
              children: const [
                PrismEmptyCard(
                  illustration: AppIllustration.route,
                  title: '路线已不存在',
                  description: '这条路线可能已被删除。',
                ),
              ],
            );
          }
          final cs = context.colorScheme;
          final selected = state.selectedId == r.id;
          final closed = state.engine.closedRoute;
          final length = r.isFixedPoint
              ? 0.0
              : RouteGeometry.build(r.points, closed: closed).length;
          return PrismScrollBody(
            includeDockInset: false,
            children: [
              Card(
                inert: true,
                radius: AppCorner.xl,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GlyphBadge(
                          glyph: r.isFixedPoint
                              ? AppGlyphs.homePin
                              : AppGlyphs.routePath,
                          tone: selected
                              ? GlyphTone.connection
                              : GlyphTone.data,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                r.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.title3
                                    .of(context, emphasized: true)
                                    .copyWith(color: cs.onSurface),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                r.note.isEmpty ? '未填写备注' : r.note,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.caption1
                                    .of(context)
                                    .copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        TonalChip(
                          label: r.isFixedPoint ? '定点' : '路线',
                          color: cs.secondaryContainer,
                          foregroundColor: cs.onSecondaryContainer,
                        ),
                        if (selected)
                          TonalChip(
                            label: '当前路线',
                            color: cs.successContainer,
                            foregroundColor: cs.onSuccessContainer,
                          ),
                        if (r.favorite)
                          TonalChip(
                            label: '已收藏',
                            color: cs.warningContainer,
                            foregroundColor: cs.onWarningContainer,
                          ),
                      ],
                    ),
                    if (!r.isFixedPoint) ...[
                      const SizedBox(height: 12),
                      PrismMetricTray(
                        tiles: [
                          PrismMetricTile(
                            label: '点位',
                            value: '${r.points.length}',
                            unit: '个',
                          ),
                          PrismMetricTile(
                            label: '全程',
                            value: length.toStringAsFixed(0),
                            unit: '米',
                          ),
                          PrismMetricTile(
                            label: '方式',
                            value: closed ? '闭合' : '单程',
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              generateSection(
                title: '点位（${r.points.length}）',
                footer: '坐标为高德地图使用的 GCJ-02 坐标系。',
                items: [
                  for (var i = 0; i < r.points.length; i++)
                    PrismRowCard(
                      leading: GlyphBadge(
                        glyph: AppGlyphs.crosshair,
                        tone: i == 0 ? GlyphTone.connection : GlyphTone.data,
                      ),
                      title: r.isFixedPoint
                          ? '定点位置'
                          : i == 0
                          ? '起点'
                          : i == r.points.length - 1
                          ? '终点'
                          : '途经点 $i',
                      subtitle: '${r.points[i]}',
                    ),
                ],
              ),
              generateSection(
                title: '操作',
                last: true,
                items: [
                  if (!selected)
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.play,
                        tone: GlyphTone.connection,
                      ),
                      title: '设为当前路线',
                      subtitle: state.busy ? '请先停止模拟' : '在「开始」页使用此路线模拟',
                      showChevron: true,
                      onPressed: () => _select(context, r),
                    ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.map,
                      tone: GlyphTone.connection,
                    ),
                    title: '地图编辑',
                    subtitle: '在地图上调整点位与名称',
                    showChevron: true,
                    onPressed: () => editRouteOnMap(context, state, r),
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.edit,
                      tone: GlyphTone.data,
                    ),
                    title: '重命名',
                    showChevron: true,
                    onPressed: () => renameRoute(context, state, r),
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.compass,
                      tone: GlyphTone.data,
                    ),
                    title: '编辑备注',
                    showChevron: true,
                    onPressed: () => editRouteNote(context, state, r),
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.star,
                      tone: GlyphTone.system,
                    ),
                    title: r.favorite ? '取消收藏' : '设为收藏',
                    showChevron: true,
                    onPressed: () =>
                        toggleRouteFavorite(context, state, r),
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.copy,
                      tone: GlyphTone.system,
                    ),
                    title: '复制路线',
                    showChevron: true,
                    onPressed: () => duplicateRoute(context, state, r),
                  ),
                  if (!r.isFixedPoint)
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.swap,
                        tone: GlyphTone.system,
                      ),
                      title: '翻转路线顺序',
                      showChevron: true,
                      onPressed: () => reverseRoute(context, state, r),
                    ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.exportDoc,
                      tone: GlyphTone.system,
                    ),
                    title: '导出 GPX',
                    showChevron: true,
                    onPressed: () => exportRouteGpx(context, state, r),
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.trash,
                      tone: GlyphTone.settings,
                    ),
                    title: '删除路线',
                    titleColor: cs.error,
                    showChevron: true,
                    onPressed: () async {
                      final deleted = await deleteRoute(context, state, r);
                      if (deleted && context.mounted) {
                        Navigator.of(context).maybePop();
                      }
                    },
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
