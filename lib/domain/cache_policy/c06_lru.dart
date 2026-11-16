import '../models/day_point.dart';
import '../models/forecast_data.dart';
import '../models/hour_point.dart';

/// 一条缓存条目的访问元数据（C-06）。
class CacheEntryMeta {
  const CacheEntryMeta({
    required this.key,
    required this.lastAccess,
    this.bytes = 0,
  });

  final String key;
  final int lastAccess;
  final int bytes;

  CacheEntryMeta copyWith({int? lastAccess, int? bytes}) => CacheEntryMeta(
    key: key,
    lastAccess: lastAccess ?? this.lastAccess,
    bytes: bytes ?? this.bytes,
  );
}

/// C-06 LRU 淘汰：超容量时按 lastAccess 升序**批量**淘汰 `ceil(capacity*0.2)` 条
/// （批量避免每次写入都触发淘汰抖动）。并列时按 key 字典序保证确定性。
List<String> selectEvictions({
  required List<CacheEntryMeta> entries,
  required int capacity,
  int? now,
}) {
  if (entries.length <= capacity) return const [];
  final sorted = [...entries]
    ..sort((a, b) {
      final byTime = a.lastAccess.compareTo(b.lastAccess);
      if (byTime != 0) return byTime;
      return a.key.compareTo(b.key);
    });
  final need = (capacity * 0.2).ceil();
  final overflow = entries.length - capacity;
  final count = overflow > need ? overflow : need;
  return sorted.take(count).map((e) => e.key).toList();
}

/// shadow 条目单独命名空间、单独计数，**不计入 20 条容量**（C-06）。
const int kShadowCapacity = 40;
const int kMainCacheCapacity = 20;
const int kMaxEntryBytes = 64 * 1024;

/// 写入前裁剪：`hourly → 48 点`，再 `daily → 7 天`，直到 <= 64KB 或不可再裁。
ForecastData trimForecast(
  ForecastData data, {
  int maxHourly = 48,
  int maxDaily = 7,
}) {
  final hourly = data.hourly.length > maxHourly
      ? data.hourly.sublist(0, maxHourly)
      : data.hourly;
  final daily = data.daily.length > maxDaily
      ? data.daily.sublist(0, maxDaily)
      : data.daily;
  if (identical(hourly, data.hourly) && identical(daily, data.daily)) {
    return data;
  }
  return ForecastData(
    current: data.current,
    hourly: hourly,
    daily: daily,
    timezone: data.timezone,
    utcOffsetSeconds: data.utcOffsetSeconds,
    units: data.units,
  );
}

/// 粗估序列化体积（字符数 ≈ 字节数的保守上界，仅用于裁剪判定）。
int estimateForecastBytes(ForecastData data) {
  final json = data.toApiJson();
  return _estimate(json);
}

int _estimate(Object? value) {
  if (value == null) return 4;
  if (value is num) return 8;
  if (value is String) return value.length + 2;
  if (value is List) {
    return 2 + value.fold<int>(0, (sum, e) => sum + 1 + _estimate(e));
  }
  if (value is Map) {
    return 2 +
        value.entries.fold<int>(
          0,
          (sum, e) =>
              sum + _estimate(e.key.toString()) + 2 + _estimate(e.value),
        ) +
        value.length;
  }
  return 8;
}

/// 逐级裁剪直到落入预算。
ForecastData trimToBudget(ForecastData data, {int maxBytes = kMaxEntryBytes}) {
  var result = trimForecast(data, maxHourly: 48, maxDaily: 7);
  if (estimateForecastBytes(result) <= maxBytes) return result;

  result = trimForecast(result, maxHourly: 24, maxDaily: 7);
  if (estimateForecastBytes(result) <= maxBytes) return result;

  result = trimForecast(result, maxHourly: 24, maxDaily: 3);
  return result;
}

/// 便于测试：裁剪后是否仍超限（不可再裁时调用方应丢弃该条）。
bool exceedsBudget(ForecastData data, {int maxBytes = kMaxEntryBytes}) =>
    estimateForecastBytes(data) > maxBytes;

/// 供 UI 使用的「小时点是否可用」判定（T-02 元素级缺失）。
List<HourPoint> usableHours(List<HourPoint> points) =>
    points.where((p) => p.tempC != null).toList();

/// 供 UI 使用的「日点是否可用」。
List<DayPoint> usableDays(List<DayPoint> points) =>
    points.where((p) => p.tMaxC != null || p.tMinC != null).toList();
