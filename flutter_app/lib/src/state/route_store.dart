import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/models.dart';

/// 路线库仓储：路线列表与当前选中项的持久化、排序、过滤与基础增删改。
/// 涉及引擎状态切换（选中即加载到引擎、停止中禁止编辑）的编排由 `AppState` 负责。
class RouteStore {
  static const _kRoutes = 'position_simulator.routes.v1';
  static const _kSelected = 'position_simulator.selected.v1';

  SharedPreferences? _prefs;
  List<SavedRoute> items = [];
  String selectedId = '';
  int _lastId = 0;

  void load(SharedPreferences? p) {
    _prefs = p;
    if (p == null) return;

    // 各持久化分区独立隔离，避免单个键损坏导致其他设置/记录全部丢失。
    try {
      final rawRoutes = p.getString(_kRoutes);
      if (rawRoutes != null && rawRoutes.isNotEmpty) {
        final decoded = jsonDecode(rawRoutes);
        if (decoded is List) {
          final restored = <SavedRoute>[];
          for (final item in decoded) {
            if (item is! Map) continue;
            try {
              final r = SavedRoute.fromJson(Map<String, dynamic>.from(item));
              if (r.id.isNotEmpty && r.points.isNotEmpty) {
                validateRoute(r.points);
                restored.add(r);
              }
            } catch (_) {
              // 仅跳过损坏的单条路线
            }
          }
          items = restored;
        }
      }
    } catch (_) {}

    try {
      final savedSel = p.getString(_kSelected) ?? '';
      selectedId = items.any((r) => r.id == savedSel) ? savedSel : '';
    } catch (_) {
      selectedId = '';
    }
  }

  void save() {
    _prefs?.setString(
      _kRoutes,
      jsonEncode([for (final r in items) r.toJson()]),
    );
    _prefs?.setString(_kSelected, selectedId);
  }

  List<SavedRoute> get sorted {
    final copy = List<SavedRoute>.of(items);
    copy.sort((a, b) {
      if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return copy;
  }

  List<SavedRoute> filter(
    String query, {
    bool favoritesOnly = false,
    bool? fixedOnly,
  }) {
    final q = query.trim().toLowerCase();
    return sorted.where((r) {
      if (favoritesOnly && !r.favorite) return false;
      if (fixedOnly != null && r.isFixedPoint != fixedOnly) return false;
      if (q.isEmpty) return true;
      return r.name.toLowerCase().contains(q) ||
          r.note.toLowerCase().contains(q);
    }).toList();
  }

  SavedRoute? byId(String id) {
    for (final item in items) {
      if (item.id == id) return item;
    }
    return null;
  }

  String nextId() {
    var next = DateTime.now().microsecondsSinceEpoch;
    if (next <= _lastId) next = _lastId + 1;
    _lastId = next;
    return '$next';
  }

  /// 写入或覆盖一条路线（同 id 旧记录移除后置顶）。
  void put(SavedRoute route) {
    items.removeWhere((e) => e.id == route.id);
    items.insert(0, route);
  }

  void remove(String id) {
    items.removeWhere((r) => r.id == id);
  }

  /// 切换收藏状态并落盘；路线不存在时返回 null。
  bool? toggleFavorite(String id) {
    final idx = items.indexWhere((r) => r.id == id);
    if (idx < 0) return null;
    final next = !items[idx].favorite;
    items[idx] = items[idx].copyWith(favorite: next);
    save();
    return next;
  }
}
