import '../../core/units.dart';

/// T-05 单位换算（显示层唯一入口）。
///
/// 约束：
/// - 输入输出都带单位类型（[Quantity]），禁止裸 double 跨层传递；
/// - 纯函数，同输入同输出，可缓存；
/// - 不做「显示时换回原单位」的反向路径，避免累积误差。
class UnitConverter {
  const UnitConverter();

  /// 温度：内部恒为 °C。
  double convertTemperature(double celsius, TempUnit to) {
    switch (to) {
      case TempUnit.celsius:
        return celsius;
      case TempUnit.fahrenheit:
        return celsius * 9 / 5 + 32;
    }
  }

  /// 风速：内部恒为 km/h。
  double convertWind(double kmh, WindUnit to) {
    switch (to) {
      case WindUnit.kmh:
        return kmh;
      case WindUnit.ms:
        return kmh / 3.6;
      case WindUnit.mph:
        return kmh / 1.609344;
      case WindUnit.knots:
        return kmh / 1.852;
    }
  }

  /// 气压：内部恒为 hPa。
  double convertPressure(double hpa, PressureUnit to) {
    switch (to) {
      case PressureUnit.hpa:
        return hpa;
      case PressureUnit.inhg:
        return hpa / 33.8639;
      case PressureUnit.mmhg:
        return hpa / 1.33322;
    }
  }

  /// 降水：内部恒为 mm。
  double convertPrecip(double mm, PrecipUnit to) {
    switch (to) {
      case PrecipUnit.mm:
        return mm;
      case PrecipUnit.inch:
        return mm / 25.4;
    }
  }

  /// 反算（测试与「输入框」场景用；常规渲染路径不使用）。
  double toCelsius(double value, TempUnit from) {
    switch (from) {
      case TempUnit.celsius:
        return value;
      case TempUnit.fahrenheit:
        return (value - 32) * 5 / 9;
    }
  }

  double toKmh(double value, WindUnit from) {
    switch (from) {
      case WindUnit.kmh:
        return value;
      case WindUnit.ms:
        return value * 3.6;
      case WindUnit.mph:
        return value * 1.609344;
      case WindUnit.knots:
        return value * 1.852;
    }
  }
}
