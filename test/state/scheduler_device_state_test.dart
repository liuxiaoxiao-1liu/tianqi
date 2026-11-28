// 1.5.0：C-11 的两条「纯函数就绪、生产无数据源」的策略。
//
// 背景（2026-11-26 审查）：`effectiveIntervalMinutes` 与 `onNetworkRecovered`
// 一直存在且有单测，但 `setPowerSave` / `onNetworkRecovered` 在 `lib/` 里
// **零调用者**——因为 connectivity_plus 在 1.2.1 被移除，之后没人读系统状态。
// 这组测试锁住「接上以后真的按策略走」。
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/data/device/device_state.dart';
import 'package:tianqi/state/scheduler.dart';

/// 可编排的设备状态源：测试里按需要返回省电/离线。
class _FakeDeviceState implements DeviceStateSource {
  _FakeDeviceState({
    this.powerSave = false,
    this.online = true,
  });

  bool powerSave;
  bool online;
  int reads = 0;

  @override
  Future<DeviceState> read() async {
    reads++;
    return DeviceState(powerSave: powerSave, networkConnected: online, sdkInt: 36);
  }
}

class _Recorder {
  int calls = 0;
  final List<bool> forces = <bool>[];

  Future<void> call({bool force = true}) async {
    calls++;
    forces.add(force);
  }
}

void main() {
  group('1.5.0 省电模式：省电时间隔 ×2', () {
    test('省电模式下 15 分钟档变成 30 分钟，且真的按 30 分钟才刷', () {
      fakeAsync((FakeAsync async) {
        final recorder = _Recorder();
        final device = _FakeDeviceState(powerSave: true);
        final scheduler = RefreshScheduler(
          refresh: recorder.call,
          intervalMinutes: 15,
          deviceState: device,
        );
        addTearDown(scheduler.dispose);

        // 先同步一次设备状态（生产中由前台恢复/定时器触发）。
        scheduler.onForegroundResume(ageSeconds: 0, ttlSeconds: 600);
        async.flushMicrotasks();
        expect(scheduler.intervalMinutes, 30, reason: '省电间隔应为 15 × 2');

        recorder.calls = 0;
        async.elapse(const Duration(minutes: 29));
        expect(recorder.calls, 0, reason: '29 分钟不该刷');
        async.elapse(const Duration(minutes: 1));
        expect(recorder.calls, 1, reason: '满 30 分钟应刷一次');

        scheduler.dispose();
      });
    });

    test('省电关闭后回到原始间隔', () {
      fakeAsync((FakeAsync async) {
        final recorder = _Recorder();
        final device = _FakeDeviceState(powerSave: true);
        final scheduler = RefreshScheduler(
          refresh: recorder.call,
          intervalMinutes: 15,
          deviceState: device,
        );
        addTearDown(scheduler.dispose);

        scheduler.onForegroundResume(ageSeconds: 0, ttlSeconds: 600);
        async.flushMicrotasks();
        expect(scheduler.intervalMinutes, 30);

        device.powerSave = false;
        scheduler.onForegroundResume(ageSeconds: 0, ttlSeconds: 600);
        async.flushMicrotasks();
        expect(scheduler.intervalMinutes, 15);

        scheduler.dispose();
      });
    });
  });

  group('1.5.0 网络恢复：从离线变在线时补一次强制刷新', () {
    test('离线 → 在线 触发一次 force 刷新', () {
      fakeAsync((FakeAsync async) {
        final recorder = _Recorder();
        final device = _FakeDeviceState(online: false);
        final scheduler = RefreshScheduler(
          refresh: recorder.call,
          intervalMinutes: 15,
          deviceState: device,
        );
        addTearDown(scheduler.dispose);

        // 第一次回前台：建立「离线」基线（age=0 不该刷新）。
        scheduler.onForegroundResume(ageSeconds: 0, ttlSeconds: 600);
        async.flushMicrotasks();
        expect(recorder.calls, 0);

        // 恢复网络后回前台：应有一次强制刷新。
        device.online = true;
        scheduler.onForegroundResume(ageSeconds: 0, ttlSeconds: 600);
        async.flushMicrotasks();

        expect(recorder.calls, 1, reason: '网络恢复应补一次刷新');
        expect(recorder.forces.first, isTrue, reason: '恢复刷新必须是 force');

        scheduler.dispose();
      });
    });

    test('一直是离线不会反复强制刷新（不刷屏）', () {
      fakeAsync((FakeAsync async) {
        final recorder = _Recorder();
        final device = _FakeDeviceState(online: false);
        final scheduler = RefreshScheduler(
          refresh: recorder.call,
          intervalMinutes: 15,
          deviceState: device,
        );
        addTearDown(scheduler.dispose);

        for (var i = 0; i < 3; i++) {
          scheduler.onForegroundResume(ageSeconds: 0, ttlSeconds: 600);
          async.flushMicrotasks();
        }
        expect(recorder.calls, 0, reason: '一直离线不该触发恢复刷新');

        scheduler.dispose();
      });
    });

    test('一直在线也不会每次都强制刷新（只按 TTL 判定）', () {
      fakeAsync((FakeAsync async) {
        final recorder = _Recorder();
        final device = _FakeDeviceState(online: true);
        final scheduler = RefreshScheduler(
          refresh: recorder.call,
          intervalMinutes: 15,
          deviceState: device,
        );
        addTearDown(scheduler.dispose);

        // age=100 < ttl=600，且网络一直在线 → 不该刷。
        scheduler.onForegroundResume(ageSeconds: 100, ttlSeconds: 600);
        async.flushMicrotasks();
        expect(recorder.calls, 0);

        scheduler.dispose();
      });
    });
  });

  group('1.5.0 不注入设备状态源时行为不变', () {
    test('deviceState 为 null：不读平台通道，按固定间隔走', () {
      fakeAsync((FakeAsync async) {
        final recorder = _Recorder();
        final scheduler = RefreshScheduler(
          refresh: recorder.call,
          intervalMinutes: 15,
        );
        addTearDown(scheduler.dispose);

        scheduler.start();
        async.elapse(const Duration(minutes: 15));
        expect(recorder.calls, 1);
        expect(scheduler.intervalMinutes, 15);

        scheduler.dispose();
      });
    });
  });
}
