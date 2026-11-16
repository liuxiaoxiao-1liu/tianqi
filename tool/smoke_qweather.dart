// 和风 GeoAPI 真实接口冒烟（不参与 CI，会联网、会消耗免费额度）。
//
// 用法（API Host 和 KEY 只放环境变量，不写进代码）：
//   export QWEATHER_HOST=abcxyz.qweatherapi.com
//   export QWEATHER_KEY=你的APIKEY
//   dart run tool/smoke_qweather.dart
//
// 验收点：
//   1. 中文查得到（长春/遵义/温州/台北）
//   2. 结果里没有同名村庄噪声（北京/上海 不再返回外地村子）
//   3. 经纬度反查能给出城市名（D-2「当前位置」）
//   4. 天气链路：预报（v1 current/hourly/daily）、官方 AQI、预警、分钟级降水
import 'dart:io';

import 'package:tianqi/data/api/qweather_api.dart';
import 'package:tianqi/domain/models/geo_point.dart';

Future<void> main() async {
  final host = Platform.environment['QWEATHER_HOST']?.trim();
  final key = Platform.environment['QWEATHER_KEY']?.trim();
  if (host == null || host.isEmpty || key == null || key.isEmpty) {
    stderr.writeln('缺少 QWEATHER_HOST / QWEATHER_KEY 环境变量。');
    stderr.writeln('API Host 在控制台-设置查看，形如 abcxyz.qweatherapi.com');
    exit(2);
  }

  final api = QWeatherApi(host: host, apiKey: key);

  const queries = <String>['杭州', '台北', '遵义', '溫州', '长春', '北京', '上海', '大理', '成都市'];
  for (final q in queries) {
    final started = DateTime.now();
    final result = await api.cityLookup(q, number: 10);
    final ms = DateTime.now().difference(started).inMilliseconds;
    final err = result.errorOrNull;
    if (err != null) {
      stdout.writeln('[$q] 失败 ${err.kind}(${ms}ms) ${err.message}');
      continue;
    }
    final list = result.valueOrNull!;
    stdout.writeln('[$q] ${list.length} 条 (${ms}ms)');
    for (final c in list.take(5)) {
      stdout.writeln(
        '   ${c.name} | ${c.admin1 ?? '-'} · ${c.admin2 ?? '-'} | '
        'rank=${c.rank ?? '-'} type=${c.featureCode} | ${c.lat},${c.lon}',
      );
    }
  }

  // 天气链路（v1）：预报 / 官方 AQI / 预警 / 分钟级。
  const hangzhou = GeoPoint(30.246, 120.211);
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final forecast = await api.fetchForecast(
    hangzhou,
    tz: 'Asia/Shanghai',
    now: now,
    utcOffsetSeconds: 8 * 3600,
  );
  final fErr = forecast.errorOrNull;
  if (fErr != null) {
    stdout.writeln('[预报 杭州] 失败 ${fErr.kind}: ${fErr.message}');
  } else {
    final f = forecast.valueOrNull!;
    stdout.writeln(
      '[预报 杭州] ${f.current.tempC.toStringAsFixed(1)}°C '
      '${f.current.code} 体感 ${f.current.apparentC.toStringAsFixed(1)} '
      '| 小时 ${f.hourly.length} 天 ${f.daily.length} | tz=${f.timezone}',
    );
  }

  final aqi = await api.fetchAqi(hangzhou, now: now);
  stdout.writeln('[空气质量 杭州] ${aqi.errorOrNull?.kind ?? 'OK'} '
      'cn=${aqi.valueOrNull?.cnAqi} us=${aqi.valueOrNull?.usAqi} '
      'pm25=${aqi.valueOrNull?.pm25}');

  final alerts = await api.fetchAlerts(hangzhou);
  stdout.writeln('[预警 杭州] ${alerts.errorOrNull?.kind ?? 'OK'} '
      '${alerts.valueOrNull?.length ?? 0} 条');

  final minutely = await api.fetchMinutely(hangzhou, now: now);
  stdout.writeln('[分钟级 杭州] ${minutely.errorOrNull?.kind ?? 'OK'} '
      '${minutely.valueOrNull?.length ?? 0} 个 15 分钟点');

  // 经纬度反查（上海人民广场附近）：D-2 的修复依据。
  const shanghai = GeoPoint(31.2304, 121.4737);
  final rev = await api.reverseLookup(shanghai);
  final revErr = rev.errorOrNull;
  if (revErr != null) {
    stdout.writeln('[反查 31.2304,121.4737] 失败 ${revErr.kind}');
  } else {
    final c = rev.valueOrNull;
    stdout.writeln('[反查 31.2304,121.4737] ${c?.name ?? '无结果'} '
        '(${c?.admin1 ?? '-'} · ${c?.admin2 ?? '-'})');
  }
}
