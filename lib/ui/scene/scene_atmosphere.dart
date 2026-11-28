// 场景氛围层：程序化星空/流星 + 日月光晕。
//
// 为什么是「画」而不是「贴图」：
// - 星空贴图只有一张静态纹理，怎么动都是整图平移，看起来像在太空里飞；
//   程序化星点能各自闪烁、能偶尔划过一颗流星，这才是夜里抬头的感觉。
// - 日月光晕的位置必须和素材里的太阳/月亮对齐，而那个位置是构建期从图里
//   采样出来的（`tool/build_assets.py` 的 `_glow_point`），贴图做不到。
// - 零新增素材：全部用 `hashUnit`（纯函数噪声）生成，同一种子永远同一片星空。
//
// 一切都在「已解码的 ui.Image 之上」用 Canvas 画，因此不占额外图片内存。
import 'dart:math' as math;
import 'dart:ui' as ui;

import '../../core/random.dart';
import '../material.dart';
import 'scene_palette.g.dart';
import 'scene_types.dart';

/// 星点数量。1280×2773 的整图上 90 颗大约对应「城市郊区晴夜」的密度：
/// 再多会显得像噪点，再少会觉得空。
const int kStarCount = 90;

/// 星点半径范围（dp）。
const double kStarMinRadius = 0.7;
const double kStarMaxRadius = 1.9;

/// 星点闪烁周期范围（秒）。每颗星在自己的区间里取，整体不会同频呼吸。
const double kStarTwinkleMinS = 2.6;
const double kStarTwinkleMaxS = 7.4;

/// 流星出现间隔范围（秒）：20–44 秒一颗。
///
/// 太频繁会像屏保，太稀又看不到。这个区间里用户平均看 30 秒能撞见一颗。
const double kMeteorIntervalMinS = 20;
const double kMeteorIntervalMaxS = 44;

/// 一颗流星划过天空的时长（秒）。
const double kMeteorDurationS = 0.85;

/// 光晕最大半径（相对屏宽的比例）。
const double kGlowMaxRadiusFraction = 0.62;

/// 光晕呼吸周期（秒）：与 Ken Burns 的 40 秒错开，免得两个节奏撞在一起。
const double kGlowBreathPeriodS = 26;

/// 是否需要在这张素材上画星空。
///
/// 只有晴夜。雨雪雾的夜空里看不到星星（现实如此），而有夜景素材的章节
/// 本身已经有自己的天空细节，再叠星点会脏。
bool wantsStars(SceneChapter chapter, bool night) =>
    chapter == SceneChapter.clear && night;

/// 是否需要在这张素材上画日/月晕。
///
/// 两个条件缺一不可：
/// 1. **晴天**——雨夜的高光往往是街灯，画成月晕会很假；
/// 2. **这张图真的有天体**（`ArtPalette.hasGlow`）——晴昼那张其实是日落暖光、
///    画面里没有太阳，凭空造一个光晕比不画更糟。
///
/// 天体位置由 `tool/build_assets.py` 的 `GLOW_POINTS` 人工标定，
/// 用 `python3 tool/build_assets.py glowcheck` 可把标定位置画到图上核对。
bool wantsGlow(SceneChapter chapter, ArtPalette? art) =>
    chapter == SceneChapter.clear && art != null && art.hasGlow;

/// 星空/光晕的透明度（0..1），由缓动与强度共同决定。
///
/// 抽成纯函数便于单测：判「该不该画」是策略，判「画多亮」也是策略，
/// 两者都不该埋在 paint 里。
double atmosphereOpacity({
  required bool enabled,
  required bool reduceMotion,
  required double strength,
}) {
  if (!enabled) return 0;
  if (strength <= 0) return 0;
  // reduceMotion 不是完全不画，而是画成**静止**的（固定亮度）：
  // 星星本来就是夜空的组成部分，整片删掉反而像素材缺失。
  return strength.clamp(0.0, 1.0) * (reduceMotion ? 0.75 : 1.0);
}

/// 第 i 颗星在 [0,1) 归一化坐标上的位置与参数。
///
/// 用 `hashUnit` 而不是 `Random()`：同一次运行的每一帧、每一次重建都必须
/// 拿到同一片星空，否则星星会每帧乱跳（这是「用带状态随机源画背景」的经典坑）。
class StarSpec {
  const StarSpec({
    required this.x,
    required this.y,
    required this.radius,
    required this.phase,
    required this.periodS,
    required this.baseAlpha,
  });

  final double x;
  final double y;
  final double radius;

  /// 闪烁相位（0..1），让每颗星的明暗不同步。
  final double phase;

  /// 该星的闪烁周期（秒）。
  final double periodS;

  /// 基础亮度（0..1）：亮星与暗星混合，避免一片「led 点阵」。
  final double baseAlpha;

  /// 该星在 `time` 时刻的亮度。
  double alphaAt(double time) {
    if (periodS <= 0) return baseAlpha;
    final double t = (time / periodS + phase) % 1.0;
    // 0.55 是暗端：不闪到全黑，否则会看到星星「一明一灭」像坏点。
    final double wave = 0.55 + 0.45 * (1 - math.cos(t * 2 * math.pi)) / 2;
    return (baseAlpha * wave).clamp(0.0, 1.0);
  }
}

/// 生成整片星空（确定性：同一 [count] 永远同一结果）。
List<StarSpec> buildStars({int count = kStarCount}) {
  final List<StarSpec> stars = <StarSpec>[];
  for (int i = 0; i < count; i++) {
    // 每个星用 6 个互不相关的种子，避免 x/y/相位彼此相关（那样会排成斜线）。
    final double x = hashUnit(i * 6 + 1);
    final double y = hashUnit(i * 6 + 2);
    final double r = hashUnit(i * 6 + 3);
    final double phase = hashUnit(i * 6 + 4);
    final double period = hashUnit(i * 6 + 5);
    final double base = hashUnit(i * 6 + 6);
    stars.add(
      StarSpec(
        // 留 2% 边：贴着边缘的星会被平铺镜像放大成半个光斑。
        x: x * 0.96 + 0.02,
        // 星空只在上半屏：地面部分不该长星。
        y: y * 0.58 + 0.02,
        radius: kStarMinRadius + (kStarMaxRadius - kStarMinRadius) * r * r,
        phase: phase,
        periodS:
            kStarTwinkleMinS + (kStarTwinkleMaxS - kStarTwinkleMinS) * period,
        baseAlpha: 0.35 + 0.65 * base * base,
      ),
    );
  }
  return stars;
}

/// 按时间取当前位置的流星（没有就返回 null）。
class MeteorSpec {
  const MeteorSpec({
    required this.progress,
    required this.startX,
    required this.startY,
    required this.angleDeg,
    required this.length,
  });

  /// 0..1：这一颗划过天空的进度。
  final double progress;

  /// 起点（归一化坐标）。
  final double startX;
  final double startY;

  /// 飞行方向（度，向右下为 0→90）。
  final double angleDeg;

  /// 拖尾长度（相对屏宽）。
  final double length;
}

/// 计算 `time` 时刻是否有流星，以及它飞到哪了。
///
/// 节奏：每 `20–44` 秒一颗，一颗飞 `0.85` 秒。用「第几个周期 + 周期内进度」
/// 推出，所以完全无状态、可任意跳时间（测试直接喂 time 就能验）。
MeteorSpec? meteorAt(double time) {
  if (time < 0) return null;
  // 逐周期累加，因为每个周期长度不同（由 hashUnit 决定）。
  double cycleStart = 0;
  for (int n = 0; n < 600; n++) {
    final double span =
        kMeteorIntervalMinS +
        (kMeteorIntervalMaxS - kMeteorIntervalMinS) * hashUnit(n * 11 + 3);
    if (time < cycleStart + span) {
      final double local = time - cycleStart;
      if (local > kMeteorDurationS) return null;
      return MeteorSpec(
        progress: (local / kMeteorDurationS).clamp(0.0, 1.0),
        startX: 0.08 + 0.74 * hashUnit(n * 11 + 5),
        startY: 0.04 + 0.26 * hashUnit(n * 11 + 7),
        angleDeg: 18 + 34 * hashUnit(n * 11 + 9),
        length: 0.18 + 0.16 * hashUnit(n * 11 + 11),
      );
    }
    cycleStart += span;
  }
  return null;
}

/// 把星空、流星、光晕画进 canvas。
///
/// [target] 是整图当前的绘制矩形（已含视差与 Ken Burns 缩放），
/// 这样星点与光晕会**跟着画面一起动**，而不是浮在上面像贴纸。
void paintAtmosphere(
  Canvas canvas,
  Size size, {
  required SceneInput input,
  required Rect target,
  required double time,
  required bool reduceMotion,
}) {
  final ArtPalette? art = kArtPalette[input.scenePath];

  if (wantsGlow(input.chapter, art)) {
    _paintGlow(canvas, size, art!, target, time, reduceMotion);
  }
  if (wantsStars(input.chapter, input.night)) {
    _paintStars(canvas, size, target, time, reduceMotion);
    _paintMeteor(canvas, size, target, time);
  }
}

void _paintGlow(
  Canvas canvas,
  Size size,
  ArtPalette art,
  Rect target,
  double time,
  bool reduceMotion,
) {
  // 光晕跟着画面的变换走：把归一化坐标映射到 target 矩形里。
  final Offset center = Offset(
    target.left + target.width * art.glowX,
    target.top + target.height * art.glowY,
  );
  final double breath = reduceMotion
      ? 1.0
      : 0.88 + 0.12 * (1 - math.cos(time * 2 * math.pi / kGlowBreathPeriodS)) / 2;
  final double radius =
      size.width * kGlowMaxRadiusFraction * (0.85 + 0.15 * art.glowStrength) * breath;
  final double alpha = atmosphereOpacity(
    enabled: true,
    reduceMotion: reduceMotion,
    strength: art.glowStrength,
  );
  // 夜间（月亮）用冷白，白天（太阳）用暖白。
  final Color tint = art.inkBand.computeLuminance() < 0.18
      ? const Color(0xFFF2F6FF)
      : const Color(0xFFFFF4E0);
  final Paint paint = Paint()
    ..blendMode = BlendMode.screen
    ..shader = ui.Gradient.radial(center, radius, <Color>[
      tint.withValues(alpha: 0.26 * alpha),
      tint.withValues(alpha: 0.10 * alpha),
      tint.withValues(alpha: 0),
    ], const <double>[0.0, 0.45, 1.0]);
  canvas.drawCircle(center, radius, paint);
}

void _paintStars(
  Canvas canvas,
  Size size,
  Rect target,
  double time,
  bool reduceMotion,
) {
  final List<StarSpec> stars = buildStars();
  final Paint paint = Paint()..blendMode = BlendMode.screen;
  for (final StarSpec star in stars) {
    final Offset p = Offset(
      target.left + target.width * star.x,
      target.top + target.height * star.y,
    );
    // 视口外的星直接跳过：target 可能比屏幕大（overscan + 缩放）。
    if (p.dx < -4 || p.dx > size.width + 4) continue;
    if (p.dy < -4 || p.dy > size.height + 4) continue;
    final double a = reduceMotion
        ? star.baseAlpha * 0.75
        : star.alphaAt(time) * 0.9;
    paint.color = Colors.white.withValues(alpha: a);
    canvas.drawCircle(p, star.radius, paint);
  }
}

void _paintMeteor(Canvas canvas, Size size, Rect target, double time) {
  final MeteorSpec? m = meteorAt(time);
  if (m == null) return;
  // 透明度：中间亮、两端淡出，避免「突然出现 / 突然消失」。
  final double fade = math.sin(m.progress * math.pi).clamp(0.0, 1.0);
  if (fade <= 0.01) return;

  final double rad = m.angleDeg * math.pi / 180;
  final double travel = target.width * 0.55;
  final Offset head = Offset(
    target.left + target.width * m.startX + math.cos(rad) * travel * m.progress,
    target.top + target.height * m.startY + math.sin(rad) * travel * m.progress,
  );
  final Offset tail = head - Offset(
    math.cos(rad) * target.width * m.length,
    math.sin(rad) * target.width * m.length,
  );
  final Paint paint = Paint()
    ..blendMode = BlendMode.screen
    ..strokeWidth = 1.4
    ..strokeCap = StrokeCap.round
    ..shader = ui.Gradient.linear(tail, head, <Color>[
      Colors.white.withValues(alpha: 0),
      Colors.white.withValues(alpha: 0.55 * fade),
      Colors.white.withValues(alpha: 0.9 * fade),
    ], const <double>[0.0, 0.7, 1.0]);
  canvas.drawLine(tail, head, paint);
  // 头部一个小亮点，像燃烧的核。
  canvas.drawCircle(
    head,
    1.6,
    Paint()
      ..blendMode = BlendMode.screen
      ..color = Colors.white.withValues(alpha: 0.95 * fade),
  );
}
