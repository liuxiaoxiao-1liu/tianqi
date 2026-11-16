// 场景层的「什么时候跑动画」——这是 U-05 省电与掉帧的核心约束：
// 静态章节不动、reduceMotion 不动、被路由盖住（TickerMode 关闭）不动。
// 用「还有没有排下一帧」来断言，比数帧更接近真机行为。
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
  test('背景层不参与命中测试（点击不会被照片层吞掉）', () {
    final controller = SceneController()..setInput(_input(SceneChapter.rain));
    final painter = ScenePainter(
      repaint: controller,
      controller: controller,
    );
    expect(painter.hitTest(Offset.zero), isFalse);
    expect(painter.hitTest(const Offset(200, 400)), isFalse);
  });

  testWidgets('雨/雪/雾/雷逐帧；晴/多云静态（不排下一帧）', (tester) async {
    for (final chapter in SceneChapter.values) {
      final animated = <SceneChapter>{
        SceneChapter.rain,
        SceneChapter.snow,
        SceneChapter.fog,
        SceneChapter.thunder,
      }.contains(chapter);

      await tester.pumpWidget(
        _wrap(
          WeatherSceneLayer(
            key: ValueKey<SceneChapter>(chapter),
            input: _input(chapter),
            reduceMotion: false,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.binding.hasScheduledFrame,
        animated,
        reason: '${chapter.name} 是否该逐帧动画判断错了',
      );
    }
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
