// P3-6：跟随系统深浅色；内容页区块与页底在深色下不刺眼。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tianqi/ui/theme/app_theme.dart';
import 'package:tianqi/ui/theme/tokens.dart';
import 'package:tianqi/ui/widgets/surface.dart';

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

  testWidgets('系统深色时 FrostedSection 使用深色表面与浅色文字', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    final ThemeData dark = buildAppTheme(Brightness.dark);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        darkTheme: dark,
        themeMode: ThemeMode.system,
        home: const Scaffold(body: FrostedSection(child: Text('深色区块'))),
      ),
    );
    await tester.pumpAndSettle();

    final BuildContext context = tester.element(find.text('深色区块'));
    expect(Theme.of(context).brightness, Brightness.dark);
    expect(pageCardBorderOf(context), kPageCardBorderDark);

    final Material material = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(FrostedSection),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(material.color, dark.colorScheme.surface.withValues(alpha: 0.35));

    final Text text = tester.widget<Text>(find.text('深色区块'));
    expect(
      (text.style?.color ?? DefaultTextStyle.of(context).style.color)!
          .computeLuminance(),
      greaterThan(0.5),
    );
  });
}
