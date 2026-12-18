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
    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 124),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      children: [
        IosPageHeader(
          title: '记录',
          subtitle: '最近 ${records.length} 条（最多 200 条）· 每 5 秒自动保存检查点',
          actions: [
            if (records.isNotEmpty)
              IconButton(
                tooltip: '清空记录',
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: Palette.error,
                ),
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
              ),
            IconButton(
              tooltip: '复制 CSV',
              onPressed: records.isEmpty ? null : () => _copyCsv(context),
              icon: Icon(
                Icons.copy_rounded,
                color: records.isEmpty ? Palette.gray3 : Palette.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (records.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GlassCard(
              radius: 20,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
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
          const SizedBox(height: 12),
        ],
        if (records.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 90),
            child: Column(
              children: [
                Icon(
                  Icons.history_rounded,
                  size: 44,
                  color: Palette.gray3,
                ),
                const SizedBox(height: 10),
                const Text('还没有运行记录', style: IosText.headline),
                const SizedBox(height: 4),
                const Text(
                  '完成一次模拟后，记录会自动保存在这里',
                  style: IosText.footnote,
                ),
              ],
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                for (final r in records) _recordCard(context, r),
              ],
            ),
          ),
      ],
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
            fontSize: 22,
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

  Widget _recordCard(BuildContext context, RunRecord r) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: GlassCard(
      radius: 20,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      onTap: () => _recordMenu(context, r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: Palette.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(
                  Icons.directions_run_rounded,
                  color: Palette.primary,
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  r.routeName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosText.headline.copyWith(fontSize: 16),
                ),
              ),
              Text(
                state.durationText(r.duration),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Palette.primary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _tag('${r.distance.toStringAsFixed(0)} 米'),
              _tag('${r.steps} 步'),
              _tag('${r.laps} 圈'),
              _tag(r.reason),
            ],
          ),
          const SizedBox(height: 6),
          Text(_date(r.endedAt), style: IosText.caption),
        ],
      ),
    ),
  );

  Widget _tag(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: Palette.gray6,
      borderRadius: BorderRadius.circular(8),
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
      items: const [IosSheetOption('删除这条记录', value: 'delete', destructive: true)],
    );
    if (action == 'delete') {
      state.deleteRecord(r.id);
    }
  }

  void _copyCsv(BuildContext context) {
    Clipboard.setData(ClipboardData(text: state.exportRecordsCsv()));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('CSV 已复制到剪贴板')));
  }
}
