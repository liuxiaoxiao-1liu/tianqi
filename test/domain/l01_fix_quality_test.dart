// L-01：定位结果可用性判定（纯函数）。
//
// 背景：本项目只申请粗略定位，Android 12+ 回报的 accuracy 常见 2000m。
// 2026-11-21 决策：**不再按精度丢弃**——天气只到区县粒度，粗定位够用；
// 精度门限只会把真实定位判死（这正是「开局锁不到地点」的根因）。
// 只保留两条硬边界：(0,0) 哨兵、非法经纬度。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/search/l01_fix_quality.dart';

void main() {
  group('L-01 isUsableFix', () {
    test('粗定位的 2000m 可用', () {
      expect(isUsableFix(isNullIsland: false, isValid: true), isTrue);
    });

    test('(0,0) 哨兵 → 不可用（模拟器假定位）', () {
      expect(isUsableFix(isNullIsland: true, isValid: true), isFalse);
    });

    test('非法经纬度 → 不可用', () {
      expect(isUsableFix(isNullIsland: false, isValid: false), isFalse);
      expect(isUsableFix(isNullIsland: true, isValid: false), isFalse);
    });

    test('精度不参与判定：接口里已没有 accuracy 参数（回归）', () {
      // 这条测试的作用是「锁签名」：以后若有人把精度门限加回来，这里会编译失败。
      expect(isUsableFix(isNullIsland: false, isValid: true), isTrue);
    });
  });
}
