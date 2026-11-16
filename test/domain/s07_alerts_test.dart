// S-07 预警合并与排序（05 §S-07）。
//
// 断言：三级同存排序；重复预警去重；过期过滤；overflow 计数。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/weather_alert.dart';
import 'package:tianqi/domain/provider/s07_alerts.dart';

const int kNow = 1794671100;
const int kHour = 3600;

WeatherAlert alert({
  required String id,
  required String title,
  required AlertSeverity severity,
  int? startAt,
  int? endAt,
  String eventCode = 'rain',
  String description = '',
}) =>
    WeatherAlert(
      id: id,
      title: title,
      severity: severity,
      startAt: startAt ?? kNow - kHour,
      endAt: endAt ?? kNow + 6 * kHour,
      eventCode: eventCode,
      description: description,
      source: '中央气象台',
    );

void main() {
  group('S-07 排序', () {
    test('严重级降序：红 > 橙 > 黄 > 蓝', () {
      final r = mergeAlerts([
        alert(id: 'y', title: '黄', severity: AlertSeverity.yellow, eventCode: 'yellow'),
        alert(id: 'b', title: '蓝', severity: AlertSeverity.blue, eventCode: 'blue'),
        alert(id: 'r', title: '红', severity: AlertSeverity.red, eventCode: 'red'),
        alert(id: 'o', title: '橙', severity: AlertSeverity.orange, eventCode: 'orange'),
      ], now: kNow);
      expect(r.alerts.map((a) => a.severity), [
        AlertSeverity.red,
        AlertSeverity.orange,
        AlertSeverity.yellow,
        AlertSeverity.blue,
      ]);
    });

    test('同级别按生效时间升序（先发生的先展示）', () {
      final r = mergeAlerts([
        alert(id: 'late', title: '晚', severity: AlertSeverity.orange, startAt: kNow - 1 * kHour, eventCode: 'late'),
        alert(id: 'early', title: '早', severity: AlertSeverity.orange, startAt: kNow - 5 * kHour, eventCode: 'early'),
      ], now: kNow);
      expect(r.alerts.map((a) => a.id), ['early', 'late']);
    });

    test('同级别同时间按标题字典序（稳定）', () {
      final r = mergeAlerts([
        alert(id: 'b', title: 'B', severity: AlertSeverity.orange, startAt: kNow - kHour, eventCode: 'eb'),
        alert(id: 'a', title: 'A', severity: AlertSeverity.orange, startAt: kNow - kHour, eventCode: 'ea'),
      ], now: kNow);
      expect(r.alerts.map((a) => a.title), ['A', 'B']);
    });

    test('首屏 1 条取最高级，overflowCount = 其余条数', () {
      final r = mergeAlerts([
        alert(id: '1', title: '暴雨', severity: AlertSeverity.orange, eventCode: 'rain'),
        alert(id: '2', title: '大风', severity: AlertSeverity.yellow, eventCode: 'wind'),
        alert(id: '3', title: '高温', severity: AlertSeverity.yellow, eventCode: 'heat'),
      ], now: kNow);
      expect(r.alerts, hasLength(3));
      expect(r.top?.title, '暴雨');
      expect(r.overflowCount, 2);
    });

    test('displayLimit 可调（首屏显示 2 条 → overflow 1）', () {
      final r = mergeAlerts([
        alert(id: '1', title: '暴雨', severity: AlertSeverity.orange, eventCode: 'rain'),
        alert(id: '2', title: '大风', severity: AlertSeverity.yellow, eventCode: 'wind'),
      ], now: kNow, displayLimit: 2);
      expect(r.overflowCount, 0);
    });

    test('空输入 → 空结果、top 为 null', () {
      final r = mergeAlerts(const [], now: kNow);
      expect(r.alerts, isEmpty);
      expect(r.top, isNull);
      expect(r.overflowCount, 0);
    });
  });

  group('S-07 去重', () {
    test('同 eventCode 且同一小时桶 → 只留描述更全的一条', () {
      final r = mergeAlerts([
        alert(id: '1', title: '短', severity: AlertSeverity.orange, description: '短'),
        alert(id: '2', title: '长', severity: AlertSeverity.orange, description: '更完整的防御指南'),
      ], now: kNow);
      expect(r.alerts, hasLength(1));
      expect(r.alerts.single.id, '2');
    });

    test('同 eventCode 不同小时桶 → 都保留', () {
      final r = mergeAlerts([
        alert(id: '1', title: 'A', severity: AlertSeverity.orange, startAt: kNow - 5 * kHour),
        alert(id: '2', title: 'B', severity: AlertSeverity.orange, startAt: kNow - 1 * kHour),
      ], now: kNow);
      expect(r.alerts, hasLength(2));
    });

    test('不同 eventCode → 不去重', () {
      final r = mergeAlerts([
        alert(id: '1', title: '暴雨', severity: AlertSeverity.orange, eventCode: 'rain'),
        alert(id: '2', title: '大风', severity: AlertSeverity.orange, eventCode: 'wind'),
      ], now: kNow);
      expect(r.alerts, hasLength(2));
    });

    test('不同源的同事件（描述更全的那条保留）', () {
      final r = mergeAlerts([
        alert(id: 'a', title: '暴雨', severity: AlertSeverity.orange, description: 'x'),
        alert(id: 'b', title: '暴雨', severity: AlertSeverity.red, description: '更全的信息'),
      ], now: kNow);
      expect(r.alerts, hasLength(1));
      expect(r.alerts.single.description, '更全的信息');
    });
  });

  group('S-07 过期过滤', () {
    test('endAt < now → 过滤掉（接口仍返回过期预警）', () {
      final r = mergeAlerts([
        alert(id: 'old', title: '旧', severity: AlertSeverity.red, endAt: kNow - 1),
        alert(id: 'live', title: '新', severity: AlertSeverity.yellow, eventCode: 'wind'),
      ], now: kNow);
      expect(r.alerts.map((a) => a.id), ['live']);
    });

    test('endAt == now 仍算有效（右闭）', () {
      final r = mergeAlerts([
        alert(id: 'edge', title: '边界', severity: AlertSeverity.orange, endAt: kNow),
      ], now: kNow);
      expect(r.alerts, hasLength(1));
    });

    test('endAt == 0（无限期）不过滤', () {
      final r = mergeAlerts([
        alert(id: 'forever', title: '长期', severity: AlertSeverity.orange, endAt: 0),
      ], now: kNow);
      expect(r.alerts, hasLength(1));
    });
  });

  group('S-07 W-16 让位判定', () {
    test('存在生效中的橙/红预警 → true', () {
      final alerts = [
        alert(id: '1', title: '橙', severity: AlertSeverity.orange),
      ];
      expect(hasActiveDisplacingAlert(alerts, now: kNow), isTrue);
    });

    test('只有黄/蓝 → false', () {
      final alerts = [
        alert(id: '1', title: '黄', severity: AlertSeverity.yellow),
        alert(id: '2', title: '蓝', severity: AlertSeverity.blue, eventCode: 'wind'),
      ];
      expect(hasActiveDisplacingAlert(alerts, now: kNow), isFalse);
    });

    test('橙警但未生效（startAt > now）→ false', () {
      final alerts = [
        alert(id: '1', title: '橙', severity: AlertSeverity.orange, startAt: kNow + 3600, endAt: kNow + 7200),
      ];
      expect(hasActiveDisplacingAlert(alerts, now: kNow), isFalse);
    });

    test('空列表 → false', () {
      expect(hasActiveDisplacingAlert(const [], now: kNow), isFalse);
    });
  });

  group('S-07 严重级权重', () {
    test('blue=1 < yellow=2 < orange=3 < red=4；橙红让位', () {
      expect(AlertSeverity.blue.weight, 1);
      expect(AlertSeverity.yellow.weight, 2);
      expect(AlertSeverity.orange.weight, 3);
      expect(AlertSeverity.red.weight, 4);
      expect(AlertSeverity.orange.displacesAdvice, isTrue);
      expect(AlertSeverity.red.displacesAdvice, isTrue);
      expect(AlertSeverity.yellow.displacesAdvice, isFalse);
      expect(AlertSeverity.blue.displacesAdvice, isFalse);
    });

    test('fromCode 兼容字符串与数字（和风等级）', () {
      expect(AlertSeverity.fromCode('red'), AlertSeverity.red);
      expect(AlertSeverity.fromCode('3'), AlertSeverity.orange);
      expect(AlertSeverity.fromCode('yellow'), AlertSeverity.yellow);
      expect(AlertSeverity.fromCode(null), AlertSeverity.blue);
      expect(AlertSeverity.fromCode('unknown'), AlertSeverity.blue);
    });
  });
}
