import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/legal_consent.dart';
import 'providers.dart';

/// 首启隐私同意状态（P0-4）。
///
/// 规则：
/// - 未做选择前，主屏不构建（因此**不会**触发定位与网络请求）；
/// - 「同意并继续」→ 允许申请定位；「仅浏览」→ 永不申请定位，只手动选城市；
/// - 政策版本变化后重新征求同意（旧版本的同意不算数）。
class ConsentNotifier extends Notifier<LegalConsent> {
  static const String storageKey = 'legal:privacyConsent';

  @override
  LegalConsent build() {
    Future.microtask(_load);
    return LegalConsent.unknown;
  }

  Future<void> _load() async {
    final store = ref.read(keyValueStoreProvider);
    final raw = await store.getString(storageKey);
    if (raw == null) {
      state = const LegalConsent(status: ConsentStatus.undecided, isLoaded: true);
      return;
    }
    state = _decode(raw);
  }

  LegalConsent _decode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const LegalConsent(
          status: ConsentStatus.undecided,
          isLoaded: true,
        );
      }
      final version = decoded['version'];
      final choice = decoded['choice'];
      if (version != LegalConsent.currentPolicyVersion) {
        // 政策改版：重新征求同意。
        return const LegalConsent(
          status: ConsentStatus.undecided,
          isLoaded: true,
        );
      }
      return LegalConsent(
        status: ConsentStatus.values.firstWhere(
          (s) => s.name == choice,
          orElse: () => ConsentStatus.undecided,
        ),
        isLoaded: true,
      );
    } catch (_) {
      return const LegalConsent(status: ConsentStatus.undecided, isLoaded: true);
    }
  }

  Future<void> decide(ConsentStatus status) async {
    assert(status != ConsentStatus.undecided);
    state = LegalConsent(status: status, isLoaded: true);
    final store = ref.read(keyValueStoreProvider);
    await store.setString(
      storageKey,
      jsonEncode(<String, dynamic>{
        'version': LegalConsent.currentPolicyVersion,
        'choice': status.name,
        'at': ref.read(clockProvider).now(),
      }),
    );
  }

  /// 设置页「撤销同意」：回到未决定状态（下次启动重新弹同意页）。
  Future<void> revoke() async {
    final store = ref.read(keyValueStoreProvider);
    await store.remove(storageKey);
    state = const LegalConsent(status: ConsentStatus.undecided, isLoaded: true);
  }
}
