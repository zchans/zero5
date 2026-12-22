"""Shared pixel kit for original enemies. Rules and workflow: SPRITE_GUIDE.md.

A Canvas is a buffer of palette indices. Parts are painted back to front, each
with its own outline and bevel, the way a GBA metasprite stacks OBJ parts.
"""
import math

import numpy as np
from PIL import Image



def setup(w, h, px, py):
    """Size of the working canvas and the ground origin on it. Call before importing W, H, X or Y."""
    global W, H, PX, PY, X, Y
    W, H, PX, PY = w, h, px, py
    yy, xx = np.mgrid[0:H, 0:W]
    X, Y = xx - PX + .5, yy - PY + .5


setup(120, 88, 72, 64)
LIGHT = np.array([-.30, -.80, .52])         # from above, slightly in front
LIGHT = LIGHT / np.linalg.norm(LIGHT)


def near(p):
    """Up, down, left, right neighbours of a mask."""
    q = np.pad(p, 1)
    return q[:-2, 1:-1], q[2:, 1:-1], q[1:-1, :-2], q[1:-1, 2:]


class Canvas:
    trace = False                            # keep every part as its own layer, for figures.py

    def __init__(self, lift=None):
        self.a = np.zeros((H, W), np.uint8)
        self.lift = lift or {}               # outline index -> its one-step-lighter tone
        self.layers, self.outlines = [], []
        self.flash = self.muzzle = None

    def begin(self):
        """Whatever is painted from here to the next begin() is one part."""
        if self.trace:
            self.layers.append(np.zeros_like(self.a))
            self.outlines.append(np.zeros(self.a.shape, bool))

    def fill(self, mask, idx):
        self.a[mask] = idx if np.isscalar(idx) else idx[mask]
        if self.layers:
            self.layers[-1][mask] = self.a[mask]
            self.outlines[-1][mask] = False

    def part(self, mask, idx, outline=None, bevel=None, blunt=False):
        """One part: outline outside it, bevel (light top, dark bottom) inside it.

        The bevel is what keeps neighbours apart: wherever two parts meet, the
        lower one's light edge sits against the upper one's dark edge. blunt cuts
        rows under 3 px off the top and bottom, so round ends do not look like drips.
        """
        self.begin()
        up, down, left, right = near(mask)
        if mask.sum() > 20:                  # drop one-pixel nubs, keep clusters clean
            mask = mask & (left | right) & (up | down)
            up, down, left, right = near(mask)
        if blunt:
            for _ in range(2):
                run = left & right
                run = run | np.roll(run, 1, 1) | np.roll(run, -1, 1)
                mask = mask & (run | (up & down))
                up, down, left, right = near(mask)
        if outline is not None:
            ring = (up | down | left | right) & ~mask
            wide = ring | mask
            _, _, wl, wr = near(wide)
            ring &= wl | wr | left | right      # no lone outline pixel sticking out
            self.fill(ring, outline)
            lit = ring & (down | (right & ~up))   # top and front edges catch the light
            self.fill(lit, self.lift.get(outline, outline))
            if self.layers:
                self.outlines[-1][ring] = True
        self.fill(mask, idx)
        if bevel:
            hi, lo = bevel
            if lo is not None:
                self.fill(mask & ~down, lo)
            if hi is not None:
                self.fill(mask & ~up, hi)

    def px(self, x, y, idx):
        x, y = int(math.floor(x)) + PX, int(math.floor(y)) + PY
        if 0 <= x < W and 0 <= y < H:
            self.a[y, x] = idx
            if self.layers:
                self.layers[-1][y, x] = idx

    def stamp(self, x, y, rows, key, own=False):
        """Hand-placed pixels. own makes them a part of their own, such as a foot."""
        if own:
            self.begin()
        for j, row in enumerate(rows):
            for i, c in enumerate(row):
                if c in key:
                    self.px(x + i, y + j, key[c])


def ramp(n, cuts, tones):
    """Quantise light n into flat tones. No dithering, no gradients."""
    out = np.full(n.shape, tones[0], np.uint8)
    for c, t in zip(cuts, tones[1:]):
        out[n > c] = t
    return out


def local(cx, cy, deg):
    """Coordinates in a frame rotated by deg around (cx, cy)."""
    t = math.radians(deg)
    dx, dy = X - cx, Y - cy
    return dx * math.cos(t) - dy * math.sin(t), dx * math.sin(t) + dy * math.cos(t)


def lit(nx, ny, nz, deg=0):
    """Light on a normal given in a rotated part. The light itself never turns."""
    k = np.sqrt(nx ** 2 + ny ** 2 + nz ** 2)
    t = math.radians(deg)
    wx, wy = nx * math.cos(t) + ny * math.sin(t), -nx * math.sin(t) + ny * math.cos(t)
    return (wx * LIGHT[0] + wy * LIGHT[1] + nz * LIGHT[2]) / np.maximum(k, 1e-6)


def ball(cx, cy, rx, ry):
    nx, ny = (X - cx) / rx, (Y - cy) / ry
    f = nx ** 2 + ny ** 2
    return f <= 1, lit(nx, ny, np.sqrt(np.clip(1 - f, 0, 1)))


def limb(x0, y0, x1, y1, r0, r1, flat=False):
    """Capsule, or with flat a cylinder cut square at both ends. Returns mask, light, length."""
    dx, dy = x1 - x0, y1 - y0
    L = max(math.hypot(dx, dy), 1e-6)
    raw = ((X - x0) * dx + (Y - y0) * dy) / L ** 2
    s = np.clip(raw, 0, 1)
    ex, ey = X - (x0 + s * dx), Y - (y0 + s * dy)
    r = r0 + (r1 - r0) * s
    d = np.hypot(ex, ey)
    m = d <= r
    if flat:
        m &= (raw >= 0) & (raw <= 1)
    return m, lit(ex / r, ey / r, np.sqrt(np.clip(1 - (d / r) ** 2, 0, 1))), s * L


def poly(*pts):
    """Filled polygon, for blades, fins and flat armour facets."""
    m = np.zeros((H, W), bool)
    for (x0, y0), (x1, y1) in zip(pts, pts[1:] + pts[:1]):
        if y0 != y1:
            m ^= ((Y > min(y0, y1)) & (Y <= max(y0, y1))) & (X > x0 + (Y - y0) * (x1 - x0) / (y1 - y0))
    return m


def knee(hx, hy, ax, ay, a, b, side):
    """Middle joint of a two-bone leg. side picks which way it points."""
    dx, dy = ax - hx, ay - hy
    d = min(max(math.hypot(dx, dy), abs(a - b) + .05), a + b - .05)
    q = math.acos(max(-1, min(1, (a * a + d * d - b * b) / (2 * a * d))))
    base = math.atan2(dy, dx)
    k = [(hx + a * math.cos(base + s * q), hy + a * math.sin(base + s * q)) for s in (1, -1)]
    return max(k, key=lambda p: p[0] * side)


def pack(canvases, cols):
    """Trim all frames to one shared cell. Returns sheet, cell size, origin."""
    occ = np.any([c.a > 0 for c in canvases], axis=0)
    assert not (occ[[0, -1]].any() or occ[:, [0, -1]].any()), "a frame touches the canvas edge"
    ys, xs = np.nonzero(occ)
    x0, x1, y0, y1 = xs.min() - 1, xs.max() + 2, ys.min() - 1, ys.max() + 2
    w, h = (int(np.ceil((x1 - x0) / 8) * 8), int(np.ceil((y1 - y0) / 8) * 8))
    rows = -(-len(canvases) // cols)
    sheet = np.zeros((rows * h, cols * w), np.uint8)
    for i, c in enumerate(canvases):
        a = np.pad(c.a, ((0, 32), (0, 32)))[y0:y0 + h, x0:x0 + w]
        sheet[i // cols * h:i // cols * h + h, i % cols * w:i % cols * w + w] = a
    return sheet, [w, h], [int(PX - x0), int(PY - y0)]


def save(sheet, path, palette, **kw):
    im = Image.fromarray(sheet, "P")
    im.putpalette([v for c in palette for v in c])
    im.save(path, optimize=True, bits=4, **kw)


def rgba(idx, palette):
    pal = np.array([p + (255,) for p in palette], np.uint8)
    pal[0] = 0
    return pal[idx]


def visible_parts(c, least=4):
    """Layers of a traced canvas that still show at least a few pixels in the finished frame."""
    top = np.full(c.a.shape, -1)
    for i, layer in enumerate(c.layers):
        top[layer > 0] = i
    return [i for i in range(len(c.layers)) if (top == i).sum() >= least]
