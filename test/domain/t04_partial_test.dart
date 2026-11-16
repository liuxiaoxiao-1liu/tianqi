// T-04 部分成功合并（03 §T-04 / C-09 的输入）。
//
// 断言：三组信号的 2³=8 种组合里，只有「forecast 失败且无缓存」会致命；
// AQI 失败只隐藏卡片（打降级标记）；minutely 为 null（未请求）不算失败。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/result.dart';
import 'package:tianqi/domain/merge/t04_partial.dart';
import 'package:tianqi/domain/models/air_quality.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/minutely_point.dart';
import 'package:tianqi/domain/models/page_state.dart';
import 'package:tianqi/domain/models/snapshot.dart';
import 'package:tianqi/domain/policy/c09_page_state.dart';

import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;

Section<ForecastData> forecastSection() => Section<ForecastData>(
      data: ForecastData.fromApiJson(validForecastJson(startTime: kNow - 2 * 3600)),
      fetchedAt: kNow,
    );

Section<AirQuality> aqiSection() => Section<AirQuality>(
      data: AirQuality.fromApiJson(validAqiJson(startTime: kNow - 24 * 3600)),
      fetchedAt: kNow,
    );

Section<List<MinutelyPoint>> minutelySection() => Section<List<MinutelyPoint>>(
      data: MinutelyPoint.listFromApiJson(
        validMinutelyJson(startTime: kNow)['minutely_15'] as Map<String, dynamic>,
      ),
      fetchedAt: kNow,
    );

const AppError kErr = AppError(kind: ErrorKind.serverError, message: 'boom');

void main() {
  group('T-04 三组信号 2³ = 8 种组合', () {
    for (final forecastOk in [true, false]) {
      for (final aqiOk in [true, false]) {
        for (final minutelyOk in [true, false]) {
          test('T-04 forecast=$forecastOk aqi=$aqiOk minutely=$minutelyOk', () {
            final data = mergePartial(PartialMergeInput(
              forecast: forecastOk ? Ok(forecastSection()) : const Err(kErr),
              aqi: aqiOk ? Ok(aqiSection()) : const Err(kErr),
              minutely: minutelyOk
                  ? Ok(minutelySection())
                  : const Err<Section<List<MinutelyPoint>>>(kErr),
            ));

            // forecast 是唯一致命项
            expect(data.forecast == null, !forecastOk);
            // AQI 失败只是隐藏卡片
            expect(data.aqi == null, !aqiOk);
            expect(data.degraded.contains(DegradedFlag.aqi), !aqiOk);
            // minutely 失败是「提示条整条不出现」
            expect(data.minutely == null, !minutelyOk);
            expect(data.degraded.contains(DegradedFlag.minutely), !minutelyOk);

            final page = composePageState(
              statuses: {
                SourceKind.forecast: forecastOk ? SourceStatus.fresh : SourceStatus.error,
                SourceKind.aqi: aqiOk ? SourceStatus.fresh : SourceStatus.error,
                SourceKind.minutely: minutelyOk ? SourceStatus.fresh : SourceStatus.error,
              },
              hasForecastCache: false,
              data: data,
            );

            // 只有 forecast 失败且无缓存才 FATAL
            expect(page.mode == PageMode.fatal, !forecastOk);
            expect(page.showRetry, !forecastOk);
            if (forecastOk) {
              expect(page.mode, PageMode.ready);
              expect(page.isReady, isTrue);
            } else {
              expect(page.isFatal, isTrue);
            }
          });
        }
      }
    }
  });

  group('T-04 minutely 未请求', () {
    test('minutely = null（条件请求未触发）不打 minutely 标记，只降级 AQI', () {
      final data = mergePartial(PartialMergeInput(
        forecast: Ok(forecastSection()),
        aqi: const Err(kErr),
        minutely: null,
      ));
      expect(data.minutely, isNull);
      expect(data.degraded.contains(DegradedFlag.minutely), isFalse);
      expect(data.degraded.contains(DegradedFlag.aqi), isTrue);
    });

    test('forecast 成功 + minutely 为 null → 页面 READY 且无 minutely 降级（提示条不出现）', () {
      final data = mergePartial(PartialMergeInput(
        forecast: Ok(forecastSection()),
        aqi: Ok(aqiSection()),
        minutely: null,
      ));
      expect(data.minutely, isNull);
      expect(data.degraded.contains(DegradedFlag.minutely), isFalse);
      expect(data.degraded.isEmpty, isTrue);

      final page = composePageState(
        statuses: const {
          SourceKind.forecast: SourceStatus.fresh,
          SourceKind.aqi: SourceStatus.fresh,
          SourceKind.minutely: SourceStatus.absent,
        },
        hasForecastCache: false,
        data: data,
      );
      expect(page.mode, PageMode.ready);
      expect(page.degraded.contains(DegradedFlag.minutely), isFalse);
    });
  });

  group('T-04 forecast 失败但有缓存', () {
    test('用 stale 顶替，打 forecastStale + stale，页面仍 READY 且可重试', () {
      final cached = forecastSection();
      final data = mergePartial(PartialMergeInput(
        forecast: const Err(kErr),
        cachedForecast: cached,
        aqi: const Err(kErr),
        minutely: null,
      ));

      expect(data.forecast, same(cached));
      expect(data.degraded.contains(DegradedFlag.forecastStale), isTrue);
      expect(data.degraded.contains(DegradedFlag.stale), isTrue);
      expect(data.degraded.contains(DegradedFlag.aqi), isTrue);

      final page = composePageState(
        statuses: const {
          SourceKind.forecast: SourceStatus.error,
          SourceKind.aqi: SourceStatus.error,
          SourceKind.minutely: SourceStatus.absent,
        },
        hasForecastCache: true,
        data: data,
      );
      expect(page.mode, PageMode.ready);
      expect(page.showRetry, isTrue);
      expect(page.degraded.contains(DegradedFlag.stale), isTrue);
      expect(page.degraded.contains(DegradedFlag.aqi), isTrue);
    });

    test('全部失败但有缓存 → 全 stale + 角标，而不是 FATAL', () {
      final data = mergePartial(PartialMergeInput(
        forecast: const Err(kErr),
        cachedForecast: forecastSection(),
        aqi: const Err(kErr),
        minutely: const Err(kErr),
      ));
      expect(data.forecast, isNotNull);
      expect(data.degraded.contains(DegradedFlag.forecastStale), isTrue);
      expect(data.degraded.contains(DegradedFlag.aqi), isTrue);
      expect(data.degraded.contains(DegradedFlag.minutely), isTrue);
    });
  });

  group('T-04 全部成功', () {
    test('无任何降级标记', () {
      final data = mergePartial(PartialMergeInput(
        forecast: Ok(forecastSection()),
        aqi: Ok(aqiSection()),
        minutely: Ok(minutelySection()),
      ));
      expect(data.forecast, isNotNull);
      expect(data.aqi, isNotNull);
      expect(data.minutely, isNotNull);
      expect(data.degraded.isEmpty, isTrue);
    });
  });
}
