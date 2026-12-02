// 1.8.0：App 快捷方式的纯数据契约 + XML/Dart 一致性。
//
// 「长按图标点了没跳页」是这类功能唯一会出现的故障形态，而且没人会报——
// 用户只会觉得「这功能没用」。所以两边 id 必须逐字钉死，且容错必须覆盖。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/navigation/app_shortcut.dart';

/// 从 `res/xml/shortcuts.xml` 里读出 `android:shortcutId="..."` 的值。
Set<String> xmlShortcutIds() {
  final File file = File('android/app/src/main/res/xml/shortcuts.xml');
  expect(file.existsSync(), isTrue, reason: '找不到 shortcuts.xml');
  final String src = file.readAsStringSync();
  final RegExp pattern = RegExp(r'android:shortcutId="([^"]+)"');
  return <String>{
    for (final RegExpMatch m in pattern.allMatches(src)) m.group(1)!,
  };
}

void main() {
  group('fromId', () {
    test('认得两个已定义的 id', () {
      expect(AppShortcut.fromId('today'), AppShortcut.today);
      expect(AppShortcut.fromId('cities'), AppShortcut.cities);
    });

    test('大小写与空白都能容忍（平台侧不该因为空格就失效）', () {
      expect(AppShortcut.fromId('  TODAY '), AppShortcut.today);
      expect(AppShortcut.fromId('Cities'), AppShortcut.cities);
    });

    test('认不出返回 null，不抛异常', () {
      // 老版本留下的 id、被第三方工具改过的 intent、空值。
      expect(AppShortcut.fromId('settings'), isNull);
      expect(AppShortcut.fromId(''), isNull);
      expect(AppShortcut.fromId('   '), isNull);
      expect(AppShortcut.fromId(null), isNull);
    });
  });

  group('id 往返', () {
    test('id 能被自己解回来（编码/解码不漂移）', () {
      for (final AppShortcut shortcut in AppShortcut.values) {
        expect(AppShortcut.fromId(shortcut.id), shortcut);
      }
    });
  });

  group('与 shortcuts.xml 逐字一致', () {
    test('XML 里的 id 集合 == Dart 的 kAppShortcutIds', () {
      final Set<String> xml = xmlShortcutIds();
      expect(xml, isNotEmpty, reason: 'XML 里一个 shortcut 都没解析到');
      expect(xml, kAppShortcutIds.toSet());
    });

    test('kAppShortcutIds 覆盖所有枚举（加了枚举就得加 id）', () {
      expect(
        kAppShortcutIds.toSet(),
        AppShortcut.values.map((AppShortcut s) => s.id).toSet(),
      );
    });

    test('XML 里每个 shortcut 都指向 MainActivity 且 enabled', () {
      final String src = File(
        'android/app/src/main/res/xml/shortcuts.xml',
      ).readAsStringSync();
      final int shortcutCount = RegExp(r'<shortcut\b').allMatches(src).length;
      expect(shortcutCount, kAppShortcutIds.length);
      // 少了 targetClass，部分启动器会拿不到落点，点了只打开 App 不跳页。
      expect(
        RegExp(r'android:targetClass=').allMatches(src).length,
        shortcutCount,
      );
      expect(
        RegExp(r'android:enabled="true"').allMatches(src).length,
        shortcutCount,
      );
    });
  });

  group('Manifest 声明', () {
    test('声明了 android.app.shortcuts meta-data', () {
      final String src = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(src, contains('android.app.shortcuts'));
      expect(src, contains('@xml/shortcuts'));
      // 落点 action 必须与 shortcuts.xml 里 intent 的 action 一致。
      expect(src, contains('com.qinglan.weather.SHORTCUT'));
    });
  });

  test('通道名与 Kotlin 侧一致', () {
    final String src = File(
      'android/app/src/main/kotlin/com/qinglan/weather/MainActivity.kt',
    ).readAsStringSync();
    expect(src, contains(kAppShortcutChannel));
  });
}
