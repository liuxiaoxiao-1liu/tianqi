// T-01 时间基准与本地日界（docs/03-算法.md）。
//
// 断言：Asia/Shanghai 整点/日界；America/New_York 春季跃变日 02:30 不存在、
// 秋季 01:30 出现两次；两日 localDayStart 相差 86400/82800/90000；
// DST 日 23:00 的剩余秒数不能按「24 小时」硬算。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/time/t01_time_base.dart';
import 'package:timezone/data/latest.dart' as tzdata;

void main() {
  setUpAll(tzdata.initializeTimeZones);

  const sh = 'Asia/Shanghai';
  const ny = 'America/New_York';

  // 绝对时刻（epoch 秒，UTC）。用真实 tzdb 换算出的值，不是拍脑袋写的。
  const shDayStart = 1794672000; // 2026-11-15 00:00 +08
  const sh1445 = 1794725100; // 2026-11-15 14:45 +08
  const sh23 = 1794754800; // 2026-11-15 23:00 +08
  const sh23Plus30 = 1794754830; // 2026-11-15 23:00:30 +08

  // 2026-03-08 美东春季跃变：00:00 EST = 1772946000，次日 00:00 EDT = 1773028800（82800s）
  const nySpringDayStart = 1772946000;
  const nySpringDayEnd = 1773028800;
  const nySpring23 = 1773025200; // 2026-03-08 23:00 EDT
  // 2026-11-01 美东回拨：00:00 EDT = 1793505600，次日 00:00 EST = 1793595600（90000s）
  const nyFallDayStart = 1793505600;
  const nyFallDayEnd = 1793595600;
  const nyFall0130First = 1793511000; // 01:30 EDT
  const nyFall0130Second = 1793514600; // 01:30 EST

  final tb = TimeBase();

  group('T-01 offsetAt', () {
    test('Asia/Shanghai 恒为 +28800 秒（无 DST）', () {
      expect(tb.offsetAt(shDayStart, sh), 28800);
      expect(tb.offsetAt(sh23, sh), 28800);
    });

    test('America/New_York 春季跃变前后偏移从 -18000 变 -14400', () {
      expect(tb.offsetAt(nySpringDayStart + 3600, ny), -5 * 3600); // 01:00 EST
      expect(tb.offsetAt(nySpringDayStart + 12 * 3600, ny), -4 * 3600); // 12:00 EDT
    });

    test('America/New_York 秋季回拨后偏移从 -14400 变 -18000', () {
      expect(tb.offsetAt(nyFall0130First, ny), -4 * 3600);
      expect(tb.offsetAt(nyFall0130Second, ny), -5 * 3600);
    });

    test('tzdb 缺少该名字 → 用注入的固定偏移兜底（降级路径）', () {
      final fallback = TimeBase(fallbackOffsetSeconds: 28800);
      expect(fallback.offsetAt(shDayStart, 'Not/AZone'), 28800);
      expect(fallback.offsetAt(shDayStart, ''), 28800);
      expect(TimeBase().offsetAt(shDayStart, 'Not/AZone'), 0);
    });
  });

  group('T-01 hourStart', () {
    test('整点时刻返回自身', () {
      expect(tb.hourStart(sh23, sh), sh23);
    });

    test('23:00:30 向下取整到 23:00（返回绝对秒）', () {
      expect(tb.hourStart(sh23Plus30, sh), sh23);
    });

    test('非 UTC 时区下按墙上时间对齐，而不是 UTC 整点', () {
      // 2026-11-15 00:30 +08 = UTC 前一日 16:30；UTC 整点会是 16:00，墙上整点是 00:00。
      final t = shDayStart + 30 * 60;
      expect(tb.hourStart(t, sh), shDayStart);
      expect(tb.offsetAt(shDayStart, sh), 28800);
    });
  });

  group('T-01 localDayStart', () {
    test('返回当地 00:00 的绝对秒', () {
      expect(tb.localDayStart(sh1445, sh), shDayStart);
      expect(tb.localDayStart(sh23Plus30, sh), shDayStart);
    });

    test('前一天 23:59:59 属于前一天', () {
      expect(tb.localDayStart(shDayStart - 1, sh), shDayStart - 86400);
    });

    test('isSameLocalDay 按日界判定，不是「相差 < 24h」', () {
      expect(tb.isSameLocalDay(shDayStart, sh23, sh), isTrue);
      expect(tb.isSameLocalDay(shDayStart - 1, shDayStart, sh), isFalse);
      // 同一当地日内最长可差 23h（23:00），仍是同一天。
      expect(tb.isSameLocalDay(shDayStart, shDayStart + 82800, sh), isTrue);
      // 差 24h 必定跨日。
      expect(tb.isSameLocalDay(shDayStart, shDayStart + 86400, sh), isFalse);
    });

    test('两日 localDayStart 之差：普通日 86400', () {
      expect(tb.localDayStart(shDayStart + 86400, sh) - tb.localDayStart(shDayStart, sh), 86400);
    });

    test('两日 localDayStart 之差：春季跃变日 82800（23 小时）', () {
      expect(tb.localDayStart(nySpringDayStart, ny), nySpringDayStart);
      expect(
        tb.localDayStart(nySpringDayEnd, ny) - tb.localDayStart(nySpringDayStart, ny),
        82800,
      );
    });

    test('两日 localDayStart 之差：秋季回拨日 90000（25 小时）', () {
      expect(tb.localDayStart(nyFallDayStart, ny), nyFallDayStart);
      expect(
        tb.localDayStart(nyFallDayEnd, ny) - tb.localDayStart(nyFallDayStart, ny),
        90000,
      );
    });
  });

  group('T-01 DST 边界', () {
    test('春季跃变日的当地墙上时间不存在 02:xx（逐 15 分钟扫描）', () {
      final hoursSeen = <int>{};
      for (var t = nySpringDayStart; t < nySpringDayEnd; t += 900) {
        hoursSeen.add(tb.wallClock(t, ny).hour);
      }
      expect(hoursSeen.contains(2), isFalse, reason: '02 时整点被跳过了');
      expect(hoursSeen.contains(1), isTrue);
      expect(hoursSeen.contains(3), isTrue);
      expect(hoursSeen.length, 23, reason: '该日只有 23 个不同的小时');
    });

    test('秋季回拨日的 01:30 出现两次（同一墙上时间对应两个绝对时刻）', () {
      expect(tb.wallClock(nyFall0130First, ny), (hour: 1, minute: 30));
      expect(tb.wallClock(nyFall0130Second, ny), (hour: 1, minute: 30));
      expect(nyFall0130Second - nyFall0130First, 3600);
      // 两次 01:30 都落在「2026-11-01」这一当地日内（按墙上日期判定）。
      expect(tb.mmdd(nyFall0130First, ny), '11-01');
      expect(tb.mmdd(nyFall0130Second, ny), '11-01');
      expect(tb.wallClock(nyFall0130First, ny).hour,
          tb.wallClock(nyFall0130Second, ny).hour);
    });

    test('secondsUntilDayEnd：普通日 23:00 剩 3600 秒', () {
      expect(tb.secondsUntilDayEnd(sh23, sh), 3600);
    });

    test('secondsUntilDayEnd：DST 日 23:00 也必须剩 3600 秒（禁止 24 小时硬算）', () {
      // 手册 T-01 关键决策 3：「禁止 24 - hour 写法：DST 切换日只有 23 或 25 小时，
      // 剩余时长一律用 end - now」。23:00 EDT 到 00:00 EDT 的真实差是 3600s。
      expect(tb.secondsUntilDayEnd(nySpring23, ny), 3600);
    });
  });

  group('T-01 本地时间格式化', () {
    test('wallClock / hhmm / mmdd / mmddhhmm', () {
      expect(tb.wallClock(sh1445, sh), (hour: 14, minute: 45));
      expect(tb.hhmm(sh1445, sh), '14:45');
      expect(tb.mmdd(sh1445, sh), '11-15');
      expect(tb.mmddhhmm(sh1445, sh), '11-15 14:45');
    });

    test('hhmm 补零（00:05）', () {
      expect(tb.hhmm(shDayStart + 5 * 60, sh), '00:05');
    });

    test('localHourFraction 按分钟精度', () {
      expect(tb.localHourFraction(sh1445, sh), closeTo(14.75, 1e-9));
      expect(tb.localHourFraction(shDayStart, sh), 0.0);
    });

    test('localWeekday：2026-11-15 是周日（7）', () {
      expect(tb.localWeekday(shDayStart, sh), 7);
      expect(tb.localWeekday(shDayStart + 86400, sh), 1); // 周一
      expect(tb.localWeekday(shDayStart - 86400, sh), 6); // 周六
    });
  });
}
