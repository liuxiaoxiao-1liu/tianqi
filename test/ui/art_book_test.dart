// ArtBook：解码缓存的行为约束——失败只记一次、超上限会淘汰、内存告警会全放。
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/ui/scene/art_book.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final ArtBook book = ArtBook.instance;

  tearDown(book.clear);

  testWidgets('素材解出来后可以 peek 到，clear 之后回到空', (tester) async {
    await tester.runAsync(() async {
      book.ensure('assets/overlays/03_fog.webp', targetWidth: 128);
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    expect(book.peek('assets/overlays/03_fog.webp'), isNotNull);
    expect(book.residentBytes, greaterThan(0));

    book.clear();
    expect(book.peek('assets/overlays/03_fog.webp'), isNull);
    expect(book.residentBytes, 0);
  });

  testWidgets('解不出来的素材只失败一次（不会每帧重试成解码风暴）', (tester) async {
    await tester.runAsync(() async {
      book.ensure('assets/scenes/does_not_exist.webp', targetWidth: 64);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    expect(book.failedPaths, contains('assets/scenes/does_not_exist.webp'));
    expect(book.peek('assets/scenes/does_not_exist.webp'), isNull);

    // 再调一次不应该重新进入 pending（否则说明失败没有被记住）。
    book.ensure('assets/scenes/does_not_exist.webp', targetWidth: 64);
    await tester.pump();
    expect(book.failedPaths, contains('assets/scenes/does_not_exist.webp'));
  });

  testWidgets('超过常驻上限时先淘汰最久未用的', (tester) async {
    final List<String> paths = <String>[
      'assets/overlays/01_rain.webp',
      'assets/overlays/02_snow.webp',
      'assets/overlays/03_fog.webp',
      'assets/overlays/04_lightning_bolt.webp',
      'assets/scenes/10_fog_night.webp',
    ];
    await tester.runAsync(() async {
      // 逐张解（等前一张完成再解下一张），淘汰顺序才是确定的。
      for (final path in paths) {
        book.ensure(path, targetWidth: 96);
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    });
    // 最多留 4 张：第 1 张应该已经被淘汰。
    final int resident = paths.where((String p) => book.peek(p) != null).length;
    expect(resident, lessThanOrEqualTo(4));
    expect(book.peek(paths.first), isNull);
    expect(book.peek(paths.last), isNotNull);
  });

  testWidgets('内存告警直接全放（不占着图等被系统杀）', (tester) async {
    await tester.runAsync(() async {
      book.ensure('assets/overlays/03_fog.webp', targetWidth: 96);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    expect(book.residentBytes, greaterThan(0));
    book.didHaveMemoryPressure();
    expect(book.residentBytes, 0);
  });

  test('prewarm(null) 是安全的空操作', () {
    book.prewarm(null);
  });

  test('素材存在性：二进制里的路径长度合理（防占位空文件）', () async {
    final ByteData data = await rootBundle.load('assets/scenes/03_cloudy.webp');
    expect(data.lengthInBytes, greaterThan(50 * 1024));
  });
}
