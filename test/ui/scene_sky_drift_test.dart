// 天空平移的行为测试。
//
// 分两层：
//   1. 纯函数层：进度函数要是连续、无跳变、端点正确（可精确断言）。
//   2. 渲染层：用真实 ScenePainter 渲两帧做像素 diff —— 验「云动了、地面没动」。
//      这一层单靠纯函数验不了：`skyDriftOffsetAt` 返回不同数值，不代表画布上
//      真的按预期移动，也不代表地面真的没被带着动。
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/ui/scene/art_book.dart';
import 'package:tianqi/ui/scene/scene_painter.dart';
import 'package:tianqi/ui/scene/scene_sky_drift.dart';
import 'package:tianqi/ui/scene/scene_types.dart';

/// 渲一帧，返回 RGBA 字节 + 宽高。
Future<_Frame> _render(SceneChapter chapter, {required double time}) async {
  final SceneInput input = SceneInput(
    chapter: chapter,
    night: false,
    windKmh: 8,
    windDirDeg: 180,
    rainIntensity: 0,
    rhPct: 60,
  );
  ArtBook.instance.ensure(input.scenePath, targetWidth: 1080);
  for (var i = 0; i < 100; i++) {
    if (ArtBook.instance.peek(input.scenePath) != null) break;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  final SceneController controller = SceneController()..setInput(input);
  if (time > 0) controller.advance(time);

  const ui.Size size = ui.Size(320, 693);
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  ScenePainter(
    repaint: controller,
    controller: controller,
  ).paint(ui.Canvas(recorder), size);
  final ui.Image img = await recorder.endRecording().toImage(
    size.width.toInt(),
    size.height.toInt(),
  );
  final ByteData data = (await img.toByteData(
    format: ui.ImageByteFormat.rawRgba,
  ))!;
  final _Frame f = _Frame(data.buffer.asUint8List(), size.width.toInt());
  img.dispose();
  return f;
}

class _Frame {
  _Frame(this.bytes, this.width);
  final Uint8List bytes;
  final int width;

  int get height => bytes.length ~/ (width * 4);

  /// [y0, y1) 行区间的平均逐像素差。
  double diff(_Frame other, double y0, double y1) {
    final int a = (height * y0).round() * width * 4;
    final int b = (height * y1).round() * width * 4;
    var sum = 0;
    for (var i = a; i < b; i += 4) {
      sum += (bytes[i] - other.bytes[i]).abs();
      sum += (bytes[i + 1] - other.bytes[i + 1]).abs();
      sum += (bytes[i + 2] - other.bytes[i + 2]).abs();
    }
    return sum / ((b - a) / 4 * 3);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('天空平移（纯函数）', () {
    test('t=0 时居中，首帧不会「先滑一下再回中」', () {
      expect(skyDriftOffsetAt(0), closeTo(0, 1e-9));
    });

    test('周期为 kSkyDriftPeriodS：一个周期后回到同一位置', () {
      expect(
        skyDriftOffsetAt(kSkyDriftPeriodS),
        closeTo(skyDriftOffsetAt(0), 1e-6),
      );
    });

    test('在 1/4 与 3/4 周期处取到两个极限位（±1）', () {
      expect(
        skyDriftOffsetAt(kSkyDriftPeriodS / 4),
        closeTo(1, 1e-6),
      );
      expect(
        skyDriftOffsetAt(kSkyDriftPeriodS * 3 / 4),
        closeTo(-1, 1e-6),
      );
    });

    test('始终在 [-1, 1] 内，且长度不超过放大带来的余量', () {
      for (var t = 0.0; t < kSkyDriftPeriodS * 2; t += 0.37) {
        expect(skyDriftOffsetAt(t).abs(), lessThanOrEqualTo(1.0 + 1e-9));
      }
    });

    test('连续无跳变：相邻采样点的变化不出现整幅回绕', () {
      // 取模回绕会在某一点产生接近 2.0 的跳变；正弦往复不会。
      var maxJump = 0.0;
      const double step = 0.05;
      double prev = skyDriftOffsetAt(0);
      for (var t = step; t < kSkyDriftPeriodS * 2; t += step) {
        final double cur = skyDriftOffsetAt(t);
        final double jump = (cur - prev).abs();
        if (jump > maxJump) maxJump = jump;
        prev = cur;
      }
      expect(maxJump, lessThan(0.02), reason: '正弦往复不应出现回绕跳变');
    });

    test('只有标定过地平线的素材才参与平移', () {
      expect(skyDriftHorizonFor('assets/scenes/01_clear_day.webp'), isNotNull);
      expect(skyDriftHorizonFor('assets/scenes/03_cloudy.webp'), isNotNull);
      expect(skyDriftHorizonFor('assets/scenes/11_cloudy_night.webp'), isNotNull);
      // 雨/雪/雾/雷不标定：本来就有叠加层在动，再叠一层平移只会让画面发飘。
      expect(skyDriftHorizonFor('assets/scenes/04_rain.webp'), isNull);
      expect(skyDriftHorizonFor('assets/scenes/05_snow.webp'), isNull);
      expect(skyDriftHorizonFor('assets/scenes/06_fog.webp'), isNull);
    });

    test('地平线标定值都在「上半天」的合理范围内', () {
      for (final double v in kSkyDriftHorizon.values) {
        expect(v, greaterThan(0.35), reason: '太低会切进楼群');
        expect(v, lessThan(0.62), reason: '太高会让地面也参与平移');
      }
    });

    test('渐隐起点在带高范围内，否则遮罩失效', () {
      expect(kSkyDriftFadeStart, greaterThan(0.3));
      expect(kSkyDriftFadeStart, lessThan(1.0));
    });

    test('放大倍数留出的行程够用，且清晰度代价可接受', () {
      // 源横向放大 ZOOM 倍 → 每侧可移动 (ZOOM-1)/2 的幅宽。
      // 1.15 → 7.5% 幅宽，在 1080 宽的素材上是 ±81px（屏上约 ±103px）。
      expect(kSkyDriftZoom, greaterThan(1.05), reason: '太小则看不出来在动');
      expect(kSkyDriftZoom, lessThan(1.25), reason: '太大则明显变糊');
    });
  });

  group('天空平移（渲染层）', () {
    setUp(() => debugDisableSkyDrift = false);
    tearDown(() => debugDisableSkyDrift = false);

    test('平移两端：天空明显变化，地面不受影响', () async {
      // 为什么不做「天空 diff 大、地面 diff 小」的绝对阈值：
      // 那两个时刻（1/4 与 3/4 周期）的 Ken Burns 缩放相位也不同
      // （1.0196 对 1.0029，差 1.67%），地面本来就有约 17 的差异，
      // 会把「地面没动」这条淹没掉。正确做法是同两个时刻开/关平移做 A/B。
      final _Frame l1 = await _render(
        SceneChapter.clear,
        time: kSkyDriftPeriodS / 4,
      );
      final _Frame r1 = await _render(
        SceneChapter.clear,
        time: kSkyDriftPeriodS * 3 / 4,
      );
      final double skyOn = l1.diff(r1, 0.0, 0.35);
      final double groundOn = l1.diff(r1, 0.62, 1.0);

      debugDisableSkyDrift = true;
      final _Frame l0 = await _render(
        SceneChapter.clear,
        time: kSkyDriftPeriodS / 4,
      );
      final _Frame r0 = await _render(
        SceneChapter.clear,
        time: kSkyDriftPeriodS * 3 / 4,
      );
      debugDisableSkyDrift = false;
      final double skyOff = l0.diff(r0, 0.0, 0.35);
      final double groundOff = l0.diff(r0, 0.62, 1.0);

      expect(skyOn, greaterThan(skyOff * 1.5), reason: '天空区应因平移明显多出差异');
      expect(
        groundOn,
        closeTo(groundOff, 1.0),
        reason: '地面区在开/关平移下应完全一致（只差 Ken Burns）',
      );
      // 不再断言「地面 diff < 天空 diff / 2」：这两个时刻的 Ken Burns 缩放
      // 差 1.67%，而平移只在天空带内有效，地面那 17 的差异全部来自缩放。
      // 上面那条 closeTo 已经精确验了「开/关平移，地面完全一致」。
    });

    test('关掉平移后，同两个时刻的画面差异只剩 Ken Burns', () async {
      // 这一条是上一条的对照组：证明「天空区的差异确实来自平移」，
      // 而不是碰巧 Ken Burns 在那两个时刻差得多。
      debugDisableSkyDrift = true;
      final _Frame l = await _render(
        SceneChapter.clear,
        time: kSkyDriftPeriodS / 4,
      );
      final _Frame r = await _render(
        SceneChapter.clear,
        time: kSkyDriftPeriodS * 3 / 4,
      );
      final double skyNoDrift = l.diff(r, 0.0, 0.35);
      debugDisableSkyDrift = false;

      final _Frame l2 = await _render(
        SceneChapter.clear,
        time: kSkyDriftPeriodS / 4,
      );
      final _Frame r2 = await _render(
        SceneChapter.clear,
        time: kSkyDriftPeriodS * 3 / 4,
      );
      final double skyWithDrift = l2.diff(r2, 0.0, 0.35);

      expect(
        skyWithDrift,
        greaterThan(skyNoDrift * 1.5),
        reason: '开平移后的天空差异应显著大于只用缓推',
      );
    });

    test('没标定地平线的章节（雨）不受影响', () async {
      final _Frame a = await _render(
        SceneChapter.rain,
        time: kSkyDriftPeriodS / 4,
      );
      debugDisableSkyDrift = true;
      final _Frame b = await _render(
        SceneChapter.rain,
        time: kSkyDriftPeriodS / 4,
      );
      debugDisableSkyDrift = false;
      // 同一时刻、开关不同：雨景不参与平移，两帧应当几乎一致。
      expect(a.diff(b, 0.0, 0.4), lessThan(0.5));
    });
  });
}
