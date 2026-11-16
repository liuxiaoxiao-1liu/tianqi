// W-06 逐小时窗口切片（03 §W-06）。
//
// 断言：now 正好整点 / 整点后 59 秒 / now 早于全部 / now 晚于全部 / count = 0。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/hour_point.dart';
import 'package:tianqi/domain/time/t01_time_base.dart';
import 'package:tianqi/domain/weather/w06_hourly_window.dart';
import 'package:timezone/data/latest.dart' as tzdata;

const String kSh = 'Asia/Shanghai';
// 2026-11-15 10:00 +08
const int kNow = 1794708000;

List<HourPoint> buildHours({int from = -24, int count = 48}) => List<HourPoint>.generate(
      count,
      (i) => HourPoint(
        time: kNow + (from + i) * 3600,
        tempC: 15.0 + i,
        code: 1,
        probPct: i,
      ),
    );

void main() {
  setUpAll(tzdata.initializeTimeZones);
  final tb = TimeBase();
  final hours = buildHours(); // 起点 10:00 - 24h

  group('W-06 起点对齐', () {
    test('now 正好整点 → 含当前点（startIndex 指向当前整点）', () {
      final w = hourlyWindow(hourly: hours, now: kNow, tz: kSh, timeBase: tb);
      expect(w.startIndex, 24);
      expect(w.points.first.time, kNow);
      expect(w.points, hasLength(24));
      expect(w.isShort, isFalse);
      expect(w.shortBy, 0);
    });

    test('now 在整点后 59 秒 → 仍含当前点', () {
      final w = hourlyWindow(hourly: hours, now: kNow + 59, tz: kSh, timeBase: tb);
      expect(w.startIndex, 24);
      expect(w.points.first.time, kNow);
    });

    test('now 在整点前 1 秒 → 起点是上一个整点', () {
      final w = hourlyWindow(hourly: hours, now: kNow - 1, tz: kSh, timeBase: tb);
      expect(w.points.first.time, kNow - 3600);
    });
  });

  group('W-06 边界', () {
    test('now 早于所有数据 → 从 0 开始（不越界）', () {
      final w = hourlyWindow(hourly: hours, now: kNow - 1000 * 3600, tz: kSh, timeBase: tb);
      expect(w.startIndex, 0);
      expect(w.points.first.time, hours.first.time);
      expect(w.points, hasLength(24));
    });

    test('now 晚于所有数据 → 空数组而不是抛错', () {
      final w = hourlyWindow(hourly: hours, now: kNow + 1000 * 3600, tz: kSh, timeBase: tb);
      expect(w.startIndex, hours.length);
      expect(w.points, isEmpty);
      expect(w.isEmpty, isTrue);
      expect(w.isShort, isTrue);
      expect(w.shortBy, 24);
    });

    test('count = 0 → 空数组，requestedCount = 0', () {
      final w = hourlyWindow(hourly: hours, now: kNow, tz: kSh, timeBase: tb, count: 0);
      expect(w.points, isEmpty);
      expect(w.requestedCount, 0);
      expect(w.isShort, isFalse);
    });

    test('负数 count 视为 0，requestedCount 不出现负数', () {
      final w = hourlyWindow(hourly: hours, now: kNow, tz: kSh, timeBase: tb, count: -3);
      expect(w.points, isEmpty);
      expect(w.requestedCount, 0);
    });

    test('数据不足 count → 返回短数组 + shortBy 标记', () {
      final w = hourlyWindow(hourly: hours, now: kNow, tz: kSh, timeBase: tb, count: 30);
      expect(w.points, hasLength(24));
      expect(w.isShort, isTrue);
      expect(w.shortBy, 6);
    });

    test('空数组输入 → 空结果', () {
      final w = hourlyWindow(hourly: const [], now: kNow, tz: kSh, timeBase: tb);
      expect(w.points, isEmpty);
      expect(w.startIndex, 0);
    });
  });

  group('W-06 时区', () {
    test('按当地整点切片，而不是 UTC 整点', () {
      // 上海当地 10:00 = UTC 02:00；若按 UTC 整点会落在 02:00 → 少 8 小时。
      final w = hourlyWindow(hourly: hours, now: kNow + 7 * 60, tz: kSh, timeBase: tb);
      expect(w.points.first.time, kNow);
      expect(tb.wallClock(w.points.first.time, kSh).hour, 10);
    });
  });

  group('W-06 lowerBoundTime', () {
    test('返回第一个 >= target 的下标', () {
      expect(lowerBoundTime(buildHours(from: 0, count: 5), kNow + 2 * 3600), 2);
      expect(lowerBoundTime(buildHours(from: 0, count: 5), kNow), 0);
      expect(lowerBoundTime(buildHours(from: 0, count: 5), kNow + 10 * 3600), 5);
      expect(lowerBoundTime(const [], kNow), 0);
    });

    test('严格递增数组上二分查找' , () {
      final h = buildHours(from: 0, count: 100);
      for (var i = 0; i < 100; i++) {
        expect(lowerBoundTime(h, h[i].time), i);
      }
    });
  });
}
