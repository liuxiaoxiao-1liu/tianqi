// S-4 设置页「天气提醒」：分区存在、总开关联动置灰、敏感度可改、分类型开关写对集合。
//
// 这几条断言针对的是**容易悄悄坏掉**的地方，而不是「能不能渲染」：
// ① 总开关关掉后子项只是看起来灰了、其实还能点（用户改完设置以为生效了）；
// ② 敏感度点了以后 chip 亮了但 settings 没变（回调接错 provider）；
// ③ 「降雨」是一个开关、底层是 rainStarting + rainEnding 两个值，
//    只关一半的话判定层仍会为另一半发通知。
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
import 'package:tianqi/domain/models/settings.dart';
import 'package:tianqi/domain/policy/s02_weather_change.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/state/settings_notifier.dart';
import 'package:tianqi/ui/screens/settings_screen.dart';
import 'package:tianqi/ui/strings.dart';

import '../fixtures/consent_fixture.dart';
import '../fixtures/fake_provider.dart';
import '../fixtures/forecast_fixture.dart';

const int _kNow = 1794671100;

ForecastData _forecast() => ForecastData.fromApiJson(
  validForecastJson(startTime: _kNow - 2 * 3600, hours: 48, days: 10),
);

class _Harness {
  _Harness() : store = MemoryKeyValueStore(), clock = FixedClock(_kNow) {
    final KeyValueCacheStore cache = KeyValueCacheStore(
      store: store,
      clock: clock,
    );
    provider = FakeWeatherProvider(forecast: _forecast());
    repo = WeatherRepository(
      provider: provider,
      cache: cache,
      clock: clock,
      sleeper: (_) async {},
      budget: RequestBudget(clock: clock),
    );
  }

  final MemoryKeyValueStore store;
  final FixedClock clock;
  late final FakeWeatherProvider provider;
  late final WeatherRepository repo;

  /// 打开 App 并进入设置页。
  Future<ProviderContainer> pumpSettings(WidgetTester tester) async {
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
        ],
        child: const WeatherApp(),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    await tester.tap(find.byTooltip(UiStrings.settingsTitle));
    await tester.pumpAndSettle();

    final Finder screen = find.byType(SettingsScreen);
    expect(screen, findsOneWidget, reason: '应已进入设置页');
    return ProviderScope.containerOf(tester.element(screen));
  }
}

/// 把「天气提醒」区滚进视野（设置页较长，直接 tap 会点空）。
Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    200,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.pumpAndSettle();
}

/// 定位某个分组开关（按标题文字找 SwitchListTile）。
Finder _kindTile(String title) => find.widgetWithText(SwitchListTile, title);

bool _tileValue(WidgetTester tester, Finder tile) =>
    tester.widget<SwitchListTile>(tile).value;

bool _tileEnabled(WidgetTester tester, Finder tile) =>
    tester.widget<SwitchListTile>(tile).onChanged != null;

bool _chipEnabled(WidgetTester tester, String label) =>
    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label))
        .onSelected !=
    null;

void main() {
  setUpAll(tz_data.initializeTimeZones);

  testWidgets('天气提醒区存在，且默认全开、敏感度为标准', (tester) async {
    final _Harness h = _Harness();
    final ProviderContainer c = await h.pumpSettings(tester);

    await _scrollTo(tester, find.text(UiStrings.changeSection));
    expect(find.text(UiStrings.changeSection), findsOneWidget);
    expect(find.text(UiStrings.changeMasterHint), findsOneWidget);

    // 6 个分组开关都在，且默认都是「开」。
    for (final String label in <String>[
      UiStrings.changeKindRain,
      UiStrings.changeKindTemperature,
      UiStrings.changeKindWind,
      UiStrings.changeKindVisibility,
      UiStrings.changeKindAqi,
      UiStrings.changeKindAlert,
    ]) {
      await _scrollTo(tester, _kindTile(label));
      expect(_kindTile(label), findsOneWidget, reason: '缺少分组开关：$label');
      expect(_tileValue(tester, _kindTile(label)), isTrue, reason: label);
      expect(_tileEnabled(tester, _kindTile(label)), isTrue, reason: label);
    }

    final AppSettings s = c.read(settingsProvider);
    expect(s.changeAlertsEnabled, isTrue);
    expect(s.alertSensitivity, AlertSensitivity.standard);
    expect(s.disabledChangeKinds, isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('总开关关闭 → 敏感度与分类型开关全部置灰，且点了也不改设置', (tester) async {
    final _Harness h = _Harness();
    final ProviderContainer c = await h.pumpSettings(tester);

    await _scrollTo(
      tester,
      find.widgetWithText(SwitchListTile, UiStrings.changeMaster),
    );
    await tester.tap(
      find.widgetWithText(SwitchListTile, UiStrings.changeMaster),
    );
    await tester.pumpAndSettle();

    expect(c.read(settingsProvider).changeAlertsEnabled, isFalse);

    // 敏感度三颗胶囊都不可点。
    await _scrollTo(tester, find.text(UiStrings.changeSensitivityHint));
    for (final String label in <String>[
      UiStrings.changeSensitivityConservative,
      UiStrings.changeSensitivityStandard,
      UiStrings.changeSensitivitySensitive,
    ]) {
      expect(_chipEnabled(tester, label), isFalse, reason: '总开关关闭时「$label」应禁用');
    }

    // 分类型开关同样不可点。
    await _scrollTo(tester, _kindTile(UiStrings.changeKindWind));
    expect(_tileEnabled(tester, _kindTile(UiStrings.changeKindWind)), isFalse);

    // 点一下仍然不生效——置灰必须是**真的**禁用，而不只是变淡。
    await tester.tap(
      find.widgetWithText(ChoiceChip, UiStrings.changeSensitivitySensitive),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(
      c.read(settingsProvider).alertSensitivity,
      AlertSensitivity.standard,
      reason: '禁用状态下点胶囊不应改设置',
    );

    // 重新打开总开关 → 子项恢复可点。
    await _scrollTo(
      tester,
      find.widgetWithText(SwitchListTile, UiStrings.changeMaster),
    );
    await tester.tap(
      find.widgetWithText(SwitchListTile, UiStrings.changeMaster),
    );
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.text(UiStrings.changeSensitivityHint));
    expect(
      _chipEnabled(tester, UiStrings.changeSensitivitySensitive),
      isTrue,
      reason: '总开关重新打开后敏感度应恢复可点',
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('切换敏感度 → settings.alertSensitivity 跟着变并落盘', (tester) async {
    final _Harness h = _Harness();
    final ProviderContainer c = await h.pumpSettings(tester);

    await _scrollTo(
      tester,
      find.widgetWithText(ChoiceChip, UiStrings.changeSensitivitySensitive),
    );
    await tester.tap(
      find.widgetWithText(ChoiceChip, UiStrings.changeSensitivitySensitive),
    );
    await tester.pumpAndSettle();
    expect(
      c.read(settingsProvider).alertSensitivity,
      AlertSensitivity.sensitive,
    );

    await tester.tap(
      find.widgetWithText(ChoiceChip, UiStrings.changeSensitivityConservative),
    );
    await tester.pumpAndSettle();
    expect(
      c.read(settingsProvider).alertSensitivity,
      AlertSensitivity.conservative,
    );

    // 必须写到本机：重启后不能回到默认值。
    final AppSettings saved = await c.read(settingsStoreProvider).read();
    expect(saved.alertSensitivity, AlertSensitivity.conservative);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('关闭「降雨」→ 两个降雨类型一起进 disabledChangeKinds', (tester) async {
    final _Harness h = _Harness();
    final ProviderContainer c = await h.pumpSettings(tester);

    await _scrollTo(tester, _kindTile(UiStrings.changeKindRain));
    // 分组开关关掉前是「开」。
    expect(_tileValue(tester, _kindTile(UiStrings.changeKindRain)), isTrue);
    await tester.tap(_kindTile(UiStrings.changeKindRain));
    await tester.pumpAndSettle();

    final Set<WeatherChangeKind> disabled = c
        .read(settingsProvider)
        .disabledChangeKinds;
    expect(disabled, contains(WeatherChangeKind.rainStarting));
    expect(
      disabled,
      contains(WeatherChangeKind.rainEnding),
      reason: '「降雨」是一个开关，不能只关掉 half',
    );
    expect(_tileValue(tester, _kindTile(UiStrings.changeKindRain)), isFalse);

    // 再打开 → 两个都移除。
    await tester.tap(_kindTile(UiStrings.changeKindRain));
    await tester.pumpAndSettle();
    expect(c.read(settingsProvider).disabledChangeKinds, isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('关闭一个类型不影响其他类型', (tester) async {
    final _Harness h = _Harness();
    final ProviderContainer c = await h.pumpSettings(tester);

    await _scrollTo(tester, _kindTile(UiStrings.changeKindAqi));
    await tester.tap(_kindTile(UiStrings.changeKindAqi));
    await tester.pumpAndSettle();

    final Set<WeatherChangeKind> disabled = c
        .read(settingsProvider)
        .disabledChangeKinds;
    expect(disabled, <WeatherChangeKind>{WeatherChangeKind.airQualityWorse});
    expect(_tileValue(tester, _kindTile(UiStrings.changeKindAqi)), isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  // notifier 层：分组开关只写一次盘、且不动未涉及的 key。
  test('SettingsNotifier.toggleChangeKind 只增删指定 key，并保留其余', () {
    final ProviderContainer c = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(MemoryKeyValueStore()),
      ],
    );
    addTearDown(c.dispose);

    final SettingsNotifier n = c.read(settingsProvider.notifier);

    n.setChangeKinds(<WeatherChangeKind>[
      WeatherChangeKind.rainStarting,
      WeatherChangeKind.rainEnding,
    ], enabled: false);
    n.toggleChangeKind(WeatherChangeKind.strongWind, enabled: false);

    expect(c.read(settingsProvider).disabledChangeKinds, <WeatherChangeKind>{
      WeatherChangeKind.rainStarting,
      WeatherChangeKind.rainEnding,
      WeatherChangeKind.strongWind,
    });

    n.toggleChangeKind(WeatherChangeKind.strongWind, enabled: true);
    expect(c.read(settingsProvider).disabledChangeKinds, <WeatherChangeKind>{
      WeatherChangeKind.rainStarting,
      WeatherChangeKind.rainEnding,
    });

    n.setChangeAlertsEnabled(false);
    n.setAlertSensitivity(AlertSensitivity.conservative);
    final AppSettings s = c.read(settingsProvider);
    expect(s.changeAlertsEnabled, isFalse);
    expect(s.alertSensitivity, AlertSensitivity.conservative);
    // 关总开关不清空分类型记录：重新打开时用户的取舍还在。
    expect(s.disabledChangeKinds, hasLength(2));
  });
}
