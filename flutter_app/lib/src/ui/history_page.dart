import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/models.dart';
import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import 'app_state_listener.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 历史记录页面：汇总统计 Hero 卡 + `ProportionBar` 活动占比 + `LineChart` 里程趋势 + 分组记录列表。
class HistoryPage extends StatelessWidget {
  final AppState state;
  const HistoryPage({super.key, required this.state});

  /// 记录集合签名：仅在记录增删/清空时重建整页，模拟运行中的每秒通知不会重绘 200 张记录卡与图表。
  String _signature() {
    final records = state.records;
    if (records.isEmpty) return '0';
    var sum = 0;
    for (final r in records) {
      sum += r.id ^ r.endedAt;
    }
    return '${records.length}|${records.first.id}|${records.last.id}|$sum';
  }

  @override
  Widget build(BuildContext context) {
    return AppStateListener(
      state: state,
      signatureBuilder: _signature,
      builder: (context) => PrismScaffold(
        bar: buildPrismBar(
          title: '运行记录',
          rootPage: false,
          leading: prismBackButton(context),
          listenable: state,
          groupActions: true,
          actions: [
            if (state.records.isNotEmpty)
              AppBarActionButton(
                data: IconButtonData(
                  glyph: AppGlyphs.exportDoc,
                  tooltip: '导出 CSV',
                  onPressed: () => _exportCsv(context),
                ),
              ),
            if (state.records.isNotEmpty)
              AppBarActionButton(
                data: IconButtonData(
                  glyph: AppGlyphs.trash,
                  tooltip: '清空记录',
                  onPressed: () => _clearAll(context),
                ),
              ),
          ],
        ),
        body: Builder(
          builder: (context) {
            final cs = context.colorScheme;
            final summary = state.runSummary;
            final km = (summary.totalDistance / 1000).toStringAsFixed(2);
            var runMeters = 0;
            var walkMeters = 0;
            var cycleMeters = 0;
            for (final r in state.records) {
              final m = r.distance.round().clamp(0, 1 << 30);
              switch (r.activityMode) {
                case 'walk':
                  walkMeters += m;
                case 'cycle':
                  cycleMeters += m;
                default:
                  runMeters += m;
              }
            }
            final trendValues = [
              for (final r in state.records.take(16).toList().reversed)
                r.distance / 1000.0,
            ];
            return PrismScrollBody(
              children: [
                if (state.records.isNotEmpty) ...[
                  Card(
                    inert: true,
                    radius: AppCorner.xl,
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '总里程 · 公里',
                                style: AppTextStyle.caption1
                                    .of(context, emphasized: true)
                                    .copyWith(color: cs.onSurfaceVariant),
                              ),
                            ),
                            if (summary.averageSpeedMps > 0.1)
                              TonalChip(
                                label:
                                    '均速 ${AppState.fmtSpeedKmh(summary.averageSpeedMps)}',
                                color: cs.primaryContainer,
                                foregroundColor: cs.onPrimaryContainer,
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          km,
                          style: AppTextStyle.display
                              .of(context, emphasized: true)
                              .copyWith(
                                color: cs.primary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                        const SizedBox(height: 14),
                        PrismMetricTray(
                          tiles: [
                            PrismMetricTile(
                              label: '次数',
                              value: '${summary.totalSessions}',
                              unit: '次',
                            ),
                            PrismMetricTile(
                              label: '步数',
                              value: '${summary.totalSteps}',
                              unit: '步',
                            ),
                            PrismMetricTile(
                              label: '时长',
                              value: state.durationText(
                                summary.totalDurationSeconds,
                              ),
                            ),
                          ],
                        ),
                        if (runMeters + walkMeters + cycleMeters > 0) ...[
                          const SizedBox(height: 14),
                          ProportionBar(
                            segments: [
                              (value: runMeters, color: cs.primary),
                              (value: walkMeters, color: cs.successFill),
                              (value: cycleMeters, color: cs.warningFill),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 14,
                            runSpacing: 4,
                            children: [
                              if (runMeters > 0)
                                _legendDot(
                                  context,
                                  cs.primary,
                                  '跑步 ${(runMeters / 1000).toStringAsFixed(2)} km',
                                ),
                              if (walkMeters > 0)
                                _legendDot(
                                  context,
                                  cs.successFill,
                                  '步行 ${(walkMeters / 1000).toStringAsFixed(2)} km',
                                ),
                              if (cycleMeters > 0)
                                _legendDot(
                                  context,
                                  cs.warningFill,
                                  '骑行 ${(cycleMeters / 1000).toStringAsFixed(2)} km',
                                ),
                            ],
                          ),
                        ],
                        if (trendValues.length >= 2) ...[
                          const SizedBox(height: 14),
                          Text(
                            '近期单次里程趋势（公里）',
                            style: AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            height: 60,
                            child: LineChart.monotone(
                              values: trendValues,
                              revision: state.records.length,
                              capacity: trendValues.length,
                              minScale: 0.5,
                              color: cs.primary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                if (state.records.isEmpty)
                  const PrismEmptyCard(
                    illustration: AppIllustration.history,
                    title: '暂无运行记录',
                    description: '每次模拟结束后会自动在本机记录里程、步数、圈数与耗时，并支持导出 CSV。',
                  )
                else
                  generateSection(
                    title: '历史明细（${state.records.length}）',
                    atTop: true,
                    last: true,
                    footer: '长按条目可复制或删除。',
                    items: [
                      for (final r in state.records) _recordCard(context, r),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _legendDot(BuildContext context, Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 5),
      Text(
        label,
        style: AppTextStyle.caption1
            .of(context)
            .copyWith(
              color: context.colorScheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
      ),
    ],
  );

  Widget _recordCard(BuildContext context, RunRecord r) {
    final cs = context.colorScheme;
    final dt = DateTime.fromMillisecondsSinceEpoch(r.endedAt);
    final dateText =
        '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    final modeTitle = switch (r.activityMode) {
      'walk' => '步行',
      'cycle' => '骑行',
      _ => '跑步',
    };
    final summaryLine =
        '$dateText · ${r.distance.toStringAsFixed(0)} 米 · ${r.steps} 步 · ${r.laps} 圈 · ${state.durationText(r.duration)}';
    return ContextMenuRegion(
      menuBuilder: (_) => [
        PopupMenuItem(
          label: '复制记录摘要',
          glyph: AppGlyphs.copy,
          onPressed: () {
            Clipboard.setData(
              ClipboardData(
                text:
                    '${r.routeName.isEmpty ? '未命名路线' : r.routeName} · $modeTitle · $summaryLine',
              ),
            );
            showPrismBanner(context, '已复制记录摘要', level: BannerLevel.success);
          },
        ),
        PopupMenuItem(
          label: '删除记录',
          glyph: AppGlyphs.trash,
          danger: true,
          section: const PopupMenuSection(),
          onPressed: () => _confirmDeleteRecord(context, r),
        ),
      ],
      child: PrismGroupedCard(
        padding: EdgeInsets.fromLTRB(context.listInsets.leading, 12, 10, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    r.routeName.isEmpty ? '未命名路线' : r.routeName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.headline.of(context),
                  ),
                ),
                const SizedBox(width: 8),
                TonalChip(
                  label: modeTitle,
                  color: cs.secondaryContainer,
                  foregroundColor: cs.onSecondaryContainer,
                ),
                ElasticPress(
                  child: IconButton(
                    tooltip: '删除记录',
                    onPressed: () => _confirmDeleteRecord(context, r),
                    icon: GlyphIcon(
                      AppGlyphs.trash,
                      size: 17,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              summaryLine,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(
                    color: cs.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
            ),
            if (r.reason.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                children: [
                  TonalChip(
                    label: r.reason,
                    color: cs.surfaceContainerHigh,
                    foregroundColor: cs.onSurfaceVariant,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _exportCsv(BuildContext context) async {
    final csv = state.exportRecordsCsv();
    if (csv.isEmpty) return;
    try {
      final ok = await NativeBridge.call('saveDocument', {
        'name': 'position-simulator-history.csv',
        'mime': 'text/csv',
        'content': csv,
      });
      if (!context.mounted) return;
      if (ok == true) {
        showPrismBanner(
          context,
          '已导出 ${state.records.length} 条记录',
          level: BannerLevel.success,
        );
      } else if (ok == null) {
        showPrismBanner(context, '已取消导出', level: BannerLevel.info);
      }
    } catch (e) {
      if (context.mounted) {
        showPrismBanner(
          context,
          '导出失败：${friendlyErrorMessage(e)}',
          level: BannerLevel.error,
        );
      }
    }
  }

  /// 单条记录删除前确认，避免误触导致数据不可恢复。
  Future<void> _confirmDeleteRecord(BuildContext context, RunRecord r) async {
    triggerPrismHaptic(state.hapticFeedback);
    final name = r.routeName.isEmpty ? '未命名路线' : r.routeName;
    final ok = await showPrismConfirmDialog(
      context,
      title: '删除这条记录？',
      message: '确定删除「$name」的这条运行记录吗？此操作无法撤销。',
      confirmLabel: '删除',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    triggerPrismHaptic(state.hapticFeedback, selection: false);
    state.deleteRecord(r.id);
    showPrismBanner(context, '已删除运行记录');
  }

  Future<void> _clearAll(BuildContext context) async {
    final ok = await showPrismConfirmDialog(
      context,
      title: '清空所有记录',
      message: '确定清空全部 ${state.records.length} 条模拟记录吗？此操作无法撤销。',
      confirmLabel: '清空',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    state.clearRecords();
    showPrismBanner(context, '已清空全部记录');
  }
}
