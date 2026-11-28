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

from PIL import Image, ImageDraw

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


# 天体的**人工标定**位置（归一化坐标）。
#
# 为什么不用自动检测：三种算法都试过，都不靠谱，记录在案免得重犯——
#
# 1. **取最亮像素**：晴夜里月亮峰值只有 233/255，满天星里有更亮的单点，
#    会锁到一颗星上；晴昼最亮处是横跨 48% 宽的地平线霞光，不是太阳。
# 2. **亮度分位重心**：晴昼的重心落在云的暗部（实测该点亮度仅 116/255），
#    画出的光晕被云挡住，等于没画。
# 3. **连通域 + 面积判据**（原始分辨率 + 6 次膨胀补弯月缺口）：
#    月亮能找对（0.543, 0.274，59×56 的块），但晴昼会误判到左边缘的云，
#    而且纯 Python 膨胀要跑 47 秒——对一条构建命令来说太慢。
#
# 最后选了最土但最靠谱的办法：**看图填表**。填之前用
# `python3 tool/build_assets.py glowcheck` 把标定位置画到图上核对。
#
# 只填**真的存在天体**的素材。晴昼这张是日落暖光、没有太阳，就不填——
# 凭空造一个太阳比不画更糟。
GLOW_POINTS: dict[str, tuple[float, float, float]] = {
    # 晴夜：弯月，实测在 1280×2773 的 (695, 760) 附近，是画面里唯一的天体。
    "assets/scenes/02_clear_night.webp": (0.543, 0.274, 0.86),
}


def _glow_point(path: str) -> tuple[float, float, float] | None:
    """取某张素材的天体位置（来自 [GLOW_POINTS] 人工标定）。"""
    rel = os.path.relpath(path, ROOT).replace(os.sep, "/")
    return GLOW_POINTS.get(rel)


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
        glow = _glow_point(path)
        glow_x, glow_y, glow_s = glow if glow else (-1.0, -1.0, 0.0)
        w_ratio = _contrast(WHITE_L, band_l)
        i_ratio = _contrast(INK_L, band_l)
        wn_ratio = _contrast(WHITE_L, night_l)
        entries.append(
            "  '{rel}': ArtPalette(\n"
            "    width: {w}, height: {h}, inkBand: {c},\n"
            "    inkBandNight: {cn},\n"
            "    dayWhiteContrast: {dw:.2f}, dayInkContrast: {di:.2f},"
            " nightWhiteContrast: {nw:.2f},\n"
            "    glowX: {gx:.4f}, glowY: {gy:.4f}, glowStrength: {gs:.4f},\n"
            "  ),".format(
                rel=rel,
                w=im.width,
                h=im.height,
                c=_dart_color(band),
                cn=_dart_color(night),
                dw=w_ratio,
                di=i_ratio,
                nw=wn_ratio,
                gx=glow_x,
                gy=glow_y,
                gs=glow_s,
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
    this.glowX = -1,
    this.glowY = -1,
    this.glowStrength = 0,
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

  /// 图片里最亮高光的**归一化**坐标（0..1）与强度（0..1）。
  ///
  /// `glowX < 0` 表示这张图没有像样的高光（阴雨/雾天）。用途是晴天的日晕
  /// 与晴夜的月晕；只在 `SceneChapter.clear` 上生效——雨夜的高光往往是街灯，
  /// 画成月晕会很假（实测 08_rain_night 的高光在 y=0.96，就是地面反光）。
  final double glowX;
  final double glowY;
  final double glowStrength;

  /// 是否有可用的高光点。
  bool get hasGlow => glowX >= 0 && glowStrength > 0;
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
    "assets/scenes/11_cloudy_night.webp",
    "assets/scenes/12_thunder_day.webp",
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
    bad += _check_seams()
    if not bad:
        print("  素材 / 配色表一致，无延展接缝")
    return 0 if bad == 0 else 1


def _check_seams(threshold: float = 1.5) -> int:
    """延展接缝检测：只看「平坦延展区」上沿那一步的亮度跳变。

    来历（2026-11-28）：两张新素材的底部延展曾用「取底部 120 行平均色」，
    那 120 行里含成排的房屋灯光，平均后被拉亮到 lum≈37，而真正末行只有
    lum≈23 —— 延展区比它上面更亮，交接处一条水平亮带；随后又在第 2370
    行硬切过屋顶。两个问题在整图缩略图上都看不出来，必须裁出接缝放大。

    三个实现要点，前两个都写错过、断言因此形同摆设（实测漏掉旧 bug）：
    1. 「平坦」要用**每通道横向 std** 再对通道平均。直接用
       `a.std(axis=(1,2))` 会把 R/G/B 之间的色差算进去：纯色延展行的
       横向差异是 0，但三通道均值不同就有 std≈4.5，平坦区永远认不出来。
    2. 不能对整张图测「相邻行亮度跳变」：雨丝、雪、天际线本身就有
       6~13 的正常跳变，那样 8 张好图全判失败。
    3. 跳变要在**边界附近开窗**测，不能在整段平坦区里取最大：平坦区
       内部的渐变是正常的，只有上沿那一步才是接缝。

    实测区分度：修正后的两张为 0.24 / 0.16，旧做法为 10.21。
    """
    import numpy as np
    from PIL import Image

    bad = 0
    for rel in sorted(DECLARED):
        if not (rel.endswith(".webp") and "/scenes/" in rel):
            continue
        path = os.path.join(ROOT, rel)
        if not os.path.exists(path):
            continue
        a = np.asarray(Image.open(path).convert("RGB"), dtype=np.float32)
        h = a.shape[0]
        row_std = a.std(axis=1).mean(axis=1)      # 每通道横向 std → 对通道平均
        flat = row_std < 2.0
        y = h - 1
        while y >= 0 and flat[y]:
            y -= 1
        flat_len = h - 1 - y
        if flat_len < h * 0.03:                   # 无延展区（原生满幅素材）
            continue
        boundary = y + 1
        if boundary <= 0:
            continue
        row_lum = a.mean(axis=(1, 2))
        d1 = np.abs(np.diff(row_lum))
        lo, hi = max(0, boundary - 8), min(len(d1), boundary + 3)
        jump = float(d1[lo:hi].max())
        if jump > threshold:
            _warn(
                f"{rel} 延展接缝跳变 {jump:.2f} > {threshold}"
                f"（平坦区自 y={boundary} 起，占 {flat_len / h * 100:.0f}%）"
            )
            bad += 1
    return bad


def skydrift() -> int:
    """把天空平移的地平线标定位置画成横线，输出到 /tmp 供肉眼核对。

    自动检测地平线在这个项目里失败了三次（光晕两次、地平线一次）：
    逐行横向标准差、亮度梯度、天际线检测都被雨丝/雾带/远景楼群骗过。
    所以这里不假装能自动算，只负责「把标定值画出来，让人一眼看对不对」。
    """
    from PIL import Image, ImageDraw

    import re as _re

    src = os.path.join(ROOT, "lib/ui/scene/scene_sky_drift.dart")
    text = open(src, encoding="utf-8").read()
    body = text[text.index("kSkyDriftHorizon"):]
    body = body[body.index("{"):body.index("};")]
    points = _re.findall(r"'(assets/scenes/[^']+)'\s*:\s*([0-9.]+)", body)
    if not points:
        _warn("没读到 kSkyDriftHorizon 标定表")
        return 1

    for rel, frac in points:
        path = os.path.join(ROOT, rel)
        if not os.path.exists(path):
            _warn(f"缺素材 {rel}")
            continue
        im = Image.open(path).convert("RGB")
        w, h = im.size
        im = im.resize((w // 4, h // 4), Image.LANCZOS)
        W, H = im.size
        d = ImageDraw.Draw(im)
        y = int(H * float(frac))
        d.line([(0, y), (W, y)], fill=(255, 0, 0), width=3)
        d.text((6, max(0, y - 14)), f"horizon={frac}", fill=(255, 0, 0))
        out = f"/tmp/skydrift-{os.path.basename(rel)}.png"
        im.save(out)
        print(f"  {rel}  horizon={frac}  → {out}")
    return 0


def glowcheck() -> int:
    """把 GLOW_POINTS 的标定位置画成十字，输出到 /tmp 供肉眼核对。

    这就是替代「自动检测」的那一步：机器找不可靠，就让人一眼确认。
    用法：python3 tool/build_assets.py glowcheck && open /tmp/glowcheck-*.png
    """
    if not GLOW_POINTS:
        print("  GLOW_POINTS 为空：目前没有素材标定天体位置")
        return 0
    for rel, (gx, gy, _s) in sorted(GLOW_POINTS.items()):
        path = os.path.join(ROOT, rel)
        if not os.path.exists(path):
            _warn(f"标定了但素材不存在：{rel}")
            continue
        im = _open_any(path).convert("RGB")
        w, h = im.size
        draw = ImageDraw.Draw(im)
        cx, cy = int(w * gx), int(h * gy)
        r = 70
        draw.line([(cx - r, cy), (cx + r, cy)], fill=(255, 60, 60), width=4)
        draw.line([(cx, cy - r), (cx, cy + r)], fill=(255, 60, 60), width=4)
        draw.ellipse(
            [cx - r * 2, cy - r * 2, cx + r * 2, cy + r * 2],
            outline=(255, 60, 60),
            width=3,
        )
        out = "/tmp/glowcheck-" + os.path.basename(rel).replace(".webp", ".png")
        im.save(out)
        print(f"  {rel}  →  {out}  (标定 {gx:.3f},{gy:.3f})")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("action", choices=["pack", "palette", "all", "verify", "glowcheck", "skydrift"])
    args = ap.parse_args()
    if args.action in ("pack", "all"):
        pack()
    if args.action in ("palette", "all"):
        palette()
    if args.action == "glowcheck":
        return glowcheck()
    if args.action == "skydrift":
        return skydrift()
    if args.action in ("verify", "all"):
        return verify()
    return 0


if __name__ == "__main__":
    sys.exit(main())
