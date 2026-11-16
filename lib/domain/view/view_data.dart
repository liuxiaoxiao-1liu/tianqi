import '../models/weather_alert.dart';
import '../models/weather_kind.dart';
import '../weather/w03_theme_tokens.dart';

/// 逐小时项的渲染数据。
class HourView {
  const HourView({
    required this.time,
    required this.hourLabel,
    required this.tempLabel,
    required this.iconKey,
    this.probLabel,
    this.isNow = false,
  });

  final int time;

  /// 「14时」/「现在」。
  final String hourLabel;
  final String tempLabel;
  final String iconKey;

  /// 「60%」，无概率时不显示。
  final String? probLabel;
  final bool isNow;
}

/// 逐日项的渲染数据。
class DayView {
  const DayView({
    required this.time,
    required this.dayLabel,
    required this.dateLabel,
    required this.iconKey,
    required this.highLabel,
    required this.lowLabel,
    required this.rangeL,
    required this.rangeR,
    this.probLabel,
    this.uvLabel,
    this.windLabel,
    this.isToday = false,
  });

  final int time;
  final String dayLabel;
  final String dateLabel;
  final String iconKey;
  final String highLabel;
  final String lowLabel;

  /// W-08 归一化后的低温位置（0–1）。
  final double rangeL;

  /// W-08 归一化后的高温位置（0–1）。
  final double rangeR;

  final String? probLabel;
  final String? uvLabel;

  /// 当日最大风速（已按用户单位格式化），详情展开时显示。
  final String? windLabel;

  /// 是否是本地「今天」；列表据此过滤掉缓存里昨天及更早的条目。
  final bool isToday;
}

/// 指标网格中的一项（湿度/风/气压/UV/日出日落/露点/日照）。
class MetricView {
  const MetricView({
    required this.key,
    required this.label,
    required this.value,
    required this.iconKey,
    this.semanticsLabel,
    this.trend,
  });

  final String key;
  final String label;
  final String value;
  final String iconKey;

  /// 读屏标签（E-05：每个数据项有语义标签）。
  final String? semanticsLabel;

  /// 气压趋势（W-11）：rising/falling/steady。
  final String? trend;

  String get accessibilityLabel => semanticsLabel ?? '$label $value';
}

/// AQI 卡片渲染数据。
class AqiItemView {
  const AqiItemView({
    required this.label,
    required this.value,
    required this.isPrimary,
    required this.concentrationLabel,
  });

  final String label;
  final String value;
  final bool isPrimary;
  final String concentrationLabel;
}

class AqiView {
  const AqiView({
    required this.value,
    required this.bandLabel,
    required this.colorKey,
    required this.advice,
    required this.isOfficial,
    required this.isWindowShort,
    this.primaryLabel,
    this.items = const [],
    this.realtime,
    this.trend,
  });

  final String value;
  final String bandLabel;
  final String colorKey;
  final String advice;

  /// 官方国标口径（和风）或自算口径。
  final bool isOfficial;

  /// 24h 窗口不足（新城市首日）。
  final bool isWindowShort;

  final String? primaryLabel;
  final List<AqiItemView> items;

  /// 设置打开「并排显示实时 AQI 口径」且数据源给了 1 小时值时才非空（P1-3）。
  final AqiRealtimeView? realtime;

  /// 未来 24 小时趋势（P2-5）；源缺失时为空，整段不渲染。
  final AqiTrendView? trend;
}

/// 未来 24 小时里的一根柱子。
class AqiTrendPointView {
  const AqiTrendPointView({
    required this.hour,
    required this.aqi,
    required this.colorKey,
  });

  final int hour;
  final int aqi;
  final String colorKey;
}

/// 空气质量趋势（P2-5）：柱状条 + 最好/最差时段。
class AqiTrendView {
  const AqiTrendView({
    required this.points,
    required this.bestLabel,
    required this.worstLabel,
  });

  final List<AqiTrendPointView> points;

  /// 「03:00 优 42」
  final String bestLabel;

  /// 「09:00 轻度污染 118」
  final String worstLabel;
}

/// 实时（当小时）AQI 的次口径。
class AqiRealtimeView {
  const AqiRealtimeView({
    required this.value,
    required this.bandLabel,
    required this.colorKey,
    required this.windowLabel,
  });

  final String value;
  final String bandLabel;
  final String colorKey;
  final String windowLabel;
}

/// 生活指数（P2-4）渲染数据。
class LifeIndexView {
  const LifeIndexView({
    required this.name,
    required this.category,
    required this.text,
    required this.isStrong,
  });

  final String name;
  final String category;

  /// 官方建议正文（可能为空）。
  final String text;

  /// 等级较高（≥4），UI 用强调色。
  final bool isStrong;
}

/// 预警条渲染数据。
class AlertView {
  const AlertView({
    required this.title,
    required this.severity,
    required this.colorKey,
    required this.source,
    this.description = '',
    this.endAt = 0,
    this.issuedAt,
    this.eventCode = '',
  });

  final String title;
  final AlertSeverity severity;
  final String colorKey;
  final String source;

  /// 官方发布的全文与防御指引（P3-7：预警详情页）。
  final String description;

  /// 失效时刻（epoch 秒），0 表示未知。
  final int endAt;

  /// 发布时间（epoch 秒），null 表示未知。
  final int? issuedAt;

  /// 预警事件码（和风 eventType.code）。
  final String eventCode;
}

/// 主屏的一次性渲染数据（**渲染前算好**，UI 不自己算派生值）。
class ViewData {
  const ViewData({
    required this.cityName,
    required this.updatedLabel,
    required this.tempLabel,
    required this.feelsLabel,
    required this.conditionLabel,
    required this.highLowLabel,
    required this.kind,
    required this.isDay,
    required this.gradientBase,
    required this.localHour,
    required this.cloudCover,
    required this.hours,
    required this.days,
    required this.metrics,
    required this.advice,
    this.minutelyLabel,
    this.aqi,
    this.alerts = const [],
    this.indices = const [],
    this.alertOverflow = 0,
    this.dateHeader = '',
    this.isStale = false,
    this.hourlyShort = false,
    this.curve = const [],
    this.sunProgress,
    this.degradedNotes = const [],
  });

  final String cityName;

  /// 「14:20 更新」/「刚刚」。
  final String updatedLabel;
  final String tempLabel;
  final String feelsLabel;
  final String conditionLabel;

  /// 「21° / 16°」。
  final String highLowLabel;
  final WeatherKind kind;
  final bool isDay;

  /// W-03 令牌渐变；U-02 在 UI 层叠加时段与云量。
  final Gradient3 gradientBase;
  final double localHour;
  final int cloudCover;

  final List<HourView> hours;
  final List<DayView> days;
  final List<MetricView> metrics;
  final List<String> advice;

  /// W-14 文案（无降水时 null → 整条隐藏）。
  final String? minutelyLabel;
  final AqiView? aqi;
  final List<AlertView> alerts;

  /// 生活指数（源缺失时为空 → 卡片整块不渲染）。
  final List<LifeIndexView> indices;
  final int alertOverflow;
  final String dateHeader;

  /// 数据来自过期缓存（C-03 stale）。
  final bool isStale;

  /// 逐小时数据不足（W-06 shortBy）。
  final bool hourlyShort;

  /// 温度曲线坐标（W-07，归一化到 0..1，UI 乘以画布尺寸）。
  final List<({double x, double y})> curve;

  /// 太阳进度（W-13）；极昼/极夜时为 null。
  final double? sunProgress;

  /// 降级提示文案（「部分数据未更新」等，角标显示）。
  final List<String> degradedNotes;

  bool get hasCurve => curve.length >= 2;
}
