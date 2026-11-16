// W-15 降水概率平滑（03 §W-15）。
//
// 断言：n=0/1/2 原样返回；中间尖峰被削平；边界点用实际权重和做分母；
// 中间 null 保持 null 且不参与平均。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/weather/w15_prob_smooth.dart';

void main() {
  group('W-15 n < 3', () {
    test('n=0 → 空', () {
      expect(smoothPrecipProbability(const []), isEmpty);
    });

    test('n=1 → 原样', () {
      expect(smoothPrecipProbability([42]), [42]);
    });

    test('n=2 → 原样（不制造假数据）', () {
      expect(smoothPrecipProbability([10, 90]), [10, 90]);
    });
  });

  group('W-15 1-2-1 权重', () {
    test('中间尖峰被削平：100 → 50', () {
      final out = smoothPrecipProbability([0, 100, 0, 0]);
      expect(out[1], closeTo(50, 1e-9)); // (0 + 200 + 0) / 4
    });

    test('中间点 = (prev + 2*cur + next) / 4', () {
      final out = smoothPrecipProbability([10, 20, 30]);
      expect(out[1], closeTo((10 + 40 + 30) / 4, 1e-9));
    });

    test('边界点用可用邻居的加权，分母按实际权重和（i=0）', () {
      // 手册：边界（i=0）用可用邻居的加权，分母按实际权重和 → (2*p0 + p1) / 3
      final out = smoothPrecipProbability([90, 30, 0]);
      expect(out[0], closeTo((2 * 90 + 30) / 3, 1e-9));
    });

    test('边界点用可用邻居的加权，分母按实际权重和（i=n-1）', () {
      final out = smoothPrecipProbability([0, 30, 90]);
      expect(out[2], closeTo((2 * 90 + 30) / 3, 1e-9));
    });

    test('直线数据平滑后不变（线性保持）', () {
      final out = smoothPrecipProbability([0, 10, 20, 30, 40]);
      for (var i = 1; i < 4; i++) {
        expect(out[i], closeTo([0.0, 10, 20, 30, 40][i], 1e-9));
      }
    });

    test('输出长度与输入一致', () {
      expect(smoothPrecipProbability(List.filled(24, 50.0)), hasLength(24));
    });
  });

  group('W-15 缺失值', () {
    test('中间 null 保持 null，且不参与平均', () {
      final out = smoothPrecipProbability([0, 50, null, 50, 0]);
      expect(out[2], isNull);
      expect(out[1], closeTo((0 + 100 + 0) / 3, 1e-9)); // 邻居 null → 权重 3、总和 100
      expect(out[3], closeTo((0 + 100 + 0) / 3, 1e-9));
    });

    test('全部 null → 全部 null', () {
      expect(smoothPrecipProbability([null, null, null]), [null, null, null]);
    });

    test('首尾 null 时中间点的分母按实际权重和', () {
      final out = smoothPrecipProbability([null, 80, 0]);
      expect(out[1], closeTo((160 + 0) / 3, 1e-9));
    });
  });
}
