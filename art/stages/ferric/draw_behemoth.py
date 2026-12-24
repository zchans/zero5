"""Scrap Behemoth, mini-boss of the Ferric scrap canyon. Original pixels drawn in code.

Usage: python3 -B art/stages/ferric/draw_behemoth.py [outdir]

Self-contained. The "heavy" rig numbers (frame, foot, body, motion order, tick
holds, version 2 JSON) are copied from tools/assets/spec.py and draw_common.py so
that nothing outside this file is needed. No image is read.

Coordinates are relative to the foot anchor, x forward (facing right), y down.
Outputs scrap-behemoth.png/.json (bare body plus per-cell armour anchors),
scrap-armor.png (4 x 24x24) and scrap-chunk.png (3 x 16x16).
"""

import json
import sys
from math import cos, pi, sin
from pathlib import Path

from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parents[3] / "prototype/assets/stages/ferric/actors"
FRAME, FOOT, BODY = (96, 72), (48, 69), (24, 30, 48, 40)


def rgb(s):
    return tuple(int(s[i : i + 2], 16) for i in (0, 2, 4)) + (255,)


# K outline / D R O L rust / a b c gunmetal / w chrome / P faded car paint
# t u v core / y Y headlight
BODY_PAL = {
    k: rgb(v)
    for k, v in zip(
        "KDROLabcwPtuvyY",
        "17101c 4a1c2c 82302a bc522a e58c42 342e46 5a566e 8e8a9e d6d0d4 3c6272 "
        "0e6a74 28c8b8 b4f8e4 f0a828 ffe488".split(),
        strict=True,
    )
}
FAR = str.maketrans("ROLbcwPuvyY", "DDRaabatuOy")

# Armour: brighter cool steel than anything on the body.
ARMOR_PAL = {
    k: rgb(v)
    for k, v in zip(
        "K12345ROq",
        "17101c 3e4466 5a6788 8494b2 b4c2d8 e8eef4 8a3a2c c8682e 3c6272".split(),
        strict=True,
    )
}


class Layer:
    """A part as a sparse pixel map; it is outlined when pasted."""

    def __init__(self):
        self.p = {}

    def px(self, x, y, c):
        self.p[(round(x), round(y))] = c

    def rect(self, x0, y0, x1, y1, c):
        for y in range(round(y0), round(y1) + 1):
            for x in range(round(x0), round(x1) + 1):
                self.p[(x, y)] = c

    def poly(self, c, *pts):
        pts = [(round(x), round(y)) for x, y in zip(pts[::2], pts[1::2])]
        edges = list(zip(pts, pts[1:] + pts[:1]))
        ys = [y for _, y in pts]
        for y in range(min(ys), max(ys) + 1):
            xs = []
            for (ax, ay), (bx, by) in edges:
                if ay != by and min(ay, by) <= y < max(ay, by):
                    xs.append(ax + (bx - ax) * (y - ay) / (by - ay))
            xs.sort()
            for l, r in zip(xs[::2], xs[1::2]):
                for x in range(int(l + 0.5), int(r + 0.5) + 1):
                    self.p[(x, y)] = c
        for u, v in edges:
            self.line(c, *u, *v)

    def line(self, c, x0, y0, x1, y1):
        n = max(1, round(max(abs(x1 - x0), abs(y1 - y0))))
        for i in range(n + 1):
            self.px(x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n, c)

    def disc(self, c, x, y, r):
        k = int(r) + 1
        for dy in range(-k, k + 1):
            for dx in range(-k, k + 1):
                if dx * dx + dy * dy <= r * r + r * 0.5:
                    self.px(x + dx, y + dy, c)

    def bar(self, c, x0, y0, x1, y1, r):
        n = max(1, round(max(abs(x1 - x0), abs(y1 - y0))))
        for i in range(n + 1):
            self.disc(c, round(x0 + (x1 - x0) * i / n), round(y0 + (y1 - y0) * i / n), r)

    def bevel(self, base, light, dark, depth=1):
        """Light from the upper left: lit top/left rim, shaded lower/right rim."""
        src = dict(self.p)
        for (x, y), c in src.items():
            if c != base:
                continue
            if any((x + i, y + i) not in src or (x, y + i) not in src for i in range(1, depth + 1)):
                self.p[(x, y)] = dark
            elif (x + 1, y) not in src:
                self.p[(x, y)] = dark
            elif (x, y - 1) not in src or (x - 1, y) not in src:
                self.p[(x, y)] = light

    def recolor(self, table):
        self.p = {k: c.translate(table) for k, c in self.p.items()}
        return self


class Canvas:
    def __init__(self, size, origin, pal):
        self.img = Image.new("RGBA", size)
        self.o, self.pal = origin, pal

    def px(self, x, y, c):
        x, y = self.o[0] + x, self.o[1] + y
        if 0 <= x < self.img.width and 0 <= y < self.img.height:
            self.img.putpixel((x, y), self.pal[c])

    def put(self, layer, outline=True, shift=None):
        pix = layer.p
        if shift:
            pix = {(x, y + shift(x)): c for (x, y), c in pix.items()}
        if outline:
            for x, y in pix:
                for i, j in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    if (x + i, y + j) not in pix:
                        self.px(x + i, y + j, "K")
        for (x, y), c in pix.items():
            self.px(x, y, c)


# ---------------------------------------------------------------- body parts
def leg(cv, hip, knee, foot, far=False, toe=0):
    """Piston leg: fat cylinder to the knee, chrome rod, wide crusher pad."""
    hx, hy = hip
    kx, ky = knee
    fx, fy = foot  # fy: lift of the sole, 0 = on the floor
    ax, ay = fx, fy - 7  # ankle

    def put(l):
        cv.put(l.recolor(FAR) if far else l)

    rod = Layer()
    rod.bar("c", kx, ky, ax, ay, 2)
    rod.bevel("c", "w", "b")
    put(rod)
    cyl = Layer()
    cyl.bar("R", hx, hy, kx, ky, 3)
    cyl.bevel("R", "O", "D", 2)
    cyl.line("D", (hx + kx) // 2 - 3, (hy + ky) // 2 + 1, (hx + kx) // 2 + 3, (hy + ky) // 2 - 1)
    put(cyl)
    cap = Layer()
    cap.disc("b", kx, ky, 2.6)
    cap.bevel("b", "c", "a")
    cap.px(kx - 1, ky - 1, "w")
    cap.px(kx, ky, "a")
    put(cap)
    pad = Layer()
    base = fy - 1
    pad.poly("b", ax - 3, base - 7, ax + 3, base - 7, fx + 6 + toe, base - 3,
             fx + 6 + toe, base, fx - 6, base, fx - 6, base - 3)
    pad.bevel("b", "c", "a")
    pad.line("y", fx - 4, base - 3, fx + 4 + toe, base - 3)
    for dx in (-3, 1, 5):
        pad.px(fx + dx + toe // 2, base, "a")
        pad.px(fx + dx + toe // 2, base - 1, "a")
    pad.px(fx - 4, base - 1, "w")
    put(pad)


def core(cv, x, y, level):
    """level 0 behind a grate, 1 pulse, 2 wide open and blazing, -1 dimmed."""
    r = 7 if level == 2 else 5
    ring = Layer()
    ring.disc("c", x, y, r)
    ring.bevel("c", "w", "b")
    cv.put(ring)
    glow = Layer()
    if level == 2:
        glow.disc("u", x, y, 5)
        glow.disc("v", x, y, 3)
        glow.rect(x - 1, y - 1, x, y, "w")
        glow.px(x + 3, y + 3, "t")
        glow.px(x - 3, y + 3, "t")
    else:
        glow.disc("t", x, y, 3)
        if level >= 0:
            glow.disc("u", x, y, 2 if level == 0 else 3)
            glow.disc("v", x - 1, y - 1, 1 if level else 0)
        else:
            glow.px(x - 1, y - 1, "u")
    cv.put(glow, outline=False)
    if level == 0:
        for dx in (-2, 2):
            for dy in range(-3, 4):
                cv.px(x + dx, y + dy, "a")
    if level == 2:  # shutters flung open, spill light on the block
        for dx, dy in ((-9, -3), (-9, 3), (9, -3), (9, 3), (-7, -7), (7, 7), (-7, 7)):
            cv.px(x + dx, y + dy, "v")
        for dx, dy in ((-10, 0), (10, 0), (0, -10)):
            cv.px(x + dx, y + dy, "u")
            cv.px(x + dx - (dx > 0) + (dx < 0), y + dy + (dy < 0), "v")


def torso(cv, t, dx, shift, level):
    """Crushed-car shell with an engine-block chest. shift(x) pitches it."""
    def put(l, outline=True):
        cv.put(Layer_moved(l, dx), outline, shift)

    # exhaust stacks on the rump
    for x, top in ((-19, -45), (-15, -42)):
        e = Layer()
        e.bar("b", x, -32, x - 3, top + 3, 1)
        e.bar("b", x - 3, top + 3, x - 6, top + 2, 1)
        e.bevel("b", "c", "a")
        e.px(x - 7, top + 2, "K")
        e.px(x - 3, top + 3, "O")
        put(e)
    # crumpled shell
    s = Layer()
    s.poly("R", -24, -19, -26, -27, -21, -35, -14, -33, -9, -39, 1, -37, 6, -39,
           12, -32, 12, -19, 7, -13, -4, -11, -13, -15, -20, -13)
    s.bevel("R", "O", "D", 2)
    # crumple creases: dark line with a lit lip below it
    for c in ((-25, -27, -18, -29), (-18, -29, -12, -26), (-22, -17, -15, -19), (-9, -37, -6, -31)):
        s.line("D", *c)
        s.line("O", c[0], c[1] + 1, c[2], c[3] + 1)
    s.line("L", -20, -34, -15, -32)
    s.line("L", -8, -38, -2, -37)
    put(s)
    # broken side window
    w = Layer()
    w.poly("a", -19, -30, -15, -33, -10, -32, -8, -26, -18, -25)
    w.line("P", -17, -29, -14, -32)
    w.line("c", -13, -27, -10, -30)
    w.px(-12, -27, "P")
    put(w)
    # scavenged door skin from another car
    d = Layer()
    d.poly("P", -22, -23, -10, -24, -9, -17, -13, -14, -21, -16)
    d.bevel("P", "c", "a")
    d.rect(-15, -21, -12, -21, "w")
    d.px(-12, -20, "a")
    d.px(-20, -21, "O")
    d.px(-19, -20, "R")
    d.px(-19, -19, "R")
    put(d)
    # engine block chest
    g = Layer()
    g.poly("b", -11, -29, -8, -31, 7, -31, 11, -28, 11, -16, 7, -12, -8, -12, -12, -16)
    g.bevel("b", "c", "a")
    for y in (-27, -15):
        g.line("a", -9, y, 8, y)
        g.line("c", -9, y + 1, 8, y + 1)
    for bx, by in ((-10, -29), (8, -29), (-10, -15), (8, -15)):
        g.px(bx, by, "w")
    put(g)
    # cylinder heads standing proud of the shoulder
    for i, x in enumerate((-6, 0, 6)):
        h = Layer()
        h.rect(x - 2, -37 + i, x + 1, -32 + i, "b")
        h.bevel("b", "c", "a")
        h.rect(x - 2, -39 + i, x + 1, -38 + i, "c")
        h.px(x - 2, -39 + i, "w")
        h.px(x - 1, -39 + i, "w")
        put(h)
    # hose from block to rump
    hose = Layer()
    hose.line("a", -7, -18, -12, -12)
    hose.line("a", -12, -12, -17, -14)
    put(hose)
    moved = Canvas.__new__(Canvas)
    moved.img, moved.o, moved.pal = cv.img, (cv.o[0], cv.o[1] + shift(2)), cv.pal
    core(moved, -4 + dx, -21, level)


def Layer_moved(l, dx):
    m = Layer()
    m.p = {(x + dx, y): c for (x, y), c in l.p.items()}
    return m


def head(cv, x, y, jaw=0, eye=1):
    """Car front: buckled hood, one headlight, radiator mouth, bumper jaw."""
    def put(l, outline=True):
        m = Layer()
        m.p = {(a + x, b + y): c for (a, b), c in l.p.items()}
        cv.put(m, outline)

    neck = Layer()
    neck.bar("a", -5, 0, 3, 1, 4)
    neck.line("b", -4, -3, -2, 4)
    neck.line("b", 0, -3, 2, 4)
    put(neck)
    mouth = Layer()
    mouth.poly("a", 2, 2, 18, 2, 19, 6 + jaw, 4, 8 + jaw)
    put(mouth)
    j = Layer()
    j.poly("c", 2, 7, 7, 8, 19, 7, 22, 6, 23, 9, 20, 12, 7, 12, 2, 10)
    j.bevel("c", "w", "b")
    j.line("b", 7, 10, 19, 10)
    j.rect(20, 8, 21, 9, "y")
    j.px(20, 8, "Y")
    j.px(5, 10, "a")
    # torn number plate
    j.rect(10, 9, 15, 11, "P")
    j.px(11, 10, "w")
    j.px(13, 10, "w")
    j.px(14, 10, "c")
    # jagged teeth
    for tx, h in ((7, 2), (11, 3), (15, 2), (19, 3)):
        j.rect(tx, 7 - h, tx, 7, "w")
        j.rect(tx + 1, 7 - h + 1, tx + 1, 7, "c")
    j.p = {(a, b + jaw): c for (a, b), c in j.p.items()}
    put(j)
    hinge = Layer()
    hinge.disc("b", 2, 7, 3)
    hinge.bevel("b", "c", "a")
    hinge.px(2, 7, "w")
    put(hinge)
    # upper fangs from the radiator
    f = Layer()
    for tx in (9, 13, 17):
        f.rect(tx, 3, tx, 4, "w")
        f.px(tx - 1, 3, "c")
    put(f, False)
    # snapped wing mirror, the beast's only "ear"
    m = Layer()
    m.line("b", 2, -8, -1, -12)
    m.line("b", 3, -8, 0, -12)
    m.poly("O", -5, -16, 0, -15, 1, -12, -4, -11)
    m.bevel("O", "L", "R")
    m.line("P", -3, -14, -2, -13)
    put(m)
    h = Layer()
    h.poly("O", -1, -7, 4, -10, 9, -8, 14, -10, 20, -6, 22, -2, 22, 2, 17, 3, 8, 2, 0, 4, -2, -1)
    h.bevel("O", "L", "R", 2)
    h.line("R", 4, -9, 7, -3)
    h.line("L", 5, -9, 8, -4)
    h.line("R", 0, -1, 6, -2)
    h.line("D", 1, 1, 6, 0)
    for a, b in ((1, -5), (1, 2), (6, 1)):
        h.px(a, b, "w")
    put(h)
    # grille slats on the nose
    gr = Layer()
    gr.rect(19, -2, 22, 2, "c")
    for b in (-1, 1):
        gr.line("a", 19, b, 22, b)
    gr.px(22, -2, "w")
    put(gr)
    lamp = Layer()
    lamp.disc("c", 13, -3, 4)
    lamp.bevel("c", "w", "b")
    put(lamp)
    glass = Layer()
    if eye == 1:
        glass.disc("y", 13, -3, 2.4)
        glass.disc("Y", 13, -4, 1.3)
        glass.px(12, -4, "w")
        glass.rect(14, -3, 14, -2, "K")
    elif eye == 2:  # charge glare
        glass.disc("Y", 13, -3, 2.4)
        glass.rect(13, -3, 14, -3, "w")
        glass.line("Y", 17, -3, 19, -3)
    else:  # squint / dizzy
        glass.disc("a", 13, -3, 2.4)
        glass.line("y", 11, -4, 15, -2)
        if eye < 0:
            glass.line("y", 11, -2, 15, -4)
    put(glass, False)
    brow = Layer()
    brow.poly("R", 7, -9, 14, -10, 20, -6, 18, -5, 14, -7, 8, -6)
    brow.bevel("R", "O", "D")
    put(brow)


def hatch(cv, a, kick, dx, shift, fire):
    """Trunk lid flips back and a scrap mortar rises out of the spine."""
    def put(l, outline=True):
        cv.put(Layer_moved(l, dx), outline, shift)

    if a <= 0:
        lid = Layer()
        lid.poly("O", -19, -37, -13, -39, -6, -38, -6, -36, -19, -34)
        lid.bevel("O", "L", "R")
        lid.line("D", -17, -36, -8, -37)
        lid.px(-18, -36, "w")
        put(lid)
        return
    # tube, leaning toward the target
    length = 6 + 12 * a - kick
    bx, by = -10, -34
    tx, ty = bx + length * 0.28, by - length
    t = Layer()
    t.bar("b", bx, by, tx, ty, 4)
    t.bevel("b", "c", "a", 2)
    t.line("a", bx - 4, by - length * 0.45, bx + 5, by - length * 0.45 + 1)
    t.line("y", bx - 3, by - length * 0.45 - 1, bx + 5, by - length * 0.45)
    put(t)
    mz = Layer()
    mz.poly("c", tx - 7, ty - 1, tx - 4, ty - 4, tx + 5, ty - 3, tx + 7, ty + 1, tx + 5, ty + 3, tx - 6, ty + 2)
    mz.bevel("c", "w", "b")
    mz.rect(tx - 3, ty - 2, tx + 3, ty - 1, "K")
    mz.px(tx + 4, ty - 1, "K")
    mz.line("y" if a > 0.6 else "a", tx - 2, ty - 1, tx + 2, ty - 1)
    put(mz)
    # loaded scrap peeking out before the shot
    if a >= 0.95 and not fire:
        sc = Layer()
        sc.poly("P", tx - 3, ty - 4, tx - 1, ty - 8, tx + 3, ty - 7, tx + 3, ty - 4)
        sc.bevel("P", "c", "a")
        sc.px(tx, ty - 6, "O")
        put(sc)
    if fire == 1:
        f = Layer()
        f.poly("y", tx - 4, ty - 4, tx - 8, ty - 10, tx - 2, ty - 8, tx, ty - 12, tx + 3, ty - 8,
               tx + 10, ty - 10, tx + 6, ty - 4)
        f.poly("Y", tx - 2, ty - 4, tx - 3, ty - 8, tx + 1, ty - 7, tx + 2, ty - 9, tx + 4, ty - 4)
        f.rect(tx, ty - 6, tx + 2, ty - 4, "w")
        put(f)
    if fire in (2, 3):
        big = 4 - fire
        for ox, oy, r in ((-6, -8, 2), (1, -10, 3), (7, -7, 2)):
            s = Layer()
            s.disc("c", tx + ox, ty + oy + 2 - (fire - 2) * 2, r - (fire - 2))
            s.bevel("c", "w", "b")
            put(s)
    # raised lid on its rear hinge
    ang = a * 1.95 + kick * 0.03
    hx, hy = -19, -35
    ux, uy = cos(ang), -sin(ang)
    nx, ny = sin(ang), cos(ang)

    def q(s, th):
        return (hx + ux * s + nx * th, hy + uy * s + ny * th)

    lid = Layer()
    lid.poly("O", *q(0, -1), *q(8, -3), *q(15, -1), *q(15, 1), *q(0, 2))
    lid.bevel("O", "L", "R")
    lid.line("D", *q(3, 0), *q(12, 0))
    lid.px(*q(13, -1), "w")
    put(lid)
    hg = Layer()
    hg.disc("b", hx, hy, 2)
    hg.px(hx, hy, "w")
    put(hg)


def scrap_tail(cv, dx, shift, swing):
    t = Layer()
    t.line("b", -25, -24, -29, -21 + swing)
    t.line("b", -29, -21 + swing, -29, -16 + swing)
    t.poly("c", -31, -16 + swing, -28, -16 + swing, -27, -13 + swing, -29, -11 + swing, -32, -13 + swing)
    t.bevel("c", "w", "b")
    t.px(-29, -13 + swing, "K")
    cv.put(Layer_moved(t, dx), True, shift)


# ---------------------------------------------------------------- poses
# feet: (x offset from rest, lift) for near-front, near-rear, far-front, far-rear
REST = {"nf": 10, "nr": -16, "ff": 16, "fr": -9}


def pose(action, i):
    p = dict(dx=0, front=0, rear=0, hx=0, hy=0, jaw=0, eye=1, core=0, a=0, kick=0, fire=0,
             nf=(0, 0), nr=(0, 0), ff=(0, 0), fr=(0, 0), tail=0, collapse=False,
             plates=[(0, 0)] * 4)
    if action == "idle":
        p.update(front=i, rear=i, hy=i, core=i, tail=i)
    elif action == "move":
        # diagonal walk: NF+FR swing, then NR+FF swing
        cyc = [(5, 0), (0, 0), (-5, 0), (0, -4)]
        for name, ph in (("nf", 0), ("fr", 0), ("nr", 2), ("ff", 2)):
            p[name] = cyc[(i + ph) % 4]
        bob = [1, -1, 1, -1][i]
        p.update(front=bob + (i == 0), rear=bob + (i == 2), hy=[1, 0, 2, -1][i], tail=[0, 1, 2, 1][i])
    elif action == "tell1":
        p.update(dx=[-1, -3, -4][i], front=[2, 4, 5][i], rear=[-1, -2, -3][i],
                 hx=[0, 0, 1][i], hy=[5, 9, 11][i], jaw=[0, 0, 1][i], eye=[1, 2, 2][i],
                 core=[0, 1, 1][i], tail=[-2, -5, -7][i])
        p["nr"] = [(-3, -4), (-9, 0), (-1, -5)][i]
        p["nf"] = [(1, 0), (2, 0), (2, 0)][i]
    elif action == "attack1":
        p.update(eye=2, core=1, jaw=[1, 3, 1][i], tail=[-5, -9, -3][i])
        if i == 0:  # spring off the hind legs, forelegs reaching
            p.update(dx=2, front=-9, rear=-1, hx=2, hy=-4,
                     nf=(10, -8), ff=(9, -12), nr=(-9, 0), fr=(-8, -2))
        elif i == 1:  # flight: hind legs trail, one forefoot strikes the floor
            p.update(dx=3, front=1, rear=-6, hx=3, hy=5,
                     nf=(8, 0), ff=(10, -5), nr=(-9, -9), fr=(-10, -12))
        else:  # ram lands, haunches swing under
            p.update(dx=2, front=5, rear=-3, hx=2, hy=8,
                     nf=(3, 0), ff=(2, 0), nr=(7, -5), fr=(6, -2))
    elif action == "tell2":
        p.update(a=[0.35, 0.7, 1.0][i], front=[0, 1, 2][i], rear=[1, 3, 4][i], hy=[-1, -2, -3][i],
                 jaw=[0, 1, 2][i], core=[0, 1, 1][i], nf=(i, 0), nr=(-i, 0), ff=(i, 0), fr=(-i, 0))
    elif action == "attack2":
        p.update(a=1.0, kick=[6, 4, 1][i], fire=[1, 2, 3][i], front=[-1, 0, 1][i], rear=[6, 5, 3][i],
                 dx=[-2, -1, 0][i], hy=[1, 0, -1][i], jaw=[3, 2, 1][i], core=1,
                 nf=(2, 0), nr=(-2, 0), ff=(2, 0), fr=(-2, 0))
    elif action == "stagger":
        p.update(collapse=True, dx=0, front=[11, 12, 9][i], rear=[-1, 0, 0][i], hx=[3, 3, 2][i],
                 hy=[15, 17, 12][i], jaw=[3, 4, 2][i], eye=-1 if i < 2 else 0, core=2,
                 tail=[-4, 2, 0][i])
    elif action == "hurt":
        p.update(dx=-3, front=-3, rear=2, hx=-2, hy=-5, jaw=3, eye=0, core=-1, tail=3,
                 nf=(2, -3), ff=(1, -2))
    return p


RAISE = 4  # ride height: the belly sits high enough to show the pistons


def pitch(p):
    """Vertical offset of a torso column: linear between rump (x=-18) and chest (x=8)."""
    def f(x):
        k = max(-0.25, min(1.25, (x + 18) / 26))
        return round(p["rear"] + (p["front"] - p["rear"]) * k) - RAISE

    return f


PLATE_REST = [(7, -32), (-6, -30), (-18, -30), (-19, -17)]


def anchors(action, i, p):
    s = pitch(p)
    pts = [[x + p["dx"], y + s(x)] for x, y in PLATE_REST]
    # the shoulder plate follows half of the head motion
    pts[0][0] += p["hx"] // 2
    pts[0][1] += (p["hy"] - p["front"]) // 3
    if p["a"]:  # rear-back plate rides the lid, front plate slides off the mortar
        a = p["a"]
        pts[2][0] += round(-6 * a)
        pts[2][1] += round(-12 * a)
        pts[1][0] += round(a)
        pts[1][1] += round(5 * a)
    if action == "stagger":  # armour springs apart around the core
        lift = [3, 4, 2][i]
        pts[0][0] += lift + 3
        pts[0][1] -= lift - 1
        pts[1][0] -= lift + 4
        pts[1][1] -= lift + 2
        pts[2][0] -= lift - 1
        pts[2][1] -= 2
    return [[FOOT[0] + x, FOOT[1] + y] for x, y in pts]


def draw(action, i):
    p = pose(action, i)
    cv = Canvas(FRAME, FOOT, BODY_PAL)
    dx, s = p["dx"], pitch(p)

    def legs(far):
        front, rear = ("ff", "fr") if far else ("nf", "nr")
        lift = -2 if far else 0
        # hind leg: reverse hock
        ox, oy = p[rear]
        fx = REST[rear] + ox
        hip = (fx + 1 + dx - ox // 2, -23 + s(-16) + lift)
        knee = (hip[0] + 4 + ox // 3, min(-11, (hip[1] + oy - 7) // 2 - 1))
        leg(cv, hip, knee, (fx, oy), far)
        ox, oy = p[front]
        fx = REST[front] + ox
        if p["collapse"]:
            fx = REST[front] + (6 if far else 9)
            knee = (fx - 9, -5 - (2 if far else 0))
            hip = (REST[front] - 4 + dx, -20 + s(6) + lift)
            leg(cv, hip, knee, (fx, 0), far)
        else:
            hip = (fx - 1 + dx - ox // 2, -20 + s(8) + lift)
            knee = (hip[0] - 3 + ox // 3, (hip[1] + oy - 7) // 2 - 1)
            leg(cv, hip, knee, (fx, oy), far, toe=1)

    legs(True)
    scrap_tail(cv, dx, s, p["tail"])
    torso(cv, p, dx, s, p["core"])
    hatch(cv, p["a"], p["kick"], dx, s, p["fire"])
    legs(False)
    # hip armature discs hide the near-leg roots
    for x, y, r in ((-17, -22, 4), (11, -19, 3)):
        h = Layer()
        ox = p["nr"][0] // 2 if x < 0 else p["nf"][0] // 2
        if x > 0 and p["collapse"]:
            continue
        cx, cy = x + 1 + dx + ox, y + s(x)
        h.disc("b", cx, cy, r)
        h.bevel("b", "c", "a")
        h.disc("a", cx, cy, 1)
        h.px(cx - 1, cy - 1, "w")
        cv.put(h)
    head(cv, 10 + dx + p["hx"], min(-29 + p["hy"], -13 - p["jaw"]), p["jaw"], p["eye"])
    if action == "tell1" and i:  # scraped grit behind the hind foot
        for x, y in ((-31, -1), (-34, -3), (-29, -4), (-37, -1), (-33, -7)):
            if i == 2 or y > -5:
                cv.px(x, y, "c")
                cv.px(x + 1, y, "b")
    if action == "stagger":
        for k in range(3):  # sparks circling the dazed head
            ang = k * 2 * pi / 3 + i * 0.9
            x, y = round(20 + 9 * cos(ang)) + dx, round(-31 + i + 3 * sin(ang))
            for a, b in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)):
                cv.px(x + a, y + b, "y" if (a or b) else "Y")
    if action == "hurt":
        for x, y in ((25, -44), (28, -40), (22, -47)):
            cv.px(x, y, "Y")
            cv.px(x + 1, y - 1, "Y")
            cv.px(x + 2, y - 2, "y")
    return cv, anchors(action, i, p)


# ---------------------------------------------------------------- death
def blast(cv, x, y, r):
    for c, k in (("R", 0), ("O", 2), ("Y", 4), ("w", 6)):
        if r - k > 0:
            l = Layer()
            l.disc(c, x, y, r - k)
            for j in range(8):
                a = j * pi / 4 + r
                l.disc(c, round(x + (r - k) * cos(a)), round(y + (r - k) * sin(a)), max(1, (r - k) // 3))
            cv.put(l, outline=(k == 0))


def debris(cv, kind, x, y):
    l = Layer()
    if kind == 0:  # wheel
        l.disc("b", x, y, 4)
        l.bevel("b", "c", "a")
        l.disc("c", x, y, 1.5)
    elif kind == 1:  # panel
        l.poly("R", x - 6, y - 2, x + 1, y - 5, x + 6, y, x - 2, y + 3)
        l.bevel("R", "O", "D")
    elif kind == 2:  # piston
        l.bar("c", x - 4, y + 2, x + 4, y - 2, 1)
        l.bevel("c", "w", "b")
        l.disc("R", x + 5, y - 3, 2)
    else:  # plate of faded paint
        l.poly("P", x - 4, y - 3, x + 4, y - 2, x + 2, y + 3, x - 5, y + 1)
        l.bevel("P", "c", "a")
    cv.put(l)


def death(i):
    base, pts = draw("hurt", 0)
    cv = Canvas(FRAME, FOOT, BODY_PAL)
    src = base.img
    if i == 0:  # core overload, still standing
        cv.img.paste(src, (0, 0), src)
        blast(cv, -1, -23, 9)
        for x, y, r in ((-18, -30, 5), (16, -25, 4)):
            blast(cv, x, y, r)
    elif i == 1:  # shell splits apart
        cuts = (((0, 0, 42, 0, 34, 30, 44, 71, 0, 71), (-8, -4)),
                ((43, 0, 62, 0, 52, 34, 35, 30), (0, -9)),
                ((63, 0, 95, 0, 95, 71, 56, 71, 62, 46, 53, 35), (8, -2)),
                ((35, 31, 52, 35, 61, 46, 55, 71, 45, 71), (0, 0)))
        for pts_, off in cuts:
            mask = Image.new("1", FRAME)
            ImageDraw.Draw(mask).polygon(list(pts_), 1)
            part = Image.new("RGBA", FRAME)
            part.paste(src, (0, 0), mask)
            part = part.crop((max(0, -off[0]), max(0, -off[1]), 96, 72))
            cv.img.alpha_composite(part, (max(0, off[0]), max(0, off[1])))
        blast(cv, -1, -25, 15)
        for k, x, y in ((0, -34, -40), (2, 28, -47), (1, -12, -52)):
            debris(cv, k, x, y)
    else:
        if i == 2:
            blast(cv, -2, -15, 9)
            items = ((0, -32, -23), (1, -16, -34), (2, 5, -41), (3, 24, -31), (1, 33, -12), (3, -36, -8),
                     (2, -20, -10), (0, 16, -8))
        else:
            items = ((0, -30, -5), (3, 30, -4), (2, 36, -5), (1, -37, -4))
        # heap with the dead head on top
        h = Layer()
        h.poly("R", -23, -1, -19, -8 - (i == 2) * 4, -10, -11 - (i == 2) * 6, -2, -9, 6, -14 - (i == 2) * 4,
               14, -8, 23, -1)
        h.bevel("R", "O", "D", 2)
        h.line("D", -16, -3, -6, -8)
        h.line("D", 2, -2, 9, -9)
        cv.put(h)
        for k, x, y in ((1, -13, -8), (2, -3, -5), (0, -18, -5), (3, -7, -11)):
            debris(cv, k, x, y)
        head(cv, -1, -16, 3, -1 if i == 2 else 0)
        for k, x, y in items:
            debris(cv, k, x, y)
        core_at = (-10, -17) if i == 2 else (-12, -5)
        core(cv, *core_at, -1)
        if i == 3:
            for x, y, r in ((-4, -22, 2), (-1, -28, 3), (-5, -35, 2)):
                s = Layer()
                s.disc("b", x, y, r)
                s.bevel("b", "c", "a")
                cv.put(s)
    drop = [0, 2, 5, 9][i]
    pts = [[x + (-1) ** (k // 2 + 1) * i * 3, min(FOOT[1] - 10, y + drop + i * 2)] for k, (x, y) in enumerate(pts)]
    return cv, pts


MOTIONS = [
    ("idle", [24, 18]), ("move", [12, 11, 12, 11]), ("tell1", [6, 9, 13]), ("attack1", [5, 11, 9]),
    ("tell2", [9, 10, 11]), ("attack2", [4, 8, 13]), ("stagger", [6, 16, 8]), ("hurt", [9]),
    ("death", [4, 5, 6, 8]),
]


def behemoth():
    total = sum(len(t) for _, t in MOTIONS)
    sheet = Image.new("RGBA", (FRAME[0] * total, FRAME[1]))
    anims, plates, n = {}, [], 0
    for name, ticks in MOTIONS:
        anims[name] = dict(frames=list(range(n, n + len(ticks))), ticks=ticks,
                           loop=name in ("idle", "move"))
        for i in range(len(ticks)):
            cv, pts = death(i) if name == "death" else draw(name, i)
            box = cv.img.getbbox()
            assert box and box[0] > 0 and box[1] > 0 and box[2] < FRAME[0] and box[3] < FRAME[1], (name, i, box)
            sheet.paste(cv.img, (n * FRAME[0], 0))
            plates.append(pts)
            n += 1
    # muzzle of the mortar in the first firing cell
    p = pose("attack2", 0)
    length = 6 + 12 * p["a"] - p["kick"]
    mx = -10 + length * 0.28
    hatch_at = [FOOT[0] + round(mx) + p["dx"], FOOT[1] + round(-34 - length) + pitch(p)(round(mx)) - 3]
    data = dict(version=2, rig="heavy", frame=list(FRAME), foot=list(FOOT), body=list(BODY),
                anims=anims, plates=plates, hatch=hatch_at)
    return sheet, data


# ---------------------------------------------------------------- armour
def plate_hood(l):  # plate 0: buckled car hood with vent slots
    l.poly("3", -8, -2, -5, -6, 2, -7, 8, -2, 9, 4, 3, 3, -2, 5, -7, 4)
    l.bevel("3", "5", "2", 2)
    l.line("1", -6, 0, 1, -2)
    l.line("1", 1, -2, 8, 1)
    l.line("5", -6, -1, 0, -3)
    for x in (-3, 0, 3):
        l.line("1", x, -5, x + 1, -4)
    l.line("R", 6, 2, 7, 3)
    l.px(5, 1, "O")


def plate_door(l):  # plate 1: small car door with window and handle
    l.poly("3", -7, -2, -3, -7, 5, -7, 7, -4, 7, 6, -6, 7, -7, 4)
    l.bevel("3", "5", "2", 2)
    l.poly("q", -4, -2, -2, -5, 4, -5, 5, -2)
    l.line("1", -4, -1, 5, -1)
    l.line("4", -1, -5, -3, -3)
    l.line("5", 1, 1, 3, 1)
    l.line("1", 1, 2, 3, 2)
    l.line("R", -5, 5, -2, 5)
    l.px(-4, 4, "O")


def plate_boiler(l):  # plate 2: curved boiler band
    l.poly("3", -9, 3, -8, -2, -4, -5, 1, -6, 6, -4, 8, -1, 9, 4, 5, 5, 0, 2, -5, 5)
    l.bevel("3", "5", "2", 2)
    for x in (-4, 3):
        l.line("1", x, -4, x, 2)
        l.line("4", x + 1, -4, x + 1, 2)
    l.line("R", 5, 2, 7, 3)
    l.px(6, 1, "O")


def plate_grille(l):  # plate 3: radiator grille
    l.poly("3", -7, -5, -5, -6, 5, -6, 7, -4, 6, 5, 4, 6, -6, 6, -8, 3)
    l.bevel("3", "5", "2", 2)
    l.rect(-5, -3, 4, 3, "1")
    for x in (-4, -1, 2):
        l.rect(x, -3, x + 1, 3, "4")
        l.px(x, -3, "5")
        l.px(x + 1, 3, "2")
    l.line("R", 4, 3, 5, 4)
    l.px(3, 5, "O")


RIVETS = [
    [(-6, -2), (-3, -5), (3, -5), (7, 2), (-5, 2)],
    [(-5, -1), (5, -2), (5, 4), (-1, -7)],
    [(-7, 0), (-1, -4), (-1, -1), (6, -2), (1, -4)],
    [(-6, -4), (4, -5), (-6, 4), (4, 4)],
]


def armor():
    sheet = Image.new("RGBA", (96, 24))
    for k, fn in enumerate((plate_hood, plate_door, plate_boiler, plate_grille)):
        cv = Canvas((24, 24), (12, 12), ARMOR_PAL)
        l = Layer()
        fn(l)
        for x, y in RIVETS[k]:
            l.px(x, y, "5")
            l.px(x + 1, y + 1, "1")
        cv.put(l)
        sheet.paste(cv.img, (k * 24, 0))
    return sheet


# ---------------------------------------------------------------- projectiles
def chunks():
    sheet = Image.new("RGBA", (48, 16))

    def cube(cv):
        l = Layer()
        l.poly("R", -6, -3, -3, -6, 5, -5, 6, -2, 5, 5, -4, 6, -6, 3)
        l.bevel("R", "O", "D", 2)
        l.poly("O", -5, -3, -3, -5, 4, -4, 3, -2)
        l.line("L", -3, -5, 3, -4)
        l.poly("P", -5, 0, 0, -1, 1, 2, -4, 3)
        l.line("w", -5, 0, 0, -1)
        l.line("D", -2, 4, 4, 1)
        l.line("c", 1, -1, 5, -2)
        l.px(2, 3, "w")
        cv.put(l)

    def piston(cv):
        l = Layer()
        l.bar("b", 0, 0, 4, 4, 1)
        l.disc("c", 4, 4, 2)
        l.bevel("c", "w", "b")
        l.px(4, 4, "K")
        cv.put(l)
        h = Layer()
        h.poly("c", -6, -1, -1, -6, 4, -1, -1, 4)
        h.bevel("c", "w", "b")
        h.line("a", -4, 1, 1, -4)
        h.line("a", -2, 2, 3, -3)
        h.line("w", -5, -1, -1, -5)
        h.px(0, 1, "O")
        cv.put(h)

    def hub(cv):
        l = Layer()
        l.disc("a", 0, 0, 6)
        l.bevel("a", "b", "a")
        for x, y in ((-6, -1), (-6, -2), (-2, -6), (-1, -6), (-5, -4), (-4, -5), (-6, 0), (0, -6)):
            l.px(x, y, "w")
        cv.put(l)
        r = Layer()
        r.disc("c", 0, 0, 4.3)
        r.bevel("c", "w", "b")
        for x, y in ((0, -3), (3, 0), (0, 3), (-3, 0)):
            r.px(x, y, "a")
        r.disc("y", 0, 0, 1.3)
        r.px(-1, -1, "Y")
        cv.put(r)

    for k, fn in enumerate((cube, piston, hub)):
        cv = Canvas((16, 16), (8, 8), BODY_PAL)
        fn(cv)
        sheet.paste(cv.img, (k * 16, 0))
    return sheet


def main(out):
    out.mkdir(parents=True, exist_ok=True)
    sheet, data = behemoth()
    sheet.save(out / "scrap-behemoth.png")
    text = json.dumps(data, separators=(",", ":"))
    text = text.replace(',"anims"', ',\n"anims"').replace(',"plates"', ',\n"plates"')
    (out / "scrap-behemoth.json").write_text(text + "\n", encoding="utf-8")
    fx = out.parent / "fx"  # no JSON, so they may not sit next to the characters
    fx.mkdir(exist_ok=True)
    armor().save(fx / "scrap-armor.png")
    chunks().save(fx / "scrap-chunk.png")
    print("wrote", out)


if __name__ == "__main__":
    main(Path(sys.argv[1]) if len(sys.argv) > 1 else OUT)
