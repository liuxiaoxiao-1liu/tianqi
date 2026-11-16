// 测试用隐私同意状态（P0-4）：把 ConsentGate 直接判定为「已选择」，
// 这样 Widget 测试仍然测主屏，而不是测同意页。
import 'package:tianqi/domain/models/legal_consent.dart';
import 'package:tianqi/state/consent_notifier.dart';

class DecidedConsentNotifier extends ConsentNotifier {
  DecidedConsentNotifier(this.status);

  final ConsentStatus status;

  @override
  LegalConsent build() => LegalConsent(status: status, isLoaded: true);
}
