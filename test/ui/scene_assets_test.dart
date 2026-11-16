// 素材契约：声明的每个 webp 都必须真的在 assets/ 里，配色表必须与素材一致。
//
// 这条测试是为了防「路径写错 → 静默退回渐变」和「换了图忘了跑 palette」：
// 两者在命令行都不会报错，只有真机上图出不来才会被发现。
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/ui/scene/scene_palette.g.dart';
import 'package:tianqi/ui/scene/scene_types.dart';
import 'package:tianqi/ui/u05_budget.dart';

/// 解码到 48px 宽，取顶部文字区的平均通道值（与 tool/build_assets.py 同口径）。
Future<List<double>> _bandAverage(String path) async {
  final ByteData data = await rootBundle.load(path);
  final ui.Codec codec = await ui.instantiateImageCodec(
    data.buffer.asUint8List(),
    targetWidth: 48,
  );
  final ui.Image image = (await codec.getNextFrame()).image;
  final ByteData? bytes = await image.toByteData();
  final int w = image.width;
  final int h = image.height;
  image.dispose();
  if (bytes == null) return <double>[0, 0, 0];
  final Uint8List rgba = bytes.buffer.asUint8List();
  final int bandRows = (h * kSceneInkBandFraction).round().clamp(1, h);
  double r = 0;
  double g = 0;
  double b = 0;
  int n = 0;
  for (int y = 0; y < bandRows; y++) {
    for (int x = 0; x < w; x++) {
      final int i = (y * w + x) * 4;
      r += rgba[i];
      g += rgba[i + 1];
      b += rgba[i + 2];
      n++;
    }
  }
  return <double>[r / n, g / n, b / n];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('声明的场景与叠加层素材都真实存在（且能解码）', () async {
    for (final path in <String>{
      ...declaredSceneAssets,
      ...declaredOverlayAssets,
    }) {
      final ByteData data = await rootBundle.load(path);
      expect(data.lengthInBytes, greaterThan(1024), reason: '$path 是空文件');
      final ui.Codec codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(),
        targetWidth: 64,
      );
      final ui.Image image = (await codec.getNextFrame()).image;
      expect(image.width, greaterThan(0), reason: '$path 解不出图');
      image.dispose();
    }
  });

  test('配色表里的宽高与素材实际比例一致（换了图没跑 palette 会被抓出来）', () async {
    for (final path in declaredSceneAssets) {
      final ArtPalette palette = kArtPalette[path]!;
      final ByteData data = await rootBundle.load(path);
      final ui.Codec codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(),
        targetWidth: 128,
      );
      final ui.Image image = (await codec.getNextFrame()).image;
      final double actualAspect = image.width / image.height;
      image.dispose();
      expect(palette.width, 1280, reason: '$path 不是约定的 1280 宽');
      expect(
        palette.width / palette.height,
        closeTo(actualAspect, 0.01),
        reason: '$path 的比例和配色表对不上',
      );
    }
  });

  test('配色表的顶部文字区平均色与素材实测一致（±6/255）', () async {
    for (final path in declaredSceneAssets) {
      final ArtPalette palette = kArtPalette[path]!;
      final List<double> actual = await _bandAverage(path);
      final List<double> recorded = <double>[
        (palette.inkBand.r * 255).roundToDouble(),
        (palette.inkBand.g * 255).roundToDouble(),
        (palette.inkBand.b * 255).roundToDouble(),
      ];
      for (int c = 0; c < 3; c++) {
        expect(
          recorded[c],
          closeTo(actual[c], 6),
          reason: '$path 配色表的通道 $c 与素材实测不符，跑一下 '
              '`python3 tool/build_assets.py palette`',
        );
      }
    }
  });
}
