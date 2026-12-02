// UI 文案集中处（D5）：页面里不要散落魔法字符串。
// W-03 已提供天气 labelKey，但 ViewData 直接给中文，这里只收「界面自己的文案」。
import '../domain/models/legal_consent.dart';

abstract final class UiStrings {
  // 通用
  static const String appTitle = '晴岚天气';
  static const String retry = '重试';
  static const String close = '关闭';
  static const String cancel = '取消';
  static const String confirm = '确认';
  static const String delete = '删除';
  static const String dash = '—';

  // 主屏
  static const String addYourCityHint = '添加你所在的城市';
  static const String goSearch = '去搜索';
  static const String relocate = '重新定位';
  static const String relocated = '已定位到当前位置';
  static const String fetchingWeather = '正在获取天气…';
  static const String staleData = '上次数据';
  static const String forecastMissing = '预报缺段';
  static const String hourlyTitle = '逐小时';

  /// 天数由数据决定（套餐上限 7 天，文案不能写死）。
  static String dailyTitle(int days) => '未来 $days 天';
  static const String dailyProbability = '降水概率';
  static const String dailyUv = '紫外线';
  static const String dailyWind = '最大风速';
  static const String dailyExpandHint = '展开详情';
  static const String dailyCollapseHint = '收起详情';
  static const String airQualityTitle = '空气质量';
  static const String aqiWindow = '24 小时均值';
  static const String aqiWindowShort = '24 小时窗口不足';
  static const String aqiOfficial = '官方国标口径';
  static const String aqiSelfComputed = '按 24 小时均值自算';
  static const String aqiTrendTitle = '未来 24 小时';
  static const String aqiTrendBest = '最好';
  static const String aqiTrendWorst = '最差';
  static const String primaryPollutant = '首要污染物';
  static const String aqiShowPollutants = '查看污染物';
  static const String aqiHidePollutants = '收起污染物';
  static const String adviceTitle = '今日建议';
  static const String stableWeather = '天气平稳，按日常安排即可';
  static const String minutelyTitle = '未来 1 小时降水';
  static const String metricsTitle = '指标';
  static const String moreMetrics = '更多指标';
  static const String fewerMetrics = '收起次要指标';
  static const String alertSourcePrefix = '发布';
  static const String alertDetailTitle = '预警详情';
  static const String alertIssuedAt = '发布时间';
  static const String alertEffectiveUntil = '有效期至';
  static const String alertEventCode = '预警类型';
  static const String alertContent = '预警内容';
  static const String alertNoContent = '数据源未提供预警正文，请以官方发布为准。';
  static const String alertForwardNote =
      '以上为气象部门官方发布内容的转发，仅作信息展示；请以当地气象台最新发布为准。';
  static const String retryBanner = '刷新失败，正在显示旧数据';
  static const String refreshing = '正在更新';
  static const String precipProbabilitySemantics = '降水概率';
  static const String temperatureSemantics = '温度';
  static const String citiesEntrySemantics = '城市列表';
  static const String copyLinkSuccess = '已复制链接';
  static const String viewingNow = '当前查看';
  static const String share = '分享';
  static const String sharePreviewTitle = '分享这张天气卡片';
  static const String shareFailed = '当前设备没有可用的分享面板';
  static const String sharePrivacyNote = '卡片只包含城市、温度与天气，不含任何定位坐标。';
  static const String shareCardFooter =
      '数据来源：和风天气 QWeather ｜ 晴岚天气 · 本地优先，无账号无广告';

  // 致命错误页
  static const String fatalTitle = '暂时拿不到天气';
  static const String fatalBody = '检查网络后重试；已有缓存的数据不会被清掉。';

  // 城市列表
  static const String citiesTitle = '城市';
  static const String currentLocationBadge = '定位';
  static const String pinnedHint = '固定置顶，不可删除';
  static const String addCity = '添加城市';
  static const String noOtherCities = '还没有添加其他城市';
  static const String cityTempNoCache = '—';
  static const String deleteCityTitle = '删除城市？';
  static const String deleteCityBody = '删除后该城市的缓存数据也会被移除，可以重新搜索添加。';
  static const String cannotDeleteCurrent = '当前位置不可删除';
  static const String reorderHint = '长按拖动排序';

  // 城市分组（P3-8）
  static const String groupAll = '全部';
  static const String groupUngrouped = '未分组';
  static const String moveToGroup = '移动到分组';
  static const String newGroup = '新建分组…';
  static const String newGroupTitle = '新建分组';
  static const String newGroupHint = '例如「家」「公司」「常出差」';
  static const String removeFromGroup = '移出分组';
  static const String groupEmpty = '这个分组还没有城市';
  static const String groupUngroupedEmpty = '所有城市都已经分组';
  static const String groupSave = '保存';
  static const String groupManage = '管理分组';
  static const String groupRename = '重命名';
  static const String groupDissolve = '解散分组';
  static const String groupDissolveTitle = '解散分组？';
  static const String groupDissolveBody = '组内城市会回到「未分组」，城市本身不会被删除，缓存也保留。';
  static const String groupRenameTitle = '重命名分组';

  // 搜索
  static const String searchTitle = '搜索城市';
  static const String searchEmptyHint = '没有找到，试试其他写法';
  static const String searchPullRetry = '下拉可重试';
  static const String searchPlaceholder = '输入城市名或拼音全拼';
  static const String searchPopulationPrefix = '常住人口约';
  static const String searchAlreadyAdded = '已在列表中';
  static const String nearbyTitle = '附近城市';
  static const String nearbyAlreadyAdded = '已在列表中';
  static const String recentSearches = '最近搜索';
  static const String clearHistory = '清空';
  static const String historyToday = '今天';
  static const String historyYesterday = '昨天';
  static const String historyEarlier = '更早';
  static const String historyCleared = '已清空搜索历史';

  // 设置
  static const String settingsTitle = '设置';
  static const String aboutTitle = '关于';
  static const String unitsSection = '单位';
  static const String temperatureUnit = '温度';
  static const String windUnit = '风速';
  static const String refreshSection = '自动刷新';
  static const String refreshInterval = '刷新间隔';
  static const String notificationSection = '通知';
  static const String dailyNotification = '每日天气通知';
  static const String dailyNotificationHint = '每天 07:30 提醒一次。';

  // ---- S-2/S-4 天气突变提醒（P5 计划第 15 号文档）----
  static const String changeSection = '天气提醒';
  static const String changeMaster = '天气突变提醒';
  static const String changeMasterHint = '下雨、骤降温、大风、起雾时主动通知你；数据来自本机已缓存的预报。';
  static const String changeSensitivity = '提醒敏感度';
  static const String changeSensitivityConservative = '保守';
  static const String changeSensitivityStandard = '标准';
  static const String changeSensitivitySensitive = '灵敏';
  static const String changeSensitivityHint = '保守只报高概率事件，灵敏会多一些提示。';
  static const String changeKindsTitle = '提醒哪些变化';
  static const String changePermissionDenied = '未授予通知权限，天气提醒不会弹出。请在系统设置中允许通知。';
  static const String changePermissionHint = '系统通知权限未开启，提醒不会显示。';

  // 1.8.0：权限在 ≠ 能弹出来。用户可以在系统设置里单独关掉某个渠道，
  // 那时开关还亮着、本次也不报错，只有这句提示能解释「为什么没收到」。
  static const String notificationChannelOff = '系统里「晴岚天气」的通知被关闭了，提醒不会弹出。';
  static const String notificationChannelMuted = '系统把「天气提醒」通知渠道关掉或调成静音了，提醒不会弹出。';
  static const String notificationOpenSettings = '去系统设置';
  static const String notificationOpenFailed = '没能打开系统设置，请手动进入「设置 → 应用 → 晴岚天气 → 通知」。';

  // 1.5.0 后台可靠性：国产 ROM 会压住后台任务，用户看到的是「开关亮着却收不到」。
  static const String backgroundLimitTitle = '让提醒更可靠';
  static const String backgroundLimitBody =
      '清理后台后，已排的提醒仍会响；但新的天气变化需要 App 至少偶尔打开一次。'
      '部分系统会限制后台运行，请允许晴岚天气在后台运行。';
  static const String backgroundLimitBattery = '关闭电池优化';
  static const String backgroundLimitAutoStart = '允许自启动';
  static const String backgroundLimitAppDetails = '应用设置';
  static const String backgroundLimitBatteryList =
      '这个系统没有提供一键授权框，已打开电池优化列表——请在列表里找到「晴岚天气」并选择「不限制」。';
  static const String backgroundLimitFallback =
      '这个系统的自启动页不对外开放，已打开应用信息页——请在其中的「电池」或「后台管理」里允许。';
  static const String backgroundLimitOpenFailed = '没能打开系统设置，请手动到「设置 → 应用 → 晴岚天气」里允许后台运行。';
  static const String backgroundLimitOemNote =
      '检测到常见国产系统，建议同时在系统设置里允许「自启动」并设为「无限制」。';
  static String changeScheduledCount(int n) => '已安排 $n 条提醒';
  static const String changeNoScheduled = '当前没有需要提醒的变化';
  static String changeNextUp(String title) => '最近一条：$title';

  static const String changeRainStartingTitle = '要下雨了';
  static const String changeRainStartingBody = '预计很快开始下雨，记得带伞。';
  static const String changeRainEndingTitle = '雨快停了';
  static const String changeRainEndingBody = '降水即将结束。';
  static const String changeTempDropTitle = '要降温了';
  static const String changeTempDropBody = '未来几小时明显降温，注意添衣。';
  static const String changeTempRiseTitle = '要升温了';
  static const String changeTempRiseBody = '未来几小时明显升温。';
  static const String changeStrongWindTitle = '大风要来了';
  static const String changeStrongWindBody = '阵风较强，注意高空坠物与户外安全。';
  static const String changeLowVisibilityTitle = '能见度将骤降';
  static const String changeLowVisibilityBody = '可能有雾，出行注意安全。';
  static const String changeAqiWorseTitle = '空气要变差了';
  static const String changeAqiWorseBody = '空气质量将明显下降，敏感人群注意防护。';
  static const String changeAlertTitle = '灾害预警';
  static const String changeAlertBody = '气象部门发布了新的预警信号，点击查看详情。';

  static const String changeKindRain = '降雨';
  static const String changeKindTemperature = '温度变化';
  static const String changeKindWind = '大风';
  static const String changeKindVisibility = '能见度';
  static const String changeKindAqi = '空气质量';
  static const String changeKindAlert = '灾害预警';
  static const String notificationPermissionDenied = '系统未允许通知，可到系统设置里为晴岚天气开启。';

  // 桌面小组件（P2-3）
  static const String widgetSection = '桌面小组件';
  static const String widgetHint = '小组件只显示城市、温度与天气，不含坐标。';
  // 1.8.0：后台会更新数据，但桌面重画由系统按 30 分钟广播——不写清楚，
  // 用户会以为「改了但没生效」是 bug。
  static const String widgetRefreshHint = '关闭 App 后仍会自动更新，桌面上最多延迟约 30 分钟生效。';
  static const String widgetLastWrite = '上次更新：';
  static const String widgetNeverWritten = '尚未写入（打开应用后即会更新）';
  static const String widgetAddWide = '添加 4×2';
  static const String widgetAddSmall = '添加 2×2';
  static const String widgetPinRequested = '已请求添加，请在桌面确认';
  static const String widgetPinUnsupported = '当前桌面不支持一键添加，请在桌面长按空白处选择「小组件」添加。';

  static const String motionSection = '显示与动效';
  static const String reduceMotion = '减少动效';
  static const String sceneBackground = '写实场景背景';
  static const String sceneBackgroundHint = '关闭后使用渐变背景，更省电。';
  static const String aboutEntry = '关于天气与数据来源';
  static const String version = '版本';
  static const String appVersion = '1.8.0';
  static const String changelogTitle = '更新日志';
  static const String licensesTitle = '开源许可';

  static const String diagnosticsExport = '导出诊断包';
  static const String diagnosticsExportSubtitle = '版本、缓存、后台权限与最近错误（不含坐标与城市名）';
  static const String diagnosticsCopied = '诊断包已复制到剪贴板';
  static const String diagnosticsFailed = '诊断包导出失败';

  // 数据来源 / 合规
  static const String dataSourceSection = '数据来源';
  /// 紧随署名的覆盖面说明：署名行已经点过数据源名字，这里不再重复一遍。
  /// 手动分成两行：中文单行折行时会把「城市搜索」拆成「城市搜/索」，留一个孤字。
  static const String sourceCoverage =
      '覆盖：天气 · 空气质量 · 预警\n分钟级降水 · 城市搜索';
  static const String sourceQWeather = '和风天气 QWeather';
  static const String sourceNote =
      '天气数据与城市搜索均来自和风天气，按《注明来源》条款署名；预警信息为官方发布内容的转发。';
  static const String sourceMissingConfig =
      '未配置 QWEATHER_HOST / QWEATHER_KEY，当前构建无法获取数据。';
  static const String privacySection = '隐私说明';

  /// 设置页/关于页的隐私摘要。正文在 privacy_policy.dart（独立隐私政策页复用同一份内容）。
  static const String privacySummary =
      '不收集账号、设备标识、位置历史与使用行为，也不做任何统计上报。\n'
      '坐标随天气缓存保存在本机（缓存键与离线展示需要），并另存「上次位置」最长 48 小时；'
      '两者都不上传、也不参与系统云备份。';
  static const String privacyMore = '查看完整隐私政策';

  /// 隐私文案必须与实现逐条对应（2026-11-20 校正，见 docs/07-发布与合规.md 的隐私十节）：
  /// 坐标确实落盘——`Snapshot.toCacheJson()` 写入 `location.toJson()`（缓存键与离线展示需要），
  /// `LocationService` 另存 `location:lastKnown` 48h；两者都只在本机应用目录、不上报。
  /// 改动实现（例如缓存去掉 lat/lon）必须同步改这段文案，`test/ui/legal_sections_test.dart` 会拦住回退。
  static const String privacyBody = privacySummary;
  static const String permissionNote =
      '仅申请网络与可选的位置权限（系统弹窗里可只给「大致位置」）；不给定位权限也能手动添加城市。';

  // 首启隐私同意（P0-4）
  static const String consentTitle = '欢迎使用晴岚天气';
  static const String consentIntro =
      '这是一款本地优先的天气 App：没有账号、没有广告、没有统计 SDK，天气数据来自和风天气。';
  static const String consentPointsTitle = '在你继续之前，请了解：';
  static const String consentPointLocation =
      '定位是可选的，只用于取当前城市的天气；系统弹窗里可以只给「大致位置」，也可给「精确位置」'
      '把城市精确到区县。坐标只会随天气缓存存在本机，'
      '并另存「上次位置」最长 48 小时；不上传、不参与系统云备份。';
  static const String consentPointData = '不收集账号、设备标识、位置历史与使用行为，不做任何统计上报。';
  static const String consentPointCamera =
      '加速度计只用于「写实背景」的视差，读数不落盘、不出设备；关闭写实背景后即停止读取。';
  // 1.6.0 首启权限引导
  static const String permissionIntroTitle = '还需要几项权限';
  static const String permissionIntroSubtitle =
      '下面 3 项会弹出系统授权框，逐一点「允许」即可。'
      '都可以跳过，之后在设置里随时能开。';
  static const String permissionIntroNotificationTitle = '通知';
  static const String permissionIntroNotificationReason =
      '天气突变提醒（下雨、骤降温、大风、预警）需要用通知告诉你。';
  static const String permissionIntroNotificationNote = '拒绝后不会收到任何提醒。';
  static const String permissionIntroLocationTitle = '定位';
  static const String permissionIntroLocationReason =
      '用当前位置取天气。没有定位也能手动添加城市。';
  static const String permissionIntroLocationNote = '坐标只存在本机，不上传。';
  static const String permissionIntroBatteryTitle = '电池优化';
  static const String permissionIntroBatteryReason =
      '允许后台运行，清理后台后提醒仍然能送达。';
  static const String permissionIntroBatteryNote = '不来自 Android 的普通权限，是省电策略。';
  static const String permissionIntroNormalNote =
      '其余权限（联网、震动、开机自启、前台服务等）属于安装时自动授予的普通权限，'
      '系统不会弹框，也无法由 App 触发申请。';
  static const String permissionIntroRunning = '正在申请…';
  static const String permissionIntroEnter = '进入应用';
  static const String permissionIntroSkip = '稍后再说';
  static const String permissionIntroGranted = '已允许';
  static const String permissionIntroDenied = '已跳过';
  static const String permissionIntroLaterNote = '随时可在设置里修改。';

  static const String consentMore = '阅读完整隐私政策';
  static const String consentAgree = '同意并继续';
  static const String consentBrowseOnly = '仅浏览，不使用定位';
  static const String consentDecline = '不同意，退出';
  static const String consentLegalNote =
      '点击「同意并继续」表示你已阅读并同意隐私政策。选择「仅浏览」不会申请任何定位权限。';

  // 隐私政策页（P0-3）
  static const String privacyPolicyTitle = '隐私政策';
  static const String privacyPolicyUpdated = '更新日期：$kPrivacyPolicyUpdatedAt';
  static const String privacyPolicyEffective = '生效日期：$kPrivacyPolicyEffectiveAt';
  static const String privacyPolicyVersion = '政策版本：$kPrivacyPolicyVersion';

  static const String consentRevoke = '撤回隐私同意';
  static const String consentRevokeHint = '撤回后下次启动会重新征求同意；不会删除已有的本地缓存。';
  static const String consentRevokeTitle = '撤回隐私同意？';
  static const String consentRevokeBody = '撤回后本应用会在下次启动时重新征求同意。本地缓存不会被删除。';

  // 无障碍
  static const String semanticsAqi = '空气质量';
  static const String semanticsAdvice = '天气建议';

  // 权限引导（P2-7）
  static const String locationDeniedBody = '可以手动搜索添加城市；也可以去系统设置里开启定位。';
  static const String openSettings = '去设置';
}
