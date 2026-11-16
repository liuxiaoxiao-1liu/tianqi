// C-11 刷新调度与网络恢复（04 §C-11）。
//
// 断言：六种触发、低电量间隔翻倍、后台不发请求、探测 30/60/120/300（上限 300）。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/policy/c11_schedule.dart';

void main() {
  group('C-11 六种触发', () {
    test('下拉刷新：总是 force=true（跳过 TTL）', () {
      final d = decideRefresh(trigger: RefreshTrigger.pullToRefresh, ageSeconds: 0, ttlSeconds: 600);
      expect(d.shouldFetch, isTrue);
      expect(d.force, isTrue);
    });

    test('首启：force 刷新', () {
      final d = decideRefresh(trigger: RefreshTrigger.firstLaunch, ageSeconds: 0, ttlSeconds: 600);
      expect(d.shouldFetch, isTrue);
      expect(d.force, isTrue);
    });

    test('前台恢复：age > TTL 才刷', () {
      expect(
        decideRefresh(trigger: RefreshTrigger.foregroundResume, ageSeconds: 601, ttlSeconds: 600)
            .shouldFetch,
        isTrue,
      );
      expect(
        decideRefresh(trigger: RefreshTrigger.foregroundResume, ageSeconds: 600, ttlSeconds: 600)
            .shouldFetch,
        isFalse,
      );
      expect(
        decideRefresh(trigger: RefreshTrigger.foregroundResume, ageSeconds: 0, ttlSeconds: 600)
            .shouldFetch,
        isFalse,
      );
    });

    test('定时（前台）：只刷 current + minutely', () {
      final d = decideRefresh(trigger: RefreshTrigger.timer, ageSeconds: 0, ttlSeconds: 600);
      expect(d.shouldFetch, isTrue);
      expect(d.onlyCurrentAndMinutely, isTrue);
    });

    test('定时（后台）：不发起请求', () {
      final d = decideRefresh(
        trigger: RefreshTrigger.timer,
        ageSeconds: 99999,
        ttlSeconds: 600,
        isForeground: false,
      );
      expect(d.shouldFetch, isFalse);
      expect(d.onlyCurrentAndMinutely, isFalse);
    });

    test('网络恢复：force 刷新（只重试失败 key 由回调内处理）', () {
      final d = decideRefresh(trigger: RefreshTrigger.networkRecovered, ageSeconds: 0, ttlSeconds: 600);
      expect(d.shouldFetch, isTrue);
      expect(d.force, isTrue);
    });

    test('切城：刷新但不 force', () {
      final d = decideRefresh(trigger: RefreshTrigger.citySwitch, ageSeconds: 0, ttlSeconds: 600);
      expect(d.shouldFetch, isTrue);
      expect(d.force, isFalse);
    });
  });

  group('C-11 低电量', () {
    test('有效间隔 = 设置项 × 2（15 → 30）', () {
      expect(effectiveIntervalMinutes(15), 15);
      expect(effectiveIntervalMinutes(15, isPowerSave: true), 30);
      expect(effectiveIntervalMinutes(30, isPowerSave: true), 60);
      expect(effectiveIntervalMinutes(60, isPowerSave: true), 120);
    });

    test('间隔来自设置项，不写死', () {
      for (final m in [15, 30, 60]) {
        expect(effectiveIntervalMinutes(m), m);
      }
    });
  });

  group('C-11 网络恢复探测节流', () {
    test('30s → 60s → 120s → 240s → 300s（上限 5 分钟）', () {
      expect(probeDelaySeconds(0), 30);
      expect(probeDelaySeconds(1), 30);
      expect(probeDelaySeconds(2), 60);
      expect(probeDelaySeconds(3), 120);
      expect(probeDelaySeconds(4), 240);
      expect(probeDelaySeconds(5), 300);
      expect(probeDelaySeconds(6), 300);
      expect(probeDelaySeconds(10), 300);
    });

    test('探测间隔单调不增且不超过 300s', () {
      var prev = 0;
      for (var k = 0; k <= 20; k++) {
        final v = probeDelaySeconds(k);
        expect(v, greaterThanOrEqualTo(prev));
        expect(v, lessThanOrEqualTo(300));
        prev = v;
      }
    });
  });
}
