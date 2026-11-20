// L-09 城市分组：纯函数层（组名规范化、组名收集、子集排序）。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/search/l09_city_groups.dart';

void main() {
  group('normalizeGroupName', () {
    test('去首尾空白、折叠内部空白', () {
      expect(normalizeGroupName('  家  '), '家');
      expect(normalizeGroupName('常 出差'), '常 出差');
      expect(normalizeGroupName('家\t\t公司'), '家 公司');
    });

    test('全角空格也算空白（否则「家　」会成为另一个组）', () {
      expect(normalizeGroupName('家\u3000'), '家');
      expect(normalizeGroupName('家\u3000公司'), '家 公司');
    });

    test('空串 / 全空白 / null → 未分组', () {
      expect(normalizeGroupName(null), isNull);
      expect(normalizeGroupName(''), isNull);
      expect(normalizeGroupName('   '), isNull);
    });

    test('超长截断到上限（按字符数，不是字节）', () {
      final long = '一二三四五六七八九十';
      final normalized = normalizeGroupName(long)!;
      expect(normalized.runes.length, kMaxGroupNameLength);
      expect(normalized, '一二三四五六七八');
      // emoji 按字符算，不会被截成半个代理对
      expect(normalizeGroupName('🌤🌤🌤🌤🌤🌤🌤🌤🌤')!.runes.length, 8);
    });
  });

  group('groupNames', () {
    test('去重、保持首次出现顺序、跳过未分组', () {
      expect(groupNames(<String?>[
        null,
        '家',
        ' 家 ',
        '公司',
        null,
        '公司',
        '常出差',
      ]), <String>['家', '公司', '常出差']);
    });

    test('没有分组时返回空列表', () {
      expect(groupNames(<String?>[null, null]), isEmpty);
      expect(groupNames(const <String?>[]), isEmpty);
    });
  });

  group('applyOrderToSubset（只在筛选视图内重排）', () {
    final all = <String>['a', 'b', 'c', 'd'];
    String idOf(String s) => s;

    test('子集顺序回填到自己占的槽位，其它项位置不动', () {
      // 把 c 提到 a 前面：a 与 c 的槽位互换，b、d 原地不动。
      expect(applyOrderToSubset(all, <String>['c', 'a'], idOf), <String>[
        'c',
        'b',
        'a',
        'd',
      ]);
    });

    test('空顺序 → 原样返回', () {
      expect(applyOrderToSubset(all, const <String>[], idOf), all);
    });

    test('顺序里有不存在的 id 时忽略它，不抛异常', () {
      expect(applyOrderToSubset(all, <String>['a', 'zzz'], idOf), all);
    });

    test('置顶项（不在子集里）不会被挤走', () {
      final withCurrent = <String>['cur', 'a', 'b'];
      expect(applyOrderToSubset(withCurrent, <String>['b', 'a'], idOf), <String>[
        'cur',
        'b',
        'a',
      ]);
    });
  });
}
