/// 单位类型与带单位的量（T-05）。
///
/// 约束（docs/03-算法.md / T-05）：内部单位恒定（°C / km/h / hPa / mm / μg/m³），
/// 换算只发生在显示出口，且输入输出都带单位类型，禁止裸 double 跨层传递。
library;

/// 温度单位。
enum TempUnit {
  celsius('°C'),
  fahrenheit('°F');

  const TempUnit(this.symbol);
  final String symbol;
}

/// 风速单位。
enum WindUnit {
  kmh('km/h'),
  ms('m/s'),
  mph('mph'),
  knots('kn');

  const WindUnit(this.symbol);
  final String symbol;
}

/// 气压单位。
enum PressureUnit {
  hpa('hPa'),
  inhg('inHg'),
  mmhg('mmHg');

  const PressureUnit(this.symbol);
  final String symbol;
}

/// 降水单位。
enum PrecipUnit {
  mm('mm'),
  inch('in');

  const PrecipUnit(this.symbol);
  final String symbol;
}

/// 一套显示单位（设置页可整体切换，C-01：不进缓存键）。
class UnitSet {
  const UnitSet({
    this.temp = TempUnit.celsius,
    this.wind = WindUnit.kmh,
    this.pressure = PressureUnit.hpa,
    this.precip = PrecipUnit.mm,
  });

  static const UnitSet metric = UnitSet();
  static const UnitSet imperial = UnitSet(
    temp: TempUnit.fahrenheit,
    wind: WindUnit.mph,
    pressure: PressureUnit.inhg,
    precip: PrecipUnit.inch,
  );

  final TempUnit temp;
  final WindUnit wind;
  final PressureUnit pressure;
  final PrecipUnit precip;

  UnitSet copyWith({
    TempUnit? temp,
    WindUnit? wind,
    PressureUnit? pressure,
    PrecipUnit? precip,
  }) => UnitSet(
    temp: temp ?? this.temp,
    wind: wind ?? this.wind,
    pressure: pressure ?? this.pressure,
    precip: precip ?? this.precip,
  );

  @override
  bool operator ==(Object other) =>
      other is UnitSet &&
      other.temp == temp &&
      other.wind == wind &&
      other.pressure == pressure &&
      other.precip == precip;

  @override
  int get hashCode => Object.hash(temp, wind, pressure, precip);
}

/// 带单位的数值。用于显示出口，避免「裸 double 到底是 °C 还是 °F」的歧义。
class Quantity<U> {
  const Quantity(this.value, this.unit);

  final double value;
  final U unit;

  @override
  bool operator ==(Object other) =>
      other is Quantity<U> && other.value == value && other.unit == unit;

  @override
  int get hashCode => Object.hash(value, unit);

  @override
  String toString() => '$value $unit';
}
