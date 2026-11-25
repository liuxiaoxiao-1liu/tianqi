/// S-5 通知点击的**纯数据契约**：payload 编解码 + 导航决策。
///
/// 为什么放在 domain：
/// - 通知 payload 是「字符串 JSON」这种跨进程、跨重启的脆弱格式，必须集中
///   编解码，并且**任何脏数据都不许抛异常**（通知栏里可能有旧版本留下的
///   payload，也可能被第三方工具改坏）；
/// - 「点哪条通知去哪个页面」是业务规则，不是平台细节，也不是 UI 细节：
///   放在这里可以纯函数单测，UI 层只负责执行 `Navigator.push`。
///
/// 分层：domain 只依赖 domain（`policy/s02_weather_change.dart`、
/// `models/weather_alert.dart`），不认识 `data`/`state`/`ui`，也不碰平台通道。
library;

import 'dart:convert';

import '../models/weather_alert.dart';
import '../policy/s02_weather_change.dart';

/// payload 的格式版本号。
///
/// 以后加字段（例如 `alertTitle`）时递增，解码端遇到不认识的版本可以
/// 选择忽略——比「猜字段含义」安全得多。
const int kNotificationPayloadVersion = 1;

/// 每日通知在 payload 里的 kind 标记（它只需要「打开 App」）。
const String kNotificationKindDaily = 'daily';

/// 一次通知点击：从 payload 解出来的**纯数据**。
///
/// - [kind] 为空表示「每日通知」或「认不出的旧 payload」；
/// - [cityId] 是这条提醒所属城市（`WeatherChange.cityId`，即 `Location.id`）；
/// - [alertId]/[title] 只在官方预警时有值，用于在主屏数据里定位具体那条预警。
class NotificationTap {
  const NotificationTap({
    this.kind,
    this.cityId = '',
    this.alertId,
    this.title,
  });

  /// 突变类型；null = 每日通知 / 未知类型。
  final WeatherChangeKind? kind;

  /// 所属城市 id；空串表示「不限城市」。
  final String cityId;

  /// 官方预警 id（和风 `WeatherAlert.id`），非预警通知为 null。
  final String? alertId;

  /// 官方预警标题（用于 id 对不上时按标题兜底匹配）。
  final String? title;

  /// 是否是每日通知（每日通知点击只回主屏）。
  bool get isDaily => kind == null;

  /// 由一条突变构造 payload（data 层排程时调用）。
  ///
  /// 官方预警的 `dedupeKey` 约定是 `alert:<id>`（见 `s02_weather_change.dart`），
  /// 这里把它还原成 [alertId]，并顺手带上标题 `valueText`（判定层填的是
  /// 预警原文标题，例如「暴雨橙色预警」）。
  factory NotificationTap.forChange(WeatherChange change) {
    final String? dedupeKey = change.dedupeKey;
    final String? alertId =
        dedupeKey != null && dedupeKey.startsWith('alert:')
        ? dedupeKey.substring('alert:'.length)
        : null;
    return NotificationTap(
      kind: change.kind,
      cityId: change.cityId,
      alertId: (alertId != null && alertId.isNotEmpty) ? alertId : null,
      title: change.kind == WeatherChangeKind.officialAlert
          ? change.valueText
          : null,
    );
  }

  /// 每日重复通知的 payload：只标记来源，点击后回主屏。
  static const NotificationTap daily = NotificationTap();

  /// 序列化成**一行 JSON 字符串**（放进通知 payload）。
  ///
  /// 只写非空字段：payload 会被系统截断保护（Android 侧有长度上限），
  /// 少几十个字节没坏处，也便于人工排查。
  String encode() => jsonEncode(<String, Object?>{
    'v': kNotificationPayloadVersion,
    'kind': kind?.name ?? kNotificationKindDaily,
    if (cityId.isNotEmpty) 'cityId': cityId,
    if (alertId != null) 'alertId': alertId,
    if (title != null && title!.isNotEmpty) 'title': title,
  });

  /// 解码 payload。**任何脏数据都返回 null，绝不抛异常。**
  ///
  /// 返回 null 的三种情况：
  /// - payload 为空（旧版本排程没有 payload）；
  /// - 不是合法 JSON，或 JSON 不是对象；
  /// - `kind` 不是字符串（结构坏了）。
  ///
  /// 注意：`kind` 是字符串但**认不出**（旧版本/新版本多出来的类型）时
  /// 不算坏数据——返回一个 `kind == null` 的 tap，按「回主屏」处理。
  /// 用户点了通知总得进 App，不能因为一个枚举值不认识就什么都不做。
  static NotificationTap? tryDecode(String? raw) {
    if (raw == null) return null;
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;

    final Object? kindRaw = decoded['kind'];
    if (kindRaw != null && kindRaw is! String) return null;

    return NotificationTap(
      kind: _kindOf(kindRaw is String ? kindRaw : null),
      cityId: _stringOf(decoded['cityId']),
      alertId: _nullIfEmpty(_stringOf(decoded['alertId'])),
      title: _nullIfEmpty(_stringOf(decoded['title'])),
    );
  }

  /// 点击后该去哪个页面。
  NotificationDestination get destination =>
      kind == WeatherChangeKind.officialAlert
      ? NotificationDestination.alertDetail
      : NotificationDestination.home;

  /// 这条通知是否属于别的城市（payload 里有 cityId 且与当前城市不同）。
  ///
  /// 多城市场景下如果不先切城，用户会看到「杭州的暴雨预警」却停在厦门的主屏上，
  /// 而且预警详情根本定位不到（数据里没有那条）。
  bool belongsToOtherCity(String currentCityId) =>
      cityId.isNotEmpty && currentCityId.isNotEmpty && cityId != currentCityId;

  @override
  bool operator ==(Object other) =>
      other is NotificationTap &&
      other.kind == kind &&
      other.cityId == cityId &&
      other.alertId == alertId &&
      other.title == title;

  @override
  int get hashCode => Object.hash(kind, cityId, alertId, title);

  @override
  String toString() =>
      'NotificationTap(${kind?.name ?? kNotificationKindDaily}, '
      'city=$cityId${alertId == null ? '' : ', alert=$alertId'})';
}

/// 点击通知后该去哪个页面。
enum NotificationDestination {
  /// 主屏（每日通知 / 其余突变类型 / 定位不到具体预警时的兜底）。
  home,

  /// 预警详情页（官方预警，且能在当前数据里定位到那条预警）。
  alertDetail,
}

/// 一次点击的**导航决策**（纯数据，UI 只负责执行）。
class NotificationNavDecision {
  const NotificationNavDecision({
    required this.destination,
    this.alert,
    this.switchToCityId,
  });

  final NotificationDestination destination;

  /// 定位到的那条预警（[destination] 为 alertDetail 时非空）。
  final WeatherAlert? alert;

  /// 需要先切换到的城市 id（通知属于另一个城市且该城市在用户列表里）。
  ///
  /// 多城市场景下必须先切城：那条预警属于杭州，而用户当前停在厦门，
  /// 不切的话主屏上根本没有这条预警，用户会以为「点了没反应」。
  final String? switchToCityId;

  /// 只回主屏，什么都不用做。
  static const NotificationNavDecision home = NotificationNavDecision(
    destination: NotificationDestination.home,
  );

  bool get isHome => destination == NotificationDestination.home;

  @override
  bool operator ==(Object other) =>
      other is NotificationNavDecision &&
      other.destination == destination &&
      other.alert?.id == alert?.id &&
      other.switchToCityId == switchToCityId;

  @override
  int get hashCode => Object.hash(destination, alert?.id, switchToCityId);

  @override
  String toString() =>
      'NotificationNavDecision(${destination.name}'
      '${alert == null ? '' : ', alert=${alert!.id}'}'
      '${switchToCityId == null ? '' : ', switch=$switchToCityId'})';
}

/// 纯函数：由「点击 + 当前已有数据 + 城市列表」得出该跳哪一页。
///
/// 规则（与需求一致）：
/// 1. 每日通知 / 非官方预警类型 → 主屏；
/// 2. 官方预警且能定位到那条预警 → 预警详情；
/// 3. 官方预警但定位不到：
///    - 属于另一个城市且该城市在用户列表里 → 先切城，再回主屏
///      （切城会触发该城数据加载，加载完成后主屏预警条就在最上面）；
///    - 否则 → 主屏（**不**拿别的预警凑数）。
///
/// [availableCityIds] 传用户城市列表的 id 集合（判断能不能切过去）。
NotificationNavDecision decideNotificationNavigation({
  required NotificationTap tap,
  Iterable<WeatherAlert> alerts = const <WeatherAlert>[],
  String currentCityId = '',
  Set<String> availableCityIds = const <String>{},
}) {
  if (tap.destination != NotificationDestination.alertDetail) {
    return NotificationNavDecision.home;
  }
  final WeatherAlert? alert = resolveAlertForTap(tap, alerts);
  if (alert != null) {
    return NotificationNavDecision(
      destination: NotificationDestination.alertDetail,
      alert: alert,
    );
  }
  if (tap.belongsToOtherCity(currentCityId) &&
      availableCityIds.contains(tap.cityId)) {
    return NotificationNavDecision(
      destination: NotificationDestination.home,
      switchToCityId: tap.cityId,
    );
  }
  return NotificationNavDecision.home;
}

/// 在已有预警数据里定位 payload 指向的那条预警。
///
/// 匹配顺序：
/// 1. `alertId` 精确匹配（最可靠，预警 id 由数据源给出）；
/// 2. **只有 payload 里没有 id 时**才按标题兜底——后台轮询发出的通知可能
///    只带标题。有 id 却对不上，说明那条预警已经不在当前数据里了
///    （过期/换城/数据尚未刷新），此时按标题撞上另一条旧预警会让用户
///    点 A 看到 B，比回主屏更糟；
/// 3. 都匹配不上 → null，调用方回主屏（**绝不**拿「第一条预警」凑数）。
WeatherAlert? resolveAlertForTap(
  NotificationTap tap,
  Iterable<WeatherAlert> alerts,
) {
  if (tap.destination != NotificationDestination.alertDetail) return null;
  final String? alertId = tap.alertId;
  if (alertId != null && alertId.isNotEmpty) {
    for (final WeatherAlert alert in alerts) {
      if (alert.id == alertId) return alert;
    }
    return null;
  }
  final String? title = tap.title?.trim();
  if (title != null && title.isNotEmpty) {
    for (final WeatherAlert alert in alerts) {
      if (alert.title.trim() == title) return alert;
    }
  }
  return null;
}

/// 大小写/空白容忍的枚举名解析。
WeatherChangeKind? _kindOf(String? name) {
  if (name == null) return null;
  final String normalized = name.trim();
  if (normalized.isEmpty) return null;
  for (final WeatherChangeKind kind in WeatherChangeKind.values) {
    if (kind.name.toLowerCase() == normalized.toLowerCase()) return kind;
  }
  return null;
}

String _stringOf(Object? raw) => raw is String ? raw.trim() : '';

String? _nullIfEmpty(String value) => value.isEmpty ? null : value;
