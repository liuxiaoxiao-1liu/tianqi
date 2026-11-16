import '../models/weather_kind.dart';

/// W-01 WMO 代码归一。
///
/// 把 0–99 收成有限枚举，后续所有逻辑只认枚举。
/// 优先级（先匹配先返回）：对流 > 阵性 > 固态 > 冻性 > 液性 > 雾 > 云量。
/// 为什么：雷暴天常同时满足降水与云量特征，用户感知最强的是「打雷」，所以对流优先；
/// 同理雨优先于阴。
const List<({int lo, int hi, WeatherKind kind})> _wmoTable = [
  (lo: 95, hi: 99, kind: WeatherKind.thunder),
  (lo: 85, hi: 86, kind: WeatherKind.snowShowers),
  (lo: 80, hi: 82, kind: WeatherKind.showers),
  (lo: 71, hi: 77, kind: WeatherKind.snow),
  (lo: 66, hi: 67, kind: WeatherKind.freezingRain),
  (lo: 61, hi: 65, kind: WeatherKind.rain),
  (lo: 56, hi: 57, kind: WeatherKind.freezingDrizzle),
  (lo: 51, hi: 55, kind: WeatherKind.drizzle),
  (lo: 45, hi: 48, kind: WeatherKind.fog),
  (lo: 3, hi: 3, kind: WeatherKind.overcast),
  (lo: 2, hi: 2, kind: WeatherKind.partly),
  (lo: 1, hi: 1, kind: WeatherKind.mostlyClear),
  (lo: 0, hi: 0, kind: WeatherKind.clear),
];

/// 未知码（100 / -1 / null）→ UNKNOWN：中性图标 + 「未知天气」，不猜。
WeatherKind weatherKindOf(int? code) {
  if (code == null) return WeatherKind.unknown;
  for (final row in _wmoTable) {
    if (code >= row.lo && code <= row.hi) return row.kind;
  }
  return WeatherKind.unknown;
}

/// 是否降水类天气（W-16 判断是否需要带伞的补充条件）。
bool isPrecipitating(WeatherKind kind) => const {
  WeatherKind.drizzle,
  WeatherKind.freezingDrizzle,
  WeatherKind.rain,
  WeatherKind.freezingRain,
  WeatherKind.snow,
  WeatherKind.showers,
  WeatherKind.snowShowers,
  WeatherKind.thunder,
}.contains(kind);
