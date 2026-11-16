/// 单步迁移函数：低版本 JSON → 高版本 JSON。
typedef JsonMigration = Map<String, dynamic> Function(
  Map<String, dynamic> json,
);

/// C-07 迁移结果。
sealed class CacheLoadResult {
  const CacheLoadResult();
}

class CacheLoadOk extends CacheLoadResult {
  const CacheLoadOk(this.json, {required this.migratedFrom});

  final Map<String, dynamic> json;

  /// 迁移起始版本（等于 currentVersion 表示无需迁移）。
  final int migratedFrom;
}

class CacheLoadDiscarded extends CacheLoadResult {
  const CacheLoadDiscarded(this.reason);

  final String reason;
}

/// C-07 缓存 schema 版本迁移。
///
/// - 同版本直读；
/// - 高版本（降级安装）→ 丢弃，宁可重取；
/// - 低版本 → 逐版本迁移，任何一步失败都丢弃（不做部分迁移）。
CacheLoadResult migrateCacheJson({
  required Map<String, dynamic> rawJson,
  required int currentVersion,
  Map<int, JsonMigration> migrations = const {},
}) {
  final rawVersion = rawJson['schemaVersion'];
  final v = rawVersion is num ? rawVersion.toInt() : 0;

  if (v == currentVersion) return CacheLoadOk(rawJson, migratedFrom: v);
  if (v > currentVersion) {
    return CacheLoadDiscarded('schema_future: v$v > v$currentVersion');
  }

  var json = Map<String, dynamic>.from(rawJson);
  for (var from = v; from < currentVersion; from++) {
    final step = migrations[from];
    if (step == null) {
      // 没有对应迁移函数：按「迁移前半段成功、后半段失败」处理 —— 整体丢弃。
      return CacheLoadDiscarded('schema_no_migration: v$from → v${from + 1}');
    }
    try {
      json = step(json);
      json['schemaVersion'] = from + 1;
    } catch (e) {
      return CacheLoadDiscarded('schema_migration_failed: v$from: $e');
    }
  }
  return CacheLoadOk(json, migratedFrom: v);
}

/// 内置迁移表（新增版本时追加）。
///
/// | from → to | 迁移内容 |
/// |---|---|
/// | 1 → 2 | hourly 增加 `pressure_msl`；缺失则整条丢弃（W-11 依赖它） |
/// | 2 → 3 | `weather_code` 从 int 改枚举字符串；按 W-01 表反向映射 |
final Map<int, JsonMigration> defaultMigrations = {
  1: (json) {
    final forecast = json['forecast'] as Map<String, dynamic>?;
    final hourly = forecast?['data']?['hourly'] as Map<String, dynamic>?;
    if (hourly != null && !hourly.containsKey('pressure_msl')) {
      throw const FormatException('v1→v2: hourly.pressure_msl missing');
    }
    return json;
  },
  2: (json) {
    // 2→3：把 hourly.weather_code 的 int 规范化成 int（历史上曾在 v3 草案用枚举串，
    // 最终定案仍为 int，此步是幂等的清洗：字符串码按 W-01 表无法反查 → 丢弃）。
    final forecast = json['forecast'] as Map<String, dynamic>?;
    final data = forecast?['data'] as Map<String, dynamic>?;
    final hourly = data?['hourly'] as Map<String, dynamic>?;
    final codes = hourly?['weather_code'] as List<dynamic>?;
    if (codes != null) {
      for (final c in codes) {
        if (c != null && c is! num) {
          throw const FormatException('v2→v3: weather_code is not int');
        }
      }
    }
    return json;
  },
};
