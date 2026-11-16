/// W-15 降水概率平滑。
///
/// 权重 1-2-1；边界用可用邻居的实际权重和做分母；n < 3 原样返回（不制造假数据）。
/// 中间存在 null → 跳过该点（保持 null），不参与平均。
List<double?> smoothPrecipProbability(List<double?> p) {
  final n = p.length;
  if (n < 3) return List<double?>.from(p);

  final out = List<double?>.from(p);
  for (var i = 0; i < n; i++) {
    final center = p[i];
    if (center == null) continue; // 缺失点保持缺失

    final prev = i > 0 ? p[i - 1] : null;
    final next = i < n - 1 ? p[i + 1] : null;
    var sum = 2 * center;
    var weight = 2.0;
    if (prev != null) {
      sum += prev;
      weight += 1;
    }
    if (next != null) {
      sum += next;
      weight += 1;
    }
    // 边界点（i=0 或 i=n-1）用可用邻居加权，分母按实际权重和。
    out[i] = sum / weight;
  }
  return out;
}
