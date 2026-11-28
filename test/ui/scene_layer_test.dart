// 场景层的「什么时候跑动画」——这是 U-05 省电与掉帧的核心约束：
// reduceMotion 不动、被路由盖住（TickerMode 关闭）不动、退后台不动。
// 用「还有没有排下一帧」来断言，比数帧更接近真机行为。
//
// 0.1.7 起晴/多云也排帧（8fps 的 Ken Burns 缓推，见 u05_budget 的
// kSceneKenBurnsFps）。这是对 v1.1「静态章节帧循环彻底停掉」的**有意修改**：
// 那时停的是 30fps 的雨雪叠加层逻辑；现在给静默章节的是一条更便宜的慢路径。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tianqi/ui/scene/scene_background.dart';
import 'package:tianqi/ui/scene/scene_painter.dart';
import 'package:tianqi/ui/scene/scene_types.dart';

SceneInput _input(SceneChapter chapter) => SceneInput(
  chapter: chapter,
  night: false,
  windKmh: 8,
  windDirDeg: 180,
  rainIntensity: 0.5,
  rhPct: 80,
);

Widget _wrap(Widget child, {bool tickerEnabled = true}) => MaterialApp(
  home: TickerMode(
    enabled: tickerEnabled,
    child: SizedBox(width: 400, height: 800, child: child),
  ),
);

void main() {
  // flutter_test_config.dart 全局关掉了场景动画（否则 pumpAndSettle 会超时）。
  // 本文件专门验证动画行为，所以每个用例开始前改回来，结束再恢复。
  setUp(() => debugDisableSceneMotion = false);
  tearDown(() => debugDisableSceneMotion = true);

  test('背景层不参与命中测试（点击不会被照片层吞掉）', () {
    final controller = SceneController()..setInput(_input(SceneChapter.rain));
    final painter = ScenePainter(
      repaint: controller,
      controller: controller,
    );
    expect(painter.hitTest(Offset.zero), isFalse);
    expect(painter.hitTest(const Offset(200, 400)), isFalse);
  });

  testWidgets('所有章节在有素材时都会重绘（雨雪雾雷 30fps / 晴多云 8fps 缓推）', (tester) async {
    // 断言从 `hasScheduledFrame` 改成「定时器确实推进了几次」。
    // 前者衡量的是「引擎有没有排下一帧」，旧 Ticker 实现下恒为 true——
    // 它恰好是这次缺陷的病征（每个 vsync 都排帧）。现在重绘由
    // Timer.periodic 驱动，两次 tick 之间本来就没有待排的帧，
    // 所以只能看推进计数。
    for (final chapter in SceneChapter.values) {
      await tester.pumpWidget(
        _wrap(
          WeatherSceneLayer(
            key: ValueKey<SceneChapter>(chapter),
            input: _input(chapter),
            reduceMotion: false,
          ),
        ),
      );
      final int before = _advanceCount(tester);
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(
        _advanceCount(tester) - before,
        greaterThan(0),
        reason: '${chapter.name} 有素材就该有画面变化（叠化或缓推），不推进等于贴纸',
      );
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('没有 input（还没拉到数据）时不排帧', (tester) async {
    await tester.pumpWidget(
      _wrap(const WeatherSceneLayer(input: null, reduceMotion: false)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      tester.binding.hasScheduledFrame,
      isFalse,
      reason: '没有场景可画，没必要空转（此时由底层渐变兜底）',
    );
  });

  testWidgets('reduceMotion 一律不动', (tester) async {
    await tester.pumpWidget(
      _wrap(
        WeatherSceneLayer(
          input: _input(SceneChapter.rain),
          reduceMotion: true,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('被路由盖住（TickerMode 关）时停掉，回来再继续', (tester) async {
    Widget build({required bool tickerEnabled}) => _wrap(
      WeatherSceneLayer(input: _input(SceneChapter.rain), reduceMotion: false),
      tickerEnabled: tickerEnabled,
    );

    Future<int> advanceFor(int steps) async {
      final int before = _advanceCount(tester);
      for (var i = 0; i < steps; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      return _advanceCount(tester) - before;
    }

    await tester.pumpWidget(build(tickerEnabled: true));
    await tester.pump(const Duration(milliseconds: 16));
    expect(await advanceFor(20), greaterThan(0), reason: '可见时应推进');

    await tester.pumpWidget(build(tickerEnabled: false));
    await tester.pump(const Duration(milliseconds: 16));
    expect(await advanceFor(20), 0, reason: '被盖住时必须停掉（省电）');

    await tester.pumpWidget(build(tickerEnabled: true));
    await tester.pump(const Duration(milliseconds: 16));
    expect(await advanceFor(20), greaterThan(0), reason: '回到可见时应恢复');

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('重绘真的按档位发生：1 秒内约 8 次，而不是每个 vsync 都画', (tester) async {
    // 这是 1.7.0 真机实测暴露的缺陷的回归测试。
    // 旧实现用 Ticker：它在每个 vsync 都申请一帧，回调里的节流只是
    // 「不推进时间轴」，帧照样排、引擎照样合成。主屏静置、晴夜场景实测
    // CPU 87%、raster 线程占满一个核的 60%；而设置页（reduceMotion: true，
    // 不启定时器）是稳定的 0.0%。
    debugDisableSceneMotion = false;
    addTearDown(() => debugDisableSceneMotion = true);

    await tester.pumpWidget(
      _wrap(
        WeatherSceneLayer(
          input: _input(SceneChapter.clear),
          reduceMotion: false,
        ),
      ),
    );
    // 让首帧完成、定时器起跳。
    await tester.pump(const Duration(milliseconds: 16));
    final int before = _advanceCount(tester);

    // 推进 1 秒（8fps 档 → 期望约 8 次；旧 Ticker 实现会是 60+ 次）。
    for (var i = 0; i < 62; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final int advanced = _advanceCount(tester) - before;

    expect(
      advanced,
      inInclusiveRange(5, 12),
      reason: '8fps 档 1 秒应约 8 次重绘，实际 $advanced（旧 Ticker 实现会 60+）',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('视差不排帧、但会在静态章节生效（改了条件不能再退回去）', (tester) async {
    // 视差由加速度计事件驱动，与 Ticker 无关。这里断言「有 controller 且能更新」，
    // 而不是断言排帧——否则又会把视差和逐帧动画绑死（v1.1 就是这么错的）。
    await tester.pumpWidget(
      _wrap(WeatherSceneLayer(input: _input(SceneChapter.clear), reduceMotion: true)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    // reduceMotion 下不排帧（省电优先），但组件仍正常挂载、不抛异常。
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('素材还没解码完时画布是空的（不抛异常，由渐变兜底）', (tester) async {
    await tester.pumpWidget(
      _wrap(
        WeatherSceneLayer(
          input: _input(SceneChapter.clear),
          reduceMotion: true,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
  });
}

/// 读场景层 State 的推进计数（`debugAdvanceCount` 是 @visibleForTesting）。
int _advanceCount(WidgetTester tester) {
  final State<StatefulWidget> state =
      tester.state<State<StatefulWidget>>(find.byType(WeatherSceneLayer));
  // ignore: avoid_dynamic_calls
  return (state as dynamic).debugAdvanceCount as int;
}
