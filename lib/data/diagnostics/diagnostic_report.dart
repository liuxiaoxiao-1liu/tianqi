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
  NotificationDiagnostics? notification,
  WidgetDiagnostics? widget,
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
    ..writeln();
  // 1.8.0：通知与小组件这两块「应用外面」的东西，出问题时完全看不见——
  // 用户只会说「没弹」/「不更新」。把系统侧的真实状态写进诊断包，
  // 才可能在不远程连他手机的前提下判断是权限、渠道还是任务没跑。
  if (notification != null) {
    buffer
      ..writeln('[通知]')
      ..writeln(_notificationLine(notification))
      ..writeln();
  }
  if (widget != null) {
    buffer
      ..writeln('[桌面小组件]')
      ..writeln(_widgetLine(widget, now))
      ..writeln();
  }
  buffer
    ..writeln('[最近错误记录]')
    ..writeln(
      errorLogLines.isEmpty ? '无' : errorLogLines.map((l) => '- $l').join('\n'),
    )
    ..writeln()
    ..writeln('—— 本报告不含坐标、城市名、API Key 与缓存内容。');

  return buffer.toString();
}

/// 通知相关的诊断输入（1.8.0）。
///
/// 全是布尔与枚举名：不含任何用户内容，也不含渠道之外的系统信息。
class NotificationDiagnostics {
  const NotificationDiagnostics({
    required this.systemEnabled,
    this.mutedChannelIds = const <String>[],
    required this.dailyEnabled,
    required this.changeAlertsEnabled,
    required this.workerRegistered,
  });

  /// 系统层面通知是否开着。
  final bool systemEnabled;

  /// 被用户关掉/降级的渠道 id。
  final List<String> mutedChannelIds;

  final bool dailyEnabled;
  final bool changeAlertsEnabled;

  /// 后台周期任务当前是否注册着（决定「关掉 App 后还收不收得到」）。
  final bool workerRegistered;
}

/// 小组件相关的诊断输入（1.8.0）。
class WidgetDiagnostics {
  const WidgetDiagnostics({this.lastWriteAtMillis, this.hasWidgets = false});

  /// 后台最后一次成功写入 prefs 的时刻（epoch 毫秒）；null = 从未写入。
  final int? lastWriteAtMillis;

  /// 桌面上是否有实例。
  final bool hasWidgets;
}

String _notificationLine(NotificationDiagnostics d) {
  final parts = <String>[
    '系统通知：${d.systemEnabled ? '开' : '关（收不到任何提醒）'}',
    if (d.mutedChannelIds.isNotEmpty)
      '被关的渠道：${d.mutedChannelIds.join('、')}',
    '每日通知：${d.dailyEnabled ? '开' : '关'}',
    '天气提醒：${d.changeAlertsEnabled ? '开' : '关'}',
    '后台任务：${d.workerRegistered ? '已注册' : '未注册（关掉 App 后不刷新）'}',
  ];
  return parts.join('；');
}

String _widgetLine(WidgetDiagnostics d, int now) {
  final int? at = d.lastWriteAtMillis;
  final String freshness;
  if (at == null || at <= 0) {
    freshness = '从未写入（桌面上会显示默认文案）';
  } else {
    final int ageMinutes = ((now * 1000 - at) ~/ 60000).clamp(0, 1 << 20);
    freshness = '上次写入 ${_fmt(at ~/ 1000)}，距今 $ageMinutes 分钟';
  }
  return '实例：${d.hasWidgets ? '有' : '无'}；$freshness';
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
