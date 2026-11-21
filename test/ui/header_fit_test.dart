// U-11 首页标题适配：长城市名时隐藏 LIVE 胶囊，避免名字被挤成「福建…」。
//
// 真机案例：反查出的「福建省·湖里」（6 字）在标题行被省略成「福建…」，
// 看起来像「定位没锁上」，实际是宽度不够。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/ui/layout/u11_header_fit.dart';

void main() {
  group('U-11 shouldShowLivePill', () {
    test('短名字仍显示胶囊（浙江·杭州 = 5 字）', () {
      expect(shouldShowLivePill('浙江·杭州'), isTrue);
      expect(shouldShowLivePill('当前位置'), isTrue);
    });

    test('超过 5 字就隐藏胶囊（福建省·湖里 = 6 字）', () {
      expect(shouldShowLivePill('福建省·湖里'), isFalse);
      expect(shouldShowLivePill('内蒙古·呼和浩特'), isFalse);
    });

    test('按字符数（rune）算，不按 UTF-16 码元', () {
      // 「福建省·湖里」6 个字符；emoji/生僻字也不该被算成 2 个。
      expect('福建省·湖里'.runes.length, 6);
      expect(shouldShowLivePill('𠮷𠮷'), isTrue);
    });
  });
}
