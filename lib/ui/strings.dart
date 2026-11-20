// UI 文案集中处（D5）：页面里不要散落魔法字符串。
// W-03 已提供天气 labelKey，但 ViewData 直接给中文，这里只收「界面自己的文案」。
abstract final class UiStrings {
  // 通用
  static const String appTitle = '晴岚天气';
  static const String retry = '重试';
  static const String refresh = '刷新';
  static const String close = '关闭';
  static const String cancel = '取消';
  static const String confirm = '确认';
  static const String delete = '删除';
  static const String more = '更多';
  static const String dash = '—';

  // 主屏
  static const String addYourCityHint = '添加你所在的城市';
  static const String goSearch = '去搜索';
  static const String relocate = '重新定位';
  static const String relocated = '已定位到当前位置';
  static const String fetchingWeather = '正在获取天气…';
  static const String updatedPrefix = '更新';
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
  static const String aqiRealtimeLabel = '实时 1 小时';
  static const String aqiRealtimeHint = '当小时国标口径，仅作参考';
  static const String aqiTrendTitle = '未来 24 小时';
  static const String aqiTrendBest = '最好';
  static const String aqiTrendWorst = '最差';
  static const String primaryPollutant = '首要污染物';
  static const String aqiShowPollutants = '查看污染物';
  static const String aqiHidePollutants = '收起污染物';
  static const String adviceTitle = '今日建议';
  static const String lifeIndexTitle = '生活指数';
  static const String stableWeather = '天气平稳，按日常安排即可';
  static const String minutelyTitle = '未来 1 小时降水';
  static const String metricsTitle = '指标';
  static const String moreMetrics = '更多指标';
  static const String fewerMetrics = '收起次要指标';
  static const String alertOverflowSuffix = '条更多预警';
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
  static const String skeletonHint = '先看骨架，数据马上到';
  static const String refreshing = '正在更新';
  static const String precipProbabilitySemantics = '降水概率';
  static const String temperatureSemantics = '温度';
  static const String citiesEntrySemantics = '城市列表';
  static const String copyLinkSuccess = '已复制链接';
  static const String viewingNow = '当前查看';
  static const String costNoticePrefix = '数据预算提示';
  static const String share = '分享';
  static const String sharePreviewTitle = '分享这张天气卡片';
  static const String shareFailed = '当前设备没有可用的分享面板';
  static const String sharePrivacyNote = '卡片只包含城市、温度与天气，不含任何定位坐标。';
  static const String shareCardFooter =
      '数据来源：和风天气 QWeather ｜ 晴岚天气 · 本地优先，无账号无广告';

  // 致命错误页
  static const String fatalTitle = '暂时拿不到天气';
  static const String fatalBody = '检查网络后重试；已有缓存的数据不会被清掉。';
  static const String fatalNoCache = '当前城市还没有缓存数据。';

  // 城市列表
  static const String citiesTitle = '城市';
  static const String currentLocation = '当前位置';
  static const String currentLocationBadge = '定位';
  static const String pinnedHint = '固定置顶，不可删除';
  static const String addCity = '添加城市';
  static const String otherCities = '我的城市';
  static const String noOtherCities = '还没有添加其他城市';
  static const String cityTempNoCache = '—';
  static const String deleteCityTitle = '删除城市？';
  static const String deleteCityBody = '删除后该城市的缓存数据也会被移除，可以重新搜索添加。';
  static const String cannotDeleteCurrent = '当前位置不可删除';
  static const String reorderHint = '长按拖动排序';
  static const String cityLimitReached = '最多添加 20 个城市，先删掉一个再添加。';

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
  static const String groupNameEmpty = '分组名不能为空';
  static const String groupManage = '管理分组';
  static const String groupRename = '重命名';
  static const String groupDissolve = '解散分组';
  static const String groupDissolveTitle = '解散分组？';
  static const String groupDissolveBody =
      '组内城市会回到「未分组」，城市本身不会被删除，缓存也保留。';
  static const String groupRenameTitle = '重命名分组';
  static const String groupManageHint = '长按分组或点右侧「管理分组」可重命名、解散';

  // 搜索
  static const String searchTitle = '搜索城市';
  static const String searchHint = '输入城市名';
  static const String searchEmptyHint = '没有找到，试试其他写法';
  static const String searchPullRetry = '下拉可重试';
  static const String searchPlaceholder = '输入中文或拼音，例如「杭州」';
  static const String searchPopulationPrefix = '常住人口约';
  static const String searchAlreadyAdded = '已在列表中';
  static const String searchAdded = '已添加';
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
  static const String refreshIntervalHint = '回到前台时，超过 10 分钟才会自动刷新。';
  static const String budgetSection = '数据预算';
  static const String monthlyBudget = '月度数据预算';
  static const String monthlyBudgetHint = '0 元表示只使用免费额度；预算越紧，自动刷新越省。';
  static const String budgetThrottled = '为控制成本，刷新频率已自动降低。';
  static const String budgetExhausted = '已达到本月预算，仅手动刷新会更新数据。';
  static const String notificationSection = '通知';
  static const String dailyNotification = '每日天气通知';
  static const String dailyNotificationHint =
      '每天 07:30 用当天天气提醒你一次；不常驻后台，重启后自动恢复。';
  static const String notificationPermissionDenied = '系统未允许通知，可到系统设置里为晴岚天气开启。';
  static const String notificationScheduled = '已开启每日天气通知';
  static const String notificationCancelled = '已关闭每日天气通知';

  // 桌面小组件（P2-3）
  static const String widgetSection = '桌面小组件';
  static const String widgetHint =
      '把当前城市的天气放在桌面，点击直接打开 App。小组件只显示城市、温度与天气，不含坐标。';
  static const String widgetAddWide = '添加 4×2';
  static const String widgetAddSmall = '添加 2×2';
  static const String widgetPinRequested = '已请求添加，请在桌面确认';
  static const String widgetPinUnsupported = '当前桌面不支持一键添加，请在桌面长按空白处选择「小组件」添加。';

  static const String motionSection = '显示与动效';
  static const String reduceMotion = '减少动效';
  static const String reduceMotionHint = '关闭列表错峰动画与数值过渡。';
  static const String sceneBackground = '写实场景背景';
  static const String sceneBackgroundHint = '关闭后使用天气渐变背景，更省电（雨/雪/雾/雷场景会逐帧动画）。';
  static const String realtimeAqi = '并排显示实时 AQI 口径';
  static const String realtimeAqiHint = '默认使用 24 小时均值（国标口径）；打开后多显示一行 1 小时值。';
  static const String aboutSection = '关于';
  static const String aboutEntry = '关于天气与数据来源';
  static const String version = '版本';
  static const String appVersion = '1.2.0';
  static const String algorithmVersion = '算法索引 v1.0（71 条）';
  static const String changelogTitle = '更新日志';
  static const String licensesTitle = '开源许可';
  static const String licensesSubtitle = '本应用使用的开源组件与许可证';
  static const String feedbackTitle = '反馈与建议';
  static const String feedbackSubtitle = '通过应用商店页留言，或发邮件给我们';
  static const String feedbackCopied = '反馈邮箱已复制';
  static const String feedbackNoEmail = '当前构建未内置反馈邮箱，请通过应用商店页的「联系开发者」留言。';

  /// 反馈邮箱。留空时「反馈与建议」会提示走商店留言（发布前建议填写）。
  static const String feedbackEmail = '';
  static const String diagnosticsExport = '导出诊断包';
  static const String diagnosticsExportSubtitle = '版本、缓存、预算与最近错误（不含坐标与城市名）';
  static const String diagnosticsCopied = '诊断包已复制到剪贴板';
  static const String diagnosticsFailed = '诊断包导出失败';

  // 数据来源 / 合规（§5.3）
  static const String dataSourceSection = '数据来源';
  static const String sourceCurrentPrefix = '当前数据源';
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

  /// 隐私文案必须与实现逐条对应（2026-11-20 校正，见 设计文档 §5.3 / 06 D-16）：
  /// 坐标确实落盘——`Snapshot.toCacheJson()` 写入 `location.toJson()`（缓存键与离线展示需要），
  /// `LocationService` 另存 `location:lastKnown` 48h；两者都只在本机应用目录、不上报。
  /// 改动实现（例如缓存去掉 lat/lon）必须同步改这段文案，`test/ui/legal_sections_test.dart` 会拦住回退。
  static const String privacyBody = privacySummary;
  static const String permissionNote = '仅申请网络与可选的位置权限；不给定位权限也能手动添加城市。';

  // 首启隐私同意（P0-4）
  static const String consentTitle = '欢迎使用晴岚天气';
  static const String consentIntro =
      '这是一款本地优先的天气 App：没有账号、没有广告、没有统计 SDK，天气数据来自和风天气。';
  static const String consentPointsTitle = '在你继续之前，请了解：';
  static const String consentPointLocation =
      '定位是可选的，只用于取当前城市的天气。坐标只会随天气缓存存在本机，'
      '并另存「上次位置」最长 48 小时；不上传、不参与系统云备份。';
  static const String consentPointData = '不收集账号、设备标识、位置历史与使用行为，不做任何统计上报。';
  static const String consentPointCamera =
      '加速度计只用于「写实背景」的视差，读数不落盘、不出设备；关闭写实背景后即停止读取。';
  static const String consentMore = '阅读完整隐私政策';
  static const String consentAgree = '同意并继续';
  static const String consentBrowseOnly = '仅浏览，不使用定位';
  static const String consentDecline = '不同意，退出';
  static const String consentLegalNote =
      '点击「同意并继续」表示你已阅读并同意隐私政策。选择「仅浏览」不会申请任何定位权限。';

  // 隐私政策页（P0-3）
  static const String privacyPolicyTitle = '隐私政策';
  static const String privacyPolicyUpdated = '更新日期：2026-11-20';
  static const String privacyPolicyEffective = '生效日期：2026-11-20';
  static const String privacyPolicyVersion = '政策版本：1.0';

  /// 隐私问题联系方式。留空时页面显示「以应用商店页公示的联系方式为准」——
  /// 正式发布前请在商店后台公示一个可达的邮箱，或在这里填写。
  static const String privacyContactEmail = '';
  static const String consentRevoke = '撤回隐私同意';
  static const String consentRevokeHint = '撤回后下次启动会重新征求同意；不会删除已有的本地缓存。';
  static const String consentRevokeTitle = '撤回隐私同意？';
  static const String consentRevokeBody = '撤回后本应用会在下次启动时重新征求同意。本地缓存不会被删除。';

  // 无障碍
  static const String semanticsCurrentWeather = '当前天气';

  /// 天数由数据决定（P1-9）。
  static String semanticsDaily(int days) => '未来 $days 天预报';
  static const String semanticsHourly = '逐小时预报';
  static const String semanticsAqi = '空气质量';
  static const String semanticsAdvice = '天气建议';
  static const String swipeDeleteHint = '左滑删除城市';
  static const String pullRefreshHint = '下拉刷新';

  // 权限引导（P2-7）
  static const String locationDeniedTitle = '没有定位权限';
  static const String locationDeniedBody = '可以手动搜索添加城市；也可以去系统设置里开启定位。';
  static const String openSettings = '去设置';
  static const String notNow = '暂不';
}
