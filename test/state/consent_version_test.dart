// 隐私政策版本升级 → 旧同意作废、重新征求（合规要求，此前没有直接测试）。
//
// 背景：政策内容变更（1.2.2 增加了可选精确位置）时把 kPrivacyPolicyVersion 从 1.0 提到 1.1。
// 规则写在 ConsentNotifier._decode：存储里的 version 与当前版本不一致 → undecided；
// 没有记录 → undecided。这里把三条路径和「写入时带当前版本」都钉死。
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/domain/models/legal_consent.dart';
import 'package:tianqi/state/consent_notifier.dart';
import 'package:tianqi/state/providers.dart';

ProviderContainer _containerWithRaw(String? raw) {
  final container = ProviderContainer(
    overrides: [
      keyValueStoreProvider.overrideWithValue(
        MemoryKeyValueStore(
          raw == null
              ? null
              : <String, String>{ConsentNotifier.storageKey: raw},
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// 读取 consented provider，等到 `_load` 把 isLoaded 置位。
Future<LegalConsent> _loadConsent(ProviderContainer container) async {
  container.read(consentProvider);
  for (var i = 0; i < 10 && !container.read(consentProvider).isLoaded; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  return container.read(consentProvider);
}

String _stored(String version, ConsentStatus status) => jsonEncode(
  <String, dynamic>{'version': version, 'choice': status.name, 'at': 0},
);

void main() {
  group('隐私政策版本升级', () {
    test('旧版本的同意作废 → undecided（会重新弹同意页）', () async {
      final container = _containerWithRaw(_stored('1.0', ConsentStatus.full));

      final consent = await _loadConsent(container);

      expect(consent.isLoaded, isTrue);
      expect(consent.status, ConsentStatus.undecided);
      expect(consent.isDecided, isFalse);
    });

    test('当前版本 → 保留用户的选择', () async {
      final container = _containerWithRaw(
        _stored(LegalConsent.currentPolicyVersion, ConsentStatus.browseOnly),
      );

      final consent = await _loadConsent(container);

      expect(consent.status, ConsentStatus.browseOnly);
    });

    test('没有记录 → undecided', () async {
      final container = _containerWithRaw(null);

      final consent = await _loadConsent(container);

      expect(consent.status, ConsentStatus.undecided);
    });

    test('用户选择后写入的版本号就是当前政策版本', () async {
      final store = MemoryKeyValueStore();
      final container = ProviderContainer(
        overrides: [keyValueStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      container.read(consentProvider);
      await Future<void>.delayed(Duration.zero);
      await container
          .read(consentProvider.notifier)
          .decide(ConsentStatus.full);

      final raw = await store.getString(ConsentNotifier.storageKey);
      expect(raw, isNotNull);
      final decoded = jsonDecode(raw!) as Map<String, dynamic>;
      expect(decoded['version'], LegalConsent.currentPolicyVersion);
      expect(decoded['choice'], ConsentStatus.full.name);
    });
  });
}
