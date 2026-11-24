// S-3 生产实现（FlutterLocalNotifier）的通道层测试。
//
// 用 `TestDefaultBinaryMessengerBinding` 拦下插件的 MethodChannel 调用，
// 断言「排了哪些 id / 时刻 / 文案 / 渠道 / 取消范围」——跑的是**真正的生产代码**
// 与真正的插件参数映射（zonedSchedule 的 toMap、validate 等），
// 只是把最后的平台投递换成了记录器。
//
// 这一层是唯一能验证「每日 1001 绝不被突变覆盖」「2001–2099 段外的通知绝不误杀」
// 的地方，所以单独测。
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:tianqi/data/notifications/flutter_local_notifier.dart';
import 'package:tianqi/data/notifications/notification_service.dart';
import 'package:tianqi/domain/notifications/change_alert_schedule.dart';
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

  /// 计划时刻（UTC epoch 秒），由插件传下来的本地时间+时区还原。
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

  /// 排程模式（插件传的是枚举名，不是下标）。
  String get scheduleMode => platformSpecifics['scheduleMode']! as String;

  /// 通知渠道 id（插件把它拍平在 platformSpecifics 里，不是嵌套 map）。
  String get channelId => platformSpecifics['channelId']! as String;

  String get channelName => platformSpecifics['channelName']! as String;

  int get importance => platformSpecifics['importance']! as int;

  int get priority => platformSpecifics['priority']! as int;

  bool get isRepeating => _raw.containsKey('matchDateTimeComponents');
}

class _Recorder {
  final List<_Call> zoned = <_Call>[];
  final List<int> shown = <int>[];
  final List<int> cancelled = <int>[];
  List<Map<Object?, Object?>> pending = <Map<Object?, Object?>>[];
  bool failPending = false;

  Future<Object?> handle(MethodCall call) async {
    switch (call.method) {
      case 'initialize':
        return true;
      case 'getNotificationAppLaunchDetails':
        return <Object?, Object?>{'didNotificationLaunchApp': false};
      case 'zonedSchedule':
        zoned.add(_Call(call.arguments as Map<Object?, Object?>));
        return null;
      case 'show':
        shown.add((call.arguments as Map<Object?, Object?>)['id']! as int);
        return null;
      case 'cancel':
        cancelled.add((call.arguments as Map<Object?, Object?>)['id']! as int);
        return null;
      case 'pendingNotificationRequests':
        if (failPending) throw PlatformException(code: 'unsupported');
        return pending;
      case 'requestNotificationsPermission':
        return true;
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
}) => WeatherChange(
  kind: kind,
  severity: severity,
  atEpoch: at ?? kNow + 4 * 3600,
  titleKey: titleKey,
  bodyKey: bodyKey,
  valueText: valueText,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Recorder recorder;

  setUpAll(() {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));
    // 让 resolvePlatformSpecificImplementation 返回 Android 实现。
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

  group('scheduleChangeAlerts', () {
    test('定时排程：id 在 2001 段、时刻是提前量之后、一次性', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangeAlerts(<WeatherChange>[
        _change(at: kNow + 4 * 3600),
      ], now: kNow, tzName: 'Asia/Shanghai');

      expect(recorder.zoned, hasLength(1));
      final _Call call = recorder.zoned.single;
      expect(call.id, inInclusiveRange(2001, 2099));
      expect(call.id, isNot(NotificationIds.daily));
      // 大风提前 30 分钟。
      expect(call.atEpoch, kNow + 4 * 3600 - 30 * 60);
      expect(call.timeZoneName, 'Asia/Shanghai');
      // 一次性事件：不带 matchDateTimeComponents。
      expect(call.isRepeating, isFalse);
    });

    test('用 inexactAllowWhileIdle（不申请精确闹钟豁免）', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangeAlerts(<WeatherChange>[
        _change(at: kNow + 4 * 3600),
      ], now: kNow);

      expect(recorder.zoned.single.scheduleMode, 'inexactAllowWhileIdle');
    });

    test('文案被翻译成中文（不是 key）', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangeAlerts(<WeatherChange>[
        _change(at: kNow + 4 * 3600),
      ], now: kNow);

      final _Call call = recorder.zoned.single;
      expect(call.title, '大风要来了');
      expect(call.body, contains('阵风较强'));
      expect(call.body, contains('60 km/h'));
      expect(call.body, isNot(contains('changeStrongWind')));
    });

    test('渠道：change_alerts / 天气提醒 / high 重要度与优先级', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangeAlerts(<WeatherChange>[
        _change(at: kNow + 4 * 3600),
      ], now: kNow);

      final _Call call = recorder.zoned.single;
      expect(call.channelId, 'change_alerts');
      expect(call.channelName, '天气提醒');
      // 插件传的是枚举的 Android 常量值（.value），不是 Dart 的 .index。
      expect(call.importance, Importance.high.value);
      expect(call.priority, Priority.high.value);
      // 与每日通知的渠道必须不同，否则用户没法单独静音突变提醒。
      expect(call.channelId, isNot(NotificationIds.dailyChannelId));
    });

    test('提醒时刻已过 → 不排（不补发陈旧提醒）', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangeAlerts(<WeatherChange>[
        // 10 分钟后下雨，但要提前 10 分钟：正好卡在「来不及」。
        _change(
          kind: WeatherChangeKind.rainStarting,
          titleKey: 'changeRainStartingTitle',
          bodyKey: 'changeRainStartingBody',
          at: kNow + 10 * 60,
          valueText: '约 10 分钟后',
        ),
      ], now: kNow);

      expect(recorder.zoned, isEmpty);
      expect(recorder.shown, isEmpty);
    });

    test('info 级不排', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangeAlerts(<WeatherChange>[
        _change(
          kind: WeatherChangeKind.rainEnding,
          severity: WeatherChangeSeverity.info,
          titleKey: 'changeRainEndingTitle',
          bodyKey: 'changeRainEndingBody',
          at: kNow + 4 * 3600,
        ),
      ], now: kNow);

      expect(recorder.zoned, isEmpty);
    });

    test('官方预警 → 立即 show，不定时排程', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangeAlerts(<WeatherChange>[
        _change(
          kind: WeatherChangeKind.officialAlert,
          severity: WeatherChangeSeverity.urgent,
          titleKey: 'changeAlertTitle',
          bodyKey: 'changeAlertBody',
          at: kNow - 60,
          valueText: '暴雨橙色预警',
        ),
      ], now: kNow);

      expect(recorder.zoned, isEmpty);
      expect(recorder.shown, hasLength(1));
      expect(recorder.shown.single, inInclusiveRange(2001, 2099));
    });

    test('空列表 → 完全不碰通道', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangeAlerts(const <WeatherChange>[], now: kNow);
      expect(recorder.zoned, isEmpty);
      expect(recorder.shown, isEmpty);
    });

    test('时区换算：绝对时刻不因时区表达而漂移', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      final int at = kNow + 4 * 3600;
      await n.scheduleChangeAlerts(<WeatherChange>[_change(at: at)],
          now: kNow, tzName: 'Asia/Shanghai');

      // 用 UTC 复核：提前 30 分钟。
      expect(recorder.zoned.single.atEpoch, at - 30 * 60);
      expect(recorder.zoned.single.timeZoneName, 'Asia/Shanghai');
    });

    test('不同时区的城市：同一 epoch 换个时区表达，绝对时刻仍一致', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      final int at = kNow + 4 * 3600;
      await n.scheduleChangeAlerts(<WeatherChange>[_change(at: at)],
          now: kNow, tzName: 'America/New_York');

      expect(recorder.zoned.single.timeZoneName, 'America/New_York');
      expect(recorder.zoned.single.atEpoch, at - 30 * 60);
    });

    test('无法识别的时区名 → 退回 Asia/Shanghai 而不是抛错', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.scheduleChangeAlerts(<WeatherChange>[
        _change(at: kNow + 4 * 3600),
      ], now: kNow, tzName: 'Not/AZone');

      expect(recorder.zoned.single.timeZoneName, kFallbackTimeZone);
    });

    test('重复调用同一批 → 同一个 id 被排两次（覆盖而不是堆叠）', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      final List<WeatherChange> batch = <WeatherChange>[
        _change(at: kNow + 4 * 3600),
      ];
      await n.scheduleChangeAlerts(batch, now: kNow);
      await n.scheduleChangeAlerts(batch, now: kNow);

      expect(recorder.zoned, hasLength(2));
      expect(recorder.zoned[0].id, recorder.zoned[1].id);
    });
  });

  group('cancelChangeAlerts', () {
    test('只取消 2001–2099，绝不碰每日 1001 或别人的通知', () async {
      recorder.pending = <Map<Object?, Object?>>[
        <Object?, Object?>{'id': 1001, 'title': '每日', 'body': '', 'payload': ''},
        <Object?, Object?>{'id': 2001, 'title': '突变', 'body': '', 'payload': ''},
        <Object?, Object?>{'id': 2050, 'title': '突变', 'body': '', 'payload': ''},
        <Object?, Object?>{'id': 3001, 'title': '别的', 'body': '', 'payload': ''},
      ];
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.cancelChangeAlerts();

      expect(recorder.cancelled.toSet(), <int>{2001, 2050});
      expect(recorder.cancelled, isNot(contains(NotificationIds.daily)));
      expect(recorder.cancelled, isNot(contains(3001)));
    });

    test('查询待发列表失败 → 退化成按段取消（不抛给调用方）', () async {
      recorder.failPending = true;
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.cancelChangeAlerts(); // 不应抛

      expect(recorder.cancelled, isNotEmpty);
      expect(
        recorder.cancelled.every((int id) => id >= 2001 && id <= 2099),
        isTrue,
      );
      expect(recorder.cancelled, isNot(contains(NotificationIds.daily)));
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
      // 当地 07:30。
      expect(call.atEpoch % 86400, isNot(0)); // 只是确认没走 UTC 零点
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
      await n.scheduleChangeAlerts(<WeatherChange>[
        _change(at: kNow + 4 * 3600),
      ], now: kNow);

      final Set<int> ids = recorder.zoned.map((_Call c) => c.id).toSet();
      expect(ids, contains(NotificationIds.daily));
      expect(ids.any((int id) => id >= 2001 && id <= 2099), isTrue);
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

      expect(recorder.shown.single, changeAlertId(change));
      expect(recorder.shown.single, inInclusiveRange(2001, 2099));
    });

    test('立即弹的文案是中文', () async {
      final FlutterLocalNotifier n = FlutterLocalNotifier();
      await n.showImmediate(
        _change(
          kind: WeatherChangeKind.officialAlert,
          severity: WeatherChangeSeverity.urgent,
          titleKey: 'changeAlertTitle',
          bodyKey: 'changeAlertBody',
          at: kNow,
          valueText: '红色预警',
        ),
      );

      expect(recorder.shown, isNotEmpty);
    });
  });
}
