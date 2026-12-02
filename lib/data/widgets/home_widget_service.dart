import 'package:flutter/services.dart';

import '../../domain/widgets/home_widget_data.dart';

/// 桌面小组件的平台桥（P2-3）。
///
/// 实现放在 `data/`：状态层/UI 不直接碰 MethodChannel，测试可 override
/// [homeWidgetServiceProvider] 注入假实现。原生侧见
/// `android/app/src/main/kotlin/com/qinglan/weather/WeatherWidgetProvider.kt`。
abstract class HomeWidgetService {
  /// 写入最新展示数据并刷新已添加的小组件。
  ///
  /// 返回 false 表示平台通道不可用/数据不完整；调用方不需要处理——
  /// 小组件是增强入口，失败不能影响主流程。
  Future<bool> update(HomeWidgetData data);

  /// 请求把指定规格的小组件钉到桌面。
  ///
  /// [wide] = true 为 4×2，false 为 2×2。桌面不支持一键添加时返回 false，
  /// UI 应提示用户从桌面长按空白处手动添加。
  Future<bool> requestPin({required bool wide});

  /// 当前桌面是否支持一键添加小组件（Android 8.0+ 且启动器实现）。
  Future<bool> isPinSupported();

  /// 桌面上是否至少有一个我们的小组件实例（1.8.0）。
  ///
  /// 与 [isPinSupported] 的区别：那个问「能不能加」，这个问「已经加了没有」。
  /// 用途是决定后台周期任务要不要留着继续给小组件取数——平台查不到时
  /// 返回 false（最坏退回「只在前台更新」的 1.7.0 行为）。
  Future<bool> hasWidgets();
}

/// MethodChannel 实现。通道名与 `MainActivity.kt` 保持一致。
class PlatformHomeWidgetService implements HomeWidgetService {
  const PlatformHomeWidgetService();

  static const MethodChannel _channel = MethodChannel(kHomeWidgetChannel);

  @override
  Future<bool> update(HomeWidgetData data) async {
    if (!data.isComplete) return false;
    try {
      final bool? ok = await _channel.invokeMethod<bool>(
        'update',
        data.toChannelMap(),
      );
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> requestPin({required bool wide}) async {
    try {
      final bool? ok = await _channel.invokeMethod<bool>(
        'requestPin',
        <String, Object>{'wide': wide},
      );
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> isPinSupported() async {
    try {
      final bool? ok = await _channel.invokeMethod<bool>('isPinSupported');
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> hasWidgets() async {
    try {
      final bool? ok = await _channel.invokeMethod<bool>('hasWidgets');
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

/// 平台通道名（Dart 与 Kotlin 两处必须一致，`check_docs.sh` 有断言）。
const String kHomeWidgetChannel = 'com.qinglan.weather/home_widget';
