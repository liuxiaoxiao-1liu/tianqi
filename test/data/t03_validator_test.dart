// T-03 响应校验：四道闸门（T-03 校验链 / 和风真实响应结构）。
//
// 每道闸门各一个反例夹具 + 一个边界夹具；正常夹具按 docs/05-接口与数据契约.md 的 240 点结构构造。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/data/validate/t03_validator.dart';

import '../fixtures/forecast_fixture.dart';

// 2026-11-15 09:05 +08（docs/05-接口与数据契约.md 实测 current.time 附近）
const int kNow = 1794671100;

Map<String, dynamic> freshJson() => validForecastJson(startTime: kNow - 2 * 3600);

T03Request req({double lat = kFixtureReqLat, double lon = kFixtureReqLon}) =>
    T03Request(lat: lat, lon: lon, now: kNow);

void main() {
  const validator = T03Validator();

  group('T-03 正常夹具', () {
    test('240 点 + 10 天的标准响应通过四道闸门', () {
      final json = freshJson();
      expect((json['hourly'] as Map)['time'], hasLength(240));
      final r = validator.validateForecast(json, req());
      expect(r.valid, isTrue, reason: r.reason);
      expect(r.reason, isNull);
    });

    test('坐标回显 0.049° 的偏差仍视为同一城市（容差 0.05）', () {
      final json = freshJson();
      final r = validator.validateForecast(json, req(lat: kFixtureRespLat + 0.049));
      expect(r.valid, isTrue, reason: r.reason);
    });

    test('坐标差 0.0499 仍不拒绝（容差右闭，允许网格吸附）', () {
      final json = freshJson();
      final r = validator.validateForecast(json, req(lat: kFixtureRespLat + 0.0499));
      expect(r.valid, isTrue, reason: r.reason);
    });
  });

  group('T-03 闸门 1：坐标回显', () {
    test('纬度差 0.051° → coordinate_mismatch（防止缓存串城市）', () {
      final json = freshJson();
      final r = validator.validateForecast(json, req(lat: kFixtureRespLat + 0.051));
      expect(r.valid, isFalse);
      expect(r.reason, contains('coordinate_mismatch'));
    });

    test('经度差 0.051° → coordinate_mismatch', () {
      final json = freshJson();
      final r = validator.validateForecast(json, req(lon: kFixtureRespLon + 0.051));
      expect(r.valid, isFalse);
      expect(r.reason, contains('coordinate_mismatch'));
    });

    test('响应缺少坐标回显 → coordinate_missing', () {
      final json = freshJson()..remove('latitude');
      final r = validator.validateForecast(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, 'coordinate_missing');
    });

    test('实测回显偏移 0.013 不得误判（0.01 容差是反例）', () {
      final json = validForecastJson(startTime: kNow - 2 * 3600, latitude: 30.280952);
      // 请求 30.294，回显 30.280952，差 0.013 > 0.01 但 <= 0.05
      final r = validator.validateForecast(json, req(lat: 30.294));
      expect(r.valid, isTrue, reason: r.reason);
      expect(T03Validator.withinTolerance(30.294, 30.280952), isTrue);
    });
  });

  group('T-03 闸门 2：单位一致性', () {
    test('current_units.temperature_2m = "°F" → unit_drift', () {
      final json = validForecastJson(startTime: kNow - 2 * 3600, currentTempUnit: '°F');
      final r = validator.validateForecast(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('unit_drift'));
    });

    test('hourly_units.wind_speed_10m = "m/s" → unit_drift', () {
      final json = validForecastJson(startTime: kNow - 2 * 3600, hourlyWindUnit: 'm/s');
      final r = validator.validateForecast(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('unit_drift'));
      expect(r.reason, contains('wind_speed_10m'));
    });

    test('daily_units.temperature_2m_max = "°F" → unit_drift', () {
      final json = validForecastJson(startTime: kNow - 2 * 3600, dailyTempUnit: '°F');
      final r = validator.validateForecast(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('unit_drift'));
    });

    test('time 单位不是 unixtime（iso8601）→ unit_drift', () {
      final json = validForecastJson(startTime: kNow - 2 * 3600, timeUnit: 'iso8601');
      final r = validator.validateForecast(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('unit_drift:time'));
    });

    test('请求英制时（expectCelsius/expectKmh=false）不校验 °C / km/h', () {
      final json = validForecastJson(
        startTime: kNow - 2 * 3600,
        currentTempUnit: '°F',
        hourlyWindUnit: 'mph',
        dailyTempUnit: '°F',
      );
      final r = validator.validateForecast(
        json,
        const T03Request(
          lat: kFixtureReqLat,
          lon: kFixtureReqLon,
          now: kNow,
          expectCelsius: false,
          expectKmh: false,
        ),
      );
      expect(r.valid, isTrue, reason: r.reason);
    });
  });

  group('T-03 闸门 3：数组等长与单调', () {
    test('240 点里少 1 个温度元素 → shape_mismatch', () {
      final json = freshJson();
      ((json['hourly'] as Map)['temperature_2m'] as List).removeLast();
      final r = validator.validateForecast(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('shape_mismatch'));
      expect(r.reason, contains('temperature_2m'));
      expect(r.reason, contains('239'));
    });

    test('weather_code 少 2 个元素 → shape_mismatch', () {
      final json = freshJson();
      final codes = (json['hourly'] as Map)['weather_code'] as List;
      codes.removeRange(codes.length - 2, codes.length);
      final r = validator.validateForecast(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('shape_mismatch:hourly.weather_code'));
    });

    test('hourly.time 步长 1800 → shape_mismatch', () {
      final json = freshJson();
      final times = (json['hourly'] as Map)['time'] as List;
      times[5] = (times[5] as int) - 1800; // 5→6 变 1800s，6→7 变 5400s
      final r = validator.validateForecast(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('hourly.time'));
    });

    test('daily.time 步长既非 86400 也非 82800/90000 → shape_mismatch', () {
      final json = freshJson();
      final times = (json['daily'] as Map)['time'] as List;
      times[3] = (times[3] as int) + 1800; // 相邻步长变成 88200 / 84600
      final r = validator.validateForecast(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('daily.time_step'));
    });

    test('DST 日 daily 步长 82800 / 90000 合法', () {
      final json = freshJson();
      final times = (json['daily'] as Map)['time'] as List;
      times[1] = (times[0] as int) + 82800;
      for (var i = 2; i < times.length; i++) {
        times[i] = (times[i - 1] as int) + 90000;
      }
      final r = validator.validateForecast(json, req());
      expect(r.valid, isTrue, reason: r.reason);
    });

    test('current 缺必需字段 temperature_2m → shape_mismatch', () {
      final json = freshJson();
      (json['current'] as Map).remove('temperature_2m');
      final r = validator.validateForecast(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('current.temperature_2m'));
    });

    test('缺少 hourly 整段 → shape_mismatch', () {
      final json = freshJson()..remove('hourly');
      final r = validator.validateForecast(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('shape_mismatch'));
    });

    test('hourly.time 为空数组 → shape_mismatch', () {
      final json = freshJson();
      (json['hourly'] as Map)['time'] = <int>[];
      final r = validator.validateForecast(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('hourly.time_empty'));
    });
  });

  group('T-03 闸门 4：时间窗口与数值合理性', () {
    test('首点比 now 早 3 天 → value_insane:time_window', () {
      final json = validForecastJson(startTime: kNow - 3 * 86400);
      final r = validator.validateForecast(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('time_window'));
    });

    test('首点比 now 晚 21 天 → value_insane:time_window', () {
      final json = validForecastJson(startTime: kNow + 21 * 86400);
      final r = validator.validateForecast(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('time_window'));
    });

    test('窗口边界 -2 天 / +20 天不拒绝', () {
      expect(validator.validateForecast(validForecastJson(startTime: kNow - 2 * 86400), req()).valid,
          isTrue);
      expect(validator.validateForecast(validForecastJson(startTime: kNow + 20 * 86400), req()).valid,
          isTrue);
    });

    test('60/964 个 NaN（>5%）→ value_insane', () {
      final json = freshJson();
      final temps = (json['hourly'] as Map)['temperature_2m'] as List;
      for (var i = 0; i < 60; i++) {
        temps[i] = double.nan;
      }
      final r = validator.validateForecast(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('value_insane'));
    });

    test('60/964 个越界温度（999°C，>5%）→ value_insane', () {
      final json = freshJson();
      final temps = (json['hourly'] as Map)['temperature_2m'] as List;
      for (var i = 0; i < 60; i++) {
        temps[i] = 999.0;
      }
      final r = validator.validateForecast(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('value_insane'));
    });

    test('48/964 个越界（4.98% ≤ 5%）→ 只剔除不判死', () {
      final json = freshJson();
      final temps = (json['hourly'] as Map)['temperature_2m'] as List;
      for (var i = 0; i < 48; i++) {
        temps[i] = 999.0;
      }
      final r = validator.validateForecast(json, req());
      expect(r.valid, isTrue, reason: r.reason);
      // 剔除后这些点变成 null（元素级缺失，T-02），不污染曲线
      final sanitized = T03Validator.sanitizeHourly(
        (json['hourly'] as Map).cast<String, dynamic>(),
      );
      final out = sanitized['temperature_2m'] as List;
      expect(out.take(48).every((e) => e == null), isTrue);
      expect(out[48], isNotNull);
    });

    test('湿度 101% 少量越界 → 剔除，不产生非法值', () {
      final json = freshJson();
      final rh = (json['hourly'] as Map)['relative_humidity_2m'] as List;
      rh[0] = 101;
      rh[1] = -1;
      final r = validator.validateForecast(json, req());
      expect(r.valid, isTrue, reason: r.reason);
      final sanitized = T03Validator.sanitizeHourly(
        (json['hourly'] as Map).cast<String, dynamic>(),
      );
      final out = sanitized['relative_humidity_2m'] as List;
      expect(out[0], isNull);
      expect(out[1], isNull);
      expect(out[2], isNotNull);
    });
  });

  group('T-03 validateAqi', () {
    test('正常 AQ 响应通过', () {
      final json = validAqiJson(startTime: kNow - 47 * 3600);
      final r = validator.validateAqi(json, req());
      expect(r.valid, isTrue, reason: r.reason);
    });

    test('坐标错 → coordinate_mismatch', () {
      final json = validAqiJson(startTime: kNow - 47 * 3600, latitude: 40.0);
      final r = validator.validateAqi(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('coordinate_mismatch'));
    });

    test('hourly 数组长度不一致 → shape_mismatch', () {
      final json = validAqiJson(startTime: kNow - 47 * 3600);
      ((json['hourly'] as Map)['pm2_5'] as List).removeLast();
      final r = validator.validateAqi(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('shape_mismatch'));
    });

    test('hourly 不足 24 点 → 不判死（windowShort 由 Q-02 标注）', () {
      final json = validAqiJson(startTime: kNow - 5 * 3600, hours: 6);
      final r = validator.validateAqi(json, req());
      expect(r.valid, isTrue, reason: r.reason);
    });
  });

  group('T-03 validateMinutely', () {
    test('步长 900 的 96 点通过', () {
      final json = validMinutelyJson(startTime: kNow);
      final r = validator.validateMinutely(json, req());
      expect(r.valid, isTrue, reason: r.reason);
    });

    test('步长变成 1800 → shape_mismatch:minutely.step_900', () {
      final json = validMinutelyJson(startTime: kNow);
      final times = (json['minutely_15'] as Map)['time'] as List;
      times[1] = (times[0] as int) + 1800;
      final r = validator.validateMinutely(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('minutely.step_900'));
    });

    test('数组短于 time → shape_mismatch', () {
      final json = validMinutelyJson(startTime: kNow);
      ((json['minutely_15'] as Map)['precipitation'] as List).removeLast();
      final r = validator.validateMinutely(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('minutely.precipitation'));
    });

    test('不足 2 点 → shape_mismatch:minutely.time_too_short', () {
      final json = validMinutelyJson(startTime: kNow, points: 1);
      final r = validator.validateMinutely(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, contains('time_too_short'));
    });

    test('缺少 minutely_15 段 → minutely_missing', () {
      final json = validMinutelyJson(startTime: kNow)..remove('minutely_15');
      final r = validator.validateMinutely(json, req());
      expect(r.valid, isFalse);
      expect(r.reason, 'minutely_missing');
    });
  });

  group('T-03 辅助判定', () {
    test('inRange 排除 NaN 与越界', () {
      expect(T03Validator.inRange(20, -90, 60), isTrue);
      expect(T03Validator.inRange(double.nan, -90, 60), isFalse);
      expect(T03Validator.inRange(61, -90, 60), isFalse);
    });

    test('clampValue', () {
      expect(T03Validator.clampValue(120, 0, 100), 100);
      expect(T03Validator.clampValue(-5, 0, 100), 0);
    });

    test('withinTolerance：容差内接受、超过 0.05 拒绝', () {
      expect(T03Validator.withinTolerance(30.0, 30.049), isTrue);
      expect(T03Validator.withinTolerance(30.0, 30.051), isFalse);
      expect(T03Validator.withinTolerance(30.0, 30.0), isTrue);
    });
  });
}
