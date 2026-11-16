// P4-4 覆盖补齐：刷新调度器（C-11 的运行时）分支。
//
// 这里只测「什么时候刷」，不测「怎么刷」（回调注入，零网络）。
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/state/scheduler.dart';

/// 记录调用次数与 force 参数的假回调。
class _Recorder {
  int calls = 0;
  final List<bool> forces = <bool>[];

  Future<void> call({bool force = true}) async {
    calls++;
    forces.add(force);
  }
}

void main() {
  test('定时器按设置间隔触发', () {
    fakeAsync((FakeAsync async) {
      final recorder = _Recorder();
      final scheduler = RefreshScheduler(
        refresh: recorder.call,
        intervalMinutes: 15,
      );
      scheduler.start();
      addTearDown(scheduler.dispose);

      async.elapse(const Duration(minutes: 14, seconds: 59));
      expect(recorder.calls, 0);

      async.elapse(const Duration(seconds: 1));
      expect(recorder.calls, 1);

      async.elapse(const Duration(minutes: 15));
      expect(recorder.calls, 2);
      expect(recorder.forces, everyElement(isTrue));

      scheduler.dispose();
    });
  });

  test('改间隔会重启定时器（30 分钟档下一次在 30 分钟后）', () {
    fakeAsync((FakeAsync async) {
      final recorder = _Recorder();
      final scheduler = RefreshScheduler(
        refresh: recorder.call,
        intervalMinutes: 15,
      );
      scheduler.start();
      addTearDown(scheduler.dispose);

      async.elapse(const Duration(minutes: 5));
      scheduler.setIntervalMinutes(30);
      // 重启后从此刻重新计时：再过 25 分钟不应该响。
      async.elapse(const Duration(minutes: 25));
      expect(recorder.calls, 0);

      async.elapse(const Duration(minutes: 5));
      expect(recorder.calls, 1);

      scheduler.dispose();
    });
  });

  test('进入后台取消定时器，不发新请求', () {
    fakeAsync((FakeAsync async) {
      final recorder = _Recorder();
      final scheduler = RefreshScheduler(
        refresh: recorder.call,
        intervalMinutes: 15,
      );
      scheduler.start();
      addTearDown(scheduler.dispose);

      scheduler.onBackground();
      async.elapse(const Duration(hours: 2));
      expect(recorder.calls, 0);
      expect(scheduler.isRunning, isFalse);

      scheduler.dispose();
    });
  });

  test('前台恢复：age > TTL 才刷，然后重新开始计时', () {
    fakeAsync((FakeAsync async) {
      final recorder = _Recorder();
      final scheduler = RefreshScheduler(
        refresh: recorder.call,
        intervalMinutes: 15,
      );
      addTearDown(scheduler.dispose);

      scheduler.onBackground();
      // 未过期：不刷，但定时器要恢复。
      scheduler.onForegroundResume(ageSeconds: 60, ttlSeconds: 600);
      async.flushMicrotasks();
      expect(recorder.calls, 0);
      expect(scheduler.isRunning, isTrue);

      async.elapse(const Duration(minutes: 15));
      expect(recorder.calls, 1);

      // 过期：立即刷一次。
      scheduler.onForegroundResume(ageSeconds: 3600, ttlSeconds: 600);
      async.flushMicrotasks();
      expect(recorder.calls, 2);

      scheduler.dispose();
    });
  });

  test('低电量：间隔 ×2（15 → 30）', () {
    fakeAsync((FakeAsync async) {
      final recorder = _Recorder();
      final scheduler = RefreshScheduler(
        refresh: recorder.call,
        intervalMinutes: 15,
      );
      scheduler.start();
      addTearDown(scheduler.dispose);

      scheduler.setPowerSave(true);
      expect(scheduler.intervalMinutes, 30);

      async.elapse(const Duration(minutes: 29));
      expect(recorder.calls, 0);
      async.elapse(const Duration(minutes: 1));
      expect(recorder.calls, 1);

      // 关掉低电量：回到 15 分钟。
      scheduler.setPowerSave(false);
      expect(scheduler.intervalMinutes, 15);

      scheduler.dispose();
    });
  });

  test('成本降频：倍数 1/2/4 与间隔联动，且有上限钳制', () {
    fakeAsync((FakeAsync async) {
      final recorder = _Recorder();
      final scheduler = RefreshScheduler(
        refresh: recorder.call,
        intervalMinutes: 60,
      );
      scheduler.start();
      addTearDown(scheduler.dispose);

      expect(scheduler.intervalMinutes, 60);
      scheduler.setCostFactor(2);
      expect(scheduler.intervalMinutes, 120);
      scheduler.setCostFactor(4);
      expect(scheduler.intervalMinutes, 240);

      // 非法倍数回落到 1，不能把间隔调成 0/负数。
      scheduler.setCostFactor(0);
      expect(scheduler.intervalMinutes, 60);

      async.elapse(const Duration(minutes: 60));
      expect(recorder.calls, 1);

      scheduler.dispose();
    });
  });

  test('dispose 后不再触发', () {
    fakeAsync((FakeAsync async) {
      final recorder = _Recorder();
      final scheduler = RefreshScheduler(
        refresh: recorder.call,
        intervalMinutes: 15,
      );
      scheduler.start();
      scheduler.dispose();

      async.elapse(const Duration(hours: 1));
      expect(recorder.calls, 0);
    });
  });

  test('连续失败时探测延迟递增并封顶 5 分钟（首次失败仍 30s）', () {
    final scheduler = RefreshScheduler(
      refresh: _Recorder().call,
      intervalMinutes: 15,
    );
    addTearDown(scheduler.dispose);

    final delays = <int>[];
    for (var i = 0; i < 7; i++) {
      delays.add(scheduler.nextProbeDelay.inSeconds);
      scheduler.noteFailure();
    }
    // failures=0 → 30s；1 次失败仍 30s（保持原节奏）；之后 60/120/240/300 封顶。
    expect(delays, <int>[30, 30, 60, 120, 240, 300, 300]);

    scheduler.noteSuccess();
    expect(scheduler.nextProbeDelay.inSeconds, 30);
  });
}
