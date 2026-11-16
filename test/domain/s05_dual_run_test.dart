// S-05 双跑校验（05 §S-05）。
//
// 断言：三档偏差夹具（轻微/临界/明显）；样本 < 50 判 insufficientSamples。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/provider/s05_dual_run.dart';

const int kBase = 1794672000;

DualRunSample sample(
  int i, {
  double? tempA,
  double? tempB,
  bool? codeMatch,
  int? probA,
  int? probB,
  int? aqiA,
  int? aqiB,
}) =>
    DualRunSample(
      time: kBase + i * 3600,
      tempA: tempA,
      tempB: tempB,
      kindAMatches: codeMatch,
      probA: probA,
      probB: probB,
      aqiA: aqiA,
      aqiB: aqiB,
    );

List<DualRunSample> series(
  int count, {
  double tempDelta = 0,
  int probDelta = 0,
  int aqiDelta = 0,
  bool codeMatch = true,
}) =>
    List<DualRunSample>.generate(
      count,
      (i) => sample(
        i,
        tempA: 20,
        tempB: 20 + tempDelta,
        codeMatch: codeMatch,
        probA: 50,
        probB: 50 + probDelta,
        aqiA: 100,
        aqiB: 100 + aqiDelta,
      ),
    );

void main() {
  group('S-05 三档偏差夹具', () {
    test('轻微：ΔT=0.5 / Δprob=5 / Δaqi=5 / 码全同 → pass', () {
      final r = evaluateDualRun(series(50, tempDelta: 0.5, probDelta: 5, aqiDelta: 5));
      expect(r.verdict, DualRunVerdict.pass);
      expect(r.failedFields, isEmpty);
      expect(r.samples, 50);
      expect(r.maxTempDelta, closeTo(0.5, 1e-9));
    });

    test('临界：ΔT=1.0 / Δprob=15 / Δaqi=20（都在阈值上，不超）→ pass', () {
      final r = evaluateDualRun(series(50, tempDelta: 1.0, probDelta: 15, aqiDelta: 20));
      expect(r.verdict, DualRunVerdict.pass);
      expect(r.failedFields, isEmpty);
    });

    test('明显：ΔT=1.2 连续 3 点 → 标红 temperature → fail', () {
      final r = evaluateDualRun(series(50, tempDelta: 1.2));
      expect(r.verdict, DualRunVerdict.fail);
      expect(r.failedFields, contains('temperature'));
    });

    test('Δprob=20 连续 3 点 → 标红 precip_probability', () {
      final r = evaluateDualRun(series(50, probDelta: 20));
      expect(r.verdict, DualRunVerdict.fail);
      expect(r.failedFields, contains('precip_probability'));
    });

    test('Δaqi=25 连续 3 点 → 标红 aqi', () {
      final r = evaluateDualRun(series(50, aqiDelta: 25));
      expect(r.verdict, DualRunVerdict.fail);
      expect(r.failedFields, contains('aqi'));
    });

    test('只有 2 点超阈值（未连续 3 点）→ 不标红', () {
      final samples = [
        ...series(10),
        sample(10, tempA: 20, tempB: 25),
        sample(11, tempA: 20, tempB: 25),
        ...List<DualRunSample>.generate(38, (i) => sample(12 + i, tempA: 20, tempB: 20)),
      ];
      final r = evaluateDualRun(samples);
      expect(r.failedFields, isNot(contains('temperature')));
      expect(r.verdict, DualRunVerdict.pass);
    });
  });

  group('S-05 样本数门槛', () {
    test('样本 < 50 → insufficientSamples（即使全部一致也不得判通过）', () {
      final r = evaluateDualRun(series(49));
      expect(r.verdict, DualRunVerdict.insufficientSamples);
      expect(r.samples, 49);
    });

    test('正好 50 → 可以判 pass', () {
      expect(evaluateDualRun(series(50)).verdict, DualRunVerdict.pass);
    });

    test('空样本 → insufficientSamples', () {
      expect(evaluateDualRun(const []).verdict, DualRunVerdict.insufficientSamples);
    });

    test('minSamples 可配置', () {
      final r = evaluateDualRun(
        series(10),
        thresholds: const DualRunThresholds(minSamples: 10),
      );
      expect(r.verdict, DualRunVerdict.pass);
    });
  });

  group('S-05 码不一致比例', () {
    test('码不一致比例 > 20% → weather_code_ratio 标红', () {
      final samples = List<DualRunSample>.generate(50, (i) => sample(i, codeMatch: i.isEven));
      final r = evaluateDualRun(samples);
      expect(r.codeMismatchRatio, closeTo(0.5, 1e-9));
      expect(r.failedFields, contains('weather_code_ratio'));
      expect(r.verdict, DualRunVerdict.fail);
    });

    test('码不一致比例 = 20%（不超）→ 不标红 ratio', () {
      final samples = List<DualRunSample>.generate(50, (i) => sample(i, codeMatch: i >= 10));
      final r = evaluateDualRun(samples);
      expect(r.codeMismatchRatio, closeTo(0.2, 1e-9));
      expect(r.failedFields, isNot(contains('weather_code_ratio')));
    });

    test('没有码样本 → ratio 为 null，不误判', () {
      final r = evaluateDualRun(List.generate(50, (i) => sample(i, tempA: 20, tempB: 20)));
      expect(r.codeMismatchRatio, isNull);
      expect(r.verdict, DualRunVerdict.pass);
    });
  });

  group('S-05 缺失字段', () {
    test('温度缺失的样本不参与 ΔT', () {
      final r = evaluateDualRun(List.generate(50, (i) => sample(i)));
      expect(r.maxTempDelta, isNull);
      expect(r.verdict, DualRunVerdict.pass);
    });

    test('maxProbDelta / maxAqiDelta 记录最大值', () {
      final samples = [
        sample(0, probA: 10, probB: 30, aqiA: 50, aqiB: 90),
        ...List<DualRunSample>.generate(49, (i) => sample(1 + i, probA: 10, probB: 12, aqiA: 50, aqiB: 55)),
      ];
      final r = evaluateDualRun(samples);
      expect(r.maxProbDelta, closeTo(20, 1e-9));
      expect(r.maxAqiDelta, closeTo(40, 1e-9));
    });
  });
}
