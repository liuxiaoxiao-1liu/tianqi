// 场景氛围层（星空/流星/光晕）的行为约定。
//
// 这几条最容易在重构时悄悄坏掉：星点用了带状态的随机源（每帧乱跳）、
// 流星周期算错（永不出现或一直出现）、光晕画到屏幕外。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/ui/scene/scene_atmosphere.dart';
import 'package:tianqi/ui/scene/scene_palette.g.dart';
import 'package:tianqi/ui/scene/scene_types.dart';

void main() {
  group('星空：确定性', () {
    test('同样参数生成完全相同的星空（否则每帧星星会乱跳）', () {
      final a = buildStars();
      final b = buildStars();
      expect(a.length, b.length);
      for (int i = 0; i < a.length; i++) {
        expect(a[i].x, b[i].x);
        expect(a[i].y, b[i].y);
        expect(a[i].radius, b[i].radius);
        expect(a[i].phase, b[i].phase);
        expect(a[i].periodS, b[i].periodS);
      }
    });

    test('星点都在上半屏且不贴边（贴边会被镜像放大成半块光斑）', () {
      for (final s in buildStars()) {
        expect(s.x, inInclusiveRange(0.02, 0.98));
        expect(s.y, inInclusiveRange(0.02, 0.60), reason: '星星只该出现在上半屏');
        expect(s.radius, inInclusiveRange(kStarMinRadius, kStarMaxRadius));
      }
    });

    test('闪烁周期落在区间内，且不同星不同步', () {
      final stars = buildStars();
      for (final s in stars) {
        expect(s.periodS, inInclusiveRange(kStarTwinkleMinS, kStarTwinkleMaxS));
      }
      final distinct = stars.map((s) => s.periodS.toStringAsFixed(3)).toSet();
      expect(
        distinct.length,
        greaterThan(stars.length ~/ 2),
        reason: '太多星同周期会看到整片一起亮暗（像呼吸灯）',
      );
    });

    test('亮度随时间变化，但不会闪到全黑', () {
      final star = buildStars().first;
      final samples = <double>[
        for (var t = 0.0; t < 8; t += 0.1) star.alphaAt(t),
      ];
      expect(samples.toSet().length, greaterThan(10), reason: '应该是变化的');
      for (final v in samples) {
        expect(v, greaterThan(0), reason: '闪到 0 会像坏点');
        expect(v, lessThanOrEqualTo(1));
      }
    });
  });

  group('流星', () {
    test('大约每 20–44 秒出现一颗，且每颗只飞 0.85 秒', () {
      int seen = 0;
      for (double t = 0; t < 120; t += 0.05) {
        if (meteorAt(t) != null) seen++;
      }
      // 120 秒内应该出现 3–6 次，每次约 0.85s（按 0.05 步长 ≈17 帧）。
      expect(seen, greaterThan(30), reason: '2 分钟内至少该看到 2–3 颗');
      expect(seen, lessThan(140), reason: '不该一直在飞（那是屏保）');
    });

    test('时间推进时进度单调增长，且只在 0..1 内', () {
      // 找一颗流星，跟着它走一段。
      double t = 0;
      while (t < 120 && meteorAt(t) == null) {
        t += 0.05;
      }
      double prev = -1;
      for (var i = 0; i < 12; i++) {
        final m = meteorAt(t + i * 0.05);
        if (m == null) break;
        expect(m.progress, inInclusiveRange(0.0, 1.0));
        expect(m.progress, greaterThanOrEqualTo(prev));
        prev = m.progress;
      }
    });

    test('负时间不返回流星（防止动画时间轴回绕时闪一下）', () {
      expect(meteorAt(-1), isNull);
    });
  });

  group('该不该画', () {
    test('星空只在晴夜', () {
      expect(wantsStars(SceneChapter.clear, true), isTrue);
      expect(wantsStars(SceneChapter.clear, false), isFalse);
      for (final c in <SceneChapter>[
        SceneChapter.cloudy,
        SceneChapter.rain,
        SceneChapter.snow,
        SceneChapter.fog,
        SceneChapter.thunder,
      ]) {
        expect(wantsStars(c, true), isFalse, reason: '${c.name} 的夜空看不到星星');
      }
    });

    test('光晕只在晴天（雨夜高光多是街灯，画成月晕会假）', () {
      final night = kArtPalette['assets/scenes/02_clear_night.webp'];
      expect(wantsGlow(SceneChapter.clear, night), isTrue);
      for (final c in SceneChapter.values) {
        if (c == SceneChapter.clear) continue;
        expect(wantsGlow(c, night), isFalse, reason: '${c.name} 不该画光晕');
      }
    });

    test('晴天但图里没有天体时也不画（晴昼是日落暖光，没有太阳）', () {
      // 01_clear_day 没有标定 GLOW_POINTS，hasGlow 为 false。
      final day = kArtPalette['assets/scenes/01_clear_day.webp']!;
      expect(day.hasGlow, isFalse, reason: '这张图里确实没有太阳，不该造一个');
      expect(wantsGlow(SceneChapter.clear, day), isFalse);
    });

    test('配色表里的高光坐标都在图片范围内', () {
      for (final entry in kArtPalette.entries) {
        final p = entry.value;
        if (!p.hasGlow) continue;
        expect(p.glowX, inInclusiveRange(0.0, 1.0), reason: '${entry.key} 的 glowX 越界');
        expect(p.glowY, inInclusiveRange(0.0, 1.0), reason: '${entry.key} 的 glowY 越界');
        expect(p.glowStrength, inInclusiveRange(0.0, 1.0));
      }
    });

    test('晴夜的月亮标定在天空区（上半屏），不该落到地面', () {
      final night = kArtPalette['assets/scenes/02_clear_night.webp']!;
      expect(night.hasGlow, isTrue, reason: '晴夜该有月亮，否则星空会显得没层次');
      expect(night.glowY, lessThan(0.5), reason: '月亮在地面就错了');
      expect(night.glowX, inInclusiveRange(0.2, 0.8));
    });

    test('只有标定过的素材才有天体（其余一律不画，避免凭空造太阳）', () {
      final withGlow = kArtPalette.entries.where((e) => e.value.hasGlow).toList();
      expect(withGlow.length, 1, reason: '目前只有晴夜标定了月亮');
      expect(withGlow.single.key, contains('02_clear_night'));
    });
  });

  group('透明度策略', () {
    test('关掉时是 0；reduceMotion 时降级但不为零', () {
      expect(
        atmosphereOpacity(enabled: false, reduceMotion: false, strength: 1),
        0,
      );
      expect(
        atmosphereOpacity(enabled: true, reduceMotion: true, strength: 1),
        greaterThan(0),
        reason: '星星该留着，只是不闪',
      );
      expect(
        atmosphereOpacity(enabled: true, reduceMotion: true, strength: 1),
        lessThan(atmosphereOpacity(enabled: true, reduceMotion: false, strength: 1)),
      );
    });

    test('强度为 0 时不画（没有高光点的图不该凭空造一个太阳）', () {
      expect(atmosphereOpacity(enabled: true, reduceMotion: false, strength: 0), 0);
    });
  });
}
