import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/app_state.dart';
import 'theme.dart';

class HistoryPage extends StatelessWidget {
  final AppState state;
  const HistoryPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '记录',
                style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
              ),
            ),
            if (state.records.isNotEmpty)
              TextButton(
                onPressed: () {
                  state.clearRecords();
                },
                child: const Text('清空'),
              ),
            IconButton(
              icon: const Icon(Icons.copy_rounded),
              tooltip: '复制 CSV',
              onPressed: state.records.isEmpty ? null : () => _copyCsv(context),
            ),
          ],
        ),
        Text(
          '最近 ${state.records.length} 条（最多 200 条）。每 5 秒自动保存检查点。',
          style: const TextStyle(fontSize: 12, color: Palette.muted),
        ),
        const SizedBox(height: 12),
        if (state.records.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 90),
            child: Center(
              child: Text('还没有运行记录', style: TextStyle(color: Palette.muted)),
            ),
          ),
        for (final r in state.records)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          r.routeName,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      Text(
                        state.durationText(r.duration),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Palette.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${r.distance.toStringAsFixed(0)} 米 · ${r.activityMode == 'cycle' ? '${r.steps} 踏圈' : '${r.steps} 步'} · ${r.laps} 圈 · ${r.reason}',
                    style: const TextStyle(fontSize: 12, color: Palette.muted),
                  ),
                  Text(
                    _date(r.endedAt),
                    style: const TextStyle(fontSize: 11, color: Palette.muted),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  String _date(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  void _copyCsv(BuildContext context) {
    final b = StringBuffer(
      'time,route,distance_m,steps,laps,duration_s,reason\n',
    );
    for (final r in state.records) {
      b.writeln(
        '${r.endedAt},"${r.routeName.replaceAll('"', '""')}",${r.distance},${r.steps},${r.laps},${r.duration},"${r.reason.replaceAll('"', '""')}"',
      );
    }
    Clipboard.setData(ClipboardData(text: b.toString()));
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('CSV 已复制到剪贴板')));
  }
}
