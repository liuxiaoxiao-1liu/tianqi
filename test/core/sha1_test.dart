// 01) core —— SHA-1（C-01 缓存键的唯一摘要实现）。
//
// 校验点：已知向量、空串、中文（多字节 UTF-8）、超长输入、确定性。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/sha1.dart';

void main() {
  group('sha1Hex', () {
    test('已知向量：abc → a9993e364706816aba3e25717850c26c9cd0d89d', () {
      expect(sha1Hex('abc'), 'a9993e364706816aba3e25717850c26c9cd0d89d');
    });

    test('空串 → da39a3ee5e6b4b0d3255bfef95601890afd80709（标准空摘要）', () {
      expect(sha1Hex(''), 'da39a3ee5e6b4b0d3255bfef95601890afd80709');
    });

    test('中文按 UTF-8 编码：天气 → 6055fe4b903c404afd700cc2079db661f7bd3a49', () {
      expect(sha1Hex('天气'), '6055fe4b903c404afd700cc2079db661f7bd3a49');
    });

    test('中文城市名：杭州 → c2d2d67e9afbca8ad8f4a7ae1dd8b782683cd438', () {
      expect(sha1Hex('杭州'), 'c2d2d67e9afbca8ad8f4a7ae1dd8b782683cd438');
    });

    test('经典向量：The quick brown fox… → 2fd4e1c67a2d28fced849ee1bb76e7391b93eb12', () {
      expect(
        sha1Hex('The quick brown fox jumps over the lazy dog'),
        '2fd4e1c67a2d28fced849ee1bb76e7391b93eb12',
      );
    });

    test('跨块输入（1000 字节）→ 291e9a6c66994949b57ba5e650361e98fc36b1ba', () {
      expect(sha1Hex('a' * 1000), '291e9a6c66994949b57ba5e650361e98fc36b1ba');
    });

    test('输出恒为 40 位小写十六进制，且同输入同输出', () {
      final a = sha1Hex('杭州');
      final b = sha1Hex('杭州');
      expect(a, b);
      expect(a.length, 40);
      expect(RegExp(r'^[0-9a-f]{40}$').hasMatch(a), isTrue);
    });

    test('相邻输入摘要不同（雪崩效应，避免实现退化成截断）', () {
      expect(sha1Hex('杭州'), isNot(sha1Hex('杭州市')));
      expect(sha1Hex('abc'), isNot(sha1Hex('abd')));
    });
  });
}
