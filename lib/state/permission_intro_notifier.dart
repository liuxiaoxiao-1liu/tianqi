import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/legal_consent.dart';
import 'providers.dart';

/// 首启权限引导是否已经走过（1.6.0）。
///
/// 为什么单独记一个标记，而不复用「同意状态」：
/// - 同意页可能因为**政策改版**再次出现，但权限引导不该跟着重放
///   （权限系统自己记得授权结果，重放只会打扰用户）；
/// - 用户可能中途杀掉 App，下次启动应当继续把没走完的走完，
///   但走完一次之后就不再自动弹。
///
/// **触发时机**：标记由「用户本次点了同意」写入（`ConsentNotifier.decide`
/// 调用 [PermissionIntroNotifier.markPending]）。因此升级用户（早就同意过、
/// 但没有这个标记）不会被突然塞一页权限引导——他们需要的话，设置页
/// 「让提醒更可靠」里已经能看到状态并手动补开。
enum PermissionIntroStatus {
  /// 还没走（本次点了同意，或上次没走完）。
  pending,

  /// 已走完（无论是全同意还是跳过），或者是老版本升级上来（从未写过标记）。
  done,
}

/// 首启权限引导状态。
///
/// 只记录「有没有走过」，**不记录**每个权限的结果——那是系统的事，
/// 每次进页面都实时读，避免本地缓存与系统状态漂移。
class PermissionIntroNotifier extends Notifier<PermissionIntroState> {
  static const String storageKey = 'legal:permissionIntro';

  /// 用户/调用方是否已经显式改过状态。
  ///
  /// `build()` 里的 `_load` 是异步的：如果用户在磁盘读完之前就点了同意，
  /// 那次读会带着旧值回来把新状态覆盖掉（先 pending 后被改成 done，
  /// 引导页就再也不会出现）。加这个闸门，谁先动手谁算数。
  bool _decided = false;

  @override
  PermissionIntroState build() {
    Future.microtask(_load);
    return const PermissionIntroState.unknown();
  }

  Future<void> _load() async {
    if (_decided) return;
    final store = ref.read(keyValueStoreProvider);
    final raw = await store.getString(storageKey);
    // await 期间容器可能已销毁（widget test 的 tearDown、用户退出）：
    // 此时碰 `state` 会抛「used after dispose」。静默放弃即可。
    if (!ref.mounted || _decided) return;
    if (raw == null) {
      // 没有标记 = 不是「刚点了同意」的那条路径（老用户升级、或被测试直接
      // 注入了同意态）。此时不拦截，直接放行到主屏。
      state = const PermissionIntroState(
        status: PermissionIntroStatus.done,
        isLoaded: true,
      );
      return;
    }
    final payload = _decode(raw);
    // 上次在引导页中途被杀：记录仍是 pending，这次接着走完（不重放同意页，
    // 同意状态早已落盘）。
    if (payload?['status'] == 'pending') {
      state = const PermissionIntroState(
        status: PermissionIntroStatus.pending,
        isLoaded: true,
      );
      return;
    }
    state = PermissionIntroState(
      status: PermissionIntroStatus.done,
      isLoaded: true,
      // 记录当时是否因为政策版本变化而需要重放：改版后不重放（见类注释）。
      policyVersion: payload?['policyVersion'] as String?,
    );
  }

  Map<String, dynamic>? _decode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      // 脏数据当作「没有记录」，最坏是再问一遍。
    }
    return null;
  }

  /// 标记已完成（用户走完三个权限，或主动跳过）。
  Future<void> markDone() async {
    _decided = true;
    state = const PermissionIntroState(
      status: PermissionIntroStatus.done,
      isLoaded: true,
    );
    // 先把要写的内容算好：await 之后 Ref 可能已失效（容器销毁），
    // 那时再 read 会抛「used after dispose」。
    String payload;
    try {
      payload = jsonEncode(<String, dynamic>{
        'status': PermissionIntroStatus.done.name,
        'policyVersion': LegalConsent.currentPolicyVersion,
        'at': ref.read(clockProvider).now(),
      });
    } catch (_) {
      return;
    }
    try {
      await ref.read(keyValueStoreProvider).setString(storageKey, payload);
    } catch (_) {
      // 写失败最坏是「下次启动再问一遍」，不能因此卡住启动。
    }
  }

  /// 用户刚点了「同意并继续」：把引导标记为待走（1.6.0）。
  ///
  /// 两条约束同时满足：
  /// 1. **首启要落盘**。只在内存里置 pending 的话，用户在引导页中途杀掉 App，
  ///    下次启动读不到标记 → 判成「已走过」→ 引导永远不再出现。
  /// 2. **已有记录不重放**。撤销同意后再同意、或政策改版重签，都不该再弹一遍
  ///    权限引导（系统自己记得授权结果，重放只会打扰用户）。
  Future<void> markPending() async {
    _decided = true;
    final store = ref.read(keyValueStoreProvider);
    String? raw;
    try {
      raw = await store.getString(storageKey);
    } catch (_) {
      raw = null;
    }
    if (!ref.mounted) return;
    if (raw != null) {
      // 老用户升级 / 已经走过一次：本次不弹，保持 done。
      state = const PermissionIntroState(
        status: PermissionIntroStatus.done,
        isLoaded: true,
      );
      return;
    }
    state = const PermissionIntroState(
      status: PermissionIntroStatus.pending,
      isLoaded: true,
    );
    String payload;
    try {
      payload = jsonEncode(<String, dynamic>{
        'status': PermissionIntroStatus.pending.name,
        'policyVersion': LegalConsent.currentPolicyVersion,
        'at': ref.read(clockProvider).now(),
      });
    } catch (_) {
      return;
    }
    try {
      await store.setString(storageKey, payload);
    } catch (_) {
      // 写不进去最坏是「中途被杀要重新走一遍」，不影响本次流程。
    }
  }

  /// 开发/测试用：重置回未走状态。
  Future<void> reset() async {
    _decided = true;
    await ref.read(keyValueStoreProvider).remove(storageKey);
    state = const PermissionIntroState(
      status: PermissionIntroStatus.pending,
      isLoaded: true,
    );
  }
}

/// 权限引导进度状态。
class PermissionIntroState {
  const PermissionIntroState({
    required this.status,
    required this.isLoaded,
    this.policyVersion,
  });

  /// 读取本地存储完成前的占位（避免首帧误跳）。
  const PermissionIntroState.unknown()
    : status = PermissionIntroStatus.pending,
      isLoaded = false,
      policyVersion = null;

  final PermissionIntroStatus status;

  /// 是否已从存储读取完成。
  final bool isLoaded;

  /// 上次走完时记录的隐私政策版本（当前版本变化不影响是否重放）。
  final String? policyVersion;

  /// 是否「待走引导」。
  ///
  /// 必须同时要求 [isLoaded]：读取完成前的占位状态也是 pending，
  /// 若不加这一条，首帧会被判成「该弹引导」，闪一下再跳走。
  bool get isPending =>
      isLoaded && status == PermissionIntroStatus.pending;

  @override
  bool operator ==(Object other) =>
      other is PermissionIntroState &&
      other.status == status &&
      other.isLoaded == isLoaded &&
      other.policyVersion == policyVersion;

  @override
  int get hashCode => Object.hash(status, isLoaded, policyVersion);
}

final permissionIntroProvider =
    NotifierProvider<PermissionIntroNotifier, PermissionIntroState>(
      PermissionIntroNotifier.new,
    );
