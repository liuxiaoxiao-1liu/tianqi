// P3-6：跟随系统深浅色；内容页卡片与页底在深色下不刺眼。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tianqi/ui/theme/app_theme.dart';
import 'package:tianqi/ui/theme/tokens.dart';
import 'package:tianqi/ui/widgets/page_card.dart';

void main() {
  test('浅色/深色主题的页底与亮度正确', () {
    final ThemeData light = buildAppTheme(Brightness.light);
    final ThemeData dark = buildAppTheme(Brightness.dark);

    expect(light.brightness, Brightness.light);
    expect(light.scaffoldBackgroundColor, kLightScaffold);
    expect(dark.brightness, Brightness.dark);
    expect(dark.scaffoldBackgroundColor, kDarkScaffold);
    expect(dark.colorScheme.onSurface.computeLuminance(), greaterThan(0.5));
  });

  testWidgets('系统深色时 PageCard 使用深色底与浅色文字', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        darkTheme: buildAppTheme(Brightness.dark),
        themeMode: ThemeMode.system,
        home: const Scaffold(body: PageCard(child: Text('深色卡片'))),
      ),
    );
    await tester.pumpAndSettle();

    final BuildContext context = tester.element(find.text('深色卡片'));
    expect(Theme.of(context).brightness, Brightness.dark);
    expect(pageCardColorOf(context), kPageCardDark);
    expect(pageCardBorderOf(context), kPageCardBorderDark);

    final Material material = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(PageCard),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(material.color, kPageCardDark);

    final Text text = tester.widget<Text>(find.text('深色卡片'));
    expect(
      text.style?.color ?? DefaultTextStyle.of(context).style.color,
      isNotNull,
    );
    expect(
      (text.style?.color ?? DefaultTextStyle.of(context).style.color)!
          .computeLuminance(),
      greaterThan(0.5),
    );
  });
}
