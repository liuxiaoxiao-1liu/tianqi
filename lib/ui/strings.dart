// UI 文案集中处（D5）：页面里不要散落魔法字符串。
// W-03 已提供天气 labelKey，但 ViewData 直接给中文，这里只收「界面自己的文案」。
abstract final class UiStrings {
  // 通用
  static const String appTitle = '天气';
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
  static const String fetchingWeather = '正在获取天气…';
  static const String updatedPrefix = '更新';
  static const String staleData = '上次数据';
  static const String forecastMissing = '预报缺段';
  static const String hourlyTitle = '逐小时';
  static const String dailyTitle = '未来 7 天';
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
  static const String primaryPollutant = '首要污染物';
  static const String aqiShowPollutants = '查看污染物';
  static const String aqiHidePollutants = '收起污染物';
  static const String adviceTitle = '今日建议';
  static const String stableWeather = '天气平稳，按日常安排即可';
  static const String minutelyTitle = '未来 1 小时降水';
  static const String metricsTitle = '指标';
  static const String moreMetrics = '更多指标';
  static const String fewerMetrics = '收起次要指标';
  static const String alertOverflowSuffix = '条更多预警';
  static const String alertSourcePrefix = '发布';
  static const String retryBanner = '刷新失败，正在显示旧数据';
  static const String skeletonHint = '先看骨架，数据马上到';
  static const String refreshing = '正在更新';
  static const String precipProbabilitySemantics = '降水概率';
  static const String temperatureSemantics = '温度';
  static const String citiesEntrySemantics = '城市列表';
  static const String copyLinkSuccess = '已复制链接';
  static const String viewingNow = '当前查看';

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

  // 搜索
  static const String searchTitle = '搜索城市';
  static const String searchHint = '输入城市名';
  static const String searchEmptyHint = '没有找到，试试其他写法';
  static const String searchPullRetry = '下拉可重试';
  static const String searchPlaceholder = '输入中文或拼音，例如「杭州」';
  static const String searchPopulationPrefix = '常住人口约';
  static const String searchAlreadyAdded = '已在列表中';
  static const String searchAdded = '已添加';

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
  static const String monthlyBudgetHint = '0 元表示只使用免费额度。';
  static const String motionSection = '显示与动效';
  static const String reduceMotion = '减少动效';
  static const String reduceMotionHint = '关闭列表错峰动画与数值过渡。';
  static const String sceneBackground = '写实场景背景';
  static const String sceneBackgroundHint =
      '关闭后使用天气渐变背景，更省电（雨/雪/雾/雷场景会逐帧动画）。';
  static const String realtimeAqi = '并排显示实时 AQI 口径';
  static const String realtimeAqiHint = '默认使用 24 小时均值（国标口径）。';
  static const String aboutSection = '关于';
  static const String aboutEntry = '关于天气与数据来源';
  static const String version = '版本';
  static const String appVersion = '1.1.0';
  static const String algorithmVersion = '算法索引 v1.0（71 条）';

  // 数据来源 / 合规（§5.3）
  static const String dataSourceSection = '数据来源';
  static const String sourceCurrentPrefix = '当前数据源';
  static const String sourceQWeather = '和风天气 QWeather';
  static const String sourceNote =
      '天气数据与城市搜索均来自和风天气，按《注明来源》条款署名；预警信息为官方发布内容的转发。';
  static const String sourceMissingConfig =
      '未配置 QWEATHER_HOST / QWEATHER_KEY，当前构建无法获取数据。';
  static const String privacySection = '隐私说明';

  /// 隐私文案必须与实现逐条对应（2026-11-16 校正，见 设计文档 §5.3 / 06 D-16）：
  /// 坐标确实落盘——`Snapshot.toCacheJson()` 写入 `location.toJson()`（缓存键与离线展示需要），
  /// `LocationService` 另存 `location:lastKnown` 48h；两者都只在本机应用目录、不上报。
  /// 改动实现（例如缓存去掉 lat/lon）必须同步改这段文案，`test/ui/privacy_copy_test.dart` 会拦住回退。
  static const String privacyBody =
      '不收集账号、设备标识、位置历史与使用行为，也不做任何统计上报。\n'
      '定位只用于请求天气：坐标随天气缓存保存在本机（缓存键与离线展示需要），'
      '并另存「上次位置」最长 48 小时，便于下次快速恢复。\n'
      '加速度计只用于背景视差，读数不落盘、不出设备；关闭写实背景后即停止读取。\n'
      '所有缓存与设置都只在本机，App 不向自己的服务器上传任何内容。';
  static const String permissionNote = '仅申请网络与可选的位置权限；不给定位权限也能手动添加城市。';

  // 无障碍
  static const String semanticsCurrentWeather = '当前天气';
  static const String semanticsHourly = '逐小时预报';
  static const String semanticsDaily = '未来七天预报';
  static const String semanticsAqi = '空气质量';
  static const String semanticsAdvice = '天气建议';
  static const String swipeDeleteHint = '左滑删除城市';
  static const String pullRefreshHint = '下拉刷新';
}
