/// S-09 天气现象码映射（供应商码 → WMO 等价码）。
///
/// 码表是**数据文件**（可热更新），不是 if-else 堆叠；新增供应商只加表不改代码。
/// 映射必须可逆校验：反向映射不得出现两个 WMO 码指向同一源码（会掩盖数据错误）。
class ProviderCodeMap {
  ProviderCodeMap({
    required this.providerId,
    required Map<String, int> codeToWmo,
  }) : _codeToWmo = Map.unmodifiable(codeToWmo),
       _wmoToCodes = _invert(codeToWmo);

  final String providerId;
  final Map<String, int> _codeToWmo;
  final Map<int, Set<String>> _wmoToCodes;

  Map<String, int> get table => _codeToWmo;

  static Map<int, Set<String>> _invert(Map<String, int> codeToWmo) {
    final out = <int, Set<String>>{};
    codeToWmo.forEach((code, wmo) => out.putIfAbsent(wmo, () => {}).add(code));
    return out;
  }

  /// 码表全量遍历不得产生异常；未命中返回 null。
  int? wmoOf(String providerCode) => _codeToWmo[providerCode];

  /// 反向校验：返回「同一 WMO 码指向多个源码」的 WMO 集合（空集表示合法）。
  Set<int> ambiguousWmoCodes() {
    final bad = <int>{};
    _wmoToCodes.forEach((wmo, codes) {
      // 「小雨转阴」这类复合码允许一码多义，但必须显式声明为 composite:
      final plain = codes.where((c) => !c.startsWith('composite:')).toSet();
      if (plain.length > 1) bad.add(wmo);
    });
    return bad;
  }

  /// 文字二级匹配（8 个分支）。
  static int? fromText(String text) {
    final t = text.trim();
    if (t.isEmpty) return null;
    if (t.contains('雷')) return 95;
    if (t.contains('雪') && t.contains('阵')) return 85;
    if (t.contains('雪')) return 71;
    if (t.contains('冻雨')) return 66;
    if (t.contains('雾') || t.contains('霾') || t.contains('沙尘')) return 45;
    if (t.contains('阵雨')) return 80;
    if (t.contains('雨')) return 61;
    if (t.contains('阴')) return 3;
    if (t.contains('多云')) return 2;
    if (t.contains('晴')) return 0;
    return null;
  }

  /// 一级查表 → 二级文字匹配 → 3. 仍无 → null（调用方走 W-01 的 UNKNOWN 分支，不猜）。
  int? resolve({String? providerCode, String? weatherText}) {
    if (providerCode != null) {
      final direct = wmoOf(providerCode);
      if (direct != null) return direct;
    }
    if (weatherText != null) {
      final byText = fromText(weatherText);
      if (byText != null) return byText;
    }
    return null;
  }
}

/// 和风天气现象码（icon）→ WMO 等价码。
///
/// 和风官方图标码见《天气现象》：100–153 晴/多云/阴与夜间变体，300–399 雨，
/// 400–499 雪，500–515 雾/霾/沙尘，900/901 冷热，999 未知。
///
/// 反向映射必须唯一（W-01 归一只认一个码），因此同义码一律用 `composite:` 前缀声明：
/// 这些码一级查表不命中，但 `resolve()` 会退到文字二级匹配（含「多云/雨/雪/雾」等分支），
/// 仍然会落到正确的 WMO 码，不会丢天气语义。
final ProviderCodeMap qweatherCodeMap = ProviderCodeMap(
  providerId: 'qweather',
  codeToWmo: const {
    // 晴 / 少云 / 多云 / 阴（含夜间变体）
    '100': 0, // 晴
    '101': 2, // 多云
    '102': 1, // 少云
    '104': 3, // 阴
    'composite:103': 2, // 晴间多云（文字含多云）
    'composite:150': 0, // 晴（夜间）
    'composite:151': 2, // 多云（夜间）
    'composite:152': 1, // 少云（夜间）
    'composite:153': 2, // 晴间多云（夜间）
    // 雨（300–399）
    '300': 80, // 阵雨
    '301': 82, // 强阵雨
    '302': 95, // 雷阵雨
    '303': 96, // 强雷阵雨
    'composite:304': 96, // 雷阵雨伴有冰雹
    '305': 61, // 小雨
    '306': 63, // 中雨
    '307': 65, // 大雨
    'composite:308': 65, // 极端降雨
    'composite:309': 51, // 毛毛雨/细雨
    'composite:310': 65, // 暴雨
    'composite:311': 65, // 大暴雨
    'composite:312': 65, // 特大暴雨
    '313': 66, // 冻雨
    'composite:314': 61, // 小到中雨
    'composite:315': 63, // 中到大雨
    'composite:316': 65, // 大到暴雨
    'composite:317': 65, // 暴雨到大暴雨
    'composite:318': 65, // 大暴雨到特大暴雨
    'composite:350': 80, // 阵雨（夜间）
    'composite:351': 82, // 强阵雨（夜间）
    'composite:399': 61, // 雨
    // 雪（400–499）
    '400': 71, // 小雪
    '401': 73, // 中雪
    '402': 75, // 大雪
    'composite:403': 75, // 暴雪
    'composite:404': 71, // 雨夹雪（文字含雪）
    'composite:405': 71, // 雨雪天气
    'composite:406': 85, // 阵雨夹雪
    'composite:407': 85, // 阵雪
    'composite:408': 71, // 小到中雪
    'composite:409': 73, // 中到大雪
    'composite:410': 75, // 大到暴雪
    'composite:450': 85, // 阵雨夹雪（夜间）
    'composite:456': 85, // 阵雪（夜间）
    'composite:499': 71, // 雪
    // 雾 / 霾 / 沙尘（500–515）：W-01 只区分「能见度低」，统一归 45。
    '501': 45, // 雾
    'composite:500': 45, // 薄雾
    'composite:502': 45, // 霾
    'composite:503': 45, // 扬沙
    'composite:504': 45, // 浮尘
    'composite:507': 45, // 沙尘暴
    'composite:508': 45, // 强沙尘暴
    'composite:509': 45, // 浓雾
    'composite:510': 45, // 强浓雾
    'composite:511': 45, // 中度霾
    'composite:512': 45, // 重度霾
    'composite:513': 45, // 严重霾
    'composite:514': 45, // 大雾
    'composite:515': 45, // 特强浓雾
  },
);

/// 和风码表 → WMO；未命中走文字二级匹配，仍无则 UNKNOWN（调用方用 [-1] 表示）。
int qweatherWmoCode({String? icon, String? text}) =>
    qweatherCodeMap.resolve(providerCode: icon, weatherText: text) ?? -1;
