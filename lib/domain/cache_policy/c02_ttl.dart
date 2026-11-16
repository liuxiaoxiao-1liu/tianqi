/// 数据种类（C-02 分级 TTL）。
enum TtlKind { minutely, current, aqi, daily, search, alerts, indices, aqiTrend }

/// TTL 表（秒）。
///
/// TTL 必须以**主源实际更新周期**为上界：比源更新更快会刷新拿到同一份数据，白花钱。
const Map<TtlKind, int> kTtlSeconds = {
  TtlKind.minutely: 5 * 60,
  TtlKind.current: 10 * 60,
  TtlKind.aqi: 30 * 60,
  TtlKind.daily: 60 * 60,
  TtlKind.search: 24 * 60 * 60,
  // 预警：和风更新不定（官方发布为准），10 分钟内重复拉没有收益。
  TtlKind.alerts: 10 * 60,
  // 生活指数按天更新，6 小时足够，顺带避开「刚过零点还没出当天指数」。
  TtlKind.indices: 6 * 60 * 60,
  // 空气质量预报每小时更新一次。
  TtlKind.aqiTrend: 60 * 60,
};

int ttlOf(TtlKind kind) => kTtlSeconds[kind]!;

/// 是否新鲜。
///
/// 边界：设备时间被改到过去（`fetchedAt > now`）→ 视为过期，避免永久不刷新。
bool isFresh({
  required int fetchedAt,
  required TtlKind kind,
  required int now,
}) {
  if (fetchedAt > now) return false;
  return now - fetchedAt <= ttlOf(kind);
}

/// 任意分区是否过期（C-03 逐分区判定）。
bool sectionExpired({
  required int fetchedAt,
  required TtlKind kind,
  required int now,
}) => !isFresh(fetchedAt: fetchedAt, kind: kind, now: now);
