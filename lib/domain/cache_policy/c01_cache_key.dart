import '../../core/sha1.dart';

/// C-01 缓存键。
///
/// 唯一确定「一份数据属于哪个坐标、哪个时区、哪个结构版本」。
///
/// 设计理由：
/// - 坐标保留 3 位小数（≈110m）：用户走动几十米不该换缓存键；
/// - **单位不进键**：内部单位恒定，切 °C/°F 只影响显示，不应触发网络（T-05）；
/// - `schemaVersion` 进键：结构升级时旧数据自然失效，不用写迁移代码。
String cacheKeyOf({
  required double lat,
  required double lon,
  required String tz,
  required int schemaVersion,
}) {
  if (lat.abs() > 90 || lon.abs() > 180) {
    throw ArgumentError('坐标越界: lat=$lat, lon=$lon');
  }
  final tzName = tz.isEmpty ? 'UTC' : tz;
  final latKey = lat.toStringAsFixed(3);
  final lonKey = lon.toStringAsFixed(3);
  final payload = 'v$schemaVersion|lat=$latKey|lon=$lonKey|tz=$tzName';
  return 'sha1:${sha1Hex(payload)}';
}

/// 当前缓存 schema 版本（C-07 的 currentVersion，也是 C-01 键的一部分）。
const int kCacheSchemaVersion = 4;
