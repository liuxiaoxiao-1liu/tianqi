/// 预警严重级（S-07 排序：红 > 橙 > 黄 > 蓝）。
enum AlertSeverity {
  blue(1),
  yellow(2),
  orange(3),
  red(4);

  const AlertSeverity(this.weight);
  final int weight;

  /// W-16：橙/红让位（只显示预警），黄/蓝不让位。
  bool get displacesAdvice => this == orange || this == red;

  static AlertSeverity fromCode(String? code) {
    switch (code?.toLowerCase()) {
      case 'red':
      case 'severe':
      case '4':
        return red;
      case 'orange':
      case '3':
        return orange;
      case 'yellow':
      case '2':
        return yellow;
      case 'blue':
      case '1':
      default:
        return blue;
    }
  }
}

/// 天气预警（S-07）。
class WeatherAlert {
  const WeatherAlert({
    required this.id,
    required this.title,
    required this.severity,
    required this.startAt,
    required this.endAt,
    this.eventCode = '',
    this.description = '',
    this.source = '',
    this.issuedAt,
  });

  final String id;

  /// 标题，如「暴雨橙色预警」。
  final String title;
  final AlertSeverity severity;

  /// 生效开始/结束，epoch 秒。
  final int startAt;
  final int endAt;

  final String eventCode;
  final String description;

  /// 发布机构（合规：预警必须保留原始发布机构）。
  final String source;
  final int? issuedAt;

  bool isActiveAt(int now) => startAt <= now && now <= endAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'severity': severity.name,
    'startAt': startAt,
    'endAt': endAt,
    'eventCode': eventCode,
    'description': description,
    'source': source,
    'issuedAt': issuedAt,
  };

  static WeatherAlert fromJson(Map<String, dynamic> j) => WeatherAlert(
    id: j['id'] as String? ?? '',
    title: j['title'] as String? ?? '',
    severity: AlertSeverity.fromCode(j['severity'] as String?),
    startAt: (j['startAt'] as num?)?.toInt() ?? 0,
    endAt: (j['endAt'] as num?)?.toInt() ?? 0,
    eventCode: j['eventCode'] as String? ?? '',
    description: j['description'] as String? ?? '',
    source: j['source'] as String? ?? '',
    issuedAt: (j['issuedAt'] as num?)?.toInt(),
  );
}
