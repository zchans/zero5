#!/usr/bin/env python3
"""Measure how RMZ3 enemies are drawn and timed, and hold new enemies to it.

    python3 -B art/enemies/norms.py        # re-measure, rewrite norms.json

Re-measuring needs the local snapshot (tools/restore_project.py). Only totals and
percentiles are stored. New enemies import judge() and never read original art.
"""
import json
from collections import Counter
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
SOURCE = HERE.parents[1] / "prototype/assets_local/rmz3_world/actors/static/enemy"
LUM = np.array([.299, .587, .114])


def patches(a):
    """Sizes of 4-connected single-colour patches. a holds colour ids, 0 is empty."""
    seen, out = a == 0, []
    for y, x in zip(*np.nonzero(a)):
        if seen[y, x]:
            continue
        seen[y, x], todo, n = True, [(y, x)], 0
        while todo:
            i, j = todo.pop()
            n += 1
            for p, q in ((i + 1, j), (i - 1, j), (i, j + 1), (i, j - 1)):
                if 0 <= p < a.shape[0] and 0 <= q < a.shape[1] and not seen[p, q] and a[p, q] == a[i, j]:
                    seen[p, q] = True
                    todo.append((p, q))
        out.append(n)
    return out


def drawing(frames, palette):
    """Average drawing measures over one enemy. frames: index arrays, 0 transparent."""
    lum = np.array(palette, float)[:, :3] @ LUM
    used = sorted(set(np.concatenate([np.unique(f) for f in frames])) - {0}, key=lambda i: lum[i])
    dark = np.isin(np.arange(len(lum)), used[:5])
    rows = []
    for f in frames:
        m = f > 0
        n = m.sum()
        if n < 150:                                         # shots and crumbs
            continue
        p = np.pad(m, 1)
        inner = m & p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:]
        edge, L = m & ~inner, lum[f]
        if inner.sum() < 60:
            continue
        ys, xs = np.nonzero(inner)
        v = L[inner]
        q, same = np.pad(f, 1), np.zeros_like(m)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                if dx or dy:
                    same |= q[1 + dy:q.shape[0] - 1 + dy, 1 + dx:q.shape[1] - 1 + dx] == f
        h, w = inner[:, 1:] & inner[:, :-1], inner[1:] & inner[:-1]
        step = np.abs(np.concatenate([(L[:, 1:] - L[:, :-1])[h], (L[1:] - L[:-1])[w]]))
        change = np.concatenate([(f[:, 1:] != f[:, :-1])[h], (f[1:] != f[:-1])[w]])
        rows.append((L[edge].mean() / L[inner].mean(), dark[f[edge]].mean(),
                     v[ys < np.median(ys)].mean() - v[ys >= np.median(ys)].mean(),
                     v[xs < np.median(xs)].mean() - v[xs >= np.median(xs)].mean(),
                     (m & ~same).sum() / n, change.mean(), (step > 45).mean(), max(patches(f)) / n))
    if not rows:
        return None
    return dict(zip(("edge_inner_lum", "edge_in_dark5", "top_minus_bottom", "front_minus_back", "isolated_px",
                     "colour_change", "hard_edge", "largest_flat"), map(float, np.mean(rows, 0))))


def motion(frames, seq):
    """Mean share of pixels that change between neighbouring frames of a loop."""
    r = []
    for a, b in zip(seq, seq[1:] + seq[:1]):
        u = (frames[a] > 0) | (frames[b] > 0)
        if u.any():
            r.append(((frames[a] != frames[b]) & u).sum() / u.sum())
    return float(np.mean(r))


def judge(frames, palette, loops, report):
    """report(name, passed, note) for every norm. loops: {name: frame list}."""
    ref = json.loads((HERE / "norms.json").read_text())["range"]
    got = drawing(frames, palette)
    for k, v in got.items():
        lo, hi = ref[k]
        report(k, lo <= v <= hi, f"{v:.3f} in reference {lo}..{hi}")
    lo, hi = ref["loop_change"]
    for k, seq in loops.items():
        v = motion(frames, seq)
        report("loop_change " + k, lo <= v <= hi, f"{v:.3f} in reference {lo}..{hi}")
    return got


# ------------------------------------------------------- reading the snapshot

def load(folder):
    from PIL import Image
    meta = json.loads((folder / "metasprite.json").read_text())["data"]
    seq = json.loads((folder / "sequence.json").read_text())["data"]
    im = Image.open(folder / "sheet.png")
    src, raw = np.array(im), im.getpalette()
    pal = np.array(raw).reshape(-1, 3)
    cols, frames = src.shape[1] // 8, []
    S = 160
    for rec in meta:
        f = np.zeros((S * 2, S * 2), np.uint8)
        for s in reversed(rec["subsprites"]):               # earlier entries sit in front
            w, h = s["size"]
            part = np.zeros((h, w), np.uint8)
            for n in range(w * h // 64):
                t = s["tileNum"] + n
                part[n * 8 // w * 8:, n * 8 % w:][:8, :8] = src[t // cols * 8:, t % cols * 8:][:8, :8]
            part = part[::-1] if s["yflip"] else part
            part = part[:, ::-1] if s["xflip"] else part
            at = f[S + s["y"]:S + s["y"] + h, S + s["x"]:S + s["x"] + w]
            at[part > 0] = part[part > 0]
        frames.append(f)
    return frames, pal, [[(e["frameIdx"], e["duration"]) for e in q] for q in seq]


def main():
    rows, change, colours, size = [], [], Counter(), []
    loop_n, loop_t, once_n, once_t = [], [], [], []
    for folder in sorted(SOURCE.iterdir()):
        if not (folder / "sequence.json").exists():
            continue
        frames, pal, seqs = load(folder)
        d = drawing(frames, pal)
        colours[len(set(np.concatenate([np.unique(f) for f in frames])) - {0})] += 1
        if d:
            rows.append(d)
            ys, xs = np.nonzero(max(frames[:6], key=lambda f: (f > 0).sum()))
            size.append((int(np.ptp(xs)) + 1, int(np.ptp(ys)) + 1))
        for q in seqs:
            if len(q) < 3:
                continue
            body = q[:-1]                                   # last entry is the end marker, 254 loops
            if q[-1][1] == 254:
                loop_n.append(len(body)); loop_t += [t for _, t in body]
                change.append(motion(frames, [f for f, _ in body]))
            else:
                once_n.append(len(body)); once_t += [t for _, t in body]
    pct = lambda v: [round(float(x), 3) for x in np.percentile(v, (10, 90))]
    out = {
        "source": "RMZ3 static enemy tables, local snapshot. Aggregates only.",
        "enemies": sum(colours.values()), "colours_used": {str(k): v for k, v in sorted(colours.items())},
        "range": {k: pct([r[k] for r in rows]) for k in rows[0]} | {"loop_change": pct(change)},
        "median": {k: round(float(np.median([r[k] for r in rows])), 3) for k in rows[0]},
        "size_px_10_50_90": {"w": np.percentile([s[0] for s in size], (10, 50, 90)).round().tolist(),
                              "h": np.percentile([s[1] for s in size], (10, 50, 90)).round().tolist()},
        "loop_frames_10_50_90": np.percentile(loop_n, (10, 50, 90)).tolist(),
        "loop_ticks_10_50_90": np.percentile(loop_t, (10, 50, 90)).round(1).tolist(),
        "once_frames_10_50_90": np.percentile(once_n, (10, 50, 90)).tolist(),
        "once_ticks_10_50_90": np.percentile(once_t, (10, 50, 90)).round(1).tolist(),
        "once_ticks_up_to_4": round(float(np.mean(np.array(once_t) <= 4)), 3),
    }
    (HERE / "norms.json").write_text(json.dumps(out, ensure_ascii=False, indent=1) + "\n")
    print(json.dumps(out, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main()
