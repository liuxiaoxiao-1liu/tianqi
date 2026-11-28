import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/health/request_budget.dart';

/// 2026-11-26 12:00:00 UTC（= 北京 20:00）。
const int _kNoonUtc = 1795694400;

void main() {
  group('1.5.0 预算持久化：杀进程重开后不归零', () {
    test('record 后 flush，再用同一存储新建实例能读回计数', () async {
      final store = MemoryKeyValueStore();
      final clock = FixedClock(_kNoonUtc);

      final first = RequestBudget(clock: clock, store: store)
        ..configureForInterval(15);
      for (var i = 0; i < 7; i++) {
        first.record('forecast:geo');
      }
      await first.flush();
      expect(first.todayCount, 7);

      // 模拟进程重启：全新实例，只有持久化存储是共享的。
      final second = RequestBudget(clock: clock, store: store);
      await second.restore();
      expect(second.todayCount, 7, reason: '日计数必须跨重启保留');
      expect(second.monthCount, 7, reason: '月计数必须跨重启保留');
    });

    test('没有 store 时退化为纯内存（测试/桌面不炸）', () async {
      final budget = RequestBudget(clock: FixedClock(_kNoonUtc));
      budget.record('aqi:geo');
      await budget.flush();
      await budget.restore();
      expect(budget.todayCount, 1);
    });

    test('脏 JSON 不会让预算炸掉，按空计数处理', () async {
      final store = MemoryKeyValueStore(<String, String>{
        'budget:usage': '{不是合法 json',
      });
      final budget = RequestBudget(clock: FixedClock(_kNoonUtc), store: store);
      await budget.restore();
      expect(budget.todayCount, 0);
    });

    test('restore 时跨天：昨天的计数必须作废（否则一开机就停刷）', () async {
      final store = MemoryKeyValueStore();
      final yesterday = FixedClock(_kNoonUtc - 86400);
      final b1 = RequestBudget(clock: yesterday, store: store)
        ..configureForInterval(15);
      b1.record('forecast:geo');
      await b1.flush();
      expect(b1.todayCount, 1);

      // 第二天同一时刻启动。
      final today = FixedClock(_kNoonUtc);
      final b2 = RequestBudget(clock: today, store: store)
        ..configureForInterval(15);
      await b2.restore();
      expect(b2.todayCount, 0, reason: '新的一天计数必须归零');
      expect(b2.isDailyBudgetExhausted, isFalse);
    });

    test('flush 在没有变更时不写盘（避免每轮白写）', () async {
      final store = MemoryKeyValueStore();
      final budget = RequestBudget(clock: FixedClock(_kNoonUtc), store: store);
      await budget.flush();
      expect(await store.getString('budget:usage'), isNull);
    });
  });

  group('1.5.0 日界：按当地日（东八区）而不是 UTC 日', () {
    test('北京 23:59 与次日 00:01 分属两天，跨点即归零', () async {
      final store = MemoryKeyValueStore();
      // 北京 2026-11-26 23:59 = UTC 15:59
      final lateNight = FixedClock(_kNoonUtc + (3 * 3600) + (59 * 60));
      final b1 = RequestBudget(clock: lateNight, store: store);
      b1.record('aqi:geo');
      await b1.flush();
      expect(b1.todayCount, 1);

      // 北京 2026-11-27 00:01 = UTC 16:01（同一 UTC 日！旧实现不会归零）
      final justAfterMidnight = FixedClock(_kNoonUtc + (4 * 3600) + 60);
      final b2 = RequestBudget(clock: justAfterMidnight, store: store);
      await b2.restore();
      expect(
        b2.todayCount,
        0,
        reason: '按 UTC 切日的话这里会是 1——正是被修掉的缺陷',
      );
    });
  });

  group('1.5.0 月界：按自然月，不再用 28 天块', () {
    test('自然月编号在月初切换（11-30 → 12-01）', () {
      // 直接验证公式本身：11 月与 12 月必须相邻且只差 1。
      final nov = RequestBudget.yearMonthOfDay(
        _daysSinceEpochUtc(2026, 11, 30),
      );
      final dec = RequestBudget.yearMonthOfDay(
        _daysSinceEpochUtc(2026, 12, 1),
      );
      expect(dec - nov, 1);
    });

    test('同一个月内编号不变（11-01 与 11-30 相同）', () {
      final first = RequestBudget.yearMonthOfDay(
        _daysSinceEpochUtc(2026, 11, 1),
      );
      final last = RequestBudget.yearMonthOfDay(
        _daysSinceEpochUtc(2026, 11, 30),
      );
      expect(first, last);
    });

    test('跨年正确（2026-12 → 2027-01 相差 1）', () {
      final dec = RequestBudget.yearMonthOfDay(
        _daysSinceEpochUtc(2026, 12, 31),
      );
      final jan = RequestBudget.yearMonthOfDay(
        _daysSinceEpochUtc(2027, 1, 1),
      );
      expect(jan - dec, 1);
    });
  });
}

/// 1970-01-01 起的天数（UTC，仅用于喂给纯函数）。
int _daysSinceEpochUtc(int y, int m, int d) =>
    DateTime.utc(y, m, d).millisecondsSinceEpoch ~/ 86400000;
