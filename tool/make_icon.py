#!/usr/bin/env python3
"""生成「晴岚天气」应用图标（P0-8）。

设计：晴空渐变 + 暖阳 + 两层山脊 + 一条岚气（雾带）——对应名字里的「晴」与「岚」。

产出（只在 Android 侧，仓库无 iOS 工程）：
  android/app/src/main/res/mipmap-{m,h,xh,xxh,xxxh}dpi/ic_launcher.png
  android/app/src/main/res/mipmap-{...}/ic_launcher_round.png

自适应图标（API 26+）的前景/背景是手写 VectorDrawable（矢量更省体积、任意密度清晰），
见 res/drawable/ic_launcher_foreground.xml 与 ic_launcher_background.xml，
本脚本只负责旧版 launcher 需要的位图兜底。

用法：python3 tool/make_icon.py
"""
from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "android/app/src/main/res"

# 画布按 108 单位设计（自适应图标前景的 viewport 尺寸），安全区 72 单位居中。
S = 108.0
DENSITIES = {
    "mdpi": 48,
    "hdpi": 72,
    "xhdpi": 96,
    "xxhdpi": 144,
    "xxxhdpi": 192,
}
SUPERSAMPLE = 8

SKY_TOP = (176, 219, 246)
SKY_BOTTOM = (255, 241, 214)
SUN = (255, 197, 92)
RIDGE_FAR = (176, 208, 220)
RIDGE_MID = (111, 169, 188)
RIDGE_NEAR = (47, 124, 140)


def _lerp(
    a: tuple[int, int, int], b: tuple[int, int, int], t: float
) -> tuple[int, int, int]:
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def draw_icon(size: int, *, round_mask: bool) -> Image.Image:
    px = size * SUPERSAMPLE
    img = Image.new("RGBA", (px, px), (0, 0, 0, 0))
    d = ImageDraw.Draw(img, "RGBA")

    def u(v: float) -> float:
        return v / S * px

    def poly(points: list[tuple[float, float]], color: tuple[int, int, int]) -> None:
        d.polygon([(u(x), u(y)) for x, y in points], fill=color)

    # 天空渐变（逐行填充，避免依赖 numpy）
    for y in range(px):
        d.line([(0, y), (px, y)], fill=_lerp(SKY_TOP, SKY_BOTTOM, y / max(px - 1, 1)))

    # 暖阳
    sun_r = u(10.5)
    sun_cx, sun_cy = u(69), u(37)
    d.ellipse(
        [sun_cx - sun_r, sun_cy - sun_r, sun_cx + sun_r, sun_cy + sun_r], fill=SUN
    )

    # 三层山脊：明度递减表达纵深与山间岚气（48px 下仍可辨）
    poly([(2, 93), (30, 62), (46, 77), (58, 60), (106, 93)], RIDGE_FAR)
    poly([(10, 96), (40, 68), (54, 82), (66, 63), (100, 96)], RIDGE_MID)
    poly([(18, 98), (46, 74), (58, 86), (70, 71), (96, 98)], RIDGE_NEAR)

    img = img.resize((size, size), Image.LANCZOS)

    if round_mask:
        mask = Image.new("L", (size * 4, size * 4), 0)
        ImageDraw.Draw(mask).ellipse([0, 0, size * 4 - 1, size * 4 - 1], fill=255)
        mask = mask.resize((size, size), Image.LANCZOS)
        img.putalpha(mask)

    return img


def main() -> None:
    written: list[str] = []
    for name, size in DENSITIES.items():
        out_dir = RES / f"mipmap-{name}"
        out_dir.mkdir(parents=True, exist_ok=True)
        square = draw_icon(size, round_mask=False)
        square.save(out_dir / "ic_launcher.png", optimize=True)
        rounded = draw_icon(size, round_mask=True)
        rounded.save(out_dir / "ic_launcher_round.png", optimize=True)
        written.append(f"mipmap-{name}/ic_launcher.png ({size}px)")
    print("已生成：")
    for w in written:
        print("  " + w)


if __name__ == "__main__":
    main()
