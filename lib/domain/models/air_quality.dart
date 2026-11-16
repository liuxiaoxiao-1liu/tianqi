/// 空气质量（02 §4.5）：浓度恒为 μg/m³（CO 也是），Q-02 内显式 ÷1000 转 mg/m³。
class AirQuality {
  const AirQuality({
    required this.time,
    this.eaqi,
    this.usAqi,
    this.cnAqi,
    this.cnAqi1h,
    this.pm25,
    this.pm10,
    this.o3,
    this.no2,
    this.so2,
    this.co,
    this.hourly = const [],
  });

  final int time;
  final int? eaqi;
  final int? usAqi;

  /// 数据源直接给出的中国国标 AQI（Q-01 第 0 步，和风路径）。
  final int? cnAqi;

  /// 当小时国标 AQI（和风 `cn-mee-1h`，P1-3：设置里可并排显示）。
  final int? cnAqi1h;

  final double? pm25;
  final double? pm10;
  final double? o3;
  final double? no2;
  final double? so2;

  /// μg/m³（与接口一致）。
  final double? co;

  /// 逐小时浓度序列（过去 24h + 今天），Q-02 的输入。
  final List<AqHourPoint> hourly;

  static AirQuality fromApiJson(Map<String, dynamic> j) {
    final current = (j['current'] as Map<String, dynamic>?) ?? j;
    final hourlyJson = j['hourly'] as Map<String, dynamic>?;
    return AirQuality(
      time: (current['time'] as num?)?.toInt() ?? 0,
      eaqi: (current['european_aqi'] as num?)?.toInt(),
      usAqi: (current['us_aqi'] as num?)?.toInt(),
      cnAqi: (current['cn_aqi'] as num?)?.toInt(),
      cnAqi1h: (current['cn_aqi_1h'] as num?)?.toInt(),
      pm25: (current['pm2_5'] as num?)?.toDouble(),
      pm10: (current['pm10'] as num?)?.toDouble(),
      o3: (current['ozone'] as num?)?.toDouble(),
      no2: (current['nitrogen_dioxide'] as num?)?.toDouble(),
      so2: (current['sulphur_dioxide'] as num?)?.toDouble(),
      co: (current['carbon_monoxide'] as num?)?.toDouble(),
      hourly: hourlyJson == null
          ? const []
          : AqHourPoint.listFromApiJson(hourlyJson),
    );
  }

  Map<String, dynamic> toApiJson() => {
    'current': {
      'time': time,
      if (eaqi != null) 'european_aqi': eaqi,
      if (usAqi != null) 'us_aqi': usAqi,
      if (cnAqi != null) 'cn_aqi': cnAqi,
      if (cnAqi1h != null) 'cn_aqi_1h': cnAqi1h,
      'pm2_5': pm25,
      'pm10': pm10,
      'ozone': o3,
      'nitrogen_dioxide': no2,
      'sulphur_dioxide': so2,
      'carbon_monoxide': co,
    },
    'hourly': AqHourPoint.listToJson(hourly),
  };
}

/// 空气质量逐小时预报点（P2-5）。
class AqiHourPoint {
  const AqiHourPoint({required this.time, this.cnAqi});

  /// 预报时刻，epoch 秒。
  final int time;

  /// 该国标 AQI（可能缺：部分区域无 cn-mee 指数）。
  final int? cnAqi;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'time': time,
    if (cnAqi != null) 'cn_aqi': cnAqi,
  };

  static AqiHourPoint? fromJson(Map<String, dynamic> json) {
    final time = (json['time'] as num?)?.toInt();
    if (time == null) return null;
    return AqiHourPoint(
      time: time,
      cnAqi: (json['cn_aqi'] as num?)?.toInt(),
    );
  }
}

/// 逐小时浓度点。
class AqHourPoint {
  const AqHourPoint({
    required this.time,
    this.pm25,
    this.pm10,
    this.o3,
    this.no2,
    this.so2,
    this.co,
  });

  final int time;
  final double? pm25;
  final double? pm10;
  final double? o3;
  final double? no2;
  final double? so2;
  final double? co;

  static List<AqHourPoint> listFromApiJson(Map<String, dynamic> j) {
    final times = (j['time'] as List<dynamic>? ?? const [])
        .map((e) => (e as num).toInt())
        .toList();
    final pm25 = _ds(j['pm2_5']);
    final pm10 = _ds(j['pm10']);
    final o3 = _ds(j['ozone']);
    final no2 = _ds(j['nitrogen_dioxide']);
    final so2 = _ds(j['sulphur_dioxide']);
    final co = _ds(j['carbon_monoxide']);
    return List<AqHourPoint>.generate(times.length, (i) {
      return AqHourPoint(
        time: times[i],
        pm25: _at(pm25, i),
        pm10: _at(pm10, i),
        o3: _at(o3, i),
        no2: _at(no2, i),
        so2: _at(so2, i),
        co: _at(co, i),
      );
    });
  }

  static Map<String, dynamic> listToJson(List<AqHourPoint> points) => {
    'time': points.map((p) => p.time).toList(),
    'pm2_5': points.map((p) => p.pm25).toList(),
    'pm10': points.map((p) => p.pm10).toList(),
    'ozone': points.map((p) => p.o3).toList(),
    'nitrogen_dioxide': points.map((p) => p.no2).toList(),
    'sulphur_dioxide': points.map((p) => p.so2).toList(),
    'carbon_monoxide': points.map((p) => p.co).toList(),
  };
}

List<double?> _ds(Object? v) => ((v as List<dynamic>?) ?? const [])
    .map((e) => e == null ? null : (e as num).toDouble())
    .toList();

T? _at<T>(List<T?> list, int i) => i < list.length ? list[i] : null;
