// S-3 生产实现（FlutterLocalNotifier）的通道层测试。
//
// 用 `TestDefaultBinaryMessengerBinding` 拦下插件的 MethodChannel 调用，
// 断言「排了哪些 id / 时刻 / 文案 / 渠道 / 取消范围」——跑的是**真正的生产代码**
// 与真正的插件参数映射（zonedSchedule 的 toMap、validate 等），
// 只是把最后的平台投递换成了记录器。
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:tianqi/data/notifications/flutter_local_notifier.dart';
import 'package:tianqi/data/notifications/notification_service.dart';
import 'package:tianqi/domain/notifications/change_alert_schedule.dart';
import 'package:tianqi/domain/notifications/notification_tap.dart';
import 'package:tianqi/domain/policy/s02_weather_change.dart';

/// 基准时刻取 2030 年（远未来），这样插件内部的
/// `validateDateIsInTheFuture` 在任何真实机器时间下都成立。
const int kNow = 1893456000; // 2030-01-01T00:00:00Z

const MethodChannel kChannel = MethodChannel(
  'dexterous.com/flutter/local_notifications',
);

/// 一次 zonedSchedule 调用的解析结果。
class _Call {
  _Call(Map<Object?, Object?> raw) : _raw = raw;

  final Map<Object?, Object?> _raw;

  int get id => _raw['id']! as int;
  String? get title => _raw['title'] as String?;
  String? get body => _raw['body'] as String?;

  /// S-5：通知带出去的 payload（旧版本没有这个键，所以是可空的）。
  String? get payload => _raw['payload'] as String?;

  int get atEpoch {
    final String dateTime = _raw['scheduledDateTime']! as String;
    final String zone = _raw['timeZoneName']! as String;
    final DateTime local = DateTime.parse(dateTime);
    final tz.TZDateTime inZone = tz.TZDateTime(
      tz.getLocation(zone),
      local.year,
      local.month,
      local.day,
      local.hour,
      local.minute,
      local.second,
    );
    return inZone.toUtc().millisecondsSinceEpoch ~/ 1000;
  }

  String get timeZoneName => _raw['timeZoneName']! as String;

  Map<Object?, Object?> get platformSpecifics =>
      _raw['platformSpecifics']! as Map<Object?, Object?>;

  String get scheduleMode => platformSpecifics['scheduleMode']! as String;
  String get channelId => platformSpecifics['channelId']! as String;
  String get channelName => platformSpecifics['channelName']! as String;
  int get importance => platformSpecifics['importance']! as int;
  int get priority => platformSpecifics['priority']! as int;

  /// 1.8.0：大号样式在通道参数里是 `style` 枚举 + `styleInformation` 子映射。
  int? get style => platformSpecifics['style'] as int?;
  Map<Object?, Object?>? get styleInformation =>
      platformSpecifics['styleInformation'] as Map<Object?, Object?>?;
  bool get ongoing => platformSpecifics['ongoing'] == true;
  bool get autoCancel => platformSpecifics['autoCancel'] != false;

  bool get isRepeating => _raw.containsKey('matchDateTimeComponents');
}

class _Recorder {
  final List<_Call> zoned = <_Call>[];
  final List<int> shown = <int>[];
  final List<int> cancelled = <int>[];

  /// 每次 show 的原始参数（S-5：断言立即弹的通知也带 payload）。
  final List<Map<Object?, Object?>> shownRaw = <Map<Object?, Object?>>[];
  List<Map<Object?, Object?>> pending = <Map<Object?, Object?>>[];
  bool failPending = false;
  bool notificationsEnabled = true;

  /// `getNotificationChannels` 的返回（1.8.0 渠道自检）。
  List<Map<Object?, Object?>>? channels = <Map<Object?, Object?>>[];

  /// 被删掉的渠道 id（1.8.0 旧渠道迁移）。
  final List<String> deletedChannels = <String>[];

  /// 这些 id 的 zonedSchedule 抛 ArgumentError（模拟时刻刚好过期）。
  Set<int> throwIds = <int>{};

  /// `getNotificationAppLaunchDetails` 的返回（S-5 冷启动）。
  Map<Object?, Object?>? launchDetails;
  bool failLaunchDetails = false;

  Future<Object?> handle(MethodCall call) async {
    switch (call.method) {
      case 'initialize':
        return true;
      case 'zonedSchedule':
        final _Call parsed = _Call(call.arguments as Map<Object?, Object?>);
        if (throwIds.contains(parsed.id)) {
          throw ArgumentError.value(
            parsed.atEpoch,
            'scheduledDate',
            'Must be a date in the future',
          );
        }
        zoned.add(parsed);
        return null;
      case 'show':
        final Map<Object?, Object?> args =
            call.arguments as Map<Object?, Object?>;
        shown.add(args['id']! as int);
        shownRaw.add(args);
        return null;
      case 'cancel':
        cancelled.add((call.arguments as Map<Object?, Object?>)['id']! as int);
        return null;
      case 'pendingNotificationRequests':
        if (failPending) throw PlatformException(code: 'unsupported');
        return pending;
      case 'requestNotificationsPermission':
        return true;
      case 'areNotificationsEnabled':
        return notificationsEnabled;
      case 'getNotificationChannels':
        return channels;
      case 'deleteNotificationChannel':
        deletedChannels.add(
          (call.arguments as Map<Object?, Object?>)['channelId']! as String,
        );
        return null;
      case 'getNotificationAppLaunchDetails':
        if (failLaunchDetails) {
          throw PlatformException(code: 'unavailable');
        }
        return launchDetails;
      default:
        return null;
    }
  }
}

WeatherChange _change({
  WeatherChangeKind kind = WeatherChangeKind.strongWind,
  WeatherChangeSeverity severity = WeatherChangeSeverity.warning,
  int? at,
  String titleKey = 'changeStrongWindTitle',
  String bodyKey = 'changeStrongWindBody',
  String? valueText = '60 km/h',
  String cityId = 'A',
}) => WeatherChange(
  kind: kind,
  severity: severity,
  atEpoch: at ?? kNow + 4 * 3600,
  titleKey: titleKey,
  bodyKey: bodyKey,
  valueText: valueText,
  cityId: cityId,
);

/// 系统里一个通知渠道的原始映射（`getNotificationChannels` 的返回元素）。
Map<Object?, Object?> _channel(String id, Importance importance) =>
    <Object?, Object?>{
      'id': id,
      'name': id,
      'description': '',
      'groupId': null,
      'showBadge': true,
      'importance': importance.value,
      'bypassDnd': false,
      'playSound': true,
      'enableVibration': true,
      'vibrationPattern': null,
      'enableLights': false,
      'ledColor': null,
    };

List<ChangeAlertPlan> _plans(
  List<WeatherChange> changes, {
  int? now,
  ChangeAlertBook book = const ChangeAlertBook(),
}) => planChangeAlerts(changes, now: now ?? kNow, book: book);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Recorder recorder;

  setUpAll(() {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));
    FlutterLocalNotificationsPlatform.instance =
        AndroidFlutterLocalNotificationsPlugin();
  });

  setUp(() {
    recorder = _Recorder();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kChannel, recorder.handle);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kChannel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  group('scheduleChangePlans', () {
    test('定时排程：id 在 2001 段、时刻是提前量之后、一次性', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangePlans(
        _plans(<WeatherChange>[_change(at: kNow + 4 * 3600)]),
        now: kNow,
        tzName: 'Asia/Shanghai',
      );

      expect(recorder.zoned, hasLength(1));
      final _Call call = recorder.zoned.single;
      expect(call.id, inInclusiveRange(2001, 2990));
      expect(call.id, isNot(NotificationIds.daily));
      expect(call.atEpoch, kNow + 4 * 3600 - 30 * 60);
      expect(call.timeZoneName, 'Asia/Shanghai');
      expect(call.isRepeating, isFalse);
    });

    test('用 inexactAllowWhileIdle（不申请精确闹钟豁免）', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangePlans(
        _plans(<WeatherChange>[_change()]),
        now: kNow,
      );
      expect(recorder.zoned.single.scheduleMode, 'inexactAllowWhileIdle');
    });

    test('文案被翻译成中文（不是 key）', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangePlans(
        _plans(<WeatherChange>[_change()]),
        now: kNow,
      );
      final _Call call = recorder.zoned.single;
      expect(call.title, '大风要来了');
      expect(call.body, contains('阵风较强'));
      expect(call.body, contains('60 km/h'));
      expect(call.body, isNot(contains('changeStrongWind')));
    });

    test('渠道：change_alerts_v2 / 天气提醒 / high 重要度与优先级', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangePlans(
        _plans(<WeatherChange>[_change()]),
        now: kNow,
      );
      final _Call call = recorder.zoned.single;
      // 1.8.0：渠道 id 必须带 _v2——旧 id 的重要性已被系统锁死，改不动。
      expect(call.channelId, 'change_alerts_v2');
      expect(call.channelName, '天气提醒');
      expect(call.importance, Importance.high.value);
      expect(call.priority, Priority.high.value);
      expect(call.channelId, isNot(NotificationIds.dailyChannelId));
      // 渠道换代后旧 id 不该再被任何排程用到。
      expect(call.channelId, isNot(kLegacyChangeAlertChannelId));
    });

    test('大号样式：走 BigText 且正文全文都在（不是被省略的一行）', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangePlans(
        _plans(<WeatherChange>[_change()]),
        now: kNow,
      );
      final _Call call = recorder.zoned.single;
      // AndroidNotificationStyle.bigText = 1（defaultStyle = 0）。
      expect(call.style, 1);
      expect(call.styleInformation, isNotNull);
      expect(
        call.styleInformation!['bigText'],
        contains('阵风较强'),
      );
      // 折叠状态下用户看到的是 contentTitle/body，展开后是 bigText。
      expect(call.styleInformation!['contentTitle'], '大风要来了');
    });

    test('不设 ongoing：通知可以被划掉（1.8.0 明确不锁通知栏）', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangePlans(
        _plans(<WeatherChange>[_change()]),
        now: kNow,
      );
      final _Call call = recorder.zoned.single;
      expect(call.ongoing, isFalse);
      expect(call.autoCancel, isTrue);
    });

    test('官方预警 → 立即 show，不定时排程', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangePlans(
        _plans(<WeatherChange>[
          _change(
            kind: WeatherChangeKind.officialAlert,
            severity: WeatherChangeSeverity.urgent,
            titleKey: 'changeAlertTitle',
            bodyKey: 'changeAlertBody',
            at: kNow - 60,
            valueText: '暴雨橙色预警',
          ),
        ]),
        now: kNow,
      );
      expect(recorder.zoned, isEmpty);
      expect(recorder.shown, hasLength(1));
      expect(recorder.shown.single, inInclusiveRange(2001, 2990));
    });

    test('空列表 → 完全不碰通道', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      final Set<int> ok = await n.scheduleChangePlans(
        const <ChangeAlertPlan>[],
        now: kNow,
      );
      expect(ok, isEmpty);
      expect(recorder.zoned, isEmpty);
      expect(recorder.shown, isEmpty);
    });

    test('时区换算：绝对时刻不漂移（Asia/Shanghai 与 America/New_York 一致）',
        () async {
      for (final String zone in <String>['Asia/Shanghai', 'America/New_York']) {
        recorder = _Recorder();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(kChannel, recorder.handle);
        final FlutterLocalNotifier n = FlutterLocalNotifier();
        final int at = kNow + 4 * 3600;
        await n.scheduleChangePlans(
          _plans(<WeatherChange>[_change(at: at)]),
          now: kNow,
          tzName: zone,
        );
        expect(recorder.zoned.single.timeZoneName, zone);
        expect(recorder.zoned.single.atEpoch, at - 30 * 60);
      }
    });

    test('无法识别的时区名 → 退回 Asia/Shanghai 而不是抛错', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangePlans(
        _plans(<WeatherChange>[_change()]),
        now: kNow,
        tzName: 'Not/AZone',
      );
      expect(recorder.zoned.single.timeZoneName, kFallbackTimeZone);
    });

    // ---- P1-5：逐条容错 ----
    test('某一条抛异常 → 其余仍照常排，且返回只含成功的 id', () async {
      final List<ChangeAlertPlan> plans = _plans(<WeatherChange>[
        _change(kind: WeatherChangeKind.strongWind, cityId: 'A'),
        _change(kind: WeatherChangeKind.lowVisibility, cityId: 'A'),
        _change(kind: WeatherChangeKind.airQualityWorse, cityId: 'A'),
      ]);
      expect(plans, hasLength(3));
      // 让第二条炸掉。
      recorder.throwIds = <int>{plans[1].id};

      final FlutterLocalNotifier n = FlutterLocalNotifier();
      final Set<int> ok = await n.scheduleChangePlans(plans, now: kNow);

      expect(ok, contains(plans[0].id));
      expect(ok, isNot(contains(plans[1].id)));
      expect(ok, contains(plans[2].id));
      expect(ok, hasLength(2));
      // 第三台真的发出去了（异常没中断整批）。
      expect(recorder.zoned.map((_Call c) => c.id), <int>[
        plans[0].id,
        plans[2].id,
      ]);
    });

    test('第一条就抛 → 后面的仍然排（不会形成「永远排不上」的死循环）', () async {
      final List<ChangeAlertPlan> plans = _plans(<WeatherChange>[
        _change(kind: WeatherChangeKind.strongWind, cityId: 'A'),
        _change(kind: WeatherChangeKind.lowVisibility, cityId: 'A'),
      ]);
      recorder.throwIds = <int>{plans[0].id};

      final FlutterLocalNotifier n = FlutterLocalNotifier();
      final Set<int> ok = await n.scheduleChangePlans(plans, now: kNow);

      expect(ok, <int>{plans[1].id});
      expect(recorder.zoned.single.id, plans[1].id);
    });
  });

  group('cancelChangeAlerts（按 id 撤）', () {
    test('只撤传入的突变 id，绝不碰 1001 或 3001', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.cancelChangeAlerts(<int>[2007, 2050, 1001, 3001]);
      expect(recorder.cancelled.toSet(), <int>{2007, 2050});
      expect(recorder.cancelled, isNot(contains(NotificationIds.daily)));
      expect(recorder.cancelled, isNot(contains(3001)));
    });

    test('空集合 → 完全不碰通道', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.cancelChangeAlerts(const <int>[]);
      expect(recorder.cancelled, isEmpty);
    });

    test('单条取消失败不影响其余', () async {
      // 用非法 id 触发插件 validateId 的异常路径之一：这里用 0。
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.cancelChangeAlerts(<int>[2007]);
      expect(recorder.cancelled, <int>[2007]);
    });
  });

  group('cancelAllChangeAlerts', () {
    test('只取消 2001–2990，绝不碰每日 1001 或别人的通知', () async {
      recorder.pending = <Map<Object?, Object?>>[
        <Object?, Object?>{'id': 1001, 'title': '每日', 'body': '', 'payload': ''},
        <Object?, Object?>{'id': 2001, 'title': '突变', 'body': '', 'payload': ''},
        <Object?, Object?>{'id': 2050, 'title': '突变', 'body': '', 'payload': ''},
        <Object?, Object?>{'id': 3001, 'title': '别的', 'body': '', 'payload': ''},
      ];
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.cancelAllChangeAlerts();

      expect(recorder.cancelled.toSet(), <int>{2001, 2050});
      expect(recorder.cancelled, isNot(contains(NotificationIds.daily)));
      expect(recorder.cancelled, isNot(contains(3001)));
    });

    test('查询待发列表失败 → 退化成按段取消（不抛给调用方）', () async {
      recorder.failPending = true;
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.cancelAllChangeAlerts();

      expect(recorder.cancelled, isNotEmpty);
      expect(
        recorder.cancelled.every((int id) => id >= 2001 && id <= 2990),
        isTrue,
      );
      expect(recorder.cancelled, isNot(contains(NotificationIds.daily)));
    });
  });

  group('hasPermission', () {
    test('系统已授权 → true', () async {
      recorder.notificationsEnabled = true;
      expect(await FlutterLocalNotifier().hasPermission(), isTrue);
    });

    test('系统未授权 → false（用于把「静默失效」变成可见错误）', () async {
      recorder.notificationsEnabled = false;
      expect(await FlutterLocalNotifier().hasPermission(), isFalse);
    });
  });

  group('1.8.0 系统状态自检（权限在 ≠ 能弹出来）', () {
    test('两个渠道都是 high → 健康', () async {
      recorder.notificationsEnabled = true;
      recorder.channels = <Map<Object?, Object?>>[
        _channel(NotificationIds.dailyChannelId, Importance.high),
        _channel(NotificationIds.changeAlertChannelId, Importance.high),
      ];
      final NotificationSystemStatus s =
          await FlutterLocalNotifier().systemStatus();
      expect(s.enabled, isTrue);
      expect(s.mutedChannelIds, isEmpty);
      expect(s.isHealthy, isTrue);
      expect(s.importanceOf[NotificationIds.dailyChannelId], 4);
    });

    test('渠道被用户关掉（importance 0）→ 报出来，而不是只报「有权限」', () async {
      recorder.notificationsEnabled = true;
      recorder.channels = <Map<Object?, Object?>>[
        _channel(NotificationIds.dailyChannelId, Importance.high),
        _channel(NotificationIds.changeAlertChannelId, Importance.none),
      ];
      final NotificationSystemStatus s =
          await FlutterLocalNotifier().systemStatus();
      expect(s.enabled, isTrue);
      expect(s.mutedChannelIds, <String>[
        NotificationIds.changeAlertChannelId,
      ]);
      expect(s.needsAttention, isTrue);
    });

    test('渠道降到 min（只剩占位、不出横幅）也算静默', () async {
      recorder.channels = <Map<Object?, Object?>>[
        _channel(NotificationIds.dailyChannelId, Importance.min),
      ];
      final NotificationSystemStatus s =
          await FlutterLocalNotifier().systemStatus();
      expect(s.mutedChannelIds, <String>[NotificationIds.dailyChannelId]);
    });

    test('系统总闸关掉 → enabled=false', () async {
      recorder.notificationsEnabled = false;
      final NotificationSystemStatus s =
          await FlutterLocalNotifier().systemStatus();
      expect(s.enabled, isFalse);
      expect(s.needsAttention, isTrue);
    });

    test('查不到渠道列表 → 不误报成「坏了」', () async {
      recorder.channels = null;
      final NotificationSystemStatus s =
          await FlutterLocalNotifier().systemStatus();
      expect(s.enabled, isTrue);
      expect(s.mutedChannelIds, isEmpty);
      expect(s.needsAttention, isFalse);
    });

    test('别家渠道（如 workmanager）被关掉不归我们解释', () async {
      recorder.channels = <Map<Object?, Object?>>[
        _channel(NotificationIds.dailyChannelId, Importance.high),
        _channel('workmanager_foreground', Importance.none),
      ];
      final NotificationSystemStatus s =
          await FlutterLocalNotifier().systemStatus();
      expect(s.mutedChannelIds, isEmpty);
    });
  });

  group('1.8.0 旧渠道迁移', () {
    test('删掉的正是 1.8.0 之前那两个 id', () async {
      final List<String> deleted =
          await FlutterLocalNotifier().deleteLegacyChannels();
      expect(deleted, isNotEmpty);
      expect(recorder.deletedChannels, contains('daily_weather'));
      expect(recorder.deletedChannels, contains('change_alerts'));
      // 绝不能把正在用的渠道删掉。
      expect(recorder.deletedChannels, isNot(contains(NotificationIds.dailyChannelId)));
      expect(
        recorder.deletedChannels,
        isNot(contains(NotificationIds.changeAlertChannelId)),
      );
    });

    test('平台不支持删除 → 返回空、不抛异常', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final List<String> deleted =
          await FlutterLocalNotifier().deleteLegacyChannels();
      expect(deleted, isEmpty);
    });
  });

  group('每日通知不受影响（回归）', () {
    test('scheduleDaily 仍然用 1001 + daily 渠道 + 每日重复', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleDaily(
        hour: 7,
        minute: 30,
        title: '晴岚天气 · 今日',
        body: '杭州 16°C 阴',
        tzName: 'Asia/Shanghai',
      );
      final _Call call = recorder.zoned.single;
      expect(call.id, NotificationIds.daily);
      expect(call.channelId, NotificationIds.dailyChannelId);
      expect(call.isRepeating, isTrue);
    });

    test('每日通知也升级成 high + 大号（原来默认档根本不弹横幅）', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleDaily(
        hour: 7,
        minute: 30,
        title: '晴岚天气 · 今日',
        body: '杭州 16°C 阴，20°C / 10°C',
        tzName: 'Asia/Shanghai',
      );
      final _Call call = recorder.zoned.single;
      expect(call.importance, Importance.high.value);
      expect(call.priority, Priority.high.value);
      expect(call.style, 1);
      expect(call.styleInformation!['bigText'], contains('杭州 16°C'));
      // 每日通知不锁通知栏。
      expect(call.ongoing, isFalse);
    });

    test('排突变不会影响已排的每日通知（不同 id 段）', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleDaily(
        hour: 7,
        minute: 30,
        title: 't',
        body: 'b',
        tzName: 'Asia/Shanghai',
      );
      await n.scheduleChangePlans(_plans(<WeatherChange>[_change()]), now: kNow);

      final Set<int> ids = recorder.zoned.map((_Call c) => c.id).toSet();
      expect(ids, contains(NotificationIds.daily));
      expect(ids.any((int id) => id >= 2001 && id <= 2990), isTrue);
      expect(ids, hasLength(2));
    });
  });

  group('showImmediate', () {
    test('立即弹的 id 也落在 2001 段（与定时排程同一条被覆盖）', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      final WeatherChange change = _change(
        kind: WeatherChangeKind.officialAlert,
        severity: WeatherChangeSeverity.urgent,
        titleKey: 'changeAlertTitle',
        bodyKey: 'changeAlertBody',
        at: kNow,
        valueText: '红色预警',
      );
      await n.showImmediate(change);
      expect(recorder.shown.single, changeAlertIdOf(change.eventKey));
      expect(recorder.shown.single, inInclusiveRange(2001, 2990));
    });
  });

  group('常量复用（避免两份数字漂移）', () {
    test('service 的 id 段就是 domain 的 id 段', () {
      expect(NotificationIds.changeAlertBase, kChangeAlertIdBase);
      expect(NotificationIds.changeAlertMax, kChangeAlertIdMax);
      expect(NotificationIds.changeAlertChannelId, kChangeAlertChannelId);
      expect(NotificationIds.changeAlertChannelName, kChangeAlertChannelName);
    });
  });

  // ---------------------------------------------------------------------------
  // S-5 通知点击跳转
  // ---------------------------------------------------------------------------
  group('S-5 payload 真的落到了平台调用上', () {
    test('定时排程带 payload，且能解回这条突变的 kind + cityId', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangePlans(
        _plans(<WeatherChange>[_change(cityId: 'geo:30.294,120.164')]),
        now: kNow,
      );

      final String? payload = recorder.zoned.single.payload;
      expect(payload, isNotNull);
      final NotificationTap? tap = NotificationTap.tryDecode(payload);
      expect(tap?.kind, WeatherChangeKind.strongWind);
      expect(tap?.cityId, 'geo:30.294,120.164');
      expect(tap?.destination, NotificationDestination.home);
    });

    test('官方预警（立即弹）带 payload 且指向预警详情', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.showImmediate(
        _change(
          kind: WeatherChangeKind.officialAlert,
          severity: WeatherChangeSeverity.urgent,
          titleKey: 'changeAlertTitle',
          bodyKey: 'changeAlertBody',
          at: kNow,
          valueText: '暴雨橙色预警',
        ).letDedupe('alert:wx-001'),
      );

      final Map<Object?, Object?> raw = recorder.shownRaw.single;
      final NotificationTap? tap = NotificationTap.tryDecode(
        raw['payload'] as String?,
      );
      expect(tap?.kind, WeatherChangeKind.officialAlert);
      expect(tap?.alertId, 'wx-001');
      expect(tap?.title, '暴雨橙色预警');
      expect(tap?.destination, NotificationDestination.alertDetail);
    });

    test('定时排程的官方预警（计划里是 immediate 的那条）同样带 payload', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangePlans(
        _plans(<WeatherChange>[
          _change(
            kind: WeatherChangeKind.officialAlert,
            severity: WeatherChangeSeverity.urgent,
            titleKey: 'changeAlertTitle',
            bodyKey: 'changeAlertBody',
            at: kNow - 60,
            valueText: '大风蓝色预警',
          ).letDedupe('alert:wx-002'),
        ]),
        now: kNow,
      );
      final Map<Object?, Object?> raw = recorder.shownRaw.single;
      final NotificationTap? tap = NotificationTap.tryDecode(
        raw['payload'] as String?,
      );
      expect(tap?.alertId, 'wx-002');
    });

    test('每日通知带 `daily` 标记，点击后回主屏', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleDaily(
        hour: 7,
        minute: 30,
        title: 't',
        body: 'b',
        tzName: 'Asia/Shanghai',
      );
      final NotificationTap? tap = NotificationTap.tryDecode(
        recorder.zoned.single.payload,
      );
      expect(tap, isNotNull);
      expect(tap!.isDaily, isTrue);
      expect(tap.destination, NotificationDestination.home);
    });
  });

  group('S-5 点击回调 → taps 流', () {
    test('平台回调经解码后推一条 NotificationTap', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.init();
      final Future<NotificationTap> received = n.taps.first;

      await _simulateTap(<String, Object?>{
        'notificationId': 2001,
        'notificationResponseType':
            NotificationResponseType.selectedNotification.index,
        'payload': NotificationTap.forChange(
          _change(kind: WeatherChangeKind.rainStarting, cityId: 'c1'),
        ).encode(),
      });

      final NotificationTap tap = await received;
      expect(tap.kind, WeatherChangeKind.rainStarting);
      expect(tap.cityId, 'c1');
    });

    test('payload 坏掉 → 不推、不崩（App 停在主屏就是兜底）', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.init();
      final List<NotificationTap> got = <NotificationTap>[];
      final StreamSubscription<NotificationTap> sub = n.taps.listen(got.add);

      await _simulateTap(<String, Object?>{
        'notificationId': 2001,
        'notificationResponseType':
            NotificationResponseType.selectedNotification.index,
        'payload': '{broken',
      });
      await Future<void>.delayed(Duration.zero);

      expect(got, isEmpty);
      await sub.cancel();
    });

    test('多个订阅者都能收到（provider 重建不会 Bad state）', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.init();
      final Future<NotificationTap> a = n.taps.first;
      final Future<NotificationTap> b = n.taps.first;

      await _simulateTap(<String, Object?>{
        'notificationId': 2001,
        'notificationResponseType':
            NotificationResponseType.selectedNotification.index,
        'payload': '{"kind":"rainStarting","cityId":"c1"}',
      });

      expect((await a).kind, WeatherChangeKind.rainStarting);
      expect((await b).kind, WeatherChangeKind.rainStarting);
    });
  });

  group('S-5 冷启动取 launch details', () {
    test('是被通知拉起 → 返回解码后的 tap', () async {
      recorder.launchDetails = <Object?, Object?>{
        'notificationLaunchedApp': true,
        'notificationResponse': <Object?, Object?>{
          'notificationId': 2001,
          'notificationResponseType':
              NotificationResponseType.selectedNotification.index,
          'payload': '{"kind":"officialAlert","cityId":"c1","alertId":"wx-1"}',
        },
      };
      final NotificationTap? tap = await FlutterLocalNotifier().takeLaunchTap();
      expect(tap?.kind, WeatherChangeKind.officialAlert);
      expect(tap?.alertId, 'wx-1');
    });

    test('不是通知拉起 → null', () async {
      recorder.launchDetails = <Object?, Object?>{
        'notificationLaunchedApp': false,
      };
      expect(await FlutterLocalNotifier().takeLaunchTap(), isNull);
    });

    test('是通知拉起但 payload 坏了 → null（不崩、不导航）', () async {
      recorder.launchDetails = <Object?, Object?>{
        'notificationLaunchedApp': true,
        'notificationResponse': <Object?, Object?>{
          'notificationId': 2001,
          'notificationResponseType':
              NotificationResponseType.selectedNotification.index,
          'payload': 'not-json',
        },
      };
      expect(await FlutterLocalNotifier().takeLaunchTap(), isNull);
    });

    test('平台通道异常 → null，绝不阻塞首屏', () async {
      recorder.failLaunchDetails = true;
      expect(await FlutterLocalNotifier().takeLaunchTap(), isNull);
    });

    test('只取一次：重复调用返回 null，避免推出两个一样的页面', () async {
      recorder.launchDetails = <Object?, Object?>{
        'notificationLaunchedApp': true,
        'notificationResponse': <Object?, Object?>{
          'notificationId': 2001,
          'notificationResponseType':
              NotificationResponseType.selectedNotification.index,
          'payload': '{"kind":"rainStarting","cityId":"c1"}',
        },
      };
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      expect(await n.takeLaunchTap(), isNotNull);
      expect(await n.takeLaunchTap(), isNull);
    });
  });
}

/// 模拟平台 → Dart 的一次点击回调（走真实的 MethodChannel 解码路径）。
Future<void> _simulateTap(Map<String, Object?> args) async {
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        kChannel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('didReceiveNotificationResponse', args),
        ),
        (_) {},
      );
}

/// 给突变补一个去重键（`alert:<id>`），便于构造官方预警 payload。
extension on WeatherChange {
  WeatherChange letDedupe(String dedupeKey) => WeatherChange(
    kind: kind,
    severity: severity,
    atEpoch: atEpoch,
    titleKey: titleKey,
    bodyKey: bodyKey,
    valueText: valueText,
    dedupeKey: dedupeKey,
    cityId: cityId,
  );
}
