// W-07 温度曲线坐标映射（03 §W-07）。
//
// 断言：全等温不产生 NaN；单点；两点；坐标全部落在 pad 范围内；缺失点不产生 NaN。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/hour_point.dart';
import 'package:tianqi/domain/weather/w07_curve_mapping.dart';

const double kW = 300;
const double kH = 120;

List<HourPoint> pts(List<double?> temps, {int start = 1794708000}) =>
    List<HourPoint>.generate(temps.length, (i) => HourPoint(time: start + i * 3600, tempC: temps[i]));

void main() {
  group('W-07 基本映射', () {
    test('输出与输入等长、顺序一致', () {
      final points = pts([10, 12, 14, 13]);
      final out = mapTemperatureCurve(points: points, width: kW, height: kH);
      expect(out, hasLength(4));
      for (var i = 1; i < out.length; i++) {
        expect(out[i].x, greaterThan(out[i - 1].x));
      }
    });

    test('最高温落在 padTop，最低温落在 padTop + 可用高度', () {
      final points = pts([10, 20, 15]);
      final out = mapTemperatureCurve(
        points: points,
        width: kW,
        height: kH,
        padTop: 10,
        padBottom: 20,
      );
      // 最高温（20）→ y = padTop；最低温（10）→ y = padTop + (H - pads)
      expect(out[1].y, closeTo(10, 1e-9));
      expect(out[0].y, closeTo(10 + (kH - 10 - 20), 1e-9));
      expect(out[2].y, inInclusiveRange(10, 110));
    });

    test('全部坐标落在 pad 允许范围内', () {
      final points = pts([10, 12, 25, -3, 18]);
      final out = mapTemperatureCurve(
        points: points,
        width: kW,
        height: kH,
        padLeft: 8,
        padRight: 8,
        padTop: 6,
        padBottom: 6,
      );
      for (final p in out) {
        expect(p.x, inInclusiveRange(8, kW - 8));
        expect(p.y, inInclusiveRange(6, kH - 6));
      }
    });

    test('首点 x = padLeft，末点 x = width - padRight', () {
      final points = pts([10, 12, 14]);
      final out = mapTemperatureCurve(
        points: points,
        width: kW,
        height: kH,
        padLeft: 20,
        padRight: 30,
      );
      expect(out.first.x, 20);
      expect(out.last.x, closeTo(kW - 30, 1e-9));
    });
  });

  group('W-07 边界', () {
    test('全等温（span=0）不产生 NaN，曲线是水平线', () {
      final out = mapTemperatureCurve(points: pts([20, 20, 20, 20]), width: kW, height: kH);
      for (final p in out) {
        expect(p.y.isNaN, isFalse);
        expect(p.x.isNaN, isFalse);
        expect(p.y, closeTo(out.first.y, 1e-9));
      }
    });

    test('单点 → x = padLeft，一个输出', () {
      final out = mapTemperatureCurve(points: pts([18]), width: kW, height: kH, padLeft: 16);
      expect(out, hasLength(1));
      expect(out.first.x, 16);
      expect(out.first.y.isNaN, isFalse);
    });

    test('两点 → 铺满左右', () {
      final out = mapTemperatureCurve(points: pts([10, 20]), width: kW, height: kH);
      expect(out, hasLength(2));
      expect(out.first.x, 0);
      expect(out.last.x, kW);
    });

    test('空数组 → 空输出（不抛）', () {
      expect(mapTemperatureCurve(points: const [], width: kW, height: kH), isEmpty);
    });

    test('中间缺失（null）不产生 NaN，用相邻有效值补齐', () {
      final out = mapTemperatureCurve(points: pts([10, null, 20]), width: kW, height: kH);
      for (final p in out) {
        expect(p.y.isNaN, isFalse);
      }
      expect(out[1].y, inInclusiveRange(0, kH));
    });

    test('全缺失 → 压成中线，不抛异常', () {
      final out = mapTemperatureCurve(
        points: pts([null, null]),
        width: kW,
        height: kH,
        padTop: 10,
        padBottom: 10,
      );
      expect(out, hasLength(2));
      for (final p in out) {
        expect(p.y, closeTo(10 + (kH - 20) / 2, 1e-9));
      }
    });
  });
}
