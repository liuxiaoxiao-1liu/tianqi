/// SHA-1（C-01 缓存键）。
///
/// 自己实现而不是引入 `crypto` 包：全工程只需要一个 40 字符摘要，
/// 少一个依赖就少一处升级风险（docs/01-架构与工程总览.md 依赖策略）。
library;

const int _mask = 0xFFFFFFFF;

int _rotl(int x, int n) {
  final v = (x & _mask);
  return (((v << n) | (v >> (32 - n))) & _mask);
}

/// 计算 [input] 的 SHA-1 十六进制小写摘要。
String sha1Hex(String input) {
  final bytes = _utf8Bytes(input);
  final bitLen = bytes.length * 8;
  final withPad = <int>[...bytes, 0x80];
  while (withPad.length % 64 != 56) {
    withPad.add(0);
  }
  // 追加 64 位大端长度。
  for (var i = 7; i >= 0; i--) {
    withPad.add((bitLen >> (i * 8)) & 0xFF);
  }

  var h0 = 0x67452301;
  var h1 = 0xEFCDAB89;
  var h2 = 0x98BADCFE;
  var h3 = 0x10325476;
  var h4 = 0xC3D2E1F0;

  final w = List<int>.filled(80, 0);
  for (var chunk = 0; chunk < withPad.length; chunk += 64) {
    for (var i = 0; i < 16; i++) {
      final j = chunk + i * 4;
      w[i] =
          ((withPad[j] << 24) |
              (withPad[j + 1] << 16) |
              (withPad[j + 2] << 8) |
              withPad[j + 3]) &
          _mask;
    }
    for (var i = 16; i < 80; i++) {
      w[i] = _rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
    }

    var a = h0;
    var b = h1;
    var c = h2;
    var d = h3;
    var e = h4;

    for (var i = 0; i < 80; i++) {
      int f;
      int k;
      if (i < 20) {
        f = (b & c) | ((~b & _mask) & d);
        k = 0x5A827999;
      } else if (i < 40) {
        f = b ^ c ^ d;
        k = 0x6ED9EBA1;
      } else if (i < 60) {
        f = (b & c) | (b & d) | (c & d);
        k = 0x8F1BBCDC;
      } else {
        f = b ^ c ^ d;
        k = 0xCA62C1D6;
      }
      final temp = (_rotl(a, 5) + f + e + k + w[i]) & _mask;
      e = d;
      d = c;
      c = _rotl(b, 30);
      b = a;
      a = temp;
    }

    h0 = (h0 + a) & _mask;
    h1 = (h1 + b) & _mask;
    h2 = (h2 + c) & _mask;
    h3 = (h3 + d) & _mask;
    h4 = (h4 + e) & _mask;
  }

  final out = StringBuffer();
  for (final h in [h0, h1, h2, h3, h4]) {
    out.write(h.toRadixString(16).padLeft(8, '0'));
  }
  return out.toString();
}

List<int> _utf8Bytes(String s) {
  final out = <int>[];
  for (final rune in s.runes) {
    if (rune <= 0x7F) {
      out.add(rune);
    } else if (rune <= 0x7FF) {
      out.add(0xC0 | (rune >> 6));
      out.add(0x80 | (rune & 0x3F));
    } else if (rune <= 0xFFFF) {
      out.add(0xE0 | (rune >> 12));
      out.add(0x80 | ((rune >> 6) & 0x3F));
      out.add(0x80 | (rune & 0x3F));
    } else {
      out.add(0xF0 | (rune >> 18));
      out.add(0x80 | ((rune >> 12) & 0x3F));
      out.add(0x80 | ((rune >> 6) & 0x3F));
      out.add(0x80 | (rune & 0x3F));
    }
  }
  return out;
}
