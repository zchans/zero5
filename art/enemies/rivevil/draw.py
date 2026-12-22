"""Rivevil (铆象) parts. Original art. Primitives and rules live in ../kit.py.

Facing left. Origin is the ground point under the thorax/abdomen joint.
Order of materials from muzzle to tail: brass cup, steel barrel, brass clamp,
steel sleeve, brass flange, violet helmet, dark bellows, steel gearbox with a
brass hub, steel hinge, violet plates on a brass rim, steel belly and nozzle. Two parts of
one material never touch, and no part is thinner than 3 px with its outline.
"""
import math
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from kit import H, PX, PY, W, X, Y, Canvas, ball, knee, limb, lit, local, ramp  # noqa: E402,F401

PALETTE = [  # index 0 is transparent. Channels are multiples of 8 or 255, so BGR555 keeps them
    (0, 0, 0),
    (48, 16, 72), (96, 40, 144), (144, 80, 208), (200, 144, 248), (240, 224, 255),   # 1-5 shell
    (32, 40, 56), (88, 96, 120), (152, 168, 184), (232, 240, 240),                   # 6-9 steel
    (120, 48, 16), (216, 120, 16), (255, 208, 72),                                    # 10-12 brass / heat
    (255, 112, 24), (216, 32, 32), (255, 255, 240),                                   # 13-15 fire, eye, white
]
SHELL, STEEL, BRASS = (1, 2, 3, 4, 5), (6, 7, 8, 9), (10, 11, 12)
LIFT = {1: 2, 6: 7, 10: 11}


def tube(c, x0, y0, x1, y1, r, tones, outline, r1=None, bands=()):
    """Square-cut cylinder: light top edge, base, dark underside. bands are ring grooves."""
    m, n, s = limb(x0, y0, x1, y1, r, r if r1 is None else r1, flat=True)
    c.part(m, ramp(n, (.12, .72), tones), outline, blunt=r1 is not None)
    for b in bands:
        c.fill(m & (np.abs(s - b) < .5), outline)
    return m, n, s


def disc(c, x, y, r, tones, outline, pin):
    """Joint: a flat round cap with a lit rim and a dark pin."""
    m, n = ball(x, y, r, r)
    c.part(m, ramp(n, (.35, .80), tones), outline, blunt=True)
    c.px(x - .01, y - .01, pin)


# ---- wing case: three overlapping plates, each a part with its own light

PLATES = ((-14.5, -5.0), (-5.0, 5.0), (5.0, 17))   # front, middle, rear along the dome


def shell(c, hx, hy, deg, far=False, heat=0):
    """Hinged at the front end of its rim (hx, hy), like a real beetle."""
    ox, oy = 12.5, -2
    u, v = local(hx, hy, deg)
    u, v = u - ox, v - oy
    t = math.radians(deg)

    def spot(pu, pv, idx):
        lx, ly = pu + ox, pv + oy
        c.px(hx + lx * math.cos(t) + ly * math.sin(t), hy - lx * math.sin(t) + ly * math.cos(t), idx)

    rx = np.where(u < 0, 13.4, 14.6)
    top = 12.6
    if far:
        f = (np.abs(u) / rx) ** 2 + (np.abs(v) / np.where(v < 0, top, 3)) ** 2
        nz = np.sqrt(np.clip(1 - np.minimum(f, 1), .02, 1))
        c.part(f <= 1, ramp(lit(u / rx, v / top, nz, deg), (.3, .75), (1, 2, 3)), 1)
        return
    bow = .045 * (v + 3) ** 2                           # plate edges curve with the dome
    for i in (2, 1, 0):                                 # rear first: each plate laps the next
        a, b = PLATES[i]
        k = (u - a) / (b - a)
        swell = (.90, .94, .90)[i] + (.12, .12, .10)[i] * np.clip(k, 0, 1)   # trailing edge stands proud
        f = (np.abs(u) / (rx * (1 if i else .97))) ** 2.05 + (np.abs(v) / (top * swell)) ** 2.05
        m = (f <= 1) & (v < .3) & (u < b - bow * (.6 if i < 2 else 0))
        if i:
            m &= u > a - 3
        nx = u / rx * .75 + (k - .42) * .95             # own curvature, not only the dome's
        ny = v / top
        n = lit(nx, ny, np.sqrt(np.clip(1.15 - (u / rx) ** 2 * .6 - ny ** 2, .05, 1)), deg)
        idx = ramp(n, (.20, .66, .955), (2, 3, 4, 5))
        idx[(k > .84) & (n < .93)] = 2                  # shade under the lip, then the outline
        skirt = np.abs(v + 4.1 + .012 * u ** 2) < .5    # groove: upper plate, lower skirt
        idx[skirt] = 2
        idx[np.abs(v + 3.1 + .012 * u ** 2) < .5] = 4   # lit lip of the skirt
        idx[(v > -1.2) & (idx > 2)] = 3                 # and the shade above the rim
        c.part(m, idx, 1)
        bolt = (-9, .6, 9.4)[i]
        spot(bolt, -2.4, 5); spot(bolt, -1.4, 1)
    for i, edge in enumerate((PLATES[1][1], PLATES[0][1])):   # seams double as the heat gauge
        if heat > i:
            seam = (np.abs(u - (edge - bow * .6) - .3) < .62) & (v < .2) & ((np.abs(u) / rx) ** 2 + (v / top) ** 2 < 1)
            c.fill(seam, 13)
            c.fill(seam & (v > -7.5) & (v < -2), 12)
    # brass rim, one block under each plate
    for a, b in ((-12.4, -6.2), (-4.3, 3.8), (5.7, 13.6)):
        m = (u > a) & (u < b) & (v > .9) & (v < 3.3)
        c.part(m, ramp(v, (0, 1.9), (12, 12, 11)), 10)
        if deg == 0:
            c.fill(m & (v < 1.9), 12)
            for x in range(math.ceil(a) + 1, math.floor(b), 3):     # rivet row: lit head, dark foot
                spot(x, 1.2, 15); spot(x, 2.2, 10)
    if heat > 2:
        c.fill((np.abs(v - .5) < .5) & (u > -12) & (u < 13.6), 13)


# ---- legs: hip cap, violet thigh, brass knee, steel shin with a cuff, two-part foot

def leg(c, hipx, hipy, footx, footy, side, bones, far=False):
    ax, ay = footx, footy - 3.2
    kx, ky = knee(hipx, hipy, ax, ay, *bones, side)
    fx, fy = round(footx), round(footy)
    if far:                                             # same build, two tones, no highlights
        m, n, _ = limb(kx, ky, ax, ay, .95, .8)
        c.part(m, 7, 6)
        m, n, _ = limb(hipx, hipy, kx, ky, 1.7, 1.3)
        c.part(m, ramp(n, (.45,), (1, 2)), 1)
        c.stamp(fx - 3, fy - 3, (".nnn.", "nnnnn", "sssss"), {"n": 10, "s": 6}, own=True)
        return
    m, n, s = limb(kx, ky, ax, ay, 1.1, 1.0)
    c.part(m, ramp(n, (.2, .7), (7, 8, 9)), 6)
    m, n, _ = limb(hipx, hipy, kx, ky, 2.6, 1.7)
    c.part(m, ramp(n, (.1, .52, .93), (2, 3, 4, 5)), 1, blunt=True)
    disc(c, kx, ky, 1.75, (10, 11, 12), 10, 10)
    c.stamp(fx - 4, fy - 5, ("..oooo..", ".obbaao.", "obbaaano", "smllmmgs", ".ssssss."),
            {"o": 10, "b": 12, "a": 11, "n": 10, "s": 6, "g": 7, "m": 8, "l": 9}, own=True)


# ---- head: helmet, visor with eye, jaw, neck bellows, snout in five pieces

def snout(c, x, y, aim, recoil, heat, glow):
    t, h = math.radians(aim), math.radians(aim * .45)
    vx, vy, ux, uy = -math.cos(h), math.sin(h), -math.cos(t), math.sin(t)

    def on(d):
        return x + vx * d, y + vy * d

    sx, sy = on(11)
    L = 9.8 - recoil                                    # only the barrel telescopes
    ex, ey = sx + ux * L, sy + uy * L
    m, n, s = limb(sx, sy, ex, ey, 1.35, 1.35)
    idx = ramp(n, (.1, .72), (7, 8, 9))
    idx = np.where((s % 2) < .9, np.where(idx == 9, 8, 7), idx)     # recoil spring coils
    if heat:
        idx = np.where(s <= L * min(1, heat), ramp(n, (.05, .7), (14, 13, 12)), idx)
    c.part(m, idx, 10 if heat >= 1 else 6)
    tube(c, *on(6.6), *on(9.8), 2.4, (7, 8, 9), 6)     # steel sleeve
    tube(c, *on(10), *on(11.6), 2.7, BRASS, 10)       # clamp ring, sleeve to barrel
    hot = (14, 13, 12) if heat >= 1 else BRASS
    fire = (13, 12, 15)
    tube(c, ex + ux * .4, ey + uy * .4, ex + ux * 3.6, ey + uy * 3.6, 1.9, fire if glow else hot, 13 if glow else 10, r1=2.7)
    if not glow:                                        # bore of the flared rivet cup
        for d in (-.6, .6):
            c.px(ex + ux * 3.2 - uy * d, ey + uy * 3.2 + ux * d, 12 if heat >= 1 else 6)
    # elbowed antenna on its own socket
    jx, jy = on(8.2)
    jx, jy = jx + .5, jy - 3
    c.px(jx, jy, 11); c.px(jx + 1, jy, 10)
    for px, py, idx in ((0, -1, 7), (-1, -2, 7), (-2, -3, 8), (-3, -4, 7), (-4, -4, 8), (-5, -5, 7)):
        c.px(jx + px, jy + py, idx)
    c.px(jx - 6, jy - 5, 13 if heat or glow else 11); c.px(jx - 7, jy - 5, 12)
    return round(ex + ux * 4.4), round(ey + uy * 4.4)


def head(c, x, y, aim, recoil, heat, flash, glow):
    c.muzzle = snout(c, x, y + 1.5, aim, recoil, heat, glow)
    c.flash = bool(flash)
    tube(c, x - 4.6, y + 1.6, x - 6.6, y + 2.1, 3.1, BRASS, 10)   # flange the snout bolts onto
    m, n = ball(x + .5, y + 2.4, 4.9, 4.7)              # jaw
    c.part(m & (Y > y + 1.6), ramp(n, (-.2, .25), (7, 8, 9)), 6)
    m, n = ball(x + .5, y, 5.7, 5.5)                    # helmet
    m &= Y < y + 2
    idx = ramp(n, (.22, .62, .93), (2, 3, 4, 5))
    c.part(m, idx, 1, bevel=(None, 2))
    c.stamp(x - 6, y - 3, ("..ssss.", ".swrrs.", ".srrds.", "..ssss."),
            {"s": 6, "w": 15, "r": 13 if heat else 14, "d": 14 if heat else 10}, own=True)
    seam = m & (np.abs(X - (x + 2.6) - .08 * (Y - y + 1) ** 2) < .5)
    c.fill(seam, 1)                                     # back plate, with its own lit edge
    c.fill(np.roll(seam, 1, 1) & m & (Y < y - 1), 5)
    c.px(x + 4, y - .5, 9); c.px(x + 4, y + .5, 1)


def neck(c, x0, y0, x1, y1):
    m, n, s = limb(x0, y0, x1, y1, 3.2, 3.6)
    c.part(m, np.where((s % 2) < 1, 6, ramp(n, (.1, .6), (6, 7, 8))), 6)     # rubber bellows


def gearbox(c, x, y):
    """Thorax: a steel barrel with three hoops and the main brass hub."""
    m, n = ball(x, y, 5.8, 8.0)
    idx = ramp(n, (.02, .46, .90), (6, 7, 8, 9))
    c.part(m, idx, 6)
    hoop = m & (np.abs(Y - (y - 3.6)) < .5)
    c.fill(hoop, 6)
    c.fill(np.roll(hoop, 1, 0) & m & (n > .3), 9)       # groove, then the next hoop's lit edge
    for rx in (-3, 0):                               # two cooling ribs on the cap
        rib = m & (np.abs(X - (x + rx)) < .5) & (Y < y - 4.2) & (Y > y - 7)
        c.fill(rib, 7)
        c.fill(np.roll(rib, 1, 1), 9)
    m, n = ball(x, y + 2, 3.7, 3.7)
    c.part(m, ramp(n, (.3, .75), BRASS), 10)
    c.stamp(x - 1.5, y + .5, ("sss", "sls", "sss"), {"s": 10, "l": 9})


def belly(c, x, y, heat=0):
    m, n = ball(x, y, 12.6, 6.4)
    c.part(m, ramp(n, (-.3, .15), (6, 7, 8)), 6)
    for i in range(4):                                  # louvres between the legs
        gx = x - 7 + i * 4
        for j in range(3):
            c.px(gx, y - .5 + j, 13 if heat > 2 else 6)
            c.px(gx + 1, y - .5 + j, 12 if heat > 2 else 9)


def nozzle(c, x, y, hot):
    """Tail exhaust: a flared steel bell that glows with the furnace."""
    tube(c, x + 1, y + .6, x + 3.6, y + 1.2, 2.0, (7, 8, 9), 6, r1=2.8)
    for d in (0, 1):
        c.px(x + 3.2, y + .2 + d, (13, 12)[d] if hot else 6)


def core(c, x, y, pulse):
    """Firebox under the raised case: steel tub, brass lip, fire, grate."""
    m, n = ball(x, y, 12.8, 7.8)
    c.part(m, ramp(n, (.1, .55), (6, 7, 8)), 6)
    m, n = ball(x, y - 1.4, 10.4, 6.6)
    c.part(m, ramp(n, (.3, .72), BRASS), 10)
    m, n = ball(x, y - 1.4, 8.8, 5.2)
    r = ((X - x + 1.5) / 8.8) ** 2 + ((Y - y + 2) / 5.2) ** 2
    lo, mid = ((.10, .34), (.20, .48), (.34, .62))[pulse]
    hot = np.where(r < lo, 15, np.where(r < mid, 12, np.where(r < .82, 13, 14)))
    c.part(m, hot.astype(np.uint8), 10)
    for gx in (-4, 0, 4):
        c.fill(m & (np.abs(X - (x + gx)) < .5), 10)


NEAR_FEET = (-17, 1, 22)
FAR_FEET = (-11, 8, 27)
HIPS = (-7, 6, 14)
SIDE = (-1, -1, 1)              # which way each knee points
BONES = ((7.2, 9.0), (6.2, 8.0), (6.6, 8.8))


def frame(body=(0, 0), near=None, far=None, open_=0, aim=28, recoil=0, heat=0, glow=False,
          flash=False, slits=0, head_off=(0, 0), pulse=0):
    """near / far: three (dx, lift) foot offsets, front to rear."""
    near = near or ((0, 0),) * 3
    far = far or ((0, 0),) * 3
    c = Canvas(LIFT)
    bx, by = body
    hipy = -11 + by
    for i in (2, 1, 0):
        dx, up = far[i]
        leg(c, HIPS[i] + 2 + bx, hipy - 1, FAR_FEET[i] + dx, -1 - up, SIDE[i], BONES[i], far=True)
    k = min(1, open_ / 36)
    hingex, hingey = -1.5 + bx + round(k), -18.5 + by - round(k)
    if open_:
        shell(c, hingex + 2, hingey - 1, open_ + min(9, open_ * .5), far=True)
    nozzle(c, 23 + bx, -17 + by, slits > 1)
    belly(c, 10 + bx, -15 + by, slits)
    if open_:
        core(c, 10 + bx, -21 + by, pulse)
        if open_ > 20:                                  # gas strut holds the case up
            t = math.radians(open_)
            jx, jy = hingex + 23 * math.cos(t), hingey + 1 - 23 * math.sin(t)
            tube(c, 21 + bx, -18 + by, (21 + bx + jx) / 2, (-18 + by + jy) / 2, 1.3, (7, 8, 9), 6)
            tube(c, (21 + bx + jx) / 2, (-18 + by + jy) / 2, jx, jy, .8, (8, 9, 9), 6)
    shell(c, hingex, hingey, open_, heat=slits)
    hx, hy = -19 + bx + head_off[0], -21 + by + head_off[1]
    neck(c, hx + 4, hy + 2, -8 + bx, -18 + by)
    gearbox(c, -6.5 + bx, -18 + by)
    disc(c, hingex + 1, hingey, 2.1, (7, 8, 9), 6, 6)   # hinge knuckle the wing case turns on
    for i in (2, 1, 0):
        dx, up = near[i]
        leg(c, HIPS[i] + bx, hipy, NEAR_FEET[i] + dx, -up, SIDE[i], BONES[i])
    head(c, hx, hy, aim, recoil, heat, flash, glow)
    return c


# ---------------------------------------------------------------- effects

def blank():
    return Canvas(LIFT)


KEY = {"w": 15, "b": 12, "o": 13, "d": 14, "n": 10, "s": 6, "g": 7, "m": 8, "l": 9}


def art(*rows):
    c = blank()
    c.stamp(-len(rows[0]) // 2, -(len(rows) // 2), rows, KEY)
    return c


def rivets():
    """Hot rivet in flight (flying left, head trailing), then stuck and cooling."""
    return [
        art(".......oo..", "..ooooobbo.", ".obwwwbbwbo", ".obbbbbbbbo", "..ddddooood", ".......dd.."),
        art(".......dd..", "..ddddoobd.", ".dobbbbobwd", ".doooooobbd", "..nnnnddddn", ".......nn.."),
        art("oo.", "obo", "wbo", "bbo", "ood", "dd."),
        art("dd.", "dod", "bod", "ood", "ddn", "nn."),
        art("ss.", "sms", "lms", "mms", "ggs", "ss."),
    ]


def spark(n):
    """Charge motes falling into the muzzle, n = 0..2."""
    c = blank()
    r = (8, 5.4, 3)[n]
    for k in range(5):
        a = k * 1.2566 + n * .5
        x, y = math.cos(a) * r, math.sin(a) * r
        c.px(x, y, (12, 12, 15)[n])
        c.px(x + math.cos(a), y + math.sin(a), (13, 13, 12)[n])
    return c


def muzzle(n):
    c = blank()
    if n == 0:                                # four long rays, four short ones
        ang, r = np.arctan2(Y, X), np.hypot(X, Y)
        ray = np.abs(np.cos(2 * ang)) ** 5 * 5.2 + np.abs(np.sin(2 * ang)) ** 9 * 1.8
        for k, idx in ((1, 13), (.68, 12), (.40, 15)):
            c.fill(r < (3.6 + ray) * k, idx)
        return c
    m, _ = ball(0, 0, 5.4, 5.4)
    k, _ = ball(0, 0, 3.6, 3.6)
    c.fill(m, 13)
    c.fill(k, 0)
    for a in range(4):
        c.px(math.cos(a * 1.57 + .8) * 7.2, math.sin(a * 1.57 + .8) * 7.2, 12)
    return c


def steam(n):
    """Puff grows, hollows out from below, then breaks into crumbs."""
    c = blank()
    R = (2.6, 4.2, 5.4, 6.0, 6.2)[n]
    m, l = ball(0, 0, R, R)
    c.fill(m, ramp(l, (.1, .55), (8, 9, 15)))
    if n >= 2:
        r = (0, 0, 2.4, 4.3, 5.2)[n]
        k, _ = ball(1.2 - n * .2, 1.4 - n * .3, r, r)
        c.fill(k, 0)
    if n == 4:
        ang = np.arctan2(Y, X)
        c.fill(np.sin(ang * 5) < .15, 0)
    return c


def blast(n):
    c = blank()
    R = (5, 9, 12, 13.5, 14.5)[n]
    m, l = ball(0, 0, R, R)
    if n < 3:
        c.part(m, 13, 14)
        for f, idx in ((.72, 12), (.45, 15)):
            c.fill(ball(-R * .08, -R * .08, R * f, R * f)[0], idx)
    else:
        c.fill(m, ramp(l, (.0, .45), ((14, 13, 12), (10, 14, 13))[n - 3]))
    if n >= 2:
        r = (0, 0, 4.5, 10, 12.4)[n]
        c.fill(ball(1.5, 2, r, r)[0], 0)
    if n >= 3:                                # ring crumbles into round embers
        keep = np.zeros_like(m)
        for k in range(9 - (n - 3) * 2):
            a = k * 2 * math.pi / (9 - (n - 3) * 2) + n
            q = R - 2.2
            keep |= ball(math.cos(a) * q, math.sin(a) * q, (3.4, 2.0)[n - 3], (3.4, 2.0)[n - 3])[0]
        c.fill(~keep, 0)
    return c


def wreck():
    """Break-up pieces follow the part joints: wing case, skull with snout, gearbox, leg, muzzle cup."""
    a = blank(); shell(a, -12, 6, 0)
    b = blank(); head(b, 6, 0, 20, 5, 0, False, False)
    d = blank(); gearbox(d, 0, 0)
    e = blank(); leg(e, 4, -4, -5, 6, -1, BONES[0])
    f = blank(); tube(f, -2, 0, 2, 0, 1.9, BRASS, 10, r1=2.9)
    return [a, b, d, e, f]
