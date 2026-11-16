// 写实素材内存：整图背景 + 叠加层，按需解码、按字节数淘汰。
//
// 一屏只需要「1 张场景 + 1 张叠加层」，过渡期最多 2+2，所以上限按 40MB 管；
// 真机 PSS 里场景层只多 40MB 左右（见 u05_budget 的实测口径）。
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../u05_budget.dart';
import 'scene_types.dart';

class ArtBook with WidgetsBindingObserver {
  ArtBook._();

  static final ArtBook instance = ArtBook._();

  /// 解码完成自增：静态章节没有 ticker，需要靠它触发一次重绘。
  final ValueNotifier<int> loadedCount = ValueNotifier<int>(0);

  final Map<String, ui.Image> _ready = <String, ui.Image>{};
  final Map<String, int> _bytes = <String, int>{};
  final Set<String> _pending = <String>{};

  /// 解码失败过的路径：不再每帧重试（缺素材时 30fps 会变成解码风暴）。
  final Set<String> _failed = <String>{};
  final List<String> _order = <String>[];

  bool _observing = false;

  ui.Image? peek(String path) => _ready[path];

  /// 当前常驻字节数（测试与调试用）。
  int get residentBytes =>
      _bytes.values.fold<int>(0, (int sum, int b) => sum + b);

  /// 已知解不出来的素材（测试用）。
  Set<String> get failedPaths => Set<String>.unmodifiable(_failed);

  /// 预取：数据一到就先把这张图和叠加层解出来，别等首帧 paint 里再触发。
  void prewarm(SceneInput? input) {
    if (input == null) return;
    ensure(input.scenePath, targetWidth: kSceneDecodeWidthPx);
    final String? overlay = input.overlayPath;
    if (overlay != null) {
      ensure(overlay, targetWidth: kOverlayDecodeWidthPx);
    }
  }

  /// 已在内存 / 正在解码 / 已判失败都直接返回；其它情况后台解码。
  void ensure(String path, {required int targetWidth}) {
    if (_ready.containsKey(path) ||
        _pending.contains(path) ||
        _failed.contains(path)) {
      return;
    }
    _startObserving();
    _pending.add(path);
    _decode(path, targetWidth).then((ui.Image? img) {
      _pending.remove(path);
      if (img == null) {
        _failed.add(path);
        return;
      }
      _ready[path] = img;
      _bytes[path] = img.width * img.height * 4;
      _order.remove(path);
      _order.add(path);
      _evict();
      loadedCount.value++;
    });
  }

  Future<ui.Image?> _decode(String path, int targetWidth) async {
    try {
      final ByteData data = await rootBundle.load(path);
      final ui.Codec codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(),
        targetWidth: targetWidth,
      );
      final ui.FrameInfo frame = await codec.getNextFrame();
      return frame.image;
    } catch (e) {
      // 素材缺失/损坏：记一次就够了，界面继续用渐变兜底。
      if (kDebugMode) debugPrint('ArtBook: 解码失败 $path ($e)');
      return null;
    }
  }

  void _startObserving() {
    if (_observing) return;
    _observing = true;
    WidgetsBinding.instance.addObserver(this);
  }

  void _evict() {
    final int limit = kSceneArtMemoryMb * 1024 * 1024;
    while (_order.length > 1 && residentBytes > limit) {
      _dispose(_order.removeAt(0));
    }
    // 兜底：即便没超预算，也别留超过 4 张（2 场景 + 2 叠加层）。
    while (_order.length > 4) {
      _dispose(_order.removeAt(0));
    }
  }

  void _dispose(String path) {
    _ready.remove(path)?.dispose();
    _bytes.remove(path);
  }

  /// 全部释放（退后台 / 系统内存告警 / 关闭写实背景）。
  /// 不清 `_failed`：解不出来的素材下次也不必再试。
  void clear() {
    for (final String path in List<String>.of(_order)) {
      _dispose(path);
    }
    _order.clear();
  }

  @override
  void didHaveMemoryPressure() => clear();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 退到后台就把图放掉：回到前台时按当前场景重新解码，最多闪一帧渐变。
    if (state == AppLifecycleState.paused) clear();
  }
}
