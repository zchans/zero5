"""Body works, furnace hall. 240 x 160, quiet violets so that anything green, copper or lit reads first.

The hanging shells are all the same mould. That is Ferric's argument, standing behind the fight.
"""
import numpy as np

PAL = [(24, 16, 40), (40, 28, 60), (56, 40, 80), (72, 54, 98), (92, 72, 116), (120, 98, 140), (156, 136, 170),
       (72, 32, 52), (104, 40, 48), (148, 68, 48), (56, 60, 80), (88, 96, 120), (136, 148, 168), (192, 200, 208), (200, 144, 48), (104, 64, 40)]
W, H, FLOOR, LEFT, RIGHT = 240, 160, 136, 16, 224


def render():
    a = np.full((H, W), 1, np.uint8)
    yy, xx = np.mgrid[0:H, 0:W]

    def box(x, y, w, h, c):
        a[max(0, y):max(0, y + h), max(0, x):max(0, x + w)] = c

    # far wall: ribbed panels, and a furnace mouth low in the middle
    a[(xx % 24) < 1] = 0
    a[(xx % 24) == 1] = 2
    for y in (30, 74):
        box(0, y, W, 1, 2); box(0, y + 1, W, 1, 0)
    d = np.hypot((xx - 120) / 1.5, yy - 128)
    for r, c in ((46, 2), (38, 3), (31, 7), (24, 8), (15, 9)):
        ring = d < r
        a[ring] = c
        a[(d >= r) & (d < r + 2.4) & ((xx + yy) % 2 == 0)] = c
    for x in range(82, 160, 11):                                                    # furnace bars
        box(x, 92, 3, 44, 0); box(x, 92, 1, 44, 2)
    box(76, 88, 88, 5, 3); box(76, 88, 88, 1, 4); box(76, 92, 88, 1, 0)
    # shells on the line, one mould repeated
    for i, x in enumerate(range(30, 226, 30)):
        box(x + 5, 16, 1, 12, 3)
        body = ["....444....", "...45554...", "...43334...", "...44444...", ".333444333.", ".343454343.", ".343444343.", ".33.444.33.", ".33.333.33.", ".3..444..3.",
                "....333....", "...44.44...", "...43.43...", "...43.43...", "...33.33...", "...44.44...", "..444.444.."]
        for j, row in enumerate(body):
            for k, ch in enumerate(row):
                if ch != ".":
                    a[28 + j, x + k] = int(ch) - 1 if not 76 < x < 160 else int(ch)
    box(0, 11, W, 6, 3); box(0, 11, W, 1, 5); box(0, 16, W, 1, 0)                   # conveyor
    for x in range(4, W, 10):
        box(x, 13, 3, 2, 1); a[13, x] = 5
    box(0, 0, W, 11, 0)
    for x in range(0, W, 40):                                                       # roof truss
        for i in range(9):
            a[1 + i, min(W - 1, x + i * 2)] = 2; a[1 + i, min(W - 1, x + 39 - i * 2)] = 2
    # pipes and gauges at the back, left and right of the furnace
    for x, y in ((22, 84), (186, 84)):
        box(x, y, 32, 52, 2); box(x, y, 32, 1, 4); box(x, y, 1, 52, 3); box(x + 31, y, 1, 52, 0)
        for k in range(3):
            box(x + 4, y + 6 + k * 14, 24, 9, 1); box(x + 4, y + 6 + k * 14, 24, 1, 0)
            for q in range(5):
                box(x + 6 + q * 4, y + 9 + k * 14, 2, 4, 3 if (q + k) % 3 else 5)
    # floor
    a[FLOOR:] = 10
    box(0, FLOOR, W, 1, 13); box(0, FLOOR + 1, W, 2, 11); box(0, FLOOR + 3, W, 1, 0)
    for x in range(0, W, 16):
        box(x, FLOOR + 1, 1, 15, 0); box(x + 1, FLOOR + 4, 1, 11, 11)
        for px in (4, 11):
            a[FLOOR + 7, x + px] = 0; a[FLOOR + 6, x + px] = 12
    box(0, FLOOR + 15, W, 1, 0)
    for x in range(-8, W, 12):
        for i in range(4):
            a[FLOOR + 17 + i, max(0, x + 5 - i):max(0, x + 11 - i)] = 14 if i < 3 else 15
    box(0, FLOOR + 22, W, 2, 0)
    # climbable magnet rails
    for x0 in (0, RIGHT):
        box(x0, 0, 16, FLOOR, 10); box(x0 + (0 if x0 else 15), 0, 1, FLOOR, 13)
        inner = 14 if x0 == 0 else 1
        box(x0 + (12 if x0 == 0 else 1), 0, 3, FLOOR, 12); box(x0 + (11 if x0 == 0 else 4), 0, 1, FLOOR, 0)
        for y in range(4, FLOOR, 12):
            box(x0 + (2 if x0 == 0 else 7), y, 7, 8, 11); box(x0 + (2 if x0 == 0 else 7), y, 7, 1, 12); box(x0 + (2 if x0 == 0 else 7), y + 7, 7, 1, 0)
            box(x0 + (12 if x0 == 0 else 1), y + 3, 3, 2, 15); a[y + 3, x0 + inner - 1:x0 + inner + 2] = 14
    return a
