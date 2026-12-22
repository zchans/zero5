#!/usr/bin/env python3
"""Check the Ferric Gharial art: boss norms, feet, reach against the fight's boxes, and motion lengths.

The rules of the fight itself are checked by check_fight.js. No original art is read here.
"""
import json
import re
from pathlib import Path

import anim
import draw
import kit
import norms
import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
D = json.loads((HERE / "gharial.json").read_text())
FIGHT = (HERE / "fight.js").read_text()
fails = []


def ok(name, cond, note):
    print(("PASS " if cond else "FAIL ") + f"{name}: {note}")
    if not cond:
        fails.append(name)


def cells(meta, count):
    im = Image.open(HERE / meta["file"])
    a, pal = np.array(im), np.array(im.getpalette()[:48]).reshape(-1, 3)
    w, h = meta["cell"]
    return [a[y:y + h, x:x + w] for y in range(0, a.shape[0], h) for x in range(0, a.shape[1], w)][:count], pal


B = D["boss"]
frames, pal = cells(B, len(B["names"]))
ox, oy = B["origin"]
M = {k: v[1] for k, v in B["motions"].items()}
ok("colours", len(set(np.concatenate([np.unique(f) for f in frames])) - {0}) <= 15, "at most 15 plus transparent")
norms.judge(frames, pal, {n: [f for f, _ in M[n]] for n in ("walk", "dash")}, ok, boss=True)
kit.Canvas.trace = True
shown = [len(kit.visible_parts(draw.frame(**anim.FR[i]))) for i in anim.walk + anim.idle]
kit.Canvas.trace = False
ok("parts", min(shown) >= 40, f"{min(shown)}..{max(shown)} parts show in every standing and walking frame")
low = {n: int(np.nonzero(f.any(1))[0].max()) - oy + 1 for n, f in zip(B["names"], frames)}
ok("floor", all(v <= 2 for v in low.values()), f"deepest pixel {max(low.values())} px under the floor line ({max(low, key=low.get)})")
used = {f for seq in M.values() for f, _ in seq}
ok("frames used", used == set(range(len(frames))), f"{len(used)} of {len(frames)} frames play somewhere, missing {[B['names'][i] for i in set(range(len(frames))) - used]}")
slip = down = 0
for i in range(6):
    a, b = anim.FR[anim.walk[i]], anim.FR[anim.walk[(i + 1) % 6]]
    for side in ("near", "far"):
        down += a[side][1] == 0
        if a[side][1] == 0 and b[side][1] == 0:
            slip = max(slip, abs(b[side][0] - a[side][0] - 4))
ok("feet", slip == 0 and down >= 6, f"slip {slip} px at 4 px a frame")


def ticks(m):
    return sum(t for _, t in M[m])


T = {k: int(v) for k, v in re.findall(r"(\w+): (\d+)", FIGHT[FIGHT.index("const T = {"):FIGHT.index("const LEVEL")])}
want = {"bite": 24, "hook": 22, "flip": T["wind"], "stuck": T["stuck"], "yank": T["yank"], "reel": T["rest"], "parried": T["parried"],
        "chomp": T["chomp"] + T["snap"], "roar": T["roar"], "leap": T["leap"], "lock": T["lock"], "weak": T["weak"], "down": T["down"], "rewind": T["rewind"]}
off = {k: (ticks(k), v) for k, v in want.items() if ticks(k) != v}
ok("lengths", not off, f"{len(want)} motions last exactly as long as their state, off: {off}")
snout = int(re.search(r"SNOUT = (\d+)", FIGHT).group(1))
bite = [float(v) for v in re.search(r"BITE_BOX = \[([^\]]+)\]", FIGHT).group(1).split(",")]
for n in ("dash0", "dash1", "dash2"):
    f = frames[B["names"].index(n)]
    xs = np.nonzero(f.any(0))[0] - ox
    ys = np.nonzero(f[:, :ox + int(bite[0] + bite[2])].any(1))[0] - oy
    ok("bite box " + n, xs.min() <= bite[0] and ys.min() <= bite[1] and abs(-xs.min() - snout) <= 4,
       f"box starts {bite[0]:.0f}, {bite[1]:.0f}. The drawing starts {xs.min()}, {ys.min()}, so it never bites past the art")
poles = {k: norms.LUM @ np.array(v[1]) for k, v in D["poles"].items()}
ok("dark lamps", poles["dead"] < .8 * min(v for k, v in poles.items() if k != "dead"), f"lamp brightness {({k: round(float(v)) for k, v in poles.items()})}, so off reads without hue")
print("INFO size", max(np.ptp(np.nonzero(f.any(0))[0]) + 1 for f in frames), "px at most, idle", int(np.ptp(np.nonzero(frames[0].any(0))[0])) + 1, "x", int(np.ptp(np.nonzero(frames[0].any(1))[0])) + 1, "area", int((frames[0] > 0).sum()))
print(f"RESULT failures={len(fails)}")
raise SystemExit(bool(fails))
