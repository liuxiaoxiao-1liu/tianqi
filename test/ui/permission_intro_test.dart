// 首启权限引导（1.6.0）的行为约定。
//
// 背景：项目有 12 条权限，但只有 3 条会真的弹系统框（定位 / 通知 / 电池优化），
// 其余 8 条是普通权限、安装即授予，Android 不给弹框机会。这组测试锁住
// 「引导页只在用户主动同意后出现」和「走完就记标记、不再打扰」。
import 'package:material_ui/material_ui.dart' show SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:tianqi/app.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/data/location/position_source.dart';
import 'package:tianqi/domain/models/legal_consent.dart';
import 'package:tianqi/state/permission_intro_notifier.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/ui/strings.dart';

import '../fixtures/consent_fixture.dart';

const int kNow = 1795694400;

/// 建一个「有监听者」的容器并等状态读盘完成。
///
/// 不能让 provider 无人监听：Riverpod 3 里无监听会被回收，
/// 回收中 `_load` 的 `ref.mounted` 为 false 会提前返回，
/// 断言就会落到 `isLoaded == false` 的占位态上（看似通过、其实没读到盘）。
Future<ProviderContainer> _pumpIntroContainer(
  MemoryKeyValueStore store,
) async {
  final container = ProviderContainer(
    overrides: [
      keyValueStoreProvider.overrideWithValue(store),
      clockProvider.overrideWithValue(FixedClock(kNow)),
    ],
  );
  final sub = container.listen(permissionIntroProvider, (_, _) {});
  addTearDown(sub.close);
  addTearDown(container.dispose);
  // 读盘异步：多给一点时间落地。
  await Future<void>.delayed(const Duration(milliseconds: 20));
  return container;
}

void main() {
  setUpAll(tz_data.initializeTimeZones);

  group('1.6.0 首启权限引导的门控', () {
    test('没有标记（老用户升级）→ 不拦截，直接进主屏', () async {
      final store = MemoryKeyValueStore();
      final container = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(store),
          clockProvider.overrideWithValue(FixedClock(kNow)),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(permissionIntroProvider.notifier);
      await Future<void>.delayed(Duration.zero);
      final state = container.read(permissionIntroProvider);

      expect(state.isLoaded, isTrue);
      expect(
        state.isPending,
        isFalse,
        reason: '没写过标记 = 不是「刚点同意」的路径，不能突然塞一页权限引导',
      );
      // 保持引用，避免 lint 误报未使用。
      expect(notifier, isNotNull);
    });

    test('用户点了同意 → pending 落盘（中途被杀下次继续）；走完就不再来', () async {
      final store = MemoryKeyValueStore();
      final container = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(store),
          clockProvider.overrideWithValue(FixedClock(kNow)),
        ],
      );
      addTearDown(container.dispose);

      await Future<void>.delayed(Duration.zero);
      await container.read(permissionIntroProvider.notifier).markPending();
      expect(container.read(permissionIntroProvider).isPending, isTrue);

      // pending 必须落盘：用户此刻在引导页杀掉 App，下次启动要接着走完，
      // 不能被当成「已走过」（只在内存里置位的老实现有这个坑）。
      final midIntro = await _pumpIntroContainer(store);
      expect(
        midIntro.read(permissionIntroProvider).isLoaded,
        isTrue,
        reason: '占位态会让下面的断言变成假通过',
      );
      expect(
        midIntro.read(permissionIntroProvider).isPending,
        isTrue,
        reason: '引导中途被杀不能把引导吞掉',
      );

      await container.read(permissionIntroProvider.notifier).markDone();
      expect(container.read(permissionIntroProvider).isPending, isFalse);

      // 标记已落盘：重启后不再 pending。
      final again = await _pumpIntroContainer(store);
      expect(again.read(permissionIntroProvider).isLoaded, isTrue);
      expect(again.read(permissionIntroProvider).isPending, isFalse);
    });

    test('走过一次之后再点同意（撤销同意 / 政策改版）→ 不重放引导', () async {
      final store = MemoryKeyValueStore();
      final first = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(store),
          clockProvider.overrideWithValue(FixedClock(kNow)),
        ],
      );
      addTearDown(first.dispose);
      await Future<void>.delayed(Duration.zero);
      await first.read(permissionIntroProvider.notifier).markPending();
      await first.read(permissionIntroProvider.notifier).markDone();

      // 撤销同意后重新点同意 = 新容器 + 已有记录。
      final again = await _pumpIntroContainer(store);
      await again.read(permissionIntroProvider.notifier).markPending();
      expect(again.read(permissionIntroProvider).isLoaded, isTrue);
      expect(
        again.read(permissionIntroProvider).isPending,
        isFalse,
        reason: '权限系统自己记得授权结果，重放只会打扰用户',
      );
    });

    test('写标记失败也不会卡住启动', () async {
      // 用一个「写就炸」的存储模拟磁盘满：引导仍应放行。
      final store = _ThrowingStore();
      final container = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(store),
          clockProvider.overrideWithValue(FixedClock(kNow)),
        ],
      );
      addTearDown(container.dispose);
      await Future<void>.delayed(Duration.zero);

      await container.read(permissionIntroProvider.notifier).markPending();
      // markPending / markDone 内部 try/catch：都不应抛出。
      await container.read(permissionIntroProvider.notifier).markDone();
      expect(container.read(permissionIntroProvider).isPending, isFalse);
    });
  });

  group('1.6.0 引导页 UI', () {
    testWidgets('三项权限都以「已允许 / 已跳过」呈现，不做无限动画', (tester) async {
      final store = MemoryKeyValueStore();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            keyValueStoreProvider.overrideWithValue(store),
            clockProvider.overrideWithValue(FixedClock(kNow)),
            consentProvider.overrideWith(
              () => DecidedConsentNotifier(ConsentStatus.full),
            ),
            positionSourceProvider.overrideWithValue(
              FakePositionSource(position: const GeoPoint(30.294, 120.164)),
            ),
          ],
          child: const WeatherApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // 通过 notifier 主动进入引导态（模拟「刚点完同意」）。
      final element = tester.element(find.byType(WeatherApp));
      ProviderScope.containerOf(element)
          .read(permissionIntroProvider.notifier)
          .markPending();
      await tester.pump();
      // 引导页会自动开始逐个申请；每项之间有 350ms 缓冲，
      // 这里把时间推完，既验证 UI 也避免留下 pending timer。
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 400));
      }

      expect(find.text(UiStrings.permissionIntroTitle), findsOneWidget);
      expect(
        find.text(UiStrings.permissionIntroNotificationTitle),
        findsOneWidget,
      );
      expect(find.text(UiStrings.permissionIntroLocationTitle), findsOneWidget);
      expect(find.text(UiStrings.permissionIntroBatteryTitle), findsOneWidget);
      // 如实说明普通权限不会弹框（在列表底部，需要先滚下去才会构建）。
      await tester.scrollUntilVisible(
        find.text(UiStrings.permissionIntroNormalNote),
        200,
      );
      expect(
        find.text(UiStrings.permissionIntroNormalNote),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}

/// 写入必失败的存储（模拟磁盘异常）。
class _ThrowingStore implements KeyValueStore {
  final Map<String, String> _map = <String, String>{};

  @override
  Future<String?> getString(String key) async => _map[key];

  @override
  Future<void> setString(String key, String value) async =>
      throw StateError('disk full');

  @override
  Future<void> remove(String key) async => _map.remove(key);

  @override
  Future<Set<String>> keys() async => _map.keys.toSet();
}
