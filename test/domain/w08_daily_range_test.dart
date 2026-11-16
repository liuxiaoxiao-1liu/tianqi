// W-08 日温区间归一化（03 §W-08）。
//
// 断言：span=0；l == r；min > max 容错；输出 ∈ [0,1]；缺失日占位。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/weather/w08_daily_range.dart';

void main() {
  group('W-08 基本归一', () {
    test('跨天可比：整周最低 → 0，整周最高 → 1', () {
      final r = normalizeDailyRanges(
        mins: [10, 12, 8],
        maxs: [20, 22, 18],
      );
      expect(r, hasLength(3));
      expect(r[2].l, closeTo(0, 1e-9)); // 8 是整周最低
      expect(r[1].r, closeTo(1, 1e-9)); // 22 是整周最高
      expect(r[0].l, closeTo((10 - 8) / 14, 1e-9));
    });

    test('全部输出落在 [0,1]', () {
      final r = normalizeDailyRanges(mins: [-5, 0, 30], maxs: [2, 40, 41]);
      for (final d in r) {
        expect(d.l, inInclusiveRange(0, 1));
        expect(d.r, inInclusiveRange(0, 1));
        expect(d.r, greaterThanOrEqualTo(d.l));
      }
    });
  });

  group('W-08 边界', () {
    test('span = 0（整周同温）不产生 NaN，l = r = 0', () {
      final r = normalizeDailyRanges(mins: [20, 20, 20], maxs: [20, 20, 20]);
      expect(r, hasLength(3));
      for (final d in r) {
        expect(d.l.isNaN, isFalse);
        expect(d.r.isNaN, isFalse);
        expect(d.l, 0);
        expect(d.r, 0);
        expect(d.width, 0);
      }
    });

    test('l == r（当天最低 = 最高）', () {
      final r = normalizeDailyRanges(mins: [10, 15, 20], maxs: [10, 25, 20]);
      expect(r[0].l, r[0].r);
      expect(r[2].l, r[2].r);
    });

    test('min > max（数据异常）→ 交换，不抛、不丢天', () {
      final r = normalizeDailyRanges(mins: [30], maxs: [20]);
      expect(r, hasLength(1));
      expect(r.first.l, 0); // 20 变成 low
      expect(r.first.r, 1); // 30 变成 high
      expect(r.first.width, 1);
    });

    test('只有 1 天', () {
      final r = normalizeDailyRanges(mins: [12], maxs: [12]);
      expect(r, hasLength(1));
      expect(r.first.l, 0);
      expect(r.first.r, 0);
    });

    test('空数组 → 空结果', () {
      expect(normalizeDailyRanges(mins: const [], maxs: const []), isEmpty);
    });

    test('某天缺失（null）→ 该天占位 (0.5,0.5)，其余天正常归一', () {
      final r = normalizeDailyRanges(mins: [10, null, 20], maxs: [15, null, 25]);
      expect(r, hasLength(3));
      expect(r[1].l, 0.5);
      expect(r[1].r, 0.5);
      expect(r[0].l, 0);
      expect(r[2].r, 1);
    });

    test('全缺失 → 空结果（不制造假数据）', () {
      expect(normalizeDailyRanges(mins: [null], maxs: [null]), isEmpty);
    });

    test('两个数组长度不一致时按较短者截断', () {
      final r = normalizeDailyRanges(mins: [10, 11, 12], maxs: [20]);
      expect(r, hasLength(1));
    });
  });
}
