import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/units.dart';

import '../domain/models/settings.dart';
import '../data/settings/settings_store.dart';
import 'providers.dart';

/// 设置状态（单位、刷新间隔、预算、默认城市）。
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

  Future<void> setMonthlyBudget(double yuan) =>
      update(state.copyWith(monthlyBudgetYuan: yuan));

  Future<void> setReduceMotion(bool value) =>
      update(state.copyWith(reduceMotion: value));

  Future<void> setShowRealtimeAqi(bool value) =>
      update(state.copyWith(showRealtimeAqi: value));

  Future<void> setSceneBackground(bool value) =>
      update(state.copyWith(sceneBackground: value));
}
