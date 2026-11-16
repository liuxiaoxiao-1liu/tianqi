// W-14 未来 1 小时降水临近判定（含滞后，03 §W-14）。
//
// 断言：全干、30 分钟后雨（2 点连续 → starting）、单点毛刺 → none、
// 当前雨 → 45 分钟后停（ending）、当前雨且未来全湿（ongoing）、
// 概率 60% 但 p=0（→ none）、now 落在 15 分钟格中间。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/minutely_point.dart';
import 'package:tianqi/domain/weather/w14_precip_nowcast.dart';

const int kBase = 1794672000; // 某个 15 分钟格起点
const int kStep = 900;

MinutelyPoint point(int index, double precip, int prob) =>
    MinutelyPoint(time: kBase + index * kStep, precipMm: precip, probPct: prob);

List<MinutelyPoint> build(List<(double, int)> spec) =>
    List<MinutelyPoint>.generate(spec.length, (i) => point(i, spec[i].$1, spec[i].$2));

PrecipNowcast run(List<MinutelyPoint> points, {int? now}) =>
    precipNowcast(points: points, now: now ?? kBase);

void main() {
  group('W-14 状态判定', () {
    test('全干 → none', () {
      final r = run(build(List.filled(6, (0.0, 0))));
      expect(r.state, PrecipState.none);
      expect(r.at, isNull);
      expect(r.isRainImminent, isFalse);
    });

    test('干 → 30 分钟后连续 2 点湿 → starting（at = 首个湿点）', () {
      final r = run(build([
        (0.0, 0),
        (0.0, 10),
        (0.5, 80),
        (0.5, 80),
        (0.0, 20),
        (0.0, 10),
      ]));
      expect(r.state, PrecipState.starting);
      expect(r.at, kBase + 2 * kStep);
      expect(r.isRainImminent, isTrue);
    });

    test('单点毛刺（只有 1 个湿点）→ none（滞后要求连续 2 点）', () {
      final r = run(build([
        (0.0, 0),
        (0.0, 10),
        (0.3, 40),
        (0.0, 10),
        (0.0, 0),
        (0.0, 0),
      ]));
      expect(r.state, PrecipState.none);
    });

    test('当前雨 → 45 分钟后停 → ending（at = 首个干点）', () {
      final r = run(build([
        (0.5, 90),
        (0.4, 80),
        (0.3, 70),
        (0.0, 20),
        (0.0, 10),
        (0.0, 0),
      ]));
      expect(r.state, PrecipState.ending);
      expect(r.at, kBase + 3 * kStep);
      expect(r.at! - kBase, 45 * 60);
    });

    test('当前雨且未来全湿 → ongoing（at = null）', () {
      final r = run(build(List.filled(6, (0.4, 90))));
      expect(r.state, PrecipState.ongoing);
      expect(r.at, isNull);
    });

    test('概率 60% 但 p=0 → none（按降水量判，不报雨）', () {
      final r = run(build([
        (0.0, 60),
        (0.0, 60),
        (0.0, 60),
        (0.0, 60),
        (0.0, 60),
        (0.0, 60),
      ]));
      expect(r.state, PrecipState.none);
    });
  });

  group('W-14 概率兜底', () {
    test('2 个「可能湿点」（prob>=50 且 p>=0.05）→ starting', () {
      final r = run(build([
        (0.0, 0),
        (0.06, 60),
        (0.06, 55),
        (0.0, 10),
        (0.0, 0),
        (0.0, 0),
      ]));
      expect(r.state, PrecipState.starting);
      expect(r.at, kBase + 1 * kStep);
    });

    test('只有 1 个可能湿点 → none', () {
      final r = run(build([
        (0.0, 0),
        (0.06, 60),
        (0.0, 10),
        (0.0, 10),
        (0.0, 0),
        (0.0, 0),
      ]));
      expect(r.state, PrecipState.none);
    });

    test('p=0.05 且 prob=50 也算可能湿（右闭）', () {
      final r = run(build([
        (0.05, 50),
        (0.05, 50),
        (0.0, 0),
        (0.0, 0),
        (0.0, 0),
        (0.0, 0),
      ]));
      expect(r.state, PrecipState.starting);
    });
  });

  group('W-14 时间窗口边界', () {
    test('now 落在 15 分钟格中间 → 取包含 now 的格作为第 0 点', () {
      final points = build([
        (0.0, 0),
        (0.0, 0),
        (0.5, 80),
        (0.5, 80),
        (0.0, 0),
        (0.0, 0),
      ]);
      final r = run(points, now: kBase + 700);
      expect(r.state, PrecipState.starting);
      expect(r.at, kBase + 2 * kStep);
    });

    test('只取未来 6 点（90 分钟）：第 7 点的雨不算进度', () {
      final points = build([
        (0.0, 0),
        (0.0, 0),
        (0.0, 0),
        (0.0, 0),
        (0.0, 0),
        (0.0, 0),
        (0.5, 80), // 第 7 点
        (0.5, 80),
      ]);
      expect(run(points).state, PrecipState.none);
    });

    test('数组不足 2 点 → none（宁可不报）', () {
      expect(run([point(0, 0.5, 90)]).state, PrecipState.none);
      expect(run(const []).state, PrecipState.none);
    });

    test('当前点前还有历史点：从包含 now 的格开始', () {
      final points = build([
        (0.9, 99), // 历史（now 之前）
        (0.9, 99),
        (0.0, 0), // 当前
        (0.0, 0),
        (0.0, 0),
        (0.0, 0),
        (0.0, 0),
        (0.0, 0),
      ]);
      final r = run(points, now: kBase + 2 * kStep);
      expect(r.state, PrecipState.none);
    });
  });
}
