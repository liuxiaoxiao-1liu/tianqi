// S-03 降级链（05 §S-03）。
//
// 断言：主失败备成功 / 双失败有缓存 / 双失败无缓存 / 冷却期强制刷新。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/provider/s01_router.dart';

void main() {
  const chain = FallbackChain();

  DegradeDecision decide({
    required bool primaryOk,
    required bool backupOk,
    required bool hasCache,
    bool inCooldown = false,
    bool userForcedRefresh = false,
  }) =>
      chain.decide(
        primaryOk: primaryOk,
        backupOk: backupOk,
        hasCache: hasCache,
        inCooldown: inCooldown,
        userForcedRefresh: userForcedRefresh,
      );

  group('S-03 四级降级', () {
    test('主源成功 → primary（不请求备源）', () {
      final d = decide(primaryOk: true, backupOk: true, hasCache: true);
      expect(d.level, DegradeLevel.primary);
      expect(d.providerId, isNull);
    });

    test('主失败备成功 → backup', () {
      final d = decide(primaryOk: false, backupOk: true, hasCache: false);
      expect(d.level, DegradeLevel.backup);
      expect(d.reason, 'primary_failed');
    });

    test('双失败有缓存 → cached（stale + 角标）', () {
      final d = decide(primaryOk: false, backupOk: false, hasCache: true);
      expect(d.level, DegradeLevel.cached);
      expect(d.reason, 'both_failed');
    });

    test('双失败无缓存 → unavailable（T-04 局部降级，不整页失败）', () {
      final d = decide(primaryOk: false, backupOk: false, hasCache: false);
      expect(d.level, DegradeLevel.unavailable);
      expect(d.reason, 'both_failed_no_cache');
    });
  });

  group('S-03 冷却', () {
    test('冷却期内只用缓存（forceCacheOnly）', () {
      final d = decide(primaryOk: false, backupOk: false, hasCache: false, inCooldown: true);
      expect(d.level, DegradeLevel.cached);
      expect(d.forceCacheOnly, isTrue);
      expect(d.reason, 'cooldown');
    });

    test('冷却期内用户手动下拉 → 允许强制透传一次', () {
      final d = decide(
        primaryOk: true,
        backupOk: false,
        hasCache: true,
        inCooldown: true,
        userForcedRefresh: true,
      );
      expect(d.level, DegradeLevel.primary);
      expect(d.forceCacheOnly, isFalse);
    });

    test('冷却期内强制刷新但主备都失败、有缓存 → cached', () {
      final d = decide(
        primaryOk: false,
        backupOk: false,
        hasCache: true,
        inCooldown: true,
        userForcedRefresh: true,
      );
      expect(d.level, DegradeLevel.cached);
      expect(d.reason, 'both_failed');
    });

    test('冷却时长默认 5 分钟（300s）', () {
      expect(const FallbackChain().cooldownSeconds, 300);
    });
  });
}
