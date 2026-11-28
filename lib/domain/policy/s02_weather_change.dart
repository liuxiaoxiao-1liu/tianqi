/// S-2 天气突变判定的**共享契约**。
///
/// 这个文件只定义类型，不含判定逻辑——判定在 `s02_detect_changes.dart` 里。
/// 拆开是为了让「判定算法」与「UI/通知/设置」三部分能并行开发且互不改动对方文件。
///
/// 设计约束（与项目既有算法同风格）：
/// - 纯函数、不碰 IO、不读时钟（now 由调用方传入）；
/// - 可单测：输入只有模型对象，输出只有 [WeatherChange]；
/// - 判定必须**幂等**：同一份数据反复判定结果一致。
library;

/// 突变类型。
///
/// 每一种都对应一个独立的提醒渠道文案，且可以被用户在设置里单独关闭。
enum WeatherChangeKind {
  /// 即将下雨（当前无雨，未来降水开始）。
  rainStarting,

  /// 雨将停（当前有雨，未来降水结束）。
  rainEnding,

  /// 明显降温。
  temperatureDrop,

  /// 明显升温。
  temperatureRise,

  /// 大风（阵风超阈值）。
  strongWind,

  /// 能见度骤降（起雾/沙尘）。
  lowVisibility,

  /// 空气质量明显转差。
  airQualityWorse,

  /// 官方发布的灾害预警（S-6 后台轮询产出，本地判定不产生）。
  officialAlert,
}

/// 突变的严重度，决定通知的视觉等级与是否打断用户。
enum WeatherChangeSeverity {
  /// 值得知道，但不紧急（如升温）。
  info,

  /// 需要注意（如大风、降温）。
  warning,

  /// 应当尽快处理（如强降雨开始、能见度骤降、红色预警）。
  urgent,
}

/// 一条天气突变。
///
/// 不可变值对象：`==` 与 `hashCode` 覆盖全部字段，便于去重与测试断言。
class WeatherChange {
  const WeatherChange({
    required this.kind,
    required this.severity,
    required this.atEpoch,
    required this.titleKey,
    required this.bodyKey,
    this.valueText,
    this.dedupeKey,
    this.cityId = '',
  });

  /// 突变类型。
  final WeatherChangeKind kind;

  /// 严重度。
  final WeatherChangeSeverity severity;

  /// 突变**发生**的时刻（epoch 秒，UTC）。
  ///
  /// 通知要提前发，提前量由调度层决定（见 `kNotifyLeadSeconds`）；
  /// 这里存的是「事情发生的时刻」，不是「提醒的时刻」。
  final int atEpoch;

  /// 通知标题的文案键（对应 `UiStrings` 里的常量名，由 UI 层翻译）。
  ///
  /// 用 key 而不是直接存中文：符合 E-08 分层（domain 不依赖 ui），
  /// 且以后加多语言时只改 UI 层。
  final String titleKey;

  /// 通知正文的文案键。
  final String bodyKey;

  /// 展示用的具体数值，如「6℃」「8 级」，供文案模板插值；无则 null。
  final String? valueText;

  /// 去重指纹：同一类突变在相近时刻只应提醒一次。
  ///
  /// 官方预警用 `alert:<id>`（同一条预警永远只提醒一次）；
  /// 其余为空，由 [effectiveDedupeKey] 按事件键兜底。
  final String? dedupeKey;

  /// 这条突变属于哪个城市（`Location.id`，如 `geo:30.294,120.164`）。
  ///
  /// 判定层默认不填（空串），由调用方传入。**通知 id 与闹钟账本都按
  /// (kind, cityId) 区分**，否则 20 个城市的同类突变会互相覆盖。
  final String cityId;

  /// 事件键：**不含时间**的稳定标识。
  ///
  /// 这是「同一场突变」的身份：同一城市同一类突变，无论这次算出来的发生
  /// 时刻是 14:00 还是 14:15，都是同一个事件，只应占用一个通知 id、
  /// 只应响一次。用它做闹钟账本的主键，才不会出现「14:00 排一条、
  /// 14:15 又排一条」的双响。
  String get eventKey => '${kind.name}|$cityId';

  /// 实际用于去重的键（永不为 null）。
  ///
  /// 官方预警保留 `alert:<id>` 的强键（同一条预警永远只提醒一次）；
  /// 其余回落到**事件键**而不是时间桶——时间桶会让同一场雨每 15 分钟
  /// 换一个指纹，于是被当成新事件重复提醒。
  String get effectiveDedupeKey => dedupeKey ?? eventKey;

  /// 补上城市归属（判定层统一在出口处调用，避免每条规则都重复传 cityId）。
  WeatherChange withCityId(String value) => WeatherChange(
    kind: kind,
    severity: severity,
    atEpoch: atEpoch,
    titleKey: titleKey,
    bodyKey: bodyKey,
    valueText: valueText,
    dedupeKey: dedupeKey,
    cityId: value,
  );

  @override
  bool operator ==(Object other) =>
      other is WeatherChange &&
      other.kind == kind &&
      other.severity == severity &&
      other.atEpoch == atEpoch &&
      other.titleKey == titleKey &&
      other.bodyKey == bodyKey &&
      other.valueText == valueText &&
      other.cityId == cityId &&
      other.effectiveDedupeKey == effectiveDedupeKey;

  @override
  int get hashCode => Object.hash(
    kind,
    severity,
    atEpoch,
    titleKey,
    bodyKey,
    valueText,
    cityId,
    effectiveDedupeKey,
  );

  @override
  String toString() =>
      'WeatherChange(${kind.name}, ${severity.name}, at=$atEpoch'
      '${valueText == null ? '' : ', $valueText'})';
}

/// 15 分钟时间桶（秒）。
///
/// 如今**不再用于去重指纹**（那会把同一场雨拆成多个事件），
/// 只作为「发生时刻漂移多少算值得重排」的粒度参考。
const int kDedupeBucketSeconds = 900;

/// 通知提前量（秒）：在这些时刻**之前**多久提醒。
///
/// 降雨要早（让人收衣服/带伞），温度与大风可以稍晚。
///
/// **1.5.0 修正：最小提前量不得低于 [kMinNotifyLeadSeconds]。**
///
/// 原实现里 `rainEnding` 只提前 5 分钟、`rainStarting` 10 分钟，而排程用的是
/// `inexactAllowWhileIdle`——Doze/省电下系统可能延后 15 分钟以上。也就是说
/// 「雨要停了」这条提醒，系统稍一延迟就**落在事件之后**，用户收到时雨早停了。
/// 注释里「提前量本身就是缓冲」的假设，对 30 分钟档成立，对 5/10 分钟档不成立。
///
/// 现在统一抬到 ≥15 分钟：既仍然早于事件，又留出系统抖动的余量。
/// 不改成精确闹钟（需要 `SCHEDULE_EXACT_ALARM` 权限，Android 14 起要审核豁免，
/// 对一个天气提醒不值得）。
const int kMinNotifyLeadSeconds = 15 * 60;

const Map<WeatherChangeKind, int> kNotifyLeadSeconds =
    <WeatherChangeKind, int>{
      // 原来 10 分钟 → 抬到 15：必须晚于 inexact 的最大抖动。
      WeatherChangeKind.rainStarting: kMinNotifyLeadSeconds,
      // 原来 5 分钟（比系统的延迟还短）→ 15。
      WeatherChangeKind.rainEnding: kMinNotifyLeadSeconds,
      WeatherChangeKind.temperatureDrop: 30 * 60,
      WeatherChangeKind.temperatureRise: 30 * 60,
      WeatherChangeKind.strongWind: 30 * 60,
      WeatherChangeKind.lowVisibility: kMinNotifyLeadSeconds,
      WeatherChangeKind.airQualityWorse: 60 * 60,
      WeatherChangeKind.officialAlert: 0,
    };

/// 敏感度档位：控制判定阈值，用户可在设置里切换。
enum AlertSensitivity {
  /// 保守：只报确定性高的（降水概率 ≥80%）。
  conservative,

  /// 标准（默认）：≥60%。
  standard,

  /// 灵敏：≥40%（会多一些提示）。
  sensitive;

  /// 降水概率阈值（百分比）。
  int get precipProbabilityThreshold => switch (this) {
    AlertSensitivity.conservative => 80,
    AlertSensitivity.standard => 60,
    AlertSensitivity.sensitive => 40,
  };

  /// 各项数值阈值的缩放系数（**乘到阈值上**）。
  ///
  /// 1.0 = 标准；<1 = 阈值降低 → 更容易触发（灵敏）；
  /// >1 = 阈值升高 → 更难触发（保守）。
  ///
  /// 注意：降水概率是「越大越该报」，它的阈值方向相反，
  /// 单独由 [precipProbabilityThreshold] 给出，不要乘这个系数。
  double get thresholdScale => switch (this) {
    AlertSensitivity.conservative => 1.25,
    AlertSensitivity.standard => 1.0,
    AlertSensitivity.sensitive => 0.75,
  };
}
