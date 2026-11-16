// L-07 搜索缓存与负缓存（04 §L-07）。
//
// 断言：24h 内命中；10min 负缓存命中；过期后重新请求（lookup 返回 null）；
// LRU 50 淘汰；clearNegative；只缓存非空结果 / 明确空结论。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/geocandidate.dart';
import 'package:tianqi/domain/search/l07_search_cache.dart';

const int kNow = 1794671100;

GeoCandidate cand(int id, String name) =>
    GeoCandidate(id: id, name: name, lat: 30.0 + id * 0.01, lon: 120.0, admin1: '浙江');

void main() {
  group('L-07 正缓存 TTL 24h', () {
    test('24h 内命中，命中后刷新 lastAccess', () {
      final cache = SearchCachePolicy();
      cache.store('杭州', [cand(1, '杭州')], now: kNow);
      final hit = cache.lookup('杭州', now: kNow + 3600)!;
      expect(hit.isNegativeHit, isFalse);
      expect(hit.entry.results.single.name, '杭州');
      expect(hit.entry.lastAccess, kNow + 3600);
    });

    test('正好 24h 仍命中；多 1 秒过期', () {
      final cache = SearchCachePolicy();
      cache.store('杭州', [cand(1, '杭州')], now: kNow);
      expect(cache.lookup('杭州', now: kNow + kSearchPositiveTtlSeconds), isNotNull);
      expect(cache.lookup('杭州', now: kNow + kSearchPositiveTtlSeconds + 1), isNull);
    });

    test('key 用归一化查询（全角/空白不影响命中）', () {
      final cache = SearchCachePolicy();
      cache.store('杭州', [cand(1, '杭州')], now: kNow);
      expect(cache.lookup(' 杭州 ', now: kNow + 10), isNotNull);
      expect(cache.lookup('杭州', now: kNow + 10), isNotNull);
    });

    test('未缓存 → null', () {
      expect(SearchCachePolicy().lookup('北京', now: kNow), isNull);
    });
  });

  group('L-07 负缓存 TTL 10min', () {
    test('空结果 → 负缓存，10min 内命中断言 isNegativeHit', () {
      final cache = SearchCachePolicy();
      cache.store('不存在的地名', const [], now: kNow);
      final hit = cache.lookup('不存在的地名', now: kNow + 600)!;
      expect(hit.isNegativeHit, isTrue);
      expect(hit.entry.results, isEmpty);
    });

    test('10min 后过期（需要重新请求）', () {
      final cache = SearchCachePolicy();
      cache.store('不存在的地名', const [], now: kNow);
      expect(cache.lookup('不存在的地名', now: kNow + kSearchNegativeTtlSeconds + 1), isNull);
    });

    test('clearNegative 只清负缓存，正缓存保留', () {
      final cache = SearchCachePolicy();
      cache.store('杭州', [cand(1, '杭州')], now: kNow);
      cache.store('不存在', const [], now: kNow);
      expect(cache.entries, hasLength(2));
      cache.clearNegative();
      expect(cache.entries, hasLength(1));
      expect(cache.lookup('杭州', now: kNow + 1), isNotNull);
      expect(cache.lookup('不存在', now: kNow + 1), isNull);
    });

    test('正负缓存同时存在时以最新一次 store 为准（覆盖）', () {
      final cache = SearchCachePolicy();
      cache.store('杭州', const [], now: kNow); // 负
      cache.store('杭州', [cand(1, '杭州')], now: kNow + 5); // 正，覆盖
      final hit = cache.lookup('杭州', now: kNow + 10)!;
      expect(hit.isNegativeHit, isFalse);
      expect(hit.entry.results, isNotEmpty);
    });
  });

  group('L-07 LRU 50', () {
    test('存 51 条 → 淘汰 1 条（最久未访问）', () {
      final cache = SearchCachePolicy();
      for (var i = 0; i < 51; i++) {
        cache.store('q$i', [cand(i, 'city$i')], now: kNow + i);
      }
      expect(cache.entries.length, kSearchCacheCapacity);
      expect(cache.entries.containsKey('q0'), isFalse);
      expect(cache.entries.containsKey('q50'), isTrue);
    });

    test('lookup 会更新 lastAccess，被访问过的条目不被先淘汰', () {
      final cache = SearchCachePolicy();
      for (var i = 0; i < 50; i++) {
        cache.store('q$i', [cand(i, 'city$i')], now: kNow + i);
      }
      // 访问最旧的 q0，使其成为最近访问
      expect(cache.lookup('q0', now: kNow + 1000), isNotNull);
      cache.store('q50', [cand(50, 'city50')], now: kNow + 1001);
      expect(cache.entries.containsKey('q0'), isTrue);
      expect(cache.entries.containsKey('q1'), isFalse);
    });

    test('容量常量 50', () {
      expect(kSearchCacheCapacity, 50);
    });

    test('空 key 不缓存', () {
      final cache = SearchCachePolicy();
      cache.store('   ', [cand(1, 'X')], now: kNow);
      expect(cache.entries, isEmpty);
    });
  });

  group('L-07 存储不可变', () {
    test('缓存结果列表不可被外部修改', () {
      final cache = SearchCachePolicy();
      final list = [cand(1, '杭州')];
      cache.store('杭州', list, now: kNow);
      expect(() => cache.entries['杭州']!.results.add(cand(2, 'X')), throwsUnsupportedError);
    });

    test('clearAll 清空', () {
      final cache = SearchCachePolicy();
      cache.store('杭州', [cand(1, '杭州')], now: kNow);
      cache.clearAll();
      expect(cache.entries, isEmpty);
    });
  });
}
