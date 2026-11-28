// 离屏渲染校验（不是断言，是「把画面画出来看一眼」）。
//
// 为什么需要它：星空/光晕/缓推都是绘制代码，单测只能验策略（该不该画、
// 坐标对不对），验不了「画出来是不是那个样子」。这里用真实的 ScenePainter
// 把几帧渲染成 PNG，人工核对外观。
//
// 用法：
//   flutter test test/ui/scene_render_preview_test.dart --update-goldens
// 产物在 test/goldens/ 下（不提交，只用于本地核对）。
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/ui/scene/art_book.dart';
import 'package:tianqi/ui/scene/scene_painter.dart';
import 'package:tianqi/ui/scene/scene_types.dart';

Future<void> _render(
  String name,
  SceneChapter chapter, {
  required bool night,
  required double time,
}) async {
  final SceneInput input = SceneInput(
    chapter: chapter,
    night: night,
    windKmh: 8,
    windDirDeg: 180,
    rainIntensity: 0.4,
    rhPct: 78,
  );
  // 真实解码素材（与运行时同一条路径）。
  ArtBook.instance.ensure(input.scenePath, targetWidth: 1080);
  final String? overlay = input.overlayPath;
  if (overlay != null) {
    ArtBook.instance.ensure(overlay, targetWidth: 810);
  }
  // 等解码完成（ArtBook 是异步解码，轮询到出来为止）。
  for (var i = 0; i < 100; i++) {
    if (ArtBook.instance.peek(input.scenePath) != null) break;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(
    ArtBook.instance.peek(input.scenePath),
    isNotNull,
    reason: '素材没解出来：${input.scenePath}',
  );

  final SceneController controller = SceneController()..setInput(input);
  // 直接把时间轴推进到指定时刻（advance 一次给足 dt）。
  if (time > 0) controller.advance(time);

  const ui.Size size = ui.Size(1280, 2773);
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final ui.Canvas canvas = ui.Canvas(recorder);
  ScenePainter(
    repaint: controller,
    controller: controller,
  ).paint(canvas, size);
  final ui.Picture picture = recorder.endRecording();
  final ui.Image image = await picture.toImage(
    size.width.toInt(),
    size.height.toInt(),
  );
  final ByteData? data = await image.toByteData(
    format: ui.ImageByteFormat.png,
  );
  final Directory dir = Directory('test/goldens');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  File('test/goldens/$name.png').writeAsBytesSync(
    data!.buffer.asUint8List(),
  );
  image.dispose();
  picture.dispose();
  // ignore: avoid_print
  print('[preview] test/goldens/$name.png');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('渲染预览：晴昼天空平移两端（核对云是否真的移动、地面是否不动）', () async {
    // 平移周期 48s，sin 在 1/4 与 3/4 周期处取到 ±1，是两个极限位。
    await _render('06-sky-drift-left', SceneChapter.clear,
        night: false, time: 12);
    await _render('07-sky-drift-right', SceneChapter.clear,
        night: false, time: 36);
    await _render('08-sky-drift-cloudy', SceneChapter.cloudy,
        night: false, time: 36);
  });

  test('渲染预览：晴昼/晴夜（含星空与光晕）/ 雨夜', () async {
    // 晴昼：t=20 秒时缓推正好放到最大（40 秒周期的一半），太阳光晕也最亮。
    await _render('01-clear-day-zoompeak', SceneChapter.clear,
        night: false, time: 20);
    // 晴夜：dart:ui 的渲染不依赖真实时钟，时间轴给 12.5 秒让星星处在随机相位。
    await _render('02-clear-night-stars', SceneChapter.clear,
        night: true, time: 12.5);
    // 雨夜：验证叠加层仍在工作、且**没有**被误加星空/光晕。
    await _render('03-rain-night', SceneChapter.rain, night: true, time: 6);
    // v1.7 新增的两张：多云夜景、白天雷暴。
    await _render('04-cloudy-night', SceneChapter.cloudy, night: true, time: 9);
    await _render('05-thunder-day', SceneChapter.thunder, night: false, time: 14);
  });
}
