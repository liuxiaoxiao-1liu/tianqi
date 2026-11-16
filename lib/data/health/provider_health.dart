import '../../core/result.dart';
import '../../domain/provider/capability.dart';

/// E-07 外部服务失效应对：按 **(providerId, capability)** 维护健康度。
///
/// 不能只按 host：同一 host 的预报正常、空气质量挂掉是常见情况。
/// ```
/// f == 1..2 → 正常重试（C-05）
/// f >= 3  → 该端点进入「降级域」，仅用缓存，不再主动请求，等待 5min 冷却
/// 冷却后探测一次成功 → 恢复；失败 → 冷却翻倍（上限 30min）
/// ```
class ProviderHealthTracker {
  ProviderHealthTracker({
    this.cooldownBaseSeconds = 300,
    this.cooldownMaxSeconds = 1800,
  });

  final int cooldownBaseSeconds;
  final int cooldownMaxSeconds;

  final Map<String, _HealthEntry> _entries = {};

  static String _key(String providerId, Capability cap) =>
      '$providerId|${cap.name}';

  bool isDegraded(String providerId, Capability cap, int now) {
    final e = _entries[_key(providerId, cap)];
    if (e == null) return false;
    final until = e.cooldownUntil;
    return until != null && now < until;
  }

  int consecutiveFailures(String providerId, Capability cap) =>
      _entries[_key(providerId, cap)]?.failures ?? 0;

  int? cooldownUntil(String providerId, Capability cap) =>
      _entries[_key(providerId, cap)]?.cooldownUntil;

  /// 记录成功：清空失败计数与冷却。
  void recordSuccess(String providerId, Capability cap) {
    _entries[_key(providerId, cap)] = const _HealthEntry(
      failures: 0,
      successRate: 1.0,
    );
  }

  /// 记录失败并返回更新后的状态。
  void recordFailure(
    String providerId,
    Capability cap,
    int now,
    AppError error,
  ) {
    final key = _key(providerId, cap);
    final prev =
        _entries[key] ?? const _HealthEntry(failures: 0, successRate: 1.0);
    final failures = prev.failures + 1;
    int? cooldownUntil = prev.cooldownUntil;

    if (failures >= 3) {
      // 冷却翻倍：第 3 次失败 → 5min；冷却失败后再失败 → 10min → 20min → 30min（上限）。
      final streak = prev.cooldownStreak + 1;
      final seconds = (cooldownBaseSeconds * (1 << (streak - 1))).clamp(
        0,
        cooldownMaxSeconds,
      );
      cooldownUntil = now + seconds;
      _entries[key] = _HealthEntry(
        failures: failures,
        successRate: _decay(prev.successRate),
        cooldownUntil: cooldownUntil,
        cooldownStreak: streak,
      );
      return;
    }

    _entries[key] = _HealthEntry(
      failures: failures,
      successRate: _decay(prev.successRate),
      cooldownUntil: cooldownUntil,
      cooldownStreak: prev.cooldownStreak,
    );
  }

  static double _decay(double rate) => (rate - 0.2).clamp(0.0, 1.0);

  void reset() => _entries.clear();

  /// 便于测试：导出全部状态。
  Map<String, ({int failures, int? cooldownUntil})> snapshot() => {
    for (final e in _entries.entries)
      e.key: (failures: e.value.failures, cooldownUntil: e.value.cooldownUntil),
  };
}

class _HealthEntry {
  const _HealthEntry({
    required this.failures,
    required this.successRate,
    this.cooldownUntil,
    this.cooldownStreak = 0,
  });

  final int failures;
  final double successRate;
  final int? cooldownUntil;
  final int cooldownStreak;
}
