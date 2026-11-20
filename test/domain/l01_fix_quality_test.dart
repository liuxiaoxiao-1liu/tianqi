// L-01：定位结果接受规则（纯函数）。
//
// 背景（2026-11-20 真机实测）：本项目只申请**粗略定位**，Android 12+ 对粗定位
// 回报的 accuracy 常见 2000m。旧规则「<= 1000m 才接受」会把每一次真实定位都判死，
// 于是首启永远落到默认城市（上海）——「开局锁不到地点」的根因之一。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/search/l01_fix_quality.dart';

void main() {
  group('L-01 acceptFix', () {
    test('粗定位的 2000m 现在接受（旧规则 1000m 会拒绝）', () {
      expect(
        acceptFix(accuracyM: 2000, isNullIsland: false, isValid: true),
        isTrue,
      );
    });

    test('城市级门限：5000m 接受、5001m 拒绝', () {
      expect(
        acceptFix(accuracyM: kMaxFixAccuracyM, isNullIsland: false, isValid: true),
        isTrue,
      );
      expect(
        acceptFix(
          accuracyM: kMaxFixAccuracyM + 1,
          isNullIsland: false,
          isValid: true,
        ),
        isFalse,
      );
    });

    test('(0,0) 哨兵 / 非法经纬度 → 拒绝（模拟器假定位）', () {
      expect(
        acceptFix(accuracyM: 30, isNullIsland: true, isValid: true),
        isFalse,
      );
      expect(
        acceptFix(accuracyM: 30, isNullIsland: false, isValid: false),
        isFalse,
      );
    });

    test('accuracy 为 NaN / 无穷 → 拒绝（数据不可用）', () {
      expect(
        acceptFix(accuracyM: double.nan, isNullIsland: false, isValid: true),
        isFalse,
      );
      expect(
        acceptFix(
          accuracyM: double.infinity,
          isNullIsland: false,
          isValid: true,
        ),
        isFalse,
      );
    });

    test('accuracy 为 0 视为「未知精度」→ 接受', () {
      expect(
        acceptFix(accuracyM: 0, isNullIsland: false, isValid: true),
        isTrue,
      );
    });
  });
}
