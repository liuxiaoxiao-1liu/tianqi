// 合规区块（设置页/关于页共用）：和风唯一源的署名与「未配置」提示。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/data/api/qweather_api.dart';
import 'package:tianqi/data/api/qweather_config.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/ui/material.dart';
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
      expect(UiStrings.privacyBody, isNot(contains('不保存原始坐标')));
      expect(UiStrings.privacyBody, isNot(contains('不落盘原始坐标')));
    });

    test('如实写明坐标在本机、并保留「上次位置」48 小时', () {
      expect(UiStrings.privacyBody, contains('坐标'));
      expect(UiStrings.privacyBody, contains('本机'));
      expect(UiStrings.privacyBody, contains('48 小时'));
    });

    test('保留加速度计「不落盘、不出设备」的承诺', () {
      expect(UiStrings.privacyBody, contains('加速度计'));
      expect(UiStrings.privacyBody, contains('不落盘'));
      expect(UiStrings.privacyBody, contains('不出设备'));
    });

    test('不把「不上传」写成绝对承诺（系统云备份不在 App 控制内，见 07 P0-6）', () {
      expect(UiStrings.privacyBody, isNot(contains('不上传任何数据')));
      expect(UiStrings.privacyBody, contains('不向自己的服务器上传'));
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
