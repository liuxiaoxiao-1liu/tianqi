// S-3 突变通知的纯函数层测试：文案映射 / 打扰策略 / 排程计划 / 去重存储。
//
// 全都构造在内存里，不联网、不读时钟、不碰平台通道。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/notifications/change_alert_store.dart';
import 'package:tianqi/domain/notifications/change_alert_policy.dart';
import 'package:tianqi/domain/notifications/change_alert_schedule.dart';
import 'package:tianqi/domain/notifications/change_message.dart';
import 'package:tianqi/domain/policy/s02_weather_change.dart';
import 'package:tianqi/ui/strings.dart';

/// 基准时刻：2026-11-25T00:00+08:00 = 2026-11-24T16:00Z。
const int kNow = 1795536000;

WeatherChange _change({
  WeatherChangeKind kind = WeatherChangeKind.rainStarting,
  WeatherChangeSeverity severity = WeatherChangeSeverity.warning,
  int? at,
  String? valueText,
  String? dedupeKey,
}) => WeatherChange(
  kind: kind,
  severity: severity,
  atEpoch: at ?? kNow + 3600,
  titleKey: 'changeRainStartingTitle',
  bodyKey: 'changeRainStartingBody',
  valueText: valueText,
  dedupeKey: dedupeKey,
);

void main() {
  group('文案映射（domain 纯函数）', () {
    test('每个 key 都能翻出非空中文，且不含 key 本身', () {
      for (final MapEntry<String, String> e in kChangeTitleTexts.entries) {
        expect(e.value.trim(), isNotEmpty, reason: '标题 ${e.key} 不能为空');
        expect(e.value, isNot(contains('change')), reason: '标题 ${e.key} 漏翻译');
      }
      for (final MapEntry<String, String> e in kChangeBodyTexts.entries) {
        expect(e.value.trim(), isNotEmpty, reason: '正文 ${e.key} 不能为空');
        expect(e.value, isNot(contains('change')), reason: '正文 ${e.key} 漏翻译');
      }
    });

    // 这一条是「两边一起改」的守门员：domain 的文案表与 ui/strings.dart
    // 里的常量必须逐字一致，否则通知栏里会出现和设置页不一样的说法。
    test('domain 文案表与 UiStrings 常量逐字一致', () {
      expect(kChangeTitleTexts['changeRainStartingTitle'],
          UiStrings.changeRainStartingTitle);
      expect(kChangeTitleTexts['changeRainEndingTitle'],
          UiStrings.changeRainEndingTitle);
      expect(kChangeTitleTexts['changeTempDropTitle'],
          UiStrings.changeTempDropTitle);
      expect(kChangeTitleTexts['changeTempRiseTitle'],
          UiStrings.changeTempRiseTitle);
      expect(kChangeTitleTexts['changeStrongWindTitle'],
          UiStrings.changeStrongWindTitle);
      expect(kChangeTitleTexts['changeLowVisibilityTitle'],
          UiStrings.changeLowVisibilityTitle);
      expect(kChangeTitleTexts['changeAqiWorseTitle'],
          UiStrings.changeAqiWorseTitle);
      expect(kChangeTitleTexts['changeAlertTitle'], UiStrings.changeAlertTitle);

      expect(kChangeBodyTexts['changeRainStartingBody'],
          UiStrings.changeRainStartingBody);
      expect(kChangeBodyTexts['changeRainEndingBody'],
          UiStrings.changeRainEndingBody);
      expect(kChangeBodyTexts['changeTempDropBody'],
          UiStrings.changeTempDropBody);
      expect(kChangeBodyTexts['changeTempRiseBody'],
          UiStrings.changeTempRiseBody);
      expect(kChangeBodyTexts['changeStrongWindBody'],
          UiStrings.changeStrongWindBody);
      expect(kChangeBodyTexts['changeLowVisibilityBody'],
          UiStrings.changeLowVisibilityBody);
      expect(kChangeBodyTexts['changeAqiWorseBody'],
          UiStrings.changeAqiWorseBody);
      expect(kChangeBodyTexts['changeAlertBody'], UiStrings.changeAlertBody);
    });

    test('valueText 非空时补在正文括号里', () {
      final ChangeMessage m = buildChangeMessage(
        titleKey: 'changeRainStartingTitle',
        bodyKey: 'changeRainStartingBody',
        valueText: '约 30 分钟后',
      );
      expect(m.title, UiStrings.changeRainStartingTitle);
      expect(m.body, contains(UiStrings.changeRainStartingBody));
      expect(m.body, contains('约 30 分钟后'));
    });

    test('valueText 为空/null 时不加空括号', () {
      for (final String? v in <String?>[null, '', '   ']) {
        final ChangeMessage m = buildChangeMessage(
          titleKey: 'changeRainEndingTitle',
          bodyKey: 'changeRainEndingBody',
          valueText: v,
        );
        expect(m.body, UiStrings.changeRainEndingBody);
        expect(m.body, isNot(contains('（）')));
        expect(m.body, isNot(contains('()')));
      }
    });

    test('未知 key 走兜底而不是空字符串（新增类型忘了加文案也不会发空通知）', () {
      final ChangeMessage m = buildChangeMessage(
        titleKey: 'changeNotARealKey',
        bodyKey: 'changeNotARealBody',
      );
      expect(m.title, kChangeFallbackTitle);
      expect(m.body, kChangeFallbackBody);
      expect(m.title.trim(), isNotEmpty);
    });

    test('changeMessageOf 与 buildChangeMessage 等价', () {
      final WeatherChange c = _change(valueText: '6℃');
      final ChangeMessage viaChange = changeMessageOf(c);
      final ChangeMessage viaKeys = buildChangeMessage(
        titleKey: c.titleKey,
        bodyKey: c.bodyKey,
        valueText: c.valueText,
      );
      expect(viaChange, viaKeys);
      expect(viaChange.body, contains('6℃'));
    });
  });

  group('打扰策略（info 不点亮通知栏）', () {
    test('warning / urgent 值得通知', () {
      expect(
        shouldNotifyChange(_change(severity: WeatherChangeSeverity.warning)),
        isTrue,
      );
      expect(
        shouldNotifyChange(_change(severity: WeatherChangeSeverity.urgent)),
        isTrue,
      );
    });

    test('info 不值得通知（避免一天弹三五条打扰用户）', () {
      expect(
        shouldNotifyChange(_change(severity: WeatherChangeSeverity.info)),
        isFalse,
      );
    });

    test('notifiableChanges 保序且只留 warning 及以上', () {
      final List<WeatherChange> out = notifiableChanges(<WeatherChange>[
        _change(kind: WeatherChangeKind.rainEnding,
            severity: WeatherChangeSeverity.info),
        _change(kind: WeatherChangeKind.strongWind,
            severity: WeatherChangeSeverity.warning),
        _change(kind: WeatherChangeKind.lowVisibility,
            severity: WeatherChangeSeverity.urgent),
      ]);
      expect(out.map((WeatherChange c) => c.kind), <WeatherChangeKind>[
        WeatherChangeKind.strongWind,
        WeatherChangeKind.lowVisibility,
      ]);
    });

    test('全部是 info → 结果为空', () {
      expect(
        notifiableChanges(<WeatherChange>[
          _change(severity: WeatherChangeSeverity.info),
          _change(kind: WeatherChangeKind.rainEnding,
              severity: WeatherChangeSeverity.info),
        ]),
        isEmpty,
      );
    });
  });

  group('通知 id 分配', () {
    test('落在 2001–2099 且不撞每日通知 1001', () {
      for (final WeatherChangeKind kind in WeatherChangeKind.values) {
        for (final int offset in <int>[0, 900, 3600, 86400, 7200]) {
          final int id = changeAlertId(_change(kind: kind, at: kNow + offset * 7));
          expect(id, greaterThanOrEqualTo(kChangeAlertIdBase));
          expect(id, lessThanOrEqualTo(kChangeAlertIdMax));
          expect(id, isNot(1001));
        }
      }
    });

    test('同一突变反复算 → 同一个 id（重复排程是覆盖不是堆叠）', () {
      final WeatherChange c = _change(at: kNow + 1800);
      expect(changeAlertId(c), changeAlertId(c));
    });

    test('同类突变在同一个 15 分钟桶内 → 同一个 id', () {
      final int base = kNow; // 1795536000 能被 900 整除
      final WeatherChange a = _change(at: base + 60);
      final WeatherChange b = _change(at: base + 840);
      expect(base % kDedupeBucketSeconds, 0);
      expect(changeAlertId(a), changeAlertId(b));
    });

    test('不同类型 → 不同 id 段（互不覆盖）', () {
      final Set<int> ids = <int>{
        for (final WeatherChangeKind kind in WeatherChangeKind.values)
          changeAlertId(_change(kind: kind, at: kNow)),
      };
      expect(ids.length, WeatherChangeKind.values.length);
    });

    test('隔着 15 分钟桶 → id 变化（不同场次不互相吃掉）', () {
      final int a = changeAlertId(_change(at: kNow));
      final int b = changeAlertId(_change(at: kNow + kDedupeBucketSeconds));
      expect(a, isNot(b));
    });
  });

  group('排程计划', () {
    test('提醒时刻 = 发生时刻 − 提前量', () {
      for (final WeatherChangeKind kind in WeatherChangeKind.values) {
        final WeatherChange c = _change(kind: kind, at: kNow + 7200);
        expect(
          changeAlertAt(c),
          c.atEpoch - kNotifyLeadSeconds[kind]!,
          reason: '$kind 的提前量必须来自 kNotifyLeadSeconds',
        );
      }
    });

    test('降雨开始：排在未来 → 进入计划，时刻是提前 10 分钟', () {
      final List<ChangeAlertPlan> plans = planChangeAlerts(
        <WeatherChange>[_change(at: kNow + 1800)],
        now: kNow,
      );
      expect(plans, hasLength(1));
      expect(plans.single.mode, ChangeAlertMode.scheduled);
      expect(plans.single.atEpoch, kNow + 1800 - 10 * 60);
      expect(plans.single.id, inInclusiveRange(2001, 2099));
    });

    test('提前量把时刻推到过去 → 不排（来不及了）', () {
      // 5 分钟后下雨，但要提前 10 分钟通知：已经赶不上了。
      final List<ChangeAlertPlan> plans = planChangeAlerts(
        <WeatherChange>[_change(at: kNow + 5 * 60)],
        now: kNow,
      );
      expect(plans, isEmpty);
    });

    test('提醒时刻恰好等于 now → 也不排（边界不算「还来得及」）', () {
      final List<ChangeAlertPlan> plans = planChangeAlerts(
        <WeatherChange>[_change(at: kNow + 10 * 60)],
        now: kNow,
      );
      expect(plans, isEmpty);
    });

    test('info 级进不了计划', () {
      final List<ChangeAlertPlan> plans = planChangeAlerts(
        <WeatherChange>[
          _change(
            kind: WeatherChangeKind.rainEnding,
            severity: WeatherChangeSeverity.info,
            at: kNow + 7200,
          ),
        ],
        now: kNow,
      );
      expect(plans, isEmpty);
    });

    test('官方预警（提前量 0）→ 立即弹，不定时', () {
      final List<ChangeAlertPlan> plans = planChangeAlerts(
        <WeatherChange>[
          _change(
            kind: WeatherChangeKind.officialAlert,
            severity: WeatherChangeSeverity.urgent,
            at: kNow - 60, // 已经发生
          ),
        ],
        now: kNow,
      );
      expect(plans, hasLength(1));
      expect(plans.single.mode, ChangeAlertMode.immediate);
      expect(plans.single.atEpoch, isNull);
    });

    test('混合输入：只留该留的，顺序保持', () {
      final List<ChangeAlertPlan> plans = planChangeAlerts(<WeatherChange>[
        _change(kind: WeatherChangeKind.rainEnding,
            severity: WeatherChangeSeverity.info, at: kNow + 7200),
        _change(kind: WeatherChangeKind.strongWind,
            severity: WeatherChangeSeverity.warning, at: kNow + 4 * 3600),
        _change(kind: WeatherChangeKind.rainStarting,
            severity: WeatherChangeSeverity.warning, at: kNow + 120),
        _change(kind: WeatherChangeKind.officialAlert,
            severity: WeatherChangeSeverity.urgent, at: kNow - 10),
      ], now: kNow);
      expect(plans.map((ChangeAlertPlan p) => p.change.kind), <WeatherChangeKind>[
        WeatherChangeKind.strongWind,
        WeatherChangeKind.officialAlert,
      ]);
      expect(plans[0].mode, ChangeAlertMode.scheduled);
      expect(plans[1].mode, ChangeAlertMode.immediate);
    });

    test('同一批里重复的突变算出来是同一个 id（去重/覆盖的前提）', () {
      final WeatherChange c = _change(at: kNow + 3600);
      final List<ChangeAlertPlan> plans = planChangeAlerts(
        <WeatherChange>[c, c],
        now: kNow,
      );
      expect(plans, hasLength(2));
      expect(plans[0].id, plans[1].id);
    });
  });

  group('去重记录存储（ChangeAlertDedupeStore）', () {
    late MemoryKeyValueStore kv;
    late ChangeAlertDedupeStore store;

    setUp(() {
      kv = MemoryKeyValueStore();
      store = ChangeAlertDedupeStore(kv);
    });

    test('空存储读出空表', () async {
      expect(await store.read(now: kNow), isEmpty);
    });

    test('mark 后能读回，且首次时刻不被覆盖', () async {
      await store.mark(<String>['a'], now: kNow);
      await store.mark(<String>['a'], now: kNow + 600);
      final Map<String, int> got = await store.read(now: kNow + 600);
      expect(got['a'], kNow);
    });

    test('超过 24 小时的记录读时就不返回了', () async {
      await store.mark(<String>['old'], now: kNow);
      final Map<String, int> got = await store.read(
        now: kNow + ChangeAlertDedupeStore.ttlSeconds + 1,
      );
      expect(got.containsKey('old'), isFalse);
    });

    test('prune 会把过期记录真正从存储里删掉（防止无限增长）', () async {
      await store.mark(<String>['old', 'new'], now: kNow);
      await store.prune(now: kNow + ChangeAlertDedupeStore.ttlSeconds + 1);
      final String? raw = await kv.getString(ChangeAlertDedupeStore.key);
      expect(raw, isNull, reason: '全部过期时应直接删 key');
    });

    test('prune 保留未过期的，只删过期的', () async {
      await store.mark(<String>['old'], now: kNow);
      await store.mark(<String>['new'], now: kNow + 20 * 3600);
      await store.prune(now: kNow + 25 * 3600);
      final Map<String, int> got = await store.read(now: kNow + 25 * 3600);
      expect(got.keys, <String>['new']);
    });

    test('损坏 JSON → 空表，不抛异常（一条脏记录不能让提醒整体失效）', () async {
      await kv.setString(ChangeAlertDedupeStore.key, '{这不是 json');
      expect(await store.read(now: kNow), isEmpty);
      await store.prune(now: kNow); // 不应抛
      await store.mark(<String>['x'], now: kNow); // 不应抛
      expect((await store.read(now: kNow))['x'], kNow);
    });

    test('兼容旧格式（纯字符串数组）：解析成已过期', () async {
      await kv.setString(ChangeAlertDedupeStore.key, '["a","b"]');
      expect(await store.read(now: kNow), isEmpty);
    });

    test('clear 清空全部', () async {
      await store.mark(<String>['a', 'b'], now: kNow);
      await store.clear();
      expect(await store.read(now: kNow), isEmpty);
    });

    test('空 key 列表的 mark 是空操作（不写盘）', () async {
      await store.mark(const <String>[], now: kNow);
      expect(await kv.getString(ChangeAlertDedupeStore.key), isNull);
    });
  });
}
