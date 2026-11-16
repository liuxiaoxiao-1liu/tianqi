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
  monthlyBudgetYuan: 200,
  costFactor: 1,
  consentStatus: '已同意（含定位）',
  aqiMode: '24h 国标',
  sceneBackground: true,
  forecastDays: 15,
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
    expect(text, contains('成本降频倍数：×1.0'));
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
}
