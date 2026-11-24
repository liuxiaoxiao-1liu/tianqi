import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/units.dart';

import '../domain/models/settings.dart';
import '../domain/policy/s02_weather_change.dart';
import '../data/settings/settings_store.dart';
import 'providers.dart';

/// 设置状态（单位、刷新间隔、默认城市）。
class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    Future.microtask(_load);
    return const AppSettings();
  }

  SettingsStore get _store => ref.read(settingsStoreProvider);

  Future<void> _load() async {
    final loaded = await _store.read();
    state = loaded;
  }

  Future<void> update(AppSettings next) async {
    state = next;
    await _store.write(next);
  }

  Future<void> setUnits(UnitSet units) => update(state.copyWith(units: units));

  Future<void> setRefreshIntervalMinutes(int minutes) =>
      update(state.copyWith(refreshIntervalMinutes: minutes));

  Future<void> setReduceMotion(bool value) =>
      update(state.copyWith(reduceMotion: value));

  Future<void> setSceneBackground(bool value) =>
      update(state.copyWith(sceneBackground: value));

  // ---------------- S-4 天气突变提醒 ----------------

  /// 突变提醒总开关。关闭后不排任何突变闹钟（调度侧自己判断）。
  Future<void> setChangeAlertsEnabled(bool value) =>
      update(state.copyWith(changeAlertsEnabled: value));

  /// 突变判定敏感度（保守/标准/灵敏）。
  Future<void> setAlertSensitivity(AlertSensitivity value) =>
      update(state.copyWith(alertSensitivity: value));

  /// 单类型开关。[disabledChangeKinds] 存的是「被关掉」的类型，
  /// 所以 [enabled] 为 false 时加入、true 时移除。
  ///
  /// 只增删这一个 key，其余保持原样：设置里其他类型的状态不能被这次切换顺带改掉。
  Future<void> toggleChangeKind(
    WeatherChangeKind kind, {
    required bool enabled,
  }) => setChangeKinds(<WeatherChangeKind>[kind], enabled: enabled);

  /// 一组类型一次性开/关（UI 的「降雨」「温度变化」分组开关用）。
  ///
  /// 比逐个调 [toggleChangeKind] 好：设置只写一次盘，开关也不会因为中间态闪一下。
  Future<void> setChangeKinds(
    Iterable<WeatherChangeKind> kinds, {
    required bool enabled,
  }) {
    final next = Set<WeatherChangeKind>.of(state.disabledChangeKinds);
    if (enabled) {
      next.removeAll(kinds);
    } else {
      next.addAll(kinds);
    }
    return update(state.copyWith(disabledChangeKinds: next));
  }
}
