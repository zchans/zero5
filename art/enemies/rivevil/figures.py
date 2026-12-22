#!/usr/bin/env python3
"""Figures for ../SPRITE_GUIDE.md, all drawn from Rivevil's own code.

    python3 -B art/enemies/rivevil/figures.py
"""
from pathlib import Path

import numpy as np
from PIL import Image

import draw
import kit

OUT = Path(__file__).resolve().parents[1] / "guide"
BACK = (120, 128, 140, 255)
SCALE = 6
FLAT = np.array([0, 3, 3, 3, 3, 3, 8, 8, 8, 8, 11, 11, 11, 13, 14, 9])   # every tone -> its material


def save(im, name, scale=SCALE):
    bg = Image.new("RGBA", im.size, BACK)
    bg.alpha_composite(im)
    bg = bg.resize((im.width * scale, im.height * scale), Image.NEAREST).convert("RGB")
    bg.quantize(32, dither=Image.Dither.NONE).save(OUT / name, optimize=True)


def picture(idx):
    return Image.fromarray(kit.rgba(idx, draw.PALETTE), "RGBA")


def crop(a, pad=3):
    ys, xs = np.nonzero(a)
    return a[ys.min() - pad:ys.max() + 1 + pad, xs.min() - pad:xs.max() + 1 + pad]


def steps(c):
    """Silhouette, material blocks, light, outlines and detail."""
    final = c.a
    light = np.zeros_like(final)
    for layer, ring in zip(c.layers, c.outlines):
        light[(layer > 0) & ~ring] = layer[(layer > 0) & ~ring]
    blocks = FLAT[np.where(light > 0, light, final)]
    ys, xs = np.nonzero(final)
    box = np.s_[ys.min() - 3:ys.max() + 4, xs.min() - 3:xs.max() + 4]
    views = [v[box].astype(np.uint8) for v in (np.where(final > 0, 7, 0), blocks, light, final)]
    h, w = views[0].shape
    im = Image.new("RGBA", (w * 2, h * 2))
    for i, v in enumerate(views):
        im.alpha_composite(picture(v), (i % 2 * w, i // 2 * h))
    save(im, "steps.png")


def exploded(c):
    """Near-side parts pushed away from the body centre, painted in drawing order."""
    parts = kit.visible_parts(c)
    first = 9                                              # far legs are the first nine
    items = []
    for i in parts:
        if i < first:
            continue
        ys, xs = np.nonzero(c.layers[i])
        items.append([i, (xs.min() + xs.max()) / 2 - kit.PX, (ys.min() + ys.max()) / 2 - kit.PY, ys, xs])
    W, H = 200, 112
    im = np.zeros((H, W), np.uint8)
    for i, x, y, ys, xs in items:
        dx, dy = round((x + 4) * 1.45), round((y + 17) * 1.45)
        im[ys - kit.PY + 72 + dy, xs - kit.PX + 100 + dx] = c.layers[i][ys, xs]
    return picture(crop(im)), len(parts)


def traced():
    kit.Canvas.trace = True
    c = draw.frame()
    kit.Canvas.trace = False
    return c


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    c = traced()
    steps(c)
    im, n = exploded(c)
    save(im, "exploded.png")
    print(f"{n} parts show in the standing frame")
