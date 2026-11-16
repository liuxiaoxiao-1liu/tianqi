// W-13 太阳进度（03 §W-13）。
//
// 断言：正午 ≈ 0.5；日出瞬间 0；日落后 1；sunset == sunrise 不除零。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/weather/w13_sun_progress.dart';

const int kSunrise = 1794631200; // 06:00
const int kSunset = 1794674400; // 18:00（12h 后）

double progressAt(int now) {
  final p = sunProgress(now: now, sunrise: kSunrise, sunset: kSunset);
  expect(p, isA<SunProgressValue>());
  return (p as SunProgressValue).progress;
}

void main() {
  group('W-13 进度', () {
    test('正午 p ≈ 0.5', () {
      expect(progressAt(kSunrise + 6 * 3600), closeTo(0.5, 1e-9));
    });

    test('日出瞬间 0', () {
      expect(progressAt(kSunrise), 0);
    });

    test('日落后钳到 1', () {
      expect(progressAt(kSunset), 1);
      expect(progressAt(kSunset + 3600), 1);
      expect(progressAt(kSunset + 10 * 3600), 1);
    });

    test('日出前钳到 0', () {
      expect(progressAt(kSunrise - 1), 0);
      expect(progressAt(kSunrise - 3600), 0);
    });

    test('全程落在 [0,1]', () {
      for (var t = kSunrise - 7200; t <= kSunset + 7200; t += 600) {
        expect(progressAt(t), inInclusiveRange(0, 1));
      }
    });
  });

  group('W-13 极昼极夜与除零', () {
    test('sunrise == sunset → Polar(night)（实测：相等代表极夜，不是极昼）', () {
      final p = sunProgress(now: kSunrise + 100, sunrise: kSunrise, sunset: kSunrise);
      expect(p, isA<SunProgressPolar>());
      expect((p as SunProgressPolar).isDay, isFalse);
    });

    test('sunset < sunrise → Polar(night)', () {
      final p = sunProgress(now: kSunrise, sunrise: kSunset, sunset: kSunrise);
      expect(p, isA<SunProgressPolar>());
      expect((p as SunProgressPolar).isDay, isFalse);
    });

    test('sunrise / sunset 缺失 → Polar', () {
      expect(sunProgress(now: kSunrise, sunrise: null, sunset: kSunset), isA<SunProgressPolar>());
      expect(sunProgress(now: kSunrise, sunrise: kSunrise, sunset: null), isA<SunProgressPolar>());
    });
  });
}
