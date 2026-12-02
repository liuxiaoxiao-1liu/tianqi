import '../../core/clock.dart';
import '../../domain/models/forecast_data.dart';
import '../../domain/models/location.dart';
import '../../domain/models/settings.dart';
import '../../domain/models/snapshot.dart';
import '../../domain/models/weather_alert.dart';
import '../../domain/time/t01_time_base.dart';
import '../../domain/view/build_view_data.dart';
import '../../domain/view/view_data.dart';
import '../../domain/widgets/home_widget_data.dart';
import '../health/request_budget.dart';

/// 一次小组件后台刷新的结局（枚举而不是 bool：真机排查「为什么没更新」要看这个）。
enum WidgetRefreshKind {
  /// 总开关关着（用户不要后台行为）：不联网、不写。
  skippedDisabled,

  /// 没有任何可用城市（城市列表为空且没有默认城市）。
  skippedNoCity,

  /// 数据源未配置（没注入 HOST/KEY）：静默跳过。
  skippedUnconfigured,

  /// 本地预算不够（日上限/每分钟上限）：跳过，等下一轮。
  skippedBudget,

  /// 拉取失败（离线/超时/401/T-03 校验不过）：**不写**，保留上一次的内容。
  fetchFailed,

  /// 成功写入。
  updated,
}

/// 一次小组件刷新的结果（只给日志与诊断看，不落盘）。
class WidgetRefreshResult {
  const WidgetRefreshResult({
    required this.kind,
    this.cityId,
    this.data,
    this.fetchedAt,
    this.budgetExhausted = false,
  });

  final WidgetRefreshKind kind;
  final String? cityId;

  /// 真正写进小组件 prefs 的那份数据（失败时为 null）。
  final HomeWidgetData? data;

  /// 写入时刻（epoch 秒），失败时为 null。
  final int? fetchedAt;

  /// 是否因为本地预算不足被跳过（与 [WidgetRefreshKind.skippedBudget] 同源，
  /// 单列一个字段是为了让调用方能区分「没数据可刷」与「刷了但被预算挡住」）。
  final bool budgetExhausted;

  bool get didUpdate => kind == WidgetRefreshKind.updated;

  @override
  String toString() =>
      'WidgetRefreshResult(${kind.name}, city=$cityId, '
      'budgetExhausted=$budgetExhausted)';
}

/// 小组件后台刷新（P2-3 的后台半边）。
///
/// ## 为什么需要它
///
/// 1.7.0 之前，小组件的数据只有一个来源：App 在前台刷新成功后，经
/// MethodChannel 交给原生 `WeatherWidgetStore`。App 一旦被划掉，这条路径
/// 就完全停了——桌面上的小组件会一直停在最后一次前台的天气，直到用户再次
/// 打开 App。`appwidget-provider` 里的 `updatePeriodMillis` 只会让系统
/// **重画**（读同一份旧 prefs），不会去联网。
///
/// 这个类的职责就是把那条链路在后台补上：读设置与城市 → 用同一套 domain
/// 纯函数生成展示文案 → 写进同一个 `weather_widget` prefs 文件。
///
/// ## 与前台的关系
///
/// - **同源**：走的是 [buildViewData]，和主屏一模一样，不会出现「小组件与
///   主屏文案不一致」的两套格式化；
/// - **不重复**：前台仍然走 MethodChannel（含立刻重画）。后台只在 App 不在
///   前台时才产出数据，两条路径写的是同一个文件的同一批键，谁后写谁生效。
///
/// ## 硬约束
///
/// - **任何异常都不外冒**：[run] 只返回 [WidgetRefreshResult]（后台 isolate
///   里未捕获异常 = 任务失败 = WorkManager 降频）；
/// - **不写脏数据**：取数失败/校验不过时直接返回，绝不把空卡片写出去；
/// - **隐私面最小**：写进 prefs 的只有展示文案（城市名、温度、天气、图标键、
///   是否白天、高低、更新时间），不含坐标与 API Key。
class WidgetRefreshRunner {
  WidgetRefreshRunner({
    required this.clock,
    required this.readSettings,
    required this.readCities,
    required this.readCurrentCityId,
    required this.fetchForecast,
    required this.write,
    required this.budget,
    this.configured = true,
    this.alerts = const <WeatherAlert>[],
    TimeBase? timeBase,
  }) : _timeBase = timeBase ?? TimeBase();

  final Clock clock;

  /// 读设置（`settings` 键，损坏时返回默认值）。
  final Future<AppSettings> Function() readSettings;

  /// 读城市列表。
  final Future<List<Location>> Function() readCities;

  /// 读「当前城市 id」。
  final Future<String?> Function() readCurrentCityId;

  /// 拉某个城市的前报；失败返回 null（**不要抛**）。
  final Future<ForecastSnapshot?> Function(Location city) fetchForecast;

  /// 把生成好的展示数据写进小组件 prefs。
  ///
  /// 返回 false 表示写入失败（此时调用方应保留旧数据、下轮重试）。
  final Future<bool> Function(HomeWidgetData data, int fetchedAt) write;

  /// 本地请求预算。后台与前台共用同一个计数器，避免后台把配额吃光
  /// 而让用户手动刷新被本地节流。
  final RequestBudget budget;

  /// 数据源是否已配置。未配置时直接跳过，不白跑请求。
  final bool configured;

  /// 当前城市的官方预警（只用于让小组件与主屏的「预警」展示一致；
  /// 为空时小组件的图标仍是纯天气图标）。
  final List<WeatherAlert> alerts;

  final TimeBase _timeBase;

  Future<WidgetRefreshResult> run() async {
    final int now = clock.now();

    final AppSettings settings = await _guard(
      readSettings,
      const AppSettings(),
    );
    // 后台刷新 = 后台联网。用户关掉「天气提醒」总开关时，
    // 1.5.0 的约定是「不要有后台行为」，这里必须一起尊重。
    if (!settings.changeAlertsEnabled) {
      return const WidgetRefreshResult(kind: WidgetRefreshKind.skippedDisabled);
    }
    if (!configured) {
      return const WidgetRefreshResult(
        kind: WidgetRefreshKind.skippedUnconfigured,
      );
    }

    final List<Location> cities = await _guard(
      readCities,
      const <Location>[],
    );
    final String? currentId = await _guard(readCurrentCityId, null);
    final Location? city = pickRefreshLocation(
      cities: cities,
      currentId: currentId,
      home: settings.home,
    );
    if (city == null) {
      return const WidgetRefreshResult(kind: WidgetRefreshKind.skippedNoCity);
    }

    // 预算：与前台同一套（日上限 + 每分钟 + 同 key 5 分钟）。
    // 三处 check 各自记一次 key，这样「小组件独占的那两个请求」
    // 不会把主屏的 forecast key 撞到节流线上。
    for (final String key in kWidgetRefreshKeys) {
      if (budget.shouldThrottle(key)) {
        return WidgetRefreshResult(
          kind: WidgetRefreshKind.skippedBudget,
          cityId: city.id,
          budgetExhausted: true,
        );
      }
    }

    final ForecastSnapshot? snapshot = await _guard(
      () => fetchForecast(city),
      null,
    );
    if (snapshot == null) {
      // 失败不写：保留上一次的内容比写一张空卡片好得多。
      return WidgetRefreshResult(
        kind: WidgetRefreshKind.fetchFailed,
        cityId: city.id,
      );
    }

    for (final String key in kWidgetRefreshKeys) {
      budget.record(key);
    }

    final ViewData view;
    try {
      view = buildViewData(
        forecast: snapshot.forecast,
        location: city,
        settings: settings,
        now: now,
        timeBase: _timeBase,
        alerts: alerts,
      );
    } catch (_) {
      // domain 层理论上不抛，但这里必须兜住：算不出来就不写。
      return WidgetRefreshResult(
        kind: WidgetRefreshKind.fetchFailed,
        cityId: city.id,
      );
    }

    final HomeWidgetData data = HomeWidgetData.fromView(view);
    // 不完整时不写：原生侧会保留上一次内容，写出去反而会显示「—」。
    if (!data.isComplete) {
      return WidgetRefreshResult(
        kind: WidgetRefreshKind.fetchFailed,
        cityId: city.id,
      );
    }

    final bool ok = await _guard(() => write(data, now), false);
    return WidgetRefreshResult(
      kind: ok ? WidgetRefreshKind.updated : WidgetRefreshKind.fetchFailed,
      cityId: city.id,
      data: ok ? data : null,
      fetchedAt: ok ? now : null,
    );
  }

  Future<T> _guard<T>(Future<T> Function() body, T fallback) async {
    try {
      return await body();
    } catch (_) {
      return fallback;
    }
  }
}

/// 后台刷新用的预算键。
///
/// 与前台 `forecast:<cacheKey>` 不同：后台只拉一次「实况+逐小时+逐日」，
/// 但主屏可能在用户打开 App 时正好也在拉。用独立的键意味着后台不会把
/// 主屏那次的 5 分钟配额吃掉，反过来也一样。
const List<String> kWidgetRefreshKeys = <String>['widget:forecast'];

/// 选城市：当前城市 → 列表第一个 → 设置里的默认城市。
///
/// 与 `alert_poll.dart` 的 `pickAlertPollLocation` 同一套优先级，但**不共用**
/// 那个函数：那边是通知的语义（关掉提醒就不选城市），这里是小组件的语义
/// （桌面上的卡片总要显示点什么）。
Location? pickRefreshLocation({
  required List<Location> cities,
  String? currentId,
  Location? home,
}) {
  if (currentId != null && currentId.isNotEmpty) {
    for (final Location city in cities) {
      if (city.id == currentId) return city;
    }
  }
  if (cities.isNotEmpty) return cities.first;
  return home;
}

/// 后台取到的一份预报 + 空气质量无关的最小快照。
///
/// 只包一层而不是直接传 `Section<ForecastData>`：外层需要 `fetchedAt`，
/// 而小组件只关心「这轮数据是什么时候拿到的」（写进 `updatedAtMillis`）。
class ForecastSnapshot {
  const ForecastSnapshot({required this.forecast, required this.fetchedAt});

  final Section<ForecastData> forecast;

  /// 抓取时刻，epoch 秒。
  final int fetchedAt;
}
