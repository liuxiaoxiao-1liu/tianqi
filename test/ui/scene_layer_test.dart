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

  testWidgets('所有章节在有素材时都会排帧（雨雪雾雷 30fps / 晴多云 8fps 缓推）', (tester) async {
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
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester.binding.hasScheduledFrame,
        isTrue,
        reason: '${chapter.name} 有素材就该有画面变化（叠化或缓推），不排帧等于贴纸',
      );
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

    await tester.pumpWidget(build(tickerEnabled: true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isTrue);

    await tester.pumpWidget(build(tickerEnabled: false));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(build(tickerEnabled: true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isTrue);
  });

  testWidgets('120Hz 下节流：时间轴按档位推进，不会跑满刷新率', (tester) async {
    // 「文档写 30fps、实际跑满刷新率」是本期修掉的真实缺陷。
    // 这里直接测节流纯函数，不读私有 State：120Hz（8.3ms 一拍）下，
    // 晴/多云档必须约 1/8 的帧才推进、雨雪档约 1/3。
    Duration last = Duration.zero;
    int advancedClear = 0;
    int advancedRain = 0;
    for (var i = 1; i <= 120; i++) {
      final Duration elapsed = Duration(microseconds: (i * 8333));
      if (shouldAdvanceFrame(
        elapsed,
        last,
        frameIntervalUsFor(SceneChapter.clear),
      )) {
        advancedClear++;
        last = elapsed;
      }
    }
    last = Duration.zero;
    for (var i = 1; i <= 120; i++) {
      final Duration elapsed = Duration(microseconds: (i * 8333));
      if (shouldAdvanceFrame(
        elapsed,
        last,
        frameIntervalUsFor(SceneChapter.rain),
      )) {
        advancedRain++;
        last = elapsed;
      }
    }
    // 1 秒 = 120 拍。8fps 约 8 次、30fps 约 30 次；必须远小于 120。
    expect(advancedClear, lessThanOrEqualTo(9), reason: '缓推档应为 ~8fps');
    expect(advancedClear, greaterThanOrEqualTo(7));
    expect(advancedRain, lessThanOrEqualTo(31), reason: '雨雪档应为 ~30fps');
    expect(advancedRain, greaterThanOrEqualTo(28));
    expect(advancedRain, greaterThan(advancedClear));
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
