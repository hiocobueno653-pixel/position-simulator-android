import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 架构守卫：校验分层依赖方向与无环约束，防止后续改动把 UI / 平台 / 状态层重新耦合。
///
/// 分层（自上而下只能依赖下层）：
///   ui        → state → platform → core
///   ui        → core / platform（直接读取模型与少量平台调用）
///   state     → platform / core
///   platform  → core
///   core      → 仅 Dart SDK 与 xml 包（纯领域模型，不依赖 Flutter）
///
/// 另外：`ui/prism_kit.dart` 等设计系统基础件不得依赖 state / platform，
/// 保证通用 UI 组件可以被任意页面复用而不拖入业务状态。
void main() {
  final modules = _scanModules();

  test('every Dart file under lib/ is parsed', () {
    expect(modules, isNotEmpty);
    expect(modules.keys, contains('src/state/app_state.dart'));
    expect(modules.keys, contains('src/ui/prism_kit.dart'));
    // 防止导入解析失效导致分层规则“空转”通过。
    expect(
      modules['src/state/app_state.dart']!.any(
        (r) => r.localPath == 'src/core/engine.dart',
      ),
      isTrue,
    );
    expect(
      modules['src/platform/amap.dart']!.any(
        (r) => r.localPath == 'src/platform/native_bridge.dart',
      ),
      isTrue,
    );
  });

  test('core layer stays pure Dart (no Flutter / plugin / upper layers)', () {
    for (final entry in modules.entries) {
      final path = entry.key;
      if (!path.startsWith('src/core/')) continue;
      for (final ref in entry.value) {
        if (ref.isDartSdk) continue;
        if (ref.package == 'xml') continue;
        if (ref.localPath != null && ref.localPath!.startsWith('src/core/')) {
          continue;
        }
        fail('$path 属于 core 层，却依赖了 ${ref.raw}');
      }
    }
  });

  test('platform layer never depends on state or ui', () {
    for (final entry in modules.entries) {
      final path = entry.key;
      if (!path.startsWith('src/platform/')) continue;
      for (final ref in entry.value) {
        final local = ref.localPath;
        if (local != null) {
          expect(
            local.startsWith('src/state/') || local.startsWith('src/ui/'),
            isFalse,
            reason: '$path 属于 platform 层，不能依赖 $local',
          );
          continue;
        }
        expect(
          ref.raw,
          isNot(
            anyOf(
              startsWith('package:prism_ui/'),
              equals('package:flutter/widgets.dart'),
              equals('package:flutter/material.dart'),
              equals('package:flutter/cupertino.dart'),
              equals('package:flutter/rendering.dart'),
            ),
          ),
          reason: '$path 属于 platform 层，不能引入 UI 框架 ${ref.raw}',
        );
      }
    }
  });

  test('state layer never depends on ui widgets', () {
    for (final entry in modules.entries) {
      final path = entry.key;
      if (!path.startsWith('src/state/')) continue;
      for (final ref in entry.value) {
        final local = ref.localPath;
        if (local != null) {
          expect(
            local.startsWith('src/ui/'),
            isFalse,
            reason: '$path 属于 state 层，不能依赖 $local',
          );
          continue;
        }
        expect(
          ref.raw,
          isNot(
            anyOf(
              startsWith('package:prism_ui/'),
              equals('package:flutter/widgets.dart'),
              equals('package:flutter/material.dart'),
              equals('package:flutter/cupertino.dart'),
            ),
          ),
          reason: '$path 属于 state 层，不能引入 UI 框架 ${ref.raw}',
        );
      }
    }
  });

  test('design-system primitives stay free of state and platform', () {
    const primitives = [
      'src/ui/prism_kit.dart',
      'src/ui/prism_glyphs.dart',
      'src/ui/prism_l10n.dart',
      'src/ui/routes_search_bar.dart',
    ];
    for (final path in primitives) {
      final refs = modules[path];
      expect(refs, isNotNull, reason: '缺少基础组件文件 $path');
      for (final ref in refs!) {
        final local = ref.localPath;
        if (local != null) {
          expect(
            local.startsWith('src/state/') || local.startsWith('src/platform/'),
            isFalse,
            reason: '$path 是通用 UI 基础组件，不能依赖 $local',
          );
          continue;
        }
        expect(
          ref.raw,
          isNot(
            anyOf(
              startsWith('package:shared_preferences/'),
              equals('dart:io'),
            ),
          ),
          reason: '$path 是通用 UI 基础组件，不能引入业务/平台持久化能力 ${ref.raw}',
        );
      }
    }
  });

  test('module import graph is acyclic', () {
    final visiting = <String>{};
    final visited = <String>{};
    final stack = <String>[];
    final cycles = <String>[];

    void dfs(String node) {
      if (visited.contains(node)) return;
      if (visiting.contains(node)) {
        final start = stack.indexOf(node);
        cycles.add([...stack.sublist(start), node].join(' → '));
        return;
      }
      visiting.add(node);
      stack.add(node);
      for (final ref in modules[node] ?? const <_ImportRef>[]) {
        final next = ref.localPath;
        if (next != null && modules.containsKey(next)) dfs(next);
      }
      stack.removeLast();
      visiting.remove(node);
      visited.add(node);
    }

    for (final node in modules.keys) {
      dfs(node);
    }
    expect(cycles, isEmpty, reason: '检测到循环依赖：\n${cycles.join('\n')}');
  });
}

class _ImportRef {
  _ImportRef(this.raw, {this.localPath, this.package, this.isDartSdk = false});

  /// 原始 import/export URI。
  final String raw;

  /// 指向 lib/ 内文件的相对路径（posix，相对 lib/），如 `src/core/geo.dart`。
  final String? localPath;

  /// `package:` 导入的包名（`dart:` 导入为空）。
  final String? package;

  final bool isDartSdk;
}

final _directive = RegExp(
  r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

Map<String, List<_ImportRef>> _scanModules() {
  final lib = Directory('lib');
  if (!lib.existsSync()) {
    fail('请在 flutter_app 目录下运行测试：未找到 ${lib.absolute.path}');
  }
  final result = <String, List<_ImportRef>>{};
  for (final entity in lib.listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    final relative = entity.path
        .replaceAll('\\', '/')
        .replaceFirst(RegExp(r'^.*?/?lib/'), '');
    final refs = <_ImportRef>[];
    for (final match in _directive.allMatches(entity.readAsStringSync())) {
      refs.add(_resolve(relative, match.group(1)!));
    }
    result[relative] = refs;
  }
  return result;
}

_ImportRef _resolve(String fromPath, String uri) {
  if (uri.startsWith('dart:')) return _ImportRef(uri, isDartSdk: true);
  if (uri.startsWith('package:position_simulator/')) {
    return _ImportRef(
      uri,
      localPath: uri.substring('package:position_simulator/'.length),
    );
  }
  if (uri.startsWith('package:')) {
    final pkg = uri.substring('package:'.length).split('/').first;
    return _ImportRef(uri, package: pkg);
  }
  final fromDir = fromPath.contains('/')
      ? fromPath.substring(0, fromPath.lastIndexOf('/'))
      : '';
  final joined = fromDir.isEmpty ? uri : '$fromDir/$uri';
  return _ImportRef(uri, localPath: _normalize(joined));
}

String _normalize(String path) {
  final parts = <String>[];
  for (final seg in path.split('/')) {
    if (seg.isEmpty || seg == '.') continue;
    if (seg == '..') {
      if (parts.isNotEmpty) parts.removeLast();
      continue;
    }
    parts.add(seg);
  }
  return parts.join('/');
}
