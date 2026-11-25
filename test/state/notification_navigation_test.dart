// S-5 点击跳转的**状态层**编排：热点击 / 冷启动补取 / 数据未就绪时先等。
//
// 这一层的三个坑（也正是这里要锁住的东西）：
// ① 冷启动时还没有订阅者，点击只存在于平台 launch details 里——不主动补取就永远丢；
// ② 冷启动时缓存还没读出来，若此刻就判定，会把「能定位到预警」误判成「定位不到」，
//    用户点预警却停在主屏；
// ③ 一次点击只能被消费一次，否则会推出两个一模一样的详情页。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/settings/settings_store.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/page_state.dart';
import 'package:tianqi/domain/models/snapshot.dart';
import 'package:tianqi/domain/models/weather_alert.dart';
import 'package:tianqi/domain/notifications/notification_tap.dart';
import 'package:tianqi/domain/policy/s02_weather_change.dart';
import 'package:tianqi/state/city_notifier.dart';
import 'package:tianqi/state/notification_navigation.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/state/weather_notifier.dart';

import '../fixtures/fake_notifier.dart';

const int kNow = 1795536000;

const Location kCityA = Location(
  id: 'cityA',
  name: '杭州',
  lat: 30.294,
  lon: 120.164,
  tz: 'Asia/Shanghai',
  admin1: '浙江',
);

const Location kCityB = Location(
  id: 'cityB',
  name: '厦门',
  lat: 24.479,
  lon: 118.089,
  tz: 'Asia/Shanghai',
  admin1: '福建',
);

class _FixedClock implements Clock {
  @override
  int now() => kNow;
}

/// 固定天气状态（可先给空数据、再切到有预警的数据，模拟冷启动缓存读取）。
class _FixedWeather extends WeatherNotifier {
  _FixedWeather(this._fixed);
  WeatherState _fixed;

  set value(WeatherState next) => _fixed = next;

  @override
  WeatherState build() => _fixed;
}

class _FixedCity extends CityNotifier {
  _FixedCity(this._fixed);
  final CityListState _fixed;

  @override
  CityListState build() => _fixed;
}

WeatherAlert _alert({String id = 'alert-1', String title = '暴雨橙色预警'}) =>
    WeatherAlert(
      id: id,
      title: title,
      severity: AlertSeverity.orange,
      startAt: kNow - 600,
      endAt: kNow + 6 * 3600,
      source: '杭州市气象台',
      description: '预计未来 6 小时降雨量将达 50 毫米以上。',
      issuedAt: kNow - 600,
    );

/// 一份只带预警分区的页面数据（其余分区为空，足够做导航决策）。
PageData _pageWithAlerts(List<WeatherAlert> alerts) => PageData(
  forecast: null,
  alerts: Section<List<WeatherAlert>>(data: alerts, fetchedAt: kNow),
);

NotificationTap _alertTap({
  String alertId = 'alert-1',
  String cityId = 'cityA',
  String? title = '暴雨橙色预警',
}) => NotificationTap(
  kind: WeatherChangeKind.officialAlert,
  alertId: alertId,
  cityId: cityId,
  title: title,
);

class _Env {
  _Env({
    NotificationTap? launchTap,
    bool throwOnLaunchTap = false,
    WeatherState weather = const WeatherState(),
    CityListState? cities,
  }) : notifier = FakeNotifier(
         launchTap: launchTap,
         throwOnLaunchTap: throwOnLaunchTap,
       ) {
    weatherNotifier = _FixedWeather(weather);
    container = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(MemoryKeyValueStore()),
        clockProvider.overrideWithValue(_FixedClock()),
        notificationServiceProvider.overrideWithValue(notifier),
        cityListProvider.overrideWith(
          () => _FixedCity(cities ?? _defaultCities),
        ),
        weatherNotifierProvider.overrideWith(() => weatherNotifier),
      ],
    );
    // 立刻构建一次：订阅点击流、补取冷启动点击都在 build() 里发生。
    // 不预热的话，测试里 emitTap 时还没有订阅者，点击会被广播流丢掉。
    container.read(notificationNavProvider);
  }

  static const CityListState _defaultCities = CityListState(
    records: <LocationRecord>[
      LocationRecord(location: kCityA, order: 0),
      LocationRecord(location: kCityB, order: 1),
    ],
    currentId: 'cityA',
    isInitialized: true,
  );

  final FakeNotifier notifier;
  late final _FixedWeather weatherNotifier;
  late final ProviderContainer container;

  NotificationNavNotifier get subject =>
      container.read(notificationNavProvider.notifier);

  NotificationNavState get state => container.read(notificationNavProvider);

  /// 换一份天气状态（模拟缓存读完 / 预警数据到达）。
  ///
  /// 直接改字段不会让 provider 重建，所以这里显式 invalidate：
  /// 这正是真实场景里「首屏数据到了、watch 的 provider 才推新值」的等价写法。
  void setWeather(WeatherState next) {
    weatherNotifier.value = next;
    container.invalidate(weatherNotifierProvider);
    container.read(weatherStateProvider);
  }

  /// 等一拍异步（冷启动补取是 unawaited 的）。
  Future<void> settle() async {
    for (var i = 0; i < 8; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  void dispose() => container.dispose();
}

WeatherState _readyWith(List<WeatherAlert> alerts) => WeatherState(
  location: kCityA,
  page: PageState(mode: PageMode.ready, data: _pageWithAlerts(alerts)),
);

void main() {
  group('热点击（App 已在前台）', () {
    test('收到 officialAlert 点击 → 决策是「预警详情」，并带上那条预警', () async {
      final _Env env = _Env(weather: _readyWith(<WeatherAlert>[_alert()]));
      addTearDown(env.dispose);
      await env.settle();

      env.notifier.emitTap(_alertTap());
      await env.settle();

      expect(env.state.hasPending, isTrue);
      final NotificationNavDecision? d = env.subject.pendingDecision();
      expect(d, isNotNull);
      expect(d!.destination, NotificationDestination.alertDetail);
      expect(d.alert?.id, 'alert-1');
    });

    test('收到其他类型点击 → 决策是「主屏」', () async {
      final _Env env = _Env(weather: _readyWith(<WeatherAlert>[_alert()]));
      addTearDown(env.dispose);
      await env.settle();

      env.notifier.emitTap(
        const NotificationTap(
          kind: WeatherChangeKind.rainStarting,
          cityId: 'cityA',
        ),
      );
      await env.settle();

      final NotificationNavDecision? d = env.subject.pendingDecision();
      expect(d, isNotNull);
      expect(d!.destination, NotificationDestination.home);
      expect(d.alert, isNull);
    });

    test('officialAlert 但数据里没有那条预警 → 主屏（不拿别的预警凑数）', () async {
      final _Env env = _Env(
        weather: _readyWith(<WeatherAlert>[_alert(id: 'alert-1')]),
      );
      addTearDown(env.dispose);
      await env.settle();

      env.notifier.emitTap(_alertTap(alertId: 'alert-zzz'));
      await env.settle();

      final NotificationNavDecision d = env.subject.pendingDecision()!;
      expect(d.destination, NotificationDestination.home);
      expect(d.alert, isNull);
    });

    test('预警属于别的城市（在列表里）→ 决策带 switchToCityId', () async {
      final _Env env = _Env(weather: _readyWith(<WeatherAlert>[]));
      addTearDown(env.dispose);
      await env.settle();

      env.notifier.emitTap(_alertTap(alertId: 'x', cityId: 'cityB'));
      await env.settle();

      final NotificationNavDecision d = env.subject.pendingDecision()!;
      expect(d.destination, NotificationDestination.home);
      expect(d.switchToCityId, 'cityB');
    });
  });

  group('一次点击只消费一次', () {
    test('consume 之后 pending 清空、handled +1，再问决策返回 null', () async {
      final _Env env = _Env(weather: _readyWith(<WeatherAlert>[_alert()]));
      addTearDown(env.dispose);
      await env.settle();

      env.notifier.emitTap(_alertTap());
      await env.settle();
      expect(env.state.hasPending, isTrue);

      env.subject.consume();
      expect(env.state.hasPending, isFalse);
      expect(env.state.handled, 1);
      expect(env.subject.pendingDecision(), isNull);
    });

    test('没有 pending 时 consume 是空操作（不会把 handled 越加越大）', () async {
      final _Env env = _Env(weather: _readyWith(const <WeatherAlert>[]));
      addTearDown(env.dispose);
      await env.settle();

      env.subject.consume();
      expect(env.state.handled, 0);
    });
  });

  group('冷启动补跳转', () {
    test('是通知拉起且能定位 → 决策是「预警详情」', () async {
      final _Env env = _Env(
        launchTap: _alertTap(),
        weather: _readyWith(<WeatherAlert>[_alert()]),
      );
      addTearDown(env.dispose);
      await env.settle();

      expect(env.notifier.launchTapCalls, 1, reason: '冷启动必须主动补取一次');
      expect(env.state.hasPending, isTrue);
      final NotificationNavDecision d = env.subject.pendingDecision()!;
      expect(d.destination, NotificationDestination.alertDetail);
      expect(d.alert?.id, 'alert-1');
    });

    test('冷启动时数据还没到 → 决策先返回 null（等，而不是退回主屏）', () async {
      final _Env env = _Env(launchTap: _alertTap());
      addTearDown(env.dispose);
      await env.settle();

      expect(env.state.hasPending, isTrue);
      expect(
        env.subject.pendingDecision(),
        isNull,
        reason: '官方预警且首屏数据未就绪时必须等待，不能提前判成主屏',
      );
    });

    test('数据随后到达 → 同一个 pending 能立刻算出预警详情', () async {
      final _Env env = _Env(launchTap: _alertTap());
      addTearDown(env.dispose);
      await env.settle();
      expect(env.subject.pendingDecision(), isNull);

      env.setWeather(_readyWith(<WeatherAlert>[_alert()]));
      final NotificationNavDecision d = env.subject.pendingDecision()!;
      expect(d.destination, NotificationDestination.alertDetail);
      expect(d.alert?.id, 'alert-1');
    });

    test('loading 中（冷启动读缓存）→ 等待，不给决策', () async {
      final _Env env = _Env(
        launchTap: _alertTap(),
        // PageMode.loading 但 data 已经有部分分区——真实合并阶段就是这样，
        // 此时 alerts 还没到。用 data != null 判断会在这里误判成「定位不到」。
        weather: WeatherState(
          page: PageState(
            mode: PageMode.loading,
            data: _pageWithAlerts(const <WeatherAlert>[]),
          ),
        ),
      );
      addTearDown(env.dispose);
      await env.settle();

      expect(env.subject.pendingDecision(), isNull);
    });

    test('致命错误（无缓存且请求失败）→ 不再等，直接回主屏', () async {
      final _Env env = _Env(
        launchTap: _alertTap(),
        weather: const WeatherState(
          page: PageState(mode: PageMode.fatal),
        ),
      );
      addTearDown(env.dispose);
      await env.settle();

      final NotificationNavDecision? d = env.subject.pendingDecision();
      expect(d, isNotNull, reason: '没有数据可等时要给用户一个落点');
      expect(d!.destination, NotificationDestination.home);
    });

    test('平台取 launch details 抛异常 → 不崩、没有 pending', () async {
      final _Env env = _Env(
        throwOnLaunchTap: true,
        weather: _readyWith(<WeatherAlert>[_alert()]),
      );
      addTearDown(env.dispose);
      await env.settle();

      expect(env.state.hasPending, isFalse);
      expect(env.subject.pendingDecision(), isNull);
    });

    test('不是通知拉起（launchTap 为 null）→ 没有 pending', () async {
      final _Env env = _Env(weather: _readyWith(<WeatherAlert>[_alert()]));
      addTearDown(env.dispose);
      await env.settle();

      expect(env.notifier.launchTapCalls, 1);
      expect(env.state.hasPending, isFalse);
    });

    test('每日通知冷启动 → 直接回主屏（不需要等数据）', () async {
      final _Env env = _Env(launchTap: NotificationTap.daily);
      addTearDown(env.dispose);
      await env.settle();

      expect(env.state.hasPending, isTrue);
      final NotificationNavDecision? d = env.subject.pendingDecision();
      expect(d, isNotNull);
      expect(d!.destination, NotificationDestination.home);
    });
  });
}
