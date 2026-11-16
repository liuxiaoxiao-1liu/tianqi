import 'dart:math' as math;

import '../models/air_quality.dart';
import 'aqi_types.dart';

/// 单项断点表（HJ 633-2012，CO 单位 mg/m³，其余 μg/m³）。
class _Breakpoints {
  const _Breakpoints(this.iaqi, this.conc);

  final List<int> iaqi;
  final List<double> conc;
}

const Map<Pollutant, _Breakpoints> _table = {
  Pollutant.pm25: _Breakpoints(
    [0, 50, 100, 150, 200, 300, 400, 500],
    [0, 35, 75, 115, 150, 250, 350, 500],
  ),
  Pollutant.pm10: _Breakpoints(
    [0, 50, 100, 150, 200, 300, 400, 500],
    [0, 50, 150, 250, 350, 420, 500, 600],
  ),
  Pollutant.so2: _Breakpoints(
    [0, 50, 100, 150, 200, 300, 400, 500],
    [0, 50, 150, 475, 800, 1600, 2100, 2620],
  ),
  Pollutant.no2: _Breakpoints(
    [0, 50, 100, 150, 200, 300, 400, 500],
    [0, 40, 80, 180, 280, 565, 750, 940],
  ),
  Pollutant.co: _Breakpoints(
    [0, 50, 100, 150, 200, 300, 400, 500],
    [0, 2, 4, 14, 24, 36, 48, 60],
  ),
  Pollutant.o3: _Breakpoints(
    [0, 50, 100, 150, 200, 300],
    [0, 100, 160, 215, 265, 800],
  ),
};

/// 单项 IAQI（分段线性 + 向上取整，右闭区间；C <= 0 → 0；超上限 → 钳制到末档）。
int iaqiOf(Pollutant pollutant, double concentration) {
  final bp = _table[pollutant]!;
  if (!concentration.isFinite || concentration <= bp.conc.first) return 0;

  final last = bp.conc.length - 1;
  if (concentration >= bp.conc[last]) return bp.iaqi[last];

  for (var i = 1; i <= last; i++) {
    if (concentration <= bp.conc[i]) {
      final cLo = bp.conc[i - 1];
      final cHi = bp.conc[i];
      final iLo = bp.iaqi[i - 1];
      final iHi = bp.iaqi[i];
      final value = (iHi - iLo) / (cHi - cLo) * (concentration - cLo) + iLo;
      return math.min(500, value.ceil());
    }
  }
  return bp.iaqi[last];
}

/// 取参与统计的窗口：以 now 为右端，最近 24 个整点。
///
/// `DataWindow` 同时返回窗口长度，供 `windowShort` 标注（R3：新城市首日窗口不足）。
class AqWindow {
  const AqWindow({required this.points, required this.isShort});

  final List<AqHourPoint> points;
  final bool isShort;
}

AqWindow aqWindow24h(List<AqHourPoint> hourly, int now) {
  final sorted = [...hourly]..sort((a, b) => a.time.compareTo(b.time));
  final upToNow = sorted.where((p) => p.time <= now).toList();
  final start = upToNow.length > 24 ? upToNow.length - 24 : 0;
  final window = upToNow.sublist(start);
  return AqWindow(points: window, isShort: window.length < 24);
}

/// Q-02 中国 AQI 合成（HJ 633-2012）。
///
/// 口径说明：用**24 小时滑动均值**，对应 HJ 633-2012 的**日报口径**。
/// 卡片上必须标注「24 小时均值」，否则用户与别的 App（实时口径）对比会认为数据错误（R11）。
///
/// 返回 null 表示无任何可用污染物（Q-01 走降级）。
AqiResult? computeChinaAqi({
  required List<AqHourPoint> hourly,
  required int now,
}) {
  final window = aqWindow24h(hourly, now);
  if (window.points.isEmpty) return null;

  final items = <AqiItem>[];

  // 六项浓度均值（分母 = 有效点个数，T-02）。CO 显式 ÷1000 转 mg/m³。
  final pm25 = _mean(window.points.map((p) => p.pm25));
  final pm10 = _mean(window.points.map((p) => p.pm10));
  final no2 = _mean(window.points.map((p) => p.no2));
  final so2 = _mean(window.points.map((p) => p.so2));
  final coUg = _mean(window.points.map((p) => p.co));
  final o3 = _o3EightHourMax(window.points);

  if (pm25 != null) {
    items.add(
      AqiItem(
        pollutant: Pollutant.pm25,
        iaqi: iaqiOf(Pollutant.pm25, pm25),
        concentration: pm25,
      ),
    );
  }
  if (pm10 != null) {
    items.add(
      AqiItem(
        pollutant: Pollutant.pm10,
        iaqi: iaqiOf(Pollutant.pm10, pm10),
        concentration: pm10,
      ),
    );
  }
  if (o3 != null) {
    items.add(
      AqiItem(
        pollutant: Pollutant.o3,
        iaqi: iaqiOf(Pollutant.o3, o3),
        concentration: o3,
      ),
    );
  }
  if (no2 != null) {
    items.add(
      AqiItem(
        pollutant: Pollutant.no2,
        iaqi: iaqiOf(Pollutant.no2, no2),
        concentration: no2,
      ),
    );
  }
  if (so2 != null) {
    items.add(
      AqiItem(
        pollutant: Pollutant.so2,
        iaqi: iaqiOf(Pollutant.so2, so2),
        concentration: so2,
      ),
    );
  }
  if (coUg != null) {
    final coMg = coUg / 1000;
    items.add(
      AqiItem(
        pollutant: Pollutant.co,
        iaqi: iaqiOf(Pollutant.co, coMg),
        concentration: coMg,
      ),
    );
  }

  if (items.isEmpty) return null;

  var aqi = 0;
  Pollutant? primary;
  for (final item in items) {
    if (item.iaqi > aqi) {
      aqi = item.iaqi;
      primary = item.pollutant;
    }
  }
  // 仅当 AQI > 50 时输出首要污染物（规范：≤50 不标）。
  final primaryOut = aqi > 50 ? primary : null;

  return AqiResult(
    aqi: aqi,
    primary: primaryOut,
    items: items,
    windowShort: window.isShort,
  );
}

double? _mean(Iterable<double?> xs) {
  var sum = 0.0;
  var n = 0;
  for (final x in xs) {
    if (x == null || !x.isFinite) continue;
    sum += x;
    n++;
  }
  return n == 0 ? null : sum / n;
}

/// O3 取 8 小时滑动均值的最大值。
double? _o3EightHourMax(List<AqHourPoint> points) {
  final values = points.map((p) => p.o3).toList();
  if (values.every((v) => v == null)) return null;
  if (values.length < 8) {
    // 不足 8 点：用现有有效点的均值（标记 windowShort 已由调用方处理）。
    return _mean(values);
  }
  double? best;
  for (var i = 0; i + 8 <= values.length; i++) {
    final avg = _mean(values.sublist(i, i + 8));
    if (avg == null) continue;
    if (best == null || avg > best) best = avg;
  }
  return best ?? _mean(values);
}
