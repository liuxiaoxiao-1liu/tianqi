import 'package:flutter/services.dart';

/// 后台运行限制的检测与引导（1.5.0）。
///
/// 背景：Android 有 Doze，国产 ROM（MIUI / ColorOS / OriginOS / EMUI …）还有
/// 额外的「自启动」「后台管理」拦截。用户从最近任务划掉 App 之后，已排的通知
/// 闹钟与 WorkManager 周期任务都可能被压住，表现就是「杀后台后收不到提醒，
/// 开关却亮着」。这是用户视角最像 bug、但实际上属于系统策略的一类静默失败。
///
/// 社区共识（含 flutter_workmanager 官方 troubleshooting）：**没有插件能绕过
/// 厂商的电池管理**，正确做法是如实告知 + 引导用户去正确的系统页面。
///
/// **确实申请了** `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`（1.5.0 起，见 manifest 注释）：
/// 不声明它的话，`ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` 会被系统静默降级成
/// 「电池优化列表页」——用户看到一屏应用列表，不知道要选哪个，实测转化极差。
/// 声明后能弹**系统原生授权框**（只问这一个应用），点一下就好。
/// 代价是商店要解释用途；本应用对此的说明见 `docs/07-发布与合规.md`（后台唤醒权限一节）。
///
/// 原生实现见 `android/app/src/main/kotlin/com/qinglan/weather/BackgroundLimit.kt`。
class BackgroundLimitStatus {
  const BackgroundLimitStatus({
    required this.ignoringBatteryOptimizations,
    required this.backgroundRestricted,
    required this.manufacturer,
    required this.sdkInt,
  });

  /// 应用是否已豁免电池优化。`true` = 系统不会因为省电而压住后台任务。
  final bool ignoringBatteryOptimizations;

  /// 系统「后台限制」开关是否打开（Android 7+；打开 = 被限制）。
  final bool backgroundRestricted;

  /// 厂商名（`Xiaomi` / `OPPO` / `OnePlus` …），用于给出对应文案。
  final String manufacturer;

  final int sdkInt;

  /// 两项都没问题时返回 `true`：后台任务不会被系统额外拦截。
  bool get isHealthy =>
      ignoringBatteryOptimizations && !backgroundRestricted;

  /// 是否需要向用户提示「去放行」。
  bool get needsAttention => !isHealthy;

  /// 常见国产 ROM：这些厂商默认就有自启动限制，文案里要专门提一句。
  bool get isChineseOem {
    final m = manufacturer.toLowerCase();
    return m.contains('xiaomi') ||
        m.contains('redmi') ||
        m.contains('oppo') ||
        m.contains('oneplus') ||
        m.contains('realme') ||
        m.contains('vivo') ||
        m.contains('iqoo') ||
        m.contains('huawei') ||
        m.contains('honor') ||
        m.contains('meizu') ||
        m.contains('samsung');
  }

  /// 平台读取失败时的乐观默认值：不因为「读不到」就吓用户。
  const BackgroundLimitStatus.unknown()
    : ignoringBatteryOptimizations = true,
      backgroundRestricted = false,
      manufacturer = '',
      sdkInt = 0;

  @override
  bool operator ==(Object other) =>
      other is BackgroundLimitStatus &&
      other.ignoringBatteryOptimizations == ignoringBatteryOptimizations &&
      other.backgroundRestricted == backgroundRestricted &&
      other.manufacturer == manufacturer &&
      other.sdkInt == sdkInt;

  @override
  int get hashCode => Object.hash(
    ignoringBatteryOptimizations,
    backgroundRestricted,
    manufacturer,
    sdkInt,
  );

  @override
  String toString() =>
      'BackgroundLimitStatus(ignoreBattery=$ignoringBatteryOptimizations, '
      'restricted=$backgroundRestricted, oem=$manufacturer, sdk=$sdkInt)';
}

/// 读取/引导后台权限的桥。抽成接口便于测试注入，不在单测里碰平台通道。
abstract class BackgroundLimitSource {
  /// 读当前状态。永远不抛异常：读不到就返回 [BackgroundLimitStatus.unknown]。
  Future<BackgroundLimitStatus> status();

  /// 打开「电池优化」列表页。
  Future<OpenResult> openBatteryOptimization();

  /// 打开厂商「自启动 / 后台管理」页（best-effort，失败回落到应用详情页）。
  Future<OpenResult> openAutoStart();

  /// 打开应用详情页（所有 Android 都有，作为兜底）。
  Future<OpenResult> openAppDetails();
}

/// 一次「打开系统页面」的结局。
///
/// 为什么不是裸 bool：部分厂商（实测 ColorOS）把自启动页加了
/// `oplus.permission.OPLUS_COMPONENT_SAFE` 保护，第三方应用**打不开**，
/// 只能回落到应用详情页。UI 需要能区分「到了」和「退而求其次」，
/// 否则用户点了「允许自启动」却看到应用详情页，会以为功能坏了。
class OpenResult {
  const OpenResult({
    required this.opened,
    required this.fallback,
    this.alreadyAllowed = false,
  });

  /// 目标页面是否真的打开。
  final bool opened;

  /// 是否回落到了别的页面（目标页打不开时）。
  final bool fallback;

  /// 系统反馈「本来就已经允许了」——不必再让用户操作。
  final bool alreadyAllowed;

  /// 什么都没打开。
  const OpenResult.failed()
    : opened = false,
      fallback = false,
      alreadyAllowed = false;
}

/// 走 MethodChannel 的生产实现。
class PlatformBackgroundLimitSource implements BackgroundLimitSource {
  const PlatformBackgroundLimitSource();

  static const MethodChannel _channel = MethodChannel(kBackgroundLimitChannel);

  @override
  Future<BackgroundLimitStatus> status() async {
    try {
      final Map<Object?, Object?>? raw = await _channel
          .invokeMapMethod<Object?, Object?>('status');
      if (raw == null) return const BackgroundLimitStatus.unknown();
      return BackgroundLimitStatus(
        ignoringBatteryOptimizations:
            (raw['ignoringBatteryOptimizations'] as bool?) ?? true,
        backgroundRestricted: (raw['backgroundRestricted'] as bool?) ?? false,
        manufacturer: (raw['manufacturer'] as String?) ?? '',
        sdkInt: (raw['sdkInt'] as num?)?.toInt() ?? 0,
      );
    } on PlatformException {
      return const BackgroundLimitStatus.unknown();
    } on MissingPluginException {
      // 单元测试 / 桌面环境：没有原生实现，乐观放行。
      return const BackgroundLimitStatus.unknown();
    } on Object {
      // 字段类型变了（`as bool?` 抛 TypeError，不是 PlatformException）也要接住：
      // 对外承诺「永远不抛」，引导页拿不到结果时按 unknown 继续走。
      return const BackgroundLimitStatus.unknown();
    }
  }

  @override
  Future<OpenResult> openBatteryOptimization() =>
      _invokeOpen('openBatteryOptimization');

  @override
  Future<OpenResult> openAutoStart() => _invokeOpen('openAutoStart');

  @override
  Future<OpenResult> openAppDetails() => _invokeOpen('openAppDetails');

  /// 原生返回 `{opened, fallback}`；为了兼容可能仍是裸 bool 的旧实现，
  /// 两种形态都接住。
  Future<OpenResult> _invokeOpen(String method) async {
    try {
      final Object? raw = await _channel.invokeMethod<Object?>(method);
      if (raw is Map) {
        return OpenResult(
          opened: (raw['opened'] as bool?) ?? false,
          fallback: (raw['fallback'] as bool?) ?? false,
          alreadyAllowed: (raw['alreadyAllowed'] as bool?) ?? false,
        );
      }
      if (raw is bool) {
        return OpenResult(opened: raw, fallback: false);
      }
      return const OpenResult.failed();
    } on PlatformException {
      return const OpenResult.failed();
    } on MissingPluginException {
      return const OpenResult.failed();
    } on Object {
      // 原生返回值形态异常（类型不符）同样当作「没打开」，不让异常穿透 UI。
      return const OpenResult.failed();
    }
  }
}

/// 平台通道名（Dart 与 Kotlin 两处必须一致）。
const String kBackgroundLimitChannel =
    'com.qinglan.weather/background_limit';
