import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/src/state/health_step_writer.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.wayspace/native');

  late List<Map<String, dynamic>> writes;
  Future<dynamic> Function(MethodCall call)? writeHandler;

  void mockNative({bool granted = true}) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'healthState':
              return {'status': 3, 'granted': granted};
            case 'healthWriteSteps':
              final args = Map<String, dynamic>.from(call.arguments as Map);
              if (writeHandler != null) {
                final custom = await writeHandler!(call);
                if (custom != null) return custom;
              }
              writes.add(args);
              return {'ok': true, 'steps': args['steps']};
            default:
              return true;
          }
        });
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    writes = [];
    writeHandler = null;
    mockNative();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<(HealthStepWriter, SharedPreferences)> makeWriter({
    int Function()? steps,
    int Function()? runStart,
    bool granted = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    var total = 0;
    final writer = HealthStepWriter(
      totalSteps: steps ?? () => total,
      cadence: () => 150.0,
      runStartDate: runStart ?? () => 1000,
    );
    writer.load(prefs);
    writer.setWrite(true);
    await writer.refreshState();
    // 让 setWrite 排入队列的锚点重置先落地。
    await writer.resetAnchor(resetWritten: true);
    return (writer, prefs);
  }

  test('force flush waits for the in-flight write and then writes the tail (stop/pause does not lose steps)', () async {
    var steps = 0;
    final (writer, _) = await makeWriter(steps: () => steps);
    final gate = Completer<void>();
    var gateNext = true;
    writeHandler = (call) async {
      final args = Map<String, dynamic>.from(call.arguments as Map);
      if (gateNext) {
        gateNext = false;
        await gate.future;
        writes.add(args);
        return {'ok': true, 'steps': args['steps']};
      }
      return null; // 后续写入走默认成功分支
    };

    steps = 25;
    final first = writer.flush(force: false); // 满 20 步立即写入，被 gate 卡住
    await Future<void>.delayed(Duration.zero);
    expect(writes, isEmpty);

    steps = 40; // 在途写入期间又产生 15 步尾段
    final finish = writer.finishRun(); // 必须等待在途写入并继续冲刷尾段
    await Future<void>.delayed(Duration.zero);
    gate.complete();
    await Future.wait([first, finish]);

    expect(writes, hasLength(2));
    expect(writes[0]['steps'], 25);
    expect(writes[1]['steps'], 15);
    expect(writer.writtenSteps, 40);
    expect(writer.pendingSteps, 0);
    // 每段都带有确定性 clientRecordId，供 Health Connect 做幂等覆盖。
    for (final w in writes) {
      expect(w['clientRecordId'], isA<String>());
      expect(w['clientRecordId'], startsWith('wayspace-steps-'));
    }
    writer.dispose();
  });

  test('pause-resume-stop while a write is in flight writes each step segment exactly once', () async {
    var steps = 0;
    final (writer, _) = await makeWriter(steps: () => steps);
    final gate = Completer<void>();
    var gated = true;
    writeHandler = (call) async {
      final args = Map<String, dynamic>.from(call.arguments as Map);
      if (gated) {
        gated = false;
        await gate.future;
      }
      writes.add(args);
      return {'ok': true, 'steps': args['steps']};
    };

    steps = 10;
    final pauseFlush = writer.flush(force: true); // 暂停：写入 10 步（在途）
    await Future<void>.delayed(Duration.zero);
    // 继续：锚点重置排入队列并捕获当前 10 步。
    final resumeReset = writer.resetAnchor(resetWritten: false);
    steps = 25; // 继续后又走 15 步
    final stopFlush = writer.finishRun(); // 停止：冲刷尾段 15 步
    gate.complete();
    await Future.wait([pauseFlush, resumeReset, stopFlush]);

    expect(writes.map((w) => w['steps']).toList(), [10, 15]);
    expect(writer.writtenSteps, 25);
    expect(writer.pendingSteps, 0);
    writer.dispose();
  });

  test('failed in-flight write is queued (not dropped), persisted across process restart, and retried idempotently', () async {
    var steps = 0;
    final (writer, prefs) = await makeWriter(steps: () => steps);
    final gate = Completer<void>();
    writeHandler = (call) async {
      await gate.future;
      return {'ok': false, 'error': '系统限制后台写入健康连接，回到前台后自动补写'};
    };

    steps = 30;
    final first = writer.flush(force: false);
    await Future<void>.delayed(Duration.zero);
    steps = 45;
    // 写入在途时停止：排队的强制冲刷会继续尝试尾段（这里同样失败），但两段都进入持久化队列。
    final finish = writer.finishRun();
    gate.complete();
    await Future.wait([first, finish]);

    expect(writer.pendingSteps, 45);
    expect(writer.writtenSteps, 0);
    expect(writer.lastError, contains('后台写入'));
    final persisted = prefs.getString('position_simulator.health.pending.v1');
    expect(persisted, isNotNull);
    final decoded = jsonDecode(persisted!) as List;
    expect(decoded, hasLength(2));
    final firstRecordId =
        '${(decoded.first as Map)['startMs']}-${(decoded.first as Map)['endMs']}';

    // 模拟进程被回收：新实例只从磁盘恢复待补写队列，不依赖内存态。
    writer.dispose();
    writeHandler = null;
    writes.clear();
    final restored = HealthStepWriter(
      totalSteps: () => 0,
      cadence: () => 150.0,
      runStartDate: () => 0,
    );
    restored.load(prefs);
    expect(restored.pendingSteps, 45);
    restored.setWrite(true);
    await restored.refreshState();
    // refreshState 检测到已授权且有待补写队列，会自动发起补写。
    await Future<void>.delayed(const Duration(milliseconds: 20));
    if (restored.pendingSteps > 0) await restored.retryPending();
    expect(restored.pendingSteps, 0);
    expect(writes, hasLength(2));
    expect(writes[0]['steps'], 30);
    expect(writes[1]['steps'], 15);
    // 超时/失败重试沿用同一 clientRecordId：即使上次写入其实已落库也只是幂等覆盖。
    expect(writes[0]['clientRecordId'], 'wayspace-steps-$firstRecordId');
    // 旧会话的补写不计入新实例的“本次已写入”统计。
    expect(restored.writtenSteps, 0);
    restored.dispose();
  });

  test(
    'disabling the write switch stops retrying the remaining pending queue',
    () async {
      var steps = 0;
      final (writer, _) = await makeWriter(steps: () => steps);
      // 先制造两条确定失败的待补写分段。
      writeHandler = (call) async => {'ok': false, 'error': '后台写入受限'};
      steps = 25;
      await writer.flush(force: false);
      steps = 50;
      await writer.flush(force: false);
      expect(writer.pendingSteps, 50);

      // 第一条补写成功前用户关闭写入开关：剩余的 25 步不得继续写入。
      final gate = Completer<void>();
      var calls = 0;
      writeHandler = (call) async {
        calls++;
        final args = Map<String, dynamic>.from(call.arguments as Map);
        await gate.future;
        writes.add(args);
        return {'ok': true, 'steps': args['steps']};
      };
      final retry = writer.retryPending();
      await Future<void>.delayed(Duration.zero);
      writer.setWrite(false);
      gate.complete();
      await retry;
      expect(calls, 1);
      expect(writes, hasLength(1));
      expect(writes.single['steps'], 25);
      expect(writer.pendingSteps, 25);
      writer.dispose();
    },
  );

  test('revoking Health Connect permission queues the tail and pending retries after re-grant', () async {
    var steps = 0;
    final (writer, _) = await makeWriter(steps: () => steps);
    // 权限被撤回。
    mockNative(granted: false);
    await writer.refreshState();
    steps = 18;
    await writer.finishRun();
    expect(writer.pendingSteps, 18);
    expect(writes, isEmpty);

    // 重新授权后自动补写。
    mockNative(granted: true);
    await writer.refreshState();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    if (writer.pendingSteps > 0) await writer.retryPending();
    expect(writer.pendingSteps, 0);
    expect(writes, hasLength(1));
    expect(writes.single['steps'], 18);
    writer.dispose();
  });

  test('test write does not silently enable the persisted write switch or inflate run stats', () async {
    final prefs = await SharedPreferences.getInstance();
    final writer = HealthStepWriter(
      totalSteps: () => 0,
      cadence: () => 150.0,
      runStartDate: () => 0,
    );
    writer.load(prefs);
    writer.setWrite(false);
    await writer.refreshState(); // granted=true，用户明确关闭过开关 → 不应自动开启
    expect(writer.write, isFalse);

    final res = await writer.testWrite();
    expect(res['ok'], isTrue);
    expect(writes, hasLength(1));
    expect(writes.single['steps'], 10);
    expect(writer.write, isFalse);
    expect(prefs.getBool('position_simulator.health.writeSteps'), isFalse);
    expect(writer.writtenSteps, 0);
    writer.dispose();
  });

  test('pending segments from the previous run do not count into a new run written stats', () async {
    var steps = 0;
    var runStart = 1000;
    final (writer, _) = await makeWriter(
      steps: () => steps,
      runStart: () => runStart,
    );
    writeHandler = (call) async => {'ok': false, 'error': '后台写入受限'};
    steps = 25;
    await writer.flush(force: false);
    expect(writer.pendingSteps, 25);

    // 新一轮开始：重置统计；随后补写上一轮的 pending 成功，不应计入本轮。
    writeHandler = null;
    steps = 0;
    runStart = 5000;
    await writer.resetAnchor(resetWritten: true);
    await writer.retryPending();
    expect(writer.pendingSteps, 0);
    expect(writes, hasLength(1));
    expect(writes.single['steps'], 25);
    expect(writer.writtenSteps, 0);
    writer.dispose();
  });
}
