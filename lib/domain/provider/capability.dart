/// 数据源能力位（S-02）。
enum Capability {
  forecast('实况+预报'),
  hourly('逐小时'),
  daily('逐日'),
  minutely('分钟级降水'),
  alert('官方预警'),
  aqiCn('中国国标 AQI'),
  indices('生活指数'),
  typhoon('台风'),
  geocode('地理编码');

  const Capability(this.label);
  final String label;
}

/// 能力位集合（位掩码语义，但用 Set 保证可读性）。
class CapabilitySet {
  const CapabilitySet(this._caps);

  final Set<Capability> _caps;

  static const CapabilitySet none = CapabilitySet({});

  factory CapabilitySet.of(Iterable<Capability> caps) =>
      CapabilitySet({...caps});

  /// declared & verified（UI 只认 verified，不能只信文档）。
  CapabilitySet intersect(CapabilitySet other) =>
      CapabilitySet(_caps.intersection(other._caps));

  bool has(Capability cap) => _caps.contains(cap);
  bool get isEmpty => _caps.isEmpty;
  Set<Capability> get values => Set.unmodifiable(_caps);

  CapabilitySet operator |(CapabilitySet other) =>
      CapabilitySet({..._caps, ...other._caps});

  @override
  String toString() => 'CapabilitySet(${_caps.map((e) => e.name).join(',')})';
}

/// S-02 能力协商：`capSet = declared & verified`。
CapabilitySet negotiate(CapabilitySet declared, CapabilitySet verified) =>
    declared.intersect(verified);

/// UI 侧规则：能力位缺失时对应区块**整块不渲染**（不是灰显）。
class UiCapabilities {
  const UiCapabilities(this.set);

  final CapabilitySet set;

  bool get showAlerts => set.has(Capability.alert);
  bool get showMinutely => set.has(Capability.minutely);

  /// AQI_CN 缺失 → 走 Q-02 自算（仍可展示，只是口径标注不同）。
  bool get aqiIsOfficial => set.has(Capability.aqiCn);
}
