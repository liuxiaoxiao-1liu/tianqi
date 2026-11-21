import '../../core/units.dart';
import 'location.dart';

/// 设置项（设计文档 §4.4）。
class AppSettings {
  const AppSettings({
    this.units = UnitSet.metric,
    this.refreshIntervalMinutes = 15,
    this.home,
    this.reduceMotion = false,
    this.sceneBackground = true,
  });

  final UnitSet units;

  /// 自动刷新间隔（C-11：15/30/60，不在代码里写死）。
  final int refreshIntervalMinutes;

  /// 默认城市（L-01 第 4 层：默认上海）。
  final Location? home;

  /// 无障碍：系统 reduceMotion 时同时置位（U-08）。
  final bool reduceMotion;

  /// 是否使用写实天气场景作为背景；关闭后退回渐变。
  final bool sceneBackground;

  AppSettings copyWith({
    UnitSet? units,
    int? refreshIntervalMinutes,
    Location? home,
    bool? reduceMotion,
    bool? sceneBackground,
  }) => AppSettings(
    units: units ?? this.units,
    refreshIntervalMinutes:
        refreshIntervalMinutes ?? this.refreshIntervalMinutes,
    home: home ?? this.home,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    sceneBackground: sceneBackground ?? this.sceneBackground,
  );

  Map<String, dynamic> toJson() => {
    'tempUnit': units.temp.name,
    'windUnit': units.wind.name,
    'pressureUnit': units.pressure.name,
    'precipUnit': units.precip.name,
    'refreshIntervalMinutes': refreshIntervalMinutes,
    'home': home?.toJson(),
    'reduceMotion': reduceMotion,
    'sceneBackground': sceneBackground,
  };

  /// 值相等：设置项没变时 provider 不重建整棵树（copyWith 会造新实例）。
  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.units == units &&
      other.refreshIntervalMinutes == refreshIntervalMinutes &&
      other.home == home &&
      other.reduceMotion == reduceMotion &&
      other.sceneBackground == sceneBackground;

  @override
  int get hashCode => Object.hash(
    units,
    refreshIntervalMinutes,
    home,
    reduceMotion,
    sceneBackground,
  );

  static AppSettings fromJson(Map<String, dynamic> j) {
    T pick<T extends Enum>(List<T> values, String? name, T fallback) =>
        values.firstWhere((v) => v.name == name, orElse: () => fallback);
    final homeJson = j['home'] as Map<String, dynamic>?;
    return AppSettings(
      units: UnitSet(
        temp: pick(TempUnit.values, j['tempUnit'] as String?, TempUnit.celsius),
        wind: pick(WindUnit.values, j['windUnit'] as String?, WindUnit.kmh),
        pressure: pick(
          PressureUnit.values,
          j['pressureUnit'] as String?,
          PressureUnit.hpa,
        ),
        precip: pick(
          PrecipUnit.values,
          j['precipUnit'] as String?,
          PrecipUnit.mm,
        ),
      ),
      refreshIntervalMinutes:
          (j['refreshIntervalMinutes'] as num?)?.toInt() ?? 15,
      home: homeJson == null ? null : Location.fromJson(homeJson),
      reduceMotion: j['reduceMotion'] as bool? ?? false,
      sceneBackground: j['sceneBackground'] as bool? ?? true,
    );
  }
}
