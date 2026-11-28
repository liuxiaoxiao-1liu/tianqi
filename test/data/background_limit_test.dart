import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/background/background_limit.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/diagnostics/error_log.dart';
import 'package:tianqi/domain/policy/s02_weather_change.dart';

void main() {
  group('1.5.0 后台限制状态判定', () {
    test('两项都正常 → isHealthy，不打扰用户', () {
      const s = BackgroundLimitStatus(
        ignoringBatteryOptimizations: true,
        backgroundRestricted: false,
        manufacturer: 'OnePlus',
        sdkInt: 36,
      );
      expect(s.isHealthy, isTrue);
      expect(s.needsAttention, isFalse);
    });

    test('被电池优化限制 → needsAttention', () {
      const s = BackgroundLimitStatus(
        ignoringBatteryOptimizations: false,
        backgroundRestricted: false,
        manufacturer: 'Xiaomi',
        sdkInt: 34,
      );
      expect(s.isHealthy, isFalse);
      expect(s.needsAttention, isTrue);
    });

    test('系统「后台限制」开关打开 → needsAttention', () {
      const s = BackgroundLimitStatus(
        ignoringBatteryOptimizations: true,
        backgroundRestricted: true,
        manufacturer: 'Google',
        sdkInt: 35,
      );
      expect(s.isHealthy, isFalse);
      expect(s.needsAttention, isTrue);
    });

    test('未知状态乐观放行：读不到就绝不吓用户', () {
      const s = BackgroundLimitStatus.unknown();
      expect(s.isHealthy, isTrue);
      expect(s.sdkInt, 0);
    });

    test('识别常见国产 ROM（大小写不敏感）', () {
      for (final oem in <String>[
        'Xiaomi',
        'Redmi',
        'OPPO',
        'OnePlus',
        'realme',
        'vivo',
        'iQOO',
        'HUAWEI',
        'HONOR',
        'Samsung',
      ]) {
        final s = BackgroundLimitStatus(
          ignoringBatteryOptimizations: false,
          backgroundRestricted: false,
          manufacturer: oem,
          sdkInt: 34,
        );
        expect(s.isChineseOem, isTrue, reason: '$oem 应被识别为常见国产 ROM');
      }
    });

    test('非目标厂商不误报', () {
      const s = BackgroundLimitStatus(
        ignoringBatteryOptimizations: false,
        backgroundRestricted: false,
        manufacturer: 'Sony',
        sdkInt: 34,
      );
      expect(s.isChineseOem, isFalse);
    });
  });

  group('1.5.0 提醒提前量：不得短于 inexact 闹钟的系统抖动', () {
    test('除「官方预警」（零提前量、立即展示）外，提前量都 ≥ 15 分钟', () {
      for (final entry in kNotifyLeadSeconds.entries) {
        if (entry.key == WeatherChangeKind.officialAlert) {
          expect(entry.value, 0, reason: '预警没有提前量，走立即展示');
          continue;
        }
        expect(
          entry.value,
          greaterThanOrEqualTo(kMinNotifyLeadSeconds),
          reason: '${entry.key.name} 的提前量 ${entry.value}s 短于系统抖动，'
              '提醒可能落在事件之后',
        );
      }
    });

    test('inexactAllowWhileIdle 的抖动上限就是最小提前量', () {
      // Doze 下 inexact 闹钟常被推迟 15 分钟上下；提前量必须覆盖这个量级。
      expect(kMinNotifyLeadSeconds, greaterThanOrEqualTo(15 * 60));
    });
  });

  group('1.5.0 打开系统页面的结局', () {
    test('目标页打开 → opened=true，不回落', () {
      const r = OpenResult(opened: true, fallback: false);
      expect(r.opened, isTrue);
      expect(r.fallback, isFalse);
    });

    test('目标页被厂商保护 → opened=false 且 fallback=true', () {
      // 实测 ColorOS：自启动页需要 oplus.permission.OPLUS_COMPONENT_SAFE，
      // 第三方打不开，只能回落到应用详情页。
      const r = OpenResult(opened: false, fallback: true);
      expect(r.opened, isFalse);
      expect(r.fallback, isTrue);
    });

    test('什么都没打开 → failed', () {
      const r = OpenResult.failed();
      expect(r.opened, isFalse);
      expect(r.fallback, isFalse);
    });
  });

  group('1.5.0 错误记录：环形缓冲与本机持久化', () {
    test('记录后能读回，且只保留第一条消息（多行会被压平）', () async {
      final store = MemoryKeyValueStore();
      final log = ErrorLogStore(store: store, clock: FixedClock(1795694400));

      await log.record(
        kind: 'framework',
        message: '第一行\n第二行\n第三行',
        stack: '#0 foo\n#1 bar',
      );

      final again = ErrorLogStore(
        store: store,
        clock: FixedClock(1795694400),
      );
      await again.load();
      expect(again.records.length, 1);
      expect(again.records.first.message, '第一行');
      expect(again.records.first.kind, 'framework');
    });

    test('超过上限时丢最旧的（20 条环形缓冲）', () async {
      final store = MemoryKeyValueStore();
      final clock = FixedClock(1795694400);
      final log = ErrorLogStore(store: store, clock: clock);

      for (var i = 0; i < ErrorLogStore.kMaxErrorRecords + 5; i++) {
        await log.record(kind: 'zone', message: '错误 $i');
        clock.advance(1);
      }

      expect(log.records.length, ErrorLogStore.kMaxErrorRecords);
      // 最旧的 5 条应当被挤掉，首条是「错误 5」。
      expect(log.records.first.message, '错误 5');
      expect(log.records.last.message, '错误 24');
    });

    test('超长栈会被截断（不撑爆存储）', () async {
      final store = MemoryKeyValueStore();
      final log = ErrorLogStore(
        store: store,
        clock: FixedClock(1795694400),
      );
      final longStack = List<String>.generate(2000, (i) => '#$i 帧').join('\n');
      await log.record(kind: 'platform', message: 'boom', stack: longStack);
      final stack = log.records.first.stack!;
      expect(stack.length, lessThanOrEqualTo(ErrorLogStore.kMaxStackChars + 1));
    });

    test('脏数据不会炸，读回空清单', () async {
      final store = MemoryKeyValueStore(<String, String>{
        'diag:errorLog': '这不是 JSON 数组',
      });
      final log = ErrorLogStore(
        store: store,
        clock: FixedClock(1795694400),
      );
      await log.load();
      expect(log.isEmpty, isTrue);
    });

    test('clear 清空内存与存储', () async {
      final store = MemoryKeyValueStore();
      final log = ErrorLogStore(
        store: store,
        clock: FixedClock(1795694400),
      );
      await log.record(kind: 'zone', message: '要清掉的');
      expect(log.isEmpty, isFalse);
      await log.clear();
      expect(log.isEmpty, isTrue);
      expect(await store.getString('diag:errorLog'), isNull);
    });

    test('诊断包一行格式：时间 [类型] 消息', () async {
      final log = ErrorLogStore(
        store: MemoryKeyValueStore(),
        clock: FixedClock(1795694400),
      );
      await log.record(kind: 'framework', message: '渲染失败');
      final line = log.records.first.formatLine();
      expect(line, contains('[framework]'));
      expect(line, contains('渲染失败'));
      // 2026-11-26 20:00（东八区本地时间）
      expect(line, startsWith('2026-11-26'));
    });
  });
}
