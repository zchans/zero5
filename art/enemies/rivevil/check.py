#!/usr/bin/env python3
"""Check Rivevil against measured RMZ3 enemy norms and the project's own rules.

The norms are percentiles from ../norms.json. No original art is read here.
"""
import json
from pathlib import Path

import numpy as np
from PIL import Image

import anim
import draw  # also puts the shared kit on the path
import kit
import norms

HERE = Path(__file__).resolve().parent
D = json.loads((HERE / "rivevil.json").read_text())
fails = []


def ok(name, cond, note):
    print(("PASS " if cond else "FAIL ") + f"{name}: {note}")
    if not cond:
        fails.append(name)


def cells(meta):
    im = Image.open(HERE / meta["file"])
    a, pal = np.array(im), np.array(im.getpalette()[:48]).reshape(-1, 3)
    w, h = meta["cell"]
    return [a[y:y + h, x:x + w] for y in range(0, a.shape[0], h) for x in range(0, a.shape[1], w)], pal


frames, pal = cells(D["sheet"])
frames = frames[:len(D["frames"])]
M = D["motions"]
ok("colours", len(set(np.concatenate([np.unique(f) for f in frames])) - {0}) <= 15, "at most 15 plus transparent")
norms.judge(frames, pal, {n: [f for f, _ in M[n]["seq"]] for n in ("walk", "idle", "vent")}, ok)
kit.Canvas.trace = True
shown = [len(kit.visible_parts(draw.frame(**anim.FR[i]))) for i in anim.walk + anim.idle]
kit.Canvas.trace = False
ok("parts", min(shown) >= 30, f"{min(shown)}..{max(shown)} parts show in every standing and walking frame")
# feet: three pads down on every walk frame, sliding back 3 px while the body goes on 3 px
step = D["spec"]["walk_px_per_tick"] * M["walk"]["seq"][0][1]
skate = down = 0
for i in range(6):
    a, b = anim.FR[anim.walk[i]], anim.FR[anim.walk[(i + 1) % 6]]
    for side in ("near", "far"):
        for p, q in zip(a[side], b[side]):
            down += p[1] == 0
            if p[1] == 0 and q[1] == 0:
                skate = max(skate, abs(q[0] - p[0] - step))
ok("feet", skate == 0 and down == 18, f"slip {skate} px, {down / 6:.0f} feet down per frame, body {step:g} px per frame")
tops = [np.nonzero(frames[f].any(1))[0][0] for f, _ in M["walk"]["seq"]]
ok("bob", max(tops) - min(tops) == 1, f"walk bob {max(tops) - min(tops)} px")

ticks = {k: sum(t for _, t in v["seq"]) for k, v in M.items()}
wind_ram = sum(t for _, t in M["ram"]["seq"][:2])
ok("telegraph", 18 <= ticks["charge"] <= 30 and 18 <= wind_ram <= 30, f"rivet {ticks['charge']}, ram {wind_ram} ticks, GDD asks 18..30")

# replay the real jump (x += vx, y += vy, then gravity) against the volley
S = D["spec"]
fire, t = [], 0
for f, d in M["volley"]["seq"]:
    if D["frames"][f].get("flash"):
        fire.append(t)
    t += d
muz = [D["frames"][f]["muzzle"] for f, _ in M["volley"]["seq"] if D["frames"][f].get("flash")]
RW, RH = S["rivet_box"]


def hits(gap, jump_at, vx):
    """Player 15x30 starts gap px in front of the muzzle. Returns rivets that connect."""
    out, x, y, vy, air = 0, -gap, 0., 0., False
    live = []
    for k in range(200):
        if k == jump_at:
            air, vy = True, -5.
        if air:
            x += vx; y += vy; vy += .25
            if y >= 0:
                y, air = 0., False
        live += [[0., muz[i][1]] for i, f0 in enumerate(fire) if f0 == k]
        for r in list(live):
            r[0] -= S["rivet_px_per_tick"]
            if abs(r[0] - x) < (RW + 15) / 2 and y > r[1] - RH / 2 and y - 30 < r[1] + RH / 2:
                out += 1; live.remove(r)
    return out


# With 90 ticks of mercy invulnerability any contact is one hit, so 0 is the bar.
span = range(S["ram_range"] + 1, S["sight"]["x"] + 1)   # every centre distance where it chooses to fire
safe = {v: [d for d in span if any(hits(d + muz[0][0], j, v) == 0 for j in range(60))] for v in (0, 2)}
ok("dodge", not safe[0] and len(safe[2]) == len(span),
   f"from {span[0]}..{span[-1]} px a forward jump clears all three at {len(safe[2])}/{len(span)} distances, a jump on the spot at {len(safe[0])}")

x, _, w, _ = S["boxes"]["ram"]
tip = min(D["frames"][f]["muzzle"][0] for f, _ in M["ram"]["seq"][2:4])
ok("ram reach", -x + 7.5 >= S["ram_range"] and abs(x - tip) <= 4, f"box reaches {-x + 7.5} px with the player's half width, chosen inside {S['ram_range']}, drawn tip {-tip}")

vent = ticks["vent"] * S["vent_loops"]
third = 18 + 24 + 4                                    # FeelTuning.SABER_ATTACKS
ok("punish", vent >= third + 8 and (2 + 2 + 3) * S["armor"]["core"] >= S["hp"],
   f"vent {vent} ticks, third slash lands at {third}, full combo on the core deals {(2 + 2 + 3) * 2} of {S['hp']} hp")
print("INFO motion ticks", ticks, "volley fires at", fire, "muzzle", muz[0])
print("RESULT", "failures=" + str(len(fails)), *fails)
raise SystemExit(bool(fails))
