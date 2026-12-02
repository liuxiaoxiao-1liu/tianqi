// P2-2：每日通知的状态编排（用 FakeNotifier + ProviderContainer，零网络/零平台通道）。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/notifications/notification_service.dart';
import 'package:tianqi/data/settings/settings_store.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/settings.dart';
import 'package:tianqi/domain/models/snapshot.dart';
import 'package:tianqi/domain/notifications/daily_summary.dart';
import 'package:tianqi/domain/time/t01_time_base.dart';
import 'package:tianqi/domain/view/build_view_data.dart';
import 'package:tianqi/domain/view/view_data.dart';
import 'package:tianqi/state/city_notifier.dart';
import 'package:tianqi/state/notification_notifier.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/state/weather_notifier.dart';

import '../fixtures/fake_notifier.dart';
import '../fixtures/forecast_fixture.dart';

const int kDayStart = 1794672000;
const int kNow = kDayStart + 10 * 3600;

/// 用测试夹具造一份真实 ViewData（验证「刷新后用最新内容重排」）。
ViewData fixtureView() => buildViewData(
  forecast: Section<ForecastData>(
    data: ForecastData.fromApiJson(validForecastJson(startTime: kDayStart)),
    fetchedAt: kNow,
  ),
  location: kHangzhou,
  settings: const AppSettings(),
  now: kNow,
  timeBase: TimeBase(),
);

const Location kHangzhou = Location(
  id: 'geo:30.294,120.164',
  name: '杭州',
  lat: 30.294,
  lon: 120.164,
  tz: 'Asia/Shanghai',
  admin1: '浙江',
);

/// 固定天气状态（view = null），避免触发真实仓库/定位。
class _FixedWeatherNotifier extends WeatherNotifier {
  _FixedWeatherNotifier(this._fixed);

  final WeatherState _fixed;

  @override
  WeatherState build() => _fixed;
}

/// 固定城市列表（只提供当前城市时区）。
class _FixedCityNotifier extends CityNotifier {
  _FixedCityNotifier(this._fixed);

  final CityListState _fixed;

  @override
  CityListState build() => _fixed;
}

class _Env {
  _Env({bool permissionGranted = true, String? savedJson}) {
    store = MemoryKeyValueStore(
      savedJson == null
          ? null
          : <String, String>{'notify:daily': savedJson},
    );
    notifier = FakeNotifier(permissionGranted: permissionGranted);
    container = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(store),
        notificationServiceProvider.overrideWithValue(notifier),
        cityListProvider.overrideWith(
          () => _FixedCityNotifier(
            const CityListState(
              records: <LocationRecord>[
                LocationRecord(location: kHangzhou, order: 0),
              ],
              currentId: 'geo:30.294,120.164',
              isInitialized: true,
            ),
          ),
        ),
        weatherNotifierProvider.overrideWith(
          () => _FixedWeatherNotifier(const WeatherState()),
        ),
      ],
    );
  }

  late final MemoryKeyValueStore store;
  late final FakeNotifier notifier;
  late final ProviderContainer container;

  NotificationNotifier get subject =>
      container.read(notificationProvider.notifier);

  NotificationState get state => container.read(notificationProvider);

  /// 等待本地设置读完（真实异步，不 mock 时间）。
  Future<NotificationState> waitLoaded() async {
    final Stopwatch sw = Stopwatch()..start();
    while (sw.elapsed < const Duration(seconds: 2)) {
      final NotificationState s = container.read(notificationProvider);
      if (s.isLoaded) return s;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return container.read(notificationProvider);
  }
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  test('默认关闭、时间固定 07:30，未开启时不落盘排程', () async {
    final _Env env = _Env();
    addTearDown(env.container.dispose);

    final NotificationState state = await env.waitLoaded();

    expect(state.isLoaded, isTrue);
    expect(state.enabled, isFalse);
    expect(state.hour, 7);
    expect(state.minute, 30);
    expect(state.lastError, isNull);
    expect(env.notifier.scheduled, isEmpty);
    expect(env.notifier.cancelCalls, 0);
    expect(await env.store.getString('notify:daily'), isNull);
  });

  test('打开 → 申请权限成功 → 立刻排 07:30 并持久化', () async {
    final _Env env = _Env();
    addTearDown(env.container.dispose);
    await env.waitLoaded();

    final bool ok = await env.subject.setEnabled(true);

    expect(ok, isTrue);
    expect(env.state.enabled, isTrue);
    expect(env.notifier.permissionCalls, 1);
    expect(env.notifier.initCalls, greaterThanOrEqualTo(1));
    expect(env.notifier.scheduled, hasLength(1));

    final FakeScheduledNotification scheduled = env.notifier.last!;
    expect(scheduled.hour, 7);
    expect(scheduled.minute, 30);
    expect(scheduled.title, kDailySummaryTitle);
    // 该测试没有天气 view → 中性兜底正文（绝不含坐标）。
    expect(scheduled.body, kDailySummaryFallbackBody);
    expect(scheduled.tzName, 'Asia/Shanghai');

    final String? raw = await env.store.getString('notify:daily');
    expect(raw, isNotNull);
    expect(raw, contains('"enabled":true'));
    expect(raw, contains('"hour":7'));
    expect(raw, contains('"minute":30'));
  });

  test('关闭 → 取消每日通知并持久化关闭状态', () async {
    final _Env env = _Env();
    addTearDown(env.container.dispose);
    await env.waitLoaded();
    await env.subject.setEnabled(true);

    final bool ok = await env.subject.setEnabled(false);

    expect(ok, isTrue);
    expect(env.state.enabled, isFalse);
    expect(env.notifier.cancelCalls, 1);
    final String? raw = await env.store.getString('notify:daily');
    expect(raw, isNotNull);
    expect(raw, contains('"enabled":false'));
  });

  test('权限被拒 → 开关回滚为关闭、不排程、暴露一句错误', () async {
    final _Env env = _Env(permissionGranted: false);
    addTearDown(env.container.dispose);
    await env.waitLoaded();

    final bool ok = await env.subject.setEnabled(true);

    expect(ok, isFalse);
    expect(env.state.enabled, isFalse, reason: '拒绝后开关必须回滚');
    expect(env.state.lastError, NotificationError.permissionDenied);
    expect(env.notifier.scheduled, isEmpty);
    expect(env.notifier.cancelCalls, 0);

    final String? raw = await env.store.getString('notify:daily');
    expect(raw, isNotNull);
    expect(raw, contains('"enabled":false'));
  });

  test('启动时本地已开启 → 自动恢复排程（07:30）', () async {
    final _Env env = _Env(
      savedJson: '{"enabled":true,"hour":7,"minute":30}',
    );
    addTearDown(env.container.dispose);
    final NotificationState state = await env.waitLoaded();

    expect(state.enabled, isTrue);
    // 恢复是异步的，等排程出现。
    final Stopwatch sw = Stopwatch()..start();
    while (env.notifier.scheduled.isEmpty && sw.elapsed < const Duration(seconds: 2)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(env.notifier.last, isNotNull);
    expect(env.notifier.last!.hour, 7);
    expect(env.notifier.last!.minute, 30);
    expect(env.notifier.last!.tzName, 'Asia/Shanghai');
    expect(env.notifier.permissionCalls, 0, reason: '启动恢复不应弹权限框');
  });

  test('天气刷新成功且开关开启 → 用最新内容重排（仍是 07:30）', () async {
    final _Env env = _Env();
    addTearDown(env.container.dispose);
    await env.waitLoaded();
    await env.subject.setEnabled(true);

    final ViewData view = fixtureView();
    await env.subject.onWeatherUpdated(view);

    final FakeScheduledNotification scheduled = env.notifier.last!;
    expect(scheduled.hour, 7);
    expect(scheduled.minute, 30);
    expect(
      scheduled.body,
      buildDailySummary(
        cityName: view.cityName,
        tempLabel: view.tempLabel,
        conditionLabel: view.conditionLabel,
        highLowLabel: view.highLowLabel,
      ).body,
    );
    expect(scheduled.body, contains(view.cityName));
    // 通知正文不含坐标（即使城市来自「当前位置」）。
    expect(scheduled.body, isNot(contains('30.29')));
    expect(scheduled.body, isNot(contains('geo:')));

    // 关闭后不再随天气刷新排程。
    await env.subject.setEnabled(false);
    final int before = env.notifier.scheduled.length;
    await env.subject.onWeatherUpdated(view);
    expect(env.notifier.scheduled.length, before, reason: '开关关闭时不再排程');
  });

  // ---------------------------------------------------------------------------
  // 1.8.0：系统侧状态与旧渠道迁移
  // ---------------------------------------------------------------------------
  group('1.8.0 系统状态自检', () {
    test('启动读完设置后会自动查一次系统状态', () async {
      final _Env env = _Env();
      addTearDown(env.container.dispose);

      env.notifier.systemStatusValue = const NotificationSystemStatus(
        enabled: false,
      );
      await env.waitLoaded();
      // 查询是在 _restore 里 await 的，等它落进 state。
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(env.notifier.systemStatusCalls, greaterThan(0));
      expect(env.state.system.enabled, isFalse);
      expect(env.state.needsSystemAttention, isTrue);
    });

    test('渠道被降级时报出来（权限还在，但收不到）', () async {
      final _Env env = _Env();
      addTearDown(env.container.dispose);

      env.notifier.systemStatusValue = const NotificationSystemStatus(
        enabled: true,
        mutedChannelIds: <String>[NotificationIds.changeAlertChannelId],
      );
      await env.waitLoaded();
      await env.subject.refreshSystemStatus();

      expect(env.state.needsSystemAttention, isTrue);
      expect(env.state.lastError, isNull, reason: '这不是本次动作失败');
    });

    test('一切正常时不打扰用户', () async {
      final _Env env = _Env();
      addTearDown(env.container.dispose);

      env.notifier.systemStatusValue = NotificationSystemStatus.unknown;
      await env.waitLoaded();
      await env.subject.refreshSystemStatus();

      expect(env.state.needsSystemAttention, isFalse);
    });

    test('查询抛异常时不改变现状（不能因为「查不到」就报警）', () async {
      final _Env env = _Env();
      addTearDown(env.container.dispose);
      await env.waitLoaded();

      final NotificationSystemStatus before = env.state.system;
      env.notifier.throwOnSystemStatus = true;
      await env.subject.refreshSystemStatus();

      expect(env.state.system, before);
    });
  });

  group('1.8.0 旧渠道迁移', () {
    test('migrateLegacyChannels 会初始化并删旧渠道', () async {
      final _Env env = _Env();
      addTearDown(env.container.dispose);
      await env.waitLoaded();

      await env.subject.migrateLegacyChannels();
      expect(env.notifier.deletedLegacyCalls, greaterThan(0));
    });

    test('删渠道失败不抛给调用方', () async {
      final _Env env = _Env();
      addTearDown(env.container.dispose);
      await env.waitLoaded();

      env.notifier.throwOnDeleteLegacy = true;
      // 不应该抛。
      await env.subject.migrateLegacyChannels();
    });
  });

  group('1.8.0 打开系统通知设置', () {
    test('成功 → true', () async {
      final _Env env = _Env();
      addTearDown(env.container.dispose);
      await env.waitLoaded();

      expect(await env.subject.openSystemNotificationSettings(), isTrue);
      expect(env.notifier.openSettingsCalls, 1);
    });

    test('系统没有这个入口 → false（UI 据此改提示）', () async {
      final _Env env = _Env();
      addTearDown(env.container.dispose);
      await env.waitLoaded();

      env.notifier.openSettingsResult = false;
      expect(await env.subject.openSystemNotificationSettings(), isFalse);
    });
  });
}
