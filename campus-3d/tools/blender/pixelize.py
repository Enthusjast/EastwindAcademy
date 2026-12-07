"""把 Blender 渲染结果量化到固定调色板 → 真·像素画观感。

用法:  python tools/blender/pixelize.py <in.png> <out.png> [--sat 1.18] [--contrast 1.05]

原理：像素画的灵魂是"有限颜色"。渲染的光照渐变逐像素吸附到
调色板（每个基色 + 亮/本色/影/深影 四级），渐变就塌缩成干净的
亮/暗两级色块，正是星露谷那种 flat shading。
"""
import sys

import numpy as np
from PIL import Image, ImageEnhance

BASE_HEX = [
    # 地面
    "79a94a", "6b9a42", "8cb85a", "d3b585", "e3cda2", "8a6a45",
    # 描边/玻璃/构件
    "f2e7c9", "e3d3b0", "4a6d7c", "7ea3ac", "3a565f", "7a5236",
    "9aa08e", "8d968c",
    # 屋顶
    "b8503a", "c9603f", "6b7a72", "83939c", "8a6a4f",
    "8e3d2c", "9c4630", "58655e", "6b7a83", "6f5440",
    # 墙面
    "ead8b2", "cf9257", "b96345", "b9bdb0", "e8e2d0",
    # 植被
    "4e7134", "5f8740", "77a04d", "6b4e33", "d4736b", "e0c060",
    # 天空（防止越界像素吸附到路面色）
    "8cbbf0",
]
FACTORS = (1.20, 1.00, 0.76, 0.56)


def build_palette():
    cols = []
    for h in BASE_HEX:
        rgb = np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.float32)
        for f in FACTORS:
            cols.append(np.clip(rgb * f, 0, 255))
    return np.stack(cols)


def pixelize(src, dst, sat=1.18, contrast=1.05):
    im = Image.open(src).convert("RGB")
    a = np.asarray(im).astype(np.float32)
    pal = build_palette()
    # 逐像素最近色（64k 像素 × ~140 色，秒级）
    d = ((a[:, :, None, :] - pal[None, None, :, :]) ** 2).sum(axis=-1)
    q = pal[np.argmin(d, axis=-1)].astype(np.uint8)
    out = Image.fromarray(q)
    if sat != 1.0:
        out = ImageEnhance.Color(out).enhance(sat)
    if contrast != 1.0:
        out = ImageEnhance.Contrast(out).enhance(contrast)
    out.save(dst)
    n = len(np.unique(np.asarray(out).reshape(-1, 3), axis=0))
    print("PIXELIZED", src, "->", dst, "colors:", n)


if __name__ == "__main__":
    args = sys.argv[1:]
    kw = {}
    while "--sat" in args:
        i = args.index("--sat"); kw["sat"] = float(args[i + 1]); del args[i:i + 2]
    while "--contrast" in args:
        i = args.index("--contrast"); kw["contrast"] = float(args[i + 1]); del args[i:i + 2]
    pixelize(args[0], args[1], **kw)
