/// S-05 双跑校验（迁移期专用）。
///
/// 用途：换源前后确认「同一个地点，两个源差多少」，避免换完才发现偏了 3 度。
class DualRunThresholds {
  const DualRunThresholds({
    this.tempC = 1.0,
    this.codeMismatchRatio = 0.20,
    this.precipProbPct = 15,
    this.aqi = 20,
    this.minSamples = 50,
    this.consecutiveAllowed = 3,
  });

  final double tempC;
  final double codeMismatchRatio;
  final double precipProbPct;
  final double aqi;
  final int minSamples;
  final int consecutiveAllowed;
}

/// 一个抽样点（同 coords/now 的两源结果，时区统一转 int64 后再比）。
class DualRunSample {
  const DualRunSample({
    required this.time,
    this.tempA,
    this.tempB,
    this.kindAMatches,
    this.probA,
    this.probB,
    this.aqiA,
    this.aqiB,
  });

  final int time;
  final double? tempA;
  final double? tempB;

  /// W-01 归一后是否同码；null 表示样本缺失。
  final bool? kindAMatches;

  final int? probA;
  final int? probB;
  final int? aqiA;
  final int? aqiB;
}

enum DualRunVerdict {
  /// 样本不足，不得判通过。
  insufficientSamples,

  /// 全部在阈值内且样本足够 → 允许切换。
  pass,

  /// 某项连续超阈值 → 标红，该能力不切换。
  fail,
}

class DualRunReport {
  const DualRunReport({
    required this.verdict,
    required this.samples,
    required this.failedFields,
    this.maxTempDelta,
    this.codeMismatchRatio,
    this.maxProbDelta,
    this.maxAqiDelta,
  });

  final DualRunVerdict verdict;
  final int samples;
  final Set<String> failedFields;
  final double? maxTempDelta;
  final double? codeMismatchRatio;
  final double? maxProbDelta;
  final double? maxAqiDelta;
}

DualRunReport evaluateDualRun(
  List<DualRunSample> samples, {
  DualRunThresholds thresholds = const DualRunThresholds(),
}) {
  final sorted = [...samples]..sort((a, b) => a.time.compareTo(b.time));
  final failed = <String>{};

  double? maxTemp;
  double? maxProb;
  double? maxAqi;
  var codeChecks = 0;
  var codeMismatches = 0;
  var tempStreak = 0;
  var codeStreak = 0;
  var probStreak = 0;
  var aqiStreak = 0;

  for (final s in sorted) {
    if (s.tempA != null && s.tempB != null) {
      final d = (s.tempA! - s.tempB!).abs();
      maxTemp = maxTemp == null || d > maxTemp ? d : maxTemp;
      tempStreak = d > thresholds.tempC ? tempStreak + 1 : 0;
      if (tempStreak >= thresholds.consecutiveAllowed) {
        failed.add('temperature');
      }
    }
    if (s.kindAMatches != null) {
      codeChecks++;
      if (s.kindAMatches == false) codeMismatches++;
      codeStreak = s.kindAMatches == false ? codeStreak + 1 : 0;
      if (codeStreak >= thresholds.consecutiveAllowed) {
        failed.add('weather_code');
      }
    }
    if (s.probA != null && s.probB != null) {
      final d = (s.probA! - s.probB!).abs().toDouble();
      maxProb = maxProb == null || d > maxProb ? d : maxProb;
      probStreak = d > thresholds.precipProbPct ? probStreak + 1 : 0;
      if (probStreak >= thresholds.consecutiveAllowed) {
        failed.add('precip_probability');
      }
    }
    if (s.aqiA != null && s.aqiB != null) {
      final d = (s.aqiA! - s.aqiB!).abs().toDouble();
      maxAqi = maxAqi == null || d > maxAqi ? d : maxAqi;
      aqiStreak = d > thresholds.aqi ? aqiStreak + 1 : 0;
      if (aqiStreak >= thresholds.consecutiveAllowed) failed.add('aqi');
    }
  }

  final ratio = codeChecks == 0 ? null : codeMismatches / codeChecks;
  if (ratio != null && ratio > thresholds.codeMismatchRatio) {
    failed.add('weather_code_ratio');
  }

  DualRunVerdict verdict;
  if (sorted.length < thresholds.minSamples) {
    verdict = DualRunVerdict.insufficientSamples;
  } else if (failed.isEmpty) {
    verdict = DualRunVerdict.pass;
  } else {
    verdict = DualRunVerdict.fail;
  }

  return DualRunReport(
    verdict: verdict,
    samples: sorted.length,
    failedFields: failed,
    maxTempDelta: maxTemp,
    codeMismatchRatio: ratio,
    maxProbDelta: maxProb,
    maxAqiDelta: maxAqi,
  );
}
