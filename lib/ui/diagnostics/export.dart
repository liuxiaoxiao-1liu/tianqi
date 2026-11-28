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
  final consent = ref.read(consentProvider);

  // 1.5.0：把错误记录与后台权限状态一并带上——这两项是排查「杀后台后收不到
  // 提醒」时唯一能说明问题的证据，而它们都不含坐标/城市名。
  final errorLog = ref.read(errorLogProvider);
  await errorLog.load();
  final background = await ref.read(backgroundLimitSourceProvider).status();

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
    consentStatus: _consentLabel(consent.status),
    sceneBackground: settings.sceneBackground,
    forecastDays: QWeatherApi.forecastDays,
    lastErrorKind: weather.error?.kind.name,
    lastErrorMessage: weather.error?.message,
    degradedNotes: weather.view?.degradedNotes ?? const <String>[],
    errorLogLines: errorLog.records.map((r) => r.formatLine()).toList(),
    backgroundHealthy: background.isHealthy,
    backgroundManufacturer: background.manufacturer,
  );
}

String _consentLabel(ConsentStatus status) => switch (status) {
  ConsentStatus.full => '已同意（含定位）',
  ConsentStatus.browseOnly => '仅浏览（不定位）',
  ConsentStatus.undecided => '未选择',
};
