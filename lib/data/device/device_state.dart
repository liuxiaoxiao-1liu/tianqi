import 'package:flutter/services.dart';

/// 设备状态：省电模式 + 网络是否可用（1.5.0）。
///
/// 背景：C-11 里有两条策略，纯函数和单测都写好了，但**生产代码从来没有调用者**：
/// - 「低电量时刷新间隔 ×2」（`effectiveIntervalMinutes`）；
/// - 「网络恢复后立刻重试」（`onNetworkRecovered`）。
///
/// 原因很直白：1.2.1 瘦身删掉了 `connectivity_plus`，之后没有任何人读系统状态。
/// 为了不让一个轻量能力把依赖数加回去，这里走原生 MethodChannel，零新增依赖。
///
/// 采用**按需查询**而非长驻监听：调用点只有「回前台」和「定时器每轮」，
/// 频率极低；常驻 BroadcastReceiver 在这类国产 ROM 上反而更容易被限制。
///
/// 原生实现见 `android/app/src/main/kotlin/com/qinglan/weather/DeviceState.kt`。
class DeviceState {
  const DeviceState({
    required this.powerSave,
    required this.networkConnected,
    required this.sdkInt,
  });

  /// 系统是否处于省电模式。
  final bool powerSave;

  /// 是否真正能上网（用 `NET_CAPABILITY_VALIDATED`，不是「声明的网络」）。
  final bool networkConnected;

  final int sdkInt;

  /// 平台读取失败时的乐观默认：当作「插着电、有网」，
  /// 不能让一次读失败把刷新降频或停掉。
  const DeviceState.unknown()
    : powerSave = false,
      networkConnected = true,
      sdkInt = 0;

  @override
  bool operator ==(Object other) =>
      other is DeviceState &&
      other.powerSave == powerSave &&
      other.networkConnected == networkConnected &&
      other.sdkInt == sdkInt;

  @override
  int get hashCode => Object.hash(powerSave, networkConnected, sdkInt);

  @override
  String toString() =>
      'DeviceState(powerSave=$powerSave, online=$networkConnected, sdk=$sdkInt)';
}

/// 读取设备状态的桥。抽成接口便于测试注入。
abstract class DeviceStateSource {
  /// 读一次当前状态。永远不抛异常。
  Future<DeviceState> read();
}

/// 走 MethodChannel 的生产实现。
class PlatformDeviceStateSource implements DeviceStateSource {
  const PlatformDeviceStateSource();

  static const MethodChannel _channel = MethodChannel(kDeviceStateChannel);

  @override
  Future<DeviceState> read() async {
    try {
      final Map<Object?, Object?>? raw =
          await _channel.invokeMapMethod<Object?, Object?>('get');
      if (raw == null) return const DeviceState.unknown();
      return DeviceState(
        powerSave: (raw['powerSave'] as bool?) ?? false,
        networkConnected: (raw['networkConnected'] as bool?) ?? true,
        sdkInt: (raw['sdkInt'] as num?)?.toInt() ?? 0,
      );
    } on PlatformException {
      return const DeviceState.unknown();
    } on MissingPluginException {
      // 单元测试 / 桌面环境：没有原生实现 → 乐观默认。
      return const DeviceState.unknown();
    } on Object {
      // 原生侧字段类型变了（`as bool?` 抛的是 TypeError，不是 PlatformException）
      // 也走乐观默认：这个类对外承诺「永远不抛」，调用点后面还有 `start()`，
      // 异常逃出去会让刷新定时器彻底停摆。
      return const DeviceState.unknown();
    }
  }
}

/// 平台通道名（Dart 与 Kotlin 两处必须一致）。
const String kDeviceStateChannel = 'com.qinglan.weather/device_state';
