// S-5 端到端：点通知真的会把用户送到对的页面。
//
// 只断言「决策对不对」是不够的——决策对了但桥没接上（忘了包 widget、
// build 阶段 push 抛异常、push 到 pages 里却立刻被 pop）用户还是什么都看不到。
// 这里从真实的 WeatherApp 出发，用 FakeNotifier 推一次真实点击，然后检查
// 屏幕上是 AlertDetailScreen 还是主屏。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tz_data;

import 'package:tianqi/app.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/cache/cache_store.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/health/request_budget.dart';
import 'package:tianqi/data/location/position_source.dart';
import 'package:tianqi/data/repository/weather_repository.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/models/legal_consent.dart';
import 'package:tianqi/domain/models/weather_alert.dart';
import 'package:tianqi/domain/notifications/notification_tap.dart';
import 'package:tianqi/domain/policy/s02_weather_change.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/ui/screens/alert_detail_screen.dart';
import 'package:tianqi/ui/screens/home_screen.dart';
import 'package:tianqi/ui/screens/settings_screen.dart';
import 'package:tianqi/ui/strings.dart';

import '../fixtures/consent_fixture.dart';
import '../fixtures/fake_notifier.dart';
import '../fixtures/fake_provider.dart';
import '../fixtures/forecast_fixture.dart';

const int _kNow = 1794671100;

ForecastData _forecast() => ForecastData.fromApiJson(
  validForecastJson(startTime: _kNow - 2 * 3600, hours: 48, days: 10),
);

WeatherAlert _alert({String id = 'alert-1'}) => WeatherAlert(
  id: id,
  title: '暴雨橙色预警',
  severity: AlertSeverity.orange,
  startAt: _kNow - 600,
  endAt: _kNow + 6 * 3600,
  source: '杭州市气象台',
  description: '预计未来 6 小时降雨量将达 50 毫米以上，请注意防范。',
  issuedAt: _kNow - 600,
);

class _Harness {
  _Harness({this.launchTap, this.alerts = const <WeatherAlert>[]})
    : store = MemoryKeyValueStore(),
      clock = FixedClock(_kNow) {
    final KeyValueCacheStore cache = KeyValueCacheStore(
      store: store,
      clock: clock,
    );
    provider = FakeWeatherProvider(
      forecast: _forecast(),
      alerts: alerts,
    );
    repo = WeatherRepository(
      provider: provider,
      cache: cache,
      clock: clock,
      sleeper: (_) async {},
      budget: RequestBudget(clock: clock),
    );
  }

  final NotificationTap? launchTap;
  final List<WeatherAlert> alerts;
  final MemoryKeyValueStore store;
  final FixedClock clock;
  final FakeNotifier notifier = FakeNotifier();
  late final FakeWeatherProvider provider;
  late final WeatherRepository repo;

  Future<void> pumpApp(WidgetTester tester) async {
    notifier.launchTap = launchTap;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          keyValueStoreProvider.overrideWithValue(store),
          consentProvider.overrideWith(
            () => DecidedConsentNotifier(ConsentStatus.full),
          ),
          clockProvider.overrideWithValue(clock),
          positionSourceProvider.overrideWithValue(
            FakePositionSource(position: const GeoPoint(30.294, 120.164)),
          ),
          weatherProviderProvider.overrideWithValue(provider),
          repositoryProvider.overrideWithValue(repo),
          notificationServiceProvider.overrideWithValue(notifier),
        ],
        child: const WeatherApp(),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
  }
}

void main() {
  setUpAll(tz_data.initializeTimeZones);

  testWidgets('热点击 officialAlert → 打开预警详情页，且显示那条预警的正文', (tester) async {
    final _Harness h = _Harness(alerts: <WeatherAlert>[_alert()]);
    await h.pumpApp(tester);
    expect(find.byType(HomeScreen), findsWidgets);

    h.notifier.emitTap(
      NotificationTap(
        kind: WeatherChangeKind.officialAlert,
        alertId: 'alert-1',
        cityId: 'geo:30.294,120.164',
        title: '暴雨橙色预警',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AlertDetailScreen), findsOneWidget);
    expect(find.text(UiStrings.alertDetailTitle), findsOneWidget);
    // 正文来自真实模型，证明定位到的是那一条、不是拿第一条凑数。
    expect(find.textContaining('50 毫米以上'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('officialAlert 定位不到那条预警 → 停在主屏（不推详情页）', (tester) async {
    final _Harness h = _Harness(alerts: <WeatherAlert>[_alert()]);
    await h.pumpApp(tester);

    h.notifier.emitTap(
      const NotificationTap(
        kind: WeatherChangeKind.officialAlert,
        alertId: 'alert-does-not-exist',
        title: '已经不存在的预警',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AlertDetailScreen), findsNothing);
    expect(find.byType(HomeScreen), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('热点击其他类型（降雨）→ 停在主屏', (tester) async {
    final _Harness h = _Harness(alerts: <WeatherAlert>[_alert()]);
    await h.pumpApp(tester);

    h.notifier.emitTap(
      const NotificationTap(
        kind: WeatherChangeKind.rainStarting,
        cityId: 'geo:30.294,120.164',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AlertDetailScreen), findsNothing);
    expect(find.byType(HomeScreen), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('停在设置页时点通知 → pop 回主屏', (tester) async {
    final _Harness h = _Harness(alerts: <WeatherAlert>[_alert()]);
    await h.pumpApp(tester);

    await tester.tap(find.byTooltip(UiStrings.settingsTitle));
    await tester.pumpAndSettle();
    expect(find.text(UiStrings.settingsTitle), findsWidgets);

    h.notifier.emitTap(
      const NotificationTap(
        kind: WeatherChangeKind.strongWind,
        cityId: 'geo:30.294,120.164',
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    // 设置页必须被弹掉；主屏在被覆盖时是 offstage 的，所以不跳过 offstage 才找得到。
    expect(find.byType(SettingsScreen), findsNothing);
    expect(
      find.byType(HomeScreen, skipOffstage: false),
      findsWidgets,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('冷启动（被点通知拉起）→ 直接进预警详情页', (tester) async {
    final _Harness h = _Harness(
      alerts: <WeatherAlert>[_alert()],
      launchTap: const NotificationTap(
        kind: WeatherChangeKind.officialAlert,
        alertId: 'alert-1',
        title: '暴雨橙色预警',
      ),
    );
    await h.pumpApp(tester);

    expect(find.byType(AlertDetailScreen), findsOneWidget);
    expect(find.textContaining('50 毫米以上'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('冷启动且不是通知拉起 → 停在主屏，不推任何页面', (tester) async {
    final _Harness h = _Harness(alerts: <WeatherAlert>[_alert()]);
    await h.pumpApp(tester);

    expect(find.byType(AlertDetailScreen), findsNothing);
    expect(find.byType(HomeScreen), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('同一帧连续两次点击 → 只推一个详情页（不会叠两层）', (tester) async {
    final _Harness h = _Harness(alerts: <WeatherAlert>[_alert()]);
    await h.pumpApp(tester);

    final NotificationTap tap = NotificationTap(
      kind: WeatherChangeKind.officialAlert,
      alertId: 'alert-1',
    );
    h.notifier.emitTap(tap);
    h.notifier.emitTap(tap);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDetailScreen), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
