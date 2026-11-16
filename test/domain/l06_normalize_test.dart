// L-06 查询归一化与重试（04 §L-06）。
//
// 断言：「杭州市」→ 两次尝试；「上海」不重试；「上海市」首条低分 → 重试；
// 输入「市」不剥离；全角 NFKC。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/geocandidate.dart';
import 'package:tianqi/domain/search/l06_normalize.dart';

GeoCandidate cand({
  required int id,
  required String name,
  int? population,
  String? featureCode = 'PPLA',
  String? countryCode = 'CN',
  String? admin1 = '浙江',
}) =>
    GeoCandidate(
      id: id,
      name: name,
      lat: 30.0 + id * 0.01,
      lon: 120.0,
      population: population,
      featureCode: featureCode,
      countryCode: countryCode,
      admin1: admin1,
    );

void main() {
  group('L-06 normalizeQuery（NFKC 近似）', () {
    test('trim + 合并空白', () {
      expect(normalizeQuery('  杭州  '), '杭州');
      expect(normalizeQuery('杭  州'), '杭 州');
      expect(normalizeQuery('杭\t州'), '杭 州');
    });

    test('全角转半角（字母/数字/空格）', () {
      expect(normalizeQuery('ＡＢＣ'), 'ABC');
      expect(normalizeQuery('１２３'), '123');
      expect(normalizeQuery('东京　Tokyo'), '东京 Tokyo');
    });

    test('空串保持空', () {
      expect(normalizeQuery(''), '');
      expect(normalizeQuery('   '), '');
    });
  });

  group('L-06 stripSuffix（只剥一层）', () {
    test('剥离行政后缀', () {
      expect(stripSuffix('杭州市'), '杭州');
      expect(stripSuffix('浙江省'), '浙江');
      expect(stripSuffix('西湖区'), '西湖');
      expect(stripSuffix('杭州市西湖区'), '杭州市西湖');
    });

    test('多字后缀优先（自治州 / 特别行政区 / 地区）', () {
      expect(stripSuffix('恩施自治州'), '恩施');
      expect(stripSuffix('香港特别行政区'), '香港');
      expect(stripSuffix('阿里地区'), '阿里');
    });

    test('剥离后不足 2 字 → 不剥离', () {
      expect(stripSuffix('市'), '市');
      expect(stripSuffix('杭州'), '杭州'); // 无后缀
      expect(stripSuffix('州'), '州');
    });

    test('「市」出现在中间不剥离', () {
      expect(stripSuffix('市南区'), '市南');
      expect(stripSuffix('城市'), '城市');
    });

    test('英文后缀不处理（只处理中文）', () {
      expect(stripSuffix('Shanghai City'), 'Shanghai City');
      expect(stripSuffix('Tokyo'), 'Tokyo');
    });
  });

  group('L-06 searchAttempts', () {
    test('「杭州市」→ 两次尝试：原查询 + 剥离', () {
      expect(searchAttempts('杭州市'), ['杭州市', '杭州']);
    });

    test('「上海」→ 一次尝试（不重试）', () {
      expect(searchAttempts('上海'), ['上海']);
    });

    test('「上海市」→ 两次尝试', () {
      expect(searchAttempts('上海市'), ['上海市', '上海']);
    });

    test('「市」→ 一次尝试（不剥离）', () {
      expect(searchAttempts('市'), ['市']);
    });

    test('空白查询 → 空序列', () {
      expect(searchAttempts('   '), isEmpty);
    });

    test('全角查询会先归一', () {
      expect(searchAttempts('　杭州市　'), ['杭州市', '杭州']);
    });
  });

  group('L-06 needsRetry', () {
    test('空结果 → 需要重试', () {
      expect(needsRetry(const []), isTrue);
    });

    test('首条 score < 0.15 → 需要重试', () {
      expect(needsRetry([cand(id: 1, name: 'X').withScore(0.14)]), isTrue);
      expect(needsRetry([cand(id: 1, name: 'X').withScore(0.15)]), isFalse);
      expect(needsRetry([cand(id: 1, name: 'X').withScore(0.9)]), isFalse);
    });

    test('kScoreMin = 0.15', () {
      expect(kScoreMin, 0.15);
    });
  });

  group('L-06 resolveSearch', () {
    test('首次命中且分数足够 → 只尝试一次', () {
      final calls = <String>[];
      final r = resolveSearch(
        rawQuery: '上海',
        search: (q) {
          calls.add(q);
          return [cand(id: 1, name: '上海', population: 22000000)];
        },
        currentCountry: 'CN',
      );
      expect(calls, ['上海']);
      expect(r.usedQuery, '上海');
      expect(r.isNegative, isFalse);
      expect(r.results, hasLength(1));
    });

    test('「上海市」首条 score 过低 → 用剥离后的「上海」重试一次', () {
      final calls = <String>[];
      final r = resolveSearch(
        rawQuery: '上海市',
        search: (q) {
          calls.add(q);
          if (q == '上海市') {
            // 低分：无人口、未知 featureCode、country 不匹配 → 0.04
            return [cand(id: 9, name: 'Shanghai', population: null, featureCode: 'ZZZ', countryCode: 'US', admin1: null)];
          }
          return [cand(id: 1, name: '上海', population: 22000000)];
        },
        currentCountry: 'CN',
      );
      expect(calls, ['上海市', '上海']);
      expect(r.attempts, ['上海市', '上海']);
      expect(r.usedQuery, '上海');
      expect(r.results.first.id, 1);
      expect(r.isNegative, isFalse);
    });

    test('两次尝试都空 → 负结论（isNegative）', () {
      final calls = <String>[];
      final r = resolveSearch(
        rawQuery: '杭州市',
        search: (q) {
          calls.add(q);
          return const <GeoCandidate>[];
        },
      );
      expect(calls, ['杭州市', '杭州']);
      expect(r.isNegative, isTrue);
      expect(r.results, isEmpty);
    });

    test('不需要剥离时第二次尝试不会发生', () {
      var count = 0;
      resolveSearch(
        rawQuery: '上海',
        search: (q) {
          count++;
          return [cand(id: 1, name: '上海', population: 22000000)];
        },
      );
      expect(count, 1);
    });

    test('空查询 → 直接负结论，不发请求', () {
      final r = resolveSearch(
        rawQuery: '   ',
        search: (q) => fail('不应发起查询: $q'),
      );
      expect(r.isNegative, isTrue);
      expect(r.attempts, isEmpty);
    });
  });
}
