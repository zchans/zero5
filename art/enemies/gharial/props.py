"""Scrap, hook, chain and rail magnet. Boss palette, so a pole swap recolours them with him."""
import draw
import numpy as np
from draw import COPPER, IRON, at, disc, shape
from kit import X, Y, Canvas, ball, limb, ramp


def box(x, y, w, h):
    return (X > x) & (X < x + w) & (Y > y) & (Y < y + h)


def crate(kind, live):
    """16 x 16 pressed scrap, feet on y = 0. Live blocks show the pole colour at the corners."""
    c = Canvas()
    c.part(box(-7, -15, 14, 14), 7, 6, bevel=(8, 6))
    if kind == 0:                                                                   # gear pressed into plate
        c.fill(box(-7, -15, 14, 3), 3); c.fill(box(-7, -15, 14, 1), 4); c.fill(box(-7, -12, 14, 1), 1)
        disc(c, (0, -6), 4.4, COPPER, 10)
        for a in range(0, 360, 60):
            c.px(*at((0, -6), 4.6, 0, a), 12)
        disc(c, (0, -6), 1.6, IRON, 6)
    elif kind == 1:                                                                 # crushed standard body: visor and chest
        c.fill(box(-6, -14, 12, 6), 8); c.fill(box(-6, -14, 12, 1), 9)
        c.fill(box(-5, -12, 8, 2), 1); c.px(-4, -12, 14)
        c.fill(box(-7, -8, 14, 1), 6)
        c.fill(box(-6, -7, 6, 5), 3); c.fill(box(-6, -7, 6, 1), 4); c.fill(box(1, -7, 5, 5), 2); c.fill(box(1, -7, 5, 1), 3); c.fill(box(0, -7, 1, 5), 1)
    else:                                                                           # bundled girders
        for i in range(3):
            y = -15 + 5 * i
            c.fill(box(-7, y, 14, 4), (8, 7, 8)[i]); c.fill(box(-7, y, 14, 1), 9 if i != 1 else 8); c.fill(box(-7, y + 4, 14, 1), 6)
        c.fill(box(-4, -15, 2, 14), 11); c.fill(box(3, -15, 2, 14), 10); c.fill(box(-4, -15, 1, 14), 12)
    if live:
        for x, y in ((-8, -16), (6, -16), (-8, -2), (6, -2)):
            c.fill(box(x, y, 2, 2), 14)
        for x, y in ((-8, -14), (7, -14), (-8, -3), (7, -3), (-6, -16), (5, -16), (-6, -1), (5, -1)):
            c.px(x, y, 13)
    return c


def cracked(kind, n):
    """Armour wear: one missing bite for each two points lost."""
    c = crate(kind, True)
    for i, (x, y) in enumerate(((-7, -11), (-2, -15), (-6, -5), (2, -9))[:2 * n]):
        for k in range(5):
            c.px(x + k, y + (k * 2) % 3 + k // 2, 6 if k % 2 else 1)
    return c


def hookhead():
    c = Canvas(draw.LIFT)
    draw.magnet(c, (5, 0), 180)
    return c


def link(n):
    c = Canvas()
    c.part(ball(0, 0, 2.4, 1.5 if n else 2.2)[0], 8, 6, bevel=(9, 7))
    return c


def rail(live):
    """Wall magnet at jaw height, seen from the room on its left."""
    c = Canvas()
    c.part(box(-1, -28, 9, 26), 7, 6, bevel=(9, None))
    for i in range(5):
        y = -26 + 5 * i
        m = box(-4, y, 11, 3)
        c.part(m, np.where((X.astype(int) % 3) == 0, 10, 11).astype(np.uint8), 10, bevel=(12, None))
    for y in (-30, -3):
        c.part(box(-5, y, 6, 4), 14 if live else 13, 6 if not live else 13, bevel=(15 if live else 14, None))
    return c


def build():
    names, o = [], []
    for k in range(3):
        for n, c in (("scrap", crate(k, False)), ("live", crate(k, True)), ("worn", cracked(k, 1)), ("torn", cracked(k, 2))):
            names.append(f"{n}{k}"); o.append(c)
    for n, c in (("hook", hookhead()), ("link0", link(0)), ("link1", link(1)), ("rail0", rail(False)), ("rail1", rail(True))):
        names.append(n); o.append(c)
    return names, o
