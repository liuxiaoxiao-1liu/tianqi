// 关于页 / 更新日志页（P2-10）——之前 0 覆盖。
//
// 除了「能渲染」，这里还钉住一条容易长期漂移的一致性：
// `pubspec.yaml` 的版本、`UiStrings.appVersion`、`kChangelog` 首条、`CHANGELOG.md` 首个标题
// 必须是同一个版本号。改了发版号忘了同步，测试直接红。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/ui/changelog.dart';
import 'package:tianqi/ui/screens/about_screen.dart';
import 'package:tianqi/ui/screens/changelog_screen.dart';
import 'package:tianqi/ui/strings.dart';

Future<void> pumpAbout(WidgetTester tester) async {
  // 关于页内容比手机一屏长；用一块高一点的画布，省掉「先滚动再找」的噪声。
  tester.view.physicalSize = const Size(420, 1800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        keyValueStoreProvider.overrideWithValue(MemoryKeyValueStore()),
      ],
      child: const MaterialApp(home: AboutScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('版本号一致性', () {
    test('pubspec / UiStrings / kChangelog / CHANGELOG.md 四处同版本', () {
      final pubspec = File('pubspec.yaml').readAsLinesSync();
      final versionLine = pubspec.firstWhere(
        (String l) => l.startsWith('version:'),
      );
      // 1.2.0+3 → 1.2.0
      final pubspecVersion = versionLine
          .split(':')[1]
          .trim()
          .split('+')
          .first;

      expect(
        UiStrings.appVersion,
        pubspecVersion,
        reason: '关于页显示的版本要与 pubspec 一致（发版时改了 pubspec 忘了改文案）',
      );
      expect(
        kChangelog.first.version,
        pubspecVersion,
        reason: '更新日志首条必须是当前版本',
      );

      final changelogMd = File('CHANGELOG.md').readAsLinesSync();
      final heading = changelogMd.firstWhere(
        (String l) => l.startsWith('## '),
        orElse: () => '',
      );
      expect(heading, contains(pubspecVersion), reason: 'CHANGELOG.md 首个版本标题要同步');
      // 日期也要一致（1.2.0 — 2026-11-20）
      expect(heading, contains(kChangelog.first.date));
    });
  });

  testWidgets('关于页：版本号与四个入口都在', (tester) async {
    await pumpAbout(tester);
    expect(tester.takeException(), isNull);

    expect(find.text(UiStrings.appTitle), findsOneWidget);
    expect(find.textContaining(UiStrings.appVersion), findsOneWidget);
    expect(find.text(UiStrings.changelogTitle), findsOneWidget);
    expect(find.text(UiStrings.licensesTitle), findsOneWidget);
    expect(find.text(UiStrings.feedbackTitle), findsOneWidget);
    expect(find.text(UiStrings.diagnosticsExport), findsOneWidget);
  });

  testWidgets('关于页 → 更新日志：首条即当前版本，条目非空', (tester) async {
    await pumpAbout(tester);

    await tester.tap(find.text(UiStrings.changelogTitle));
    await tester.pumpAndSettle();

    expect(find.byType(ChangelogScreen), findsOneWidget);
    expect(find.text(kChangelog.first.version), findsOneWidget);
    // 每条日志至少一句话，不能出现空版本卡片。
    for (final entry in kChangelog) {
      expect(entry.items, isNotEmpty, reason: '${entry.version} 没有任何条目');
    }
  });

  testWidgets('反馈：没内置邮箱时明确告知走商店留言，而不是静默无反应', (tester) async {
    await pumpAbout(tester);
    expect(UiStrings.feedbackEmail, isEmpty, reason: '当前构建确实没有内置邮箱');

    await tester.tap(find.text(UiStrings.feedbackTitle));
    await tester.pumpAndSettle();

    expect(find.text(UiStrings.feedbackNoEmail), findsOneWidget);
  });
}
