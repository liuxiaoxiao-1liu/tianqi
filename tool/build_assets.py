#!/usr/bin/env python3
"""写实场景素材管线（场景 / 叠加层打包 + 配色表生成）。

素材的唯一可复现来源是 ``design/source/`` 里的母版，本脚本负责：

1. ``pack``   —— 母版 → ``assets/scenes/*.webp``（1280×?，q85）/ ``assets/overlays/*.webp``（1080×2340，q88）。
   缩到 1280 是因为整图只在 1272dp 宽的屏幕上按 cover ×1.06 绘制：再高的像素不会被显示，
   白白多占 1.9MB 包体（E-01 ≤ 25MB/ABI 的余量就是从这来的）。
2. ``palette`` —— 重新采样 ``assets/`` 里的成品，生成 ``lib/ui/scene/scene_palette.g.dart``：
   整图相对亮度 + 顶部文字区平均色。UI 用它决定文字用深墨还是白字（U-03），
   从而**不需要等图片解码完**才能定前景色（不会出现首帧文字颜色跳变）。
3. ``verify`` —— 素材/配色表/清单三者是否一致；CI 里由 ``flutter test`` 的
   ``test/ui/scene_assets_test.dart`` 覆盖同样的断言。

用法::

    python3 tool/build_assets.py pack      # 母版 → assets/
    python3 tool/build_assets.py palette   # assets/ → 配色表
    python3 tool/build_assets.py all
    python3 tool/build_assets.py verify

依赖：Pillow ≥ 10（带 WebP 支持）。母版缺失时 ``pack`` 会跳过而不是覆盖已有成品。
"""

from __future__ import annotations

import argparse
import glob
import io
import math
import os
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, "design", "source")
ASSETS = os.path.join(ROOT, "assets")
PALETTE_DART = os.path.join(ROOT, "lib", "ui", "scene", "scene_palette.g.dart")

# 与 lib/ui/u05_budget.dart 保持一致（改动请两边同步，测试会核对尺寸）。
SCENE_WIDTH = 1280
SCENE_QUALITY = 85
OVERLAY_WIDTH = 1080
OVERLAY_QUALITY = 88

# 顶部文字区占整图高度的比例：0 ← → 0.42（u05_budget.kSceneInkBandFraction）。
INK_BAND_FRACTION = 0.42


def _warn(msg: str) -> None:
    print(f"  ! {msg}", file=sys.stderr)


def _open_any(path: str) -> Image.Image:
    return Image.open(path).convert("RGB")


def _rel_luminance(rgb: tuple[float, float, float]) -> float:
    """WCAG 2.1 相对亮度（与 lib/ui/theme/u03_contrast.dart 同一公式）。"""

    def lin(c: float) -> float:
        c /= 255.0
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4

    r, g, b = (lin(c) for c in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def _contrast(a: float, b: float) -> float:
    hi, lo = (a, b) if a > b else (b, a)
    return (hi + 0.05) / (lo + 0.05)


WHITE_L = 1.0
INK_L = _rel_luminance((0x1A, 0x1A, 0x1A))


def _band_color(im: Image.Image) -> tuple[tuple[float, float, float], float]:
    """顶部文字区的平均颜色与相对亮度。"""
    w, h = im.size
    band = im.crop((0, 0, w, max(1, int(round(h * INK_BAND_FRACTION)))))
    small = band.resize((48, max(1, int(round(48 * band.height / band.width)))))
    px = list(small.getdata())
    n = len(px)
    r = sum(p[0] for p in px) / n
    g = sum(p[1] for p in px) / n
    b = sum(p[2] for p in px) / n
    return (r, g, b), _rel_luminance((r, g, b))


def _night_dim(rgb: tuple[float, float, float]) -> tuple[float, float, float]:
    """与 ScenePainter 的夜间压暗一致：0xFF3B4A6A @ 0.78 相乘。"""
    m = (0x3B, 0x4A, 0x6A)
    a = 0.78
    return tuple(c * (1 - a) + c * (m[i] / 255.0) * a for i, c in enumerate(rgb))


def pack() -> int:
    missing = 0
    for kind, width, quality in (
        ("scenes", SCENE_WIDTH, SCENE_QUALITY),
        ("overlays", OVERLAY_WIDTH, OVERLAY_QUALITY),
    ):
        src = sorted(glob.glob(os.path.join(SOURCE, kind, "*")))
        if not src:
            _warn(f"design/source/{kind}/ 没有母版，跳过打包")
            missing += 1
            continue
        out_dir = os.path.join(ASSETS, kind)
        os.makedirs(out_dir, exist_ok=True)
        for path in src:
            ext = os.path.splitext(path)[1].lower()
            if ext not in (".png", ".webp", ".jpg", ".jpeg"):
                continue
            name = os.path.splitext(os.path.basename(path))[0] + ".webp"
            im = _open_any(path)
            if im.width > width:
                h = round(im.height * width / im.width)
                im = im.resize((width, h), Image.LANCZOS)
            buf = io.BytesIO()
            im.save(buf, "WEBP", quality=quality, method=6)
            data = buf.getvalue()
            target = os.path.join(out_dir, name)
            with open(target, "wb") as f:
                f.write(data)
            print(f"  {kind}/{name:28s} {im.width}×{im.height} {len(data) / 1024:6.0f}KB")
    return 0 if missing == 0 else 1


def _dart_color(rgb: tuple[float, float, float]) -> str:
    r, g, b = (max(0, min(255, round(c))) for c in rgb)
    return f"Color(0xFF{r:02X}{g:02X}{b:02X})"


def palette() -> int:
    entries: list[str] = []
    for path in sorted(glob.glob(os.path.join(ASSETS, "scenes", "*.webp"))):
        im = _open_any(path)
        band, band_l = _band_color(im)
        night = _night_dim(band)
        night_l = _rel_luminance(night)
        rel = os.path.relpath(path, ROOT).replace(os.sep, "/")
        w_ratio = _contrast(WHITE_L, band_l)
        i_ratio = _contrast(INK_L, band_l)
        wn_ratio = _contrast(WHITE_L, night_l)
        entries.append(
            "  '{rel}': ArtPalette(\n"
            "    width: {w}, height: {h}, inkBand: {c},\n"
            "    inkBandNight: {cn},\n"
            "    dayWhiteContrast: {dw:.2f}, dayInkContrast: {di:.2f},"
            " nightWhiteContrast: {nw:.2f},\n"
            "  ),".format(
                rel=rel,
                w=im.width,
                h=im.height,
                c=_dart_color(band),
                cn=_dart_color(night),
                dw=w_ratio,
                di=i_ratio,
                nw=wn_ratio,
            )
        )
        print(
            f"  {rel:44s} band=#{round(band[0]):02X}{round(band[1]):02X}{round(band[2]):02X}"
            f" 白 {w_ratio:4.2f} 墨 {i_ratio:4.2f}  夜间白 {wn_ratio:4.2f}"
        )

    body = "\n".join(entries)
    content = f'''// GENERATED by tool/build_assets.py palette — 请勿手改。
// 素材配色表：整图顶部文字区（0–{int(INK_BAND_FRACTION * 100)}%）的平均色，供 U-03 决定前景明暗。
// 有了这张表，前景色在**解码之前**就能定下来，首帧不会出现「白字 → 黑字」跳变。
import '../material.dart';

/// 单张场景素材的配色事实。
class ArtPalette {{
  const ArtPalette({{
    required this.width,
    required this.height,
    required this.inkBand,
    required this.inkBandNight,
    required this.dayWhiteContrast,
    required this.dayInkContrast,
    required this.nightWhiteContrast,
  }});

  final int width;
  final int height;

  /// 顶部文字区平均色（白天口径，素材原样）。
  final Color inkBand;

  /// 同一区域经过夜间压暗后的颜色（只对「没有夜景素材、靠压暗」的章节有意义）。
  final Color inkBandNight;

  /// 白字 / 深墨在该区域上的对比度（生成时算好，便于评审与测试断言）。
  final double dayWhiteContrast;
  final double dayInkContrast;
  final double nightWhiteContrast;
}}

/// 路径 → 配色。缺条目时界面退回渐变估算（不会崩）。
const Map<String, ArtPalette> kArtPalette = <String, ArtPalette>{{
{body}
}};
'''
    os.makedirs(os.path.dirname(PALETTE_DART), exist_ok=True)
    with open(PALETTE_DART, "w", encoding="utf-8") as f:
        f.write(content)
    print(f"  → {os.path.relpath(PALETTE_DART, ROOT)}  ({len(entries)} 条)")
    return 0


DECLARED = {
    "assets/scenes/01_clear_day.webp",
    "assets/scenes/02_clear_night.webp",
    "assets/scenes/03_cloudy.webp",
    "assets/scenes/04_rain.webp",
    "assets/scenes/05_snow.webp",
    "assets/scenes/06_fog.webp",
    "assets/scenes/07_thunder_night.webp",
    "assets/scenes/08_rain_night.webp",
    "assets/scenes/09_snow_night.webp",
    "assets/scenes/10_fog_night.webp",
    "assets/overlays/01_rain.webp",
    "assets/overlays/02_snow.webp",
    "assets/overlays/03_fog.webp",
    "assets/overlays/04_lightning_bolt.webp",
}


def verify() -> int:
    bad = 0
    for rel in sorted(DECLARED):
        path = os.path.join(ROOT, rel)
        if not os.path.exists(path):
            _warn(f"缺素材 {rel}")
            bad += 1
    text = open(PALETTE_DART, encoding="utf-8").read() if os.path.exists(PALETTE_DART) else ""
    for rel in sorted(DECLARED):
        if rel.endswith(".webp") and "/scenes/" in rel and f"'{rel}'" not in text:
            _warn(f"配色表缺 {rel}（跑 palette）")
            bad += 1
    if not bad:
        print("  素材 / 配色表一致")
    return 0 if bad == 0 else 1


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("action", choices=["pack", "palette", "all", "verify"])
    args = ap.parse_args()
    if args.action in ("pack", "all"):
        pack()
    if args.action in ("palette", "all"):
        palette()
    if args.action in ("verify", "all"):
        return verify()
    return 0


if __name__ == "__main__":
    sys.exit(main())
