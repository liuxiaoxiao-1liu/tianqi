import '../geo/haversine.dart';
import '../models/geo_point.dart';
import 'capability.dart';
import 'weather_provider.dart';

/// 健康度（E-07 按 `(providerId, capability)` 维护）。
class ProviderHealth {
  const ProviderHealth({
    required this.providerId,
    required this.capability,
    this.consecutiveFailures = 0,
    this.successRate = 1.0,
    this.cooldownUntil,
    this.failureStreakSinceCooldown = 0,
  });

  final String providerId;
  final Capability capability;
  final int consecutiveFailures;

  /// 近期成功率（S-01 healthScore）。
  final double successRate;

  /// 降级域冷却截止时刻（epoch 秒）。
  final int? cooldownUntil;

  final int failureStreakSinceCooldown;

  bool isHealthy(int now) => cooldownUntil == null || now >= cooldownUntil!;

  ProviderHealth copyWith({
    int? consecutiveFailures,
    double? successRate,
    int? cooldownUntil,
    int? failureStreakSinceCooldown,
    bool clearCooldown = false,
  }) => ProviderHealth(
    providerId: providerId,
    capability: capability,
    consecutiveFailures: consecutiveFailures ?? this.consecutiveFailures,
    successRate: successRate ?? this.successRate,
    cooldownUntil: clearCooldown ? null : (cooldownUntil ?? this.cooldownUntil),
    failureStreakSinceCooldown:
        failureStreakSinceCooldown ?? this.failureStreakSinceCooldown,
  );
}

/// S-01 源选择（能力位 + 地域 + 健康度打分）。
///
/// 候选 = 已实现 & 有该能力 & 覆盖该坐标 & 健康。
/// 若候选为空 → CacheOnly（只用缓存 + 提示数据可能不新）。
///
/// ```
/// score(p) = 0.45*quality + 0.30*(1-normalizedCost) + 0.15*healthScore + 0.10*regionMatch
/// ```
/// 彩云在未实现前 `implemented=false`，不参与打分。
class SourceRouter {
  const SourceRouter({this.budgetExhausted = false});

  /// S-04 预算耗尽时把 cost 项拉满（更倾向免费源）。
  final bool budgetExhausted;

  ProviderDescriptor? select({
    required Capability capability,
    required GeoPoint coords,
    required List<ProviderDescriptor> providers,
    required List<ProviderHealth> health,
    required int now,
  }) {
    final candidates = providers
        .where((p) => p.implemented)
        .where((p) => p.capabilities.has(capability))
        .where((p) => p.covers(coords))
        .where(
          (p) => _healthFor(health, p.id, capability)?.isHealthy(now) ?? true,
        )
        .toList();

    if (candidates.isEmpty) return null;

    candidates.sort((a, b) {
      final byScore = _score(
        b,
        capability,
        coords,
        health,
      ).compareTo(_score(a, capability, coords, health));
      if (byScore != 0) return byScore;
      // 并列时按已实现源的固定优先级列表取序（当前只有和风天气）
      return a.priority.compareTo(b.priority);
    });
    return candidates.first;
  }

  ProviderHealth? _healthFor(
    List<ProviderHealth> health,
    String id,
    Capability cap,
  ) {
    for (final h in health) {
      if (h.providerId == id && h.capability == cap) return h;
    }
    return null;
  }

  double _score(
    ProviderDescriptor p,
    Capability capability,
    GeoPoint coords,
    List<ProviderHealth> health,
  ) {
    final quality = _quality(p, capability);
    final normalizedCost = _normalizeCost(p.costPerCallYuan);
    final h = _healthFor(health, p.id, capability);
    final healthScore = h?.successRate ?? 1.0;
    // 国内 1.0 / 海外 0.3
    final regionMatch = p.covers(coords) ? (p.domesticOnly ? 1.0 : 0.6) : 0.3;
    final costTerm = budgetExhausted ? 0.0 : (1 - normalizedCost);
    return 0.45 * quality +
        0.30 * costTerm +
        0.15 * healthScore +
        0.10 * regionMatch;
  }

  /// 静态能力分（按 05 §3 矩阵归一：预警 1.0 / 分钟 0.8 / 预报 0.9 / AQI 国标 0.9 / Geo 0.8）。
  double _quality(ProviderDescriptor p, Capability capability) {
    final has = p.capabilities.has(capability);
    if (!has) return 0;
    switch (capability) {
      case Capability.alert:
        return 1.0;
      case Capability.minutely:
        return 0.8;
      case Capability.forecast:
      case Capability.hourly:
      case Capability.daily:
        return 0.9;
      case Capability.aqiCn:
        return 0.9;
      case Capability.geocode:
        return 0.8;
      case Capability.indices:
      case Capability.typhoon:
        return 0.6;
    }
  }

  /// 单次成本归一：0.0007 → 0.1 档，0 → 0，0.003 → 0.43。
  static double _normalizeCost(double yuanPerCall) {
    if (yuanPerCall <= 0) return 0;
    const maxCost = 0.007; // 归一上界（10 倍和风首档，覆盖台风分组）
    final v = yuanPerCall / maxCost;
    return v > 1 ? 1 : v;
  }
}

/// S-03 降级链的一步。
enum DegradeLevel { primary, backup, cached, unavailable }

class DegradeDecision {
  const DegradeDecision({
    required this.level,
    this.providerId,
    this.reason,
    this.forceCacheOnly = false,
  });

  final DegradeLevel level;
  final String? providerId;
  final String? reason;

  /// 双源连续失败冷却期内只用缓存（用户手动下拉可强制透传一次）。
  final bool forceCacheOnly;
}

/// S-03 降级链：主源 → 备源 → 缓存 → UNAVAILABLE。
///
/// 同一能力连续 3 次双源失败 → 进入冷却（E-07），只用缓存 5 分钟。
class FallbackChain {
  const FallbackChain({this.cooldownSeconds = 300});

  final int cooldownSeconds;

  DegradeDecision decide({
    required bool primaryOk,
    required bool backupOk,
    required bool hasCache,
    required bool inCooldown,
    required bool userForcedRefresh,
  }) {
    if (inCooldown && !userForcedRefresh) {
      return const DegradeDecision(
        level: DegradeLevel.cached,
        reason: 'cooldown',
        forceCacheOnly: true,
      );
    }
    if (primaryOk) return const DegradeDecision(level: DegradeLevel.primary);
    if (backupOk) {
      return const DegradeDecision(
        level: DegradeLevel.backup,
        reason: 'primary_failed',
      );
    }
    if (hasCache) {
      return const DegradeDecision(
        level: DegradeLevel.cached,
        reason: 'both_failed',
      );
    }
    return const DegradeDecision(
      level: DegradeLevel.unavailable,
      reason: 'both_failed_no_cache',
    );
  }
}

/// 距离工具的再导出，避免调用方 import 两处（S-01 的地域判定将来可能按距离）。
double distanceKm(GeoPoint a, GeoPoint b) => haversineKm(a, b);
