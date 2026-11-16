/// 和风天气的编译期配置（**唯一数据源**）。
///
/// 密钥不进代码：构建时用 `--dart-define` 注入（本地 `tool/qweather.env` 自己保管）。
///
/// ```bash
/// flutter build apk --release \
///   --dart-define=QWEATHER_HOST=m67p45m7xb.re.qweatherapi.com \
///   --dart-define=QWEATHER_KEY=<你的APIKEY>
/// ```
///
/// 未配置时 provider 报 `ErrorKind.configMissing`（角标「数据源未配置」），
/// 没有第二条兜底链路——发布包必须注入这两个值。
class QWeatherConfig {
  const QWeatherConfig._();

  /// 开发者专属 API Host（不含 `https://`）。公共域名已于 2026 年起停用。
  static const String host = String.fromEnvironment('QWEATHER_HOST');

  /// API KEY 凭据（和风控制台-项目管理创建）。
  static const String apiKey = String.fromEnvironment('QWEATHER_KEY');

  static bool get isConfigured => host.isNotEmpty && apiKey.isNotEmpty;

  /// 用于设置页/关于页的署名（和风要求注明来源）。
  static const String attribution =
      '数据来源：和风天气 QWeather（QWeather Developers License）';

  static const String homepage = 'https://www.qweather.com/';
}
