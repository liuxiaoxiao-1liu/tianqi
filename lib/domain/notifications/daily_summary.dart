/// 每日天气通知的纯内容生成（P2-2）。
///
/// 这里只做「文案拼装」：不发通知、不读平台、不读时钟，因此可以直接单测。
/// 隐私边界与分享卡片一致：正文只包含城市名与天气文案，**绝不包含坐标**
/// （通知会出现在锁屏与通知中心，坐标一旦写进去就等于公开）。
library;

/// 标题固定：品牌 + 「今日」。正文示例：「杭州 16°C 阴，20°C / 10°C」。
const String kDailySummaryTitle = '晴岚天气 · 今日';

/// 数据缺失时的中性兜底正文（不猜天气，也不显示坐标）。
const String kDailySummaryFallbackBody = '打开应用查看今日天气';

/// 一条通知的标题与正文。
class DailySummary {
  const DailySummary({required this.title, required this.body});

  final String title;
  final String body;

  @override
  bool operator ==(Object other) =>
      other is DailySummary && other.title == title && other.body == body;

  @override
  int get hashCode => Object.hash(title, body);

  @override
  String toString() => 'DailySummary($title / $body)';
}

/// 用主屏已算好的展示文案拼一条通知内容。
///
/// - 城市名 / 温度 / 天气任一缺失 → 中性兜底 [kDailySummaryFallbackBody]；
/// - 高低温缺失只是少一段信息，仍展示「城市 温度 天气」；
/// - 入参都是 UI 已格式化的字符串（例如「16°C」「阴」「20°C / 10°C」），
///   不在这里做单位换算，避免与主屏显示不一致。
DailySummary buildDailySummary({
  required String cityName,
  required String tempLabel,
  required String conditionLabel,
  required String highLowLabel,
}) {
  final String city = cityName.trim();
  final String temp = tempLabel.trim();
  final String condition = conditionLabel.trim();
  final String highLow = highLowLabel.trim();

  if (city.isEmpty || temp.isEmpty || condition.isEmpty) {
    return const DailySummary(
      title: kDailySummaryTitle,
      body: kDailySummaryFallbackBody,
    );
  }

  final String body = highLow.isEmpty
      ? '$city $temp $condition'
      : '$city $temp $condition，$highLow';
  return DailySummary(title: kDailySummaryTitle, body: body);
}
