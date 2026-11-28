// 写实场景绘制：整图背景 + screen 混合叠加层（雨/雪/雾/雷）。
//
// 交叉淡化在绘制层内部完成：先画旧画面（不透明），再把新画面按进度叠上去。
// 这样同一时刻只有一个场景层、一个动画时间轴，过渡期不会出现两套毛玻璃齐跑
// （AnimatedSwitcher 会同时渲染新旧两个子树，正是最容易掉帧的时刻）。
// 素材未解码完时返回透明，由底层渐变兜底。
import 'dart:math' as math;
import 'dart:ui' as ui;

import '../../core/random.dart';
import '../material.dart';
import '../u05_budget.dart';
import 'art_book.dart';
import 'scene_atmosphere.dart';
import 'scene_sky_drift.dart';
import 'scene_types.dart';

class ScenePainter extends CustomPainter {
  ScenePainter({
    required Listenable repaint,
    required this.controller,
    this.alignment = Alignment.center,
    this.reduceMotion = false,
  }) : super(repaint: repaint);

  final SceneController controller;

  /// 系统「减少动态效果」：星空/光晕降级成静止，不闪烁、不呼吸。
  final bool reduceMotion;

  /// 素材的裁切基准：整屏用居中；二级页只有顶部一条（156dp）时用 [Alignment.topCenter]，
  /// 这样它看起来就是同一张照片的上沿，而不是照片中段被放大的一段。
  final Alignment alignment;

  /// 背景层不参与命中测试：否则它会吞掉落在照片区域上的点击。
  @override
  bool hitTest(Offset position) => false;

  @override
  void paint(Canvas canvas, Size size) {
    final SceneInput? cur = controller.input;
    if (cur == null) return;

    final SceneInput? prev = controller.isTransitioning ? controller.from : null;
    _ensure(cur);
    if (prev != null) _ensure(prev);

    final ui.Image? curImg = ArtBook.instance.peek(cur.scenePath);
    if (curImg == null) return;
    final ui.Image? prevImg = prev == null
        ? null
        : ArtBook.instance.peek(prev.scenePath);

    final double t = controller.fade;

    // 视差偏移：两个画面共用同一偏移，避免过渡期「抖动一下」。
    final double tx = controller.tiltReady
        ? controller.tiltX
        : math.sin(controller.time * 0.25) * 0.3;
    final double ty = controller.tiltReady
        ? controller.tiltY
        : math.cos(controller.time * 0.21) * 0.2;

    final bool crossFade =
        prev != null && prevImg != null && prev.scenePath != cur.scenePath;

    // 旧画面垫底 → 新画面按进度叠上来（同路径的昼夜切换不重复画整图）。
    // 过渡期不画天空漂移：两套天空带同时平移会互相咬，且过渡只有 350ms。
    Rect? curRect;
    if (crossFade) {
      _paintPhoto(canvas, size, prevImg, alpha: 1, tx: tx, ty: ty);
      curRect = _paintPhoto(canvas, size, curImg, alpha: t, tx: tx, ty: ty);
    } else {
      curRect = _paintPhoto(canvas, size, curImg, alpha: 1, tx: tx, ty: ty);
      if (curRect != null && !reduceMotion && !debugDisableSkyDrift) {
        _paintSkyDrift(canvas, curImg, cur.scenePath, dest: curRect);
      }
    }

    // 夜间压暗：只有「没有夜景素材」的章节需要，且随过渡插值（多云日→夜不再突兀变黑）。
    final double dimFrom = _dimOf(prev);
    final double dimTo = _dimOf(cur);
    final double dim = crossFade ? dimFrom + (dimTo - dimFrom) * t : dimTo;
    if (dim > 0.001) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..blendMode = BlendMode.multiply
          ..color = kSceneNightDimColor.withValues(alpha: kSceneNightDimAlpha * dim),
      );
    }

    if (crossFade) {
      _paintOverlayLayer(canvas, size, prev, alphaScale: 1 - t);
      _paintOverlayLayer(canvas, size, cur, alphaScale: t);
    } else {
      _paintOverlayLayer(canvas, size, cur, alphaScale: 1);
    }

    // 氛围层（星空/流星/日月光晕）：画在整图之上、暗角之下。
    // 传入 curRect 让它跟着视差与缓推一起动，而不是浮在屏幕上像贴纸。
    if (curRect != null && !crossFade) {
      paintAtmosphere(
        canvas,
        size,
        input: cur,
        target: curRect,
        time: controller.time,
        reduceMotion: reduceMotion,
      );
    }

    final double nightFrom = _nightOf(prev);
    final double nightTo = _nightOf(cur);
    _finish(
      canvas,
      size,
      crossFade ? nightFrom + (nightTo - nightFrom) * t : nightTo,
    );
  }

  void _ensure(SceneInput input) {
    ArtBook.instance.ensure(
      input.scenePath,
      targetWidth: kSceneDecodeWidthPx,
    );
    final String? overlay = input.overlayPath;
    if (overlay != null) {
      ArtBook.instance.ensure(overlay, targetWidth: kOverlayDecodeWidthPx);
    }
  }

  static double _dimOf(SceneInput? input) =>
      input == null || input.nightDim <= 0 ? 0 : 1;

  static double _nightOf(SceneInput? input) =>
      input != null && input.night ? 1 : 0;

  /// 画整图，返回它实际落到的矩形（供氛围层贴合，返回 null 表示没画）。
  Rect? _paintPhoto(
    Canvas canvas,
    Size size,
    ui.Image scene, {
    required double tx,
    required double ty,
    double alpha = 1,
  }) {
    if (alpha <= 0.001) return null;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF05080E),
    );
    // Ken Burns 缓推：40 秒一个周期，缩放在 1.00 ↔ 1.03 之间呼吸。
    final double zoom = kenBurnsZoomAt(controller.time);
    final double k =
        math.max(size.width / scene.width, size.height / scene.height) *
        kSceneOverscan *
        zoom;
    final double w = scene.width * k;
    final double h = scene.height * k;
    final Offset shift = Offset(
      -tx * kSceneParallaxDp,
      -ty * kSceneParallaxYDp,
    );
    final Offset topLeft = Offset(
      (size.width - w) / 2 + shift.dx,
      (size.height - h) * (alignment.y + 1) / 2 + shift.dy,
    );
    final Rect dest = topLeft & Size(w, h);
    canvas.drawImageRect(
      scene,
      Rect.fromLTWH(0, 0, scene.width.toDouble(), scene.height.toDouble()),
      dest,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Colors.white.withValues(alpha: alpha),
    );
    return dest;
  }

  /// 天空带水平往复平移：让白天的云看起来真的在飘。
  ///
  /// 只在 [kSkyDriftHorizon] 标定过的素材上生效（晴昼、多云、多云夜）。
  /// 画法：把素材**地平线以上**的那一条按 [kSkyDriftZoom] 横向放大后平移到
  /// 同一个落点矩形上，再用垂直渐变把它淡出到原图——渐变终点正好是地平线，
  /// 所以地平线以下逐像素不动（实测 diff = 0.00）。
  ///
  /// 平移用正弦往复、永不回绕，因此不需要左右无缝；这是刻意的选择，
  /// 原因写在 `scene_sky_drift.dart` 头部。
  ///
  /// reduceMotion 时**整层不画**（调用方已经拦掉），不是「画但停住」：
  /// Ticker 停掉后 `controller.time` 冻在某个相位，画出来就是一张永久偏移
  /// 且放大过的天空——静止但错位，比不动更糟。
  void _paintSkyDrift(
    Canvas canvas,
    ui.Image scene,
    String path, {
    required Rect dest,
  }) {
    final double? horizon = skyDriftHorizonFor(path);
    if (horizon == null) return;

    final double bandH = dest.height * horizon;
    if (bandH <= 1) return;
    final Rect bandDest = Rect.fromLTWH(dest.left, dest.top, dest.width, bandH);

    // 源：整幅宽 × 地平线以上的一条。横向除以 ZOOM 让它画出来是放大的。
    final double srcW = scene.width / kSkyDriftZoom;
    final double slack = (scene.width - srcW) / 2;
    final double pan = skyDriftOffsetAt(controller.time);
    final Rect src = Rect.fromLTWH(
      slack + pan * slack,
      0,
      srcW,
      scene.height * horizon,
    );

    canvas.saveLayer(bandDest, Paint());
    canvas.drawImageRect(
      scene,
      src,
      bandDest,
      Paint()..filterQuality = FilterQuality.medium,
    );
    // 垂直遮罩：0.62 处仍为不透明，到带底完全透明 → 与原图无缝衔接。
    canvas.drawRect(
      bandDest,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.linear(
          Offset(0, bandDest.top + bandH * kSkyDriftFadeStart),
          Offset(0, bandDest.bottom),
          <Color>[Colors.white, Colors.transparent],
        ),
    );
    canvas.restore();
  }

  void _paintOverlayLayer(
    Canvas canvas,
    Size size,
    SceneInput input, {
    required double alphaScale,
  }) {
    if (alphaScale <= 0.01) return;
    final String? overlayPath = input.overlayPath;
    if (overlayPath == null) return;
    final ui.Image? overlay = ArtBook.instance.peek(overlayPath);
    if (overlay == null) return;

    final double t = controller.time;
    final double wind = input.windKmh;
    final double windRad = input.windDirDeg * math.pi / 180;

    if (input.chapter == SceneChapter.thunder) {
      // 雷：叠加层按闪电节奏脉冲 + 一次整屏提亮。
      final double pulse =
          _lightningPulse(t) * (0.55 + 0.45 * input.rainIntensity) * alphaScale;
      if (pulse > 0.02) {
        final double a = pulse.clamp(0.0, 1.0);
        _drawOverlay(
          canvas,
          size,
          overlay,
          a,
          t,
          speed: 0,
          drift: 0,
        );
        canvas.drawRect(
          Offset.zero & size,
          Paint()
            ..blendMode = BlendMode.screen
            ..color = Colors.white.withValues(alpha: a * 0.10),
        );
      }
      return;
    }

    final double alpha = _overlayAlpha(input) * alphaScale;
    if (alpha <= 0.004) return;
    _drawOverlay(
      canvas,
      size,
      overlay,
      alpha,
      t,
      speed: switch (input.chapter) {
        SceneChapter.rain => kRainScrollBase + wind * kRainScrollPerKmh,
        SceneChapter.snow => kSnowScrollBase + wind * kSnowScrollPerKmh,
        _ => 0.0,
      },
      drift:
          math.sin(windRad) * (kOverlayDriftBase + wind * kOverlayDriftPerKmh),
      zoom: input.chapter == SceneChapter.snow ? kSnowOverlayZoom : 1.0,
    );
  }

  /// 叠加层强度：降水强度 / 湿度决定「下得多大」「糊得多厚」。
  double _overlayAlpha(SceneInput input) {
    switch (input.chapter) {
      case SceneChapter.rain:
        return (kRainAlphaBase + kRainAlphaSpan * input.rainIntensity).clamp(
          kRainAlphaMin,
          1.0,
        );
      case SceneChapter.snow:
        // 平铺后雪花更密，浓度要压低，否则会被 screen 混合洗白。
        return (kSnowAlphaBase + kSnowAlphaSpan * (input.rhPct / 100.0)).clamp(
          kSnowAlphaMin,
          kSnowAlphaMax,
        );
      case SceneChapter.fog:
        return (kFogAlphaBase + kFogAlphaSpan * (input.rhPct / 100.0)).clamp(
          kFogAlphaMin,
          kFogAlphaMax,
        );
      case SceneChapter.clear:
      case SceneChapter.cloudy:
      case SceneChapter.thunder:
        return 0.0;
    }
  }

  /// 屏幕混合叠加层：纵向滚动 + 风向横向漂移 + 镜像平铺。
  void _drawOverlay(
    Canvas canvas,
    Size size,
    ui.Image img,
    double alpha,
    double t, {
    required double speed,
    required double drift,
    double zoom = 1.0,
  }) {
    final double cover =
        math.max(size.width / img.width, size.height / img.height) *
        kOverlayOverscan;
    final double k = cover * zoom;
    final double w = img.width * k;
    final double h = img.height * k;
    final double scroll = speed <= 0 ? 0 : (t * speed * size.height) % h;
    final double left = math.sin(t * 0.13) * drift;

    final Rect src = Rect.fromLTWH(
      0,
      0,
      img.width.toDouble(),
      img.height.toDouble(),
    );
    final Paint paint = Paint()
      ..blendMode = BlendMode.screen
      ..filterQuality = FilterQuality.low
      ..color = Colors.white.withValues(alpha: alpha);

    final double startX = (left - w) % w - w;
    final double startY = (scroll - h) % h - h;

    int iy = 0;
    for (double y = startY; y < size.height + h; y += h, iy++) {
      int ix = 0;
      for (double x = startX; x < size.width + w; x += w, ix++) {
        canvas.save();
        if (ix.isOdd) {
          canvas.translate(x + w, y);
          canvas.scale(-1, 1);
        } else if (iy.isOdd) {
          canvas.translate(x, y + h);
          canvas.scale(1, -1);
        } else {
          canvas.translate(x, y);
        }
        canvas.drawImageRect(img, src, Rect.fromLTWH(0, 0, w, h), paint);
        canvas.restore();
      }
    }
  }

  /// 闪电节奏：每 ~4.6s 一次主闪 + 两道余闪，周期之间错开。
  double _lightningPulse(double t) {
    const double cycle = kSceneLightningCycleS;
    final int n = (t / cycle).floor();
    final double phase = t - n * cycle;
    final double jitter = hashUnit(n * 7 + 1);
    return (_spike(phase, 0.10 + jitter * 0.25, 0.055) +
            0.62 * _spike(phase, 0.42 + jitter * 0.30, 0.050) +
            0.42 * _spike(phase, 0.78 + jitter * 0.40, 0.045))
        .clamp(0.0, 1.0);
  }

  double _spike(double phase, double center, double width) {
    final double z = (phase - center) / width;
    return math.exp(-z * z);
  }

  /// 暗角 + 底部压暗：保证叠加在照片上的文字始终可读。
  void _finish(Canvas canvas, Size size, double night) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.5, size.height * 0.42),
          size.width * 0.95,
          <Color>[
            Colors.transparent,
            Colors.black.withValues(alpha: 0.16 + 0.16 * night),
          ],
          const <double>[0.55, 1.0],
        ),
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, size.height * 0.30),
          Offset(0, size.height),
          <Color>[
            Colors.transparent,
            Colors.black.withValues(alpha: 0.18),
            Colors.black.withValues(alpha: 0.42),
          ],
          const <double>[0.0, 0.55, 1.0],
        ),
    );
  }

  @override
  bool shouldRepaint(covariant ScenePainter oldDelegate) => true;
}
