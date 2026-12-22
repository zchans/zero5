#!/usr/bin/env python3
"""Build the Rivevil sheet, effect sheet and motion data. Needs numpy and Pillow.

    python3 art/enemies/rivevil/build.py
"""
import base64
import json
from pathlib import Path

import numpy as np
from PIL import Image

import anim
import backdrop
import draw

OUT = Path(__file__).resolve().parent
COLS = 7

# Behaviour numbers. Boxes are [x, y, w, h] from the ground origin, facing left.
SPEC = {
    "hp": 12, "contact_damage": 2, "rivet_damage": 2, "ram_damage": 4,
    "walk_px_per_tick": .5, "patrol_px": 48,
    "sight": {"x": 125, "y": 23}, "ram_range": 56,
    "rivet_px_per_tick": 2.5, "rivet_box": [10, 6], "rivet_stuck_ticks": 45,
    "vent_loops": 4, "cooldown": 60, "alert_ticks": 10,
    "armor": {"shell": .5, "head": 1, "core": 2},
    "boxes": {"body": [-20, -26, 40, 26], "head": [-21, -24, 14, 15], "shell": [-5, -32, 26, 19], "core": [-12, -28, 31, 19], "ram": [-52, -18, 32, 10]},
}


def pack(canvases, cols):
    """Trim every frame to one shared cell, return sheet, cell size, origin."""
    occ = np.any([c.a > 0 for c in canvases], axis=0)
    ys, xs = np.nonzero(occ)
    x0, x1, y0, y1 = xs.min() - 1, xs.max() + 2, ys.min() - 1, ys.max() + 2
    w, h = (int(np.ceil((x1 - x0) / 8) * 8), int(np.ceil((y1 - y0) / 8) * 8))
    rows = -(-len(canvases) // cols)
    sheet = np.zeros((rows * h, cols * w), np.uint8)
    for i, c in enumerate(canvases):
        a = np.pad(c.a, ((0, 32), (0, 32)))[y0:y0 + h, x0:x0 + w]
        sheet[i // cols * h:i // cols * h + h, i % cols * w:i % cols * w + w] = a
    return sheet, [w, h], [int(draw.PX - x0), int(draw.PY - y0)]


def save(sheet, name, palette=draw.PALETTE, **kw):
    im = Image.fromarray(sheet, "P")
    im.putpalette([v for c in palette for v in c])
    im.save(OUT / name, optimize=True, bits=4, **kw)


def main():
    frames = anim.render()
    assert not any(c.a[[0, -1]].any() or c.a[:, [0, -1]].any() for c in frames), "frame clipped"
    sheet, cell, origin = pack(frames, COLS)
    save(sheet, "sheet.png", transparency=0)
    fx = (draw.rivets() + [draw.spark(i) for i in range(3)] + [draw.muzzle(i) for i in range(2)]
          + [draw.steam(i) for i in range(5)] + [draw.blast(i) for i in range(5)] + draw.wreck())
    fsheet, fcell, forigin = pack(fx, 8)
    save(fsheet, "fx.png", transparency=0)
    save(backdrop.render(), "backdrop.png", backdrop.PAL)
    data = {
        "schema": "zero5-original-enemy/v1", "id": "rivevil", "facing": "left", "tick_hz": 60,
        "sheet": {"file": "sheet.png", "cell": cell, "origin": origin, "columns": COLS},
        "frames": [{"name": n, "muzzle": list(c.muzzle), **({"flash": True} if c.flash else {})}
                   for n, c in zip(anim.NAMES, frames)],
        "motions": anim.MOTIONS,
        "fx": {"file": "fx.png", "cell": fcell, "origin": forigin, "columns": 8,
               "clips": {"rivet": [[0, 3], [1, 3]], "stuck": [[2, 15], [3, 15], [4, 15]],
                         "spark": [[5, 2], [6, 2], [7, 2]], "muzzle": [[8, 2], [9, 3]],
                         "steam": [[i, 4] for i in range(10, 15)], "blast": [[i, 3] for i in range(15, 20)],
                         "wreck": [[20, 1], [21, 1], [22, 1]]}},
        "spec": SPEC,
    }
    text = json.dumps(data, ensure_ascii=False, indent=1)
    (OUT / "rivevil.json").write_text(text + "\n")
    b64 = {k: base64.b64encode((OUT / f).read_bytes()).decode() for k, f in
           (("sheet", "sheet.png"), ("fx", "fx.png"), ("bg", "backdrop.png"))}
    page = (OUT / "demo.template.html").read_text()
    page = page.replace("/*DATA*/0", json.dumps(data, ensure_ascii=False)).replace("/*IMAGES*/0", json.dumps(b64))
    (OUT / "demo.html").write_text(page)
    print(f"frames={len(frames)} cell={cell} origin={origin} fx={len(fx)} fxcell={fcell}")


if __name__ == "__main__":
    main()
