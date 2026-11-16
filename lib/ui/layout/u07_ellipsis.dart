// U-07 长文本省略
// 规格：中文按字符截断、英文按词截断、数字+单位不可拆、统一用「…」；单字符超宽也要有输出。
import 'dart:math' as math;

/// 省略号（统一中文省略号，不用 "..."）。
const String kEllipsis = '…';

/// U-07 的输出：截断后的文本 + 是否发生截断。
class EllipsisResult {
  const EllipsisResult({required this.text, required this.truncated});

  final String text;
  final bool truncated;
}

/// 一个不可再拆的文本单元及其估算宽度。
class _Atom {
  const _Atom(this.text, this.width);

  final String text;
  final double width;
}

/// U-07 纯函数：按可用宽度截断文本并补「…」。
///
/// [charWidth] 是 CJK 全角字符的单字宽度（一般取字号）；
/// [latinCharWidth] 是拉丁字符的近似平均宽度（一般取字号 × 0.55）；
/// emoji 按宽度的 1.5 倍计。
EllipsisResult ellipsizeText(
  String text, {
  required double maxWidth,
  double charWidth = 14,
  double latinCharWidth = 7,
  double emojiWidthFactor = 1.5,
}) {
  if (text.isEmpty) {
    return const EllipsisResult(text: '', truncated: false);
  }
  final cjkWidth = math.max(charWidth, 1.0);
  final latinWidth = math.max(latinCharWidth, 0.5);
  final atoms = _atomize(text, cjkWidth, latinWidth, emojiWidthFactor);

  var total = 0.0;
  for (final atom in atoms) {
    total += atom.width;
  }
  if (total <= maxWidth) {
    return EllipsisResult(text: text, truncated: false);
  }
  if (maxWidth <= 0) {
    return const EllipsisResult(text: '', truncated: true);
  }

  // 预留一个省略号的宽度。
  final budget = maxWidth - cjkWidth;
  if (budget <= 0) {
    return const EllipsisResult(text: kEllipsis, truncated: true);
  }

  final buffer = StringBuffer();
  var used = 0.0;
  for (final atom in atoms) {
    if (used + atom.width > budget) break;
    buffer.write(atom.text);
    used += atom.width;
  }
  final kept = buffer.toString().trimRight();
  if (kept.isEmpty) {
    return const EllipsisResult(text: kEllipsis, truncated: true);
  }
  return EllipsisResult(text: '$kept$kEllipsis', truncated: true);
}

/// 便捷入口：只要文本。
String ellipsizeToWidth(
  String text, {
  required double maxWidth,
  double charWidth = 14,
  double latinCharWidth = 7,
}) => ellipsizeText(
  text,
  maxWidth: maxWidth,
  charWidth: charWidth,
  latinCharWidth: latinCharWidth,
).text;

List<_Atom> _atomize(
  String text,
  double cjkWidth,
  double latinWidth,
  double emojiFactor,
) {
  final atoms = <_Atom>[];
  final buffer = StringBuffer();
  var bufferWidth = 0.0;

  void flushWord() {
    if (buffer.isEmpty) return;
    var word = buffer.toString();
    var width = bufferWidth;
    buffer.clear();
    bufferWidth = 0;

    // 数字与单位跨空格也不可拆：「12 km/h」保持整体。
    if (atoms.isNotEmpty && _isUnitToken(word) && _isNumeric(atoms.last.text)) {
      final prev = atoms.removeLast();
      word = '${prev.text} $word';
      width = prev.width + latinWidth + width;
    }
    atoms.add(_Atom(word, width));
  }

  for (final rune in text.runes) {
    final ch = String.fromCharCode(rune);
    if (_isSpace(rune)) {
      flushWord();
      atoms.add(_Atom(' ', latinWidth));
      continue;
    }
    if (_isCjkRune(rune)) {
      flushWord();
      // 中文标点按半角宽更自然。
      final punctuation = _isCjkPunctuation(rune);
      atoms.add(_Atom(ch, punctuation ? cjkWidth * 0.9 : cjkWidth));
      continue;
    }
    if (_isEmojiRune(rune)) {
      flushWord();
      atoms.add(_Atom(ch, cjkWidth * emojiFactor));
      continue;
    }
    buffer.write(ch);
    bufferWidth += latinWidth;
  }
  flushWord();
  return atoms;
}

bool _isSpace(int rune) => rune == 0x20 || rune == 0x09 || rune == 0x0A;

bool _isCjkRune(int rune) =>
    (rune >= 0x4E00 && rune <= 0x9FFF) ||
    (rune >= 0x3400 && rune <= 0x4DBF) ||
    (rune >= 0xF900 && rune <= 0xFAFF) ||
    (rune >= 0x3040 && rune <= 0x30FF) ||
    (rune >= 0xAC00 && rune <= 0xD7AF);

bool _isCjkPunctuation(int rune) =>
    (rune >= 0x3000 && rune <= 0x303F) || (rune >= 0xFF00 && rune <= 0xFF65);

bool _isEmojiRune(int rune) =>
    (rune >= 0x1F300 && rune <= 0x1FAFF) || (rune >= 0x2600 && rune <= 0x27BF);

bool _isNumeric(String token) => RegExp(r'^-?\d+(?:\.\d+)?$').hasMatch(token);

/// 常见单位 token（与 T-06 输出保持一致）。
bool _isUnitToken(String token) => const <String>{
  'km/h',
  'm/s',
  'mph',
  'kn',
  'mm',
  'cm',
  'km',
  'hPa',
  'inHg',
  'mmHg',
  '°C',
  '°F',
  'μg/m³',
  'mg/m³',
  '%',
}.contains(token);
