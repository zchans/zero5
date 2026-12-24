"""Ferric scrap canyon: hook-hauler (W), rivet-turret (T), disc-drone (F), rivet bolt.

Usage: python3 -B art/stages/ferric/draw_foes.py [outdir]

Self-contained original pixels. The Art helpers (line/poly/dot/chip/joint/rod/gleam),
the walking gait and the version-2 skeleton (canvas, foot, body, pacing) are copied and
adapted from the project's own tools/assets/draw_common.py and spec.py (AS01).
Coordinates are relative to the actor foot pixel, Y down. All actors face right.
"""

import json
import sys
from math import cos, sin, pi, hypot
from pathlib import Path

from PIL import Image, ImageDraw

DEFAULT_OUT = Path(__file__).resolve().parents[3] / "prototype/assets/stages/ferric/actors"

# One 15-colour scrap palette: outline, 5 rust, 4 steel, white, 3 teal, rubber.
P = {
    "#": "#181020",
    "1": "#4c2028", "2": "#883420", "3": "#c45418", "4": "#ec8420", "5": "#f8c454",
    "a": "#383450", "b": "#5c5c7c", "c": "#8890a8", "d": "#c0c8d4", "w": "#f0ecdc",
    "x": "#0c6474", "y": "#18b4ac", "z": "#94f0d4",
    "m": "#743048",
}

# name: rig, frame, foot, body
RIGS = {
    "hook-hauler": ("W", [56, 48], [28, 45], [19, 20, 18, 26]),
    "rivet-turret": ("T", [64, 48], [32, 45], [24, 18, 16, 28]),
    "disc-drone": ("F", [64, 48], [32, 45], [22, 14, 20, 16]),
}
PACE = {
    "hook-hauler": dict(idle=[20, 16], move=[10, 11, 10, 11], tell=[9, 15], attack=[4, 7, 12],
                        hurt=[9], death=[4, 5, 6, 8], cling=[8, 8]),
    "rivet-turret": dict(idle=[24, 20], move=[8, 12, 8, 12], tell=[12, 16], attack=[3, 6, 12],
                         hurt=[9], death=[4, 5, 6, 8]),
    "disc-drone": dict(idle=[9, 8], move=[6, 5, 6, 5], tell=[9, 13], attack=[4, 8, 8],
                       hurt=[9], death=[4, 5, 6, 8], flip=[6, 6]),
}
LOOPS = ("idle", "move", "cling")


class Art:
    def __init__(self, size, origin):
        self.img = Image.new("RGBA", size)
        self.pen = ImageDraw.Draw(self.img)
        self.origin = origin

    def xy(self, x, y):
        return (self.origin[0] + round(x), self.origin[1] + round(y))

    def line(self, c, *q, w=1):
        self.pen.line([self.xy(x, y) for x, y in zip(q[::2], q[1::2])], P[c], width=w)

    def poly(self, c, *q):
        self.pen.polygon([self.xy(x, y) for x, y in zip(q[::2], q[1::2])], P[c])

    def rect(self, c, x0, y0, x1, y1):
        self.pen.rectangle([self.xy(x0, y0), self.xy(x1, y1)], P[c])

    def box(self, x0, y0, x1, y1, fill, light, dark):
        """Outlined plate lit from the upper left."""
        self.rect("#", x0, y0, x1, y1)
        self.rect(fill, x0 + 1, y0 + 1, x1 - 1, y1 - 1)
        self.line(light, x0 + 1, y0 + 1, x1 - 2, y0 + 1)
        self.line(light, x0 + 1, y0 + 1, x0 + 1, y1 - 2)
        self.line(dark, x0 + 2, y1 - 1, x1 - 1, y1 - 1)
        self.line(dark, x1 - 1, y0 + 2, x1 - 1, y1 - 1)

    def px(self, c, x, y):
        self.pen.point(self.xy(x, y), P[c])

    def dot(self, c, x, y, r=0, h=None):
        h = r if h is None else h
        self.pen.ellipse([self.xy(x - r, y - h), self.xy(x + r, y + h)], P[c])

    def chip(self, x, y, rows, shadow=False):
        for dy, row in enumerate(rows.split("/")):
            if shadow:
                row = row.translate(str.maketrans("12345abcdwxyz", "#1223#abccxxy"))
            for dx, c in enumerate(row):
                if c in P:
                    self.px(c, x + dx, y + dy)

    def joint(self, x, y, r=3, colors="#bc"):
        for i, c in enumerate(colors):
            if r >= i:
                self.dot(c, x, y, r - i)
        self.px("w", x - 1, y - 1)

    def rod(self, u, v, r=2, colors="#bc"):
        for i, c in enumerate(colors[: r + 1]):
            self.line(c, *u, *v, w=2 * (r - i) + 1)
            for q in (u, v):
                self.dot(c, *q, r - i)

    def gleam(self, x, y, r, c="w"):
        self.line(c, x - r, y, x + r, y)
        self.line(c, x, y - r, x, y + r)
        self.dot("w", x, y, 1)


def gait(i, stride):
    return [
        ((-stride, -2), (stride, 0)),
        ((3, -5), (-2, 0)),
        ((stride, 0), (-stride, -2)),
        ((-2, 0), (3, -5)),
    ][i]


# --------------------------------------------------------------------- hook-hauler
def leg(a, hip, foot, far):
    u, v = foot
    knee = (round((hip[0] + u) / 2) + 3, round((hip[1] + v - 3) / 2))
    a.rod(hip, knee, 2, "#ab" if far else "#cd")
    # Flared rust greave from the knee down to the ankle.
    kx, ky = knee
    a.poly("#", kx - 2, ky - 1, kx + 2, ky - 1, u + 4, v - 2, u - 3, v - 2)
    a.poly("2" if far else "3", kx - 1, ky, kx + 1, ky, u + 3, v - 3, u - 2, v - 3)
    if not far:
        a.line("5", kx - 1, ky, u - 2, v - 3)
        a.line("2", kx + 1, ky + 1, u + 2, v - 3)
    a.chip(kx - 2, ky - 2, ".###./#dcb#/#cwa#/#baa#/.###.", shadow=far)
    # Wide magnet-proof clog with a steel toe.
    a.chip(u - 4, v - 3, ".########./#4432###../#332##ddc#/##########", shadow=far)


def bale(a, x, y):
    """Crushed-car bale strapped to the back; (x, y) is its top-left corner."""
    a.chip(x, y,
           "...##############../"
           "..#dwddddwddddccc#./"
           ".#dddddcddddcccbb#./"
           "##################./"
           "#dcccccb#54444332##/"
           "#dc##ccb#44#5#332#a#/"
           "#cc#a#cb#43333322#a#/"
           "#ccc##bb#3#4#2221#a#/"
           "#cbbbbba#32222211#a#/"
           "##################a#/"
           "#54#dddcccccccbb##a#/"
           "#43#d###ccb####b#2a#/"
           "#43#c#aaaa#cccc#22a#/"
           "#33##a#cc#a#b##b#2a#/"
           "#32##a#dc#a#bbbb#2a#/"
           "#32#c#aaaa#bbaab#1a#/"
           "#22#bb####b#####a#a#/"
           "#21#aaaaaaaaaaaa##a#/"
           "###################./"
           "..################..")
    # Dark carrying strap across the bale.
    a.line("#", x + 1, y + 8, x + 8, y + 8)


HOOD = ("......###....../"
        "......#z#....../"
        "...###bbb####../"
        "..#5554444333#./"
        ".#55444433332##/"
        ".#4444333322222#/"
        "#dc#########222#/"
        "#cb#yzzzzyyx#22#/"
        "#ba#xyyyyxxx#21#/"
        ".##3#########21#/"
        "..#43333222211#./"
        "...#########.#..")


def horseshoe(a, x, y, ang="r"):
    """Magnet hook head, 9x11; (x, y) = chain eye."""
    rows = [
        "..#####...",
        ".#54444##.",
        "#544333#dw#",
        "#43####2cd#",
        "#d3#...###.",
        "#c3#.......",
        "#43#...###.",
        "#32####1cd#",
        "#322222#bc#",
        ".#22211##.",
        "..#####...",
    ]
    im = Art((11, 11), (0, 0))
    im.chip(0, 0, "/".join(rows))
    g = im.img
    if ang == "d":
        g = g.transpose(Image.Transpose.ROTATE_270)
        off = (-5, 0)
    elif ang == "u":
        g = g.transpose(Image.Transpose.ROTATE_90)
        off = (-5, -10)
    elif ang == "l":
        g = g.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        off = (-10, -5)
    else:
        off = (0, -5)
    p = a.xy(x + off[0], y + off[1])
    a.img.paste(g, p, g)


def chain(a, *pts):
    """Alternating links along a polyline."""
    seg = list(zip(pts, pts[1:]))
    path = []
    for u, v in seg:
        n = max(1, int(hypot(v[0] - u[0], v[1] - u[1]) * 2))
        path += [(u[0] + (v[0] - u[0]) * t / n, u[1] + (v[1] - u[1]) * t / n) for t in range(n)]
    path.append(pts[-1])
    for q in path:
        a.rect("#", q[0] - 1, q[1] - 1, q[0] + 1, q[1] + 1)
    dist, last, k = 0, path[0], 0
    for q in path:
        dist += hypot(q[0] - last[0], q[1] - last[1])
        last = q
        if dist >= 3 * k:
            a.px("w" if k % 2 else "d", *q)
            a.px("c", q[0] + 1, q[1])
            a.px("b", q[0], q[1] + 1)
            k += 1


def hauler(a, action, i):
    x, y = 0, -13           # hip
    lean = 0
    feet = [(-6, 0), (6, 0)]
    if action == "idle":
        y += i
    elif action == "move":
        feet = gait(i, 7)
        y += [1, -1, 1, -1][i]
    elif action == "tell":
        x, y = [(-1, -12), (-3, -11)][i]
        lean = [-1, -2][i]
        feet = [(-7, 0), (5, 0)]
    elif action == "attack":
        x, y = [(1, -13), (3, -11), (2, -12)][i]
        lean = [1, 3, 2][i]
        feet = [(-8, 0), (7, 0)] if i else [(-6, 0), (6, 0)]
    elif action == "hurt":
        x, y, lean = -3, -12, -3
        feet = [(-7, 0), (4, -2)]
    elif action == "cling":
        x, y = -3, -20
        feet = [[(-10, -4), (10, -12)], [(3, -12), (-2, -3)]][i]
    bx = x - 19 + lean
    by = y - 24 + (1 if action == "move" and i in (1, 3) else 0)
    if action == "cling":
        bx, by = -22, -41 + i
    leg(a, (x - 2, y), feet[0], True)
    # Far arm braces the strap, or flails.
    sx, sy = x + lean + 1, y - 11
    if action == "cling":
        far = [(9, -38), (13, -26)][i]
        a.rod((sx, sy), far, 2, "#12")
        a.joint(*far, 2, "#bc")
    else:
        hand = {"move": [9, 6, 2, 6][i] if action == "move" else 0}.get(action, 7)
        a.rod((sx, sy), (x + hand, y - 4), 2, "#12")
        a.joint(x + hand, y - 4, 2, "#ab")
    bale(a, bx, by)
    # Hips and torso.
    a.chip(x - 6, y - 3, ".##########./#cccbbbbaaa#/#bb#xy#baaa#/.####33####./...#####....")
    a.chip(x - 6 + lean, y - 13,
           "..########../"
           ".#55444332#./"
           "#5444#dd#32#/"
           "#443#dwcc#2#/"
           "#433#cccb#2#/"
           "#3332#bb#22#/"
           ".#3322##221#/"
           ".#22222211#./"
           "..#bbaaaa#../"
           "..########..")
    a.line("#", x - 7 + lean, y - 13, x + lean, y - 6, w=3)     # strap
    a.line("2", x - 7 + lean, y - 13, x + lean, y - 6)
    leg(a, (x + 2, y), feet[1], False)
    hx = x - 3 + lean + (-2 if action == "hurt" else 0)
    hy = y - 23 + (1 if action in ("tell", "attack") else 0)
    a.chip(hx, hy, HOOD)
    if action == "hurt":
        a.line("#", hx + 4, hy + 7, hx + 11, hy + 8)
        a.line("a", hx + 4, hy + 8, hx + 11, hy + 8)

    # Near arm, chain and magnet hook.
    sx, sy = x + 1 + lean, y - 9
    if action in ("idle", "move", "hurt"):
        sway = [1, 0, -2, 0][i] if action == "move" else 0
        hand = (x + 10 + sway, y - 8)
        head = (hand[0] + 3 - sway, -16 + (i if action == "idle" else 0))
        ang = "d"
        if action == "hurt":
            hand, head, ang = (x - 1, y - 16), (x + 14, y - 14), "r"
        path = [hand, (hand[0] + 4, hand[1] + 1), head]
    elif action == "tell":
        if i == 0:
            hand, head, ang = (x + 11, y - 7), (x + 17, y - 8), "r"
            path = [hand, (x + 14, y - 1), (x + 17, y - 5), head]
        else:
            hand, head, ang = (x + 9, y - 22), (x + 2, -39), "l"
            path = [hand, (x + 18, y - 25), (x + 16, -39), head]
    elif action == "attack":
        if i == 0:
            hand, head, ang = (x + 12, y - 17), (16, -36), "r"
            path = [hand, (5, -41), head]
        elif i == 1:
            hand, head, ang = (x + 6, y - 6), (16, -17), "r"
            path = [hand, head]
        else:
            hand, head, ang = (x + 11, y - 4), (16, -6), "r"
            path = [hand, (x + 12, y + 7), head]
    else:  # cling: hook slips and hangs to the floor line
        hand = [(7, -27), (11, -31)][i]
        head, ang = (11, -10), "d"
        path = [hand, (hand[0] + 6 - 3 * i, -20), head]
    el = (round((hand[0] + sx) / 2) - 1, round((hand[1] + sy) / 2) + 3)
    chain(a, *path)
    a.rod((sx, sy), el, 2, "#bc")
    a.rod(el, hand, 2, "#34")
    a.chip(sx - 4, sy - 4, "..####../.#5544#./#544433#/#44#d32#/#433#22#/.#3222#./..####..")
    a.joint(*hand, 2, "#cd")
    horseshoe(a, head[0], head[1], ang)

    if action == "tell" and i == 1:
        a.gleam(head[0] - 8, head[1], 2, "z")
        a.line("z", 13, -43, 18, -40)
    if action == "attack" and i == 1:
        a.line("z", 19, -26, 25, -26)
        a.line("w", 14, -24, 24, -24)
        a.line("z", 17, -10, 25, -10)
    if action == "hurt":
        a.gleam(x + 12, y - 22, 3, "5")
    if action == "cling":
        for k, yy in enumerate((-38, -30, -22)):
            off = (k + i) % 2
            a.line("d", -13 + 14 * i, -5 + off, -10 + 14 * i, -3 + off) if k == 0 else None
            a.line("z", -27, yy + off * 2, -24, yy + off * 2)
            a.line("y", -26, yy + 3 + off * 2, -24, yy + 3 + off * 2)


# --------------------------------------------------------------------- rivet-turret
def scrap_base(a):
    # Half-buried tyre, crushed plate and two big anchor bolts.
    a.chip(-13, -9,
           "....##################..../"
           "...#dddddddddcccccccbb#.../"
           "..#cbbbbbbbbbbbbbbbbaaa#../"
           "..########################./"
           ".#54#aaaa#bbbbbb#aaaa#32#./"
           "#44#a#bb#a#cccc#a#bb#a#22#/"
           "#43#a#dd#a#bbbb#a#dd#a#21#/"
           "#32##a##a#aaaaaa#a##a##11#/"
           "#22###aa############aa##1#/"
           "##########################")


def tilted(layer, pivot, slope):
    """Drop the columns in front of the pivot (barrel droop), whole pixels only."""
    im = Image.new("RGBA", layer.img.size)
    px = layer.origin[0] + pivot
    for x in range(layer.img.width):
        col = layer.img.crop((x, 0, x + 1, layer.img.height))
        im.paste(col, (x, round(max(0, x - px) * slope)), col)
    return im


def turret(a, action, i):
    scrap_base(a)
    kick = [3, 5, 1][i] if action == "attack" else 0
    rise = {"idle": [-1, -1], "move": [-1, -1, -1, -1], "tell": [2, 3], "attack": [3, 3, 3],
            "hurt": [-1]}[action][i]
    if action == "hurt":
        kick = 3
    y = -20 - rise          # gun axis; -23 when raised: cell row 22
    # Hydraulic post and yoke.
    a.box(-6, -13, 6, -8, "b", "d", "a")
    a.box(-3, y + 3, 3, -12, "c", "w", "b")
    for yy in range(-15, y + 6, -3):
        a.line("#", -3, yy, 3, yy)
    a.line("3", -6, -10, 6, -10)
    x = -kick
    # Rivet belt from the drum down into the base.
    a.line("#", x - 6, y + 4, x - 12, y + 8, -12, -9, -9, -7, w=3)
    a.line("b", x - 6, y + 4, x - 12, y + 8, -12, -9, -9, -7)
    for u, v in ((x - 8, y + 5), (x - 12, y + 8), (-13, -11)):
        a.rect("5", u, v, u + 1, v)
        a.rect("3", u, v + 1, u + 1, v + 1)
    # Rear air tank.
    a.box(x - 17, y - 4, x - 9, y + 4, "3", "5", "2")
    a.line("#", x - 14, y - 3, x - 14, y + 3)
    # Receiver.
    a.chip(x - 9, y - 6,
           "..############../"
           ".#554444444433#./"
           "#54444444433332#/"
           "#44#########332#/"
           "#43#aaaaaaa#322#/"
           "#43#abbbbba#322#/"
           "#33#########222#/"
           "#33333333222221#/"
           "#3222222222111#./"
           ".#############..")
    # Breech window: the rivet slides back as it is loaded.
    load = {"tell": [1, 4], "attack": [6, 0, 2]}.get(action, [0, 0, 0, 0])[i]
    if not (action == "attack" and i == 0):
        a.chip(x - 4 + load // 2, y - 2, ".##/#dw#/.##" if load < 4 else "##./wd#/##.")
    # Drum magazine on top, turning while it scans.
    cx, cy = x - 2, y - 11
    a.dot("#", cx, cy, 7)
    a.dot("2", cx, cy, 6)
    a.dot("4", cx - 1, cy - 1, 5)
    a.dot("#", cx, cy, 4)
    a.dot("a", cx, cy, 3)
    phase = {"move": i * pi / 8, "tell": (i + 1) * pi / 7, "attack": (i + 3) * pi / 7}.get(action, 0)
    for k in range(5):
        t = phase + 2 * pi * k / 5 - pi / 2
        u, v = round(cx + 3.6 * cos(t)), round(cy + 3.6 * sin(t))
        a.rect("c", u - 1, v, u, v + 1)
        a.px("w", u - 1, v)
    a.dot("#", cx, cy, 1)
    a.px("d", cx, cy)
    # Periscope eye; it sweeps during the scan animation.
    look = [-1, 1, 3, 1][i] if action == "move" else (2 if action in ("tell", "attack") else 0)
    ey = y - 15 - (1 if action == "idle" and i else 0) + (2 if action == "hurt" else 0)
    ex = x + 7 + look
    a.rod((x + 5, y - 5), (ex - 1, ey + 2), 1, "#c")
    a.chip(ex - 3, ey - 3, ".#####./#dccbb#/#c#yz##/#b#xy##/.#####.")
    if action == "hurt":
        a.line("#", ex - 2, ey - 1, ex + 2, ey - 1)
    # Barrel: thick sleeve, rings, flared nozzle; droops at rest.
    bx = x + 7
    end = 18 - kick
    g = Art(a.img.size, a.origin)
    g.box(bx + 4, y - 2, end - 3, y + 2, "b", "d", "a")
    for u in range(bx + 6, end - 3, 3):
        g.line("#", u, y - 2, u, y + 2)
    g.box(end - 3, y - 4, end, y + 3, "3", "5", "2")
    g.line("#", end - 1, y - 1, end - 1, y)
    droop = {"idle": .7, "move": .7, "hurt": .85}.get(action, 0)
    a.img.alpha_composite(tilted(g, bx + 3, droop))
    a.box(bx - 1, y - 3, bx + 4, y + 3, "c", "w", "b")
    # Cocking piston: drawn back out of the tank while loading.
    if action == "tell":
        n = [3, 7][i]
        a.box(x - 17 - n, y - 1, x - 16, y + 2, "c", "w", "b")
        a.box(x - 19 - n, y - 4, x - 16 - n, y + 5, "3", "5", "2")
    # Pressure gauge lamp on the receiver.
    lamp = "y"
    if action == "tell":
        lamp = "z" if i else "y"
    a.chip(x - 8, y + 1, "###/#" + ("x" if action in ("idle", "move", "hurt") else lamp) + "#/###")

    if action == "tell":
        if i == 0:
            a.gleam(end + 3, y, 1, "y")
            for u, v in ((end + 6, y - 5), (end + 6, y + 4)):
                a.line("z", u, v, u - 1, v + (1 if v < y else -1))
        else:
            a.dot("x", end + 4, y, 4)
            a.dot("y", end + 4, y, 3)
            a.dot("z", end + 4, y, 2)
            a.gleam(end + 4, y, 6, "z")
            a.line("z", x - 13, y - 7, x - 16, y - 10)
            a.line("z", x - 10, y - 8, x - 11, y - 11)
    if action == "attack":
        if i == 0:
            a.poly("3", end + 1, y - 2, end + 6, y - 7, end + 6, y - 2, end + 12, y,
                   end + 6, y + 2, end + 7, y + 7, end + 1, y + 2)
            a.poly("5", end + 1, y - 2, end + 5, y - 2, end + 9, y, end + 5, y + 2, end + 1, y + 2)
            a.rect("w", end + 1, y - 1, end + 4, y)
        else:
            r = 3 if i == 1 else 2
            for u, v, s in ((end + 4, y - 3 - i * 2, r), (end + 8, y - 6 - i * 3, r - 1),
                            (x - 20, y - 6 - i * 2, r - 1)):
                a.dot("#", u, v, s + 1)
                a.dot("c", u, v, s)
                a.dot("d", u - 1, v - 1, max(0, s - 2))
    if action == "hurt":
        a.gleam(8, y - 8, 3, "5")


# --------------------------------------------------------------------- disc-drone
def saucer(size, origin):
    """Level flying disc centred on the origin."""
    s = Art(size, origin)
    s.line("#", -3, -10, -6, -13)
    s.chip(-8, -15, "##./#z#/.##")
    # Dome.
    s.chip(-8, -11,
           "....#########..../"
           "..##555444433##../"
           ".#55444444333322#./"
           "#4444444433333222#/"
           "#3333333333222222#")
    # Rim band, wider than the dome.
    s.chip(-15, -6,
           "...#########################.../"
           ".##ddwddddddddddddddcccccccc##./"
           "#dddccccccccccccccccccbbbbbbbb#/"
           "#ccbbbbbbbbbbbbbbbbbbbbaaaaaaa#/"
           "#bbbbbbbbbbbbbbbbbbbbbaaaaaaaa#/"
           "#baaaaaaaaaaaaaaaaaaaaaaaaaaaa#/"
           ".##33333333333333332222222222##./"
           "...##22222222222222111111111#.../"
           ".....#####################.....")
    # Arrow lamp: big solid arrow that points the way it flies.
    s.chip(-9, -7,
           ".##############./"
           "#aaaaaazaaaaaaa#/"
           "#aaaaaazzaaaaaa#/"
           "#azzzzzzzzaaaaa#/"
           "#ayyyyyyyyzzaaa#/"
           "#ayyyyyyyyyyzaa#/"
           "#axxxxxxyyyxaaa#/"
           "#aaaaaayyxaaaaa#/"
           "#aaaaaayxaaaaaa#/"
           "#aaaaaaxaaaaaaa#/"
           ".##############.")
    s.chip(9, -5, "####./#5w5#/#535#/.###.")
    return s


def sheared(layer, slope):
    """Tilt by whole-pixel column shifts around the origin."""
    im = Image.new("RGBA", layer.img.size)
    ox = layer.origin[0]
    for x in range(layer.img.width):
        col = layer.img.crop((x, 0, x + 1, layer.img.height))
        im.paste(col, (x, round((x - ox) * slope)), col)
    layer.img = im
    return layer


def cup(a, root, tip, direction="d", squash=0):
    """Bellows neck from root to the back of a suction cup at tip."""
    a.rod(root, tip, 2, "#a")
    n = max(2, int(hypot(tip[0] - root[0], tip[1] - root[1]) // 3))
    for k in range(n):
        t = (k + .5) / n
        u, v = root[0] + (tip[0] - root[0]) * t, root[1] + (tip[1] - root[1]) * t
        a.dot("b", u, v, 1)
        a.px("d", u - 1, v - 1)
    x, y = tip
    w = 7 + squash
    if direction == "d":
        a.poly("#", x - 3, y - 1, x + 3, y - 1, x + w, y + 5, x - w, y + 5)
        a.poly("m", x - 2, y, x + 2, y, x + w - 2, y + 4, x - w + 2, y + 4)
        a.line("3", x - 2, y + 1, x - w + 3, y + 4)
        a.line("#", x - w, y + 6, x + w, y + 6)
        a.line("4", x - w + 1, y + 5, x + w - 1, y + 5)
    else:  # down-forward, 45 degrees
        a.poly("#", x - 1, y - 4, x + 3, y - 1, x + 8, y - 4, x + 9, y - 1, x + 1, y + 8,
               x - 3, y + 7, x - 2, y + 2, x - 4, y)
        a.poly("m", x, y - 2, x + 2, y, x + 7, y - 2, x, y + 6, x - 2, y + 5, x - 1, y + 1,
               x - 2, y)
        a.line("3", x, y - 2, x - 1, y + 5)
        a.line("4", x + 7, y - 2, x, y + 6)
        a.line("5", x + 7, y - 2, x + 5, y)


def thruster(a, x, y, n):
    a.poly("x", x, y - 2, x - n - 2, y, x, y + 2)
    a.poly("y", x, y - 1, x - n, y, x, y + 1)
    a.line("z", x - n // 2, y, x, y)


def drone(a, action, i):
    size, o = a.img.size, a.origin
    x, y, slope = 0, -25, 0.0
    if action == "idle":
        y += [0, 1][i]
    elif action == "move":
        y += [-1, 0, 1, 0][i]
        slope = 0.08
    elif action == "tell":
        x, y, slope = [(-2, -28, -0.12), (-4, -30, -0.25)][i]
    elif action == "attack":
        x, y, slope = [(0, -26, 0.25), (1, -22, 0.38), (1, -23, 0.14)][i]
    elif action == "hurt":
        x, y, slope = -4, -24, -0.3
    if action == "flip":
        body = saucer((40, 40), (20, 22))
        cup(body, (0, 2), (0, 5))
        g = body.img.crop(body.img.getbbox())
        g = g.transpose(Image.Transpose.ROTATE_270 if i == 0 else Image.Transpose.ROTATE_180)
        a.img.alpha_composite(g, (o[0] - g.width // 2, o[1] - 24 - g.height // 2))
        # Spin streaks on opposite sides.
        if i == 0:
            a.line("z", -13, -35, -10, -39, -5, -40)
            a.line("y", 13, -13, 10, -9, 5, -8)
        else:
            a.line("z", 17, -33, 19, -28, 19, -23)
            a.line("y", -17, -15, -19, -20, -19, -25)
        return
    # Thrust shows the travel direction.
    if action in ("idle", "move", "attack"):
        n = [3, 2][i] if action == "idle" else [7, 5, 8, 6][i] if action == "move" else [6, 8, 3][i]
        thruster(a, x - 16, y - 1 - round(15 * slope), n)
    body = saucer(size, (o[0] + x, o[1] + y))
    sheared(body, slope)
    if action in ("idle", "move", "hurt"):
        sway = [-1, 0, 1, 0][i] if action == "move" else 0
        cup(a, (x, y + 3), (x - sway * 2, y + 6 + (i if action == "idle" else 0)))
    elif action == "tell":
        cup(a, (x + 1, y + 2), [(x + 3, y + 9), (x + 5, y + 15)][i], "d", squash=i)
    a.img.alpha_composite(body.img)
    if action == "attack":
        tip = [(x + 11, y + 12), (x + 15, y + 13), (x + 9, y + 10)][i]
        cup(a, (x + 4, y + [3, 4, 3][i]), tip, "f")
        if i < 2:
            a.line("w", x - 15, y - 14 - i * 2, x - 5, y - 11)
            a.line("z", x - 19, y - 9 - i * 2, x - 13, y - 7 - i)
    if action == "tell":
        # Lamp flares, suction lines converge under the cup.
        a.gleam(x + 2, y - 2 + round(2 * slope), 2 + i, "z")
        if i:
            for s in (-1, 1):
                a.line("z", x + 5 + s * 13, y + 22, x + 5 + s * 10, y + 21)
                a.line("z", x + 5 + s * 11, y + 17, x + 5 + s * 9, y + 18)
    if action == "hurt":
        a.gleam(x + 13, y - 9, 3, "5")


# --------------------------------------------------------------------- shared
def shard(a, x, y, kind, turn):
    rows = [
        "####./#54##/#4332#/#3#22#/.####.",     # rust plate
        "####/#dc#/#cba#/####",                 # steel chunk
        ".###./#dbd#/#b#b#/#dbd#/.###.",        # cog
        "##/#z#/.#y#/..##",                     # lens sliver
    ]
    g = Art((8, 8), (0, 0))
    g.chip(0, 0, rows[kind % 4])
    im = g.img.crop(g.img.getbbox()).rotate(90 * (turn % 4), expand=True)
    p = a.xy(x - im.width // 2, y - im.height // 2)
    a.img.paste(im, p, im)


def burst(a, i, centre, model):
    cx, cy = centre
    if i == 0:  # white-hot silhouette of the standing pose
        model(a, "hurt", 0)
        flash = {P[k][1:]: P[v] for k, v in zip("#12345abcdwxyzm", "2455www5ww" "w5ww5")}
        px = a.img.load()
        for y in range(a.img.height):
            for x in range(a.img.width):
                r, g, b, al = px[x, y]
                if al:
                    h = flash["%02x%02x%02x" % (r, g, b)]
                    px[x, y] = tuple(int(h[n:n + 2], 16) for n in (1, 3, 5)) + (255,)
        a.gleam(cx, cy, 10)
        return
    if i == 1:
        for k in range(8):
            t = 2 * pi * k / 8 + .2
            a.dot("2", cx + 7 * cos(t), cy + 6 * sin(t), 4)
        for k in range(8):
            t = 2 * pi * k / 8 + .2
            a.dot("4", cx + 6 * cos(t), cy + 5 * sin(t), 3)
        a.dot("5", cx, cy, 7)
        a.dot("w", cx - 1, cy - 1, 4)
    if i == 2:
        for k, (u, v, r) in enumerate(((-7, 2, 4), (6, 4, 3), (-2, -7, 3), (8, -5, 2))):
            a.dot("a", cx + u, cy + v, r)
            a.dot("b", cx + u - 1, cy + v - 1, r - 1)
            a.dot("3", cx + u, cy + v, max(0, r - 3))
    for k in range(6 if i < 3 else 5):
        t = 2 * pi * k / 6 + .5
        r = [0, 11, 16, 19][i]
        u = max(-23, min(23, cx + r * cos(t) * 1.15))
        v = min(-3, max(-41, cy + r * sin(t) * .9 + [0, 0, 2, 9][i]))
        shard(a, u, v, k, k + i)
    for k in range(5):
        t = 2 * pi * k / 5 + i
        r = [0, 14, 18, 21][i]
        u, v = max(-23, min(23, cx + r * cos(t))), min(-2, max(-42, cy + r * sin(t)))
        a.px("5", u, v)
        if i < 3:
            a.px("4", u + 1, v)


MODELS = {"hook-hauler": (hauler, (-1, -22)), "rivet-turret": (turret, (0, -19)),
          "disc-drone": (drone, (0, -25))}
MUZZLE = [50, 22]   # first cell column right of the nozzle face; row 24 px above the floor


def build(name):
    rig, frame, foot, body = RIGS[name]
    model, centre = MODELS[name]
    w, h = frame
    anims, n = {}, 0
    for key, ticks in PACE[name].items():
        anims[key] = dict(frames=list(range(n, n + len(ticks))), ticks=ticks, loop=key in LOOPS)
        n += len(ticks)
    sheet = Image.new("RGBA", (w * n, h))
    for key, track in anims.items():
        for i, index in enumerate(track["frames"]):
            a = Art((w, h), foot)
            if key == "death":
                burst(a, i, centre, model)
            else:
                model(a, key, i)
            box = a.img.getbbox()
            if not box or min(box[:2]) < 1 or box[2] >= w or box[3] >= h:
                raise ValueError((name, key, i, box))
            sheet.paste(a.img, (index * w, 0))
    data = dict(version=2, rig=rig, frame=frame, foot=foot, body=body, anims=anims)
    if name == "rivet-turret":
        data["muzzle"] = MUZZLE
    return sheet, data


def rivet():
    """Two 8x4 cells of the turret's bolt, flying right, with a flickering tail."""
    a = Art((16, 4), (0, 0))
    a.chip(0, 0, "....###./.z#dd5w#/yz#cc45#/....###.")
    a.chip(8, 0, "....###./z.#dd5w#/.y#cc45#/....###.")
    return a.img


def overview(out, path, scale=4):
    """Labelled contact sheet of every cell, on the dusk ground colour."""
    rows = []
    for name in RIGS:
        data = json.loads((out / (name + ".json")).read_text(encoding="utf-8"))
        im = Image.open(out / (name + ".png")).convert("RGBA")
        cells = [(k, i) for k, v in data["anims"].items() for i in v["frames"]]
        for n in range(0, len(cells), 6):
            rows.append((name, im, data, cells[n:n + 6]))
    cw, ch = 64 * scale, 48 * scale + 14
    page = Image.new("RGBA", (6 * cw, len(rows) * ch + 40), (44, 30, 60, 255))
    g = ImageDraw.Draw(page)
    for r, (name, im, data, cells) in enumerate(rows):
        w, h = data["frame"]
        for c, (key, i) in enumerate(cells):
            x, y = c * cw, r * ch + 14
            cell = im.crop((i * w, 0, (i + 1) * w, h)).resize((w * scale, h * scale), 0)
            floor = y + (data["foot"][1] + 1) * scale
            g.line([x, floor, x + w * scale - 1, floor], fill=(128, 104, 150))
            page.alpha_composite(cell, (x, y))
            g.text((x + 3, y - 12), f"{name} {key} #{i}", fill=(240, 236, 220))
    bolt = rivet()
    g.text((3, page.height - 38), "rivet 0 / 1", fill=(240, 236, 220))
    page.alpha_composite(bolt.resize((16 * scale * 2, 4 * scale * 2), 0), (100, page.height - 36))
    page.save(path)


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_OUT
    out.mkdir(parents=True, exist_ok=True)
    for name in RIGS:
        sheet, data = build(name)
        sheet.save(out / (name + ".png"))
        (out / (name + ".json")).write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    fx = out.parent / "fx"  # no JSON, so it may not sit next to the characters
    fx.mkdir(exist_ok=True)
    rivet().save(fx / "rivet.png")
    if out.resolve() == DEFAULT_OUT.resolve():
        overview(out, Path(__file__).resolve().parent / "preview-foes.png")


if __name__ == "__main__":
    main()
