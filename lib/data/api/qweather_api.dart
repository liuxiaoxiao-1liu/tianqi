import '../../core/result.dart';
import '../../domain/models/air_quality.dart';
import '../../domain/models/current_weather.dart';
import '../../domain/models/day_point.dart';
import '../../domain/models/forecast_data.dart';
import '../../domain/models/geo_point.dart';
import '../../domain/models/geocandidate.dart';
import '../../domain/models/hour_point.dart';
import '../../domain/models/life_index.dart';
import '../../domain/models/minutely_point.dart';
import '../../domain/models/weather_alert.dart';
import '../../domain/provider/s06_mapping.dart';
import '../../domain/provider/s09_code_map.dart';
import '../http/json_http_client.dart';
import '../validate/t03_model_checks.dart';
import '../validate/t03_validator.dart';

/// 和风天气 API 客户端（**唯一数据源**：天气 / 空气质量 / 预警 / 分钟级 / GeoAPI）。
///
/// 认证：API KEY 走 `X-QW-Api-Key` 请求头（和风文档「发送 API KEY 请求」）。
/// 注意公共域名 `geoapi.qweather.com` 已于 2026 年起停用，必须用开发者专属 API Host
/// （形如 `abcxyz.qweatherapi.com`，在控制台-设置查看）。
///
/// 版本：
/// - 天气/空气质量/预警用 **v1**（`/weather/v1/...`、`/airquality/v1/...`、`/weatheralert/v1/...`），
///   字段带单位与概率（0–1），比 v7 更适合收敛到内部模型；
/// - 分钟级降水只有 `v7`（`/v7/minutely/5m`，中国 1km、未来 2h、每 5 分钟）；
/// - 城市搜索用 `v2` GeoAPI（`/geo/v2/city/lookup`）。
///
/// 计费：与天气服务同属「天气和基础服务」分组，每月前 5 万次请求免费。
/// 合规：和风条款禁止批量缓存/预下载地理数据，这里只按用户查询实时请求（05 §9）；
/// 预警必须保留原始发布机构与发布时间（05 §9）。
class QWeatherApi {
  QWeatherApi({
    required this.host,
    required this.apiKey,
    this.proxyBase,
    JsonHttpClient? http,
  }) : _http =
           http ??
           JsonHttpClient(
             userAgent: 'QinglanWeather/1.2.0 (Flutter; +https://www.qweather.com)',
           );

  /// 开发者专属 API Host（不含 `https://`），例如 `abcxyz.qweatherapi.com`。
  final String host;

  /// API KEY 凭据。走 [proxyBase] 时为空（Key 在服务端）。
  final String apiKey;

  /// 转发层基地址（P0-7）。为空时直连和风。
  final String? proxyBase;

  bool get usesProxy => proxyBase != null && proxyBase!.isNotEmpty;

  final JsonHttpClient _http;

  static const String attributionText = '数据来源：和风天气 QWeather';

  /// `range=cn` 时把搜索限定在国内（含港澳台），避免同名海外城市混进来。
  static const String defaultRange = 'cn';

  /// 预报小时数：24h 足够首页窗口（W-06）+ 未来 6h 降水判断（W-16）。
  static const int forecastHours = 24;

  /// 预报天数：7 天（产品决策固定）。
  ///
  /// 为什么不请求 15 天：和风免费/开发套餐的 `daily` 只支持 7/10 天档，
  /// 请求 `days=15` 会返回 `HTTP 400 Invalid Parameter`（`invalidParams=["days"]`），
  /// 并让整条预报链路失败（2026-11-20 真机 + 真实凭据实测）。
  ///
  /// 与 W-08（`build_view_data.dart` 视图只取 7 天）、C-06（`c06_lru.dart` 缓存裁到 7 天）
  /// 保持一致。若日后升级套餐要展示更多天数，必须同时改四处：
  /// 本常量、`kMaxForecastDays`（ui/u05_budget.dart）、
  /// `build_view_data.dart` 的 `take(7)`、`c06_lru.dart` 的 `maxDaily`。
  static const int forecastDays = 7;

  /// 直连时带 Key；走转发层时不带（Key 只在服务端，反编译 APK 也拿不到）。
  Map<String, String> get _authHeaders =>
      usesProxy ? const <String, String>{} : <String, String>{'X-QW-Api-Key': apiKey};

  Uri _uri(String path, Map<String, String?> query) {
    final q = <String, String>{};
    for (final entry in query.entries) {
      final v = entry.value;
      if (v != null && v.isNotEmpty) q[entry.key] = v;
    }
    if (usesProxy) {
      var base = proxyBase!;
      while (base.endsWith('/')) {
        base = base.substring(0, base.length - 1);
      }
      final uri = Uri.parse('$base$path');
      return uri.replace(
        queryParameters: <String, String>{...uri.queryParameters, ...q},
      );
    }
    return Uri.https(host, path, q.isEmpty ? null : q);
  }

  /// v1 接口的路径形如 `/weather/v1/current/{lat}/{lon}`（纬度在前）。
  Uri _v1Uri(String prefix, GeoPoint p, [Map<String, String>? query]) => _uri(
    '$prefix/${p.lat.toStringAsFixed(2)}/${p.lon.toStringAsFixed(2)}',
    query ?? const <String, String>{},
  );

  // ---------------- URI 构造 ----------------

  Uri currentUri(GeoPoint p) => _v1Uri('/weather/v1/current', p);

  Uri hourlyUri(GeoPoint p, {int hours = forecastHours}) =>
      _v1Uri('/weather/v1/hourly', p, {'hours': '$hours'});

  Uri dailyUri(GeoPoint p, {int days = forecastDays}) =>
      _v1Uri('/weather/v1/daily', p, {'days': '$days'});

  Uri airUri(GeoPoint p) => _v1Uri('/airquality/v1/current', p);

  Uri alertUri(GeoPoint p) => _v1Uri('/weatheralert/v1/current', p);

  Uri minutelyUri(GeoPoint p) =>
      _uri('/v7/minutely/5m', {'location': '${p.lon},${p.lat}'});

  /// 城市搜索：`/geo/v2/city/lookup?location=杭州`。
  ///
  /// `location` 也可以是 `经度,纬度`（纬度在前会返回错误结果，和风要求 lon,lat）。
  Uri cityLookupUri(
    String location, {
    int number = 20,
    String? adm,
    String? range = defaultRange,
    String lang = 'zh',
  }) => _uri('/geo/v2/city/lookup', {
    'location': location,
    'number': '$number',
    'adm': adm,
    'range': range,
    'lang': lang,
  });

  /// 经纬度反查城市（L-02 的 coords 分支；解决「当前位置」显示不出城市名，见 D-2）。
  Uri reverseLookupUri(GeoPoint p, {String lang = 'zh'}) => cityLookupUri(
    '${p.lon.toStringAsFixed(4)},${p.lat.toStringAsFixed(4)}',
    number: 1,
    range: null, // 反查不限国家
    lang: lang,
  );

  // ---------------- 抓取（图 1/2/3）----------------

  Future<Result<Map<String, dynamic>>> _get(Uri uri) =>
      _http.getJson(uri, headers: _authHeaders);

  /// 预报：实况 + 逐小时 + 逐日三次请求（顺序发出，首屏并发仍受 E-04 约束）。
  Future<Result<ForecastData>> fetchForecast(
    GeoPoint p, {
    required String tz,
    required int now,
    required int utcOffsetSeconds,
  }) async {
    final currentResult = await _get(currentUri(p));
    final currentJson = currentResult.valueOrNull;
    if (currentJson == null) {
      return Err<ForecastData>(currentResult.errorOrNull!);
    }

    final hourlyResult = await _get(hourlyUri(p));
    final hourlyJson = hourlyResult.valueOrNull;
    if (hourlyJson == null) {
      return Err<ForecastData>(hourlyResult.errorOrNull!);
    }

    final dailyResult = await _get(dailyUri(p));
    final dailyJson = dailyResult.valueOrNull;
    if (dailyJson == null) {
      return Err<ForecastData>(dailyResult.errorOrNull!);
    }

    try {
      final daily = decodeDaily(dailyJson);
      final today = daily.isEmpty ? null : daily.first;
      final data = ForecastData(
        current: decodeCurrent(
          currentJson,
          now: now,
          sunrise: today?.sunrise,
          sunset: today?.sunset,
        ),
        hourly: decodeHourly(hourlyJson),
        daily: daily,
        timezone: tz.isEmpty ? 'UTC' : tz,
        utcOffsetSeconds: utcOffsetSeconds,
        units: const {
          'temperature': '°C',
          'wind_speed': 'km/h',
          'pressure': 'hPa',
          'precipitation': 'mm',
        },
      );

      final validation = validateForecastModels(
        data,
        T03Request(lat: p.lat, lon: p.lon, now: now),
      );
      if (!validation.valid) {
        return Err<ForecastData>(
          AppError(
            kind: ErrorKind.decodeError,
            message: 'T03:${validation.reason}',
          ),
        );
      }
      return Ok(data);
    } catch (e) {
      return Err<ForecastData>(
        AppError(kind: ErrorKind.decodeError, message: 'decode: $e', cause: e),
      );
    }
  }

  /// 空气质量：v1 返回「本地 AQI + 污染物」，中国区优先取 `cn-mee`（24h 国标）。
  Future<Result<AirQuality?>> fetchAqi(GeoPoint p, {required int now}) async {
    final result = await _get(airUri(p));
    final json = result.valueOrNull;
    if (json == null) return Err<AirQuality?>(result.errorOrNull!);
    try {
      final aq = decodeAir(json, now: now);
      final validation = validateAirModels(
        aq,
        T03Request(lat: p.lat, lon: p.lon, now: now),
      );
      if (!validation.valid) {
        return Err<AirQuality?>(
          AppError(
            kind: ErrorKind.decodeError,
            message: 'T03:${validation.reason}',
          ),
        );
      }
      return Ok(aq);
    } catch (e) {
      return Err<AirQuality?>(
        AppError(kind: ErrorKind.decodeError, message: 'decode: $e', cause: e),
      );
    }
  }

  /// 空气质量逐小时预报：`/airquality/v1/hourly/{lat}/{lon}`（未来 24h）。
  Uri airHourlyUri(GeoPoint p) => _v1Uri('/airquality/v1/hourly', p);

  /// 生活指数：v7 `/v7/indices/1d?location={lon},{lat}&type=0`（0 = 全部类型）。
  Uri indicesUri(GeoPoint p, {String type = '0'}) => _uri('/v7/indices/1d', {
    'location': '${p.lon},${p.lat}',
    'type': type,
    'lang': 'zh',
  });

  /// 预警：v1 `weatheralert/current`；无预警时 `metadata.zeroResult == true`。
  Future<Result<List<WeatherAlert>>> fetchAlerts(GeoPoint p) async {
    final result = await _get(alertUri(p));
    final json = result.valueOrNull;
    if (json == null) return Err<List<WeatherAlert>>(result.errorOrNull!);
    try {
      return Ok(decodeAlerts(json));
    } catch (e) {
      return Err<List<WeatherAlert>>(
        AppError(kind: ErrorKind.decodeError, message: 'decode: $e', cause: e),
      );
    }
  }

  /// 空气质量逐小时预报（P2-5）。无数据按「空」处理，不影响当前值卡片。
  Future<Result<List<AqiHourPoint>>> fetchAqiTrend(GeoPoint p) async {
    final result = await _get(airHourlyUri(p));
    final json = result.valueOrNull;
    if (json == null) return Err<List<AqiHourPoint>>(result.errorOrNull!);
    try {
      return Ok<List<AqiHourPoint>>(decodeAqiTrend(json));
    } catch (e) {
      return Err<List<AqiHourPoint>>(
        AppError(kind: ErrorKind.decodeError, message: 'decode: $e', cause: e),
      );
    }
  }

  /// 生活指数：type=0 一次拿全部类型；404/无数据按「空」处理（部分地区无指数服务）。
  Future<Result<List<LifeIndex>>> fetchIndices(GeoPoint p) async {
    final result = await _get(indicesUri(p));
    final json = result.valueOrNull;
    if (json == null) return Err<List<LifeIndex>>(result.errorOrNull!);

    final code = json['code']?.toString() ?? '';
    if (code == '204' || code == '404') {
      return const Ok<List<LifeIndex>>(<LifeIndex>[]);
    }
    if (code != '200') {
      return Err<List<LifeIndex>>(
        qweatherErrorForCode(code, body: json['message']?.toString()),
      );
    }
    try {
      return Ok<List<LifeIndex>>(decodeIndices(json));
    } catch (e) {
      return Err<List<LifeIndex>>(
        AppError(kind: ErrorKind.decodeError, message: 'decode: $e', cause: e),
      );
    }
  }

  /// 分钟级降水：v7 `/v7/minutely/5m`（中国 2h、5 分钟粒度）。
  ///
  /// 业务码 200 正常；204/404 表示该点无分钟级数据（海外/无降水），按「空」处理不报错。
  Future<Result<List<MinutelyPoint>>> fetchMinutely(
    GeoPoint p, {
    required int now,
  }) async {
    final result = await _get(minutelyUri(p));
    final json = result.valueOrNull;
    if (json == null) return Err<List<MinutelyPoint>>(result.errorOrNull!);

    final code = json['code']?.toString() ?? '';
    if (code == '204' || code == '404') {
      return const Ok<List<MinutelyPoint>>(<MinutelyPoint>[]);
    }
    if (code != '200') {
      return Err<List<MinutelyPoint>>(
        qweatherErrorForCode(code, body: json['message']?.toString()),
      );
    }
    try {
      final points = decodeMinutely(json);
      final validation = validateMinutelyModels(
        points,
        T03Request(lat: p.lat, lon: p.lon, now: now),
      );
      if (!validation.valid) {
        return Err<List<MinutelyPoint>>(
          AppError(
            kind: ErrorKind.decodeError,
            message: 'T03:${validation.reason}',
          ),
        );
      }
      return Ok(points);
    } catch (e) {
      return Err<List<MinutelyPoint>>(
        AppError(kind: ErrorKind.decodeError, message: 'decode: $e', cause: e),
      );
    }
  }

  // ---------------- GeoAPI（L-02/L-06）----------------

  /// 城市搜索（失败返回 Err；无结果返回空列表而不是错误，契约 §2.3）。
  Future<Result<List<GeoCandidate>>> cityLookup(
    String query, {
    int number = 20,
    String? adm,
    String? range = defaultRange,
    String lang = 'zh',
  }) async {
    final result = await _http.getJson(
      cityLookupUri(query, number: number, adm: adm, range: range, lang: lang),
      headers: _authHeaders,
    );
    return _decodeLocations(result);
  }

  /// 经纬度 → 最近的城市/区县。
  Future<Result<GeoCandidate?>> reverseLookup(
    GeoPoint p, {
    String lang = 'zh',
  }) async {
    final result = await _http.getJson(
      reverseLookupUri(p, lang: lang),
      headers: _authHeaders,
    );
    final decoded = _decodeLocations(result);
    final list = decoded.valueOrNull;
    if (list == null) return Err<GeoCandidate?>(decoded.errorOrNull!);
    return Ok<GeoCandidate?>(list.isEmpty ? null : list.first);
  }

  Result<List<GeoCandidate>> _decodeLocations(
    Result<Map<String, dynamic>> result,
  ) {
    final err = result.errorOrNull;
    if (err != null) return Err<List<GeoCandidate>>(err);
    final json = result.valueOrNull!;

    final code = json['code']?.toString() ?? '';
    if (code == '404') {
      // 和风约定：搜索无结果返回 404 —— 这是「空」，不是失败。
      return const Ok<List<GeoCandidate>>(<GeoCandidate>[]);
    }
    if (code != '200') {
      return Err<List<GeoCandidate>>(
        qweatherErrorForCode(code, body: json['message']?.toString()),
      );
    }
    return Ok<List<GeoCandidate>>(geoCandidatesFromQWeather(json));
  }

  // ---------------- 解码（v1 → 内部模型，S-06 字段映射）----------------

  /// 实况：`humidity/cloudCover` 是 0–1，`wind.speed` 默认 m/s，需归一。
  static CurrentWeather decodeCurrent(
    Map<String, dynamic> json, {
    required int now,
    int? sunrise,
    int? sunset,
  }) {
    final wind = _map(json['wind']);
    final gust = _map(json['windGust']);
    final condition = _map(json['condition']);
    final precip = _map(json['precipitation']);
    final tempValue = _numOrNull(_map(json['temperature'])['value']);
    if (tempValue == null) throw const FormatException('temperature_missing');
    return CurrentWeather(
      time: now,
      tempC: _toC(tempValue, _str(_map(json['temperature'])['unit'])),
      rhPct: _pct01ToInt(json['humidity']),
      apparentC: _toC(
        _num(_map(json['feelsLike'])['value']),
        _str(_map(json['feelsLike'])['unit']),
      ),
      isDay: _isDayAt(now, sunrise: sunrise, sunset: sunset),
      precipMm: _toMm(
        _num(_map(precip['amount'])['value']),
        _str(_map(precip['amount'])['unit']),
      ),
      code: qweatherWmoCode(
        icon: _str(condition['code']),
        text: _str(condition['text']),
      ),
      cloudPct: _pct01ToInt(json['cloudCover']),
      pressureHpa: _toHpa(
        _num(_map(json['pressure'])['value']),
        _str(_map(json['pressure'])['unit']),
      ),
      windKmh: _toKmh(
        _num(_map(wind['speed'])['value']),
        _str(_map(wind['speed'])['unit']),
      ),
      windDirDeg: (_numOrNull(_map(wind['direction'])['degree']) ?? 0).round(),
      gustKmh: _toKmh(_num(gust['value']), _str(gust['unit'])),
    );
  }

  /// 逐小时：`precipitation.probability` 是 0–1，转百分比整数。
  static List<HourPoint> decodeHourly(Map<String, dynamic> json) {
    final list = (json['hours'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    return list.map((h) {
      final condition = _map(h['condition']);
      final wind = _map(h['wind']);
      final precip = _map(h['precipitation']);
      final temp = _map(h['temperature']);
      final pressure = _map(h['pressure']);
      final code = qweatherWmoCode(
        icon: _str(condition['code']),
        text: _str(condition['text']),
      );
      final tempValue = _numOrNull(temp['value']);
      return HourPoint(
        time: _epoch(_str(h['forecastTime'])),
        tempC: tempValue == null ? null : _toC(tempValue, _str(temp['unit'])),
        code: code,
        probPct: _pct01ToIntPercent(precip['probability']),
        pressureHpa: _toHpaOrNull(
          _numOrNull(pressure['value']),
          _str(pressure['unit']),
        ),
        cloudPct: _pct01ToIntPercent(h['cloudCover']),
        rhPct: _pct01ToIntPercent(h['humidity']),
        windKmh: _toKmhOrNull(
          _numOrNull(_map(wind['speed'])['value']),
          _str(_map(wind['speed'])['unit']),
        ),
      );
    }).toList();
  }

  /// 逐日：白天条件取 `daytime.condition`，降水概率取昼夜较大值。
  static List<DayPoint> decodeDaily(Map<String, dynamic> json) {
    final days = (json['days'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    return days.map((d) {
      final astro = _map(d['astro']);
      final day = _map(d['daytime']);
      final night = _map(d['nighttime']);
      final sunrise = _epochOrNull(_str(astro['sunrise']));
      final sunset = _epochOrNull(_str(astro['sunset']));
      final condition = _map(day['condition']);
      final dayPrecip = _map(day['precipitation']);
      final nightPrecip = _map(night['precipitation']);
      final dayGust = _map(day['windGustMax']);
      final nightGust = _map(night['windGustMax']);
      final gustKmh = <double>[
        if (_toKmh(_num(dayGust['value']), _str(dayGust['unit'])) > 0)
          _toKmh(_num(dayGust['value']), _str(dayGust['unit'])),
        if (_toKmh(_num(nightGust['value']), _str(nightGust['unit'])) > 0)
          _toKmh(_num(nightGust['value']), _str(nightGust['unit'])),
      ];
      final probDay = _pct01ToIntPercent(dayPrecip['probability']);
      final probNight = _pct01ToIntPercent(nightPrecip['probability']);
      return DayPoint(
        time: _epoch(_str(d['forecastStartTime'])),
        code: qweatherWmoCode(
          icon: _str(condition['code']),
          text: _str(condition['text']),
        ),
        tMaxC: _toC(
          _num(_map(d['temperatureMax'])['value']),
          _str(_map(d['temperatureMax'])['unit']),
        ),
        tMinC: _toC(
          _num(_map(d['temperatureMin'])['value']),
          _str(_map(d['temperatureMin'])['unit']),
        ),
        sunrise: sunrise,
        sunset: sunset,
        uvMax: _numOrNull(d['uvIndexMax']),
        probMaxPct: _maxOrNull(probDay, probNight),
        windMaxKmh: gustKmh.isEmpty
            ? null
            : gustKmh.reduce((a, b) => a > b ? a : b),
        // W-12：极夜时和风会给 sunrise == sunset（等同当地 00:00），按 0 处理。
        daylightSec: sunrise == null || sunset == null
            ? null
            : (sunset - sunrise <= 0 ? 0 : sunset - sunrise),
      );
    }).toList();
  }

  /// 空气质量：中国国标取 `cn-mee`（24h），其次 `cn-mee-1h`；污染物统一 μg/m³。
  static AirQuality? decodeAir(Map<String, dynamic> json, {required int now}) {
    final indexes = (json['indexes'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    // P1-3：两个口径都留下——24h 国标是主口径，1h 是设置里可选并排显示的次口径。
    final cnAqi1h = _aqiOf(indexes, 'cn-mee-1h');
    int? cnAqi = _aqiOf(indexes, 'cn-mee');
    cnAqi ??= cnAqi1h;
    final usAqi = _aqiOf(indexes, 'us-epa');

    final pollutants = <String, double?>{
      'pm25': null,
      'pm10': null,
      'o3': null,
      'no2': null,
      'so2': null,
      'co': null,
    };
    for (final p
        in (json['pollutants'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()) {
      final code = _str(p['code']);
      final conc = _map(p['concentration']);
      final unit = _str(conc['unit']);
      final value = _numOrNull(conc['value']);
      if (code == null || value == null) continue;
      final ugm3 = _toMicrograms(value, unit, pollutant: code);
      if (ugm3 == null) continue;
      switch (code) {
        case 'pm2p5':
          pollutants['pm25'] = ugm3;
        case 'pm10':
          pollutants['pm10'] = ugm3;
        case 'o3':
          pollutants['o3'] = ugm3;
        case 'no2':
          pollutants['no2'] = ugm3;
        case 'so2':
          pollutants['so2'] = ugm3;
        case 'co':
          pollutants['co'] = ugm3;
      }
    }

    final hasAny =
        cnAqi != null ||
        usAqi != null ||
        pollutants.values.any((v) => v != null);
    if (!hasAny) return null;

    return AirQuality(
      time: now,
      cnAqi: cnAqi,
      cnAqi1h: cnAqi1h,
      usAqi: usAqi,
      pm25: pollutants['pm25'],
      pm10: pollutants['pm10'],
      o3: pollutants['o3'],
      no2: pollutants['no2'],
      so2: pollutants['so2'],
      co: pollutants['co'],
    );
  }

  /// 预警：官方预警必须保留发布机构（senderName）与发布时间（issuedTime）。
  static List<WeatherAlert> decodeAlerts(Map<String, dynamic> json) {
    final metadata = _map(json['metadata']);
    if (metadata['zeroResult'] == true) return const [];

    final alerts = (json['alerts'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final out = <WeatherAlert>[];
    for (final a in alerts) {
      final id = _str(a['id']);
      final headline = _str(a['headline']);
      if (id == null || headline == null) continue;
      final start =
          _epochOrNull(_str(a['onsetTime'])) ??
          _epochOrNull(_str(a['effectiveTime']));
      final end = _epochOrNull(_str(a['expireTime']));
      if (start == null || end == null) continue;
      out.add(
        WeatherAlert(
          id: id,
          title: headline,
          severity: _severityOf(a),
          startAt: start,
          endAt: end,
          eventCode: _str(_map(a['eventType'])['code']) ?? '',
          description: _str(a['description']) ?? '',
          source: _str(a['senderName']) ?? '',
          issuedAt: _epochOrNull(_str(a['issuedTime'])),
        ),
      );
    }
    return out;
  }

  /// 空气质量逐小时预报：取 `cn-mee`（缺失时 `cn-mee-1h`，再缺则第一个有数值的指数）。
  static List<AqiHourPoint> decodeAqiTrend(Map<String, dynamic> json) {
    final hours = (json['hours'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final out = <AqiHourPoint>[];
    for (final hour in hours) {
      final time = _epochOrNull(_str(hour['forecastTime']));
      if (time == null) continue;
      final indexes = (hour['indexes'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
      final aqi =
          _indexedAqi(indexes, 'cn-mee') ??
          _indexedAqi(indexes, 'cn-mee-1h') ??
          _firstNumericAqi(indexes);
      out.add(AqiHourPoint(time: time, cnAqi: aqi));
    }
    out.sort((a, b) => a.time.compareTo(b.time));
    return out;
  }

  static int? _indexedAqi(List<Map<String, dynamic>> indexes, String code) {
    for (final index in indexes) {
      if (_str(index['code']) == code) {
        final aqi = _numOrNull(index['aqi']);
        if (aqi != null) return aqi.round();
      }
    }
    return null;
  }

  /// 非中国区域没有 cn-mee：退回第一个能读出的 AQI，至少让趋势有形状。
  static int? _firstNumericAqi(List<Map<String, dynamic>> indexes) {
    for (final index in indexes) {
      final aqi = _numOrNull(index['aqi']);
      if (aqi != null) return aqi.round();
    }
    return null;
  }

  /// 生活指数：过滤掉读不出意思的条目；按类型码排序保证列表稳定。
  static List<LifeIndex> decodeIndices(Map<String, dynamic> json) {
    final list = (json['daily'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(LifeIndex.fromJson)
        .whereType<LifeIndex>()
        .where((i) => i.isUsable)
        .toList();
    list.sort((a, b) {
      final ai = int.tryParse(a.type) ?? 99;
      final bi = int.tryParse(b.type) ?? 99;
      return ai.compareTo(bi);
    });
    return list;
  }

  /// 分钟级：5 分钟粒度 → 内部 15 分钟粒度（W-14 按 900s 步长设计）。
  static List<MinutelyPoint> decodeMinutely(Map<String, dynamic> json) {
    final list = (json['minutely'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final out = <MinutelyPoint>[];
    double sum = 0;
    int? bucketStart;
    var count = 0;
    for (final p in list) {
      final t = _epochOrNull(_str(p['fxTime']));
      if (t == null) continue;
      final precip = _numOrNull(p['precip']) ?? 0;
      bucketStart ??= t;
      sum += precip;
      count++;
      if (count == 3) {
        out.add(
          MinutelyPoint(
            time: bucketStart,
            precipMm: sum,
            probPct: 0, // 和风分钟级无概率字段：W-14 的概率兜底分支不触发
          ),
        );
        bucketStart = null;
        sum = 0;
        count = 0;
      }
    }
    // 尾部不足一桶：按实际点数落成最后一点（不丢数据）。
    if (count > 0 && bucketStart != null) {
      out.add(MinutelyPoint(time: bucketStart, precipMm: sum, probPct: 0));
    }
    return out;
  }
}

// ---------------- 数值/单位工具 ----------------

Map<String, dynamic> _map(Object? v) =>
    v is Map<String, dynamic> ? v : const <String, dynamic>{};

String? _str(Object? v) => v?.toString();

double? _numOrNull(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}

double _num(Object? v) => _numOrNull(v) ?? 0;

/// 0–1 比例 → 百分比整数（v1 的 humidity/cloudCover/probability 都是这个口径）。
int _pct01ToInt(Object? v) {
  final n = _numOrNull(v);
  if (n == null) return 0;
  return (n * 100).round().clamp(0, 100);
}

int? _pct01ToIntPercent(Object? v) {
  final n = _numOrNull(v);
  if (n == null) return null;
  return (n * 100).round().clamp(0, 100);
}

int? _maxOrNull(int? a, int? b) {
  if (a == null) return b;
  if (b == null) return a;
  return a > b ? a : b;
}

double? _toKmhOrNull(double? value, String? unit) =>
    value == null ? null : _toKmh(value, unit);

double? _toHpaOrNull(double? value, String? unit) =>
    value == null ? null : _toHpa(value, unit);

double _toC(double value, String? unit) {
  if (unit == null) return value;
  if (unit.contains('°F')) return (value - 32) * 5 / 9;
  return value;
}

double _toKmh(double value, String? unit) {
  if (unit == null) return value;
  if (unit.contains('m/s')) return value * 3.6;
  if (unit.contains('mph')) return value * 1.609344;
  return value;
}

double _toHpa(double value, String? unit) {
  if (unit != null && unit == 'Pa') return value / 100;
  return value;
}

double _toMm(double value, String? unit) {
  if (unit == null) return value;
  if (unit == 'cm') return value * 10;
  if (unit == 'in') return value * 25.4;
  return value;
}

/// 单位归一：上标 ³ → 3、微符号 µ(U+00B5) → μ(U+03BC)、去空格。
String? _normalizeUnit(String? unit) => unit
    ?.trim()
    .toLowerCase()
    .replaceAll('³', '3')
    .replaceAll('µ', 'μ')
    .replaceAll(' ', '');

/// 污染物浓度 → μg/m³（内部恒为 μg/m³，Q-02 对 CO 显式 ÷1000）。
///
/// 和风 v1 的颗粒物是 μg/m³，气体默认 `ppb`（CO 为 `ppm`）。
/// 换算用 25°C/101.325kPa 下的摩尔体积 24.45L：NO2 1.88、SO2 2.62、O3 1.96、
/// CO 1.145（mg/m³ per ppm）。单位未知时返回 null，宁可不显示也不猜。
double? _toMicrograms(double value, String? unit, {required String pollutant}) {
  // 和风实际返回 `μg/m³`（上标 ³）与 `mg/m³`；不同客户端/文档里也可能出现 ASCII `m3`。
  final u = _normalizeUnit(unit);
  if (u == null || u.isEmpty) return null;
  if (u == 'μg/m3' || u == 'ug/m3') return value;
  if (u == 'mg/m3') return value * 1000;
  if (u == 'ppm' || u == 'ppb') {
    final ppm = u == 'ppm' ? value : value / 1000;
    final perPpmMg = switch (pollutant) {
      'co' => 1.145,
      'no2' => 1.88,
      'so2' => 2.62,
      'o3' => 1.96,
      _ => null,
    };
    if (perPpmMg == null) return null;
    return ppm * perPpmMg * 1000;
  }
  return null;
}

int _epoch(String? iso) {
  final v = _epochOrNull(iso);
  if (v == null) throw FormatException('bad time: $iso');
  return v;
}

int? _epochOrNull(String? iso) {
  if (iso == null || iso.isEmpty) return null;
  try {
    return parseIso8601OffsetToEpoch(iso);
  } catch (_) {
    return null;
  }
}

bool _isDayAt(int now, {int? sunrise, int? sunset}) {
  if (sunrise == null || sunset == null || sunset <= sunrise) return true;
  return now >= sunrise && now < sunset;
}

int? _aqiOf(List<Map<String, dynamic>> indexes, String code) {
  for (final i in indexes) {
    if (_str(i['code']) == code) {
      final aqi = _numOrNull(i['aqi']);
      return aqi?.round();
    }
  }
  return null;
}

/// 预警严重级：中国区优先按 `color.code`（蓝/黄/橙/红）映射；
/// 无颜色时退回国际标准 `severity`（minor/moderate/severe/extreme）。
AlertSeverity _severityOf(Map<String, dynamic> alert) {
  final color = _str(_map(alert['color'])['code']);
  final byColor = switch (color) {
    'red' || 'purple' || 'black' => AlertSeverity.red,
    'orange' || 'amber' => AlertSeverity.orange,
    'yellow' => AlertSeverity.yellow,
    'blue' || 'green' || 'white' || 'gray' || 'grey' => AlertSeverity.blue,
    _ => null,
  };
  if (byColor != null) return byColor;

  return switch (_str(alert['severity'])) {
    'extreme' => AlertSeverity.red,
    'severe' => AlertSeverity.orange,
    'moderate' => AlertSeverity.yellow,
    _ => AlertSeverity.blue,
  };
}

/// 和风业务码 → 内部错误（C-08 依赖 ErrorKind 做错误分类）。
AppError qweatherErrorForCode(String code, {String? body}) {
  final kind = switch (code) {
    '401' || '403' => ErrorKind.badRequest, // 认证/权限问题，重试无意义
    '402' => ErrorKind.rateLimited, // 超过每日/月度额度
    '429' => ErrorKind.rateLimited,
    '500' || '502' || '503' || '504' || '505' => ErrorKind.serverError,
    _ => ErrorKind.badRequest,
  };
  return AppError(
    kind: kind,
    message: 'qweather:$code${body == null ? '' : ' $body'}',
  );
}
