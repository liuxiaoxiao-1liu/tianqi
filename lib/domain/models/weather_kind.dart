/// 天气枚举（W-01）：后续所有逻辑只认枚举，不认原始码。
enum WeatherKind {
  clear('晴'),
  mostlyClear('晴间多云'),
  partly('多云'),
  overcast('阴'),
  fog('雾'),
  drizzle('毛毛雨'),
  freezingDrizzle('冻毛毛雨'),
  rain('雨'),
  freezingRain('冻雨'),
  snow('雪'),
  showers('阵雨'),
  snowShowers('阵雪'),
  thunder('雷阵雨'),
  unknown('未知天气');

  const WeatherKind(this.label);
  final String label;
}

/// 强度（W-02）。
enum Intensity { none, light, moderate, heavy }

/// 昼夜（W-04）。
enum DayPhase { day, night }
