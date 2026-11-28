// 全仓测试统一配置（Flutter 会自动发现同目录下的这个文件名）。
//
// 这里只做一件事：关掉场景层的逐帧动画。
//
// 原因：Ken Burns 缓推让 scene_background 的 Ticker **永不停止**，而
// `pumpAndSettle` 的定义是「一直 pump 到不再排帧」，两者天然冲突——
// 不关的话，全仓 53 处 `pumpAndSettle` 都会超时（首次实现时实测 20 条红）。
//
// 不是为测试阉割功能：`scene_layer_test` / `scene_types_test` 里验证动画的
// 用例会在 setUp 里把开关改回 false，帧率档位、节流、缓推波形的断言照跑。
// 测试真正想验证的是「界面逻辑对不对」，而不是「照片在不在慢慢放大」。
import 'dart:async';

import 'package:tianqi/ui/scene/scene_types.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  debugDisableSceneMotion = true;
  await testMain();
}
