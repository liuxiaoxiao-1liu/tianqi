// S-6 后台轮询官方预警的纯函数测试。
//
// 后台 isolate 里的平台调用（WorkManager / 通知通道）没法在单测里跑，
// 所以「开关判断 / 新旧比对 / seenIds 增删 / 该不该打扰」全部抽成纯函数，
// 在这里按边界逐条钉死。所有时刻显式传入，不读系统时钟。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/settings.dart';
import 'package:tianqi/domain/models/weather_alert.dart';
import 'package:tianqi/domain/notifications/alert_poll.dart';
import 'package:tianqi/domain/policy/s02_weather_change.dart';

/// 基准时刻：2026-11-25T00:00+08:00 = 2026-11-24T16:00Z。
const int kNow = 1795536000;

WeatherAlert _alert({
  required String id,
  AlertSeverity severity = AlertSeverity.yellow,
  String title = '暴雨黄色预警',
  int? startAt,
  int? endAt,
  int? issuedAt,
}) => WeatherAlert(
  id: id,
  title: title,
  severity: severity,
  startAt: startAt ?? kNow - 60,
  endAt: endAt ?? kNow + 6 * 3600,
  issuedAt: issuedAt,
);

void main() {
  group('开关判断：两个开关都要尊重', () {
    test('默认设置（总开 / 预警类未关）→ 应当轮询', () {
      expect(shouldPollOfficialAlerts(const AppSettings()), isTrue);
      expect(
        alertPollRegistrationFor(const AppSettings()),
        AlertPollRegistration.register,
      );
    });

    test('总开关关闭且无小组件 → 不轮询、取消注册', () {
      const AppSettings settings = AppSettings(changeAlertsEnabled: false);
      expect(shouldPollOfficialAlerts(settings), isFalse);
      expect(
        alertPollRegistrationFor(settings),
        AlertPollRegistration.cancel,
      );
    });

    test('总开关开着但「灾害预警」类被关、无小组件 → 取消注册', () {
      const AppSettings settings = AppSettings(
        disabledChangeKinds: <WeatherChangeKind>{
          WeatherChangeKind.officialAlert,
        },
      );
      expect(shouldPollOfficialAlerts(settings), isFalse);
      expect(
        alertPollRegistrationFor(settings),
        AlertPollRegistration.cancel,
      );
    });

    // 1.8.0：同一个周期任务还要刷新桌面小组件。
    // 「关掉提醒」= 别弹通知，不等于「桌面上的卡片可以停更」。
    test('关掉提醒但桌面上有小组件 → 任务必须留着', () {
      const AppSettings settings = AppSettings(changeAlertsEnabled: false);
      expect(
        alertPollRegistrationFor(settings, hasWidget: true),
        AlertPollRegistration.register,
      );
    });

    test('关掉提醒且没有小组件 → 才真的取消', () {
      const AppSettings settings = AppSettings(changeAlertsEnabled: false);
      expect(
        alertPollRegistrationFor(settings),
        AlertPollRegistration.cancel,
      );
    });

    test('提醒开着时，有无小组件都照样注册（提醒优先）', () {
      const AppSettings settings = AppSettings();
      expect(
        alertPollRegistrationFor(settings, hasWidget: false),
        AlertPollRegistration.register,
      );
      expect(
        alertPollRegistrationFor(settings, hasWidget: true),
        AlertPollRegistration.register,
      );
    });

    test('只关掉「大风」不影响预警轮询（分类型互不牵连）', () {
      const AppSettings settings = AppSettings(
        disabledChangeKinds: <WeatherChangeKind>{
          WeatherChangeKind.strongWind,
        },
      );
      expect(shouldPollOfficialAlerts(settings), isTrue);
    });

    test('总开关关且分类型也关 → 仍然是 cancel（不重复计数）', () {
      const AppSettings settings = AppSettings(
        changeAlertsEnabled: false,
        disabledChangeKinds: <WeatherChangeKind>{
          WeatherChangeKind.officialAlert,
        },
      );
      expect(shouldPollOfficialAlerts(settings), isFalse);
    });
  });

  group('比对：新增 / 重复 / 过期 / 等级', () {
    test('第一次看到的一条黄色预警 → 通知 + 记账', () {
      final AlertPollOutcome outcome = reconcileSeenAlerts(
        alerts: <WeatherAlert>[_alert(id: 'A1')],
        seen: const <String, int>{},
        now: kNow,
      );
      expect(outcome.fresh.map((WeatherAlert a) => a.id), <String>['A1']);
      expect(outcome.nextSeen['A1'], kNow);
      expect(outcome.hasFresh, isTrue);
      expect(outcome.newIdCount, 1);
    });

    test('同一条预警第二次出现 → 不再通知（幂等）', () {
      const Map<String, int> seen = <String, int>{'A1': kNow - 3600};
      final AlertPollOutcome outcome = reconcileSeenAlerts(
        alerts: <WeatherAlert>[_alert(id: 'A1')],
        seen: seen,
        now: kNow,
      );
      expect(outcome.fresh, isEmpty);
      expect(outcome.hasFresh, isFalse);
      // 首次见到时刻不能被续期，否则记录永不过期。
      expect(outcome.nextSeen['A1'], kNow - 3600);
    });

    test('反复轮询 10 次也只打扰一次（稳定性）', () {
      Map<String, int> seen = <String, int>{};
      var notifications = 0;
      for (var i = 0; i < 10; i++) {
        final AlertPollOutcome outcome = reconcileSeenAlerts(
          alerts: <WeatherAlert>[_alert(id: 'A1')],
          seen: seen,
          now: kNow + i * 3600,
        );
        notifications += outcome.fresh.length;
        seen = outcome.nextSeen;
      }
      expect(notifications, 1);
    });

    test('已过期的预警 → 记账但不通知', () {
      final AlertPollOutcome outcome = reconcileSeenAlerts(
        alerts: <WeatherAlert>[
          _alert(id: 'A1', endAt: kNow - 3600),
        ],
        seen: const <String, int>{},
        now: kNow,
      );
      expect(outcome.fresh, isEmpty);
      // 必须记账：否则每次轮询都会重新评估这条过期预警。
      expect(outcome.nextSeen.containsKey('A1'), isTrue);
    });

    test('endAt == 0 视为「无结束时间」→ 仍然通知（不做误杀）', () {
      final AlertPollOutcome outcome = reconcileSeenAlerts(
        alerts: <WeatherAlert>[_alert(id: 'A1', endAt: 0)],
        seen: const <String, int>{},
        now: kNow,
      );
      expect(outcome.fresh.map((WeatherAlert a) => a.id), <String>['A1']);
    });

    test('蓝色预警 → 记账但不通知（低于黄色门槛）', () {
      final AlertPollOutcome outcome = reconcileSeenAlerts(
        alerts: <WeatherAlert>[_alert(id: 'B1', severity: AlertSeverity.blue)],
        seen: const <String, int>{},
        now: kNow,
      );
      expect(outcome.fresh, isEmpty);
      expect(outcome.nextSeen.containsKey('B1'), isTrue);
    });

    test('黄 / 橙 / 红 都通知，且按等级降序（红 > 橙 > 黄）', () {
      final AlertPollOutcome outcome = reconcileSeenAlerts(
        alerts: <WeatherAlert>[
          _alert(id: 'Y', severity: AlertSeverity.yellow, startAt: kNow + 10),
          _alert(id: 'R', severity: AlertSeverity.red, startAt: kNow + 30),
          _alert(id: 'O', severity: AlertSeverity.orange, startAt: kNow + 20),
        ],
        seen: const <String, int>{},
        now: kNow,
      );
      expect(
        outcome.fresh.map((WeatherAlert a) => a.id),
        <String>['R', 'O', 'Y'],
      );
    });

    test('同等级按生效时间升序（先发生的先说）', () {
      final AlertPollOutcome outcome = reconcileSeenAlerts(
        alerts: <WeatherAlert>[
          _alert(id: 'later', startAt: kNow + 600),
          _alert(id: 'earlier', startAt: kNow + 60),
        ],
        seen: const <String, int>{},
        now: kNow,
      );
      expect(
        outcome.fresh.map((WeatherAlert a) => a.id),
        <String>['earlier', 'later'],
      );
    });

    test('空 id → 既不通知也不记账（无法去重，宁可不提醒）', () {
      final AlertPollOutcome outcome = reconcileSeenAlerts(
        alerts: <WeatherAlert>[_alert(id: '  ')],
        seen: const <String, int>{},
        now: kNow,
      );
      expect(outcome.fresh, isEmpty);
      expect(outcome.nextSeen, isEmpty);
    });

    test('id 两端空白会被裁掉（同一条预警不因空格变成两条）', () {
      final AlertPollOutcome first = reconcileSeenAlerts(
        alerts: <WeatherAlert>[_alert(id: ' A1 ')],
        seen: const <String, int>{},
        now: kNow,
      );
      expect(first.nextSeen.containsKey('A1'), isTrue);
      final AlertPollOutcome second = reconcileSeenAlerts(
        alerts: <WeatherAlert>[_alert(id: 'A1')],
        seen: first.nextSeen,
        now: kNow + 60,
      );
      expect(second.fresh, isEmpty);
    });
  });

  group('前台已提醒过的预警：后台不再重复打扰', () {
    test('suppressedIds 命中 alert:<id> → 只记账不通知', () {
      final AlertPollOutcome outcome = reconcileSeenAlerts(
        alerts: <WeatherAlert>[_alert(id: 'A1')],
        seen: const <String, int>{},
        now: kNow,
        suppressedIds: <String>{'alert:A1'},
      );
      expect(outcome.fresh, isEmpty);
      expect(outcome.nextSeen.containsKey('A1'), isTrue);
    });

    test('suppressedIds 里是别的预警 → 不影响本条', () {
      final AlertPollOutcome outcome = reconcileSeenAlerts(
        alerts: <WeatherAlert>[_alert(id: 'A1')],
        seen: const <String, int>{},
        now: kNow,
        suppressedIds: <String>{'alert:A2'},
      );
      expect(outcome.fresh.map((WeatherAlert a) => a.id), <String>['A1']);
    });
  });

  group('单轮通知条数上限（防止通知洪水）', () {
    test('默认最多 3 条，超额部分不记账（留到下一轮）', () {
      final AlertPollOutcome outcome = reconcileSeenAlerts(
        alerts: <WeatherAlert>[
          for (var i = 0; i < 5; i++)
            _alert(id: 'A$i', severity: AlertSeverity.orange),
        ],
        seen: const <String, int>{},
        now: kNow,
      );
      expect(outcome.fresh.length, kAlertPollMaxNotificationsPerRun);
      // 只有发出来的那 3 条进账本，剩下 2 条下一轮还会尝试。
      expect(outcome.nextSeen.length, kAlertPollMaxNotificationsPerRun);
    });

    test('被上限挡住的高等级预警优先于低等级（先弹红的）', () {
      final AlertPollOutcome outcome = reconcileSeenAlerts(
        alerts: <WeatherAlert>[
          for (var i = 0; i < 3; i++)
            _alert(id: 'Y$i', severity: AlertSeverity.yellow),
          _alert(id: 'red', severity: AlertSeverity.red),
        ],
        seen: const <String, int>{},
        now: kNow,
        maxNotifications: 2,
      );
      expect(outcome.fresh.first.id, 'red');
      expect(outcome.fresh.length, 2);
    });
  });

  group('seenIds 过期清理与条数裁剪', () {
    test('7 天前的记录被清掉，6 天 23 小时的留着', () {
      final AlertPollOutcome outcome = reconcileSeenAlerts(
        alerts: const <WeatherAlert>[],
        seen: <String, int>{
          'old': kNow - kAlertSeenRetentionSeconds,
          'almost': kNow - kAlertSeenRetentionSeconds + 3600,
        },
        now: kNow,
      );
      expect(outcome.nextSeen.containsKey('old'), isFalse);
      expect(outcome.nextSeen['almost'], kNow - kAlertSeenRetentionSeconds + 3600);
    });

    test('时间戳晚于 now（时钟回拨）的记录被丢弃', () {
      final AlertPollOutcome outcome = reconcileSeenAlerts(
        alerts: const <WeatherAlert>[],
        seen: <String, int>{'future': kNow + 86400},
        now: kNow,
      );
      expect(outcome.nextSeen, isEmpty);
    });

    test('条数超过上限时保留最新的若干条', () {
      final Map<String, int> seen = <String, int>{
        for (var i = 0; i < 20; i++) 'id$i': kNow - i * 60,
      };
      final AlertPollOutcome outcome = reconcileSeenAlerts(
        alerts: const <WeatherAlert>[],
        seen: seen,
        now: kNow,
        maxEntries: 5,
      );
      expect(outcome.nextSeen.length, 5);
      // 最新的是 id0（时间最大），最旧的应被丢。
      expect(outcome.nextSeen.containsKey('id0'), isTrue);
      expect(outcome.nextSeen.containsKey('id19'), isFalse);
    });

    test('pruneSeenAlerts 保持其它条目原样（不做无谓改动）', () {
      final Map<String, int> pruned = pruneSeenAlerts(
        <String, int>{'a': kNow - 60, 'b': kNow - 120},
        now: kNow,
      );
      expect(pruned, <String, int>{'a': kNow - 60, 'b': kNow - 120});
    });
  });

  group('节流：WorkManager 补跑不应重复请求', () {
    test('从未跑过 → 不跳过', () {
      expect(shouldSkipAlertPoll(lastRunAt: null, now: kNow), isFalse);
    });

    test('刚跑过 5 分钟 → 跳过', () {
      expect(
        shouldSkipAlertPoll(lastRunAt: kNow - 300, now: kNow),
        isTrue,
      );
    });

    test('跑过 25 分钟 → 不跳过（超过 20 分钟下限）', () {
      expect(
        shouldSkipAlertPoll(lastRunAt: kNow - 25 * 60, now: kNow),
        isFalse,
      );
    });

    test('恰好 20 分钟 → 不跳过（边界取「可以跑」）', () {
      expect(
        shouldSkipAlertPoll(
          lastRunAt: kNow - kAlertPollMinIntervalSeconds,
          now: kNow,
        ),
        isFalse,
      );
    });

    test('lastRunAt 晚于 now（时钟回拨）→ 跳过', () {
      expect(shouldSkipAlertPoll(lastRunAt: kNow + 3600, now: kNow), isTrue);
    });
  });

  group('选城市：当前 → 列表第一个 → 设置默认城市', () {
    Location loc(String id, {double lat = 30.3, double lon = 120.2}) =>
        Location(id: id, name: id, lat: lat, lon: lon, tz: 'Asia/Shanghai');

    test('优先当前选中城市', () {
      final Location? picked = pickAlertPollLocation(
        cities: <Location>[loc('a'), loc('b')],
        currentId: 'b',
      );
      expect(picked?.id, 'b');
    });

    test('当前 id 不在列表里 → 退回列表第一个', () {
      final Location? picked = pickAlertPollLocation(
        cities: <Location>[loc('a'), loc('b')],
        currentId: 'zzz',
      );
      expect(picked?.id, 'a');
    });

    test('列表为空 → 用设置里的默认城市 home', () {
      final Location? picked = pickAlertPollLocation(
        cities: const <Location>[],
        home: loc('home'),
      );
      expect(picked?.id, 'home');
    });

    test('全都没有 → null（绝不用 (0,0) 去查）', () {
      expect(pickAlertPollLocation(cities: const <Location>[]), isNull);
    });

    test('(0,0) 哨兵坐标不算可用城市', () {
      final Location? picked = pickAlertPollLocation(
        cities: <Location>[loc('nullisland', lat: 0, lon: 0), loc('real')],
      );
      expect(picked?.id, 'real');
    });

    test('坐标越界不算可用城市', () {
      final Location? picked = pickAlertPollLocation(
        cities: <Location>[loc('bad', lat: 999, lon: 0)],
        home: loc('home'),
      );
      expect(picked?.id, 'home');
    });
  });

  group('预警 → 通知内容 / WeatherChange', () {
    test('文案：标题「灾害预警」，正文带预警标题', () {
      final message = alertPollMessage(_alert(id: 'A1', title: '暴雨橙色预警'));
      expect(message.title, '灾害预警');
      expect(message.body, contains('暴雨橙色预警'));
    });

    test('橙级预警映射为 urgent，黄级映射为 warning', () {
      expect(
        alertPollChange(_alert(id: 'O', severity: AlertSeverity.orange))
            .severity,
        WeatherChangeSeverity.urgent,
      );
      expect(
        alertPollChange(_alert(id: 'Y', severity: AlertSeverity.yellow))
            .severity,
        WeatherChangeSeverity.warning,
      );
    });

    test('无提前量：atEpoch 取发布时刻（缺失时退回生效时刻）', () {
      final WeatherAlert issued = _alert(id: 'A1', issuedAt: kNow - 30);
      expect(alertPollChange(issued).atEpoch, kNow - 30);
      final WeatherAlert noIssued = _alert(id: 'A2', startAt: kNow + 100);
      expect(alertPollChange(noIssued).atEpoch, kNow + 100);
    });

    test('dedupeKey 与前台判定层一致（alert:<id>）', () {
      final WeatherAlert alert = _alert(id: 'A1');
      expect(alertDedupeKey(alert), 'alert:A1');
      expect(alertPollChange(alert).dedupeKey, 'alert:A1');
      expect(alertPollChange(alert).effectiveDedupeKey, 'alert:A1');
    });

    test('事件键带城市维度（多城市预警不互相覆盖）', () {
      final WeatherChange change = alertPollChange(
        _alert(id: 'A1'),
        cityId: 'geo:30.3,120.2',
      );
      expect(change.eventKey, 'officialAlert|geo:30.3,120.2');
    });
  });
}
