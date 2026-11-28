// 首启权限引导页（1.6.0）。
//
// 为什么要有这一页：
// 项目里有 12 条权限，但**只有 3 条会真的弹系统框**（定位 / 通知 / 电池优化），
// 其余 8 条（INTERNET、VIBRATE、WAKE_LOCK、FOREGROUND_SERVICE…）是普通权限，
// 安装即授予，Android 根本不给弹框机会。这一页只处理那 3 条，其余在小字里
// 如实说明——不假装「全都问过了」。
//
// 为什么放在隐私同意之后：
// 用户点「同意并继续」之前不得申请定位（P0-4 验收断言：positionCalls == 0）。
// 同意前弹定位框等于「先收集后同意」，是合规红线。
//
// 为什么逐个弹而不是同时弹：
// Android 不把两个权限框叠在一起——连续 requestPermission 时，第二个会等
// 第一个被处理才出现。所以这里的「开始」是按顺序走，每步都有进度反馈。
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../../state/permission_intro_notifier.dart';
import '../../state/providers.dart';

/// 一次申请要用到的上下文。
///
/// 除了 `ref`，还带一个「等用户从系统页面回到应用」的能力：电池优化那种
/// 跳系统设置的项，`startActivity` 一返回就走到 Dart，系统对话框还开着，
/// 那一刻拿不到用户的真实选择。
class _GrantContext {
  const _GrantContext({required this.ref, required this.waitForResume});

  final WidgetRef ref;
  final Future<void> Function() waitForResume;
}

/// 一项待申请的权限。
class _PermissionItem {
  const _PermissionItem({
    required this.title,
    required this.reason,
    required this.icon,
    required this.grant,
    this.optionalNote,
  });

  final String title;
  final String reason;
  final IconData icon;

  /// 执行申请，返回是否**确认**已授权（不是「弹了框」）。
  final Future<bool> Function(_GrantContext ctx) grant;

  /// 额外的说明（例如「可在设置里随时关闭」）。
  final String? optionalNote;
}

/// 三项会真正弹框的权限，顺序按「对体验的重要性」：
/// 1. 通知——突变提醒的基础，不给等于提醒功能全废；
/// 2. 定位——不取当前城市就只能手动加城市；
/// 3. 电池优化——决定「杀后台后还响不响」。
final List<_PermissionItem> _kItems = <_PermissionItem>[
  _PermissionItem(
    title: UiStrings.permissionIntroNotificationTitle,
    reason: UiStrings.permissionIntroNotificationReason,
    icon: Icons.notifications_active_outlined,
    optionalNote: UiStrings.permissionIntroNotificationNote,
    grant: (ctx) async =>
        ctx.ref.read(notificationServiceProvider).requestPermission(),
  ),
  _PermissionItem(
    title: UiStrings.permissionIntroLocationTitle,
    reason: UiStrings.permissionIntroLocationReason,
    icon: Icons.my_location,
    optionalNote: UiStrings.permissionIntroLocationNote,
    grant: (ctx) async {
      // 「仅浏览」明确不要定位：不申请、不弹框，直接算跳过。
      // 这是同意页给用户的承诺（「不使用定位」），不能在这里偷偷要。
      if (!ctx.ref.read(consentProvider).allowsLocationRequest) return false;
      return ctx.ref.read(positionSourceProvider).ensurePermission();
    },
  ),
  _PermissionItem(
    title: UiStrings.permissionIntroBatteryTitle,
    reason: UiStrings.permissionIntroBatteryReason,
    icon: Icons.battery_saver_outlined,
    optionalNote: UiStrings.permissionIntroBatteryNote,
    grant: (ctx) async {
      // 已经放行过 → 不必再弹，直接算完成（用户可能上次就开了）。
      final source = ctx.ref.read(backgroundLimitSourceProvider);
      final status = await source.status();
      if (status.ignoringBatteryOptimizations && !status.backgroundRestricted) {
        return true;
      }
      final result = await source.openBatteryOptimization();
      if (!result.opened) return false;
      // 走到这里系统对话框/设置页还开着，`result.opened` 只代表「弹出来了」。
      // 等用户回到应用，再读一次真实状态——否则用户点了「拒绝」，
      // 页面仍会显示「已允许 3/3」并自动进主屏，那是假的。
      await ctx.waitForResume();
      final after = await source.status();
      return after.ignoringBatteryOptimizations && !after.backgroundRestricted;
    },
  ),
];

/// 首启权限引导页。
class PermissionIntroScreen extends ConsumerStatefulWidget {
  const PermissionIntroScreen({super.key});

  @override
  ConsumerState<PermissionIntroScreen> createState() =>
      _PermissionIntroScreenState();
}

class _PermissionIntroScreenState extends ConsumerState<PermissionIntroScreen>
    with WidgetsBindingObserver {
  /// 每个权限的结果：true=已授权，false=被拒/跳过，null=还没问。
  final List<bool?> _results = List<bool?>.filled(_kItems.length, null);

  /// 正在问第几个（-1 表示还没开始）。
  int _current = -1;

  bool _busy = false;

  /// 「等用户从系统页面回到应用」的挂起者（见 [_waitForResume]）。
  Completer<void>? _resumed;

  /// 两项之间的缓冲计时器。用可取消的 Timer 而不是 `Future.delayed`：
  /// 后者在页面销毁后仍会挂着（widget test 会因此报 "Timer is still pending"）。
  Timer? _gap;

  /// 挂起中的缓冲；[dispose] 时一并放行，避免 future 永远不完成。
  Completer<void>? _gapDone;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 进页面自动开始：用户刚点完「同意并继续」，此时正是问权限的时机。
    // 用 postFrame 让首帧先画出来，避免页面还没渲染就弹系统框。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _run();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // 放行等待回前台的调用方，否则它的 future 会挂到超时。
    if (_resumed != null && !_resumed!.isCompleted) {
      _resumed!.complete();
    }
    _resumed = null;
    _gap?.cancel();
    _gap = null;
    // 放行等待者，让 _run 的循环能退出（mounted 检查会拦住后续 setState）。
    if (_gapDone != null && !_gapDone!.isCompleted) {
      _gapDone!.complete();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final pending = _resumed;
      if (pending != null && !pending.isCompleted) pending.complete();
    }
  }

  /// 等应用离开系统页面回到前台。
  ///
  /// 90s 兜底：用户可能把系统页留在后台不回来，不能因此把引导页挂死；
  /// 超时后照常重读状态，读到的就是当前真实值。
  Future<void> _waitForResume() async {
    final pending = Completer<void>();
    _resumed = pending;
    try {
      await pending.future.timeout(
        const Duration(seconds: 90),
        onTimeout: () {},
      );
    } finally {
      if (identical(_resumed, pending)) _resumed = null;
    }
  }

  /// 短暂停顿，给系统权限框/系统页面留出切换时间。
  Future<void> _pause([int milliseconds = 350]) {
    _gap?.cancel();
    final done = Completer<void>();
    _gapDone = done;
    _gap = Timer(Duration(milliseconds: milliseconds), () {
      if (!done.isCompleted) done.complete();
    });
    return done.future;
  }

  bool get _allDone => !_results.contains(null);

  int get _grantedCount => _results.where((r) => r == true).length;

  /// 按顺序把还没问过的权限问一遍。
  Future<void> _run() async {
    if (_busy) return;
    setState(() => _busy = true);
    for (var i = 0; i < _kItems.length; i++) {
      if (!mounted) return;
      if (_results[i] != null) continue;
      setState(() => _current = i);
      bool granted = false;
      try {
        granted = await _kItems[i].grant(
          _GrantContext(ref: ref, waitForResume: _waitForResume),
        );
      } catch (_) {
        // 平台异常（插件未注册等）：当作被拒，不让引导页卡死。
        granted = false;
      }
      if (!mounted) return;
      setState(() {
        _results[i] = granted;
      });
      // 从系统页（电池优化）返回时会短暂失去焦点，给一点缓冲再问下一个，
      // 否则下一个系统框可能被系统直接丢弃。
      if (!mounted) return;
      await _pause();
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _current = -1;
    });
    // 全部允许 → 直接进主屏，不必再点一次「进入应用」。
    // 有被拒的项才停在页面上，让用户看清哪项没给。
    if (_allDone && _grantedCount == _kItems.length) {
      await _finish();
    }
  }

  /// 完成（用户点「完成」或全部问完自动过）。
  Future<void> _finish() async {
    await ref.read(permissionIntroProvider.notifier).markDone();
  }

  /// 用户主动跳过：把没问的标记为「跳过」，直接完成，不再打扰。
  Future<void> _skipAll() async {
    if (_busy) return;
    for (var i = 0; i < _results.length; i++) {
      _results[i] ??= false;
    }
    await _finish();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  UiSpacing.xl,
                  UiSpacing.xl,
                  UiSpacing.xl,
                  UiSpacing.lg,
                ),
                children: <Widget>[
                  Center(
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(UiRadius.lg),
                      ),
                      child: Icon(
                        Icons.verified_user_outlined,
                        size: 36,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: UiSpacing.lg),
                  Text(
                    UiStrings.permissionIntroTitle,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: UiSpacing.sm),
                  Text(
                    UiStrings.permissionIntroSubtitle,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.6,
                    ),
                  ),
                  const SizedBox(height: UiSpacing.xl),
                  for (var i = 0; i < _kItems.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: UiSpacing.md),
                      child: _PermissionRow(
                        item: _kItems[i],
                        result: _results[i],
                        active: _current == i,
                      ),
                    ),
                  const SizedBox(height: UiSpacing.sm),
                  // 如实说明：其余权限是普通权限，不会弹框。
                  Text(
                    UiStrings.permissionIntroNormalNote,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                UiSpacing.xl,
                0,
                UiSpacing.xl,
                UiSpacing.lg,
              ),
              child: Column(
                children: <Widget>[
                  SizedBox(
                    width: double.infinity,
                    height: kMinTouchTarget + 4,
                    child: FilledButton(
                      // 全部问完才让进；中途可点下面「稍后再说」。
                      onPressed: _allDone ? _finish : null,
                      child: Text(
                        _allDone
                            ? UiStrings.permissionIntroEnter
                            : UiStrings.permissionIntroRunning,
                      ),
                    ),
                  ),
                  const SizedBox(height: UiSpacing.sm),
                  SizedBox(
                    width: double.infinity,
                    height: kMinTouchTarget,
                    child: TextButton(
                      onPressed: _busy ? null : _skipAll,
                      child: const Text(UiStrings.permissionIntroSkip),
                    ),
                  ),
                  if (_allDone) ...<Widget>[
                    const SizedBox(height: UiSpacing.xs),
                    Text(
                      '已允许 $_grantedCount / ${_kItems.length} 项。'
                      '${UiStrings.permissionIntroLaterNote}',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 一行权限：图标 + 标题 + 理由 + 状态。
class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.item,
    required this.result,
    required this.active,
  });

  final _PermissionItem item;
  final bool? result;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bool granted = result == true;
    final bool done = result != null;

    return Semantics(
      container: true,
      label: <String>[
        item.title,
        item.reason,
        if (done) (granted ? UiStrings.permissionIntroGranted : UiStrings.permissionIntroDenied),
      ].join('，'),
      child: Container(
        padding: const EdgeInsets.all(UiSpacing.md),
        decoration: BoxDecoration(
          color: scheme.surface.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(UiRadius.md),
          border: Border.all(
            color: active
                ? scheme.primary
                : scheme.outlineVariant.withValues(alpha: 0.4),
            width: active ? 1.5 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ExcludeSemantics(
              child: Icon(
                item.icon,
                size: 22,
                color: done
                    ? (granted ? scheme.primary : scheme.onSurfaceVariant)
                    : scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: UiSpacing.sm),
            Expanded(
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: UiSpacing.xxs),
                    Text(
                      item.reason,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                    if (item.optionalNote != null) ...<Widget>[
                      const SizedBox(height: UiSpacing.xxs),
                      Text(
                        item.optionalNote!,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant.withValues(alpha: 0.75),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(width: UiSpacing.xs),
            // 状态标记：等待 / 已允许 / 已跳过。
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: _StatusChip(result: result, active: active),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.result, required this.active});

  final bool? result;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (active) {
      // 用静态标记而不是 CircularProgressIndicator：
      // 此刻系统权限框盖在页面上，转圈用户根本看不到；而无限动画会让
      // widget test 的 pumpAndSettle 永远等不到静止。
      return Icon(Icons.more_horiz, size: 20, color: scheme.primary);
    }
    if (result == null) {
      return Icon(
        Icons.radio_button_unchecked,
        size: 18,
        color: scheme.onSurfaceVariant.withValues(alpha: 0.5),
      );
    }
    if (result == true) {
      return Icon(Icons.check_circle, size: 18, color: scheme.primary);
    }
    return Icon(
      Icons.remove_circle_outline,
      size: 18,
      color: scheme.onSurfaceVariant,
    );
  }
}
