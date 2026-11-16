import '../models/weather_alert.dart';
import '../models/weather_kind.dart';
import '../weather/w14_precip_nowcast.dart';

/// 建议种类（W-16）。key 稳定，文案在 UI 层取（D5：文案 key 抽离）。
enum AdviceKey {
  umbrella(0, '建议带伞'),
  rainLikely(0, '今天大概率有雨'),
  thunder(0, '有雷电，避免户外'),
  cold(1, '加厚衣物'),
  heat(1, '注意防暑补水'),
  heatAndUv(1, '注意防暑防晒'),
  wind(1, '大风注意'),
  uv(2, '注意防晒'),
  fog(2, '能见度低'),
  steady(3, '天气平稳'),
  neutral(3, '暂未获取到预警信息'),
  alert(0, '');

  const AdviceKey(this.priority, this.defaultText);

  final int priority;
  final String defaultText;
}

class Advice {
  const Advice(this.key, this.text, {this.priority = 3});

  final AdviceKey key;
  final String text;
  final int priority;

  @override
  bool operator ==(Object other) =>
      other is Advice && other.key == key && other.text == text;

  @override
  int get hashCode => Object.hash(key, text);

  @override
  String toString() => '$key:$text';
}

/// W-16 的输入。全部可为 null（全部缺失时只可能出默认）。
class AdviceInput {
  const AdviceInput({
    this.apparentC,
    this.precipProbMax,
    this.windKmh,
    this.gustKmh,
    this.uvMax,
    this.kind,
    this.precipState,
    this.alerts,
    this.alertsUnavailable = false,
  });

  /// 体感温度（W-10 已兜底）。
  final double? apparentC;
  final int? precipProbMax;
  final double? windKmh;
  final double? gustKmh;
  final double? uvMax;
  final WeatherKind? kind;
  final PrecipState? precipState;

  /// 生效中的预警（S-07 排序后）。
  final List<WeatherAlert>? alerts;

  /// 预警源不可用（接口失败或源无预警能力）。
  final bool alertsUnavailable;
}

/// W-16 建议规则引擎。
///
/// 目标：把一堆指标收敛成不超过 3 条可执行建议，且不能自相矛盾。
List<Advice> buildAdvice(AdviceInput input) {
  final alerts = input.alerts ?? const <WeatherAlert>[];
  final severe = alerts.where((a) => a.severity.displacesAdvice).toList();

  // P-1：存在橙色/红色预警 → 让位，只显示预警（安全信息不能与「晴天适合户外」并列）。
  if (severe.isNotEmpty) {
    final top = severe.first;
    return [Advice(AdviceKey.alert, top.title, priority: 0)];
  }

  final hits = <Advice>[];

  // ---- P0 ----
  if (input.precipState == PrecipState.starting ||
      input.precipState == PrecipState.ongoing) {
    hits.add(
      Advice(AdviceKey.umbrella, AdviceKey.umbrella.defaultText, priority: 0),
    );
  }
  if ((input.precipProbMax ?? -1) >= 60) {
    hits.add(
      Advice(
        AdviceKey.rainLikely,
        AdviceKey.rainLikely.defaultText,
        priority: 0,
      ),
    );
  }
  final isThunder = input.kind == WeatherKind.thunder;
  if (isThunder) {
    hits.add(
      Advice(AdviceKey.thunder, AdviceKey.thunder.defaultText, priority: 0),
    );
  }

  // ---- P1 ----
  if ((input.apparentC ?? double.infinity) <= 5) {
    hits.add(Advice(AdviceKey.cold, AdviceKey.cold.defaultText, priority: 1));
  }
  final isHeat = (input.apparentC ?? double.negativeInfinity) >= 32;
  if (isHeat) {
    hits.add(Advice(AdviceKey.heat, AdviceKey.heat.defaultText, priority: 1));
  }
  if ((input.windKmh ?? -1) >= 39 || (input.gustKmh ?? -1) >= 50) {
    hits.add(Advice(AdviceKey.wind, AdviceKey.wind.defaultText, priority: 1));
  }

  // ---- P2 ----
  final isUv = (input.uvMax ?? -1) >= 6;
  if (isUv) {
    hits.add(Advice(AdviceKey.uv, AdviceKey.uv.defaultText, priority: 2));
  }
  if (input.kind == WeatherKind.fog) {
    hits.add(Advice(AdviceKey.fog, AdviceKey.fog.defaultText, priority: 2));
  }

  var resolved = _resolveConflicts(hits);

  if (resolved.isEmpty) {
    // ---- P3 默认 ----
    // 预警不可用时强正面文案降级为中性（R-S8）：避免在可能有灾害预警时给出错误安心感。
    if (input.alertsUnavailable) {
      return const [Advice(AdviceKey.neutral, '暂未获取到预警信息', priority: 3)];
    }
    return const [Advice(AdviceKey.steady, '天气平稳', priority: 3)];
  }

  // 去重（同 key 只留一次）→ 按优先级升序、同级保持规则表顺序 → take(3)
  final seen = <AdviceKey>{};
  final unique = <Advice>[];
  for (final a in resolved) {
    if (seen.add(a.key)) unique.add(a);
  }
  final sorted = [...unique]..sort((a, b) => a.priority.compareTo(b.priority));
  resolved = sorted.take(3).toList();
  return resolved;
}

/// 冲突消解矩阵（W-16）。
List<Advice> _resolveConflicts(List<Advice> hits) {
  final keys = hits.map((a) => a.key).toSet();
  final out = <Advice>[];

  for (final a in hits) {
    switch (a.key) {
      case AdviceKey.heat:
        // 防暑 + 防晒 → 合并为「注意防暑防晒」
        if (keys.contains(AdviceKey.uv)) {
          if (!out.any((e) => e.key == AdviceKey.heatAndUv)) {
            out.add(const Advice(AdviceKey.heatAndUv, '注意防暑防晒', priority: 1));
          }
        } else {
          out.add(a);
        }
      case AdviceKey.uv:
        // 已合并进 heatAndUv 的场合不再单列
        if (keys.contains(AdviceKey.heat)) continue;
        out.add(a);
      case AdviceKey.umbrella:
        // 雷 + 带伞 → 只留雷（雷天不需要提醒带伞，语义已覆盖）
        if (keys.contains(AdviceKey.thunder)) continue;
        out.add(a);
      case AdviceKey.rainLikely:
        // 「大概率有雨」与「带伞」语义重复时只留带伞（更可执行）
        if (keys.contains(AdviceKey.umbrella)) continue;
        out.add(a);
      default:
        out.add(a);
    }
  }

  // 天气平稳 + 任意其他 → 丢弃「平稳」
  if (out.any((a) => a.key != AdviceKey.steady) &&
      out.any((a) => a.key == AdviceKey.steady)) {
    out.removeWhere((a) => a.key == AdviceKey.steady);
  }
  return out;
}
