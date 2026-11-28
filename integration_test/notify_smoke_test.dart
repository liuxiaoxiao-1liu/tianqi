// 三种提醒的**真实投递**验证（真机专属，CI 不跑）。
//
// 为什么需要这个文件：单测能证明「什么时候该提醒」，证明不了「系统真的弹出来」——
// 通知权限、通知渠道、AlarmManager 排程、厂商省电策略都在单测覆盖之外
// （`test/fixtures/fake_notifier.dart` 根本不碰平台通道）。
//
// 这里用**虚拟数据**替代等真实天气事件：合成一条官方预警、一条「要下雨了」的
// 计划、一条每日通知，直接调用生产用的 `FlutterLocalNotifier`，三条路径各投一次：
//   ① 官方预警（后台轮询产出）→ 立即弹；
//   ② 预报型突变 → zonedSchedule 排到 90 秒后（验证真的进了系统闹钟）；
//   ③ 每日通知 → 排到 3 分钟后。
//
// 用法（真机，先 `source scripts/env.sh`）：
//   flutter test integration_test/notify_smoke_test.dart -d 3B667U015TK00000
// 跑完等 3 分钟，从宿主机核对：
//   adb shell dumpsys notification --noredact | grep -i qinglan   # 三条都出现过
//   adb shell dumpsys alarm | grep -i flutterlocalnotifications   # ②③ 的闹钟
//
// 注意：它会在测试包（com.qinglan.weather.dev）里留下 ②③ 两条排程与 ① 一条通知，
// 属于预期副作用；正式包（com.qinglan.weather）完全不受影响。
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:timezone/data/latest.dart' as tz_data;

import 'package:tianqi/data/notifications/flutter_local_notifier.dart';
import 'package:tianqi/domain/notifications/change_alert_schedule.dart';
import 'package:tianqi/domain/policy/s02_weather_change.dart';

const String _tzName = 'Asia/Shanghai';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(tz_data.initializeTimeZones);

  testWidgets('三种提醒都能投递到系统（立即 / 排程 / 每日）', (WidgetTester tester) async {
    final service = FlutterLocalNotifier();
    await service.init();

    // 前置：没有通知权限的话，后面三条全是空转（正是设置页那个静默失效场景）。
    final bool allowed = await service.requestPermission();
    expect(allowed, isTrue, reason: '通知权限必须已授予，否则验证没有意义');
    expect(await service.hasPermission(), isTrue);

    final int now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    // ---------- ① 官方灾害预警：立即弹 ----------
    final WeatherChange alert = WeatherChange(
      kind: WeatherChangeKind.officialAlert,
      severity: WeatherChangeSeverity.urgent,
      atEpoch: now,
      titleKey: 'changeAlertTitle',
      bodyKey: 'changeAlertBody',
      valueText: '暴雨橙色预警（虚拟数据，仅用于验证投递）',
      dedupeKey: 'alert:smoke-test',
      cityId: 'smoke-test',
    );
    await service.showImmediate(alert);
    // ignore: avoid_print
    print('[notify-smoke] ① 立即通知已投递');

    // ---------- ② 预报型突变：排到 90 秒后 ----------
    final WeatherChange rain = WeatherChange(
      kind: WeatherChangeKind.rainStarting,
      severity: WeatherChangeSeverity.warning,
      atEpoch: now + 3600,
      titleKey: 'changeRainStartingTitle',
      bodyKey: 'changeRainStartingBody',
      valueText: '约 1 小时后开始下雨（虚拟数据）',
      cityId: 'smoke-test',
    );
    final Set<int> scheduled = await service.scheduleChangePlans(
      <ChangeAlertPlan>[
        ChangeAlertPlan(
          change: rain,
          id: 2001,
          mode: ChangeAlertMode.scheduled,
          atEpoch: now + 20,
        ),
      ],
      now: now,
      tzName: _tzName,
    );
    expect(scheduled, contains(2001), reason: '排程应成功投递到系统闹钟');
    // ignore: avoid_print
    print('[notify-smoke] ② 排程通知已投递 id=$scheduled at=${now + 20}');

    // ---------- ③ 每日通知：排到 3 分钟后 ----------
    final DateTime at = DateTime.now().add(const Duration(minutes: 1));
    await service.scheduleDaily(
      hour: at.hour,
      minute: at.minute,
      title: '晴岚天气（虚拟数据）',
      body: '今天多云转晴 20℃/11℃，出门带件外套。',
      tzName: _tzName,
    );
    // ignore: avoid_print
    print('[notify-smoke] ③ 每日通知已投递 到 ${at.hour}:${at.minute}');

    // 留 100 秒让宿主机观察：② 在 +20s、③ 在 +60s 真的弹出。
    // （不 hold 的话测试 4 秒就结束，Flutter 会把测试包卸掉，通知随之消失。）
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(const Duration(seconds: 10));
      // ignore: avoid_print
      print('[notify-smoke] hold ${(i + 1) * 10}s');
    }
  });
}
