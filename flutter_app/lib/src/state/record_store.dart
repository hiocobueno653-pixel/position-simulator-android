import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/models.dart';

/// 本地运行记录仓储：加载 / 保存、增删、汇总与安全 CSV 导出。
class RecordStore {
  static const _kRecords = 'position_simulator.records.v1';
  static const int maxRecords = 200;

  SharedPreferences? _prefs;

  /// 运行记录列表（最新在前）。允许外部整体替换以兼容既有调用方式。
  List<RunRecord> items = [];

  void load(SharedPreferences? p) {
    _prefs = p;
    if (p == null) return;
    try {
      final rawRecords = p.getString(_kRecords);
      if (rawRecords != null && rawRecords.isNotEmpty) {
        final decoded = jsonDecode(rawRecords);
        if (decoded is List) {
          final restored = <RunRecord>[];
          for (final item in decoded) {
            if (item is! Map) continue;
            try {
              restored.add(RunRecord.fromJson(Map<String, dynamic>.from(item)));
            } catch (_) {
              // 仅跳过损坏的单条记录
            }
          }
          items = restored;
        }
      }
    } catch (_) {}
  }

  void save() {
    _prefs?.setString(
      _kRecords,
      jsonEncode([for (final r in items) r.toJson()]),
    );
  }

  /// 追加一条记录（置于最前），超出上限时裁剪旧记录并立即落盘。
  void add(RunRecord record) {
    items.insert(0, record);
    if (items.length > maxRecords) items = items.sublist(0, maxRecords);
    save();
  }

  void remove(int id) {
    items.removeWhere((r) => r.id == id);
    save();
  }

  void clear() {
    items.clear();
    save();
  }

  RunSummary get summary {
    var totalDist = 0.0;
    var totalSteps = 0;
    var totalDuration = 0;
    for (final r in items) {
      totalDist += r.distance;
      totalSteps += r.steps;
      totalDuration += r.duration;
    }
    return RunSummary(
      totalSessions: items.length,
      totalDistance: totalDist,
      totalSteps: totalSteps,
      totalDurationSeconds: totalDuration,
    );
  }

  /// 导出安全转义的 CSV 文本（遵循 RFC-4180 并中和电子表格公式注入）。
  String exportCsv() {
    String csvCell(String text) {
      final safe = RegExp(r'^[=+\-@\t\r]').hasMatch(text) ? "'$text" : text;
      return '"${safe.replaceAll('"', '""')}"';
    }

    final b = StringBuffer(
      'time,route,distance_m,steps,laps,duration_s,reason\n',
    );
    for (final r in items) {
      b.writeln(
        '${r.endedAt},${csvCell(r.routeName)},${r.distance.toStringAsFixed(1)},${r.steps},${r.laps},${r.duration},${csvCell(r.reason)}',
      );
    }
    return b.toString();
  }
}
