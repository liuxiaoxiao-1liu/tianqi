/// AQI 口径（Q-01）。
enum AqiStandard {
  /// 数据源直接给的中国国标 AQI（和风）。
  cnOfficial,

  /// 用六项浓度自算（HJ 633-2012）。
  cnComputed,

  /// 欧洲 AQI（降级兜底）。
  eu,

  /// 无可用数据 → 整块隐藏。
  none,
}

/// 污染物（Q-02 / Q-04）。
enum Pollutant { pm25, pm10, o3, no2, so2, co }

/// 单污染物 IAQI 项。
class AqiItem {
  const AqiItem({
    required this.pollutant,
    required this.iaqi,
    required this.concentration,
    this.isPrimary = false,
  });

  final Pollutant pollutant;
  final int iaqi;

  /// 参与计算的原单位浓度（CO 为 mg/m³ 之外保持 μg/m³，见 Q-02）。
  final double concentration;

  final bool isPrimary;

  AqiItem copyWith({bool? isPrimary}) => AqiItem(
    pollutant: pollutant,
    iaqi: iaqi,
    concentration: concentration,
    isPrimary: isPrimary ?? this.isPrimary,
  );

  static String label(Pollutant p) => switch (p) {
    Pollutant.pm25 => 'PM2.5',
    Pollutant.pm10 => 'PM10',
    Pollutant.o3 => 'O₃',
    Pollutant.no2 => 'NO₂',
    Pollutant.so2 => 'SO₂',
    Pollutant.co => 'CO',
  };
}

/// Q-02 的输出。
class AqiResult {
  const AqiResult({
    required this.aqi,
    this.primary,
    this.items = const [],
    this.windowShort = false,
  });

  final int aqi;
  final Pollutant? primary;
  final List<AqiItem> items;

  /// 数据不足 24 点（新城市首日）→ 卡片标注。
  final bool windowShort;
}

/// Q-01 的输出：口径 + 数值 + 分档 + 污染物。
class AqiReading {
  const AqiReading({
    required this.standard,
    this.value,
    this.primary,
    this.items = const [],
    this.windowShort = false,
  });

  final AqiStandard standard;
  final int? value;
  final Pollutant? primary;
  final List<AqiItem> items;
  final bool windowShort;

  bool get isAvailable => standard != AqiStandard.none && value != null;
}
