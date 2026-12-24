#!/usr/bin/env python3
"""Ferric scrap canyon map art. Original pixel art drawn from code (no input images).

usage: python3 -B art/stages/ferric/draw_map.py [outdir]
Without outdir the files go to prototype/assets/stages/ferric/map/.
Five palettes of at most 15 colours: tiles+hazard, decor, machines, far, mid.
"""
import math
import random
import sys
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[3]


def pal(spec):
    """'k14101f ...' -> ({'k': 1, ...}, [rgba])."""
    names, cols = {".": 0}, [(0, 0, 0, 0)]
    for item in spec.split():
        names[item[0]] = len(cols)
        cols.append(tuple(int(item[i:i + 2], 16) for i in (1, 3, 5)) + (255,))
    assert len(cols) <= 16, len(cols) - 1
    return names, cols


# tiles: k outline, a..e rust ramp, H/h top highlight, f/g dark fill, s/t/u cool steel, y amber
TILE = pal("k14101f f2e1d2b g3d2533 a54303a b74402f c9c5530 dc07038 ee09a4c Hffd9a0 s3b3d5c t636a8a u98a2bc v cfd3de yd99a2b r a8382f".replace("v ", "v").replace("r ", "r"))
# decor: muted mid tones
DECO = pal("k2a1e36 a3d2a42 b533549 c6a4250 d845456 e9e6a58 f b88a68 s454664 t5e6282 u7e849e r7c3a44 g4e6258 yae8a4c wc4a488".replace("f b", "fb"))
# machines and people
MACH = pal("k14101f s34344f t5c6284 u949cb8 vd2d6e2 r8c2434 Rd8443c b25458c B3c8ce0 o c4682c ye8b440 g2f7a58 G68d488 n3a3450 p e8d0b0".replace("o c", "oc").replace("p e", "pe"))
FAR = pal("a1c1238 b291a4c c3c2258 d582c60 e7a3864 f9e465e gc25a54 hdc784e ie89a54 jf2bc66 kf8d584 m6a3a68 n53305c o8a4866 pb0605c")
MID = pal("a2a1f40 b39294f c48345c d574064 e6a4c6e f7e5474 g946474 s50446a t695c82 r763c50 u8e4a58")


class Cv:
    def __init__(self, w, h, palette, wrap=False):
        self.w, self.h, self.p, self.wrap = w, h, palette, wrap
        self.im = Image.new("L", (w, h), 0)
        self.d = ImageDraw.Draw(self.im)

    def i(self, c):
        return self.p[0][c]

    def offs(self):
        return (-self.w, 0, self.w) if self.wrap else (0,)

    def rect(self, x, y, w, h, c):
        if w > 0 and h > 0:
            for o in self.offs():
                self.d.rectangle([x + o, y, x + o + w - 1, y + h - 1], fill=self.i(c))

    def px(self, x, y, c):
        if self.wrap:
            x %= self.w
        if 0 <= x < self.w and 0 <= y < self.h:
            self.im.putpixel((x, y), self.i(c))

    def get(self, x, y):
        if self.wrap:
            x %= self.w
        return self.im.getpixel((x, y)) if 0 <= x < self.w and 0 <= y < self.h else 0

    def line(self, pts, c, width=1):
        for o in self.offs():
            self.d.line([(x + o, y) for x, y in pts], fill=self.i(c), width=width)

    def poly(self, pts, c):
        for o in self.offs():
            self.d.polygon([(x + o, y) for x, y in pts], fill=self.i(c))

    def oval(self, x, y, w, h, c):
        for o in self.offs():
            self.d.ellipse([x + o, y, x + o + w - 1, y + h - 1], fill=self.i(c))

    def art(self, x, y, rows, c):
        for j, row in enumerate(rows):
            for k, ch in enumerate(row):
                if ch == "X":
                    self.px(x + k, y + j, c)
                elif ch != ".":
                    self.px(x + k, y + j, ch)

    def paste(self, other, x, y):
        for j in range(other.h):
            for k in range(other.w):
                v = other.im.getpixel((k, j))
                if v and 0 <= x + k < self.w and 0 <= y + j < self.h:
                    self.im.putpixel((x + k, y + j), v)

    def outline(self, c="k"):
        src = self.im.copy()
        for y in range(self.h):
            for x in range(self.w):
                if src.getpixel((x, y)):
                    continue
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < self.w and 0 <= ny < self.h and src.getpixel((nx, ny)):
                        self.im.putpixel((x, y), self.i(c))
                        break

    def rgba(self):
        out = Image.new("RGBA", (self.w, self.h))
        out.putdata([self.p[1][v] for v in self.im.tobytes()])
        return out


def sheet(cells, cols, w, h, palette):
    s = Cv(w * cols, h * ((len(cells) + cols - 1) // cols), palette)
    for i, c in enumerate(cells):
        s.paste(c, (i % cols) * w, (i // cols) * h)
    return s


def cell(w, h, p):
    return Cv(w, h, p)


INWARD = ["X.....X", "XX...XX", "XXX.XXX", "XX...XX", "X.....X"]
OUTWARD = ["..X.X..", ".XX.XX.", "XXX.XXX", ".XX.XX.", "..X.X.."]


# ---------------------------------------------------------------- tiles
def fill(v):
    """Compressed scrap. The border pixels are the same for every variant, so fills mix freely."""
    c = cell(16, 16, TILE)
    c.rect(0, 0, 16, 16, "g")
    # flattened sheet metal: crumpled, nearly level layers that wrap on 16x16
    for o in (-16, 0, 16):
        for q in (-16, 0, 16):
            c.line([(o, 4 + q), (o + 4, 4 + q), (o + 6, 3 + q), (o + 10, 3 + q), (o + 12, 5 + q), (o + 16, 4 + q)], "f")
            c.line([(o, 11 + q), (o + 3, 12 + q), (o + 7, 12 + q), (o + 9, 10 + q), (o + 13, 10 + q), (o + 16, 11 + q)], "f")
    c.line([(3, 5), (5, 10)], "f")
    c.line([(12, 12), (11, 16)], "f")
    c.line([(13, 0), (12, 3)], "f")
    c.rect(7, 4, 3, 1, "a")
    c.rect(10, 11, 3, 1, "a")
    c.rect(1, 13, 2, 1, "a")
    if v == 1:
        c.line([(7, 3), (10, 3), (11, 4), (14, 4)], "f")
        c.rect(7, 11, 3, 2, "f")
        c.px(7, 11, "a")
    elif v == 2:
        c.oval(6, 9, 6, 6, "f")
        c.oval(7, 10, 4, 4, "a")
        c.rect(8, 11, 2, 2, "f")
        c.line([(6, 2), (13, 5)], "a")
        c.line([(6, 3), (13, 6)], "f")
    elif v == 3:  # a whole car pressed flat: roof, window slot, headlight, half a wheel
        c.rect(1, 3, 14, 10, "g")
        c.poly([(1, 10), (2, 7), (5, 6), (7, 3), (12, 3), (13, 6), (14, 7), (14, 10)], "a")
        c.line([(2, 7), (5, 6), (7, 3), (12, 3)], "b")
        c.poly([(7, 6), (8, 5), (11, 5), (11, 6)], "f")
        c.rect(13, 8, 2, 2, "t")
        c.oval(3, 9, 5, 4, "f")
        c.px(5, 10, "s")
        c.oval(10, 9, 5, 4, "f")
        c.rect(1, 13, 14, 1, "f")
    return c


def top_lip(c, x0, x1, dent=False):
    """Walkable crust: rows 0-1 bright, riveted rust girder, dark seam."""
    w = x1 - x0
    c.rect(x0, 0, w, 1, "H")
    c.rect(x0, 1, w, 1, "e")
    c.rect(x0, 2, w, 2, "d")
    c.rect(x0, 4, w, 1, "c")
    c.rect(x0, 5, w, 1, "k")
    c.rect(x0, 6, w, 1, "f")
    for x in range(x0, x1):
        if x % 8 == 3:
            c.px(x, 2, "H")
            c.px(x, 3, "b")
        if x % 8 == 7:
            c.px(x, 3, "c")
            c.px(x, 4, "b")
    if dent:
        c.line([(5, 2), (7, 4), (10, 4), (11, 2)], "b")
        c.line([(6, 2), (8, 3), (10, 3)], "c")
        c.rect(8, 1, 3, 1, "H")


def bottom_lip(c, x0, x1, hang=False):
    w = x1 - x0
    c.rect(x0, 11, w, 1, "k")
    c.rect(x0, 12, w, 1, "c")
    c.rect(x0, 13, w, 2, "b")
    c.rect(x0, 15, w, 1, "k")
    for x in range(x0, x1):
        if x % 8 == 3:
            c.px(x, 13, "d")
            c.px(x, 14, "a")
    if hang:
        c.rect(6, 12, 5, 3, "a")
        c.rect(6, 12, 5, 1, "c")


def side(c, left, y0=0, y1=16):
    for y in range(y0, y1):
        cols = "kedcbk" if left else "kabcak"
        for i, ch in enumerate(cols):
            c.px(i if left else 15 - i, y, ch)
        if y % 8 == 2:
            c.px(2 if left else 13, y, "H" if left else "d")
            c.px(2 if left else 13, y + 1, "a")
        if y % 8 == 7:
            for i in (1, 2, 3, 4):
                c.px(i if left else 15 - i, y, "a")


def tile_edges(top=False, bottom=False, left=False, right=False, v=0, dent=False):
    c = fill(v)
    if left:
        side(c, True)
    if right:
        side(c, False)
    if top:
        top_lip(c, 0, 16, dent)
    if bottom:
        bottom_lip(c, 0, 16, dent)
    # corners
    if top and left:
        c.rect(0, 1, 1, 4, "k")
        c.px(0, 0, "."); c.px(1, 0, "H"); c.px(0, 1, "k"); c.px(1, 1, "H"); c.px(1, 2, "e")
    if top and right:
        c.rect(15, 1, 1, 4, "k")
        c.px(15, 0, "."); c.px(14, 0, "H"); c.px(15, 1, "k"); c.px(14, 1, "e")
    if bottom and left:
        c.px(0, 15, "."); c.px(1, 14, "k")
    if bottom and right:
        c.px(15, 15, "."); c.px(14, 14, "k")
    return c


def inner(top, left, v=0):
    """Fill tile with one diagonal corner open: continue the neighbour's lip and wall."""
    c = fill(v)
    full = tile_edges(top=top, bottom=not top, v=v)
    wall = tile_edges(left=left, right=not left, v=v)
    ys = range(0, 6) if top else range(11, 16)
    xs = range(0, 6) if left else range(10, 16)
    for y in ys:
        for x in xs:
            dx = x if left else 15 - x          # distance from the open side
            dy = y if top else 15 - y
            ylim = 5 if top else 4
            if dx + 0 >= 5 and dy < ylim:
                src = full
            elif dy >= ylim:
                src = wall
            elif (dx >= dy if top else dx >= dy):
                src = full
            else:
                src = wall
            c.im.putpixel((x, y), src.im.getpixel((x, y)))
    k = 5
    cx = k if left else 15 - k
    cy = k if top else 15 - 4
    c.px(cx, cy, "k")
    return c


def pad(end):
    c = cell(16, 16, TILE)
    c.rect(0, 0, 16, 1, "v")
    c.rect(0, 1, 16, 1, "t")
    c.rect(0, 2, 16, 1, "k")
    c.rect(0, 5, 16, 1, "s")
    for x in range(0, 16, 8):            # open zig-zag truss, background shows through
        for p in ((1, 3), (2, 4), (6, 4), (7, 3)):
            c.px(x + p[0], p[1], "t")
        c.px(x + 4, 4, "k")
    if end:
        x = 0 if end < 0 else 12
        c.rect(x, 0, 4, 6, "k")
        c.rect(x, 0, 4, 1, "v")
        c.rect(x + 1, 1, 2, 4, "y")
        c.px(x + 1, 2, "k"); c.px(x + 2, 3, "k")
        c.px(0 if end < 0 else 15, 0, ".")
    return c


def decorations():
    out = []
    c = cell(16, 16, TILE)                       # tyre
    c.oval(3, 5, 11, 11, "k"); c.oval(4, 6, 9, 9, "s"); c.line([(5, 9), (7, 7), (10, 7)], "t")
    c.oval(6, 8, 5, 5, "k"); c.oval(7, 9, 3, 3, "t"); c.px(8, 10, "k"); out.append(c)
    c = cell(16, 16, TILE)                       # barrel
    c.rect(4, 3, 9, 13, "k"); c.rect(5, 4, 7, 11, "c"); c.rect(5, 4, 2, 11, "d"); c.rect(10, 4, 2, 11, "b")
    for y in (6, 11):
        c.rect(4, y, 9, 1, "k"); c.rect(5, y + 1, 7, 1, "e")
    c.rect(5, 3, 7, 1, "t"); out.append(c)
    c = cell(16, 16, TILE)                       # bolt pile
    for x, y in ((2, 12), (7, 12), (11, 13), (4, 9), (9, 9), (7, 7)):
        c.rect(x, y, 4, 3, "t"); c.rect(x, y, 3, 1, "u"); c.px(x + 3, y + 2, "s"); c.px(x + 1, y + 1, "s")
    c.outline(); out.append(c)
    c = cell(16, 16, TILE)                       # cable reel
    c.rect(4, 8, 8, 6, "s")
    for x in (5, 7, 9):
        c.line([(x, 8), (x + 1, 13)], "y")
    for x in (2, 11):
        c.rect(x, 5, 3, 10, "c"); c.rect(x, 5, 1, 10, "d")
    c.outline(); out.append(c)
    c = cell(16, 16, TILE)                       # warning post
    c.rect(7, 7, 2, 8, "t"); c.rect(5, 14, 6, 1, "s")
    c.poly([(7, 1), (8, 1), (12, 8), (3, 8)], "y"); c.rect(7, 3, 2, 3, "k"); c.rect(7, 7, 2, 1, "k")
    c.outline(); out.append(c)
    c = cell(16, 16, TILE)                       # gear
    for a in range(8):
        x, y = 7.5 + 5.5 * math.cos(a * math.pi / 4), 9.5 + 5.5 * math.sin(a * math.pi / 4)
        c.rect(round(x - 1), round(y - 1), 3, 3, "t")
    c.oval(3, 5, 10, 10, "t"); c.line([(4, 8), (7, 5), (9, 5)], "u"); c.oval(6, 8, 4, 4, "k")
    c.outline(); out.append(c)
    c = cell(16, 16, TILE)                       # bent pipe
    c.line([(4, 15), (4, 7), (7, 4), (12, 4)], "c", 3); c.line([(3, 14), (3, 7), (7, 3), (12, 3)], "e")
    c.rect(12, 2, 2, 5, "t"); c.rect(2, 13, 5, 2, "t")
    c.outline(); out.append(c)
    c = cell(16, 16, TILE)                       # small lamp
    c.rect(5, 13, 6, 2, "s"); c.rect(7, 9, 2, 4, "t"); c.oval(5, 4, 6, 6, "y"); c.rect(6, 5, 2, 2, "H")
    c.rect(4, 3, 8, 2, "t"); c.outline(); out.append(c)
    return out


def tiles():
    t = [tile_edges(top=True, left=True), tile_edges(top=True), tile_edges(top=True, v=1, dent=True), tile_edges(top=True, right=True),
         tile_edges(left=True), tile_edges(right=True), fill(0), fill(1),
         tile_edges(bottom=True, left=True), tile_edges(bottom=True), tile_edges(bottom=True, v=1, dent=True), tile_edges(bottom=True, right=True),
         inner(True, True), inner(True, False), inner(False, True), inner(False, False),
         fill(2), fill(3),
         tile_edges(top=True, left=True, right=True), tile_edges(left=True, right=True), tile_edges(bottom=True, left=True, right=True),
         pad(-1), pad(0), pad(1)] + decorations()
    return sheet(t, 8, 16, 16, TILE)


def hazard():
    cells = []
    for f in range(2):
        c = cell(16, 16, TILE)
        for x, h, w in ((0, 9, 5), (4, 13, 5), (9, 8, 4), (12, 11, 4)):
            tip = x + w // 2
            c.poly([(x, 14), (tip, 15 - h), (x + w - 1, 14)], "t")
            c.poly([(x + 1, 14), (tip, 16 - h), (tip, 14)], "v")
            c.px(tip, 15 - h, "v")
            c.line([(x + w - 1, 14), (tip + 1, 17 - h)], "k")
        c.rect(0, 13, 16, 1, "r")
        c.rect(0, 14, 16, 1, "y")
        for x in range(0, 16, 4):
            c.rect(x, 14, 2, 1, "r")
        c.rect(0, 15, 16, 1, "k")
        c.outline()
        if f:
            c.art(4, 1, [".H.", "HvH", ".H."], "H")
            c.px(13, 5, "H")
        cells.append(c)
    return sheet(cells, 2, 16, 16, TILE)


# ---------------------------------------------------------------- decor
def car(c, x, y, w, body, hi, lo, flip=False):
    """One flattened car seen from the side, 11 px tall."""
    c.poly([(x, y + 4), (x + 3, y + 3), (x + w // 4, y), (x + 3 * w // 4, y + 1), (x + w - 3, y + 4), (x + w - 1, y + 5),
            (x + w - 1, y + 9), (x, y + 9)], body)
    c.line([(x + w // 4, y), (x + 3 * w // 4, y + 1), (x + w - 3, y + 4)], hi)
    c.line([(x, y + 4), (x + 3, y + 3)], hi)
    c.rect(x, y + 8, w, 2, lo)
    a, b = x + w // 4 + 1, x + 3 * w // 4 - 1
    c.poly([(a, y + 2), (b, y + 3), (b + 1, y + 4), (a - 2, y + 4)], "a")
    c.rect((a + b) // 2, y + 2, 1, 3, body)
    for wx in (x + 3, x + w - 10):
        c.oval(wx, y + 6, 7, 6, "k")
        c.rect(wx + 2, y + 8, 3, 2, "s")
    c.px(x + (w - 2 if flip else 1), y + 6, "f")


def decor():
    out = []
    c = cell(48, 48, DECO)
    car(c, 2, 36, 44, "c", "e", "b")
    car(c, 6, 25, 38, "s", "u", "a", True)
    car(c, 3, 15, 36, "r", "e", "b")
    car(c, 11, 6, 30, "g", "u", "a", True)
    c.outline(); out.append(c)

    c = cell(48, 48, DECO)                        # lifting magnet on chain
    for y in range(0, 22, 4):
        c.rect(22, y, 4, 3, "t"); c.rect(23, y + 1, 2, 1, "k")
        c.rect(23, y + 3, 2, 2, "u")
    c.poly([(23, 20), (10, 29), (13, 29), (24, 23), (35, 29), (38, 29), (25, 20)], "s")
    c.poly([(10, 29), (38, 29), (43, 34), (43, 39), (5, 39), (5, 34)], "t")
    c.line([(10, 29), (38, 29)], "u"); c.line([(5, 34), (10, 29)], "u")
    c.rect(5, 35, 39, 3, "y")
    for x in range(7, 44, 6):
        c.poly([(x, 35), (x + 2, 35), (x, 37), (x - 2, 37)], "a")
    c.rect(8, 40, 33, 2, "s"); c.rect(12, 42, 6, 2, "c"); c.rect(29, 42, 8, 3, "c"); c.px(31, 45, "d")
    c.outline(); out.append(c)

    c = cell(48, 48, DECO)                        # scrap heap
    c.poly([(1, 47), (10, 34), (17, 31), (23, 21), (30, 27), (36, 30), (41, 39), (47, 47)], "b")
    c.line([(5, 39), (19, 17)], "t", 3); c.line([(4, 38), (18, 16)], "u")
    c.oval(24, 22, 14, 14, "k"); c.oval(27, 25, 8, 8, "s"); c.oval(29, 27, 4, 4, "a")
    c.poly([(8, 40), (20, 30), (27, 36), (15, 45)], "r"); c.line([(8, 40), (20, 30)], "e")
    c.poly([(26, 46), (33, 35), (44, 41), (41, 47)], "s"); c.line([(26, 46), (33, 35), (44, 41)], "u")
    c.line([(33, 24), (37, 13), (42, 12)], "c", 2); c.line([(33, 23), (36, 13), (42, 11)], "e")
    for x, y, col in ((14, 44, "d"), (22, 41, "t"), (31, 43, "c"), (6, 45, "s"), (39, 45, "d"), (20, 25, "c")):
        c.rect(x, y, 5, 3, col); c.rect(x, y, 4, 1, "e" if col in "cd" else "u")
    c.outline(); out.append(c)

    c = cell(48, 48, DECO)                        # broken crane arm + sign
    c.rect(4, 14, 8, 34, "a")
    for y in range(14, 46, 8):
        c.line([(4, y), (11, y + 7)], "d"); c.line([(11, y), (4, y + 7)], "c")
    c.rect(4, 14, 2, 34, "d"); c.rect(10, 14, 2, 34, "c")
    c.line([(5, 14), (36, 4)], "d", 2); c.line([(10, 21), (33, 10)], "c", 2)
    for x in range(8, 33, 7):
        c.line([(x, 13 - (x - 5) // 3), (x + 4, 19 - (x - 5) // 3)], "c")
    c.line([(36, 4), (40, 9), (38, 11)], "d", 2)
    c.line([(37, 10), (37, 22)], "t"); c.line([(37, 22), (40, 24), (38, 27), (35, 25)], "u")
    c.poly([(24, 27), (35, 46), (13, 46)], "y"); c.line([(24, 30), (32, 44), (16, 44), (24, 30)], "a")
    c.rect(23, 34, 3, 6, "a"); c.rect(23, 41, 3, 2, "a")
    c.outline(); out.append(c)
    return sheet(out, 4, 48, 48, DECO)


# ---------------------------------------------------------------- backgrounds
BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]


def far():
    c = Cv(480, 160, FAR, wrap=True)
    bands = [(0, "a"), (18, "b"), (36, "c"), (52, "d"), (66, "e"), (80, "f"), (92, "g"), (104, "h"), (116, "i"), (160, "i")]
    for (y0, a), (y1, b) in zip(bands, bands[1:]):
        for y in range(y0, y1):
            t = max(0.0, (y - y0 - (y1 - y0) * 0.55) / ((y1 - y0) * 0.45))
            for x in range(480):
                c.im.putpixel((x, y), c.i(b if BAYER[y % 4][x % 4] < t * 16 else a))
    # sun behind the haze
    c.oval(318, 70, 52, 52, "i"); c.oval(322, 74, 44, 44, "j"); c.oval(328, 79, 30, 28, "k")
    for y, h, col in ((94, 2, "h"), (102, 3, "h"), (111, 4, "h")):
        for x in range(312, 378):
            for j in range(h):
                if c.get(x, y + j) in (c.i("j"), c.i("k"), c.i("i")):
                    c.px(x, y + j, col)
    # thin clouds
    for x, y, w, col in ((20, 30, 90, "c"), (50, 33, 80, "d"), (190, 46, 120, "e"), (230, 49, 60, "e"), (390, 24, 130, "c"),
                         (120, 72, 70, "f"), (268, 88, 110, "h"), (420, 62, 90, "e"), (340, 66, 60, "o")):
        c.rect(x + 6, y, w - 18, 1, col); c.rect(x, y + 1, w, 2, col); c.rect(x + 14, y + 3, w - 40, 1, col)
    # farthest mesas
    def mesa(x, w, top, col, edge):
        c.poly([(x - 14, 160), (x - 3, top + 16), (x, top + 14), (x + 3, top + 1), (x + 8, top), (x + w - 12, top), (x + w - 9, top + 4),
                (x + w - 3, top + 5), (x + w + 2, top + 22), (x + w + 16, 160)], col)
        c.line([(x + 3, top + 1), (x + 8, top), (x + w - 12, top)], edge)
    for x, w, top in ((-10, 70, 98), (96, 40, 110), (170, 96, 104), (300, 30, 118), (366, 66, 96)):
        mesa(x, w, top, "o", "p")
    # crane silhouettes
    for bx, top, jib in ((142, 66, 46), (288, 84, -38), (454, 76, 40)):
        c.rect(bx, top, 1, 70, "m"); c.rect(bx + 4, top, 1, 70, "m")
        for y in range(top, 134, 6):
            c.line([(bx, y), (bx + 4, y + 5)], "m")
        end = bx + jib
        c.rect(min(bx - jib // 4, end), top - 2, abs(jib) + abs(jib) // 4, 1, "m")
        c.line([(bx + 2, top - 10), (end, top - 2)], "m"); c.line([(bx + 2, top - 10), (bx - jib // 4, top - 2)], "m")
        c.rect(bx + 1, top - 10, 3, 10, "m")
        c.rect(end - jib // 8, top - 1, 1, 18, "m"); c.rect(end - jib // 8 - 2, top + 17, 5, 3, "m")
        c.rect(bx - jib // 4 - 2, top - 1, 5, 4, "m")
    # near mesas
    for x, w, top in ((30, 50, 124), (128, 76, 130), (248, 44, 122), (330, 90, 134), (440, 46, 128)):
        mesa(x, w, top, "m", "o")
    for y in (133, 141, 150):
        for x in range(480):
            if c.get(x, y) == c.i("m") and (x // 7 + y) % 3:
                c.px(x, y, "n")
    return c


def mid():
    c = Cv(480, 160, MID, wrap=True)
    rng = random.Random(7)

    def wall(cx, half, top):
        """Stepped canyon butte with strata."""
        L, R = [(cx - half - 10, 160)], [(cx + half + 12, 160)]
        y, dx = 160, half + 6
        steps = []
        while y > top:
            y = max(top, y - rng.randint(12, 22))
            steps.append(y)
            L += [(cx - dx, y + 3), (cx - dx + 3, y)]
            R += [(cx + dx, y + 4), (cx + dx - 2, y)]
            dx = max(half // 2, dx - rng.randint(2, 6))
            L.append((cx - dx, y)); R.append((cx + dx, y))
        pts = L + R[::-1]
        c.poly(pts, "c")
        m = Image.new("1", (480, 160))
        for o in c.offs():
            ImageDraw.Draw(m).polygon([(x + o, y) for x, y in pts], fill=1)

        def inside(x, y):
            return y >= 160 or m.getpixel((x % 480, y))

        for yy in range(160):
            for x in range(480):
                if not m.getpixel((x, yy)):
                    continue
                col = "c"
                if (yy + (x // 16) % 2) % 11 < 2 or not inside(x + 7, yy):
                    col = "b"
                if not inside(x - 4, yy):
                    col = "d"
                if not inside(x - 1, yy) or (yy >= 1 and not inside(x, yy - 1)):
                    col = "e"
                c.im.putpixel((x, yy), c.i(col))
        for _ in range(half // 4):
            x, y = cx + rng.randint(-half // 2, half // 2), rng.randint(top + 8, 140)
            c.line([(x, y), (x + 1, y + rng.randint(4, 11))], "b")

    def gantry(x, w, top):
        for lx in (x, x + w - 6):
            c.rect(lx, top, 2, 160 - top, "s"); c.rect(lx + 5, top, 1, 160 - top, "s")
            for y in range(top + 2, 158, 8):
                c.line([(lx + 1, y), (lx + 5, y + 7)], "s")
        c.rect(x - 8, top - 1, w + 16, 2, "t"); c.rect(x - 8, top + 7, w + 16, 1, "s")
        for k in range(x - 8, x + w + 8, 8):
            c.line([(k, top + 7), (k + 4, top + 1), (k + 8, top + 7)], "s")
        hx = x + w // 3
        c.rect(hx - 3, top + 8, 7, 4, "t"); c.rect(hx, top + 12, 1, 22, "s")
        c.poly([(hx - 6, top + 34), (hx + 6, top + 34), (hx + 9, top + 39), (hx - 9, top + 39)], "s")
        c.line([(hx - 6, top + 34), (hx + 6, top + 34)], "t")

    def wreck(x, y, w, col, hi):
        tilt = rng.randint(-2, 2)
        c.poly([(x, y + 3), (x + w // 4, y + tilt), (x + 2 * w // 3, y - tilt), (x + w - 1, y + 4), (x + w, y + 8), (x + 1, y + 8)], col)
        c.line([(x, y + 3), (x + w // 4, y + tilt), (x + 2 * w // 3, y - tilt), (x + w - 1, y + 4)], hi)
        c.line([(x + 1, y + 8), (x + w, y + 8)], "a")
        c.line([(x + w // 3, y + 3), (x + 3 * w // 5, y + 3)], "a", 2)
        for wx in (x + 2, x + w - 8):
            c.oval(wx, y + 5, 6, 5, "a")

    def pile(cx, base_w, layers):
        y = 150
        w = base_w
        c.poly([(cx - w // 2 - 8, 160), (cx - w // 6, 156 - layers * 8), (cx + w // 6, 156 - layers * 8), (cx + w // 2 + 10, 160)], "b")
        for i in range(layers):
            n = max(1, w // 24)
            for k in range(n):
                col, hi = rng.choice([("c", "e"), ("d", "f"), ("r", "u"), ("s", "t")])
                wreck(cx - w // 2 + k * (w // n) + rng.randint(-3, 3), y + rng.randint(-1, 1), rng.randint(20, 27), col, hi)
            y -= 8
            w = int(w * 0.78)

    wall(20, 46, 34); wall(214, 34, 66)
    gantry(84, 66, 52); gantry(384, 50, 74)
    wall(318, 30, 92)
    # low scrap floor closing the gap at the bottom
    pts = [(0, 160)]
    for x in range(0, 481, 12):
        pts.append((x, 148 + [0, -3, 1, -5, -1, 2, -2, -4][(x // 12) % 8]))
    pts.append((480, 160))
    c.poly(pts, "b")
    for i in range(70):
        x, y = rng.randrange(480), rng.randrange(150, 158)
        c.rect(x, y, rng.randint(3, 9), 1, rng.choice("cda"))
    pile(84, 84, 4); pile(166, 58, 3); pile(266, 66, 3); pile(358, 84, 5); pile(444, 58, 3)
    return c


# ---------------------------------------------------------------- machines
def door():
    cells = []
    for boss in (False, True):
        for edge in (48, 34, 20, 8):
            c = cell(16, 48, MACH)
            if not boss:
                if edge > 8:
                    c.rect(2, 6, 12, edge - 6, "t")
                    for y in range(edge - 7, 5, -5):
                        c.rect(2, y, 12, 1, "u"); c.rect(2, y + 4, 12, 1, "s")
                    c.rect(2, edge - 6, 12, 5, "y")
                    for x in (3, 9):
                        c.poly([(x + 2, edge - 6), (x + 4, edge - 6), (x + 1, edge - 2), (x - 1, edge - 2)], "n")
                    c.rect(2, edge - 1, 12, 1, "k")
                    c.rect(2, 6, 1, edge - 6, "k"); c.rect(13, 6, 1, edge - 6, "k")
                c.rect(0, 0, 16, 7, "k"); c.rect(1, 1, 14, 5, "s"); c.rect(1, 1, 14, 1, "u")
                c.rect(6, 3, 4, 2, "G" if edge <= 8 else "o")
            else:
                if edge > 16:
                    bot = edge
                    c.rect(1, 14, 14, bot - 14, "s")
                    c.rect(2, 14, 1, bot - 18, "t")
                    for y0 in range(bot - 14, 2, -11):       # V hazard chevrons
                        for x in range(2, 14):
                            y = y0 + min(x - 2, 13 - x) - 2
                            for j in range(4):
                                if 14 <= y + j < bot - 4:
                                    c.px(x, y + j, "R" if j < 3 else "r")
                    c.rect(1, bot - 4, 14, 2, "t")
                    for x in (1, 6, 11):                       # teeth
                        c.poly([(x, bot - 2), (x + 3, bot - 2), (x + 1, bot - 1)], "u")
                    c.rect(1, 14, 1, bot - 16, "k"); c.rect(14, 14, 1, bot - 16, "k")
                elif edge > 8:
                    c.rect(1, 14, 14, 3, "s")
                    for x in (1, 6, 11):
                        c.poly([(x, 17), (x + 3, 17), (x + 1, 19)], "u")
                # two curved magnet horns over a heavy lintel
                c.poly([(0, 11), (0, 4), (1, 2), (3, 0), (6, 0), (6, 2), (4, 3), (4, 11)], "t")
                c.poly([(15, 11), (15, 4), (14, 2), (12, 0), (9, 0), (9, 2), (11, 3), (11, 11)], "t")
                c.poly([(4, 0), (6, 0), (6, 2), (4, 3)], "R"); c.poly([(11, 0), (9, 0), (9, 2), (11, 3)], "B")
                c.line([(0, 10), (0, 4), (1, 2), (3, 0)], "u"); c.line([(11, 4), (11, 10)], "u")
                c.rect(0, 10, 16, 6, "s"); c.rect(0, 10, 16, 1, "u"); c.rect(0, 15, 16, 1, "k")
                c.poly([(5, 10), (7, 8), (8, 8), (10, 10), (10, 13), (8, 15), (7, 15), (5, 13)], "k")
                c.rect(6, 10, 4, 4, "o" if edge > 8 else "y"); c.rect(7, 11, 2, 2, "y" if edge > 8 else "v")
                c.rect(1, 12, 2, 2, "y"); c.rect(13, 12, 2, 2, "y")
            cells.append(c)
    return sheet(cells, 4, 16, 48, MACH)


def bypass():
    cells = []
    for f in range(5):
        c = cell(16, 32, MACH)
        c.rect(4, 24, 5, 6, "t"); c.rect(4, 24, 2, 6, "u"); c.rect(1, 29, 11, 2, "s")
        c.rect(1, 9, 10, 15, "t"); c.rect(1, 9, 10, 1, "v"); c.rect(1, 10, 1, 14, "u"); c.rect(9, 10, 2, 14, "s")
        on = f >= 3
        c.rect(2, 11, 7, 6, "n")
        lit = ("G" if f == 4 else "g") if on else ("y" if f != 1 else "o")
        if on:
            c.art(3, 12, ["....X", "...XX", "X.XX.", "XXX..", ".X..."], lit)
        else:
            c.rect(5, 12, 2, 3, lit); c.rect(5, 16, 2, 1, lit)
        for x in (2, 5, 8):
            c.rect(x, 19, 2, 1, "n")
        c.rect(2, 21, 7, 1, "y"); c.px(3, 21, "n"); c.px(6, 21, "n")
        # big lever on the right side: up, level, down
        hx, hy = {0: (13, 6), 1: (13, 6), 2: (14, 16), 3: (13, 26), 4: (13, 26)}[f]
        c.line([(11, 16), (hx, hy)], "v", 2)
        c.oval(hx - 2, hy - 2, 4, 4, "G" if on else "o")
        c.rect(10, 15, 2, 4, "s")
        c.outline(); cells.append(c)
    return sheet(cells, 5, 16, 32, MACH)


def worker(c, dx, pose):
    """Small round repair robot: yellow dome helmet, wide visor, blue-green bib."""
    x = 12 + dx
    # legs and boots
    for lx in (x - 5, x + 1):
        c.rect(lx, 24, 3, 4, "t"); c.rect(lx - 1, 28, 5, 3, "s"); c.rect(lx - 1, 28, 4, 1, "u")
    # torso
    c.rect(x - 5, 15, 11, 10, "g"); c.rect(x - 5, 15, 2, 9, "G"); c.rect(x - 2, 18, 5, 4, "p"); c.px(x, 19, "g")
    c.rect(x - 5, 23, 11, 2, "n")
    # head
    c.oval(x - 7, 1, 15, 14, "y"); c.rect(x - 7, 8, 15, 5, "y"); c.line([(x - 4, 3), (x - 1, 2)], "p", 1)
    c.rect(x - 8, 6, 17, 2, "o"); c.rect(x - 1, 1, 3, 5, "p")
    c.rect(x - 5, 8, 11, 5, "n"); c.rect(x - 3, 13, 7, 2, "u")
    if pose == "stuck":
        c.line([(x - 3, 9), (x - 2, 10), (x - 3, 11)], "B"); c.line([(x + 4, 9), (x + 3, 10), (x + 4, 11)], "B")
    else:
        for ex in (x - 2, x + 3):
            c.art(ex - 1, 9, [".X.", "X.X"], "G")


def rescue():
    cells = []
    for f in range(4):
        c = cell(24, 32, MACH)
        if f < 2:
            dx = -1 if f == 0 else 1
            worker(c, dx, "stuck")
            x = 12 + dx
            c.rect(x - 7, 17, 15, 4, "t"); c.rect(x - 7, 17, 15, 1, "v"); c.rect(x - 7, 20, 15, 1, "s")
            for hx in (x - 9, x + 7):
                c.rect(hx, 15, 3, 8, "R"); c.rect(hx, 15, 3, 2, "v"); c.rect(hx, 21, 3, 2, "v")
            c.art(x - 3, 16, INWARD, "R")
            c.outline()
            for sx, sy in (((1, 12), (22, 24)) if f == 0 else ((22, 12), (1, 24))):
                c.art(sx - 1, sy - 1, [".X.", "XXX", ".X."], "y")
        else:
            worker(c, 0, "free")
            c.line([(7, 17), (4, 20), (4, 23)], "t", 2); c.rect(3, 23, 3, 3, "p")
            if f == 2:
                c.line([(17, 17), (20, 14), (21, 9)], "t", 2); c.rect(20, 6, 3, 4, "p")
            else:
                c.line([(17, 17), (21, 15), (22, 11)], "t", 2); c.rect(21, 8, 2, 4, "p"); c.px(20, 8, "p")
            c.outline()
        cells.append(c)
    return sheet(cells, 4, 24, 32, MACH)


def checkpoint():
    cells = []
    for f in range(5):
        c = cell(16, 32, MACH)
        c.rect(3, 29, 10, 2, "t"); c.rect(4, 27, 8, 2, "s")
        c.rect(7, 14, 2, 13, "t"); c.rect(7, 14, 1, 13, "u")
        lit = f > 0
        # horseshoe cradle
        c.rect(2, 7, 2, 8, "t"); c.rect(12, 7, 2, 8, "t"); c.rect(3, 14, 10, 2, "t"); c.rect(2, 7, 1, 8, "u")
        c.rect(2, 6, 2, 2, "G" if lit else "s"); c.rect(12, 6, 2, 2, "G" if lit else "s")
        oy = [0, 0, -1, -2, -1][f]
        c.oval(5, 5 + oy, 6, 8, "G" if lit else "s")
        if lit:
            c.rect(6, 7 + oy, 2, 3, "v")
            c.rect(7, 18 + (4 - f) * 2, 2, 2, "G")
        else:
            c.rect(6, 7, 2, 2, "t")
        c.outline()
        if lit:
            for sx, sy in [[(8, 0), (8, 19)], [(14, 3), (1, 17)], [(1, 3), (14, 17)], [(5, 0), (11, 0)]][f - 1]:
                c.px(sx, sy, "G"); c.px(sx, sy + 1, "g")
        cells.append(c)
    return sheet(cells, 5, 16, 32, MACH)


def platform():
    cells = []
    for kind in ("red", "blue", "move"):
        for f in range(2):
            c = cell(48, 12, MACH)
            main, hi = {"red": ("r", "R"), "blue": ("b", "B"), "move": ("t", "u")}[kind]
            c.rect(0, 0, 48, 12, "k")
            c.rect(0, 0, 48, 1, "v"); c.rect(0, 1, 48, 1, "u")
            c.rect(1, 2, 46, 8, main); c.rect(1, 2, 46, 1, hi); c.rect(1, 9, 46, 1, "n")
            for x in (1, 43):
                c.rect(x, 2, 4, 8, "t"); c.rect(x, 2, 4, 1, "u"); c.rect(x + 1, 5, 2, 2, "n")
            glow = "v" if f == 0 else "p"
            if kind == "move":
                for i, x in enumerate(range(9, 38, 7)):
                    on = (i + f) % 2
                    c.rect(x, 4, 4, 4, "n"); c.rect(x + 1, 5, 2, 2, "v" if on else "s")
            else:
                art = INWARD if kind == "red" else OUTWARD
                for x in (8, 33):
                    c.art(x, 4, art, glow)
                c.rect(18, 3, 12, 7, "n")
                c.art(20, 4, art, hi if f else glow)
                c.px(16, 6, hi if f else "n"); c.px(31, 6, hi if f else "n")
            cells.append(c)
    return sheet(cells, 6, 48, 12, MACH)


def rail():
    def h():
        c = cell(16, 16, MACH)
        for x in (3, 11):
            c.rect(x, 5, 2, 6, "n")
        c.rect(0, 6, 16, 1, "t"); c.rect(0, 7, 16, 2, "n"); c.rect(0, 9, 16, 1, "s")
        return c
    a = h()
    b = cell(16, 16, MACH)
    b.im = a.im.transpose(Image.TRANSPOSE); b.d = ImageDraw.Draw(b.im)
    out = [a, b]
    for col, art in (("R", INWARD), ("B", OUTWARD)):
        c = cell(16, 16, MACH)
        c.oval(2, 2, 12, 12, "s"); c.oval(3, 3, 10, 10, "n")
        c.art(4, 6, art, col)
        c.outline()
        out.append(c)
    return sheet(out, 4, 16, 16, MACH)


def switch():
    cells = []
    for f, (colr, half) in enumerate((("R", 7), ("B", 7), ("R", 4), ("v", 1), ("B", 4))):
        c = cell(16, 32, MACH)
        c.rect(3, 29, 10, 2, "t"); c.rect(3, 29, 10, 1, "u")
        c.rect(6, 18, 4, 11, "t"); c.rect(6, 18, 1, 11, "u"); c.rect(9, 18, 1, 11, "s")
        c.rect(6, 22, 4, 2, "y"); c.rect(6, 26, 4, 2, "y")
        dark = {"R": "r", "B": "b", "v": "t"}[colr]
        cx = 8
        l, r = cx - half, cx + half - 1
        if half == 1:
            c.rect(7, 3, 2, 15, "v")
        elif colr == "R":   # square clamp head
            c.rect(l, 4, half * 2, 14, dark); c.rect(l + 1, 5, half * 2 - 2, 12, colr)
            c.rect(l, 4, half * 2, 1, "v"); c.rect(l, 17, half * 2, 1, dark)
            if half == 7:
                c.rect(3, 8, 10, 7, dark); c.art(4, 9, INWARD, "v")
            else:
                c.rect(7, 8, 2, 7, "v")
        else:               # pointed diamond head
            c.poly([(cx - 1, 2), (cx, 2), (r, 10), (r, 11), (cx, 19), (cx - 1, 19), (l, 11), (l, 10)], dark)
            c.poly([(cx - 1, 4), (cx, 4), (r - 1, 10), (r - 1, 11), (cx, 17), (cx - 1, 17), (l + 1, 11), (l + 1, 10)], colr)
            c.line([(l, 10), (cx - 1, 2)], "v")
            if half == 7:
                c.art(4, 8, OUTWARD, "v"); c.rect(7, 8, 2, 5, dark)
            else:
                c.rect(7, 8, 2, 6, "v")
        c.outline()
        if f in (2, 3, 4):
            for sx, sy in ((1, 4), (14, 16)) if f != 3 else ((3, 9), (12, 9)):
                c.art(sx - 1, sy - 1, [".X.", "XXX", ".X."], "y")
        cells.append(c)
    return sheet(cells, 5, 16, 32, MACH)


def lock():
    cells = []
    for f in range(6):
        c = cell(16, 48, MACH)
        hot = f >= 2
        gap = [0, 0, 0, 3, 12, 18][f]
        shake = [0, 0, 1, -1, 0, 0][f]
        # end housings
        for y in (0, 42):
            c.rect(1, y, 14, 6, "t"); c.rect(1, y, 14, 1, "u"); c.rect(1, y + 5, 14, 1, "s")
            c.rect(6, y + 2, 4, 2, ("o" if f < 4 else "n") if hot else "R")
        for top in (True, False):
            y0, y1 = (6, 24 - gap) if top else (24 + gap, 42)
            h = y1 - y0
            if h <= 0:
                continue
            x = 3 + (shake if top else -shake)
            c.rect(x, y0, 10, h, "s"); c.rect(x, y0, 2, h, "t")
            for y in range(y0 + 2, y1 - 1, 5):
                c.rect(x + 2, y, 6, 2, ("o" if f == 2 else "y") if hot else ("r" if f == 0 else "R"))
            edge = y1 - 2 if top else y0
            c.rect(x, edge, 10, 2, "y" if hot else "u")
        if not hot:
            c.rect(2, 18, 12, 12, "t"); c.rect(2, 18, 12, 1, "v"); c.rect(3, 20, 10, 8, "r" if f == 0 else "R")
            c.art(4, 22, INWARD, "v")
        elif f == 2:
            c.rect(2, 19, 12, 10, "o"); c.rect(4, 21, 8, 6, "y")
            c.line([(2, 23), (6, 25), (9, 22), (13, 25)], "n")
        c.outline()
        if hot:
            sparks = [((1, 14), (14, 30)), ((1, 24), (14, 24), (7, 19), (9, 29)), ((3, 20), (13, 28), (2, 31), (12, 16)), ((5, 40), (11, 8))][f - 2]
            for sx, sy in sparks:
                c.art(sx - 1, sy - 1, [".X.", "XXX", ".X."], "y" if f < 5 else "o")
        cells.append(c)
    return sheet(cells, 6, 16, 48, MACH)


def cart():
    cells = []
    for f in range(2):
        c = cell(48, 24, MACH)
        dy = f
        c.rect(3, 12 + dy, 42, 5, "t"); c.rect(3, 12 + dy, 42, 1, "v"); c.rect(3, 16 + dy, 42, 1, "s")
        for x in range(7, 40, 8):
            c.poly([(x + 2, 13 + dy), (x + 5, 13 + dy), (x + 2, 15 + dy), (x - 1, 15 + dy)], "y")
        # low guard rails for the passenger, lamp at the front (right)
        c.rect(4, 4 + dy, 2, 8, "u"); c.rect(4, 4 + dy, 12, 2, "u"); c.rect(14, 6 + dy, 2, 6, "t")
        c.rect(38, 5 + dy, 5, 7, "s"); c.rect(38, 5 + dy, 5, 1, "u"); c.rect(41, 7 + dy, 3, 3, "y" if f == 0 else "o")
        c.rect(19, 8 + dy, 14, 4, "g"); c.rect(19, 8 + dy, 14, 1, "G"); c.rect(25, 8 + dy, 2, 4, "n")
        for x in (7, 31):
            c.oval(x, 14, 10, 10, "s"); c.oval(x + 2, 16, 6, 6, "u")
            cx, cy = x + 4, 18
            if f == 0:
                c.rect(cx, cy - 2, 2, 6, "n"); c.rect(cx - 2, cy, 6, 2, "n")
            else:
                c.line([(cx - 1, cy - 1), (cx + 2, cy + 2)], "n", 2); c.line([(cx + 2, cy - 1), (cx - 1, cy + 2)], "n", 2)
        c.outline(); cells.append(c)
    return sheet(cells, 2, 48, 24, MACH)


FILES = {"tiles": tiles, "decor": decor, "hazard": hazard, "far": far, "mid": mid, "door": door, "bypass": bypass, "rescue": rescue,
         "checkpoint": checkpoint, "magnet-platform": platform, "magnet-rail": rail, "polarity-switch": switch, "magnet-lock": lock,
         "rescue-cart": cart}


# ---------------------------------------------------------------- mock-up of one real room
def mockup(imgs):
    def cut(name, i, w, h):
        s = imgs[name]
        cols = s.width // w
        x, y = (i % cols) * w, (i // cols) * h
        return s.crop((x, y, x + w, y + h))

    room = Image.new("RGBA", (240, 160))

    def put(img, x, y):
        room.alpha_composite(img, (x, y)) if x >= 0 and y >= 0 else room.paste(img, (x, y), img)

    put(imgs["far"].crop((200, 0, 440, 160)), 0, 0)
    put(imgs["mid"].crop((40, 0, 280, 160)), 0, 0)
    # '#' solid, '=' pad, '^' hazard
    grid = ["               ",
            "               ",
            "               ",
            "##             ",
            "##             ",
            "##        ===  ",
            "###          # ",
            "####         # ",
            "######^^^   ###",
            "###############"]
    grid = [r.ljust(15) for r in grid]

    def solid(x, y):
        if x < 0 or x >= 15 or y >= 10:
            return True
        return y >= 0 and grid[y][x] == "#"

    put(cut("decor", 0, 48, 48), 150, 80)
    put(cut("decor", 1, 48, 48), 112, 16)
    put(cut("decor", 3, 48, 48), 36, 64)
    for i, x in enumerate(range(80, 160, 16)):
        put(cut("magnet-rail", 0, 16, 16), x, 72)
    put(cut("magnet-rail", 2, 16, 16), 64, 72)
    put(cut("magnet-rail", 3, 16, 16), 160, 72)
    for y in range(10):
        for x in range(15):
            ch = grid[y][x]
            if ch == "=":
                l = grid[y][x - 1] == "="
                r = x < 14 and grid[y][x + 1] == "="
                put(cut("tiles", 22 if l and r else (23 if l else 21), 16, 16), x * 16, y * 16)
            if ch == "^":
                put(cut("hazard", x % 2, 16, 16), x * 16, y * 16)
            if ch != "#":
                continue
            u, d, l, r = solid(x, y - 1), solid(x, y + 1), solid(x - 1, y), solid(x + 1, y)
            if not l and not r:
                i = 18 if not u else (20 if not d else 19)
            elif not u:
                i = 0 if not l else (3 if not r else 1 + (x % 5 == 2))
            elif not d:
                i = 8 if not l else (11 if not r else 9 + (x % 4 == 1))
            elif not l:
                i = 4
            elif not r:
                i = 5
            elif not solid(x - 1, y - 1):
                i = 12
            elif not solid(x + 1, y - 1):
                i = 13
            elif not solid(x - 1, y + 1):
                i = 14
            elif not solid(x + 1, y + 1):
                i = 15
            else:
                i = [6, 6, 7, 6, 16, 7, 6, 17, 7][(x * 5 + y * 3) % 9]
            put(cut("tiles", i, 16, 16), x * 16, y * 16)
    put(cut("tiles", 25, 16, 16), 0, 32)
    put(cut("tiles", 29, 16, 16), 208, 112)
    put(cut("checkpoint", 1, 16, 32), 160, 112)
    put(cut("polarity-switch", 0, 16, 32), 48, 80)
    put(cut("magnet-platform", 0, 48, 12), 90, 76)
    put(cut("magnet-platform", 2, 48, 12), 96, 40)
    # placeholder hero 15x30
    d = ImageDraw.Draw(room)
    d.rectangle([20, 50, 34, 79], fill=(20, 16, 31, 255))
    d.rectangle([21, 51, 33, 78], fill=(60, 190, 150, 255))
    d.rectangle([27, 54, 33, 58], fill=(230, 240, 240, 255))
    return room


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "prototype/assets/stages/ferric/map"
    out.mkdir(parents=True, exist_ok=True)
    imgs, all_colours = {}, set()
    for name, fn in FILES.items():
        img = fn().rgba()
        imgs[name] = img
        img.save(out / f"{name}.png")
        cols = {c for _, c in img.getcolors(1 << 16) if c[3]}
        assert len(cols) <= 15, (name, len(cols))
        assert set(img.getchannel("A").tobytes()) <= {0, 255}, name
        all_colours |= cols
        print(f"{name:16s}{img.size!s:12s}{len(cols)} colours")
    assert len(all_colours) <= 90
    print("total colours", len(all_colours))
    if len(sys.argv) == 1:
        mockup(imgs).resize((960, 640), Image.NEAREST).save(Path(__file__).with_name("preview-map.png"))


if __name__ == "__main__":
    main()
