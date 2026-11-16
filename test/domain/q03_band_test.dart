// Q-03 分档与健康建议（03 §Q-03）。
//
// 断言：每个边界 ±1（0/50/51/150/151/200/201/300/301/500/>500）；>500 钳制严重；null → unknown。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/aqi/q03_band.dart';

void main() {
  group('Q-03 中国 AQI 分档（右闭区间）', () {
    test('0 → 优；50 → 优（边界归较轻一档）', () {
      expect(aqiBandOf(0), AqiBand.excellent);
      expect(aqiBandOf(50), AqiBand.excellent);
    });

    test('51 → 良；100 → 良', () {
      expect(aqiBandOf(51), AqiBand.good);
      expect(aqiBandOf(100), AqiBand.good);
    });

    test('101 → 轻度；150 → 轻度', () {
      expect(aqiBandOf(101), AqiBand.light);
      expect(aqiBandOf(150), AqiBand.light);
    });

    test('151 → 中度；200 → 中度', () {
      expect(aqiBandOf(151), AqiBand.moderate);
      expect(aqiBandOf(200), AqiBand.moderate);
    });

    test('201 → 重度；300 → 重度', () {
      expect(aqiBandOf(201), AqiBand.heavy);
      expect(aqiBandOf(300), AqiBand.heavy);
    });

    test('301 → 严重；500 → 严重；>500 钳制到严重', () {
      expect(aqiBandOf(301), AqiBand.severe);
      expect(aqiBandOf(500), AqiBand.severe);
      expect(aqiBandOf(501), AqiBand.severe);
      expect(aqiBandOf(10000), AqiBand.severe);
    });

    test('null / 负数 → unknown', () {
      expect(aqiBandOf(null), AqiBand.unknown);
      expect(aqiBandOf(-1), AqiBand.unknown);
    });

    test('全边界 ±1 扫一遍', () {
      final expected = <int, AqiBand>{
        0: AqiBand.excellent,
        49: AqiBand.excellent,
        50: AqiBand.excellent,
        51: AqiBand.good,
        99: AqiBand.good,
        100: AqiBand.good,
        101: AqiBand.light,
        149: AqiBand.light,
        150: AqiBand.light,
        151: AqiBand.moderate,
        199: AqiBand.moderate,
        200: AqiBand.moderate,
        201: AqiBand.heavy,
        299: AqiBand.heavy,
        300: AqiBand.heavy,
        301: AqiBand.severe,
        500: AqiBand.severe,
      };
      expected.forEach((aqi, band) {
        expect(aqiBandOf(aqi), band, reason: 'aqi=$aqi');
      });
    });
  });

  group('Q-03 分档信息', () {
    test('每档都有 colorKey / label / advice，颜色只给 token key', () {
      for (final band in AqiBand.values) {
        final info = kAqiBands[band]!;
        expect(info.colorKey, isNotEmpty);
        expect(info.label, isNotEmpty);
        expect(info.colorKey.startsWith('aqi.'), isTrue);
      }
    });

    test('六档标签与建议文案符合手册', () {
      expect(aqiBandInfo(30).label, '优');
      expect(aqiBandInfo(30).advice, '可正常户外活动');
      expect(aqiBandInfo(80).label, '良');
      expect(aqiBandInfo(120).label, '轻度污染');
      expect(aqiBandInfo(180).label, '中度污染');
      expect(aqiBandInfo(250).label, '重度污染');
      expect(aqiBandInfo(400).label, '严重污染');
      expect(aqiBandInfo(null).label, '—');
    });

    test('颜色 key 互不相同（不靠颜色单独承载信息由 UI 负责）', () {
      final keys = AqiBand.values.map((b) => kAqiBands[b]!.colorKey).toSet();
      expect(keys, hasLength(AqiBand.values.length));
    });
  });

  group('Q-03 欧洲 AQI 分档', () {
    test('0–20 好 / 20–40 尚可 / 40–60 中等 / 60–80 差 / 80–100 很差 / >100 极差', () {
      expect(euAqiBandInfo(0).band, AqiBand.excellent);
      expect(euAqiBandInfo(20).band, AqiBand.excellent);
      expect(euAqiBandInfo(21).band, AqiBand.good);
      expect(euAqiBandInfo(40).band, AqiBand.good);
      expect(euAqiBandInfo(41).band, AqiBand.light);
      expect(euAqiBandInfo(60).band, AqiBand.light);
      expect(euAqiBandInfo(61).band, AqiBand.moderate);
      expect(euAqiBandInfo(80).band, AqiBand.moderate);
      expect(euAqiBandInfo(81).band, AqiBand.heavy);
      expect(euAqiBandInfo(100).band, AqiBand.heavy);
      expect(euAqiBandInfo(101).band, AqiBand.severe);
    });

    test('null → unknown', () {
      expect(euAqiBandInfo(null).band, AqiBand.unknown);
    });
  });
}
