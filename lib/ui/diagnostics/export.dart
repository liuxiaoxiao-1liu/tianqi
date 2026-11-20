import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api/qweather_api.dart';
import '../../data/diagnostics/diagnostic_report.dart';
import '../../domain/cache_policy/c06_lru.dart';
import '../../domain/models/legal_consent.dart';
import '../changelog.dart';
import '../strings.dart';
import '../../state/providers.dart';

/// 采集运行时信息并拼成诊断包（P2-9）。
///
/// 放在 ui 层：需要把状态翻译成中文文案，而 state 层不能 import ui（E-08）。
///
/// 只读、无副作用；不触碰缓存内容与坐标。
Future<String> buildDiagnostics(WidgetRef ref) async {
  final now = ref.read(clockProvider).now();
  final repo = ref.read(repositoryProvider);
  final settings = ref.read(settingsProvider);
  final cityState = ref.read(cityListProvider);
  final weather = ref.read(weatherStateProvider);
  final cost = ref.read(costProvider);
  final consent = ref.read(consentProvider);

  return buildDiagnosticReport(
    appVersion: UiStrings.appVersion,
    // 发版日期：取应用内更新日志首条（最新版本）的日期，避免手写日期变旧。
    builtAt: kChangelog.first.date,
    platform: Platform.operatingSystem,
    osVersion: Platform.operatingSystemVersion,
    now: now,
    cityCount: cityState.records.length,
    cacheEntryCount: await repo.cachedEntryCount(),
    cacheCapacity: kMainCacheCapacity,
    budgetToday: repo.budget.todayCount,
    budgetMaxPerDay: repo.budget.maxPerDay,
    budgetMonth: repo.budget.monthCount,
    refreshIntervalMinutes: settings.refreshIntervalMinutes,
    monthlyBudgetYuan: settings.monthlyBudgetYuan,
    costFactor: cost.intervalMultiplier,
    consentStatus: _consentLabel(consent.status),
    aqiMode: settings.showRealtimeAqi ? '24h 国标 + 实时 1h' : '24h 国标',
    sceneBackground: settings.sceneBackground,
    forecastDays: QWeatherApi.forecastDays,
    lastErrorKind: weather.error?.kind.name,
    lastErrorMessage: weather.error?.message,
    degradedNotes: weather.view?.degradedNotes ?? const <String>[],
  );
}

String _consentLabel(ConsentStatus status) => switch (status) {
  ConsentStatus.full => '已同意（含定位）',
  ConsentStatus.browseOnly => '仅浏览（不定位）',
  ConsentStatus.undecided => '未选择',
};
