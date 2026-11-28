// 场景背景层：写实整图 + 叠加层，视差由重力感应驱动。
//
// 动画只在需要时跑：雨/雪/雾/雷逐帧，晴/多云只做极慢的景深缓推（Ken Burns）。
// 退后台、被二级页盖住（TickerMode 关闭）或系统 reduceMotion 时都会停掉 ——
// 停的是 Ticker 本身，不是靠 continue 里的判断，所以不会留下空转的帧循环。
//
// 视差与 Ticker 是**两条独立的路**：视差靠加速度计事件直接驱动
// `SceneController.notifyListeners()`，一帧都不用排；Ticker 只推进 `time`
// （供叠加层滚动、闪电节奏、缓推用）。所以晴/多云虽然不排帧，晃动手机
// 画面依然会跟着位移。
import 'dart:async';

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

  /// 帧驱动：用 `Timer.periodic` 按目标帧率推进，**不用 Ticker**。
  ///
  /// 为什么必须换掉 Ticker（1.7.0 真机实测发现）：Ticker 在每个 vsync 都会
  /// 申请一帧，120Hz 屏就是 120 次/秒。之前的节流只是在回调里「不推进时间轴」，
  /// 帧照样排、引擎照样合成——主屏静置时实测 CPU 87%、raster 线程占满一个核的
  /// 60%。而设置页把 reduceMotion 置 true（不启 Ticker），同样是场景层却稳定
  /// 0.0%。换成 Timer 后重绘率真的降到 8fps，vsync 量化漂移那个坑也一并消失
  /// （定时器不对齐 vsync，没有 8333us × 4 ≠ 33333us 的问题）。
  Timer? _timer;

  /// 当前定时器用的间隔（微秒）：章节变了要重启定时器。
  int _timerIntervalUs = 0;

  /// 用于算真实 dt：定时器会被系统延后，不能用固定步长。
  final Stopwatch _clock = Stopwatch();

  /// 测试用：累计「真正推进并重绘」的次数。
  ///
  /// 有这个计数器才能断言「重绘率真的降到 8fps」——只看 controller 的
  /// 时间值不够，因为旧 Ticker 实现也会让时间值正确，浪费发生在
  /// 「帧被排出来」这一步，而那是引擎侧的事。
  @visibleForTesting
  int debugAdvanceCount = 0;
  Duration _lastAdvance = Duration.zero;

  StreamSubscription<AccelerometerEvent>? _accel;

  /// TickerMode（路由被盖住时由 Navigator 关掉）。
  bool _tickerModeOn = true;

  /// 应用在前台。
  bool _foreground = true;

  /// 是否需要逐帧推进时间轴。
  ///
  /// 雨/雪/雾/雷要（叠加层在滚），晴/多云也要——它们的整图在做极慢的
  /// Ken Burns 缓推。真正不跑的情况只有：reduceMotion、被路由盖住、退后台。
  bool get _animatedChapter => isAnimatedChapter(widget.input?.chapter);

  /// 是否要跑 Ticker。
  ///
  /// 与 [_animatedChapter] 的区别：静默章节（晴/多云）只在**能看见**的时候
  /// 才需要一个慢速缓推；一旦 reduceMotion 就彻底静止（那条路径下
  /// `SceneController.finishTransition()` 会把画面落到最终帧）。
  bool get _wantsTicker =>
      !widget.reduceMotion &&
      !debugDisableSceneMotion &&
      _tickerModeOn &&
      _foreground &&
      (_animatedChapter || _controller.isTransitioning || _kenBurnsEnabled);

  /// 静默章节的缓推是否开启。
  ///
  /// 只有「有动作内容可看」时才值得排帧：晴/多云靠整图缩放制造呼吸感。
  /// 开了 reduceMotion 或无素材时不动（见 [_wantsTicker]）。
  bool get _kenBurnsEnabled => widget.input != null;

  @override
  void initState() {
    super.initState();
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

  /// 定时器到点：推进时间轴并让绘制层重绘一次。
  void _onTimer() {
    final Duration now = _clock.elapsed;
    final int sinceUs = (now - _lastAdvance).inMicroseconds;
    if (sinceUs <= 0) return;
    _lastAdvance = now;
    // 用真实经过时间推进而不是固定步长：系统会把定时器延后，
    // 固定步长会让时间轴与实际耗时脱节（动画越跑越慢）。
    // 上限 0.2s：偶尔被系统挂起很久时，别让时间轴一下跳太远。
    _controller.advance((sinceUs / 1e6).clamp(0.0, 0.2));
    debugAdvanceCount++;
  }

  void _startTimer() {
    final int intervalUs = frameIntervalUsFor(widget.input?.chapter);
    if (_timer != null && _timerIntervalUs == intervalUs) return;
    _stopTimer();
    _timerIntervalUs = intervalUs;
    _lastAdvance = Duration.zero;
    _clock
      ..reset()
      ..start();
    _timer = Timer.periodic(
      Duration(microseconds: intervalUs),
      (_) => _onTimer(),
    );
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
    _timerIntervalUs = 0;
    _clock.stop();
    _lastAdvance = Duration.zero;
  }

  void _sync() {
    if (!mounted) return;
    if (_wantsTicker) {
      _startTimer();
    } else {
      _stopTimer();
    }

    // 视差与逐帧动画无关：它由加速度计事件驱动，不排帧。
    // 所以晴/多云也要订阅 —— 否则「手机晃了、画面不动」，看起来像卡死。
    final bool wantAccel = !widget.reduceMotion && _tickerModeOn && _foreground;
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
    _stopTimer();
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
            reduceMotion: widget.reduceMotion,
          ),
        ),
      ),
    );
  }
}
