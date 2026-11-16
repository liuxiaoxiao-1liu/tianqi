// U-02 渐变背景生成
// 规格：W-03 令牌 base + isDay + localHour + cloudCover → 三色；dawn(5–9)/dusk(17–21) 用 smoothstep
//       混合晨昏色；云量去饱和 k = 0.25*cloud/100；只在 (kind,isDay,hourBucket) 变化时重算。
import '../material.dart';
import '../../domain/weather/w03_theme_tokens.dart';

/// 晨昏令牌（W-03 令牌表未提供，UI 层按 U-02「晨昏令牌」补的一组暖色）。
const List<Color> _kDawnColors = <Color>[
  Color(0xFFF6A96B),
  Color(0xFFF3C37A),
  Color(0xFFFBE3C4),
];

const List<Color> _kDuskColors = <Color>[
  Color(0xFFD9765F),
  Color(0xFF9C6B8E),
  Color(0xFF5C5F94),
];

/// U-02 纯函数：输入令牌与时段/云量，输出上/中/下三色。
///
/// [isDay] 已在 W-03 选择 base 时生效（夜令牌），这里只参与晨昏权重。
List<Color> buildGradient({
  required Gradient3 base,
  required bool isDay,
  required double localHour,
  required int cloudCover,
}) {
  final colors = <Color>[Color(base.top), Color(base.mid), Color(base.bottom)];

  // 昼相权重：smoothstep 让整点切换不再跳变。
  final dawnWeight =
      smoothstep(5, 7, localHour) * (1 - smoothstep(7, 9, localHour));
  final duskWeight =
      smoothstep(17, 19, localHour) * (1 - smoothstep(19, 21, localHour));

  // 夜间晨昏更暗：把权重压低，避免半夜被暖色糊住（isDay 在此处生效）。
  final nightFactor = isDay ? 1.0 : 0.45;
  // 峰值上限 0.6：晨昏令牌只做"染色"，不做"换底"。不加这个上限，
  // 晴天蓝被 42% 的暖黄一混就变成土黄色（真机早上 7–9 点第一眼就是它）。
  const double peak = 0.6;
  for (var i = 0; i < colors.length; i++) {
    var color = colors[i];
    if (dawnWeight > 0) {
      color =
          Color.lerp(color, _kDawnColors[i], dawnWeight * nightFactor * peak) ??
          color;
    }
    if (duskWeight > 0) {
      color =
          Color.lerp(color, _kDuskColors[i], duskWeight * nightFactor * peak) ??
          color;
    }
    colors[i] = color;
  }

  // 云量去饱和：k = 0.25 * cloud / 100。
  final clampedCloud = cloudCover.clamp(0, 100).toDouble();
  final k = 0.25 * clampedCloud / 100;
  if (k > 0) {
    for (var i = 0; i < colors.length; i++) {
      colors[i] = _desaturate(colors[i], k);
    }
  }
  return colors;
}

/// 标准 smoothstep：edge0 == edge1 时退化为阶跃。
double smoothstep(double edge0, double edge1, double x) {
  if (edge0 == edge1) return x < edge0 ? 0 : 1;
  final t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0).toDouble();
  return t * t * (3 - 2 * t);
}

/// 面积加权平均（上 0.25 / 中 0.5 / 下 0.25），供 U-03 取前景色。
Color averageGradientColor(List<Color> colors) {
  if (colors.isEmpty) return const Color(0xFFFFFFFF);
  const weights = <double>[0.25, 0.5, 0.25];
  var r = 0.0;
  var g = 0.0;
  var b = 0.0;
  var total = 0.0;
  for (var i = 0; i < colors.length; i++) {
    final w = i < weights.length ? weights[i] : 0.0;
    if (w <= 0) continue;
    r += colors[i].r * w;
    g += colors[i].g * w;
    b += colors[i].b * w;
    total += w;
  }
  if (total <= 0) return colors.first;
  return Color.from(
    alpha: 1,
    red: r / total,
    green: g / total,
    blue: b / total,
  );
}

Color _desaturate(Color color, double k) {
  // lum = 0.299R + 0.587G + 0.114B
  final lum = 0.299 * color.r + 0.587 * color.g + 0.114 * color.b;
  return Color.from(
    alpha: color.a,
    red: color.r * (1 - k) + lum * k,
    green: color.g * (1 - k) + lum * k,
    blue: color.b * (1 - k) + lum * k,
  );
}

/// U-02 的 last-key 缓存：同一小时桶内不重算，避免逐帧/每次 build 产生新渐变。
class GradientCache {
  String? _lastKey;
  List<Color> _lastColors = const <Color>[];

  List<Color> resolve({
    required Gradient3 base,
    required bool isDay,
    required double localHour,
    required int cloudCover,
  }) {
    // 规格：只在 (kind, isDay, hourBucket) 变化时重算，一小时一次。
    final key =
        '${base.top},${base.mid},${base.bottom}|$isDay|${localHour.floor()}';
    if (key == _lastKey) return _lastColors;
    _lastKey = key;
    _lastColors = buildGradient(
      base: base,
      isDay: isDay,
      localHour: localHour,
      cloudCover: cloudCover,
    );
    return _lastColors;
  }
}
