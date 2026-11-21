import '../models/weather_kind.dart';
import '../view/view_data.dart';
import '../weather/w03_theme_tokens.dart';

/// 桌面小组件的数据快照（P2-3）。
///
/// 只包含主屏**已经格式化好的展示文案**，由原生侧写入本机
/// `SharedPreferences("weather_widget")`。这里刻意不放坐标、城市 id、
/// 原始温度数值或接口字段：小组件在锁屏/桌面上可见，数据面越小越好。
class HomeWidgetData {
  const HomeWidgetData({
    required this.cityName,
    required this.tempLabel,
    required this.conditionLabel,
    required this.highLowLabel,
    required this.updatedLabel,
    required this.iconKey,
    required this.isDay,
  });

  /// 从主屏一次性渲染数据派生（纯函数，不读平台/时钟）。
  factory HomeWidgetData.fromView(ViewData view) {
    final WeatherKind kind = view.kind;
    final String iconKey = kThemeTokens[kind]?.iconKey ?? 'unknown';
    return HomeWidgetData(
      cityName: view.cityName.trim(),
      tempLabel: view.tempLabel.trim(),
      conditionLabel: view.conditionLabel.trim(),
      highLowLabel: view.highLowLabel.trim(),
      updatedLabel: view.updatedLabel.trim(),
      iconKey: iconKey,
      isDay: view.isDay,
    );
  }

  final String cityName;
  final String tempLabel;
  final String conditionLabel;
  final String highLowLabel;
  final String updatedLabel;

  /// W-03 图标键（clear / partly / rain / snow / fog / thunder…）。
  final String iconKey;

  /// 实况是否白天：原生侧据此选择昼夜场景背景（不是位置信息）。
  final bool isDay;

  /// 原生侧 MethodChannel 的入参。键名与 `WeatherWidgetStore.kt` 一一对应。
  Map<String, String> toChannelMap() => <String, String>{
    'city': cityName,
    'temp': tempLabel,
    'condition': conditionLabel,
    'highLow': highLowLabel,
    'updated': updatedLabel,
    'icon': iconKey,
    'isDay': isDay ? '1' : '0',
  };

  /// 城市/温度/天气任一缺失时，原生侧保留上一次内容，不把空卡片写出去。
  bool get isComplete =>
      cityName.isNotEmpty && tempLabel.isNotEmpty && conditionLabel.isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is HomeWidgetData &&
      other.cityName == cityName &&
      other.tempLabel == tempLabel &&
      other.conditionLabel == conditionLabel &&
      other.highLowLabel == highLowLabel &&
      other.updatedLabel == updatedLabel &&
      other.iconKey == iconKey &&
      other.isDay == isDay;

  @override
  int get hashCode => Object.hash(
    cityName,
    tempLabel,
    conditionLabel,
    highLowLabel,
    updatedLabel,
    iconKey,
    isDay,
  );
}
