import '../models/air_quality.dart';
import 'aqi_types.dart';
import 'q02_china_aqi.dart';
import 'q03_band.dart';

/// Q-01 口径决策与降级链。
///
/// 顺序：
/// 0. 数据源直接提供官方中国国标 AQI → CN_OFFICIAL，直接用源值（官方口径优先于自算）；
/// 1. 有 pm2_5 & pm10 的逐小时浓度 → CN，走 Q-02 自算；
/// 2. 否则有 european_aqi → EU，直接分档；
/// 3. 都没有 → NONE，整块隐藏（不显示占位数字）。
///
/// 为什么不用 US AQI 做兜底：US AQI 对中国用户是陌生刻度（同样的空气数字更小），
/// 混用两种口径会让用户以为是数据错误。
AqiReading decideAqi({required AirQuality? aq, required int now}) {
  if (aq == null) return const AqiReading(standard: AqiStandard.none);

  // 0. 官方中国国标（和风）：数值以官方为准；污染物明细用实况浓度单点自算，
  //    只用于展示首要污染物与分项 IAQI（不改变官方 AQI 值本身）。
  if (aq.cnAqi != null) {
    final single = _singlePointAqi(aq);
    final items = aq.hourly.isEmpty
        ? (single?.items ?? const <AqiItem>[])
        : _itemsFromHourly(aq.hourly, now);
    return AqiReading(
      standard: AqiStandard.cnOfficial,
      value: aq.cnAqi,
      primary: single?.primary,
      items: items,
    );
  }

  // 1. 自算：需要逐小时浓度
  if (aq.hourly.isNotEmpty) {
    final computed = computeChinaAqi(hourly: aq.hourly, now: now);
    if (computed != null) {
      return AqiReading(
        standard: AqiStandard.cnComputed,
        value: computed.aqi,
        primary: computed.primary,
        items: computed.items,
        windowShort: computed.windowShort,
      );
    }
  }

  // 1b. 只有实况浓度没有逐小时序列：用实况单点自算（Q-01 边界「部分数据缺失」）。
  final singlePoint = _singlePointAqi(aq);
  if (singlePoint != null) {
    return AqiReading(
      standard: AqiStandard.cnComputed,
      value: singlePoint.aqi,
      primary: singlePoint.primary,
      items: singlePoint.items,
      windowShort: true,
    );
  }

  // 2. 欧洲 AQI
  if (aq.eaqi != null) {
    return AqiReading(standard: AqiStandard.eu, value: aq.eaqi);
  }

  // 3. 都没有
  return const AqiReading(standard: AqiStandard.none);
}

List<AqiItem> _itemsFromHourly(List<AqHourPoint> hourly, int now) {
  final computed = computeChinaAqi(hourly: hourly, now: now);
  return computed?.items ?? const [];
}

AqiResult? _singlePointAqi(AirQuality aq) {
  final items = <AqiItem>[];
  void add(Pollutant p, double? conc) {
    if (conc == null) return;
    items.add(
      AqiItem(pollutant: p, iaqi: iaqiOf(p, conc), concentration: conc),
    );
  }

  add(Pollutant.pm25, aq.pm25);
  add(Pollutant.pm10, aq.pm10);
  add(Pollutant.o3, aq.o3);
  add(Pollutant.no2, aq.no2);
  add(Pollutant.so2, aq.so2);
  // CO 实况为 μg/m³ → mg/m³
  add(Pollutant.co, aq.co == null ? null : aq.co! / 1000);

  if (items.isEmpty) return null;
  var aqi = 0;
  Pollutant? primary;
  for (final item in items) {
    if (item.iaqi > aqi) {
      aqi = item.iaqi;
      primary = item.pollutant;
    }
  }
  return AqiResult(
    aqi: aqi,
    primary: aqi > 50 ? primary : null,
    items: items,
    windowShort: true,
  );
}

/// 分档入口（供 UI 或 ViewData 调用，避免两处口径）。
AqiBandInfo bandOf(AqiReading reading) => reading.standard == AqiStandard.eu
    ? euAqiBandInfo(reading.value)
    : aqiBandInfo(reading.value);
