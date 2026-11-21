// 透明显影的回归锁：淡底必须足够轻、静态区块不能叠毛玻璃、
// 长文区块里的 ListTile 不能因为底板而丢失 ink。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tianqi/ui/theme/tokens.dart';
import 'package:tianqi/ui/widgets/glass_card.dart';
import 'package:tianqi/ui/widgets/surface.dart';

void _noop() {}

void main() {
  test('写实前景的淡底与阴影 token', () {
    final fg = UiForeground.fromScene(darkInk: false);

    expect(fg.rowTint.a, closeTo(0.06, 0.01), reason: '行淡底约 6%');
    expect(fg.frostColor.a, closeTo(0.08, 0.01), reason: '磨砂条约 8%');
    expect(fg.textShadow, isNotEmpty);
    expect(fg.strongTextShadow, hasLength(2));
    expect(
      fg.cardColor.a,
      greaterThan(fg.frostColor.a),
      reason: '完整玻璃仍然比磨砂条重，只能留给浮层',
    );
  });

  testWidgets('磨砂条不叠 BackdropFilter，浮层才做玻璃', (tester) async {
    final fg = UiForeground.fromScene(darkInk: false);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassCard(
            foreground: fg,
            variant: GlassVariant.frosted,
            child: const Text('磨砂条'),
          ),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassCard(foreground: fg, child: const Text('浮层')),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsOneWidget);
  });

  testWidgets('FrostedSection 里的 ListTile 可正常渲染', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FrostedSection(
            child: ListTile(title: Text('条目'), onTap: _noop),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('条目'), findsOneWidget);
  });
}
