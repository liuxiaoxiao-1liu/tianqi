/// 隐私同意状态（P0-4）。
///
/// 只描述「用户选了什么」，不掺 UI：state 层据此决定要不要申请定位，
/// UI 层据此决定显示同意页还是主屏。
enum ConsentStatus {
  /// 尚未选择：主屏不得构建（避免先发请求后同意）。
  undecided,

  /// 同意：允许申请定位（仍由系统权限决定最终是否授权）。
  full,

  /// 仅浏览：永不申请定位，只手动选城市。
  browseOnly,
}

/// 隐私政策版本：政策条款变更时递增，旧版本的同意作废并重新征求。
const String kPrivacyPolicyVersion = '1.1';

/// 政策更新日期（与公开页、应用内「更新日期」同一处来源）。
const String kPrivacyPolicyUpdatedAt = '2026-11-21';

/// 政策生效日期。
const String kPrivacyPolicyEffectiveAt = '2026-11-20';

class LegalConsent {
  const LegalConsent({required this.status, required this.isLoaded});

  /// 读取本地存储完成前的占位（避免首帧误弹同意页）。
  static const LegalConsent unknown = LegalConsent(
    status: ConsentStatus.undecided,
    isLoaded: false,
  );

  static const String currentPolicyVersion = kPrivacyPolicyVersion;

  final ConsentStatus status;

  /// 是否已从存储读取完成。
  final bool isLoaded;

  bool get isDecided => status != ConsentStatus.undecided;

  /// 是否可以申请定位权限（「仅浏览」永远不允许）。
  bool get allowsLocationRequest => status == ConsentStatus.full;
}
