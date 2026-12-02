import '../../core/units.dart';
import '../policy/s02_weather_change.dart';
import 'location.dart';

/// 设置项（docs/02-前端.md）。
class AppSettings {
  const AppSettings({
    this.units = UnitSet.metric,
    this.refreshIntervalMinutes = 15,
    this.home,
    this.reduceMotion = false,
    this.sceneBackground = true,
    this.changeAlertsEnabled = true,
    this.alertSensitivity = AlertSensitivity.standard,
    this.disabledChangeKinds = const <WeatherChangeKind>{},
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

  /// 天气突变提醒总开关（S-3）。关闭后不排任何突变闹钟。
  final bool changeAlertsEnabled;

  /// 突变判定敏感度（S-4）。
  final AlertSensitivity alertSensitivity;

  /// 被用户单独关闭的突变类型（总开关之外的分类型开关）。
  final Set<WeatherChangeKind> disabledChangeKinds;

  AppSettings copyWith({
    UnitSet? units,
    int? refreshIntervalMinutes,
    Location? home,
    bool? reduceMotion,
    bool? sceneBackground,
    bool? changeAlertsEnabled,
    AlertSensitivity? alertSensitivity,
    Set<WeatherChangeKind>? disabledChangeKinds,
  }) => AppSettings(
    units: units ?? this.units,
    refreshIntervalMinutes:
        refreshIntervalMinutes ?? this.refreshIntervalMinutes,
    home: home ?? this.home,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    sceneBackground: sceneBackground ?? this.sceneBackground,
    changeAlertsEnabled: changeAlertsEnabled ?? this.changeAlertsEnabled,
    alertSensitivity: alertSensitivity ?? this.alertSensitivity,
    disabledChangeKinds: disabledChangeKinds ?? this.disabledChangeKinds,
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
    'changeAlertsEnabled': changeAlertsEnabled,
    'alertSensitivity': alertSensitivity.name,
    'disabledChangeKinds':
        disabledChangeKinds.map((k) => k.name).toList(),
  };

  /// 值相等：设置项没变时 provider 不重建整棵树（copyWith 会造新实例）。
  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.units == units &&
      other.refreshIntervalMinutes == refreshIntervalMinutes &&
      other.home == home &&
      other.reduceMotion == reduceMotion &&
      other.sceneBackground == sceneBackground &&
      other.changeAlertsEnabled == changeAlertsEnabled &&
      other.alertSensitivity == alertSensitivity &&
      _sameSet(other.disabledChangeKinds, disabledChangeKinds);

  @override
  int get hashCode => Object.hash(
    units,
    refreshIntervalMinutes,
    home,
    reduceMotion,
    sceneBackground,
    changeAlertsEnabled,
    alertSensitivity,
    Object.hashAllUnordered(disabledChangeKinds),
  );

  static bool _sameSet(Set<WeatherChangeKind> a, Set<WeatherChangeKind> b) =>
      a.length == b.length && a.containsAll(b);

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
      changeAlertsEnabled: j['changeAlertsEnabled'] as bool? ?? true,
      alertSensitivity: pick(
        AlertSensitivity.values,
        j['alertSensitivity'] as String?,
        AlertSensitivity.standard,
      ),
      disabledChangeKinds: <WeatherChangeKind>{
        for (final name in (j['disabledChangeKinds'] as List<dynamic>? ?? []))
          if (WeatherChangeKind.values.any((k) => k.name == name))
            WeatherChangeKind.values.firstWhere((k) => k.name == name),
      },
    );
  }
}
