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
  ///
  /// **发布包不应带这个值**：它会被编译进 `libapp.so`，`strings` 即可提取。
  /// 正式发布请改用 [proxyBase]（P0-7 转发层），由服务端持有 Key。
  static const String apiKey = String.fromEnvironment('QWEATHER_KEY');

  /// 转发层基地址（P0-7），形如 `https://qinglan-weather.workers.dev`。
  ///
  /// 非空时 App 不再携带 API KEY，改为请求这个地址，由转发层注入凭据并按设备限频。
  /// 空串 = 直连和风（仅限本地开发/自用）。
  static const String proxyBase = String.fromEnvironment('QWEATHER_PROXY');

  static bool get usesProxy => proxyBase.isNotEmpty;

  static bool get isConfigured =>
      host.isNotEmpty && (apiKey.isNotEmpty || usesProxy);

  /// 用于设置页/关于页的署名（和风要求注明来源）。
  static const String attribution =
      '数据来源：和风天气 QWeather（QWeather Developers License）';

  static const String homepage = 'https://www.qweather.com/';
}
