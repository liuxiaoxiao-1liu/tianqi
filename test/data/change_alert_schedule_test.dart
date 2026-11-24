// S-3 突变通知的纯函数层测试：文案映射 / 打扰策略 / id 分配 / 对账 / 存储。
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
  String cityId = '',
}) => WeatherChange(
  kind: kind,
  severity: severity,
  atEpoch: at ?? kNow + 3600,
  titleKey: 'changeRainStartingTitle',
  bodyKey: 'changeRainStartingBody',
  valueText: valueText,
  dedupeKey: dedupeKey,
  cityId: cityId,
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
      expect(changeMessageOf(c), buildChangeMessage(
        titleKey: c.titleKey,
        bodyKey: c.bodyKey,
        valueText: c.valueText,
      ));
      expect(changeMessageOf(c).body, contains('6℃'));
    });
  });

  group('打扰策略（info 直接丢弃）', () {
    test('warning / urgent 值得通知', () {
      expect(shouldNotifyChange(_change(severity: WeatherChangeSeverity.warning)),
          isTrue);
      expect(shouldNotifyChange(_change(severity: WeatherChangeSeverity.urgent)),
          isTrue);
    });

    test('info 不值得通知（避免一天弹三五条打扰用户）', () {
      expect(shouldNotifyChange(_change(severity: WeatherChangeSeverity.info)),
          isFalse);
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
  });

  group('事件键（不含时间）', () {
    test('同一类型同一城市，时刻变了事件键不变', () {
      final WeatherChange a = _change(at: kNow + 3600, cityId: 'cityA');
      final WeatherChange b = _change(at: kNow + 4500, cityId: 'cityA');
      expect(a.eventKey, b.eventKey);
      expect(a.effectiveDedupeKey, b.effectiveDedupeKey);
    });

    test('不同城市同类突变 → 不同事件键', () {
      expect(
        _change(kind: WeatherChangeKind.strongWind, cityId: 'A').eventKey,
        isNot(_change(kind: WeatherChangeKind.strongWind, cityId: 'B').eventKey),
      );
    });

    test('官方预警保留 alert:<id> 强键', () {
      final WeatherChange alert = _change(
        kind: WeatherChangeKind.officialAlert,
        dedupeKey: 'alert:x1',
        cityId: 'A',
      );
      expect(alert.effectiveDedupeKey, 'alert:x1');
    });
  });

  group('通知 id 分配（哈希 + 线性探测）', () {
    test('落在 2001–2990，且远离每日 1001 与 3000+', () {
      for (final WeatherChangeKind kind in WeatherChangeKind.values) {
        for (var i = 0; i < 40; i++) {
          final String key = '${kind.name}|city$i';
          final int id = changeAlertIdOf(key);
          expect(id, greaterThanOrEqualTo(kChangeAlertIdBase));
          expect(id, lessThanOrEqualTo(kChangeAlertIdMax));
          expect(id, isNot(1001));
        }
      }
    });

    test('同一事件反复分配 → 同一 id（覆盖而不是堆叠）', () {
      final ChangeAlertIdAllocator alloc = ChangeAlertIdAllocator(
        const ChangeAlertBook(),
      );
      final int first = alloc.allocate('rainStarting|A');
      expect(alloc.allocate('rainStarting|A'), first);
      // 新建一个分配器（模拟下次启动，账本为空）仍应是同一个 id：纯哈希。
      expect(changeAlertIdOf('rainStarting|A'), first);
    });

    test('两个城市同类突变 → 两个不同 id，互不覆盖', () {
      final List<ChangeAlertPlan> plans = planChangeAlerts(<WeatherChange>[
        _change(cityId: 'cityA', at: kNow + 3600),
        _change(cityId: 'cityB', at: kNow + 3600),
      ], now: kNow);
      expect(plans, hasLength(2));
      expect(plans[0].id, isNot(plans[1].id));
    });

    test('同类事件隔 2.5 小时也不会撞号（旧的 10 槽环形已去掉）', () {
      // 这正是审计里「rain 14:00 与 rain 16:30 都等于 2007」的回归测试。
      final WeatherChange a = _change(
        kind: WeatherChangeKind.rainStarting,
        at: kNow + 14 * 3600,
        cityId: 'A',
      );
      final WeatherChange b = _change(
        kind: WeatherChangeKind.rainStarting,
        at: kNow + 16 * 3600 + 1800,
        cityId: 'A',
      );
      // 同城同类其实是同一个事件——但若被当成两条，id 必须不同。
      final ChangeAlertIdAllocator alloc = ChangeAlertIdAllocator(
        const ChangeAlertBook(),
      );
      final int ida = alloc.allocate('${a.eventKey}#1');
      final int idb = alloc.allocate('${b.eventKey}#2');
      expect(ida, isNot(idb));
    });

    test('槽位被占用时线性探测下一个空位（不同事件绝不共用 id）', () {
      // 找一个会撞到 base 的键：直接构造一本「已占用该槽」的账本。
      const String key = 'strongWind|A';
      final int preferred = changeAlertIdOf(key);
      final ChangeAlertBook book = ChangeAlertBook(<String, ChangeAlertBookEntry>{
        'other': ChangeAlertBookEntry(
          eventKey: 'other',
          id: preferred,
          atEpoch: kNow,
        ),
      });
      final ChangeAlertPlan plan = planChangeAlerts(<WeatherChange>[
        _change(kind: WeatherChangeKind.strongWind, cityId: 'A', at: kNow + 3600),
      ], now: kNow, book: book).single;
      expect(plan.id, isNot(preferred));
      expect(plan.id, greaterThanOrEqualTo(kChangeAlertIdBase));
      expect(plan.id, lessThanOrEqualTo(kChangeAlertIdMax));
    });

    test('990 个槽的段位常量自洽', () {
      expect(kChangeAlertIdMax - kChangeAlertIdBase + 1, kChangeAlertSlotCount);
      expect(kChangeAlertSlotCount, 990);
    });
  });

  group('排程计划基本规则', () {
    test('提醒时刻 = 发生时刻 − 提前量', () {
      for (final WeatherChangeKind kind in WeatherChangeKind.values) {
        final WeatherChange c = _change(kind: kind, at: kNow + 7200);
        expect(changeAlertAt(c), c.atEpoch - kNotifyLeadSeconds[kind]!);
      }
    });

    test('提前量把时刻推到过去 → 不排（来不及了）', () {
      expect(
        planChangeAlerts(
          <WeatherChange>[_change(at: kNow + 5 * 60)],
          now: kNow,
        ),
        isEmpty,
      );
    });

    test('提醒时刻恰好等于 now → 也不排（边界）', () {
      expect(
        planChangeAlerts(
          <WeatherChange>[_change(at: kNow + 10 * 60)],
          now: kNow,
        ),
        isEmpty,
      );
    });

    test('info 级进不了计划', () {
      expect(
        planChangeAlerts(<WeatherChange>[
          _change(
            kind: WeatherChangeKind.rainEnding,
            severity: WeatherChangeSeverity.info,
            at: kNow + 7200,
          ),
        ], now: kNow),
        isEmpty,
      );
    });

    test('官方预警（提前量 0）→ 立即弹，不定时', () {
      final ChangeAlertPlan p = planChangeAlerts(<WeatherChange>[
        _change(
          kind: WeatherChangeKind.officialAlert,
          severity: WeatherChangeSeverity.urgent,
          at: kNow - 60,
          cityId: 'A',
        ),
      ], now: kNow).single;
      expect(p.mode, ChangeAlertMode.immediate);
      expect(p.atEpoch, isNull);
    });
  });

  group('对账（reconcile）：账本 vs 期望', () {
    ChangeAlertBook bookOf(List<ChangeAlertBookEntry> entries) =>
        ChangeAlertBook(<String, ChangeAlertBookEntry>{
          for (final ChangeAlertBookEntry e in entries) e.eventKey: e,
        });

    test('账本为空 + 期望有 → 全部新排', () {
      final List<ChangeAlertPlan> desired = planChangeAlerts(
        <WeatherChange>[_change(at: kNow + 3600)],
        now: kNow,
      );
      final ChangeAlertReconcile r = reconcileChangeAlerts(
        desired: desired,
        book: const ChangeAlertBook(),
      );
      expect(r.toCancel, isEmpty);
      expect(r.toSchedule, hasLength(1));
      expect(r.kept, 0);
      expect(r.nextBook.length, 1);
    });

    test('类型被关掉（期望为空）→ 账本里的旧闹钟被撤销', () {
      final ChangeAlertPlan old = planChangeAlerts(
        <WeatherChange>[_change(at: kNow + 3600)],
        now: kNow,
      ).single;
      final ChangeAlertBook book = bookOf(<ChangeAlertBookEntry>[
        ChangeAlertBookEntry(
          eventKey: old.eventKey,
          id: old.id,
          atEpoch: old.effectiveAt,
        ),
      ]);
      final ChangeAlertReconcile r = reconcileChangeAlerts(
        desired: const <ChangeAlertPlan>[],
        book: book,
      );
      expect(r.toCancel, hasLength(1));
      expect(r.toCancel.single.id, old.id);
      expect(r.toSchedule, isEmpty);
      expect(r.nextBook.isEmpty, isTrue);
    });

    test('预报改口（这次没有突变）→ 旧闹钟被撤，不排新的', () {
      final ChangeAlertReconcile r = reconcileChangeAlerts(
        desired: const <ChangeAlertPlan>[],
        book: bookOf(<ChangeAlertBookEntry>[
          const ChangeAlertBookEntry(
            eventKey: 'rainStarting|A',
            id: 2007,
            atEpoch: kNow + 3 * 3600,
          ),
        ]),
      );
      expect(r.toCancel.single.eventKey, 'rainStarting|A');
      expect(r.toSchedule, isEmpty);
    });

    test('时刻几乎没变（<900s）→ 不动系统闹钟', () {
      final WeatherChange c = _change(at: kNow + 3600);
      final ChangeAlertPlan plan = planChangeAlerts(
        <WeatherChange>[c],
        now: kNow,
      ).single;
      final ChangeAlertReconcile r = reconcileChangeAlerts(
        desired: planChangeAlerts(
          <WeatherChange>[_change(at: kNow + 3600 + 120)],
          now: kNow,
        ),
        book: bookOf(<ChangeAlertBookEntry>[
          ChangeAlertBookEntry(
            eventKey: plan.eventKey,
            id: plan.id,
            atEpoch: plan.effectiveAt,
          ),
        ]),
      );
      expect(r.isNoop, isTrue);
      expect(r.kept, 1);
    });

    test('时刻漂移 ≥900s（提前）→ 用同一个 id 重排', () {
      final WeatherChange c = _change(at: kNow + 3600);
      final ChangeAlertPlan plan = planChangeAlerts(
        <WeatherChange>[c],
        now: kNow,
      ).single;
      final WeatherChange shifted = _change(at: kNow + 3600 - 1800);
      final ChangeAlertReconcile r = reconcileChangeAlerts(
        desired: planChangeAlerts(
          <WeatherChange>[shifted],
          now: kNow,
          book: bookOf(<ChangeAlertBookEntry>[
            ChangeAlertBookEntry(
              eventKey: plan.eventKey,
              id: plan.id,
              atEpoch: plan.effectiveAt,
            ),
          ]),
        ),
        book: bookOf(<ChangeAlertBookEntry>[
          ChangeAlertBookEntry(
            eventKey: plan.eventKey,
            id: plan.id,
            atEpoch: plan.effectiveAt,
          ),
        ]),
      );
      expect(r.toSchedule, hasLength(1));
      expect(r.toSchedule.single.id, plan.id, reason: '同一事件必须复用同一个 id');
      expect(r.toCancel, isEmpty);
    });

    test('防抖：时刻往后挪但幅度 <2h → 保留更早的那个（不会永不触发）', () {
      final WeatherChange c = _change(at: kNow + 3600);
      final ChangeAlertPlan plan = planChangeAlerts(
        <WeatherChange>[c],
        now: kNow,
      ).single;
      final ChangeAlertBook book = bookOf(<ChangeAlertBookEntry>[
        ChangeAlertBookEntry(
          eventKey: plan.eventKey,
          id: plan.id,
          atEpoch: plan.effectiveAt,
        ),
      ]);
      final ChangeAlertReconcile r = reconcileChangeAlerts(
        desired: planChangeAlerts(
          <WeatherChange>[_change(at: kNow + 3600 + 1800)],
          now: kNow,
          book: book,
        ),
        book: book,
      );
      expect(r.isNoop, isTrue, reason: '只往后挪 30 分钟不该重排');
      expect(r.nextBook[plan.eventKey]!.atEpoch, plan.effectiveAt);
    });

    test('时刻往后挪超过 2h → 允许重排（不是无脑保留）', () {
      final WeatherChange c = _change(at: kNow + 3600);
      final ChangeAlertPlan plan = planChangeAlerts(
        <WeatherChange>[c],
        now: kNow,
      ).single;
      final ChangeAlertBook book = bookOf(<ChangeAlertBookEntry>[
        ChangeAlertBookEntry(
          eventKey: plan.eventKey,
          id: plan.id,
          atEpoch: plan.effectiveAt,
        ),
      ]);
      final ChangeAlertReconcile r = reconcileChangeAlerts(
        desired: planChangeAlerts(
          <WeatherChange>[_change(at: kNow + 3600 + 3 * 3600)],
          now: kNow,
          book: book,
        ),
        book: book,
      );
      expect(r.toSchedule, hasLength(1));
    });

    test('同一次判定里同一事件出现两次 → 只排一次', () {
      final WeatherChange c = _change(at: kNow + 3600, cityId: 'A');
      final List<ChangeAlertPlan> desired = planChangeAlerts(
        <WeatherChange>[c, c],
        now: kNow,
      );
      final ChangeAlertReconcile r = reconcileChangeAlerts(
        desired: desired,
        book: const ChangeAlertBook(),
      );
      expect(r.toSchedule, hasLength(1));
      expect(r.nextBook.length, 1);
    });

    test('多事件混合：撤 1 个、留 1 个、新增 1 个', () {
      final ChangeAlertPlan keep = planChangeAlerts(
        <WeatherChange>[_change(kind: WeatherChangeKind.strongWind, cityId: 'A',
            at: kNow + 3600)],
        now: kNow,
      ).single;
      final ChangeAlertBook book = bookOf(<ChangeAlertBookEntry>[
        ChangeAlertBookEntry(
          eventKey: keep.eventKey,
          id: keep.id,
          atEpoch: keep.effectiveAt,
        ),
        const ChangeAlertBookEntry(
          eventKey: 'lowVisibility|A',
          id: 2040,
          atEpoch: kNow + 5 * 3600,
        ),
      ]);
      final ChangeAlertReconcile r = reconcileChangeAlerts(
        desired: planChangeAlerts(<WeatherChange>[
          _change(kind: WeatherChangeKind.strongWind, cityId: 'A',
              at: kNow + 3600),
          _change(kind: WeatherChangeKind.rainStarting, cityId: 'A',
              at: kNow + 7200),
        ], now: kNow, book: book),
        book: book,
      );
      expect(r.toCancel.single.eventKey, 'lowVisibility|A');
      expect(r.toSchedule, hasLength(1));
      expect(r.kept, 1);
      expect(r.nextBook.length, 2);
    });
  });

  group('账本存储（ChangeAlertBookStore）', () {
    late MemoryKeyValueStore kv;
    late ChangeAlertBookStore store;

    setUp(() {
      kv = MemoryKeyValueStore();
      store = ChangeAlertBookStore(kv);
    });

    test('空存储读出空账本', () async {
      expect((await store.read(now: kNow)).isEmpty, isTrue);
    });

    test('写后可读回（id 与时刻都保留）', () async {
      await store.write(const ChangeAlertBook(<String, ChangeAlertBookEntry>{
        'rainStarting|A': ChangeAlertBookEntry(
          eventKey: 'rainStarting|A',
          id: 2007,
          atEpoch: kNow + 3600,
        ),
      }));
      final ChangeAlertBook book = await store.read(now: kNow);
      expect(book['rainStarting|A']!.id, 2007);
      expect(book['rainStarting|A']!.atEpoch, kNow + 3600);
    });

    test('超过 24h 的旧条目读时清掉（防无限增长）', () async {
      await store.write(const ChangeAlertBook(<String, ChangeAlertBookEntry>{
        'old|x': ChangeAlertBookEntry(
          eventKey: 'old|x',
          id: 2001,
          atEpoch: kNow,
        ),
      }));
      final ChangeAlertBook book = await store.read(
        now: kNow + ChangeAlertBookStore.staleSeconds + 1,
      );
      expect(book.isEmpty, isTrue);
    });

    test('写空账本 → 删 key（不留空壳）', () async {
      await store.write(const ChangeAlertBook());
      expect(await kv.getString(ChangeAlertBookStore.key), isNull);
    });

    test('损坏 JSON → 空账本，不抛', () async {
      await kv.setString(ChangeAlertBookStore.key, '{坏掉了');
      expect((await store.read(now: kNow)).isEmpty, isTrue);
    });

    test('clear 清空', () async {
      await store.write(const ChangeAlertBook(<String, ChangeAlertBookEntry>{
        'a|b': ChangeAlertBookEntry(eventKey: 'a|b', id: 2001, atEpoch: kNow),
      }));
      await store.clear();
      expect((await store.read(now: kNow)).isEmpty, isTrue);
    });
  });

  group('去重存储（ChangeAlertDedupeStore）', () {
    late MemoryKeyValueStore kv;
    late ChangeAlertDedupeStore store;

    setUp(() {
      kv = MemoryKeyValueStore();
      store = ChangeAlertDedupeStore(kv);
    });

    test('mark 后能读回，且首次时刻不被覆盖', () async {
      await store.mark(<String>['a'], now: kNow);
      await store.mark(<String>['a'], now: kNow + 600);
      expect((await store.read(now: kNow + 600))['a'], kNow);
    });

    test('超过 24 小时的记录读时不返回；prune 真正删掉', () async {
      await store.mark(<String>['old'], now: kNow);
      expect(
        (await store.read(now: kNow + ChangeAlertDedupeStore.ttlSeconds + 1))
            .containsKey('old'),
        isFalse,
      );
      await store.prune(now: kNow + ChangeAlertDedupeStore.ttlSeconds + 1);
      expect(await kv.getString(ChangeAlertDedupeStore.key), isNull);
    });

    test('损坏 JSON → 空表，不抛', () async {
      await kv.setString(ChangeAlertDedupeStore.key, '{这不是 json');
      expect(await store.read(now: kNow), isEmpty);
      await store.mark(<String>['x'], now: kNow);
      expect((await store.read(now: kNow))['x'], kNow);
    });

    test('兼容旧格式（纯字符串数组）：解析成已过期', () async {
      await kv.setString(ChangeAlertDedupeStore.key, '["a","b"]');
      expect(await store.read(now: kNow), isEmpty);
    });
  });
}
