// 写实场景索引与前景决策（U-03）：纯函数，不需要解码任何图片。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tianqi/domain/models/weather_kind.dart';
import 'package:tianqi/ui/scene/scene_palette.g.dart';
import 'package:tianqi/ui/scene/scene_types.dart';
import 'package:tianqi/ui/theme/tokens.dart';
import 'package:tianqi/ui/theme/u03_contrast.dart';
import 'package:tianqi/ui/u05_budget.dart';

SceneInput _input(
  SceneChapter chapter, {
  bool night = false,
  double wind = 8,
  int windDir = 180,
  double rain = 0,
  int rh = 70,
}) => SceneInput(
  chapter: chapter,
  night: night,
  windKmh: wind,
  windDirDeg: windDir,
  rainIntensity: rain,
  rhPct: rh,
);

void main() {
  group('W-01 天气枚举 → 场景章节', () {
    const Map<WeatherKind, SceneChapter> expected = <WeatherKind, SceneChapter>{
      WeatherKind.clear: SceneChapter.clear,
      WeatherKind.mostlyClear: SceneChapter.clear,
      WeatherKind.partly: SceneChapter.cloudy,
      WeatherKind.overcast: SceneChapter.cloudy,
      WeatherKind.unknown: SceneChapter.cloudy,
      WeatherKind.fog: SceneChapter.fog,
      WeatherKind.drizzle: SceneChapter.rain,
      WeatherKind.freezingDrizzle: SceneChapter.rain,
      WeatherKind.rain: SceneChapter.rain,
      WeatherKind.freezingRain: SceneChapter.rain,
      WeatherKind.showers: SceneChapter.rain,
      WeatherKind.snow: SceneChapter.snow,
      WeatherKind.snowShowers: SceneChapter.snow,
      WeatherKind.thunder: SceneChapter.thunder,
    };

    test('每个天气枚举都有明确章节，没有漏项', () {
      for (final kind in WeatherKind.values) {
        expect(
          sceneChapterOf(kind),
          expected[kind],
          reason: '${kind.name} 没有映射到场景章节',
        );
      }
      expect(expected.length, WeatherKind.values.length);
    });
  });

  group('素材索引', () {
    test('每个章节昼夜都有素材，且路径都在声明的集合里', () {
      for (final chapter in SceneChapter.values) {
        for (final bool night in <bool>[true, false]) {
          final path = scenePathFor(chapter, night);
          expect(declaredSceneAssets, contains(path));
          expect(path, startsWith('assets/scenes/'));
          expect(path, endsWith('.webp'));
        }
      }
    });

    test('有夜景素材的章节夜里用夜景图，其余复用白天图', () {
      expect(scenePathFor(SceneChapter.clear, true), contains('night'));
      expect(scenePathFor(SceneChapter.clear, false), contains('01_clear_day'));
      // 多云没有夜景素材：夜里仍是白天图，靠压暗。
      expect(
        scenePathFor(SceneChapter.cloudy, true),
        scenePathFor(SceneChapter.cloudy, false),
      );
    });

    test('雷暴有独立夜景素材，白天用雨景 + 闪电叠加层', () {
      expect(sceneIsNightArt(scenePathFor(SceneChapter.thunder, true)), isTrue);
      expect(
        scenePathFor(SceneChapter.thunder, false),
        scenePathFor(SceneChapter.rain, false),
        reason: '没有白天雷暴图，白天用雨景',
      );
      expect(overlayPathFor(SceneChapter.thunder), contains('lightning'));
      expect(sceneNeedsNightDim(SceneChapter.thunder), isFalse);
    });

    test('只有多云需要夜间压暗（不会把夜景图再压一遍）', () {
      final List<SceneChapter> needsDim = SceneChapter.values
          .where(sceneNeedsNightDim)
          .toList();
      expect(needsDim, <SceneChapter>[SceneChapter.cloudy]);
    });

    test('叠加层只覆盖雨/雪/雾/雷，晴和多云没有', () {
      expect(overlayPathFor(SceneChapter.clear), isNull);
      expect(overlayPathFor(SceneChapter.cloudy), isNull);
      for (final chapter in <SceneChapter>[
        SceneChapter.rain,
        SceneChapter.snow,
        SceneChapter.fog,
        SceneChapter.thunder,
      ]) {
        expect(declaredOverlayAssets, contains(overlayPathFor(chapter)));
      }
    });
  });

  group('U-03 前景明暗：按素材顶部文字区的平均色决策', () {
    test('每张素材白天/夜间都达到正文 4.5:1', () {
      for (final chapter in SceneChapter.values) {
        for (final bool night in <bool>[false, true]) {
          final ink = decideSceneInk(
            input: _input(chapter, night: night),
            fallbackGradient: kNeutralGradient,
          );
          expect(
            ink.contrast,
            greaterThanOrEqualTo(kContrastBody),
            reason: '${scenePathFor(chapter, night)} 前景对比度不足',
          );
        }
      }
    });

    test('浅色素材（多云/雨/雪/雾）选深墨，深色素材（晴/夜景）选白字', () {
      expect(
        decideSceneInk(
          input: _input(SceneChapter.cloudy),
          fallbackGradient: kNeutralGradient,
        ).darkInk,
        isTrue,
        reason: '多云白天顶部是浅云层，白字只有 2.07:1',
      );
      expect(
        decideSceneInk(
          input: _input(SceneChapter.rain),
          fallbackGradient: kNeutralGradient,
        ).darkInk,
        isTrue,
      );
      expect(
        decideSceneInk(
          input: _input(SceneChapter.clear),
          fallbackGradient: kNeutralGradient,
        ).darkInk,
        isFalse,
      );
      expect(
        decideSceneInk(
          input: _input(SceneChapter.clear, night: true),
          fallbackGradient: kNeutralGradient,
        ).darkInk,
        isFalse,
      );
    });

    test('多云夜里被压暗后改回白字（不会继续用深墨）', () {
      final day = decideSceneInk(
        input: _input(SceneChapter.cloudy),
        fallbackGradient: kNeutralGradient,
      );
      final night = decideSceneInk(
        input: _input(SceneChapter.cloudy, night: true),
        fallbackGradient: kNeutralGradient,
      );
      expect(day.darkInk, isTrue);
      expect(night.darkInk, isFalse);
      expect(night.contrast, greaterThanOrEqualTo(kContrastBody));
    });

    test('顶部压暗强度落在 0.14–0.45，且白字比深墨压得更狠', () {
      final white = decideSceneInk(
        input: _input(SceneChapter.clear),
        fallbackGradient: kNeutralGradient,
      );
      final ink = decideSceneInk(
        input: _input(SceneChapter.snow),
        fallbackGradient: kNeutralGradient,
      );
      expect(ink.bandScrimOpacity, kSceneBandScrimForInk);
      expect(white.bandScrimOpacity, greaterThan(ink.bandScrimOpacity));
      expect(white.bandScrimOpacity, lessThanOrEqualTo(0.45));
    });

    test('素材没有配色条目时退回渐变估算（不会崩、也不会选到不可读的白）', () {
      final ink = decideSceneInk(
        input: null,
        fallbackGradient: <Color>[const Color(0xFFFFFFFF), const Color(0xFFEEEEEE)],
      );
      expect(ink.darkInk, isTrue, reason: '浅色渐变上应该用深墨');
      expect(ink.contrast, greaterThanOrEqualTo(kContrastBody));
    });
  });

  group('SceneController：叠化与时间轴', () {
    test('同章节同昼夜（只是风/湿度变了）不触发叠化', () {
      final controller = SceneController()
        ..setInput(_input(SceneChapter.rain, wind: 5))
        ..setInput(_input(SceneChapter.rain, wind: 12));
      expect(controller.isTransitioning, isFalse);
      expect(controller.input?.windKmh, 12);
    });

    test('换章节走 350ms 叠化，进度到 1 后清掉旧画面', () {
      final controller = SceneController()
        ..setInput(_input(SceneChapter.clear))
        ..setInput(_input(SceneChapter.rain));
      expect(controller.isTransitioning, isTrue);
      expect(controller.from?.chapter, SceneChapter.clear);

      controller.advance(kSceneFadeMs / 2000); // 半程
      expect(controller.fade, closeTo(0.5, 0.01));
      expect(controller.isTransitioning, isTrue);

      controller.advance(kSceneFadeMs / 1000);
      expect(controller.fade, 1);
      expect(controller.from, isNull);
      expect(controller.isTransitioning, isFalse);
    });

    test('昼夜切换也算一次叠化（多云日→夜不再瞬变）', () {
      final controller = SceneController()
        ..setInput(_input(SceneChapter.cloudy))
        ..setInput(_input(SceneChapter.cloudy, night: true));
      expect(controller.isTransitioning, isTrue);
    });

    test('finishTransition 直接落到终态（reduceMotion 用）', () {
      final controller = SceneController()
        ..setInput(_input(SceneChapter.clear))
        ..setInput(_input(SceneChapter.snow))
        ..finishTransition();
      expect(controller.isTransitioning, isFalse);
      expect(controller.fade, 1);
      expect(controller.input?.chapter, SceneChapter.snow);
    });

    test('时间轴由 tick 推进：闪电/滚动的时间源可复现，不读系统时钟', () {
      final controller = SceneController()..setInput(_input(SceneChapter.rain));
      expect(controller.time, 0);
      controller.advance(0.5);
      controller.advance(0.25);
      expect(controller.time, closeTo(0.75, 1e-9));
    });

    test('重力感应静止抖动不触发重绘', () {
      final controller = SceneController();
      var notified = 0;
      controller.addListener(() => notified++);
      for (var i = 0; i < 200; i++) {
        controller.updateTilt(0, 9.8); // 收敛到静止
      }
      final before = notified;
      controller.updateTilt(0, 9.80001); // 静止抖动
      expect(notified, before, reason: '小于 kSceneTiltEpsilon 不应 notify');
      controller.updateTilt(4.9, 8.5); // 真的动了
      expect(notified, greaterThan(before));
    });
  });

  group('SceneInput.from', () {
    test('没有实况时返回 null（场景层保持渐变兜底）', () {
      expect(SceneInput.from(view: null, current: null), isNull);
    });

    test('降水为 0 时雨强为 0，有降水时按 8mm 归一', () {
      final input = _input(SceneChapter.rain, rain: 0);
      expect(input.rainIntensity, 0);
      final heavy = _input(SceneChapter.rain, rain: 1);
      expect(heavy.rainIntensity, 1);
    });
  });

  group('配色表（scene_palette.g.dart）', () {
    test('每次声明的场景素材都有配色条目', () {
      for (final path in declaredSceneAssets) {
        expect(kArtPalette, contains(path), reason: '$path 缺配色，跑一下 palette');
      }
    });

    test('配色表记录的宽度不超过解码宽度（素材不会被放大解码）', () {
      for (final entry in kArtPalette.entries) {
        expect(
          entry.value.width,
          greaterThanOrEqualTo(kSceneDecodeWidthPx),
          reason: '${entry.key} 源图比解码宽度还小，会被拉糊',
        );
      }
    });
  });
}
