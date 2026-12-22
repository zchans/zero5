#!/usr/bin/env python3
"""Build the Rivevil sheet, effect sheet and motion data. Needs numpy and Pillow.

    python3 art/enemies/rivevil/build.py
"""
import base64
import io
import json
from pathlib import Path

import anim
import backdrop
import draw
import figures
import kit

OUT = Path(__file__).resolve().parent
COLS = 7

# Behaviour numbers. Boxes are [x, y, w, h] from the ground origin, facing left.
SPEC = {
    "hp": 12, "contact_damage": 2, "rivet_damage": 2, "ram_damage": 4,
    "walk_px_per_tick": .5, "patrol_px": 48,
    "sight": {"x": 125, "y": 23}, "ram_range": 66,
    "rivet_px_per_tick": 2.5, "rivet_box": [10, 6], "rivet_stuck_ticks": 45,
    "vent_loops": 4, "cooldown": 60, "alert_ticks": 10,
    "armor": {"shell": .5, "head": 1, "core": 2},
    "boxes": {"body": [-24, -28, 48, 28], "head": [-26, -28, 14, 15], "shell": [-2, -34, 28, 20],
              "core": [-10, -30, 34, 20], "ram": [-60, -22, 36, 10]},
}


def main():
    frames = anim.render()
    sheet, cell, origin = kit.pack(frames, COLS)
    kit.save(sheet, OUT / "sheet.png", draw.PALETTE, transparency=0)
    fx = (draw.rivets() + [draw.spark(i) for i in range(3)] + [draw.muzzle(i) for i in range(2)]
          + [draw.steam(i) for i in range(5)] + [draw.blast(i) for i in range(5)] + draw.wreck())
    fsheet, fcell, forigin = kit.pack(fx, 8)
    kit.save(fsheet, OUT / "fx.png", draw.PALETTE, transparency=0)
    kit.save(backdrop.render(), OUT / "backdrop.png", backdrop.PAL)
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
                         "wreck": [[i, 1] for i in range(20, 25)]}},
        "spec": SPEC,
    }
    text = json.dumps(data, ensure_ascii=False, indent=1)
    (OUT / "rivevil.json").write_text(text + "\n")
    b64 = {k: base64.b64encode((OUT / f).read_bytes()).decode() for k, f in
           (("sheet", "sheet.png"), ("fx", "fx.png"), ("bg", "backdrop.png"))}
    raw = io.BytesIO()
    parts, count = figures.exploded(figures.traced())
    parts.save(raw, "PNG", optimize=True)
    b64["parts"] = base64.b64encode(raw.getvalue()).decode()
    page = (OUT / "demo.template.html").read_text()
    page = page.replace("/*DATA*/0", json.dumps(data, ensure_ascii=False)).replace("/*IMAGES*/0", json.dumps(b64)).replace("{{PARTS}}", str(count))
    (OUT / "demo.html").write_text(page)
    print(f"frames={len(frames)} cell={cell} origin={origin} fx={len(fx)} fxcell={fcell}")


if __name__ == "__main__":
    main()
