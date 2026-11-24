/// S-3 突变通知的**打扰策略**（纯函数）。
///
/// 判定层（S-2）只回答「天气变了什么」，要不要**打断**用户是产品策略，
/// 单独放在这里，避免把阈值气味渗进判定算法（那份已被 30 个测试锁定）。
///
/// 规则：只有 warning / urgent 才发系统通知；info 级（如「雨快停了」「小幅升温」）
/// **直接丢弃**——既不排闹钟，也不进 `ChangeAlertState.changes`。理由：
/// - 通知是打断性资源，一天弹三五条 info 用户就会关掉整个开关；
/// - 留着它还要额外找地方展示，收益远小于成本。
library;

import '../policy/s02_weather_change.dart';

/// 触发系统通知的最低严重度。
const WeatherChangeSeverity kMinimumNotifySeverity =
    WeatherChangeSeverity.warning;

/// 该突变是否值得发系统通知。
///
/// 用 [WeatherChangeSeverity.index] 比较：enum 的声明顺序就是强度顺序
/// （info < warning < urgent），加新档位时只需保证按强度声明。
bool shouldNotifyChange(WeatherChange change) =>
    change.severity.index >= kMinimumNotifySeverity.index;

/// 过滤出值得通知的突变（保持原顺序）。
List<WeatherChange> notifiableChanges(Iterable<WeatherChange> changes) =>
    <WeatherChange>[
      for (final WeatherChange c in changes)
        if (shouldNotifyChange(c)) c,
    ];
