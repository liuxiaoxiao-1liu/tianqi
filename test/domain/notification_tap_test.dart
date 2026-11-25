// S-5 通知 payload 编解码 + 导航决策（纯函数）。
//
// 这一层最容易出的错不是「能不能编出来」，而是三件事：
// ① 老版本排程的通知没有 payload / payload 被改坏 → 解码必须**不抛异常**；
// ② 认不出的 kind（新版本多出来的类型）不能当成坏数据丢掉——用户点了通知
//    总得进 App，退回主屏即可；
// ③ 官方预警定位不到时不能拿「第一条预警」凑数（那会让用户点 A 看 B）。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/weather_alert.dart';
import 'package:tianqi/domain/notifications/notification_tap.dart';
import 'package:tianqi/domain/policy/s02_weather_change.dart';

WeatherChange _change({
  WeatherChangeKind kind = WeatherChangeKind.rainStarting,
  String cityId = 'geo:30.294,120.164',
  String? dedupeKey,
  String? valueText = '约 30 分钟后',
}) => WeatherChange(
  kind: kind,
  severity: WeatherChangeSeverity.warning,
  atEpoch: 1795536000,
  titleKey: 'changeRainStartingTitle',
  bodyKey: 'changeRainStartingBody',
  valueText: valueText,
  dedupeKey: dedupeKey,
  cityId: cityId,
);

WeatherAlert _alert({
  String id = 'alert-1',
  String title = '暴雨橙色预警',
  AlertSeverity severity = AlertSeverity.orange,
}) => WeatherAlert(
  id: id,
  title: title,
  severity: severity,
  startAt: 1795536000,
  endAt: 1795536000 + 6 * 3600,
  source: '杭州市气象台',
  description: '预计未来 6 小时降雨量将达 50 毫米以上。',
  issuedAt: 1795536000,
);

void main() {
  group('payload 往返', () {
    test('普通突变：kind + cityId 编解码一致', () {
      final WeatherChange change = _change();
      final String payload = NotificationTap.forChange(change).encode();
      final NotificationTap? decoded = NotificationTap.tryDecode(payload);

      expect(decoded, isNotNull);
      expect(decoded!.kind, WeatherChangeKind.rainStarting);
      expect(decoded.cityId, change.cityId);
      expect(decoded.alertId, isNull);
      expect(decoded.isDaily, isFalse);
      expect(decoded.destination, NotificationDestination.home);
    });

    test('官方预警：从 dedupeKey 还原 alertId，并带上标题', () {
      final WeatherChange change = _change(
        kind: WeatherChangeKind.officialAlert,
        dedupeKey: 'alert:abc123',
        valueText: '暴雨红色预警',
      );
      final NotificationTap decoded = NotificationTap.tryDecode(
        NotificationTap.forChange(change).encode(),
      )!;

      expect(decoded.kind, WeatherChangeKind.officialAlert);
      expect(decoded.alertId, 'abc123');
      expect(decoded.title, '暴雨红色预警');
      expect(decoded.destination, NotificationDestination.alertDetail);
    });

    test('全部 8 种 kind 都能往返（新增类型忘了改解码端会在这里红）', () {
      for (final WeatherChangeKind kind in WeatherChangeKind.values) {
        final NotificationTap? decoded = NotificationTap.tryDecode(
          NotificationTap.forChange(_change(kind: kind)).encode(),
        );
        expect(decoded?.kind, kind, reason: 'kind ${kind.name} 往返失败');
      }
    });

    test('空 cityId 不写进 payload（省体积），解出来是空串', () {
      final String payload = NotificationTap.forChange(
        _change(cityId: ''),
      ).encode();
      expect(payload, isNot(contains('cityId')));
      expect(NotificationTap.tryDecode(payload)!.cityId, '');
    });

    test('每日通知：标记 daily，解码后 kind 为 null', () {
      final NotificationTap? decoded = NotificationTap.tryDecode(
        NotificationTap.daily.encode(),
      );
      expect(decoded, isNotNull);
      expect(decoded!.isDaily, isTrue);
      expect(decoded.destination, NotificationDestination.home);
    });

    test('相等性：同内容往返后 == 原值（便于测试断言）', () {
      final WeatherChange change = _change();
      expect(
        NotificationTap.tryDecode(NotificationTap.forChange(change).encode()),
        NotificationTap.forChange(change),
      );
    });
  });

  group('坏 payload 一律不崩', () {
    test('null / 空串 / 全空白 → null', () {
      expect(NotificationTap.tryDecode(null), isNull);
      expect(NotificationTap.tryDecode(''), isNull);
      expect(NotificationTap.tryDecode('   '), isNull);
    });

    test('非法 JSON → null（旧版本/第三方改写过的 payload）', () {
      expect(NotificationTap.tryDecode('not json'), isNull);
      expect(NotificationTap.tryDecode('{"kind":'), isNull);
      expect(NotificationTap.tryDecode('[1,2,3]'), isNull);
      expect(NotificationTap.tryDecode('"just a string"'), isNull);
    });

    test('kind 不是字符串 → null（结构坏了，不猜）', () {
      expect(NotificationTap.tryDecode('{"kind":123}'), isNull);
      expect(NotificationTap.tryDecode('{"kind":{"a":1}}'), isNull);
    });

    test('未知 kind → 不抛、按「回主屏」处理', () {
      final NotificationTap? decoded = NotificationTap.tryDecode(
        '{"v":1,"kind":"hailStorm","cityId":"x"}',
      );
      expect(decoded, isNotNull);
      expect(decoded!.kind, isNull);
      expect(decoded.destination, NotificationDestination.home);
      // cityId 仍然保留：不影响后续任何事，但也不该丢。
      expect(decoded.cityId, 'x');
    });

    test('缺字段 → 用默认值而不是抛', () {
      final NotificationTap decoded = NotificationTap.tryDecode('{}')!;
      expect(decoded.kind, isNull);
      expect(decoded.cityId, '');
      expect(decoded.alertId, isNull);
      expect(decoded.title, isNull);
    });

    test('未来版本多出来的字段被忽略（前向兼容）', () {
      final NotificationTap decoded = NotificationTap.tryDecode(
        '{"v":9,"kind":"strongWind","cityId":"c1","futureField":[1,2]}',
      )!;
      expect(decoded.kind, WeatherChangeKind.strongWind);
      expect(decoded.cityId, 'c1');
    });
  });

  group('预警定位', () {
    test('按 alertId 命中', () {
      final NotificationTap tap = NotificationTap(
        kind: WeatherChangeKind.officialAlert,
        alertId: 'alert-2',
        title: '标题对不上也无所谓',
      );
      final WeatherAlert? hit = resolveAlertForTap(tap, <WeatherAlert>[
        _alert(id: 'alert-1', title: '暴雨黄色预警'),
        _alert(id: 'alert-2', title: '大风蓝色预警'),
      ]);
      expect(hit?.id, 'alert-2');
    });

    test('没有 alertId 时按标题兜底（后台轮询发的通知就这样）', () {
      final NotificationTap tap = NotificationTap(
        kind: WeatherChangeKind.officialAlert,
        title: '大风蓝色预警',
      );
      final WeatherAlert? hit = resolveAlertForTap(tap, <WeatherAlert>[
        _alert(id: 'alert-1', title: '暴雨黄色预警'),
        _alert(id: 'alert-2', title: '大风蓝色预警'),
      ]);
      expect(hit?.id, 'alert-2');
    });

    test('都匹配不上 → null，绝不拿第一条凑数', () {
      final NotificationTap tap = NotificationTap(
        kind: WeatherChangeKind.officialAlert,
        alertId: 'gone',
        title: '已经不存在的预警',
      );
      expect(resolveAlertForTap(tap, <WeatherAlert>[_alert()]), isNull);
    });

    test('非官方预警不定位预警（即使标题能撞上）', () {
      final NotificationTap tap = NotificationTap(
        kind: WeatherChangeKind.rainStarting,
        title: '暴雨橙色预警',
      );
      expect(resolveAlertForTap(tap, <WeatherAlert>[_alert()]), isNull);
    });
  });

  group('导航决策', () {
    test('officialAlert 且能定位 → 预警详情', () {
      final NotificationNavDecision d = decideNotificationNavigation(
        tap: NotificationTap(
          kind: WeatherChangeKind.officialAlert,
          alertId: 'alert-1',
        ),
        alerts: <WeatherAlert>[_alert(id: 'alert-1')],
      );
      expect(d.destination, NotificationDestination.alertDetail);
      expect(d.alert?.id, 'alert-1');
      expect(d.switchToCityId, isNull);
      expect(d.isHome, isFalse);
    });

    test('officialAlert 但定位不到 → 主屏', () {
      final NotificationNavDecision d = decideNotificationNavigation(
        tap: NotificationTap(
          kind: WeatherChangeKind.officialAlert,
          alertId: 'missing',
        ),
        alerts: <WeatherAlert>[_alert(id: 'alert-1')],
      );
      expect(d.destination, NotificationDestination.home);
      expect(d.alert, isNull);
    });

    test('其余 7 种类型 → 主屏（即使同时存在预警数据）', () {
      for (final WeatherChangeKind kind in WeatherChangeKind.values) {
        if (kind == WeatherChangeKind.officialAlert) continue;
        final NotificationNavDecision d = decideNotificationNavigation(
          tap: NotificationTap(kind: kind, cityId: 'c1'),
          alerts: <WeatherAlert>[_alert(id: 'alert-1')],
          currentCityId: 'c1',
        );
        expect(
          d.destination,
          NotificationDestination.home,
          reason: 'kind ${kind.name} 不该跳详情页',
        );
        expect(d.alert, isNull);
      }
    });

    test('每日通知 → 主屏', () {
      expect(
        decideNotificationNavigation(tap: NotificationTap.daily).destination,
        NotificationDestination.home,
      );
    });

    test('预警属于别的城市且在列表里 → 先切城再回主屏', () {
      final NotificationNavDecision d = decideNotificationNavigation(
        tap: NotificationTap(
          kind: WeatherChangeKind.officialAlert,
          alertId: 'alert-9',
          cityId: 'cityB',
        ),
        alerts: <WeatherAlert>[], // 当前城市数据里当然没有别的城市的预警
        currentCityId: 'cityA',
        availableCityIds: <String>{'cityA', 'cityB'},
      );
      expect(d.destination, NotificationDestination.home);
      expect(d.switchToCityId, 'cityB');
    });

    test('预警属于别的城市但不在列表里 → 只回主屏，不乱切', () {
      final NotificationNavDecision d = decideNotificationNavigation(
        tap: NotificationTap(
          kind: WeatherChangeKind.officialAlert,
          alertId: 'alert-9',
          cityId: 'deleted-city',
        ),
        currentCityId: 'cityA',
        availableCityIds: <String>{'cityA'},
      );
      expect(d.destination, NotificationDestination.home);
      expect(d.switchToCityId, isNull);
    });

    test('能定位到预警时不切城（哪怕 payload 的 cityId 与当前不同）', () {
      final NotificationNavDecision d = decideNotificationNavigation(
        tap: NotificationTap(
          kind: WeatherChangeKind.officialAlert,
          alertId: 'alert-1',
          cityId: 'cityB',
        ),
        alerts: <WeatherAlert>[_alert(id: 'alert-1')],
        currentCityId: 'cityA',
        availableCityIds: <String>{'cityA', 'cityB'},
      );
      expect(d.destination, NotificationDestination.alertDetail);
      expect(d.switchToCityId, isNull);
    });
  });
}
