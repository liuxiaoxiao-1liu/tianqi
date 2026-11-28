/// 诊断包（P2-9 的可本地落地部分）：把「出问题时要看的东西」拼成一段纯文本。
///
/// 隐私边界（必须守住）：
/// - 不写坐标、不写城市名（只写数量）；
/// - 不写 API Key、不写缓存内容；
/// - 由用户主动导出并自己选择发给谁，App 不上传。
String buildDiagnosticReport({
  required String appVersion,
  required String builtAt,
  required String platform,
  required String osVersion,
  required int now,
  required int cityCount,
  required int cacheEntryCount,
  required int cacheCapacity,
  required int budgetToday,
  required int budgetMaxPerDay,
  required int budgetMonth,
  required int refreshIntervalMinutes,
  required String consentStatus,
  required bool sceneBackground,
  required int forecastDays,
  required String? lastErrorKind,
  required String? lastErrorMessage,
  required List<String> degradedNotes,
  List<String> errorLogLines = const <String>[],
  bool? backgroundHealthy,
  String? backgroundManufacturer,
}) {
  final buffer = StringBuffer()
    ..writeln('晴岚天气 · 诊断包')
    ..writeln('生成时间：${_fmt(now)}')
    ..writeln()
    ..writeln('[应用]')
    ..writeln('版本：$appVersion（$builtAt）')
    ..writeln()
    ..writeln('[设备]')
    ..writeln('平台：$platform')
    ..writeln('系统：$osVersion')
    ..writeln()
    ..writeln('[使用状态]')
    ..writeln('城市数量：$cityCount')
    ..writeln('缓存条目：$cacheEntryCount / $cacheCapacity')
    ..writeln('隐私同意：$consentStatus')
    ..writeln('写实背景：${sceneBackground ? '开' : '关'}')
    ..writeln('未来天数：$forecastDays')
    ..writeln()
    ..writeln('[刷新与预算]')
    ..writeln('自动刷新间隔：${refreshIntervalMinutes}min')
    ..writeln('今日请求：$budgetToday / $budgetMaxPerDay')
    ..writeln('本月请求：$budgetMonth')
    ..writeln()
    ..writeln('[最近错误]')
    ..writeln(
      lastErrorKind == null
          ? '无'
          : '$lastErrorKind：${lastErrorMessage ?? ''}',
    )
    ..writeln()
    ..writeln('[降级标记]')
    ..writeln(degradedNotes.isEmpty ? '无' : degradedNotes.join('、'))
    ..writeln()
    ..writeln('[后台权限]')
    ..writeln(_backgroundLine(backgroundHealthy, backgroundManufacturer))
    ..writeln()
    ..writeln('[最近错误记录]')
    ..writeln(
      errorLogLines.isEmpty ? '无' : errorLogLines.map((l) => '- $l').join('\n'),
    )
    ..writeln()
    ..writeln('—— 本报告不含坐标、城市名、API Key 与缓存内容。');

  return buffer.toString();
}

/// 后台权限一行：`正常` / `被电池优化限制（Xiaomi）` / `未知`。
String _backgroundLine(bool? healthy, String? manufacturer) {
  if (healthy == null) return '未知（平台未提供）';
  if (healthy) return '正常（未被电池优化或后台限制）';
  final oem = (manufacturer == null || manufacturer.isEmpty)
      ? ''
      : '（$manufacturer）';
  return '受限$oem：可能压住定时提醒与后台轮询';
}

String _fmt(int epochSeconds) {
  final d = DateTime.fromMillisecondsSinceEpoch(epochSeconds * 1000);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} '
      '${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
}
