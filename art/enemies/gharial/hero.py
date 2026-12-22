"""The player's stand-in and every effect: a white test body, one of the line's own standard frames.

It is an original figure and does not copy Zero. Facing left like the boss, ground at y = 0.
"""
import math

import draw                                                                         # sets the canvas size first
import kit
import numpy as np
from draw import at, shape
from kit import X, Y, Canvas, ball, knee, limb, ramp

PALETTE = [
    (255, 0, 255),
    (16, 16, 40), (40, 48, 88), (80, 96, 144),                                      # 1-3 undersuit
    (112, 136, 176), (184, 208, 232), (248, 252, 255),                              # 4-6 white shell
    (0, 88, 136), (24, 176, 216), (152, 248, 240),                                  # 7-9 cyan
    (200, 72, 16), (255, 168, 40), (255, 240, 152),                                 # 10-12 fire and sparks
    (88, 80, 104), (160, 152, 176), (224, 48, 72),                                  # 13-14 dust, 15 alarm
]
LIFT = {1: 2}
SHELL, SUIT, FAR = (4, 5, 6), (2, 3, 3), (2, 4, 5)


def bone(c, a, b, r0, r1, tones, cuts=(.1, .62), flat=False):
    m, n, s = limb(*a, *b, r0, r1, flat=flat)
    c.part(m, ramp(n, cuts, tones), 1, blunt=not flat)
    return m, n, s


def boot(c, k, ft, tones, toe=0):
    a = (ft[0] + .5, ft[1] - 3)
    bone(c, k, a, 2.2, 3.0, tones)
    x, y = ft
    m = shape((x, y), toe, (-6, 0), (-6, -2), (-3, -4.2), (3, -4.2), (3.6, 0))
    c.part(m, np.where(local_y(x, y, toe) < -2.4, tones[2], tones[1]).astype(np.uint8), 1)
    c.fill(m & (local_y(x, y, toe) > -1), 7)


def local_y(x, y, deg):
    return kit.local(x, y, deg)[1]


def body(hip=(0, -13), lean=6, head_=(0, 0), nod=0, near=(4, 0), far=(-4, 0), nh=(-5, -14), fh=(4, -13), toe=(0, 0), blade=None, gun=False, eye=True):
    c = Canvas(LIFT)
    t = math.radians(lean)
    neck = (hip[0] - 9 * math.sin(t), hip[1] - 9 * math.cos(t))
    hd = (neck[0] - 1 + head_[0], neck[1] - 5 + head_[1])
    fs, ns = at(neck, -2.5, 2, -lean), at(neck, 2.5, 2.2, -lean)
    e = knee(*fs, *fh, 5, 5, 1)
    bone(c, fs, e, 1.5, 1.5, SUIT)
    bone(c, e, fh, 1.7, 2.3, FAR)
    hf, hn = at(hip, -1.5, 0), at(hip, 1.8, 0)
    k = knee(*hf, far[0] + .5, far[1] - 3, 6, 6, -1)
    bone(c, hf, k, 2.4, 2.0, SUIT)
    boot(c, k, far, FAR, toe[1])
    m = shape(hip, -lean, (-3.6, 1.5), (-3, -3), (3, -3), (4, 1.5))                 # waist
    c.part(m, 2, 1)
    m = shape(neck, -lean, (-5.2, 1), (-3.4, -1.4), (3.6, -1.2), (4.8, 2), (2.8, 6.4), (-3.4, 6.4))
    c.part(m, np.where(X - neck[0] + (Y - neck[1]) * .7 < 1.5, 6, 5).astype(np.uint8), 1, bevel=(None, 4))
    p = at(neck, -2.6, 2.4, -lean)
    c.stamp(p[0] - 1, p[1] - 1, ("cl", "dc"), {"c": 8, "l": 9, "d": 7})             # chest lamp
    k = knee(*hn, near[0] + .5, near[1] - 3, 6, 6, -1)
    bone(c, hn, k, 2.7, 2.2, SUIT)
    boot(c, k, near, SHELL, toe[0])
    m = shape(hd, nod, (2.5, -2.5), (7.5, -7), (6.5, -1), (3, 1.5))                 # rear fin
    c.part(m, 8, 7, bevel=(9, None))
    m, n = ball(*hd, 4.7, 4.5)
    c.part(m, ramp(n, (.0, .5), SHELL), 1)
    v = shape(hd, nod, (-5, -1.4), (.4, -1.8), (.8, 1.2), (-4.4, 1.6))
    c.fill(v & m, 7 if not eye else 8)
    if eye:
        c.px(*at(hd, -3.4, -.8, nod), 9)
    e = knee(*ns, *nh, 5.2, 5.2, 1)
    bone(c, ns, e, 1.6, 1.6, SUIT)
    if blade is not None:                                                           # sabre in the near hand
        a, L = blade
        b = at(nh, -L, 0, a)
        m, n, s = limb(*at(nh, -2, 0, a), *b, 1.6, .8)
        c.part(m, np.where(np.abs(kit.local(*nh, a)[1]) < .6, 6, 9).astype(np.uint8), 8)
    bone(c, e, nh, 1.9, 2.9 if gun else 2.5, SHELL)
    if gun:
        b = at(nh, -4, 0, math.degrees(math.atan2(-(nh[1] - e[1]), -(nh[0] - e[0]))) * 0)
        bone(c, nh, b, 2.4, 2.2, (7, 8, 9), flat=True)
    m, n = ball(*ns, 2.9, 2.7)
    c.part(m, ramp(n, (.1, .66), (7, 8, 9)), 1)
    return c


FR, NAMES = [], []


def add(name, **k):
    NAMES.append(name)
    FR.append(body(**k))
    return len(FR) - 1


STAND = dict(hip=(0, -13), lean=6, near=(4, 0), far=(-4, 0), nh=(-4, -13), fh=(-8, -15))


def build():
    a = lambda n, **k: add(n, **{**STAND, **k})
    a("idle0"); a("idle1", hip=(0, -12.4), nh=(-4, -12), fh=(-8, -14))
    for n, (nf, ff, h) in enumerate([((-7, -1), (8, -4), -13), ((-3, 0), (5, -7), -12.4), ((3, 0), (-1, -6), -14), ((8, -4), (-7, -1), -13), ((5, -7), (-3, 0), -12.4), ((-1, -6), (3, 0), -14)]):
        s = [1, .5, -.4, -1, -.5, .4][n]
        a(f"run{n}", hip=(0, h), lean=16, near=nf, far=ff, nh=(-1 + 6 * s, -14 - abs(s)), fh=(-3 - 6 * s, -15 + abs(s)), toe=(-34 if nf[1] < -3 else 0, -34 if ff[1] < -3 else 0))
    a("jump", hip=(0, -15), lean=2, near=(4, -1), far=(-3, -6), nh=(6, -20), fh=(-7, -23), toe=(-40, -10))
    a("fall", hip=(0, -15), lean=4, near=(5, -3), far=(-5, -2), nh=(7, -25), fh=(-8, -25), toe=(-20, -10))
    a("dash", hip=(2, -10), lean=48, near=(13, -1), far=(-3, 0), nh=(4, -8), fh=(-10, -9), toe=(-24, 0), head_=(-1, 2))
    a("wall", hip=(2, -14), lean=-6, near=(3, -1), far=(-6, -6), nh=(7, -13), fh=(-7, -25), toe=(-20, 60))
    a("cut0", hip=(1, -12), lean=-6, near=(6, 0), far=(-5, 0), nh=(8, -20), fh=(-6, -15), blade=(120, 15))
    a("cut1", hip=(-3, -11), lean=22, near=(6, 0), far=(-9, 0), nh=(-12, -14), fh=(4, -13), blade=(8, 16))
    a("cut2", hip=(-2, -11), lean=12, near=(6, 0), far=(-8, 0), nh=(-11, -20), fh=(4, -13), blade=(-34, 16))
    a("cut3", hip=(-3, -10), lean=30, near=(7, 0), far=(-10, 0), nh=(-12, -9), fh=(5, -14), blade=(26, 17))
    a("air0", hip=(0, -15), lean=-4, near=(4, -4), far=(-4, -7), nh=(7, -23), fh=(-7, -17), toe=(-30, 0), blade=(120, 15))
    a("air1", hip=(0, -15), lean=20, near=(5, -5), far=(-4, -7), nh=(-10, -16), fh=(6, -18), toe=(-30, 0), blade=(14, 16))
    a("shoot", near=(5, 0), far=(-5, 0), nh=(-11, -18), fh=(-6, -14), gun=True)
    a("airshoot", hip=(0, -15), lean=2, near=(4, -2), far=(-3, -6), nh=(-11, -19), fh=(-6, -15), toe=(-30, -10), gun=True)
    a("hurt", hip=(2, -13), lean=-20, near=(6, 0), far=(-5, -4), nh=(4, -24), fh=(-9, -20), head_=(1, 0), nod=-20, eye=False, toe=(0, 30))
    a("held", hip=(2, -14), lean=-10, near=(6, -3), far=(-1, -4), nh=(-4, -18), fh=(-6, -17), nod=16, toe=(-40, -30))
    a("down", hip=(3, -6), lean=52, near=(11, 0), far=(-2, 0), nh=(-6, -2), fh=(-11, -2), head_=(-1, 3), nod=20, eye=False)
    return FR


# ------------------------------------------------------------------ effects
def arc(a0, a1, R, thick, cx=0, cy=-16, tones=(8, 9, 6)):
    """Sabre trail: thin at the tail, full at the blade."""
    c = Canvas()
    ang = np.degrees(np.arctan2(-(Y - cy), -(X - cx)))
    f = (ang - a0) / (a1 - a0)
    r = np.hypot((X - cx) / 1.15, Y - cy)
    w = thick * np.sqrt(np.clip(f, 0, 1))
    m = (f >= 0) & (f <= 1) & (r <= R) & (r >= R - w)
    u = (R - r) / np.maximum(w, .1)
    c.part(m, np.where(u < .22, tones[2], np.where(u < .6, tones[1], tones[0])).astype(np.uint8))
    return c


def dots(pts, big=False):
    c = Canvas()
    for x, y, k in pts:
        c.px(x, y, k)
        if big:
            c.px(x + 1, y, k); c.px(x, y + 1, k)
    return c


def star(r, tones=(10, 11, 12, 6), spikes=8, seed=1):
    c, a, d = Canvas(), np.arctan2(Y, X), np.hypot(X, Y)
    e = r * (.62 + .38 * np.cos(a * spikes / 2 + seed) ** 2)
    for k, t in zip((1, .74, .5, .28), tones):
        c.fill(d < e * k, t)
    return c


def smoke(r, hollow, tones=(13, 14, 5)):
    c = Canvas()
    for i in range(5):
        t = i * 2 * math.pi / 5 + .6
        m, n = ball(math.cos(t) * r * .55, math.sin(t) * r * .45, r * .55, r * .5)
        c.fill(m, ramp(n, (-.1, .55), tones))
    if hollow:
        c.a[np.hypot(X, Y * 1.1) < r * hollow] = 0
    return c


def bolt(w, h, tones):
    c = Canvas()
    m, n = ball(0, 0, w / 2, h / 2)
    c.fill(m, tones[0])
    for k, t in ((.74, tones[1]), (.44, tones[2])):
        c.fill(ball(-w * .08, 0, w / 2 * k, h / 2 * k)[0], t)
    return c


def wing(n):
    """Flare Wing shot: a burning feather."""
    c = Canvas()
    for i in range(3):
        y = -6 + 6 * i
        m = shape((0, 0), 0, (-10 + abs(y) * .7, y * .4), (6 + (n + i) % 2 * 3, y - 2), (2, y * .8 + 1), (8 - (n + i) % 2 * 3, y + 3))
        c.fill(m, (10, 11, 10)[i])
    c.fill(shape((0, 0), 0, (-10, 0), (2, -3), (6, 0), (2, 3)), 11)
    c.fill(shape((0, 0), 0, (-9, 0), (-1, -2), (2, 0), (-1, 2)), 12)
    return c


def zig(n):
    rng, c, y = np.random.default_rng(n + 3), Canvas(), 0
    for x in range(-14, 15):
        c.px(x, y, 9); c.px(x, y + 1, 8)
        if x % 3 == 0:
            s = int(rng.integers(-3, 4)); y0 = y; y = max(-7, min(7, y + s))
            for k in range(min(y0, y), max(y0, y) + 1):
                c.px(x + 1, k, 6)
    return c


def core(n):
    """Arbitration core: taken out whole, never broken."""
    c = Canvas(LIFT)
    c.part(poly_oct(6.2), 5, 1, bevel=(6, 4))
    c.fill(poly_oct(3.4), 7); c.fill(poly_oct(2.4 + .6 * (n % 2)), 8); c.px(-1, -1, 9); c.px(0, -1, 9)
    return c


def poly_oct(r):
    return (np.abs(X) + np.abs(Y) < r * 1.35) & (np.abs(X) < r) & (np.abs(Y) < r)


def effects():
    o, clips = [], {}

    def clip(name, frames, ticks):
        clips[name] = [[len(o) + i, ticks] for i in range(len(frames))]
        o.extend(frames)
    clip("cut1", [arc(-70, 30, 25, 8), arc(-20, 34, 25, 4)], 3)
    clip("cut2", [arc(50, -48, 27, 9), arc(4, -52, 27, 4)], 3)
    clip("cut3", [arc(-100, 44, 30, 11), arc(-10, 48, 30, 6)], 4)
    clip("cut4", [arc(-90, 40, 27, 9, 0, -17), arc(-10, 44, 27, 4, 0, -17)], 3)
    clip("spark", [star(5), dots([(-6, -3, 12), (5, -5, 11), (6, 4, 12), (-4, 5, 11), (0, -7, 12)], True), dots([(-9, -4, 10), (8, -7, 10), (9, 6, 11), (-6, 7, 10)])], 3)
    clip("hit", [star(9, (8, 9, 6, 6)), star(12, (7, 8, 9, 6), 6, 2), dots([(-11, -5, 9), (10, -8, 9), (11, 7, 8), (-8, 9, 8), (0, -12, 9)], True)], 3)
    clip("clang", [star(8), dots([(-8, -6, 12), (7, -8, 6), (9, 3, 12), (-6, 6, 11), (1, -10, 6), (3, 8, 11)], True), dots([(-11, -5, 11), (10, -9, 11), (12, 7, 10), (-8, 10, 10)], True)], 3)
    clip("parry", [star(14, (8, 9, 6, 6), 4), star(18, (7, 8, 9, 6), 4), star(11, (7, 8, 9, 9), 4)], 4)
    clip("dust", [smoke(4, 0), smoke(6, .3), smoke(7, .6), smoke(7, .82)], 4)
    clip("steam", [smoke(4, 0, (14, 5, 6)), smoke(6, 0, (14, 5, 6)), smoke(8, .4, (14, 5, 6)), smoke(8, .7, (14, 5, 5))], 5)
    clip("blast", [star(8), star(14, seed=2), smoke(13, .35, (10, 11, 12)), smoke(14, .62, (13, 10, 11)), smoke(14, .8, (13, 13, 14))], 4)
    clip("arc", [zig(0), zig(1), zig(2)], 3)
    clip("normal", [bolt(8, 5, (7, 8, 6)), bolt(8, 6, (8, 9, 6))], 3)
    clip("semi", [bolt(16, 9, (7, 8, 6)), bolt(15, 10, (8, 9, 6))], 3)
    clip("full", [bolt(23, 15, (7, 8, 6)), bolt(21, 16, (8, 9, 6))], 3)
    clip("flare", [wing(0), wing(1)], 4)
    clip("core", [core(0), core(1)], 12)
    return o, clips


# frame lists by situation
MOTIONS = {"idle": [[0, 24], [1, 24]], "run": [[i, 5] for i in range(2, 8)]}
