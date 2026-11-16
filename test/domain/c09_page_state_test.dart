// C-09 页面状态合成（04 §C-09）。
//
// 断言：5³ = 125 种组合全扫（抽样 20 条断言 + 全量不变式），
// FATAL 仅出现在 forecast 失败且无缓存；其余源只降级不报错。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/result.dart';
import 'package:tianqi/domain/models/air_quality.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/page_state.dart';
import 'package:tianqi/domain/models/snapshot.dart';
import 'package:tianqi/domain/policy/c09_page_state.dart';

import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;

PageData pageData() => PageData(
      forecast: Section<ForecastData>(
        data: ForecastData.fromApiJson(validForecastJson(startTime: kNow - 2 * 3600)),
        fetchedAt: kNow,
      ),
      aqi: Section<AirQuality>(data: AirQuality(time: kNow, eaqi: 50), fetchedAt: kNow),
    );

void main() {
  group('C-09 单条规则', () {
    test('forecast error 且无缓存 → FATAL + 重试', () {
      final p = composePageState(
        statuses: const {SourceKind.forecast: SourceStatus.error},
        hasForecastCache: false,
        data: null,
      );
      expect(p.mode, PageMode.fatal);
      expect(p.showRetry, isTrue);
      expect(p.isFatal, isTrue);
      expect(p.message, isNotEmpty);
    });

    test('forecast loading 且无缓存 → LOADING（骨架屏）', () {
      final p = composePageState(
        statuses: const {SourceKind.forecast: SourceStatus.loading},
        hasForecastCache: false,
        data: null,
      );
      expect(p.mode, PageMode.loading);
      expect(p.showRetry, isFalse);
    });

    test('forecast fresh → READY，无降级', () {
      final p = composePageState(
        statuses: const {
          SourceKind.forecast: SourceStatus.fresh,
          SourceKind.aqi: SourceStatus.fresh,
          SourceKind.minutely: SourceStatus.fresh,
        },
        hasForecastCache: true,
        data: pageData(),
      );
      expect(p.mode, PageMode.ready);
      expect(p.degraded.isEmpty, isTrue);
      expect(p.showRetry, isFalse);
    });

    test('AQI 失败只打 aqi 降级，页面仍 READY', () {
      final p = composePageState(
        statuses: const {
          SourceKind.forecast: SourceStatus.fresh,
          SourceKind.aqi: SourceStatus.error,
        },
        hasForecastCache: true,
        data: pageData(),
      );
      expect(p.mode, PageMode.ready);
      expect(p.degraded.contains(DegradedFlag.aqi), isTrue);
    });

    test('AQI absent（源无该能力）也算降级', () {
      final p = composePageState(
        statuses: const {
          SourceKind.forecast: SourceStatus.fresh,
          SourceKind.aqi: SourceStatus.absent,
        },
        hasForecastCache: true,
        data: pageData(),
      );
      expect(p.degraded.contains(DegradedFlag.aqi), isTrue);
    });

    test('minutely 失败 → minutely 降级；absent 不算失败', () {
      final failed = composePageState(
        statuses: const {
          SourceKind.forecast: SourceStatus.fresh,
          SourceKind.minutely: SourceStatus.error,
        },
        hasForecastCache: true,
        data: pageData(),
      );
      expect(failed.degraded.contains(DegradedFlag.minutely), isTrue);

      final absent = composePageState(
        statuses: const {
          SourceKind.forecast: SourceStatus.fresh,
          SourceKind.minutely: SourceStatus.absent,
        },
        hasForecastCache: true,
        data: pageData(),
      );
      expect(absent.degraded.contains(DegradedFlag.minutely), isFalse);
    });

    test('alerts 失败 → alerts 降级（W-16 中性文案依据）', () {
      final p = composePageState(
        statuses: const {
          SourceKind.forecast: SourceStatus.fresh,
          SourceKind.alerts: SourceStatus.error,
        },
        hasForecastCache: true,
        data: pageData(),
      );
      expect(p.degraded.contains(DegradedFlag.alerts), isTrue);
    });

    test('forecast error 但有缓存 → READY + 可重试，且保留 T-04 的 stale 标记', () {
      // 真实链路上 T-04 已经给出 forecastStale/stale（mergePartial），C-09 负责透传。
      final data = PageData(
        forecast: pageData().forecast,
        degraded: const DegradedFlags({DegradedFlag.forecastStale, DegradedFlag.stale}),
      );
      final p = composePageState(
        statuses: const {SourceKind.forecast: SourceStatus.error},
        hasForecastCache: true,
        data: data,
      );
      expect(p.mode, PageMode.ready);
      expect(p.showRetry, isTrue);
      expect(p.degraded.contains(DegradedFlag.stale), isTrue);
      expect(p.degraded.contains(DegradedFlag.forecastStale), isTrue);
    });

    test('任一源 stale → stale 标记', () {
      final p = composePageState(
        statuses: const {
          SourceKind.forecast: SourceStatus.fresh,
          SourceKind.aqi: SourceStatus.stale,
        },
        hasForecastCache: true,
        data: pageData(),
      );
      expect(p.degraded.contains(DegradedFlag.stale), isTrue);
    });
  });

  group('C-09 5³ = 125 种组合的全量不变式', () {
    test('FATAL 只在 forecast error 且无缓存时出现', () {
      var fatalCount = 0;
      var loadingCount = 0;
      var readyCount = 0;

      for (final f in SourceStatus.values) {
        for (final a in SourceStatus.values) {
          for (final m in SourceStatus.values) {
            final statuses = {
              SourceKind.forecast: f,
              SourceKind.aqi: a,
              SourceKind.minutely: m,
            };
            final p = composePageState(
              statuses: statuses,
              hasForecastCache: false,
              data: pageData(),
            );

            final shouldFatal = f == SourceStatus.error;
            final shouldLoading = f == SourceStatus.loading;
            expect(p.mode == PageMode.fatal, shouldFatal,
                reason: 'forecast=${f.name} aqi=${a.name} minutely=${m.name}');
            expect(p.mode == PageMode.loading, shouldLoading,
                reason: 'forecast=${f.name} aqi=${a.name} minutely=${m.name}');
            if (!shouldFatal && !shouldLoading) {
              readyCount++;
              expect(p.mode, PageMode.ready);
            }
            if (shouldFatal) {
              fatalCount++;
              expect(p.showRetry, isTrue);
              // FATAL 提前返回：其余源的降级标记不影响致命判定，也不改变 mode
              expect(p.mode, PageMode.fatal);
            }
            if (shouldLoading) loadingCount++;
          }
        }
      }

      // 5 个 forecast 状态里只有 1 个 error / 1 个 loading
      expect(fatalCount, 25);
      expect(loadingCount, 25);
      expect(readyCount, 75);
    });

    test('有缓存时永不 FATAL/LOADING', () {
      for (final f in SourceStatus.values) {
        final p = composePageState(
          statuses: {SourceKind.forecast: f},
          hasForecastCache: true,
          data: pageData(),
        );
        expect(p.mode, isNot(PageMode.fatal), reason: f.name);
        expect(p.mode, isNot(PageMode.loading), reason: f.name);
      }
    });
  });

  group('C-09 statusFromResult 桥接（C-03 → C-09）', () {
    test('有缓存且来自 stale → stale', () {
      expect(
        statusFromResult(
          result: const Ok<int>(1),
          hasCache: true,
          wasStaleFromCache: true,
        ),
        SourceStatus.stale,
      );
    });

    test('成功且非 stale → fresh', () {
      expect(
        statusFromResult(result: const Ok<int>(1), hasCache: false, wasStaleFromCache: false),
        SourceStatus.fresh,
      );
    });

    test('失败但有缓存 → stale；无缓存 → error', () {
      expect(
        statusFromResult(
          result: const Err<int>(AppError(kind: ErrorKind.offline)),
          hasCache: true,
          wasStaleFromCache: false,
        ),
        SourceStatus.stale,
      );
      expect(
        statusFromResult(
          result: const Err<int>(AppError(kind: ErrorKind.offline)),
          hasCache: false,
          wasStaleFromCache: false,
        ),
        SourceStatus.error,
      );
    });
  });
}
