// 场景背景层：写实整图 + 叠加层，视差由重力感应驱动。
//
// 动画只在需要时跑：雨/雪/雾/雷逐帧，晴/多云是静态图；退后台、被二级页盖住
// （TickerMode 关闭）或系统 reduceMotion 时都会停掉 —— 停的是 Ticker 本身，
// 不是靠 continue 里的判断，所以不会留下空转的帧循环。
import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../material.dart';
import 'art_book.dart';
import 'scene_painter.dart';
import 'scene_types.dart';

class WeatherSceneLayer extends StatefulWidget {
  const WeatherSceneLayer({
    required this.input,
    required this.reduceMotion,
    super.key,
    this.topAnchored = false,
  });

  final SceneInput? input;
  final bool reduceMotion;

  /// 只当顶部场景带用时置 true：按素材上沿裁切，与主屏的构图连续。
  final bool topAnchored;

  @override
  State<WeatherSceneLayer> createState() => _WeatherSceneLayerState();
}

class _WeatherSceneLayerState extends State<WeatherSceneLayer>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final SceneController _controller = SceneController();
  late final Ticker _ticker;

  StreamSubscription<AccelerometerEvent>? _accel;
  Duration _lastTick = Duration.zero;

  /// TickerMode（路由被盖住时由 Navigator 关掉）。
  bool _tickerModeOn = true;

  /// 应用在前台。
  bool _foreground = true;

  bool get _animatedChapter => switch (widget.input?.chapter) {
    SceneChapter.rain ||
    SceneChapter.snow ||
    SceneChapter.fog ||
    SceneChapter.thunder => true,
    _ => false,
  };

  bool get _wantsTicker =>
      !widget.reduceMotion &&
      _tickerModeOn &&
      _foreground &&
      (_animatedChapter || _controller.isTransitioning);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _controller.setInput(widget.input);
    ArtBook.instance.prewarm(widget.input);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerModeOn = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(covariant WeatherSceneLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.input != widget.input) {
      // 章节/昼夜变化时由 controller 内部叠化；同一场景只更新风/湿度。
      ArtBook.instance.prewarm(widget.input);
      _controller.setInput(widget.input);
    }
    // 关动画时直接落到最终画面，别留一张半透明的过渡帧。
    if (widget.reduceMotion) _controller.finishTransition();
    _sync();
  }

  void _onTick(Duration elapsed) {
    final double dt = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    final bool stillAnimating = _controller.advance(
      dt.clamp(0.0, 0.1),
    );
    // 过渡跑完、又是静态章节：把 ticker 停掉（下一帧不再唤醒）。
    if (!stillAnimating && _ticker.isActive && !_animatedChapter) {
      _ticker.stop();
      _lastTick = Duration.zero;
    }
  }

  void _sync() {
    if (!mounted) return;
    if (_wantsTicker) {
      if (!_ticker.isActive) {
        _lastTick = Duration.zero;
        _ticker.start();
      }
    } else if (_ticker.isActive) {
      _ticker.stop();
      _lastTick = Duration.zero;
    }

    final bool wantAccel =
        !widget.reduceMotion && _tickerModeOn && _foreground && _animatedChapter;
    if (wantAccel) {
      _subscribeAccel();
    } else {
      _unsubscribeAccel();
    }
  }

  void _subscribeAccel() {
    if (_accel != null) return;
    try {
      _accel = accelerometerEventStream().listen(
        (AccelerometerEvent e) => _controller.updateTilt(e.x, e.z),
        onError: (Object _) {},
      );
    } catch (_) {
      // 设备不支持加速度计：退回静止画面。
      _accel = null;
    }
  }

  void _unsubscribeAccel() {
    _accel?.cancel();
    _accel = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final bool foreground =
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    if (foreground == _foreground) return;
    _foreground = foreground;
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _unsubscribeAccel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox.expand(
        child: CustomPaint(
          isComplex: true,
          willChange: _animatedChapter && !widget.reduceMotion,
          painter: ScenePainter(
            alignment: widget.topAnchored
                ? Alignment.topCenter
                : Alignment.center,
            repaint: Listenable.merge(<Listenable>[
              _controller,
              // 静态章节没有 ticker：解码完成也要触发一次绘制。
              ArtBook.instance.loadedCount,
            ]),
            controller: _controller,
          ),
        ),
      ),
    );
  }
}
