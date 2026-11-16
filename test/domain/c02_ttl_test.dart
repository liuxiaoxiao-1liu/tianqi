// C-02 TTL 分级（04 §C-02）。
//
// 断言：每档 TTL 的 0/1 秒差；fetchedAt > now（时钟回拨）视为过期。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/cache_policy/c02_ttl.dart';

const int kNow = 1794671100;

void main() {
  group('C-02 TTL 数值', () {
    test('minutely 5min / current 10min / aqi 30min / daily 60min / search 24h', () {
      expect(ttlOf(TtlKind.minutely), 300);
      expect(ttlOf(TtlKind.current), 600);
      expect(ttlOf(TtlKind.aqi), 1800);
      expect(ttlOf(TtlKind.daily), 3600);
      expect(ttlOf(TtlKind.search), 86400);
    });
  });

  group('C-02 isFresh 边界（0 / 1 秒差）', () {
    for (final kind in TtlKind.values) {
      test('${kind.name}：正好 TTL 仍新鲜，多 1 秒即过期', () {
        final ttl = ttlOf(kind);
        expect(isFresh(fetchedAt: kNow - ttl, kind: kind, now: kNow), isTrue);
        expect(isFresh(fetchedAt: kNow - ttl - 1, kind: kind, now: kNow), isFalse);
      });

      test('${kind.name}：刚抓取（age=0）→ 新鲜', () {
        expect(isFresh(fetchedAt: kNow, kind: kind, now: kNow), isTrue);
      });
    }

    test('sectionExpired 与 isFresh 互为反', () {
      expect(sectionExpired(fetchedAt: kNow - 301, kind: TtlKind.minutely, now: kNow), isTrue);
      expect(sectionExpired(fetchedAt: kNow - 300, kind: TtlKind.minutely, now: kNow), isFalse);
    });
  });

  group('C-02 时钟异常', () {
    test('fetchedAt > now（设备时间被改到过去）→ 视为过期，避免永久不刷新', () {
      for (final kind in TtlKind.values) {
        expect(isFresh(fetchedAt: kNow + 1, kind: kind, now: kNow), isFalse, reason: kind.name);
      }
    });

    test('fetchedAt 远在未来 → 过期', () {
      expect(isFresh(fetchedAt: kNow + 86400, kind: TtlKind.daily, now: kNow), isFalse);
    });
  });
}
