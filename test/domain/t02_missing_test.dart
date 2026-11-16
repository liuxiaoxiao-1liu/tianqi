// T-02 缺失值语义（03 §T-02）。
//
// 断言：mean([null]) → null；mean([1,null,3]) → 2；maxBy 全 null → null；
// NaN/Infinity 视为缺失（不能污染均值与曲线纵轴）。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/data/t02_missing.dart';

void main() {
  group('T-02 validCount', () {
    test('分母是有效值个数，不是数组长度', () {
      expect(validCount([1, null, 3]), 2);
      expect(validCount([null, null]), 0);
      expect(validCount(const <num?>[]), 0);
    });

    test('NaN / Infinity 不计入有效值', () {
      expect(validCount([double.nan, 1.0, double.infinity]), 1);
    });
  });

  group('T-02 meanOf', () {
    test('mean([null]) → null（不是 0）', () {
      expect(meanOf([null]), isNull);
    });

    test('mean([1,null,3]) → 2（跳过缺失，分母 2）', () {
      expect(meanOf([1, null, 3]), 2.0);
    });

    test('0 是合法值，不等于缺失', () {
      expect(meanOf([0, 0, 0]), 0.0);
      expect(meanOf([0, null]), 0.0);
    });

    test('NaN / Infinity 视为缺失：mean([NaN, 2, 4]) → 3', () {
      expect(meanOf([double.nan, 2, 4]), 3.0);
      expect(meanOf([double.infinity, 2, 4]), 3.0);
    });

    test('全 NaN → null', () {
      expect(meanOf([double.nan, double.nan]), isNull);
    });

    test('单元素数组', () {
      expect(meanOf([7.5]), 7.5);
    });
  });

  group('T-02 maxByOrNull / minByOrNull', () {
    test('全 null → null', () {
      expect(maxByOrNull<int>([null, null]), isNull);
      expect(minByOrNull<int>([null, null]), isNull);
    });

    test('跳过 null 取极值', () {
      expect(maxByOrNull<int>([3, null, 9, 4]), 9);
      expect(minByOrNull<int>([3, null, 9, 4]), 3);
    });

    test('全 NaN → null（NaN 比较恒 false，不能当成最大值）', () {
      expect(maxByOrNull<double>([double.nan, double.nan]), isNull);
    });

    test('0 是合法极值', () {
      expect(maxByOrNull<int>([-5, 0, -1]), 0);
      expect(minByOrNull<int>([0, 5]), 0);
    });
  });

  group('T-02 atOrNull / orDash', () {
    test('越界返回 null（元素级缺失，不抛 RangeError）', () {
      expect(atOrNull<int>([1, 2], 2), isNull);
      expect(atOrNull<int>([1, 2], -1), isNull);
      expect(atOrNull<int>([1, 2], 1), 2);
    });

    test('orDash：null / 空串 → 「—」，非空原样', () {
      expect(orDash(null), kAbsentDash);
      expect(orDash(''), kAbsentDash);
      expect(orDash('多云'), '多云');
      expect(kAbsentDash, '—');
    });
  });
}
