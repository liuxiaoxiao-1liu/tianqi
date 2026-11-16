// P2-2：每日通知文案是纯函数，重点验证「正常内容 / 中性兜底 / 不含坐标」。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/notifications/daily_summary.dart';

void main() {
  test('正常内容：标题固定，正文是「城市 温度 天气，高 / 低」', () {
    final DailySummary summary = buildDailySummary(
      cityName: '杭州',
      tempLabel: '16°C',
      conditionLabel: '阴',
      highLowLabel: '20°C / 10°C',
    );

    expect(summary.title, '晴岚天气 · 今日');
    expect(summary.body, '杭州 16°C 阴，20°C / 10°C');
  });

  test('数据缺失 → 中性兜底「打开应用查看今日天气」', () {
    final List<DailySummary> summaries = <DailySummary>[
      buildDailySummary(
        cityName: '',
        tempLabel: '',
        conditionLabel: '',
        highLowLabel: '',
      ),
      // 城市缺失
      buildDailySummary(
        cityName: '',
        tempLabel: '16°C',
        conditionLabel: '阴',
        highLowLabel: '20°C / 10°C',
      ),
      // 温度缺失
      buildDailySummary(
        cityName: '杭州',
        tempLabel: '',
        conditionLabel: '阴',
        highLowLabel: '20°C / 10°C',
      ),
      // 天气缺失
      buildDailySummary(
        cityName: '杭州',
        tempLabel: '16°C',
        conditionLabel: '  ',
        highLowLabel: '20°C / 10°C',
      ),
    ];

    for (final DailySummary summary in summaries) {
      expect(summary.title, '晴岚天气 · 今日');
      expect(summary.body, '打开应用查看今日天气');
    }
  });

  test('只有高低温缺失时仍展示城市/温度/天气（不整条降级）', () {
    final DailySummary summary = buildDailySummary(
      cityName: '杭州',
      tempLabel: '16°C',
      conditionLabel: '阴',
      highLowLabel: '',
    );

    expect(summary.body, '杭州 16°C 阴');
  });

  test('正文与标题绝不含坐标片段', () {
    final DailySummary summary = buildDailySummary(
      cityName: '杭州',
      tempLabel: '16°C',
      conditionLabel: '阴',
      highLowLabel: '20°C / 10°C',
    );

    // 杭州常见坐标与 geo 缓存键形式；通知会出现在锁屏，绝不能让这些泄漏。
    const List<String> forbidden = <String>[
      '30.29',
      '30.294',
      '120.16',
      '120.164',
      'geo:',
      'lat',
      'lon',
    ];
    for (final String fragment in forbidden) {
      expect(summary.title, isNot(contains(fragment)));
      expect(summary.body, isNot(contains(fragment)));
    }
  });

  test('value equality（便于状态层比较）', () {
    const DailySummary a = DailySummary(title: 't', body: 'b');
    const DailySummary b = DailySummary(title: 't', body: 'b');
    expect(a, b);
    expect(a.hashCode, b.hashCode);
  });
}
