import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/models.dart';
import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 历史记录页面：汇总统计 Hero 卡 + 分组记录列表 + CSV 安全导出 + 清空确认。
class HistoryPage extends StatelessWidget {
  final AppState state;
  const HistoryPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final bottomInset = BottomInsetScope.of(context);
    final summary = state.runSummary;
    final km = (summary.totalDistance / 1000).toStringAsFixed(2);
    return PrismScaffold(
      bar: buildPrismBar(
        title: '记录',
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
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              16,
              (FloatingBarScope.of(context) ?? 0) + 6,
              16,
              bottomInset + 20,
            ),
            sliver: SliverList.list(
              children: [
                Card(
                  inert: true,
                  radius: AppCorner.xl,
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '总里程 · 公里',
                        style: AppTextStyle.caption1
                            .of(context, emphasized: true)
                            .copyWith(color: cs.onSurfaceVariant),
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
                      Row(
                        children: [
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
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (state.records.isEmpty)
                  Card(
                    inert: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 30,
                    ),
                    child: Column(
                      children: [
                        const PrismGlyphBadge(
                          glyph: AppGlyphs.historyClock,
                          tone: PrismGlyphTone.data,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '暂无运行记录',
                          style: AppTextStyle.headline.of(context),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '每次模拟结束后会自动在本机记录里程、步数、圈数与耗时。',
                          textAlign: TextAlign.center,
                          style: AppTextStyle.footnote
                              .of(context)
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  )
                else
                  generateSection(
                    title: '历史明细（${state.records.length}）',
                    footer: '记录仅保存在本机，支持导出标准 CSV 表格。',
                    items: [
                      for (final r in state.records) _recordCard(context, r),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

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
    return Card(
      inert: true,
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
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
              IconButton(
                tooltip: '删除记录',
                onPressed: () {
                  triggerPrismHaptic(state);
                  state.deleteRecord(r.id);
                },
                icon: GlyphIcon(
                  AppGlyphs.trash,
                  size: 17,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '$dateText · ${r.distance.toStringAsFixed(0)} 米 · ${r.steps} 步 · ${r.laps} 圈 · ${state.durationText(r.duration)}',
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
    );
  }

  Future<void> _exportCsv(BuildContext context) async {
    try {
      final csv = state.exportRecordsCsv();
      final ok = await NativeBridge.call('saveDocument', {
        'name': '位置模拟记录.csv',
        'mime': 'text/csv',
        'content': csv,
      });
      if (ok == true && context.mounted) {
        showPrismBanner(context, '已导出 CSV 记录', level: BannerLevel.success);
      }
    } catch (e) {
      if (context.mounted) {
        showPrismBanner(context, '导出失败：$e', level: BannerLevel.error);
      }
    }
  }

  Future<void> _clearAll(BuildContext context) async {
    final ok = await showPrismConfirmDialog(
      context,
      title: '清空所有记录',
      message: '将删除全部 ${state.records.length} 条本地运行记录，此操作无法撤销。',
      confirmLabel: '全部清空',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    state.clearRecords();
    showPrismBanner(context, '已清空本地记录');
  }
}
