/// 分钟级降水点（请求 B，步长 900s）。
class MinutelyPoint {
  const MinutelyPoint({
    required this.time,
    required this.precipMm,
    required this.probPct,
  });

  final int time;
  final double precipMm;
  final int probPct;

  Map<String, dynamic> toJson() => {
    'time': time,
    'precipitation': precipMm,
    'precipitation_probability': probPct,
  };

  static MinutelyPoint fromJson(Map<String, dynamic> j) => MinutelyPoint(
    time: (j['time'] as num).toInt(),
    precipMm: (j['precipitation'] as num?)?.toDouble() ?? 0,
    probPct: (j['precipitation_probability'] as num?)?.toInt() ?? 0,
  );

  static List<MinutelyPoint> listFromApiJson(Map<String, dynamic> j) {
    final times = (j['time'] as List<dynamic>? ?? const [])
        .map((e) => (e as num).toInt())
        .toList();
    final precips = (j['precipitation'] as List<dynamic>? ?? const [])
        .map((e) => (e as num?)?.toDouble() ?? 0)
        .toList();
    final probs = (j['precipitation_probability'] as List<dynamic>? ?? const [])
        .map((e) => (e as num?)?.toInt() ?? 0)
        .toList();
    return List<MinutelyPoint>.generate(
      times.length,
      (i) => MinutelyPoint(
        time: times[i],
        precipMm: i < precips.length ? precips[i] : 0,
        probPct: i < probs.length ? probs[i] : 0,
      ),
    );
  }
}
