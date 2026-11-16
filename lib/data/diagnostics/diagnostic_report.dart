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
  required double monthlyBudgetYuan,
  required double costFactor,
  required String consentStatus,
  required String aqiMode,
  required bool sceneBackground,
  required int forecastDays,
  required String? lastErrorKind,
  required String? lastErrorMessage,
  required List<String> degradedNotes,
}) {
  final buffer = StringBuffer()
    ..writeln('晴岚天气 · 诊断包')
    ..writeln('生成时间：${_fmt(now)}')
    ..writeln()
    ..writeln('[应用]')
    ..writeln('版本：$appVersion（$builtAt）')
    ..writeln('算法索引：v1.0')
    ..writeln()
    ..writeln('[设备]')
    ..writeln('平台：$platform')
    ..writeln('系统：$osVersion')
    ..writeln()
    ..writeln('[使用状态]')
    ..writeln('城市数量：$cityCount')
    ..writeln('缓存条目：$cacheEntryCount / $cacheCapacity')
    ..writeln('隐私同意：$consentStatus')
    ..writeln('AQI 口径：$aqiMode')
    ..writeln('写实背景：${sceneBackground ? '开' : '关'}')
    ..writeln('未来天数：$forecastDays')
    ..writeln()
    ..writeln('[刷新与预算]')
    ..writeln('自动刷新间隔：${refreshIntervalMinutes}min')
    ..writeln('月度预算：¥${monthlyBudgetYuan.toStringAsFixed(0)}')
    ..writeln('成本降频倍数：×${costFactor.toStringAsFixed(1)}')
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
    ..writeln('—— 本报告不含坐标、城市名、API Key 与缓存内容。');

  return buffer.toString();
}

String _fmt(int epochSeconds) {
  final d = DateTime.fromMillisecondsSinceEpoch(epochSeconds * 1000);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} '
      '${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
}
