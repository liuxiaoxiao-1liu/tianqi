import 'dart:math' as math;

/// T-03 响应校验（四道闸门）。
///
/// 外部接口返回的东西不可信，必须在入库前拦下「错城市、错单位、错长度、错时间」四类问题。
/// 策略：`Invalid` 不写缓存、不覆盖现有缓存（保住旧数据更利于用户）。
class T03Result {
  const T03Result.valid() : valid = true, reason = null;

  const T03Result.invalid(String this.reason) : valid = false;

  final bool valid;
  final String? reason;

  @override
  String toString() => valid ? 'T03(valid)' : 'T03(invalid: $reason)';
}

/// 请求侧参数（用于闸门 1 的坐标回显比对）。
class T03Request {
  const T03Request({
    required this.lat,
    required this.lon,
    required this.now,
    this.expectCelsius = true,
    this.expectKmh = true,
    this.expectUnixtime = true,
  });

  final double lat;
  final double lon;
  final int now;
  final bool expectCelsius;
  final bool expectKmh;
  final bool expectUnixtime;
}

/// 坐标回显容差：0.05°（实测请求 30.294 回显 30.280952，差 0.013；
/// 容差 0.01 会把所有合法响应误判为异常）。
const double kCoordToleranceDeg = 0.05;

/// 越界点占比超过 5% 判 Invalid。
const double kInsaneRatioLimit = 0.05;

class T03Validator {
  const T03Validator();

  T03Result validateForecast(Map<String, dynamic> json, T03Request req) {
    // ---- 闸门 1：坐标回显（防缓存串城市）----
    final lat = (json['latitude'] as num?)?.toDouble();
    final lon = (json['longitude'] as num?)?.toDouble();
    if (lat == null || lon == null) {
      return const T03Result.invalid('coordinate_missing');
    }
    if ((lat - req.lat).abs() > kCoordToleranceDeg ||
        (lon - req.lon).abs() > kCoordToleranceDeg) {
      return T03Result.invalid(
        'coordinate_mismatch:($lat,$lon) vs (${req.lat},${req.lon})',
      );
    }

    // ---- 闸门 2：单位一致性 ----
    final currentUnits = json['current_units'] as Map<String, dynamic>?;
    final hourlyUnits = json['hourly_units'] as Map<String, dynamic>?;
    final dailyUnits = json['daily_units'] as Map<String, dynamic>?;
    if (req.expectUnixtime) {
      final timeUnit = currentUnits?['time'];
      if (timeUnit != 'unixtime' && timeUnit != null) {
        return T03Result.invalid('unit_drift:time=$timeUnit');
      }
    }
    if (req.expectCelsius) {
      final t = currentUnits?['temperature_2m'];
      if (t != '°C' && t != null) {
        return T03Result.invalid('unit_drift:temperature_2m=$t');
      }
      final dMax = dailyUnits?['temperature_2m_max'];
      if (dMax != '°C' && dMax != null) {
        return T03Result.invalid('unit_drift:daily.temperature_2m_max=$dMax');
      }
    }
    if (req.expectKmh) {
      final w = hourlyUnits?['wind_speed_10m'];
      if (w != 'km/h' && w != null) {
        return T03Result.invalid('unit_drift:wind_speed_10m=$w');
      }
    }

    // ---- 闸门 3：数组等长与单调 ----
    final current = json['current'] as Map<String, dynamic>?;
    if (current == null) return const T03Result.invalid('current_missing');
    if (current['temperature_2m'] == null) {
      return const T03Result.invalid('shape_mismatch:current.temperature_2m');
    }
    if (current['weather_code'] == null) {
      return const T03Result.invalid('shape_mismatch:current.weather_code');
    }

    final hourly = json['hourly'] as Map<String, dynamic>?;
    final daily = json['daily'] as Map<String, dynamic>?;
    if (hourly == null || daily == null) {
      return const T03Result.invalid('shape_mismatch:sections_missing');
    }

    final hourlyTime = (hourly['time'] as List<dynamic>? ?? const [])
        .cast<num>()
        .map((e) => e.toInt())
        .toList();
    if (hourlyTime.isEmpty) {
      return const T03Result.invalid('shape_mismatch:hourly.time_empty');
    }

    for (final key in const [
      'temperature_2m',
      'weather_code',
      'precipitation_probability',
      'pressure_msl',
      'cloud_cover',
      'relative_humidity_2m',
      'wind_speed_10m',
    ]) {
      final arr = hourly[key];
      if (arr is List && arr.length != hourlyTime.length) {
        return T03Result.invalid(
          'shape_mismatch:hourly.$key(${arr.length})!=time(${hourlyTime.length})',
        );
      }
    }
    if (!_monotonic(hourlyTime, const [3600])) {
      return const T03Result.invalid(
        'shape_mismatch:hourly.time_not_increasing_step3600',
      );
    }

    final dailyTime = (daily['time'] as List<dynamic>? ?? const [])
        .cast<num>()
        .map((e) => e.toInt())
        .toList();
    if (dailyTime.isEmpty) {
      return const T03Result.invalid('shape_mismatch:daily.time_empty');
    }
    if (!_monotonic(dailyTime, const [86400, 82800, 90000])) {
      return const T03Result.invalid('shape_mismatch:daily.time_step_invalid');
    }
    for (final key in const [
      'weather_code',
      'temperature_2m_max',
      'temperature_2m_min',
      'sunrise',
      'sunset',
      'uv_index_max',
      'precipitation_probability_max',
      'wind_speed_10m_max',
      'daylight_duration',
    ]) {
      final arr = daily[key];
      if (arr is List && arr.length != dailyTime.length) {
        return T03Result.invalid(
          'shape_mismatch:daily.$key(${arr.length})!=time(${dailyTime.length})',
        );
      }
    }

    // ---- 闸门 4：时间窗口与数值合理性 ----
    final firstTime = hourlyTime.first;
    final delta = req.now - firstTime;
    if (delta > 2 * 86400 || delta < -20 * 86400) {
      return T03Result.invalid('value_insane:time_window delta=$delta');
    }

    var checked = 0;
    var insane = 0;
    void checkValue(num? v, double lo, double hi) {
      if (v == null) return;
      checked++;
      final d = v.toDouble();
      if (!d.isFinite || d < lo || d > hi) insane++;
    }

    for (final v in (hourly['temperature_2m'] as List<dynamic>? ?? const [])) {
      checkValue(v as num?, -90, 60);
    }
    for (final v in (hourly['wind_speed_10m'] as List<dynamic>? ?? const [])) {
      checkValue(v as num?, 0, 400);
    }
    for (final v
        in (hourly['relative_humidity_2m'] as List<dynamic>? ?? const [])) {
      checkValue(v as num?, 0, 100);
    }
    for (final v in (hourly['pressure_msl'] as List<dynamic>? ?? const [])) {
      checkValue(v as num?, 800, 1100);
    }
    checkValue(current['temperature_2m'] as num?, -90, 60);
    checkValue(current['wind_speed_10m'] as num?, 0, 400);
    checkValue(current['relative_humidity_2m'] as num?, 0, 100);
    checkValue(current['pressure_msl'] as num?, 800, 1100);

    if (checked > 0 && insane / checked > kInsaneRatioLimit) {
      return T03Result.invalid(
        'value_insane:ratio=${(insane / checked).toStringAsFixed(3)}',
      );
    }

    return const T03Result.valid();
  }

  T03Result validateAqi(Map<String, dynamic> json, T03Request req) {
    final lat = (json['latitude'] as num?)?.toDouble();
    final lon = (json['longitude'] as num?)?.toDouble();
    if (lat != null && lon != null) {
      if ((lat - req.lat).abs() > kCoordToleranceDeg ||
          (lon - req.lon).abs() > kCoordToleranceDeg) {
        return const T03Result.invalid('coordinate_mismatch');
      }
    }
    final current = json['current'] as Map<String, dynamic>?;
    if (current == null) return const T03Result.invalid('current_missing');
    final hourly = json['hourly'] as Map<String, dynamic>?;
    if (hourly != null) {
      final time = hourly['time'] as List<dynamic>? ?? const [];
      if (time.length < 24) {
        // 不是致命错误：Q-02 会用现有有效点并标记 windowShort。
        return const T03Result.valid();
      }
      if (!_monotonic(time.cast<num>().map((e) => e.toInt()).toList(), const [
        3600,
      ])) {
        return const T03Result.invalid('shape_mismatch:aq_hourly_time');
      }
      for (final entry in hourly.entries) {
        if (entry.key == 'time') continue;
        final arr = entry.value;
        if (arr is List && arr.length != time.length) {
          return T03Result.invalid('shape_mismatch:aq.${entry.key}');
        }
      }
    }
    return const T03Result.valid();
  }

  T03Result validateMinutely(Map<String, dynamic> json, T03Request req) {
    final lat = (json['latitude'] as num?)?.toDouble();
    final lon = (json['longitude'] as num?)?.toDouble();
    if (lat != null && lon != null) {
      if ((lat - req.lat).abs() > kCoordToleranceDeg ||
          (lon - req.lon).abs() > kCoordToleranceDeg) {
        return const T03Result.invalid('coordinate_mismatch');
      }
    }
    final m = json['minutely_15'] as Map<String, dynamic>?;
    if (m == null) return const T03Result.invalid('minutely_missing');
    final time = (m['time'] as List<dynamic>? ?? const [])
        .cast<num>()
        .map((e) => e.toInt())
        .toList();
    if (time.length < 2) {
      return const T03Result.invalid('shape_mismatch:minutely.time_too_short');
    }
    if (!_monotonic(time, const [900])) {
      return const T03Result.invalid('shape_mismatch:minutely.step_900');
    }
    for (final key in const ['precipitation', 'precipitation_probability']) {
      final arr = m[key];
      if (arr is List && arr.length != time.length) {
        return T03Result.invalid('shape_mismatch:minutely.$key');
      }
    }
    return const T03Result.valid();
  }

  /// 严格递增且步长在允许集合内（DST 日允许 82800/90000）。
  static bool _monotonic(List<int> times, List<int> allowedSteps) {
    for (var i = 1; i < times.length; i++) {
      final step = times[i] - times[i - 1];
      if (step <= 0) return false;
      if (!allowedSteps.contains(step)) return false;
    }
    return true;
  }

  /// 剔除越界点（返回 null 化后的副本，供解码使用）。
  static Map<String, dynamic> sanitizeHourly(Map<String, dynamic> hourly) {
    final out = Map<String, dynamic>.from(hourly);
    out['temperature_2m'] = _nullInsane(hourly['temperature_2m'], -90, 60);
    out['wind_speed_10m'] = _nullInsane(hourly['wind_speed_10m'], 0, 400);
    out['relative_humidity_2m'] = _nullInsane(
      hourly['relative_humidity_2m'],
      0,
      100,
    );
    out['pressure_msl'] = _nullInsane(hourly['pressure_msl'], 800, 1100);
    return out;
  }

  static List<dynamic>? _nullInsane(Object? arr, double lo, double hi) {
    if (arr is! List) return null;
    return arr.map((e) {
      if (e == null) return null;
      final d = (e as num).toDouble();
      if (!d.isFinite || d < lo || d > hi) return null;
      return e;
    }).toList();
  }

  /// 是否全部为 NaN/Infinity（闸门 4 的辅助判定）。
  static bool allNonFinite(Iterable<num?> xs) =>
      xs.isNotEmpty && xs.every((e) => e == null || !e.isFinite || e.isNaN);

  /// 供测试：坐标差是否在容差内。
  static bool withinTolerance(double a, double b) =>
      (a - b).abs() <= kCoordToleranceDeg;

  /// 供测试：数值区间检查。
  static bool inRange(num v, double lo, double hi) {
    final d = v.toDouble();
    return d.isFinite && d >= lo && d <= hi && !d.isNaN;
  }

  static double clampValue(double v, double lo, double hi) =>
      math.min(hi, math.max(lo, v));
}
