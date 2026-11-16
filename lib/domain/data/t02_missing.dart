/// T-02 缺失值语义。
///
/// 用途：区分「值为 0」与「没有值」——无风 vs 风未知在语义上完全相反。
/// 禁止 `x ?? 0` / `x ?? -1`：把缺失当默认值会污染曲线纵轴与体感计算。
library;

/// 可选字段缺失时的 UI 占位（T-06 同款）。
const String kAbsentDash = '—';

/// 有效值个数（分母是有效值个数，不是数组长度）。
int validCount(Iterable<num?> xs) => xs.where(_isValid).length;

bool _isValid(num? x) => x != null && !x.isNaN && x.isFinite;

/// 均值：全缺失 → null；NaN/Infinity 视为缺失（T-03 已拦截，此处二次防御）。
double? meanOf(Iterable<double?> xs) {
  var sum = 0.0;
  var n = 0;
  for (final x in xs) {
    if (!_isValid(x)) continue;
    sum += x!;
    n++;
  }
  return n == 0 ? null : sum / n;
}

/// 最大值：跳过 null，全 null 返回 null。
T? maxByOrNull<T extends num>(Iterable<T?> xs) {
  T? best;
  for (final x in xs) {
    if (!_isValid(x)) continue;
    if (best == null || x! > best) best = x;
  }
  return best;
}

/// 最小值：跳过 null，全 null 返回 null。
T? minByOrNull<T extends num>(Iterable<T?> xs) {
  T? best;
  for (final x in xs) {
    if (!_isValid(x)) continue;
    if (best == null || x! < best) best = x;
  }
  return best;
}

/// 取第 i 个元素（越界返回 null，元素级缺失）。
T? atOrNull<T>(List<T> list, int index) =>
    index < 0 || index >= list.length ? null : list[index];

/// 缺失则显示「—」。
String orDash(String? s) => (s == null || s.isEmpty) ? kAbsentDash : s;
