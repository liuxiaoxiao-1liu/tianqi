// L-05 搜索防抖与最小长度（04 §L-05）。
//
// 断言：composing 中不请求；「杭」不请求；「杭州」请求；长文本截到 64；
// 纯拉丁最小长度 3；防抖常量 300ms。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/search/l05_debounce.dart';

void main() {
  group('L-05 IME composing', () {
    test('composing 非空（拼音未上屏）→ 不请求且取消在途', () {
      final d = onSearchInput(text: 'hangzhou', composing: 'hangzhou');
      expect(d.issueQuery, isFalse);
      expect(d.cancelInflight, isTrue);
      expect(d.hint, isNull);
    });

    test('composing 为空串 → 当作已上屏，正常判定', () {
      final d = onSearchInput(text: '杭州', composing: '');
      expect(d.issueQuery, isTrue);
      expect(d.query, '杭州');
    });
  });

  group('L-05 最小长度', () {
    test('单字「杭」不请求，提示「再输入一个字符」', () {
      final d = onSearchInput(text: '杭');
      expect(d.issueQuery, isFalse);
      expect(d.hint, '再输入一个字符');
      expect(d.cancelInflight, isTrue);
    });

    test('「杭州」请求', () {
      final d = onSearchInput(text: '杭州');
      expect(d.issueQuery, isTrue);
      expect(d.query, '杭州');
    });

    test('纯拉丁/数字：2 个字符不够，3 个可以', () {
      expect(onSearchInput(text: 'ab').issueQuery, isFalse);
      expect(onSearchInput(text: 'abc').issueQuery, isTrue);
      expect(onSearchInput(text: '12').issueQuery, isFalse);
      expect(onSearchInput(text: '123').issueQuery, isTrue);
    });

    test('minQueryLength：含 CJK → 2，纯拉丁 → 3', () {
      expect(minQueryLength('杭州'), 2);
      expect(minQueryLength('杭'), 2);
      expect(minQueryLength('tokyo'), 3);
      expect(minQueryLength('東京'), 2); // 日文假名/汉字
      expect(minQueryLength('서울'), 2); // 韩文
    });

    test('空白输入 → 不请求，提示输入城市名', () {
      final d = onSearchInput(text: '   ');
      expect(d.issueQuery, isFalse);
      expect(d.hint, '输入城市名');
    });
  });

  group('L-05 长文本与非法输入', () {
    test('粘贴 > 64 字符 → 截断到 64', () {
      final long = List.filled(100, 'a').join();
      final d = onSearchInput(text: long);
      expect(d.issueQuery, isTrue);
      expect(d.query, hasLength(kSearchMaxQueryLength));
      expect(d.query, hasLength(64));
    });

    test('trim 后长度恰好 2 的中文请求', () {
      final d = onSearchInput(text: '  杭州  ');
      expect(d.query, '杭州');
    });

    test('防抖常量 300ms', () {
      expect(kSearchDebounceMs, 300);
    });
  });

  group('L-05 containsCjk', () {
    test('中文/日文/韩文都算 CJK', () {
      expect(containsCjk('杭州'), isTrue);
      expect(containsCjk('ひらがな'), isTrue);
      expect(containsCjk('한글'), isTrue);
      expect(containsCjk('Tokyo'), isFalse);
      expect(containsCjk('123'), isFalse);
      expect(containsCjk(''), isFalse);
    });

    test('混合文本按「含 CJK」处理（最小长度 2）', () {
      expect(minQueryLength('a杭'), 2);
    });
  });
}
