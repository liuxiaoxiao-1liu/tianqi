// C-06 LRU 淘汰与体积裁剪（04 §C-06）。
//
// 断言：写入 21 条触发淘汰 4 条；并列按 key 字典序；trimToBudget 生效；
// 64KB 裁剪（hourly → 48、daily → 7）。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/cache_policy/c06_lru.dart';
import 'package:tianqi/domain/models/day_point.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/hour_point.dart';

import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;

List<CacheEntryMeta> metas(int count, {int Function(int i)? access}) => List<CacheEntryMeta>.generate(
      count,
      (i) => CacheEntryMeta(key: 'k${i.toString().padLeft(2, '0')}', lastAccess: access?.call(i) ?? i),
    );

ForecastData bigForecast() => ForecastData.fromApiJson(
      validForecastJson(startTime: kNow - 2 * 3600, hours: 240, days: 10),
    );

void main() {
  group('C-06 容量与批量淘汰', () {
    test('21 条 / 容量 20 → 淘汰 4 条（ceil(20*0.2)）', () {
      final evict = selectEvictions(entries: metas(21), capacity: 20);
      expect(evict, hasLength(4));
    });

    test('未超容量 → 不淘汰', () {
      expect(selectEvictions(entries: metas(20), capacity: 20), isEmpty);
      expect(selectEvictions(entries: metas(5), capacity: 20), isEmpty);
      expect(selectEvictions(entries: const [], capacity: 20), isEmpty);
    });

    test('淘汰的是 lastAccess 最旧的条目', () {
      final evict = selectEvictions(entries: metas(21), capacity: 20);
      expect(evict, containsAll(['k00', 'k01', 'k02', 'k03']));
    });

    test('访问时间并列 → 按 key 字典序保证确定性', () {
      final entries = [
        for (var i = 20; i >= 0; i--) CacheEntryMeta(key: 'k${i.toString().padLeft(2, '0')}', lastAccess: 100),
      ];
      final a = selectEvictions(entries: entries, capacity: 20);
      final b = selectEvictions(entries: entries.reversed.toList(), capacity: 20);
      expect(a, b);
      expect(a, ['k00', 'k01', 'k02', 'k03']);
    });

    test('容量 3 / 4 条 → 淘汰 1 条（ceil(0.6)）', () {
      expect(selectEvictions(entries: metas(4), capacity: 3), hasLength(1));
    });

    test('容量常量符合手册（主 20 / shadow 40 / 单条 64KB）', () {
      expect(kMainCacheCapacity, 20);
      expect(kShadowCapacity, 40);
      expect(kMaxEntryBytes, 64 * 1024);
    });
  });

  group('C-06 trimForecast', () {
    test('hourly 240 → 48，daily 10 → 7（写入前裁剪）', () {
      final trimmed = trimForecast(bigForecast());
      expect(trimmed.hourly, hasLength(48));
      expect(trimmed.daily, hasLength(7));
      // 保留靠前的点（时间最近）
      expect(trimmed.hourly.first.time, 1794671100 - 2 * 3600);
    });

    test('已经够小 → 原对象返回', () {
      final small = ForecastData.fromApiJson(validForecastJson(startTime: kNow - 2 * 3600, hours: 24, days: 3));
      expect(identical(trimForecast(small), small), isTrue);
    });

    test('estimateForecastBytes：240 点 > 48 点', () {
      final big = estimateForecastBytes(bigForecast());
      final trimmed = estimateForecastBytes(trimForecast(bigForecast()));
      expect(big, greaterThan(trimmed));
    });
  });

  group('C-06 trimToBudget', () {
    test('预算充足 → 只做首次裁剪（hourly ≤ 48 / daily ≤ 7）', () {
      final out = trimToBudget(bigForecast(), maxBytes: 1 << 30);
      expect(out.hourly.length, lessThanOrEqualTo(48));
      expect(out.daily.length, lessThanOrEqualTo(7));
    });

    test('预算极小 → 逐级降到 hourly 24 / daily 3', () {
      final out = trimToBudget(bigForecast(), maxBytes: 0);
      expect(out.hourly, hasLength(24));
      expect(out.daily, hasLength(3));
    });

    test('exceedsBudget 判定与 estimate 一致', () {
      final big = bigForecast();
      expect(exceedsBudget(big, maxBytes: 1), isTrue);
      expect(exceedsBudget(big, maxBytes: 1 << 30), isFalse);
    });
  });

  group('C-06 可用点过滤（T-02 元素级缺失）', () {
    test('usableHours 过滤 tempC 为 null 的点', () {
      final points = <HourPoint>[
        for (var i = 0; i < 3; i++) HourPoint(time: kNow + i * 3600, tempC: i == 1 ? null : 20.0),
      ];
      expect(usableHours(points), hasLength(2));
      expect(usableHours(const []), isEmpty);
    });

    test('usableDays：两个温度都缺 → 不可用；只缺一个仍可用', () {
      final days = <DayPoint>[
        DayPoint(time: kNow, tMaxC: 20, tMinC: 10),
        DayPoint(time: kNow + 86400, tMaxC: null, tMinC: null),
        DayPoint(time: kNow + 2 * 86400, tMaxC: null, tMinC: 5),
      ];
      final usable = usableDays(days);
      expect(usable, hasLength(2));
      expect(usable.first.time, kNow);
      expect(usable.last.time, kNow + 2 * 86400);
    });
  });
}
