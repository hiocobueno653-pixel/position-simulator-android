import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/models.dart';
import '../state/app_state.dart';
import 'ios_dialog.dart';
import 'theme.dart';

class HistoryPage extends StatelessWidget {
  final AppState state;
  const HistoryPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final records = state.records;
    final summary = state.runSummary;
    return CupertinoPageScaffold(
      backgroundColor: Palette.bg,
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: const Text('记录'),
            border: null,
            backgroundColor: Palette.bg.withValues(alpha: 0.92),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (records.isNotEmpty)
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(34, 36),
                    onPressed: () async {
                      final ok = await showIosConfirm(
                        context,
                        title: '清空所有运行记录？',
                        message: '此操作不可撤销。',
                        confirmLabel: '清空',
                        destructive: true,
                      );
                      if (ok) state.clearRecords();
                    },
                    child: const Icon(
                      CupertinoIcons.trash,
                      color: Palette.error,
                      size: 21,
                    ),
                  ),
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(34, 36),
                  onPressed: records.isEmpty ? null : () => _copyCsv(context),
                  child: Icon(
                    CupertinoIcons.doc_on_clipboard,
                    color: records.isEmpty ? Palette.gray3 : Palette.primary,
                    size: 21,
                  ),
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(0, 0, 0, 140),
            sliver: SliverList.list(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
                  child: Text(
                    '最近 ${records.length} 条（最多 200 条）· 每 5 秒自动保存检查点',
                    style: IosText.footnote,
                  ),
                ),
                if (records.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: GlassCard(
                      radius: 16,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Row(
                        children: [
                          _summaryItem(
                            '总里程',
                            (summary.totalDistance / 1000).toStringAsFixed(2),
                            '公里',
                          ),
                          _summaryItem(
                            '总时长',
                            '${summary.totalDurationSeconds ~/ 60}',
                            '分钟',
                          ),
                          _summaryItem(
                            '总步数',
                            '${summary.totalSteps}',
                            '步',
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (records.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 80),
                    child: Column(
                      children: [
                        Icon(
                          CupertinoIcons.clock,
                          size: 42,
                          color: Palette.gray3,
                        ),
                        SizedBox(height: 10),
                        Text('还没有运行记录', style: IosText.headline),
                        SizedBox(height: 4),
                        Text(
                          '完成一次模拟后，记录会自动保存在这里',
                          style: IosText.footnote,
                        ),
                      ],
                    ),
                  )
                else
                  IosGroupedSection(
                    children: [
                      for (final r in records) _recordTile(context, r),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryItem(String label, String value, String unit) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.fade,
          softWrap: false,
          style: const TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
            color: Palette.ink,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        Text('$label · $unit', style: IosText.caption2),
      ],
    ),
  );

  Widget _recordTile(BuildContext context, RunRecord r) => CupertinoListTile(
    leading: Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: Palette.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(
        CupertinoIcons.speedometer,
        color: Palette.primary,
        size: 19,
      ),
    ),
    title: Text(
      r.routeName,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: IosText.headline.copyWith(fontSize: 15.5),
    ),
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 5,
          children: [
            _tag('${r.distance.toStringAsFixed(0)} 米'),
            _tag('${r.steps} 步'),
            _tag('${r.laps} 圈'),
            _tag(r.reason),
          ],
        ),
        const SizedBox(height: 3),
        Text(_date(r.endedAt), style: IosText.caption),
      ],
    ),
    trailing: Text(
      state.durationText(r.duration),
      style: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: Palette.primary,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    ),
    onTap: () => _recordMenu(context, r),
  );

  Widget _tag(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: Palette.gray6,
      borderRadius: BorderRadius.circular(7),
    ),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: 11,
        color: Palette.muted,
        fontWeight: FontWeight.w500,
      ),
    ),
  );

  String _date(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _recordMenu(BuildContext context, RunRecord r) async {
    final action = await showIosSheet<String>(
      context,
      title: r.routeName,
      message:
          '${_date(r.endedAt)} · ${r.distance.toStringAsFixed(0)} 米 · ${r.steps} 步',
      items: const [
        IosSheetOption('删除这条记录', value: 'delete', destructive: true),
      ],
    );
    if (action == 'delete') state.deleteRecord(r.id);
  }

  void _copyCsv(BuildContext context) {
    Clipboard.setData(ClipboardData(text: state.exportRecordsCsv()));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('CSV 已复制到剪贴板')));
  }
}