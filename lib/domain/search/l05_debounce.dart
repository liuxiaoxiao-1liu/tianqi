/// L-05 搜索防抖与最小长度（纯策略部分；定时器与 HTTP 取消在 state 层）。
///
/// 中文输入法每次拼音上屏都会改一次输入，不防抖会瞬间打十几个请求（并可能触发限流）。
library;

/// 防抖时长。
const int kSearchDebounceMs = 300;

/// 粘贴超长文本的截断长度。
const int kSearchMaxQueryLength = 64;

/// 最小查询长度：含中日韩字符 → 2；纯拉丁/数字 → 3。
///
/// 依据：实测单字「杭」返回 0 条（服务端无明显报错，易误导用户为「无此城市」）。
int minQueryLength(String text) => containsCjk(text) ? 2 : 3;

bool containsCjk(String s) {
  for (final rune in s.runes) {
    if ((rune >= 0x4E00 && rune <= 0x9FFF) || // CJK 统一表意
        (rune >= 0x3400 && rune <= 0x4DBF) || // 扩展 A
        (rune >= 0xF900 && rune <= 0xFAFF) || // 兼容表意
        (rune >= 0x3040 && rune <= 0x30FF) || // 日文假名
        (rune >= 0xAC00 && rune <= 0xD7AF)) {
      // 韩文
      return true;
    }
  }
  return false;
}

/// 一次输入事件的处理结果。
class SearchInputDecision {
  const SearchInputDecision({
    required this.issueQuery,
    this.query,
    this.hint,
    this.cancelInflight = false,
  });

  final bool issueQuery;
  final String? query;

  /// 提示文案（如「再输入一个字符」）。
  final String? hint;

  /// 需要在途请求被取消（L-05 取消路径）。
  final bool cancelInflight;
}

/// 处理一次输入：IME composing 中不发请求；未达最小长度不请求。
SearchInputDecision onSearchInput({required String text, String? composing}) {
  if (composing != null && composing.isNotEmpty) {
    return const SearchInputDecision(issueQuery: false, cancelInflight: true);
  }
  var trimmed = text.trim();
  if (trimmed.length > kSearchMaxQueryLength) {
    trimmed = trimmed.substring(0, kSearchMaxQueryLength);
  }
  if (trimmed.isEmpty) {
    return const SearchInputDecision(
      issueQuery: false,
      cancelInflight: true,
      hint: '输入城市名',
    );
  }
  final minLen = minQueryLength(trimmed);
  if (trimmed.length < minLen) {
    return SearchInputDecision(
      issueQuery: false,
      cancelInflight: true,
      hint: minLen == 2 ? '再输入一个字符' : '至少输入 $minLen 个字符',
    );
  }
  return SearchInputDecision(issueQuery: true, query: trimmed);
}
