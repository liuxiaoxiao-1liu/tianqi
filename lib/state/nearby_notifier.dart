import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/geo_point.dart';
import '../domain/models/geocandidate.dart';
import '../domain/models/legal_consent.dart';
import 'providers.dart';

/// 搜索页「附近城市」状态（P2-11）。
class NearbyState {
  const NearbyState({
    this.cities = const [],
    this.isLoading = false,
    this.reason,
  });

  final List<GeoCandidateView> cities;
  final bool isLoading;

  /// 不展示的原因（无定位/未同意/加载失败），仅用于诊断与文案。
  final String? reason;

  bool get hasData => cities.isNotEmpty;
  bool get isHidden => !isLoading && cities.isEmpty;
}

/// 附近城市条目：原始候选 + 是否已在城市列表里（UI 直接复用搜索的转换逻辑）。
class GeoCandidateView {
  const GeoCandidateView({
    required this.candidate,
    required this.alreadyAdded,
  });

  final GeoCandidate candidate;
  final bool alreadyAdded;

  String get displayName {
    final admin = candidate.admin1;
    return admin == null || admin.isEmpty
        ? candidate.name
        : '$admin·${candidate.name}';
  }
}

class NearbyNotifier extends Notifier<NearbyState> {
  /// 附近城市不会几分钟就变，10 分钟缓存足够，避免每次进搜索页都打一次 GeoAPI。
  static const int ttlSeconds = 10 * 60;

  int _fetchedAt = -1;
  bool _loading = false;

  @override
  NearbyState build() => const NearbyState();

  Future<void> load({bool force = false}) async {
    if (_loading) return;
    final now = ref.read(clockProvider).now();
    if (!force && _fetchedAt > 0 && now - _fetchedAt <= ttlSeconds) return;

    // P0-4：只有明确同意过的用户才用定位；「仅浏览」直接不展示，也不再申请权限。
    final consent = ref.read(consentProvider);
    if (consent.status != ConsentStatus.full) {
      state = const NearbyState(reason: 'consent_browse_only');
      return;
    }

    final point = await _pointWithoutPrompting();
    if (point == null) {
      state = const NearbyState(reason: 'no_location');
      return;
    }

    _loading = true;
    state = NearbyState(cities: state.cities, isLoading: true);
    try {
      final candidates = await ref
          .read(repositoryProvider)
          .nearbyCities(point);
      final addedIds = ref
          .read(cityListProvider)
          .cities
          .map((c) => c.id)
          .toSet();
      final views = <GeoCandidateView>[
        for (final c in candidates)
          GeoCandidateView(
            candidate: c,
            alreadyAdded: addedIds.contains('${c.id}'),
          ),
      ];
      _fetchedAt = now;
      state = NearbyState(
        cities: views,
        reason: views.isEmpty ? 'empty' : null,
      );
    } catch (_) {
      state = const NearbyState(reason: 'error');
    } finally {
      _loading = false;
    }
  }

  /// 取坐标但**不申请权限**：优先「当前位置」城市，其次上次定位记录。
  Future<GeoPoint?> _pointWithoutPrompting() async {
    final current = ref.read(cityListProvider).current;
    if (current != null && current.isCurrentLocation) {
      return GeoPoint(current.lat, current.lon);
    }
    final lastKnown = await ref
        .read(locationServiceProvider)
        .readLastKnown();
    if (lastKnown == null) return null;
    return lastKnown.point;
  }

  void clear() {
    _fetchedAt = -1;
    state = const NearbyState();
  }
}
