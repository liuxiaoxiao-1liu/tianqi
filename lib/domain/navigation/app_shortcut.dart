/// App 快捷方式（长按桌面图标）的**纯数据契约**：意图解析。
///
/// 为什么单独一个文件而不是塞进 `notification_tap.dart`：两者的**来源与
/// 生命周期完全不同**。通知 payload 是「跨重启可能残留的字符串」，必须
/// 版本化并对脏数据容错；快捷方式是「用户此刻主动点的」，一次有效、不落盘。
/// 混在一起会让「脏 payload 容错」那套防御污染一个本来不会脏的路径。
///
/// 分层：只依赖 domain 自身，不认识 Android `Intent`，也不碰 UI。
/// 平台侧（`MainActivity.kt` → MethodChannel）只负责把 `shortcutId` 字符串
/// 递进来，剩下的解释全在这里，因此可纯函数单测。
library;

/// 一个快捷方式意图。
enum AppShortcut {
  /// 「今日天气」：回主屏根路由。
  today,

  /// 「切换城市」：打开城市列表。
  cities;

  /// 从平台给的 id 解析。认不出返回 null（老版本留下的 id、或被第三方改过）。
  ///
  /// 不抛异常：快捷方式解析失败最坏是「点了只打开 App」，绝不能崩。
  static AppShortcut? fromId(String? id) {
    switch (id?.trim().toLowerCase()) {
      case 'today':
        return AppShortcut.today;
      case 'cities':
        return AppShortcut.cities;
      default:
        return null;
    }
  }

  /// 平台侧的稳定 id。与 `res/xml/shortcuts.xml` 的 `shortcutId` 逐字一致。
  String get id => switch (this) {
    AppShortcut.today => 'today',
    AppShortcut.cities => 'cities',
  };
}

/// 与 `res/xml/shortcuts.xml` 逐字一致的 id 列表。
///
/// 存在的意义是给测试一个可断言的常量：Kotlin 侧 XML 里改名而 Dart 侧
/// 没跟，会导致「长按图标点进去只打开了 App」这种没人会报的静默失效。
const List<String> kAppShortcutIds = <String>['today', 'cities'];

/// 平台通道名。`MainActivity.kt` 里读 intent 后用它把 id 递进来。
const String kAppShortcutChannel = 'com.qinglan.weather/app_shortcut';

/// 快捷方式意图的 MethodChannel 方法名（平台 → Dart 单向下发）。
const String kAppShortcutMethod = 'shortcutLaunched';
