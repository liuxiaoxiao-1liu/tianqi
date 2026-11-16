import '../../domain/models/geo_point.dart';
import '../../domain/provider/capability.dart';
import '../../domain/provider/s01_router.dart';
import '../../domain/provider/weather_provider.dart';
import '../health/provider_health.dart';

/// S-01 / S-03 的运行时注册表：把「已实现的源」集中管理，按能力位路由。
///
/// 当前只有和风天气一个实现（唯一数据源）：路由结果恒为它；保留注册表是为了
/// S-08 灰度/回滚与 S-05 双跑在迁移期仍可复用，不为多源假设写死调用点。
class ProviderRegistry {
  ProviderRegistry({
    required List<WeatherProvider> providers,
    ProviderHealthTracker? health,
    this.budgetExhausted = false,
  }) : _providers = List.unmodifiable(providers),
       health = health ?? ProviderHealthTracker();

  final List<WeatherProvider> _providers;
  final ProviderHealthTracker health;
  final bool budgetExhausted;

  List<WeatherProvider> get providers => List.unmodifiable(_providers);

  List<ProviderDescriptor> get descriptors =>
      _providers.map((p) => p.descriptor).toList();

  /// 全部候选（当前只有已实现的源）。保留该入口给 S-08 切换评估。
  List<ProviderDescriptor> get allDescriptors => descriptors;

  /// 路由：返回能提供该能力的最佳已实现源；没有则 null（CacheOnly）。
  WeatherProvider? route(
    Capability capability,
    GeoPoint coords, {
    required int now,
  }) {
    final descriptorsList = allDescriptors;

    // 只对已实现的源做健康度打分。
    final healthList = <ProviderHealth>[];
    for (final p in _providers) {
      healthList.add(
        ProviderHealth(
          providerId: p.descriptor.id,
          capability: capability,
          successRate: 1.0,
        ),
      );
    }

    final selected = SourceRouter(budgetExhausted: budgetExhausted).select(
      capability: capability,
      coords: coords,
      providers: descriptorsList,
      health: healthList,
      now: now,
    );
    if (selected == null) return null;

    for (final p in _providers) {
      if (p.descriptor.id == selected.id) {
        if (health.isDegraded(p.descriptor.id, capability, now)) return null;
        return p;
      }
    }
    return null;
  }

  /// S-02：某个已实现源的实测能力位。
  CapabilitySet capabilitiesOf(WeatherProvider provider) =>
      provider.capabilities;

  /// 所有已实现源的署名（合规：逐源标注）。
  List<String> get attributions =>
      _providers.map((p) => p.attribution).toList();
}
