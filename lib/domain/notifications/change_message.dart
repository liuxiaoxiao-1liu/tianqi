/// S-3 突变通知的**文案组装**（纯函数）。
///
/// 为什么文案表在 domain 而不是直接用 `ui/strings.dart`：
/// E-08 分层只允许向下依赖（core(0) → domain(1) → data(2) → state(3) → ui(4)），
/// data 层要发通知、state 层要组装，都不能 import ui。因此
/// 「文案键 → 中文」这张表落在 domain/notifications 下，作为纯函数使用。
///
/// 与 `ui/strings.dart` 的 `change*Title` / `change*Body` 常量**必须逐字一致**：
/// `test/data/change_message_test.dart` 里有一条对拍测试锁死两边，
/// 改文案时两边一起改，否则测试红。
///
/// 这里不发通知、不读时钟、不碰平台，因此可以直接单测。
library;

import '../policy/s02_weather_change.dart';

/// 一条通知的标题与正文。
class ChangeMessage {
  const ChangeMessage({required this.title, required this.body});

  final String title;
  final String body;

  @override
  bool operator ==(Object other) =>
      other is ChangeMessage && other.title == title && other.body == body;

  @override
  int get hashCode => Object.hash(title, body);

  @override
  String toString() => 'ChangeMessage($title / $body)';
}

/// 未知文案键时的兜底标题（新增突变类型但忘记加文案时不至于发空通知）。
const String kChangeFallbackTitle = '天气有变化';

/// 未知文案键时的兜底正文。
const String kChangeFallbackBody = '天气有变化，打开应用查看详情。';

/// 标题键 → 中文标题（键名与 `UiStrings` 常量名一致）。
const Map<String, String> kChangeTitleTexts = <String, String>{
  'changeRainStartingTitle': '要下雨了',
  'changeRainEndingTitle': '雨快停了',
  'changeTempDropTitle': '要降温了',
  'changeTempRiseTitle': '要升温了',
  'changeStrongWindTitle': '大风要来了',
  'changeLowVisibilityTitle': '能见度将骤降',
  'changeAqiWorseTitle': '空气要变差了',
  'changeAlertTitle': '灾害预警',
};

/// 正文键 → 中文正文（键名与 `UiStrings` 常量名一致）。
const Map<String, String> kChangeBodyTexts = <String, String>{
  'changeRainStartingBody': '预计很快开始下雨，记得带伞。',
  'changeRainEndingBody': '降水即将结束。',
  'changeTempDropBody': '未来几小时明显降温，注意添衣。',
  'changeTempRiseBody': '未来几小时明显升温。',
  'changeStrongWindBody': '阵风较强，注意高空坠物与户外安全。',
  'changeLowVisibilityBody': '可能有雾，出行注意安全。',
  'changeAqiWorseBody': '空气质量将明显下降，敏感人群注意防护。',
  'changeAlertBody': '气象部门发布了新的预警信号，点击查看详情。',
};

/// 把文案键翻成中文。
///
/// [valueText] 是判定层给的展示数值（如「约 30 分钟后」「6℃」「暴雨橙色预警」），
/// 非空时以括号补在正文末尾，便于用户一眼看到「差多少」而不必点进来。
ChangeMessage buildChangeMessage({
  required String titleKey,
  required String bodyKey,
  String? valueText,
}) {
  final String title = kChangeTitleTexts[titleKey] ?? kChangeFallbackTitle;
  final String baseBody = kChangeBodyTexts[bodyKey] ?? kChangeFallbackBody;
  final String detail = (valueText ?? '').trim();
  return ChangeMessage(
    title: title,
    body: detail.isEmpty ? baseBody : '$baseBody（$detail）',
  );
}

/// [WeatherChange] → 可直接展示的标题/正文。
ChangeMessage changeMessageOf(WeatherChange change) => buildChangeMessage(
  titleKey: change.titleKey,
  bodyKey: change.bodyKey,
  valueText: change.valueText,
);
