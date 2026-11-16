// 合规区块（设置页/关于页共用）：和风唯一源的署名与「未配置」提示。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/data/api/qweather_api.dart';
import 'package:tianqi/data/api/qweather_config.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/ui/material.dart';
import 'package:tianqi/ui/privacy_policy.dart';
import 'package:tianqi/ui/strings.dart';
import 'package:tianqi/ui/widgets/legal_sections.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Widget _wrap({required QWeatherApi? api}) => ProviderScope(
      overrides: [qweatherApiProvider.overrideWithValue(api)],
      child: MaterialApp(
        home: Scaffold(
          body: Material(
            child: SingleChildScrollView(child: DataSourceSection()),
          ),
        ),
      ),
    );

void main() {
  testWidgets('配置了和风 → 逐项署名 + 官网链接，无「未配置」提示', (tester) async {
    await tester.pumpWidget(
      _wrap(api: QWeatherApi(host: 'x.qweatherapi.com', apiKey: 'k')),
    );

    expect(
      find.textContaining('${UiStrings.sourceCurrentPrefix}：${UiStrings.sourceQWeather}'),
      findsOneWidget,
    );
    expect(find.textContaining('QWeather Developers License'), findsOneWidget);
    expect(find.textContaining(QWeatherConfig.homepage), findsOneWidget);
    expect(find.text(UiStrings.sourceMissingConfig), findsNothing);
  });

  testWidgets('未配置 → 显示「数据源未配置」（fail-fast 可见）', (tester) async {
    await tester.pumpWidget(_wrap(api: null));

    expect(find.text(UiStrings.sourceMissingConfig), findsOneWidget);
  });

  // 回归：2026-11-16 之前文案写「不保存原始坐标」，而 Snapshot.toCacheJson() 确实写入
  // 含 lat/lon 的 location，LocationService 另存 location:lastKnown 48h（见 06 D-16）。
  group('隐私文案与实现一致', () {
    test('不再声称「不保存原始坐标」', () {
      expect(UiStrings.privacySummary, isNot(contains('不保存原始坐标')));
      expect(UiStrings.privacySummary, isNot(contains('不落盘原始坐标')));
    });

    test('如实写明坐标在本机、并保留「上次位置」48 小时', () {
      expect(UiStrings.privacySummary, contains('坐标'));
      expect(UiStrings.privacySummary, contains('本机'));
      expect(UiStrings.privacySummary, contains('48 小时'));
    });

    // 摘要声称「不参与系统云备份」——这句话只有 manifest 关掉备份才成立。
    // 文案与 Android 配置是同一份承诺的两半，任一边改动而另一边没跟上，这条会红。
    test('声称不参与云备份 ⇔ manifest allowBackup="false"', () {
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      final claimsNoBackup = UiStrings.privacySummary.contains('云备份');
      final backupDisabled =
          RegExp(r'android:allowBackup="false"').hasMatch(manifest);

      if (claimsNoBackup) {
        expect(
          backupDisabled,
          isTrue,
          reason: '隐私文案承诺「不参与系统云备份」，但 AndroidManifest 未设 '
              'android:allowBackup="false"，含坐标的缓存会被系统备份上云',
        );
      }
    });

    // 隐私政策页比摘要多披露两件事：加速度计的用途与「坐标会发给数据源」。
    test('完整政策覆盖加速度计与对外发送范围', () {
      final policy = kPrivacyPolicy
          .map((PrivacyClause c) => '${c.title}${c.body}')
          .join('\n');
      expect(policy, contains('加速度计'));
      expect(policy, contains('不落盘'));
      expect(policy, contains('和风天气'));
    });
  });

  testWidgets('隐私区块可渲染：说明与权限两句都在', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: PrivacySection()),
        ),
      ),
    );

    expect(find.text(UiStrings.privacySection), findsOneWidget);
    expect(find.text(UiStrings.privacyBody), findsOneWidget);
    expect(find.text(UiStrings.permissionNote), findsOneWidget);
  });
}
