"""Ferric Gharial (铁极恒河鳄) parts. Original art. Primitives and rules live in ../kit.py.

Facing left. Origin is the ground point under the pelvis. The jaws are a
horseshoe magnet, the bulb on the snout is its coil, the tail tip is the hook.
Indices 13 and 14 are the polarity lamps: one palette swap turns every lamp.
"""
import math
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import kit  # noqa: E402

kit.setup(200, 128, 104, 108)
from kit import X, Y, Canvas, ball, knee, limb, lit, local, poly, ramp  # noqa: E402

PALETTE = [
    (0, 0, 0),
    (16, 40, 48), (24, 80, 80), (48, 136, 112), (120, 200, 144), (216, 248, 200),     # 1-5 verdigris armour
    (32, 32, 48), (80, 80, 104), (144, 152, 176), (232, 232, 240),                     # 6-9 iron
    (104, 48, 16), (208, 128, 32), (255, 216, 104),                                     # 10-12 copper
    (176, 16, 48), (255, 88, 72), (255, 255, 240),                                      # 13-14 pole lamps, 15 white
]
POLES = {"red": PALETTE[13:15], "blue": [(24, 64, 208), (88, 184, 255)],
         "hot": [(232, 88, 0), (255, 216, 64)], "dead": [(56, 48, 64), (88, 80, 104)]}
IRON, COPPER, POLE = (7, 8, 9), (10, 11, 12), (13, 14, 15)
LIFT = {1: 2, 6: 7, 10: 11}


def rot(x, y, deg):
    """Turn (x, y) by deg. Positive lifts the back end, so a snout pointing left dips."""
    t = math.radians(deg)
    return x * math.cos(t) + y * math.sin(t), -x * math.sin(t) + y * math.cos(t)


def at(p, x, y, deg=0):
    dx, dy = rot(x, y, deg)
    return p[0] + dx, p[1] + dy


def shape(p, deg, *pts):
    return poly(*[at(p, x, y, deg) for x, y in pts])


def bounce(c, m, tone, skip=0):
    """Furnace light coming back up from the floor: a broken bright line just inside the lower edge."""
    up, down, left, right = kit.near(m)
    low = m & ~down & left & right & up
    c.fill(np.roll(low, -1, 0) & m & ((X.astype(int) + skip) % 4 != 0), tone)


def hide(c, m, p, dx=4, dy=3):
    """Crocodile scales: dark pits on the lit side, light bumps on the shaded side. They travel with the part."""
    gx, gy = np.floor(X - math.floor(p[0])).astype(int), np.floor(Y - math.floor(p[1])).astype(int)
    up, down, left, right = kit.near(m)
    at_ = m & up & down & left & right & (gy % dy == 0) & ((gx + 2 * (gy // dy % 2)) % dx == 0)
    a = c.a.copy()
    for src, dst in ((4, 3), (3, 4), (2, 3)):
        c.fill(at_ & (a == src), dst)


def rivet(c, p, hi=5, lo=1):
    c.px(p[0], p[1], hi)
    c.px(p[0], p[1] + 1, lo)


def rod(c, a, b, r0, r1, tones, outline, cuts=(.12, .70), flat=False, bands=(), blunt=True):
    m, n, s = limb(*a, *b, r0, r1, flat=flat)
    c.part(m, ramp(n, cuts, tones), outline, blunt=blunt)
    for d in bands:
        c.fill(m & (np.abs(s - d) < .5), outline)
    return m, n, s


def disc(c, p, r, tones, outline, pin=None):
    m, n = ball(*p, r, r)
    c.part(m, ramp(n, (.30, .80), tones), outline, blunt=True)
    if pin is not None:
        c.px(p[0] - .01, p[1] - .01, pin)


def coil(c, a, b, r0, r1):
    """Copper winding: bright and dark turns, never a flat brown tube."""
    m, n, s = limb(*a, *b, r0, r1, flat=True)
    idx = ramp(n, (.05, .62), COPPER)
    c.part(m, np.where((s % 3) < 1, 10, idx), 10)


# ---------------------------------------------------------------- limbs

def foot(c, x, y, far):
    g = (1, 2, 3) if far else (2, 3, 4)
    s = {"o": 1, "a": g[0], "b": g[1], "c": g[2], "k": 6, "m": 7 if far else 8, "l": 8 if far else 9}
    c.stamp(x - 11, y - 7, (".......oooooo..",
                            ".....oocccbbao.",
                            "...ookcbbbbbaao",
                            ".kkllokcbbbbaao",
                            "kllmmkllkbcbaao",
                            "kllkkllmkllkcao",
                            ".kk.kmmmkmmkooo",
                            "....kkkkkkkkkk."), s, own=True)


def leg(c, hip, ft, far=False, side=-1):
    ankle = (ft[0] + 1.5, ft[1] - 8)
    k = knee(*hip, *ankle, 13, 12, side)
    if far:
        rod(c, k, ankle, 2.6, 2.2, (6, 7, 7), 6)
        m, n, s = rod(c, hip, k, 5.6, 4.0, (1, 2, 3), 1, (.0, .45))
        hide(c, m, hip)
        bounce(c, m, 3)
        disc(c, k, 2.6, (10, 10, 11), 10)
        foot(c, round(ft[0]), round(ft[1]), True)
        return
    rod(c, k, ankle, 3.0, 2.4, IRON, 6, (-.1, .45), bands=(5,))
    m, n, s = rod(c, hip, k, 7.2, 4.6, (2, 3, 4, 5), 1, (-.12, .34, .92))
    c.fill(m & (np.abs(s - 8.5) < .5), 1)                                  # thigh guard, two plates
    c.fill(m & (np.abs(s - 9.5) < .5) & (n > .2), 5)
    hide(c, m, hip)
    bounce(c, m, 4)
    q = at(hip, 0, 3)
    rivet(c, (q[0] - 3, q[1])); rivet(c, (q[0] + 2, q[1] + 1))
    disc(c, k, 3.1, COPPER, 10, 10)
    foot(c, round(ft[0]), round(ft[1]), False)


def claw(c, h, deg, far, grip=0):
    t = (6, 7, 8) if far else (7, 8, 9)
    for i, a in enumerate((34 - grip, 4, -26 + grip)):
        b = at(h, 1, 0, deg)
        m = shape(b, deg + a, (0, -2.3), (-7, -2.6), (-13, 1.4), (-6, 2), (0, 2.3))
        v = local(*b, deg + a)[1]
        c.part(m, np.where(v < -.4, t[2], t[1]).astype(np.uint8), 6)
    disc(c, h, 2.8, t, 6)


def arm(c, sh, hand, far=False, side=1, deg=20, grip=0):
    """Thin upper arm, oversized coil gauntlet, three claws. The pauldron comes later."""
    e = knee(*sh, *hand, 11, 13, side)
    rod(c, sh, e, 2.6, 2.4, (6, 7, 7) if far else IRON, 6, bands=(4, 7))
    claw(c, hand, deg, far, grip)
    m, n, s = rod(c, e, at(hand, *[(e[i] - hand[i]) * .12 for i in (0, 1)]), 3.6, 5.6,
                  (1, 2, 3) if far else (2, 3, 4, 5), 1, (.0, .45) if far else (-.10, .36, .93))
    if far:
        hide(c, m, hand)
        bounce(c, m, 3)
        c.fill(m & (np.abs(s - 7) < 1), 10)
        c.fill(m & (np.abs(s - 6.5) < .5) & (n > .2), 11)
        return
    ring = m & (np.abs(s - 6.5) < 2)                                       # winding let into the gauntlet
    c.fill(ring, np.where((s % 2) < 1, 10, np.where(n > .5, 12, 11)).astype(np.uint8))
    c.fill(m & (np.abs(np.abs(s - 6.5) - 2.4) < .5), 1)
    hide(c, m & ~ring, hand)
    bounce(c, m & ~ring, 4)
    rivet(c, (e[0] * .3 + hand[0] * .7, e[1] * .3 + hand[1] * .7 - 1))
    disc(c, e, 2.5, IRON, 6, 6)


def lamp(c, p, glow=0):
    c.stamp(p[0] - 1.5, p[1] - 1.5, ("wpp", "pdd", "dd.") if not glow else ("wwp", "wpp", "ppd"), {"w": 15, "p": 14, "d": 13})


def pauldron(c, p, far=False, glow=0):
    m, n = ball(*p, 7.6 if not far else 6.4, 7.2 if not far else 6)
    if far:
        c.part(m, ramp(n, (.2, .7), (1, 2, 3)), 1)
        return
    c.part(m, ramp(n, (.10, .50, .90), (2, 3, 4, 5)), 1)
    v = Y - p[1]
    c.fill(m & (np.abs(v - 2.5 - .05 * (X - p[0]) ** 2) < .5), 1)          # iron hem under the cap
    c.fill(m & (v - 2.5 - .05 * (X - p[0]) ** 2 > .5), np.where(n > .1, 9, np.where(n > -.25, 8, 7)).astype(np.uint8))
    for d in (-5, 4):
        rivet(c, (p[0] + d, p[1] + 3.6), 6, 7)
    disc(c, at(p, -1, -1.2), 3.0, COPPER, 10)                              # polarity lamp in a copper seat
    lamp(c, at(p, -1, -1.2), glow)


# ---------------------------------------------------------------- tail

def tail(c, base, angles, hook=True):
    """Six shrinking links with a scute each, then the horseshoe magnet."""
    pts, r = [base], (6.4, 5.8, 5.0, 4.2, 3.6, 3.0)
    for i, a in enumerate(angles):
        d = 9.4 - i * .7
        pts.append((pts[-1][0] + d * math.cos(math.radians(a)), pts[-1][1] - d * math.sin(math.radians(a))))
    tip, a = pts[-1], angles[-1]
    if hook:
        magnet(c, tip, a)
    else:
        disc(c, tip, 2.4, COPPER, 10, 6)
    for i in range(5, -1, -1):
        p, q = pts[i], pts[i + 1]
        mid = ((p[0] + q[0]) / 2, (p[1] + q[1]) / 2)
        up = angles[i] + 90
        base_w, tall = r[i] * .75, r[i] + 5.4 - i * .4
        fin = poly(at(mid, -base_w, 0, angles[i]), at(mid, base_w, 0, angles[i]),
                   (mid[0] + tall * math.cos(math.radians(up)) + math.cos(math.radians(angles[i])) * 2,
                    mid[1] - tall * math.sin(math.radians(up)) - math.sin(math.radians(angles[i])) * 2))
        c.part(fin, np.where(local(*mid, angles[i])[0] < .5, 12, 11).astype(np.uint8), 10)
        m, n, s = limb(*p, *q, r[i], r[i] - .7)
        c.part(m, ramp(n, (-.12, .46, .93), (2, 3, 4, 5)), 1, blunt=True)
        hide(c, m, mid)
        bounce(c, m, 4, i)
        c.fill(m & (s < 1.6) & (n < .75), 1)                               # joint groove
        rivet(c, at(mid, .8, .6, angles[i]))
    return tip, a


def magnet(c, p, a):
    """Horseshoe opening away from the tail."""
    o = (p[0] + 7 * math.cos(math.radians(a)), p[1] - 7 * math.sin(math.radians(a)))
    u, v = local(*o, a)
    d = np.hypot(np.minimum(u, 0), v)
    m = (d < 6.6) & (d > 2.6) & (u < 6.5)
    n = lit(np.where(d > 4.6, u, -u), np.where(d > 4.6, v, -v), 3.0, a)
    c.part(m, ramp(n, (.25, .72), IRON), 6)
    c.fill(m & (u > 2.2), np.where(n > .55, 14, 13).astype(np.uint8))
    c.fill(m & (np.abs(u - 1.8) < .5), 6)
    disc(c, p, 2.4, COPPER, 10)


# ---------------------------------------------------------------- head

def head(c, p, deg, jaw, eye="open", glow=0):
    """p is the jaw hinge. The snout points left; deg tips it down, jaw opens it."""
    low = deg + jaw
    u, v = local(*p, low)
    m = shape(p, low, (3, 1), (3, 5), (-6, 6.2), (-32, 4.4), (-35, 2.6), (-34, .6), (-8, .8))
    c.part(m, np.where(v < 2, 9, np.where(v < 4.4, 8, 7)).astype(np.uint8), 6)            # lower rail
    for i in range(3):
        c.fill(m & (np.abs(u + 10 + i * 6) < .5) & (v > 2), 6)
        rivet(c, at(p, -13 - i * 6, 3, low), 9, 7)
    bounce(c, m, 9)
    for i in range(6):
        q = at(p, -8 - i * 4.4, .6, low)
        c.px(*q, 15); c.px(q[0], q[1] - 1, 9)
    tip = shape(p, low, (-29, -.4), (-29, 5), (-33.4, 5), (-36, 3), (-36, .4))
    c.part(tip, np.where(v < 2, 14, 13).astype(np.uint8), 6)
    u, v = local(*p, deg)
    m = shape(p, deg, (2, -2), (-10, -5.6), (-30, -4.6), (-34, -3), (-34, .4), (-6, 1.4), (2, 1.5))  # upper rail
    idx = np.where(v < -3.4, 5, np.where(v < -1.6, 4, np.where(v < -.4, 3, 2)))
    c.part(m, idx.astype(np.uint8), 1)
    c.fill(m & (np.abs(v + 1.2) < .5) & (u < -9), 1)                                         # rail split
    for i in range(3):
        c.fill(m & (np.abs(u + 13 + i * 6) < .5) & (v < -1.6), 1)
    for i in range(4):
        rivet(c, at(p, -10 - i * 6, -3, deg), 5, 2)
    for i in range(6):
        q = at(p, -7 - i * 4.4, 1.6, deg)
        c.px(*q, 15); c.px(q[0], q[1] + 1, 9)
    b = at(p, -33.5, -3.4, deg)                                                               # ghara: the snout coil
    m, n = ball(*b, 5.0, 4.6)
    k = local(*b, deg)[0]
    c.part(m, np.where((k % 3) < 1, 10, ramp(n, (.05, .55), COPPER)).astype(np.uint8), 10, blunt=True)
    cap = shape(b, deg, (-2.4, -2.2), (-2.4, 2.6), (-6.4, 2), (-6.4, -1.4))
    c.part(cap, np.where(n > .35, 15 if glow else 14, 14 if glow else 13).astype(np.uint8), 6)
    m = shape(p, deg, (7.5, -6), (3, -10), (-4.5, -10.5), (-10, -6.4), (-10, .5), (-3, 3.4), (5.5, 4), (8.5, 0))  # skull
    u, v = local(*p, deg)
    n = lit(u / 11, (v + 3) / 8, .75, deg)
    c.part(m, ramp(n, (.14, .52, .90), (2, 3, 4, 5)), 1)
    hide(c, m, p)
    bounce(c, m, 4)
    rivet(c, at(p, -2.5, -2, deg)); rivet(c, at(p, 5.6, -3, deg))
    m = shape(p, deg, (8, -7.5), (2.5, -12), (-6, -10.6), (-10.5, -6.6), (-3.5, -7.2), (3, -5.8))   # brow plate
    c.part(m, np.where(local(*p, deg)[1] < -9.6, 9, 8).astype(np.uint8), 6)
    for d in (-6, -1, 4):
        rivet(c, at(p, d, -8.2, deg), 9, 7)
    e = at(p, -6.4, -4.9, deg)
    if eye == "open":
        c.stamp(e[0] - 1.5, e[1] - .5, ("kkkkk", "kwpdk", ".kkk."), {"k": 6, "w": 15, "p": 14, "d": 13})
    else:
        c.stamp(e[0] - 1.5, e[1] - .5, ("kkkkk", ".777."), {"k": 6, "7": 7})
    disc(c, at(p, 1.6, .6, deg), 3.0, COPPER, 10, 10)                                         # jaw hinge
    return at(p, -40, -2, deg)


# ---------------------------------------------------------------- body

def neck(c, a, b):
    m, n, s = limb(*a, *b, 5.6, 4.6)
    c.part(m, np.where((s % 3) < 1, 6, ramp(n, (.05, .55), IRON)).astype(np.uint8), 6)


def torso(c, hip, chest, lean, core="on"):
    """Narrow iron waist between a big rib cage and the pelvis: the boss silhouette rule."""
    rod(c, hip, chest, 4.2, 4.8, IRON, 6, flat=True, bands=(3, 6, 9))
    m, n = ball(hip[0], hip[1], 8.6, 6.8)                                                     # pelvis
    c.part(m, ramp(n, (.10, .50, .90), (2, 3, 4, 5)), 1, blunt=True)
    c.fill(m & (np.abs(Y - hip[1] - 1.5) < .5), 1)
    hide(c, m, hip)
    bounce(c, m, 4)
    rivet(c, (hip[0] + 4, hip[1] - 2)); rivet(c, (hip[0] + 6, hip[1] + 2.5))
    back = lean - 90
    for i, (d, h) in enumerate(((13, 8), (6, 10), (-1.5, 9.5), (-8, 7))):                     # scutes: transformer fins
        q = at(chest, d, 0, back)
        fin = shape(q, back, (3.4, -7), (-3.4, -8), (4.2, -10 - h))
        c.part(fin, np.where(local(*q, back)[0] < .4, 12, 11).astype(np.uint8), 10)
        c.px(*at(q, 2, -9.5, back), 12); c.px(*at(q, -.6, -9, back), 11)
    u, v = local(*chest, back)
    m = (u / 12.6) ** 2 + (v / 11.2) ** 2 <= 1
    n = lit(u / 12.6, v / 11.2, np.sqrt(np.clip(1 - (u / 12.6) ** 2 - (v / 11.2) ** 2, .02, 1)), back)
    c.part(m, ramp(n, (.05, .46, .88), (2, 3, 4, 5)), 1)                                      # rib cage
    c.fill(m & (np.abs(v + 3.2 - .02 * u ** 2) < .5), 1)
    c.fill(m & (np.abs(v + 2.2 - .02 * u ** 2) < .5) & (n > .2), 5)
    hide(c, m, chest)
    for d in (-7, -2.5, 2, 6.5):
        rivet(c, at(chest, d, -.6 + .02 * d * d, back))
    belly = ((u - 1) / 9.8) ** 2 + ((v - 6.5) / 5.6) ** 2 <= 1                                # iron breastplate
    c.part(belly & (v > 1.5), ramp(n, (-.25, .15), IRON), 6)
    bounce(c, belly & (v > 1.5), 9)
    for d in (-6, 5):
        c.fill(belly & (v > 2.5) & (np.abs(u - d) < .5), 6)
    q = at(chest, -.5, 5.6, back)                                                             # arbitration core
    disc(c, q, 4.0, COPPER, 10)
    m, n = ball(*q, 2.6, 2.6)
    c.part(m, ramp(n, (.35, .75), {"on": POLE, "off": (6, 7, 7)}[core]), 6)


TAIL_IDLE = (4, 30, 62, 92, 122, 156)


def frame(hip=(6, -29), lean=42, head_=(-17, -39), nod=14, jaw=7, near=(13, 0), far=(-9, 0), nhand=(-9, -15),
          fhand=(-26, -21), ndeg=50, fdeg=28, tail_=TAIL_IDLE, hook=True, eye="open", glow=0, core="on",
          nside=1, fside=1, grip=0, leg_side=-1):
    c = Canvas(LIFT)
    t = math.radians(lean)
    chest = (hip[0] - 15 * math.sin(t), hip[1] - 15 * math.cos(t))
    fsh, nsh = at(chest, -5, -3), at(chest, 3.5, -4)
    c.tail = tail(c, at(hip, 5, -1), tail_, hook)
    arm(c, fsh, fhand, True, fside, fdeg, grip)
    pauldron(c, fsh, True)
    leg(c, at(hip, -4, 1), far, True, leg_side)
    torso(c, hip, chest, lean, core)
    leg(c, at(hip, 3, 1), near, False, leg_side)
    neck(c, at(chest, -6, -3), at(head_, 5, -1))
    c.muzzle = head(c, head_, nod, jaw, eye, glow)
    arm(c, nsh, nhand, False, nside, ndeg, grip)
    pauldron(c, nsh, glow=glow)
    c.chest = chest
    return c
