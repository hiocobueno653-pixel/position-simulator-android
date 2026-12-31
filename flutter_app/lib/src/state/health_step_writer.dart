import 'dart:async';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import '../platform/native_bridge.dart';

/// Health Connect 步数写入器：批量写入、失败补写队列、授权状态与持久化开关。
/// 通过只读回调从引擎取步数 / 步频 / 本轮开始时间，不直接依赖引擎或界面。
class HealthStepWriter {
  HealthStepWriter({
    required this.totalSteps,
    required this.cadence,
    required this.runStartDate,
    this.onChanged,
  });

  final int Function() totalSteps;
  final double Function() cadence;
  final int Function() runStartDate;
  void Function()? onChanged;

  static const _kHealthWrite = 'position_simulator.health.writeSteps';

  SharedPreferences? _prefs;
  bool _disposed = false;

  /// 是否把模拟步数与步频写入 Health Connect（其他应用可读）。
  bool write = false;
  bool _writeConfigured = false;
  bool _autoEnablePending = false;
  int status = 1; // Health Connect SDK 状态：1 不可用 2 需更新 3 可用
  bool granted = false;
  int writtenSteps = 0;
  String? lastError;
  int _lastMs = 0;
  int _lastSteps = 0;
  bool _writing = false;
  int _session = 0;
  final List<({int steps, int startMs, int endMs, double cadence})> _pending = [];

  int get pendingSteps => _pending.fold(0, (sum, seg) => sum + seg.steps);

  void _notify() {
    if (!_disposed) onChanged?.call();
  }

  void load(SharedPreferences? p) {
    _prefs = p;
    try {
      _writeConfigured = p?.containsKey(_kHealthWrite) ?? false;
      write = p?.getBool(_kHealthWrite) ?? false;
    } catch (_) {}
  }

  Future<void> refreshState() async {
    try {
      final r = await NativeBridge.tryCall(
        'healthState',
        null,
        const Duration(seconds: 6),
      );
      if (_disposed || r is! Map) return;
      status = (r['status'] as num?)?.toInt() ?? 1;
      granted = r['granted'] == true;
      // 用户完成 Health Connect 授权后自动开启写入开关，避免“已授权但开关仍关闭”导致一步不写。
      if (granted &&
          !write &&
          (!_writeConfigured || _autoEnablePending)) {
        write = true;
        _writeConfigured = true;
        _autoEnablePending = false;
        _prefs?.setBool(_kHealthWrite, true);
      }
      if (granted) {
        if (lastError != null && lastError!.contains('权限')) {
          lastError = null;
        }
        if (_pending.isNotEmpty) {
          unawaited(retryPending());
        }
      }
      _notify();
    } catch (_) {}
  }

  /// 标记用户已发起授权请求：下次读到已授权时自动开启写入。
  void markPermissionRequested() {
    _autoEnablePending = true;
  }

  void setWrite(bool value) {
    write = value;
    _writeConfigured = true;
    _autoEnablePending = value;
    _prefs?.setBool(_kHealthWrite, value);
    _session++;
    _lastMs = DateTime.now().millisecondsSinceEpoch;
    _lastSteps = totalSteps();
    _writing = false;
    if (value && granted && _pending.isNotEmpty) {
      unawaited(retryPending());
    }
    _notify();
  }

  /// 重置步数时间窗起点；[resetWritten] 为 true 时同时清空本轮已写计数与错误。
  void resetAnchor({required bool resetWritten}) {
    _lastMs = DateTime.now().millisecondsSinceEpoch;
    _lastSteps = totalSteps();
    if (resetWritten) {
      writtenSteps = 0;
      lastError = null;
    }
  }

  /// 一轮模拟结束：冲刷尾段后开启新会话计数。
  Future<void> finishRun() async {
    await flush(force: true);
    _session++;
    _lastMs = 0;
    _lastSteps = 0;
    _writing = false;
  }

  /// 写入一条 10 步测试记录（含步频），用于验证 Health Connect 通道已真正打通。
  Future<Map<String, dynamic>> testWrite() async {
    if (!granted) {
      return {'ok': false, 'error': '请先授权 Health Connect 步数权限'};
    }
    final endMs = DateTime.now().millisecondsSinceEpoch;
    final startMs = endMs - 4000;
    final stepCadence = cadence().clamp(100.0, 260.0);
    final outcome = await _invokeWrite(
      steps: 10,
      startMs: startMs,
      endMs: endMs,
      cadence: stepCadence,
    );
    if (outcome.ok) {
      writtenSteps += 10;
      lastError = null;
      if (!write) {
        write = true;
        _writeConfigured = true;
        _prefs?.setBool(_kHealthWrite, true);
      }
      _notify();
      return {'ok': true, 'steps': 10, 'cadence': stepCadence};
    }
    lastError = outcome.error ?? '写入失败';
    _notify();
    return {'ok': false, 'error': lastError};
  }

  Future<({bool ok, String? error})> _invokeWrite({
    required int steps,
    required int startMs,
    required int endMs,
    required double cadence,
  }) async {
    final res = await NativeBridge.tryCall('healthWriteSteps', {
      'steps': steps,
      'startMs': startMs,
      'endMs': endMs,
      'cadence': cadence,
    }, const Duration(seconds: 15));
    if (res == true) return (ok: true, error: null);
    if (res is Map) {
      if (res['ok'] == true) return (ok: true, error: null);
      final err = res['error']?.toString();
      return (ok: false, error: (err == null || err.isEmpty) ? '写入失败' : err);
    }
    return (ok: false, error: '健康连接未响应');
  }

  void _enqueuePending(
    ({int steps, int startMs, int endMs, double cadence}) seg,
  ) {
    if (_pending.length >= 64) {
      final last = _pending.removeLast();
      _pending.add((
        steps: last.steps + seg.steps,
        startMs: last.startMs,
        endMs: seg.endMs,
        cadence: seg.cadence,
      ));
      return;
    }
    _pending.add(seg);
  }

  /// 切回前台或下次成功写入时补写此前因后台限制失败的 Health Connect 步数分段。
  Future<void> retryPending() async {
    if (!write || !granted || _writing || _disposed || _pending.isEmpty) {
      return;
    }
    _writing = true;
    var changed = false;
    try {
      while (_pending.isNotEmpty && !_disposed) {
        final seg = _pending.first;
        final outcome = await _invokeWrite(
          steps: seg.steps,
          startMs: seg.startMs,
          endMs: seg.endMs,
          cadence: seg.cadence,
        );
        if (_disposed) return;
        if (outcome.ok) {
          _pending.removeAt(0);
          writtenSteps += seg.steps;
          lastError = null;
          changed = true;
        } else {
          lastError = outcome.error;
          changed = true;
          break;
        }
      }
    } finally {
      _writing = false;
      if (changed && !_disposed) _notify();
    }
  }

  /// 批量写入 Health Connect（每 10 秒或满 20 步写一条含步频的记录，暂停/结束时强制冲刷）；
  /// 写入失败（如系统限制后台写入）时保留在待补写队列，回到前台后自动补写，不丢步数。
  Future<void> flush({required bool force}) async {
    if (!write || !granted || _writing || _disposed) return;
    final steps = totalSteps();
    final now = DateTime.now().millisecondsSinceEpoch;
    final runStart = runStartDate();
    if (_lastMs == 0) {
      if (force && steps > 0 && runStart > 0 && now > runStart) {
        _lastMs = runStart;
        _lastSteps = 0;
      } else {
        _lastMs = now;
        _lastSteps = steps;
        return;
      }
    }
    final delta = steps - _lastSteps;
    final elapsedMs = now - _lastMs;
    if (delta <= 0 || (!force && elapsedMs <= 0)) {
      if (force && _pending.isNotEmpty) {
        await retryPending();
      }
      return;
    }
    if (!force && delta < 20 && elapsedMs < 10000) return;
    final session = _session;
    final stepCadence = cadence();
    final int startMs = elapsedMs > 0
        ? _lastMs
        : now -
              math.max<int>(
                1000,
                (delta * 60000 / math.max(stepCadence, 60.0)).round(),
              );
    _lastMs = now;
    _lastSteps = steps;
    _writing = true;
    var ok = false;
    try {
      final outcome = await _invokeWrite(
        steps: delta,
        startMs: startMs,
        endMs: now,
        cadence: stepCadence,
      );
      if (_disposed || session != _session) return;
      if (outcome.ok) {
        ok = true;
        writtenSteps += delta;
        lastError = null;
      } else {
        lastError = outcome.error;
        _enqueuePending((
          steps: delta,
          startMs: startMs,
          endMs: now,
          cadence: stepCadence,
        ));
      }
      _notify();
    } finally {
      if (session == _session) {
        _writing = false;
      }
    }
    if (ok && _pending.isNotEmpty) {
      await retryPending();
    }
  }

  void dispose() {
    _disposed = true;
  }
}
