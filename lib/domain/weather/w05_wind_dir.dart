import '../data/t02_missing.dart';

/// W-05 风向 → 方位名与箭头旋转。
///
/// `dirDeg` 是气象定义（风的**来向**，0 = 北）。
class WindDirection {
  const WindDirection({required this.label, this.arrowRotationDeg});

  /// 「东北」。null 输入时为「—」。
  final String label;

  /// 箭头旋转角度（指向风**去处**）；null 表示不绘制箭头。
  final double? arrowRotationDeg;
}

const List<String> kAzimuth16Zh = [
  '北',
  '北东北',
  '东北',
  '东东北',
  '东',
  '东东南',
  '东南',
  '南东南',
  '南',
  '南西南',
  '西南',
  '西西南',
  '西',
  '西西北',
  '西北',
  '北西北',
];

/// 16 方位，22.5° 一档；负角度与跨零都先归一。
WindDirection windDirectionOf(double? dirDeg) {
  if (dirDeg == null || dirDeg.isNaN || dirDeg.isInfinite) {
    return const WindDirection(label: kAbsentDash);
  }
  final normalized = ((dirDeg % 360) + 360) % 360;
  final idx = (((normalized / 22.5).round()) % 16 + 16) % 16;
  return WindDirection(
    label: kAzimuth16Zh[idx],
    // 来向 → 去向
    arrowRotationDeg: (normalized + 180) % 360,
  );
}

/// 「东北风」文案。
String windLabel(double? dirDeg) => '${windDirectionOf(dirDeg).label}风';
