import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import '../platform/native_bridge.dart';

/// 待补写的步数分段：携带所属运行的起始时间戳，避免不同运行会话之间的统计污染。
typedef _PendingSegment = ({
  int steps,
  int startMs,
  int endMs,
  double cadence,
  int runId,
  bool uncertain,
});

typedef _WriteOutcome = ({bool ok, String? error, bool uncertain});

/// 冲刷请求在调用时刻捕获的快照：排队执行时仍按调用时刻的步数与时间计算分段，
/// 避免暂停→继续等快速操作把后续步数重复写入或漏写。
typedef _FlushSnapshot = ({
  int steps,
  int now,
  int runStart,
  double cadence,
  int runId,
});

/// Health Connect 步数写入器：批量写入、失败补写队列、授权状态与持久化开关。
/// 通过只读回调从引擎取步数 / 步频 / 本轮开始时间，不直接依赖引擎或界面。
///
/// 可靠性要点：
/// - 所有 Health Connect 写入经由 `_writeChain` 串行执行，禁止并发写入或并发修改队列；
/// - 暂停 / 结束（force）会等待在途写入完成后继续冲刷尾段，避免“写入中点击停止”丢步；
/// - 待补写队列持久化到 SharedPreferences，进程被回收后仍可在下次启动补写；
/// - 每条记录带确定性的 `clientRecordId`，超时后补写是幂等的，不会产生重复步数；
/// - 统计只计入当前（或刚结束的）运行会话，旧会话的待补写不污染新的运行统计。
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
  static const _kPending = 'position_simulator.health.pending.v1';
  static const int _maxPending = 64;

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

  /// 当前（或刚刚结束的）运行会话 id；只统计该会话产生的写入，避免跨会话污染。
  int _countedRunId = 0;

  final List<_PendingSegment> _pending = [];
  Future<void> _writeChain = Future<void>.value();
  int _scheduledFlushes = 0;
  bool _retryScheduled = false;

  int get pendingSteps => _pending.fold(0, (sum, seg) => sum + seg.steps);

  void _notify() {
    if (!_disposed) onChanged?.call();
  }

  void load(SharedPreferences? p) {
    _prefs = p;
    try {
      _writeConfigured = p?.containsKey(_kHealthWrite) ?? false;
      write = p?.getBool(_kHealthWrite) ?? false;
      _restorePending();
    } catch (_) {}
  }

  void _restorePending() {
    final raw = _prefs?.getString(_kPending);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      for (final item in decoded) {
        if (item is! Map) continue;
        final steps = (item['steps'] as num?)?.toInt() ?? 0;
        final startMs = (item['startMs'] as num?)?.toInt() ?? 0;
        final endMs = (item['endMs'] as num?)?.toInt() ?? 0;
        final cadenceValue = (item['cadence'] as num?)?.toDouble() ?? 0.0;
        if (steps <= 0 || endMs <= startMs) continue;
        _pending.add((
          steps: steps,
          startMs: startMs,
          endMs: endMs,
          cadence: cadenceValue.isFinite ? cadenceValue : 0.0,
          runId: (item['runId'] as num?)?.toInt() ?? 0,
          uncertain: item['uncertain'] == true,
        ));
      }
    } catch (_) {
      // 损坏的待补写队列不阻塞启动；后续写入会重新建立队列。
    }
  }

  Future<void> _persistPending() async {
    final p = _prefs;
    if (p == null) return;
    try {
      if (_pending.isEmpty) {
        await p.remove(_kPending);
      } else {
        await p.setString(
          _kPending,
          jsonEncode([
            for (final s in _pending)
              {
                'steps': s.steps,
                'startMs': s.startMs,
                'endMs': s.endMs,
                'cadence': s.cadence,
                'runId': s.runId,
                'uncertain': s.uncertain,
              },
          ]),
        );
      }
    } catch (_) {
      // 持久化失败不影响本次内存中的补写队列。
    }
  }

  Future<T> _withLock<T>(Future<T> Function() action) {
    final result = _writeChain.then((_) => action());
    _writeChain = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  int _currentRunId() {
    if (_countedRunId != 0) return _countedRunId;
    final start = runStartDate();
    return start > 0 ? start : 0;
  }

  bool _countsForThisRun(int runId) => runId != 0 && runId == _countedRunId;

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
      if (granted && !write && (!_writeConfigured || _autoEnablePending)) {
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
    // 锚点重置排入写入队列，但基线按调用时刻捕获：若此前还有在途写入/强制冲刷，
    // 不会覆盖尚未写入的尾段，也不会把之后新产生的步数并入旧时间窗。
    final now = DateTime.now().millisecondsSinceEpoch;
    final steps = totalSteps();
    unawaited(
      _withLock(() async {
        _lastMs = now;
        _lastSteps = steps;
      }),
    );
    if (value && granted && _pending.isNotEmpty) {
      unawaited(retryPending());
    }
    _notify();
  }

  /// 重置步数时间窗起点；[resetWritten] 为 true 时清空本轮已写计数与错误，并把统计归属切到新的运行会话。
  /// 重置排入写入队列，保证暂停时的强制冲刷先于恢复后的锚点重置完成，不丢尾段。
  Future<void> resetAnchor({required bool resetWritten}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final steps = totalSteps();
    final runId = runStartDate();
    return _withLock(() async {
      if (_disposed) return;
      _lastMs = now;
      _lastSteps = steps;
      if (resetWritten) {
        _countedRunId = runId;
        writtenSteps = 0;
        lastError = null;
      }
    });
  }

  /// 一轮模拟结束：等待在途写入并冲刷尾段后，再开始新的时间窗计数。
  Future<void> finishRun() async {
    if (write && !granted && !_disposed) {
      // 权限被撤回期间结束：把尚未写入的尾段保留在持久化队列，重新授权后自动补写。
      final steps = totalSteps();
      final delta = _lastMs == 0 ? steps : steps - _lastSteps;
      if (delta > 0) {
        final now = DateTime.now().millisecondsSinceEpoch;
        final runStart = runStartDate();
        final startMs = _lastMs > 0 && _lastMs < now
            ? _lastMs
            : (runStart > 0 && runStart < now ? runStart : now - 1000);
        final stepCadence = cadence();
        final runId = _currentRunId();
        await _withLock(
          () => _enqueuePending((
            steps: delta,
            startMs: startMs,
            endMs: now,
            cadence: stepCadence,
            runId: runId,
            uncertain: false,
          )),
        );
      }
    }
    await flush(force: true);
    // 保留 _countedRunId：结束后才补写成功的本轮待补写步数仍计入本轮“已写入”统计。
    _lastMs = 0;
    _lastSteps = 0;
  }

  /// 写入一条 10 步测试记录（含步频），用于验证 Health Connect 通道已真正打通。
  /// 测试写入只写入这一条记录，不修改用户写入开关，也不计入“本次已写入”统计。
  Future<Map<String, dynamic>> testWrite() async {
    if (!granted) {
      return {'ok': false, 'error': '请先授权 Health Connect 步数权限'};
    }
    final endMs = DateTime.now().millisecondsSinceEpoch;
    final startMs = endMs - 4000;
    final stepCadence = cadence().clamp(100.0, 260.0);
    final outcome = await _withLock(
      () => _invokeWrite(
        steps: 10,
        startMs: startMs,
        endMs: endMs,
        cadence: stepCadence,
      ),
    );
    if (outcome.ok) {
      lastError = null;
      _notify();
      return {'ok': true, 'steps': 10, 'cadence': stepCadence};
    }
    lastError = outcome.error ?? '写入失败';
    _notify();
    return {'ok': false, 'error': lastError};
  }

  /// 确定性 clientRecordId：同一时间窗超时重写会被 Health Connect 视为同一条记录（幂等）。
  static String recordIdFor(int startMs, int endMs) =>
      'wayspace-steps-$startMs-$endMs';

  Future<_WriteOutcome> _invokeWrite({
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
      'clientRecordId': recordIdFor(startMs, endMs),
    }, const Duration(seconds: 15));
    if (res == true) return (ok: true, error: null, uncertain: false);
    if (res is Map) {
      if (res['ok'] == true) return (ok: true, error: null, uncertain: false);
      final err = res['error']?.toString();
      return (
        ok: false,
        error: (err == null || err.isEmpty) ? '写入失败' : err,
        uncertain: false,
      );
    }
    // 超时/无响应：原生写入可能已经完成，标记为不确定并在补写时复用同一 clientRecordId。
    return (ok: false, error: '健康连接未响应', uncertain: true);
  }

  Future<void> _enqueuePending(_PendingSegment seg) async {
    if (_pending.length >= _maxPending) {
      // 队列过长时合并最早两条“确定失败”的分段；结果不确定的分段保持独立，等待幂等补写。
      for (var i = 0; i + 1 < _pending.length; i++) {
        final a = _pending[i];
        final b = _pending[i + 1];
        if (!a.uncertain && !b.uncertain) {
          _pending.removeAt(i + 1);
          _pending[i] = (
            steps: a.steps + b.steps,
            startMs: a.startMs,
            endMs: b.endMs,
            cadence: b.cadence,
            runId: a.runId == b.runId ? a.runId : 0,
            uncertain: false,
          );
          break;
        }
      }
    }
    _pending.add(seg);
    await _persistPending();
  }

  /// 切回前台或下次成功写入时补写此前因后台限制失败的 Health Connect 步数分段。
  Future<void> retryPending() async {
    if (_disposed || !write || !granted || _pending.isEmpty) return;
    if (_retryScheduled) return;
    _retryScheduled = true;
    try {
      await _withLock(_retryPendingNow);
    } finally {
      _retryScheduled = false;
    }
  }

  Future<void> _retryPendingNow() async {
    if (_disposed || !write || !granted || _pending.isEmpty) return;
    var changed = false;
    // 每次重试前重新确认开关与授权：用户关闭写入或撤回权限后不再继续写入剩余分段。
    while (_pending.isNotEmpty && write && granted && !_disposed) {
      final seg = _pending.first;
      final outcome = await _invokeWrite(
        steps: seg.steps,
        startMs: seg.startMs,
        endMs: seg.endMs,
        cadence: seg.cadence,
      );
      if (outcome.ok) {
        if (_pending.isNotEmpty) _pending.removeAt(0);
        await _persistPending();
        if (_countsForThisRun(seg.runId)) writtenSteps += seg.steps;
        lastError = null;
        changed = true;
      } else {
        lastError = outcome.error;
        changed = true;
        break;
      }
    }
    if (changed && !_disposed) _notify();
  }

  /// 批量写入 Health Connect（每 10 秒或满 20 步写一条含步频的记录，暂停/结束时强制冲刷）；
  /// 写入失败（如系统限制后台写入）时保留在持久化的待补写队列，回到前台后自动补写，不丢步数。
  Future<void> flush({required bool force}) async {
    if (_disposed || !write || !granted) return;
    // 周期性冲刷在已有任务排队时直接合并；强制冲刷（暂停/结束）必须排队等待前序写入完成，
    // 否则在途写入会吞掉最后一段步数或与新一轮写入并发。
    if (!force && _scheduledFlushes > 0) return;
    final snapshot = (
      steps: totalSteps(),
      now: DateTime.now().millisecondsSinceEpoch,
      runStart: runStartDate(),
      cadence: cadence(),
      runId: _currentRunId(),
    );
    _scheduledFlushes++;
    try {
      await _withLock(() => _flushNow(force: force, snapshot: snapshot));
    } finally {
      _scheduledFlushes--;
    }
  }

  Future<void> _flushNow({
    required bool force,
    required _FlushSnapshot snapshot,
  }) async {
    if (_disposed || !write || !granted) return;
    final steps = snapshot.steps;
    final now = snapshot.now;
    final runStart = snapshot.runStart;
    if (_lastMs == 0) {
      if (force && steps > 0 && runStart > 0 && now > runStart) {
        _lastMs = runStart;
        _lastSteps = 0;
        if (_countedRunId == 0) _countedRunId = runStart;
      } else {
        _lastMs = now;
        _lastSteps = steps;
        if (force && _pending.isNotEmpty) await _retryPendingNow();
        return;
      }
    }
    final delta = steps - _lastSteps;
    final elapsedMs = now - _lastMs;
    if (delta <= 0) {
      if (force && _pending.isNotEmpty) await _retryPendingNow();
      return;
    }
    if (!force && delta < 20 && elapsedMs < 10000) return;
    final stepCadence = snapshot.cadence;
    final int startMs = elapsedMs > 0
        ? _lastMs
        : now -
              math.max<int>(
                1000,
                (delta * 60000 / math.max(stepCadence, 60.0)).round(),
              );
    final runId = snapshot.runId;
    _lastMs = now;
    _lastSteps = steps;
    final outcome = await _invokeWrite(
      steps: delta,
      startMs: startMs,
      endMs: now,
      cadence: stepCadence,
    );
    // 即使期间已被 dispose（App 退出），也要把结果落到内存/持久化队列，避免进程回收丢步。
    if (outcome.ok) {
      if (_countsForThisRun(runId)) writtenSteps += delta;
      lastError = null;
    } else {
      lastError = outcome.error;
      await _enqueuePending((
        steps: delta,
        startMs: startMs,
        endMs: now,
        cadence: stepCadence,
        runId: runId,
        uncertain: outcome.uncertain,
      ));
    }
    if (_disposed) return;
    _notify();
    if (outcome.ok && _pending.isNotEmpty) {
      await _retryPendingNow();
    }
  }

  void dispose() {
    _disposed = true;
  }
}
