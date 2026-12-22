"""Original 240x160 scrap canyon backdrop for the demo. Muted so the actor leads."""
import math
import numpy as np

PAL = [(200, 168, 120), (184, 144, 104), (160, 120, 88), (128, 96, 80), (96, 72, 72), (72, 56, 64), (48, 40, 56),
       (104, 104, 104), (144, 136, 120), (72, 72, 80), (40, 40, 48), (160, 88, 48), (112, 56, 40), (208, 176, 96), (24, 24, 32), (216, 192, 144)]
W, H, FLOOR = 240, 160, 128


def render():
    a = np.zeros((H, W), np.uint8)
    yy, xx = np.mgrid[0:H, 0:W]
    a[:] = 15
    for y0, lo in ((22, 0), (52, 1), (84, 2)):                   # dusk bands with a dithered seam
        a[yy >= y0] = lo
        a[(yy >= y0 - 3) & (yy < y0) & ((xx + yy) % 2 == 0)] = lo
    sun = (xx - 176) ** 2 + (yy - 40) ** 2 < 15 ** 2
    a[sun] = 15
    # mesas
    for x0, x1, top, c in ((-10, 52, 62, 2), (40, 92, 74, 2), (150, 214, 66, 2), (200, 260, 54, 2)):
        slope = np.clip((yy - top) // 5, 0, 6)
        a[(xx >= x0 - slope) & (xx < x1 + slope) & (yy >= top)] = c
        a[(xx >= x1 - 9 + slope) & (xx < x1 + slope) & (yy >= top)] = 3
        a[(xx >= x0 - slope) & (xx < x1 + slope) & (yy >= top) & (yy < top + 2)] = 1
    # press line: gantry, hanging electromagnet, chimney
    def box(x, y, w, h, c):
        a[max(0, y):y + h, max(0, x):x + w] = c
    for x in (18, 98):
        box(x, 40, 7, 90, 4); box(x + 5, 40, 2, 90, 5)
        for y in range(48, 128, 12):
            for i in range(7):
                a[y + i, x + (i if (y // 12) % 2 else 6 - i)] = 3
    box(10, 34, 104, 7, 4); box(10, 40, 104, 2, 5); box(10, 34, 104, 1, 3)
    for x in range(14, 112, 8):
        a[37, x] = 3
    box(58, 41, 2, 22, 5)
    box(50, 63, 18, 6, 5); box(52, 61, 14, 2, 4); box(50, 69, 18, 2, 12)
    for i, (x, y) in enumerate(((52, 71), (57, 72), (62, 71), (55, 75), (60, 76))):
        box(x, y, 5, 3, (3, 4)[i % 2])
    box(206, 30, 12, 98, 4); box(214, 30, 4, 98, 5); box(204, 28, 16, 4, 5)
    for y in (44, 60, 76):
        box(206, y, 12, 2, 12)
    # scrap heap: overlapping plates, lit from above
    rng = np.random.default_rng(5)
    for k in range(120):
        x = int(rng.integers(-8, 240)); hgt = 20 + 9 * math.sin(x / 23) + 6 * math.sin(x / 9.5)
        y = int(FLOOR - rng.random() * hgt); w, h = int(rng.integers(6, 18)), int(rng.integers(3, 8))
        box(x, y, w, FLOOR - y, 5); box(x, y, w, h, (4, 5, 6, 4)[k % 4]); box(x, y, w, 1, (3, 4, 5, 12)[k % 4])
    box(0, FLOOR - 4, W, 4, 6)
    # floor: 16 px steel deck
    a[FLOOR:] = 9
    a[FLOOR] = 8
    a[FLOOR + 1:FLOOR + 3] = 7
    a[FLOOR + 3] = 14
    for x in range(0, W, 16):
        a[FLOOR + 1:FLOOR + 3, x] = 10
        a[FLOOR + 4:FLOOR + 18, x] = 10; a[FLOOR + 4:FLOOR + 18, x + 1] = 7
        for px, py in ((4, 7), (12, 7), (4, 15), (12, 15)):
            a[FLOOR + py, x + px] = 14; a[FLOOR + py - 1, x + px] = 7
    a[FLOOR + 18:] = 10
    a[FLOOR + 18] = 14
    for x in range(-8, W, 12):                                    # worn hazard strip
        for i in range(5):
            s = slice(max(0, x + 5 - i), max(0, x + 11 - i))
            a[FLOOR + 20 + i, s] = 13 if i < 4 else 11
    a[FLOOR + 26:] = 14
    return a
