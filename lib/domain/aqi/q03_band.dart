/// AQI 分档（Q-03）。
enum AqiBand { excellent, good, light, moderate, heavy, severe, unknown }

class AqiBandInfo {
  const AqiBandInfo({
    required this.band,
    required this.colorKey,
    required this.label,
    required this.advice,
  });

  final AqiBand band;

  /// 颜色只给 token key，具体色值由主题层决定（不在数据层硬编码视觉）。
  final String colorKey;
  final String label;
  final String advice;
}

const Map<AqiBand, AqiBandInfo> kAqiBands = {
  AqiBand.excellent: AqiBandInfo(
    band: AqiBand.excellent,
    colorKey: 'aqi.green',
    label: '优',
    advice: '可正常户外活动',
  ),
  AqiBand.good: AqiBandInfo(
    band: AqiBand.good,
    colorKey: 'aqi.yellow',
    label: '良',
    advice: '敏感人群减少高强度户外',
  ),
  AqiBand.light: AqiBandInfo(
    band: AqiBand.light,
    colorKey: 'aqi.orange',
    label: '轻度污染',
    advice: '敏感人群减少户外',
  ),
  AqiBand.moderate: AqiBandInfo(
    band: AqiBand.moderate,
    colorKey: 'aqi.red',
    label: '中度污染',
    advice: '一般人群减少户外',
  ),
  AqiBand.heavy: AqiBandInfo(
    band: AqiBand.heavy,
    colorKey: 'aqi.purple',
    label: '重度污染',
    advice: '建议留在室内',
  ),
  AqiBand.severe: AqiBandInfo(
    band: AqiBand.severe,
    colorKey: 'aqi.maroon',
    label: '严重污染',
    advice: '避免户外',
  ),
  AqiBand.unknown: AqiBandInfo(
    band: AqiBand.unknown,
    colorKey: 'aqi.unknown',
    label: '—',
    advice: '',
  ),
};

/// 右闭区间分档：0–50 / 51–100 / 101–150 / 151–200 / 201–300 / >300。
/// 边界归入较轻一档（50 归「优」）。>500 钳制到严重。
AqiBand aqiBandOf(int? aqi) {
  if (aqi == null || aqi < 0) return AqiBand.unknown;
  if (aqi <= 50) return AqiBand.excellent;
  if (aqi <= 100) return AqiBand.good;
  if (aqi <= 150) return AqiBand.light;
  if (aqi <= 200) return AqiBand.moderate;
  if (aqi <= 300) return AqiBand.heavy;
  return AqiBand.severe;
}

AqiBandInfo aqiBandInfo(int? aqi) => kAqiBands[aqiBandOf(aqi)]!;

/// 欧洲 AQI 分档（Q-01 第 2 步兜底）：0–20 好 / 20–40 尚可 / 40–60 中等 / 60–80 差 / 80–100 很差 / >100 极差。
AqiBandInfo euAqiBandInfo(int? eaqi) {
  if (eaqi == null) return kAqiBands[AqiBand.unknown]!;
  if (eaqi <= 20) return kAqiBands[AqiBand.excellent]!;
  if (eaqi <= 40) return kAqiBands[AqiBand.good]!;
  if (eaqi <= 60) return kAqiBands[AqiBand.light]!;
  if (eaqi <= 80) return kAqiBands[AqiBand.moderate]!;
  if (eaqi <= 100) return kAqiBands[AqiBand.heavy]!;
  return kAqiBands[AqiBand.severe]!;
}
