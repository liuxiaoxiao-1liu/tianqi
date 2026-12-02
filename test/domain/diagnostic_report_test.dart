// P2-9 诊断包：内容够用，且不泄漏坐标/城市名/密钥。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/data/diagnostics/diagnostic_report.dart';

String _report({
  int cityCount = 3,
  int cacheEntryCount = 5,
  String? lastErrorKind,
  String? lastErrorMessage,
  List<String> degradedNotes = const <String>[],
}) => buildDiagnosticReport(
  appVersion: '1.2.0',
  builtAt: '2026-11-16',
  platform: 'android',
  osVersion: 'Android 16 (API 36)',
  now: 1794671100,
  cityCount: cityCount,
  cacheEntryCount: cacheEntryCount,
  cacheCapacity: 20,
  budgetToday: 12,
  budgetMaxPerDay: 520,
  budgetMonth: 40,
  refreshIntervalMinutes: 15,
  consentStatus: '已同意（含定位）',
  sceneBackground: true,
  forecastDays: 7,
  lastErrorKind: lastErrorKind,
  lastErrorMessage: lastErrorMessage,
  degradedNotes: degradedNotes,
);

void main() {
  test('包含排障需要的字段', () {
    final text = _report(lastErrorKind: 'offline', lastErrorMessage: 'timeout');

    expect(text, contains('晴岚天气 · 诊断包'));
    expect(text, contains('1.2.0'));
    expect(text, contains('android'));
    expect(text, contains('城市数量：3'));
    expect(text, contains('缓存条目：5 / 20'));
    expect(text, contains('今日请求：12 / 520'));
    expect(text, contains('本月请求：40'));
    expect(text, contains('offline：timeout'));
    expect(text, contains('本报告不含坐标'));
  });

  test('无错误时明确写「无」，不留空白让人猜', () {
    final text = _report();
    expect(text, contains('[最近错误]\n无'));
    expect(text, contains('[降级标记]\n无'));
  });

  test('降级标记会带出来', () {
    final text = _report(degradedNotes: const <String>['空气质量暂缺']);
    expect(text, contains('空气质量暂缺'));
  });

  test('不写坐标、城市名、API Key（隐私边界）', () {
    final text = _report();

    for (final forbidden in <String>['30.29', '120.16', 'geo:', '杭州', 'qweather_key']) {
      expect(
        text.toLowerCase(),
        isNot(contains(forbidden.toLowerCase())),
        reason: '诊断包里不能出现 $forbidden',
      );
    }
  });

  // ---------------------------------------------------------------------------
  // 1.8.0：通知与小组件两块「应用外面」的状态
  // ---------------------------------------------------------------------------
  group('通知诊断', () {
    test('全开 → 逐项写清楚', () {
      final String text = buildDiagnosticReport(
        appVersion: '1.8.0',
        builtAt: '2026-11-30',
        platform: 'android',
        osVersion: 'Android 16',
        now: 1794671100,
        cityCount: 1,
        cacheEntryCount: 1,
        cacheCapacity: 20,
        budgetToday: 1,
        budgetMaxPerDay: 520,
        budgetMonth: 1,
        refreshIntervalMinutes: 15,
        consentStatus: '已同意（含定位）',
        sceneBackground: true,
        forecastDays: 7,
        lastErrorKind: null,
        lastErrorMessage: null,
        degradedNotes: const <String>[],
        notification: const NotificationDiagnostics(
          systemEnabled: true,
          dailyEnabled: true,
          changeAlertsEnabled: true,
          workerRegistered: true,
        ),
      );
      expect(text, contains('[通知]'));
      expect(text, contains('系统通知：开'));
      expect(text, contains('后台任务：已注册'));
    });

    test('系统通知被关 + 渠道被降级 → 都要如实写出来', () {
      final String text = buildDiagnosticReport(
        appVersion: '1.8.0',
        builtAt: '2026-11-30',
        platform: 'android',
        osVersion: 'Android 16',
        now: 1794671100,
        cityCount: 1,
        cacheEntryCount: 1,
        cacheCapacity: 20,
        budgetToday: 1,
        budgetMaxPerDay: 520,
        budgetMonth: 1,
        refreshIntervalMinutes: 15,
        consentStatus: '已同意（含定位）',
        sceneBackground: true,
        forecastDays: 7,
        lastErrorKind: null,
        lastErrorMessage: null,
        degradedNotes: const <String>[],
        notification: const NotificationDiagnostics(
          systemEnabled: false,
          mutedChannelIds: <String>['change_alerts_v2'],
          dailyEnabled: true,
          changeAlertsEnabled: true,
          workerRegistered: false,
        ),
      );
      expect(text, contains('系统通知：关'));
      expect(text, contains('change_alerts_v2'));
      expect(text, contains('后台任务：未注册'));
    });

    test('不传通知模块时不写这一节（老调用方不受影响）', () {
      final String text = _report();
      expect(text, isNot(contains('[通知]')));
    });
  });

  group('小组件诊断', () {
    test('从未写入 → 明说', () {
      final String text = buildDiagnosticReport(
        appVersion: '1.8.0',
        builtAt: '2026-11-30',
        platform: 'android',
        osVersion: 'Android 16',
        now: 1794671100,
        cityCount: 1,
        cacheEntryCount: 1,
        cacheCapacity: 20,
        budgetToday: 1,
        budgetMaxPerDay: 520,
        budgetMonth: 1,
        refreshIntervalMinutes: 15,
        consentStatus: '已同意（含定位）',
        sceneBackground: true,
        forecastDays: 7,
        lastErrorKind: null,
        lastErrorMessage: null,
        degradedNotes: const <String>[],
        widget: const WidgetDiagnostics(),
      );
      expect(text, contains('[桌面小组件]'));
      expect(text, contains('实例：无'));
      expect(text, contains('从未写入'));
    });

    test('有写入 → 给出距今多少分钟（这是判断「后台到底跑没跑」的唯一证据）', () {
      // now = 1794671100s；写入比它早 45 分钟。
      final int wroteAtMillis = (1794671100 - 45 * 60) * 1000;
      final String text = buildDiagnosticReport(
        appVersion: '1.8.0',
        builtAt: '2026-11-30',
        platform: 'android',
        osVersion: 'Android 16',
        now: 1794671100,
        cityCount: 1,
        cacheEntryCount: 1,
        cacheCapacity: 20,
        budgetToday: 1,
        budgetMaxPerDay: 520,
        budgetMonth: 1,
        refreshIntervalMinutes: 15,
        consentStatus: '已同意（含定位）',
        sceneBackground: true,
        forecastDays: 7,
        lastErrorKind: null,
        lastErrorMessage: null,
        degradedNotes: const <String>[],
        widget: WidgetDiagnostics(
          lastWriteAtMillis: wroteAtMillis,
          hasWidgets: true,
        ),
      );
      expect(text, contains('实例：有'));
      expect(text, contains('距今 45 分钟'));
    });
  });
}
