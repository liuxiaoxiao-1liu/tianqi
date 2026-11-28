// 写实场景索引：章节由天气枚举决定，昼夜由实况 is_day 决定。
//
// 素材契约（改动请同步 tool/build_assets.py 与 docs/06 §4.5）：
//   assets/scenes/<NN>_<chapter>[_night].webp   1280×2773，整图背景
//   assets/overlays/<NN>_<kind>.webp            1080×2340，screen 混合的叠加层
// 配色（顶部文字区平均色）由 tool/build_assets.py palette 采样进 scene_palette.g.dart，
// 界面据此在**解码前**就能定下前景明暗，不会出现首帧文字颜色跳变。
import 'dart:math' as math;

import '../../domain/models/current_weather.dart';
import '../../domain/models/weather_kind.dart';
import '../../domain/view/view_data.dart';
import '../material.dart';
import '../theme/u02_gradient.dart';
import '../theme/u03_contrast.dart';
import '../u05_budget.dart';
import 'scene_palette.g.dart';

enum SceneChapter { clear, cloudy, rain, snow, fog, thunder }

/// 白天素材。
///
/// v1.7（2026-11-28）：雷暴有了专属白天素材 `12_thunder_day`，不再借用雨景。
const Map<SceneChapter, String> _dayAssets = <SceneChapter, String>{
  SceneChapter.clear: 'assets/scenes/01_clear_day.webp',
  SceneChapter.cloudy: 'assets/scenes/03_cloudy.webp',
  SceneChapter.rain: 'assets/scenes/04_rain.webp',
  SceneChapter.snow: 'assets/scenes/05_snow.webp',
  SceneChapter.fog: 'assets/scenes/06_fog.webp',
  SceneChapter.thunder: 'assets/scenes/12_thunder_day.webp',
};

/// 真夜景素材。
///
/// v1.7（2026-11-28）：多云有了夜景素材 `11_cloudy_night`，
/// **6 章节 × 昼夜 = 12 格从此全部有真图**，不再需要「白天图压暗偏蓝」。
/// `sceneNeedsNightDim` 现在对所有章节都返回 false（保留该函数是为了
/// 将来新增章节时仍有兜底路径）。
const Map<SceneChapter, String> _nightAssets = <SceneChapter, String>{
  SceneChapter.clear: 'assets/scenes/02_clear_night.webp',
  SceneChapter.cloudy: 'assets/scenes/11_cloudy_night.webp',
  SceneChapter.rain: 'assets/scenes/08_rain_night.webp',
  SceneChapter.snow: 'assets/scenes/09_snow_night.webp',
  SceneChapter.fog: 'assets/scenes/10_fog_night.webp',
  SceneChapter.thunder: 'assets/scenes/07_thunder_night.webp',
};

const Map<SceneChapter, String> _overlayAssets = <SceneChapter, String>{
  SceneChapter.rain: 'assets/overlays/01_rain.webp',
  SceneChapter.snow: 'assets/overlays/02_snow.webp',
  SceneChapter.fog: 'assets/overlays/03_fog.webp',
  SceneChapter.thunder: 'assets/overlays/04_lightning_bolt.webp',
};

String scenePathFor(SceneChapter chapter, bool night) =>
    (night ? _nightAssets[chapter] : null) ?? _dayAssets[chapter]!;

String? overlayPathFor(SceneChapter chapter) => _overlayAssets[chapter];

/// 该章节夜里是否需要「把白天图压暗」（只对没有夜景素材的章节为 true）。
bool sceneNeedsNightDim(SceneChapter chapter) =>
    !_nightAssets.containsKey(chapter);

/// 该素材本身是不是夜景（与章节无关：白天也可能用到夜景图，反之亦然）。
bool sceneIsNightArt(String path) => _nightAssets.containsValue(path);

/// 声明的全部素材路径（测试据此核对文件是否真的存在、配色表是否覆盖）。
Set<String> get declaredSceneAssets => <String>{
  ..._dayAssets.values,
  ..._nightAssets.values,
};

Set<String> get declaredOverlayAssets => _overlayAssets.values.toSet();

/// W-01 天气枚举 → 场景章节。
SceneChapter sceneChapterOf(WeatherKind kind) => switch (kind) {
  WeatherKind.clear || WeatherKind.mostlyClear => SceneChapter.clear,
  WeatherKind.partly ||
  WeatherKind.overcast ||
  WeatherKind.unknown => SceneChapter.cloudy,
  WeatherKind.drizzle ||
  WeatherKind.rain ||
  WeatherKind.freezingDrizzle ||
  WeatherKind.freezingRain ||
  WeatherKind.showers => SceneChapter.rain,
  WeatherKind.snow || WeatherKind.snowShowers => SceneChapter.snow,
  WeatherKind.fog => SceneChapter.fog,
  WeatherKind.thunder => SceneChapter.thunder,
};

/// 场景层的输入：全部来自已采集数据，UI 不做二次网络请求。
class SceneInput {
  const SceneInput({
    required this.chapter,
    required this.night,
    required this.windKmh,
    required this.windDirDeg,
    required this.rainIntensity,
    required this.rhPct,
  });

  final SceneChapter chapter;
  final bool night;
  final double windKmh;
  final int windDirDeg;

  /// 降水强度（0–1）：实况降水量，用于叠加层浓度与下落速度。
  final double rainIntensity;

  /// 相对湿度（%）：雾/雪的叠加层浓度。
  final int rhPct;

  String get scenePath => scenePathFor(chapter, night);

  String? get overlayPath => overlayPathFor(chapter);

  /// 夜里且没有夜景素材 → 压暗白天图。
  double get nightDim =>
      night && sceneNeedsNightDim(chapter) ? kSceneNightDimAlpha : 0;

  /// 同一次切换里「画面是否真的变了」：章节或昼夜任一变化才算。
  bool sameSceneAs(SceneInput? other) =>
      other != null && other.chapter == chapter && other.night == night;

  SceneInput copyWith({bool? night}) => SceneInput(
    chapter: chapter,
    night: night ?? this.night,
    windKmh: windKmh,
    windDirDeg: windDirDeg,
    rainIntensity: rainIntensity,
    rhPct: rhPct,
  );

  /// 从渲染数据 + 实况构造；没有实况时返回 null（场景层保持渐变兜底）。
  static SceneInput? from({
    required ViewData? view,
    required CurrentWeather? current,
  }) {
    if (view == null || current == null) return null;
    final double precip = current.precipMm;
    return SceneInput(
      chapter: sceneChapterOf(view.kind),
      night: !view.isDay,
      windKmh: current.windKmh,
      windDirDeg: current.windDirDeg,
      rainIntensity: precip <= 0 ? 0 : (precip / 8).clamp(0.08, 1.0),
      rhPct: current.rhPct,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SceneInput &&
      other.chapter == chapter &&
      other.night == night &&
      other.windKmh == windKmh &&
      other.windDirDeg == windDirDeg &&
      other.rainIntensity == rainIntensity &&
      other.rhPct == rhPct;

  @override
  int get hashCode => Object.hash(
    chapter,
    night,
    windKmh,
    windDirDeg,
    rainIntensity,
    rhPct,
  );
}

/// 场景控制器：绘制层只读这里的数据、进度与视差偏移。
///
/// 交叉淡化放在绘制层内部（而不是 AnimatedSwitcher）：同一时刻只有一个场景层、
/// 一个 ticker，旧画面只多画一次整图，不会再叠一层毛玻璃把过渡期挤到掉帧。
class SceneController extends ChangeNotifier {
  SceneInput? _input;
  SceneInput? _from;
  double _fade = 1;
  double _time = 0;

  double tiltX = 0;
  double tiltY = 0;
  bool tiltReady = false;

  SceneInput? get input => _input;

  /// 正在淡出的上一屏（[fade] 到 1 后清空）。
  SceneInput? get from => _from;

  /// 交叉淡化进度 0→1。
  double get fade => _fade;

  /// 动画时间轴（秒），由 ticker 推进：闪电节奏、叠加层滚动都用它，可复现。
  double get time => _time;

  bool get isTransitioning => _from != null && _fade < 1;

  void setInput(SceneInput? value) {
    if (_input == value) return;
    if (_input == null || value == null || _input!.sameSceneAs(value)) {
      // 首次给值 / 清空 / 同章节同昼夜（只是风、湿度变了）：直接换，不叠化。
      _input = value;
      _from = null;
      _fade = 1;
      notifyListeners();
      return;
    }
    _from = _input;
    _input = value;
    _fade = 0;
    notifyListeners();
  }

  /// 直接跳到过渡结束（reduceMotion / 退后台时用，避免留一张半透明画面）。
  void finishTransition() {
    if (_from == null && _fade == 1) return;
    _from = null;
    _fade = 1;
    notifyListeners();
  }

  /// 推进动画；返回 true 表示还有下一帧（ticker 可以继续跑）。
  bool advance(double dtSeconds) {
    _time += dtSeconds;
    if (_from != null) {
      _fade += dtSeconds * 1000 / kSceneFadeMs;
      if (_fade >= 1) {
        _fade = 1;
        _from = null;
      }
    }
    notifyListeners();
    return isTransitioning;
  }

  void updateTilt(double x, double y) {
    final double nx = ((x / 9.8).clamp(-1.0, 1.0) - tiltX) * 0.08;
    final double ny = ((y / 9.8).clamp(-1.0, 1.0) - tiltY) * 0.08;
    if (!tiltReady) {
      tiltX = nx;
      tiltY = ny;
      tiltReady = true;
      notifyListeners();
      return;
    }
    // 静止时传感器也在抖动：变化太小就不重绘（U-05 省电）。
    if (nx.abs() + ny.abs() < kSceneTiltEpsilon) return;
    tiltX += nx;
    tiltY += ny;
    notifyListeners();
  }
}

/// U-03 决策结果：用深墨还是白字，以及顶部场景带该压多少。
class SceneInk {
  const SceneInk({
    required this.darkInk,
    required this.bandScrimOpacity,
    required this.contrast,
  });

  final bool darkInk;

  /// 顶部文字区局部压暗/提亮的不透明度（只盖场景带，不盖整屏）。
  final double bandScrimOpacity;

  /// 选中前景在文字区上的实际对比度（≥ [kContrastBody] 才算达标）。
  final double contrast;
}

/// 决定写实背景上的前景明暗。
///
/// 依据是素材顶部文字区的平均色（`scene_palette.g.dart`），走 U-03 同一套
/// `pickForeground`：先白、再深墨、都不够就白字 + 压暗。素材没有配色条目时
/// （换了图还没跑 palette）退回渐变亮度估算，行为与关闭写实背景时一致。
SceneInk decideSceneInk({
  required SceneInput? input,
  required List<Color> fallbackGradient,
}) {
  final ArtPalette? art = input == null ? null : kArtPalette[input.scenePath];
  if (art == null) {
    // 没有配色表：按渐变亮度估算，与关闭写实背景时的决策同源。
    final Color avg = averageGradientColor(fallbackGradient);
    final choice = pickForeground(avg, minRatio: kContrastBody);
    final bool darkInk = !choice.isLight;
    final Color shown = choice.maskOpacity > 0
        ? compositeBlack(avg, choice.maskOpacity)
        : avg;
    return SceneInk(
      darkInk: darkInk,
      bandScrimOpacity:
          (darkInk ? kSceneBandScrimForInk : kSceneBandScrimForWhite) +
          choice.maskOpacity,
      contrast: contrastRatio(choice.color, shown),
    );
  }

  // 白天用素材原色；夜间分两种：夜景素材用自己的色，压暗的用压暗后的色。
  final Color band = (input!.nightDim > 0) ? art.inkBandNight : art.inkBand;
  final choice = pickForeground(band, minRatio: kContrastBody);
  final bool darkInk = !choice.isLight;
  final Color fg = darkInk ? kContrastInk : kContrastWhite;
  // 需要遮罩时，实际看到的是「压暗后」的场景带。
  final Color shown = choice.maskOpacity > 0
      ? compositeBlack(band, choice.maskOpacity)
      : band;
  return SceneInk(
    darkInk: darkInk,
    bandScrimOpacity:
        ((darkInk ? kSceneBandScrimForInk : kSceneBandScrimForWhite) +
                choice.maskOpacity)
            .clamp(0.0, 0.45),
    contrast: contrastRatio(fg, shown),
  );
}

/// 该章节是否需要「快节奏」逐帧动画（雨/雪/雾/雷的叠加层在滚）。
///
/// 晴/多云不走这条路：它们只有一层整图缓推，用 [kSceneKenBurnsFps] 就够。
/// 抽成纯函数是为了让「用哪档帧率」可单测，不必去读私有 State。
bool isAnimatedChapter(SceneChapter? chapter) => switch (chapter) {
  SceneChapter.rain ||
  SceneChapter.snow ||
  SceneChapter.fog ||
  SceneChapter.thunder => true,
  _ => false,
};

/// 按章节选帧间隔（微秒）：快节奏 30fps、缓推 8fps。
int frameIntervalUsFor(SceneChapter? chapter) =>
    isAnimatedChapter(chapter) ? kSceneFrameIntervalUs : kSceneKenBurnsIntervalUs;

/// 场景重绘的驱动方式说明（1.7.0 真机实测后改写）。
///
/// 历史：v1.7 之前用 `Ticker` 驱动，并在回调里按 [frameIntervalUsFor] 节流。
/// 那个写法有个隐藏的浪费——`Ticker` 在每个 vsync 都申请一帧，节流只是让
/// 回调「不推进时间轴」，**帧照样排、引擎照样合成**。真机实测：主屏静置、
/// 晴夜场景，CPU 87%，raster 线程占满一个核的 60%，而同一套场景层在设置页
/// （`reduceMotion: true`，不启 Ticker）是稳定的 0.0%。
///
/// 现在改为 `Timer.periodic` 按目标帧率直接驱动，重绘率真的落到 8/30fps。
/// 顺带消掉了下面这个坑：
///
/// 旧的容差常量 `kFrameAdvanceToleranceUs`（半拍 4200us）是为了绕开
/// 「vsync 量化漂移」——120Hz 屏每拍 8333us，1/30 秒要 33333us，
/// 4 拍只有 33332us（差 1us），严格 `>=` 会判「还没到」被迫退到 5 拍
/// = 24fps。改成定时器后不存在这个问题：定时器不对齐 vsync，间隔就是
/// 声称的间隔。那段逻辑连同常量一起删除，不给下一个人留死代码。
/// Ken Burns 缓推的缩放系数（1.00 → 1.03 → 1.00 的正弦呼吸）。
///
/// 用 `1 - cos` 而不是 `sin`：t=0 时返回 1.0（最远），首帧不会「先跳大再缩回」。
/// 上限受 [kSceneOverscan] 约束——1.03 < 1.06，所以永远不露边缘。
double kenBurnsZoomAt(double timeSeconds) {
  final double wave =
      (1 - math.cos(timeSeconds * 2 * math.pi / kSceneKenBurnsPeriodS)) / 2;
  return 1 + kSceneKenBurnsZoom * wave;
}

/// 测试专用：关掉场景的逐帧动画。
///
/// 为什么需要它：Ken Burns 缓推让 Ticker **永不停止**，而 `pumpAndSettle`
/// 的定义是「一直 pump 到不再排帧」——两者天然冲突，53 处 `pumpAndSettle`
/// 会全部超时。
///
/// 这不是为了迁就测试而妥协功能，而是 Flutter 自己的惯例：
/// 框架也为阴影/语义动画提供了 `debugDisableShadows` 这类总开关。
/// 由 `test/flutter_test_config.dart` 统一置 true；
/// `scene_layer_test` 里要验证动画的用例会临时改回 false。
bool debugDisableSceneMotion = false;
