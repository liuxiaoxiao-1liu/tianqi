import '../../core/units.dart';
import '../data/t02_missing.dart';
import '../time/t01_time_base.dart';
import '../units/t05_convert.dart';

/// 显示样式（T-06）。
enum ValueStyle {
  temperature,
  wind,
  pressure,
  percent,
  uv,
  aqi,
  distance,
  precip,
}

/// T-06 数值格式化与舍入。
///
/// 规则必须全局统一，否则会出现「20」和「20.0」并排。
class ValueFormatter {
  const ValueFormatter({this.converter = const UnitConverter()});

  final UnitConverter converter;

  /// round half away from zero（不用银行家舍入）。
  static double roundHalfAwayFromZero(double x) {
    if (x.isNaN || x.isInfinite) return x;
    return x < 0 ? -((-x) + 0.5).floorToDouble() : (x + 0.5).floorToDouble();
  }

  /// 负零消除 + 定点小数。
  ///
  /// 关键：必须**先按小数位缩放再做 half-away-from-zero 取整**，
  /// 否则先取整会把 9.256 干成 9.0，所有 1 位小数样式（m/s、UV、距离、降水）全错。
  static String fixed(double x, int decimals) {
    if (x.isNaN || x.isInfinite) return kAbsentDash;
    var factor = 1.0;
    for (var i = 0; i < decimals; i++) {
      factor *= 10;
    }
    final scaled = roundHalfAwayFromZero(x * factor);
    var v = scaled / factor;
    // 负零消除：-0.4 → "0"，-0.5 → "-1"（half away from zero）
    if (v == 0) v = 0.0;
    return v.toStringAsFixed(decimals);
  }

  /// 按样式输出「数值 + 单位」，单位符号与数值之间**不加空格**。
  String format(
    double? value,
    ValueStyle style, {
    UnitSet units = UnitSet.metric,
  }) {
    if (value == null || value.isNaN || value.isInfinite) return kAbsentDash;
    switch (style) {
      case ValueStyle.temperature:
        return '${fixed(converter.convertTemperature(value, units.temp), 0)}${units.temp.symbol}';
      case ValueStyle.wind:
        final v = converter.convertWind(value, units.wind);
        final decimals = units.wind == WindUnit.ms ? 1 : 0;
        return '${fixed(v, decimals)}${units.wind.symbol}';
      case ValueStyle.pressure:
        return '${fixed(converter.convertPressure(value, units.pressure), 0)}${units.pressure.symbol}';
      case ValueStyle.percent:
        return '${fixed(value, 0)}%';
      case ValueStyle.uv:
        return fixed(value, 1);
      case ValueStyle.aqi:
        return fixed(value, 0);
      case ValueStyle.distance:
        final km = value;
        return km < 10 ? '${fixed(km, 1)}km' : '${fixed(km, 0)}km';
      case ValueStyle.precip:
        final v = converter.convertPrecip(value, units.precip);
        final decimals = units.precip == PrecipUnit.inch ? 2 : 1;
        return '${fixed(v, decimals)}${units.precip.symbol}';
    }
  }

  /// 相对时间（「数据多久前更新」）。
  ///
  /// 「同本地日」「昨天」用 T-01 的 localDayStart 判定，不用 24 小时差。
  String relativeTime(int now, int t, String tz, TimeBase timeBase) {
    final delta = now - t;
    if (delta < 0) {
      // 时钟回拨或服务端时间超前：按「刚刚」处理，不显示负时间。
      return '刚刚';
    }
    if (delta < 60) return '刚刚';
    if (delta < 3600) return '${delta ~/ 60} 分钟前';
    if (timeBase.isSameLocalDay(t, now, tz)) {
      return '${timeBase.hhmm(t, tz)} 更新';
    }
    final yesterday = timeBase.localDayStart(now, tz) - 86400;
    if (timeBase.localDayStart(t, tz) == yesterday) {
      return '昨天 ${timeBase.hhmm(t, tz)}';
    }
    return timeBase.mmddhhmm(t, tz);
  }

  /// 星期文案（7 天列表用）。
  static String weekdayZh(int localWeekday) =>
      const ['周一', '周二', '周三', '周四', '周五', '周六', '周日'][(localWeekday - 1) % 7];

  /// 时段问候 + 日期标题（主屏顶部）。
  String dateHeader(int now, String tz, TimeBase timeBase) {
    final md = timeBase.mmdd(now, tz);
    final wd = weekdayZh(timeBase.localWeekday(now, tz));
    return '$md $wd';
  }
}
