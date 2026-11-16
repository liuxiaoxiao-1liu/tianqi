import 'dart:convert';

import '../cache/key_value_store.dart';

/// 每日通知设置的持久化（P2-2）。
///
/// key 固定 `notify:daily`，值是一行 JSON：`{"enabled":false,"hour":7,"minute":30}`。
/// 默认关闭、时间固定 07:30；读取到损坏 JSON 时回到默认值而不是抛错。
class NotificationStore {
  NotificationStore(this.store);

  final KeyValueStore store;

  static const String key = 'notify:daily';
  static const int defaultHour = 7;
  static const int defaultMinute = 30;

  Future<DailyNotificationSettings> read() async {
    final String? raw = await store.getString(key);
    if (raw == null || raw.isEmpty) return const DailyNotificationSettings();
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const DailyNotificationSettings();
      }
      return DailyNotificationSettings(
        enabled: decoded['enabled'] as bool? ?? false,
        hour: _clamp((decoded['hour'] as num?)?.toInt(), 0, 23, defaultHour),
        minute: _clamp(
          (decoded['minute'] as num?)?.toInt(),
          0,
          59,
          defaultMinute,
        ),
      );
    } catch (_) {
      return const DailyNotificationSettings();
    }
  }

  Future<void> write(DailyNotificationSettings settings) =>
      store.setString(key, jsonEncode(settings.toJson()));

  static int _clamp(int? value, int min, int max, int fallback) {
    if (value == null) return fallback;
    if (value < min) return min;
    if (value > max) return max;
    return value;
  }
}

/// 每日通知的开关与时间（默认关闭 / 07:30）。
class DailyNotificationSettings {
  const DailyNotificationSettings({
    this.enabled = false,
    this.hour = NotificationStore.defaultHour,
    this.minute = NotificationStore.defaultMinute,
  });

  final bool enabled;
  final int hour;
  final int minute;

  DailyNotificationSettings copyWith({
    bool? enabled,
    int? hour,
    int? minute,
  }) => DailyNotificationSettings(
    enabled: enabled ?? this.enabled,
    hour: hour ?? this.hour,
    minute: minute ?? this.minute,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'enabled': enabled,
    'hour': hour,
    'minute': minute,
  };

  @override
  bool operator ==(Object other) =>
      other is DailyNotificationSettings &&
      other.enabled == enabled &&
      other.hour == hour &&
      other.minute == minute;

  @override
  int get hashCode => Object.hash(enabled, hour, minute);
}
