import '../models/air_quality.dart';
import '../models/geocandidate.dart';
import 'capability.dart';

/// S-06 字段映射与单位归一。
///
/// 不同源字段名、单位、编码都不同，必须收敛到内部模型（docs/05-接口与数据契约.md）。
/// 缺失字段策略：按能力降级，不猜；**一律不允许用 0 填充**（T-02）。
class ProviderMapping {
  const ProviderMapping({
    required this.providerId,
    required this.timeFormat,
    required this.windUnit,
    required this.tempUnit,
    this.aqiIsOfficialCn = false,
    this.hasDaily = true,
  });

  final String providerId;

  /// 源的时间格式：`unixtime` / `iso8601_offset`。
  final String timeFormat;

  final String windUnit;
  final String tempUnit;

  /// 源直接给中国国标 AQI（跳过 Q-02）。
  final bool aqiIsOfficialCn;

  /// provider 缺 daily → 用 hourly 聚合出日高低（标记 aggregated）。
  final bool hasDaily;
}

/// ISO8601 带偏移字符串 → epoch 秒（T-01；和风 `2026-11-15T08:00+08:00`）。
///
/// 注意：和风不提供 IANA 名，IANA 由 GeoAPI 补（R-S5）。
int parseIso8601OffsetToEpoch(String value) {
  final s = value.trim();
  if (s.isEmpty) throw const FormatException('empty time');
  final withZ = s.endsWith('Z') ? s : s;
  final dt = DateTime.tryParse(withZ);
  if (dt == null) throw FormatException('bad iso8601: $value');
  return dt.millisecondsSinceEpoch ~/ 1000;
}

/// provider 缺 daily 时用 hourly 聚合日高低（S-06 边界），聚合结果必须标记来源。
class AggregatedDaily {
  const AggregatedDaily({
    required this.tMax,
    required this.tMin,
    required this.dayStart,
  });

  final double tMax;
  final double tMin;
  final int dayStart;
}

/// 按 dayStart 分组聚合 hourly 温度。
List<AggregatedDaily> aggregateDailyFromHourly({
  required List<int> times,
  required List<double?> temps,
  required int Function(int time) dayStartOf,
}) {
  final groups = <int, List<double>>{};
  for (var i = 0; i < times.length && i < temps.length; i++) {
    final t = temps[i];
    if (t == null) continue;
    groups.putIfAbsent(dayStartOf(times[i]), () => []).add(t);
  }
  final out = <AggregatedDaily>[];
  final keys = groups.keys.toList()..sort();
  for (final k in keys) {
    final values = groups[k]!;
    out.add(
      AggregatedDaily(
        tMax: values.reduce((a, b) => a > b ? a : b),
        tMin: values.reduce((a, b) => a < b ? a : b),
        dayStart: k,
      ),
    );
  }
  return out;
}

/// 能力位 → 缺失字段的降级说明（UI 标注「部分数据缺失」）。
String? missingDataNotice({
  required CapabilitySet capabilities,
  required bool hasAqi,
  required bool minutelyRequested,
}) {
  final notes = <String>[];
  if (!capabilities.has(Capability.aqiCn) && hasAqi) notes.add('AQI 为自算口径');
  if (!capabilities.has(Capability.minutely) && minutelyRequested) {
    notes.add('无分钟级降水');
  }
  return notes.isEmpty ? null : notes.join(' · ');
}

/// 校验浓度单位：内部恒为 μg/m³；若源给的是 mg/m³ 需显式转换。
AqHourPoint convertAqHourUnits(AqHourPoint p, {required bool coInMg}) {
  if (!coInMg) return p;
  return AqHourPoint(
    time: p.time,
    pm25: p.pm25,
    pm10: p.pm10,
    o3: p.o3,
    no2: p.no2,
    so2: p.so2,
    co: p.co == null ? null : p.co! * 1000,
  );
}

/// 和风 GeoAPI `type` → 内部 featureCode（L-03 的 `lBoost` 用同一套编码）。
const Map<String, String> _kQWeatherTypes = {
  'city': 'PPLA',
  'district': 'PPLA3',
  'scenic': 'PPL',
  'airport': 'AIRP',
  'port': 'SEA',
};

/// 和风 GeoAPI `city/lookup` 响应 → [GeoCandidate] 列表（S-06）。
///
/// 与 Open-Meteo 的差别（这就是换源的意义）：
/// - 有 `adm1/adm2/type/rank`，无需靠人口猜行政区；
/// - 有 `tz`，省掉一次时区推断；
/// - `rank` 作为人口缺失时的排序信号（见 L-03）；
/// - **不做本地索引/预下载**（docs/05-接口与数据契约.md 合规红线）：只在用户查询时实时请求。
List<GeoCandidate> geoCandidatesFromQWeather(Map<String, dynamic> json) {
  final raw = json['location'];
  final list = raw is List
      ? raw
      : (raw is Map<String, dynamic> ? <dynamic>[raw] : const <dynamic>[]);
  final out = <GeoCandidate>[];
  for (final item in list) {
    if (item is! Map<String, dynamic>) continue;
    final name = (item['name'] as String?)?.trim();
    final lat = double.tryParse('${item['lat'] ?? ''}');
    final lon = double.tryParse('${item['lon'] ?? ''}');
    if (name == null || name.isEmpty || lat == null || lon == null) continue;

    final idText = (item['id'] ?? '').toString();
    final type = (item['type'] ?? '').toString();
    out.add(
      GeoCandidate(
        id: int.tryParse(idText) ?? idText.hashCode,
        name: name,
        lat: lat,
        lon: lon,
        country: item['country'] as String?,
        // 和风不返回 ISO 国家码；国内搜索时用 range=cn 限定，这里只在明确「中国」时补 CN。
        countryCode: (item['country'] == '中国') ? 'CN' : null,
        admin1: item['adm1'] as String?,
        admin2: item['adm2'] as String?,
        timezone: item['tz'] as String?,
        featureCode: _kQWeatherTypes[type] ?? 'PPL',
        rank: int.tryParse((item['rank'] ?? '').toString()),
      ),
    );
  }
  return out;
}
