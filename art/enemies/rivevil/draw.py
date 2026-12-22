"""Rivevil (铆象) pixel renderer. Original art, drawn from primitives at native size.

Every part is painted straight into a 15 colour index buffer, back to front, the
way a GBA metasprite stacks OBJ parts. Rigid parts only ever move by whole
pixels. Legs are solved per frame so a planted foot stays planted.
Facing left. Origin is the ground point under the thorax/abdomen joint.
"""
import math
import numpy as np

W, H, PX, PY = 96, 80, 56, 56
YY, XX = np.mgrid[0:H, 0:W]
X = XX - PX + .5
Y = YY - PY + .5

PALETTE = [  # index 0 is transparent. Channels are multiples of 8 or 255, so BGR555 keeps them
    (0, 0, 0),
    (48, 24, 72), (88, 48, 128), (136, 80, 184), (184, 136, 232), (232, 208, 255),   # 1-5 shell
    (40, 48, 64), (88, 104, 120), (144, 160, 168), (216, 224, 216),                  # 6-9 steel
    (120, 56, 24), (208, 120, 24), (255, 208, 72),                                    # 10-12 brass / heat
    (255, 112, 24), (216, 32, 32), (255, 255, 240),                                   # 13-15 fire, eye, white
]
SHELL, STEEL, BRASS = (1, 2, 3, 4, 5), (6, 7, 8, 9), (10, 11, 12)
LIGHT = np.array([-.30, -.80, .52])
LIGHT = LIGHT / np.linalg.norm(LIGHT)


class Canvas:
    def __init__(self):
        self.a = np.zeros((H, W), np.uint8)

    def fill(self, mask, idx):
        self.a[mask] = idx if np.isscalar(idx) else idx[mask]

    def part(self, mask, idx, outline=None):
        """Paint a part with its own coloured outline, one pixel, 4-connected."""
        p = np.pad(mask, 1)
        if mask.sum() > 20:
            mask = mask & (p[1:-1, :-2] | p[1:-1, 2:]) & (p[:-2, 1:-1] | p[2:, 1:-1])
            p = np.pad(mask, 1)
        if outline is not None:
            ring = (p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]) & ~mask
            self.a[ring] = outline
            # the edge facing the light steps up one tone, as RMZ3 enemies do
            lit = ring & (p[2:, 1:-1] | (p[1:-1, 2:] & np.roll(p[2:, 1:-1], -1, 1)))
            self.a[lit] = {1: 2, 6: 7, 10: 11}.get(outline, outline)
        self.fill(mask, idx)

    def px(self, x, y, idx):
        x, y = int(math.floor(x)) + PX, int(math.floor(y)) + PY
        if 0 <= x < W and 0 <= y < H:
            self.a[y, x] = idx

    def stamp(self, x, y, rows, key):
        for j, row in enumerate(rows):
            for i, c in enumerate(row):
                if c in key:
                    self.px(x + i, y + j, key[c])


def ramp(n, cuts, tones):
    out = np.full(n.shape, tones[0], np.uint8)
    for c, t in zip(cuts, tones[1:]):
        out[n > c] = t
    return out


def local(cx, cy, deg):
    """Canvas coordinates in a frame rotated by deg (positive lifts the tail)."""
    t = math.radians(deg)
    dx, dy = X - cx, Y - cy
    return dx * math.cos(t) - dy * math.sin(t), dx * math.sin(t) + dy * math.cos(t)


def lit(nx, ny, nz, deg):
    t = math.radians(deg)
    wx, wy = nx * math.cos(t) + ny * math.sin(t), -nx * math.sin(t) + ny * math.cos(t)
    return wx * LIGHT[0] + wy * LIGHT[1] + nz * LIGHT[2]


def ball(cx, cy, rx, ry):
    f = ((X - cx) / rx) ** 2 + ((Y - cy) / ry) ** 2
    z = np.sqrt(np.clip(1 - f, 0, 1))
    n = np.stack([(X - cx) / rx ** 2 * rx, (Y - cy) / ry ** 2 * ry, z])
    n = n / np.maximum(np.linalg.norm(n, axis=0), 1e-6)
    return f <= 1, n[0] * LIGHT[0] + n[1] * LIGHT[1] + n[2] * LIGHT[2]


def limb(x0, y0, x1, y1, r0, r1):
    dx, dy = x1 - x0, y1 - y0
    L = max(math.hypot(dx, dy), 1e-6)
    s = np.clip(((X - x0) * dx + (Y - y0) * dy) / L ** 2, 0, 1)
    ex, ey = X - (x0 + s * dx), Y - (y0 + s * dy)
    r = r0 + (r1 - r0) * s
    d = np.hypot(ex, ey)
    z = np.sqrt(np.clip(1 - (d / r) ** 2, 0, 1))
    return d <= r, (ex / r) * LIGHT[0] + (ey / r) * LIGHT[1] + z * LIGHT[2], s * L


def shell(c, hx, hy, deg, far=False, heat=0):
    """Wing case. Hinged at its front end (hx, hy), like a real beetle."""
    ox, oy = 11.5, 5.5                      # centre of the dome, from the hinge
    u, v = local(hx, hy, deg)
    u, v = u - ox, v - oy
    rx = np.where(u < 0, 12.0, 13.5)
    top, bot = 11.7, 3.6
    ry = np.where(v < 0, top, bot)
    f = (np.abs(u) / rx) ** 2.05 + (np.abs(v) / ry) ** 2.05
    m = f <= 1
    nx, ny = np.sign(u) * (np.abs(u) / rx) ** 1.15, np.sign(v) * (np.abs(v) / np.where(v < 0, top, 8.0)) ** 1.15
    nz = np.sqrt(np.clip(1 - nx ** 2 - ny ** 2, .02, 1))
    k = np.sqrt(nx ** 2 + ny ** 2 + nz ** 2)
    n = lit(nx / k, ny / k, nz / k, deg)
    if far:
        c.part(m, ramp(n, (.35, .80), (1, 2, 3)), 1)
        return
    idx = ramp(n, (.24, .66, .945), (2, 3, 4, 5))
    # cast plates: two seams that follow the dome, lit on the leading edge
    # and doubling as the heat gauge: one more seam glows per rivet fired
    for i, sx in enumerate((5.6, -3.4)):
        w = u - (sx + .05 * (v + 4) ** 2 * (1 if sx > 0 else -.4))
        seam = (np.abs(w) < .5) & (v < .2)
        idx[seam] = 1
        if i:
            idx[(np.abs(w - 1) < .5) & (v < -1.5) & (n > .66)] = 5
        if heat > i:
            idx[seam] = 13
            idx[seam & (v > -7) & (v < -2)] = 12
    rim = m & (v > .2)
    idx[rim] = ramp(n, (.05, .42), BRASS)[rim]
    idx[m & (np.abs(v - .2) < .5)] = 13 if heat > 2 else 1
    c.part(m, idx, 1)
    for pu, pv, tone in ((-6.6, -4, 2), (-1.2, -2, 2), (3.6, -2, 2), (3.4, -8.4, 3), (8.2, -2, 1), (7.8, -6, 1)):
        t = math.radians(deg)                 # countersunk rivets at plate corners
        lx, ly = pu + ox, pv + oy
        c.px(hx + lx * math.cos(t) + ly * math.sin(t), hy - lx * math.sin(t) + ly * math.cos(t), tone)
    for ru in (-8, -4, 0, 4, 8):            # set rivets along the brass rim
        t = math.radians(deg)
        lx, ly = ru + ox, 1.9 + oy
        c.px(hx + lx * math.cos(t) + ly * math.sin(t), hy - lx * math.sin(t) + ly * math.cos(t), 10)


def leg(c, hipx, hipy, footx, footy, side, bones, far=False):
    """Two-bone leg, knee above the hip like a weevil. Foot is a rigid pad."""
    ax, ay = footx, footy - 2.8
    a, b = bones
    dx, dy = ax - hipx, ay - hipy
    d = min(max(math.hypot(dx, dy), 2.5), a + b - .05)
    q = math.acos(max(-1, min(1, (a * a + d * d - b * b) / (2 * a * d))))
    base = math.atan2(dy, dx)
    k = [(hipx + a * math.cos(base + s * q), hipy + a * math.sin(base + s * q)) for s in (1, -1)]
    kx, ky = max(k, key=lambda p: p[0] * side)
    tone = (6, 7, 7) if far else (7, 8, 9)
    m, n, s = limb(kx, ky, ax, ay, 1.15, .9)
    c.part(m, ramp(n, (.25, .72), tone), 6)
    m, n, s = limb(hipx, hipy, kx, ky, 1.9, 1.45)
    c.part(m, ramp(n, (.15, .62), (1, 2, 2) if far else (2, 3, 4)), 1)
    if not far:
        m, n = ball(kx, ky, 1.3, 1.3)
        c.part(m, 8, 6)
        c.px(kx - .5, ky - .5, 9)
    fx, fy = round(footx), round(footy)
    if far:
        c.stamp(fx - 3, fy - 3, (".oo..", "oaao.", "oooooo"[:5]), {"o": 6, "a": 10})
    else:
        c.stamp(fx - 3, fy - 4, ("..oo..", ".obao.", "obbaao", "oooooo"), {"o": 10, "a": 11, "b": 12})


EYE = ("..oooo.", ".obbbao", "obwwbao", "bwRRdao", "obRRdao", ".oddao.", "..ooo..")


def head(c, x, y, aim, recoil, heat, flash, glow):
    """Skull, sensor eye and the riveting snout. aim in degrees below level."""
    t = math.radians(aim)
    ux, uy = -math.cos(t), math.sin(t)
    # rest pose hangs like a weevil's beak: the sleeve leads, the barrel droops
    h = math.radians(aim * .45)
    vx, vy = -math.cos(h), math.sin(h)
    bx, by = x + vx * 3, y + 1 + vy * 3
    sx, sy = x + vx * 9.4, y + 1 + vy * 9.4
    L = 9.6 - recoil
    ex, ey = sx + ux * L, sy + uy * L
    m, n, s = limb(sx, sy, ex, ey, 1.5, 1.35)
    idx = ramp(n, (.15, .7), (7, 8, 9))
    if heat:                                  # heat travels from skull to muzzle
        idx = np.where(s <= L * min(1, heat), ramp(n, (.05, .7), (14, 13, 12)), idx)
    c.part(m, idx, 10 if heat >= 1 else 6)
    m, n, s = limb(bx, by, sx, sy, 2.7, 2.2)
    c.part(m, ramp(n, (.1, .6), (7, 8, 9)), 6)
    c.fill(m & (np.abs(s - 3.4) < .5), 6)
    m, n, s = limb(ex + ux * .2, ey + uy * .2, ex + ux * 1.4, ey + uy * 1.4, 1.95, 1.95)
    c.part(m, ramp(n, (.05, .6), (13, 12, 15) if glow else (14, 13, 12) if heat >= 1 else BRASS), 13 if glow else 10)
    bore = (ex + ux * 2.9, ey + uy * 2.9)
    if not glow:
        c.px(bore[0], bore[1], 12 if heat >= 1 else 6)
    # elbowed antenna, rangefinder bead on the end
    jx, jy = sx + 2.5, sy - 2
    c.px(jx, jy - 1, 6); c.px(jx - 1, jy - 2, 6); c.px(jx - 2, jy - 3, 7)
    kx, ky = jx - 3, jy - 4
    for i in range(3):
        c.px(kx - i, ky - (i + 1) // 2, 7)
    c.px(kx - 3, ky - 2, 13 if (heat or glow) else 11); c.px(kx - 4, ky - 2, 12)
    # skull
    m, n = ball(x + 1, y, 5.0, 4.9)
    c.part(m, ramp(n, (.18, .58, .90), (2, 3, 4, 5)), 1)
    c.stamp(x - 5, y - 3, (".ooo.", "owRRo", "oRRdo", ".ooo."),
            {"o": 6, "w": 15, "R": 13 if heat else 14, "d": 14 if heat else 10})
    if flash:
        c.flash = True
    c.muzzle = (round(ex + ux * 3), round(ey + uy * 3))


def belly(c, x, y):
    m, n = ball(x, y, 11.2, 5.4)
    c.part(m, ramp(n, (-.12, .4), (6, 7, 8)), 6)


def core(c, x, y, pulse):
    """Exposed firebox under the raised wing case."""
    m, n = ball(x, y, 11.0, 7.0)
    c.part(m, ramp(n, (.1, .55), (6, 7, 8)), 6)
    m, n = ball(x, y - 1.5, 8.4, 5.4)
    r = ((X - x + 1.5) / 8.4) ** 2 + ((Y - y + 2.2) / 5.4) ** 2
    hot = np.where(r < (.10, .20, .34)[pulse], 15, np.where(r < (.34, .48, .62)[pulse], 12, np.where(r < .82, 13, 14)))
    c.part(m, hot.astype(np.uint8), 10)
    for gx in (-4, 0, 4):                     # grate bars
        c.fill(m & (np.abs(X - (x + gx)) < .5), 10)


NEAR_FEET = (-15, 2, 19)
FAR_FEET = (-10, 7, 22)
HIPS = (-8, 0, 10)
SIDE = (-1, 1, 1)               # which way each knee points
BONES = ((6.0, 9.6), (4.6, 7.8), (6.4, 10.4))


def frame(body=(0, 0), near=None, far=None, open_=0, aim=28, recoil=0, heat=0, glow=False,
          flash=False, slits=0, head_off=(0, 0), pulse=0):
    """near / far: three (dx, lift) foot offsets, front to rear."""
    near = near or ((0, 0),) * 3
    far = far or ((0, 0),) * 3
    c = Canvas()
    c.flash = None
    bx, by = body
    hipy = -11 + by
    for i in (2, 1, 0):
        dx, up = far[i]
        leg(c, HIPS[i] + 2 + bx, hipy - 1, FAR_FEET[i] + dx, -1 - up, SIDE[i], BONES[i], far=True)
    k = min(1, open_ / 36)
    hingex, hingey = -4 + bx + round(2 * k), -22 + by - round(3 * k)
    if open_:
        shell(c, hingex + 2, hingey - 2, open_ + 9, far=True)
    belly(c, 7 + bx, -13 + by)
    if open_:
        core(c, 7 + bx, -17 + by, pulse)
    shell(c, hingex, hingey, open_, heat=slits)
    # thorax: ribbed steel collar between two violet castings
    m, n = ball(-7 + bx, -16 + by, 5.8, 6.4)
    c.part(m, ramp(n, (.05, .5, .985), STEEL), 6)
    m, n = ball(-5.5 + bx, -13.5 + by, 2.6, 2.6)
    c.part(m, ramp(n, (.1, .6), BRASS), 10)
    c.stamp(-6 + bx, -14 + by, ("oo", "oo"), {"o": 10})
    for i in (2, 1, 0):
        dx, up = near[i]
        leg(c, HIPS[i] + bx, hipy, NEAR_FEET[i] + dx, -up, SIDE[i], BONES[i])
    head(c, -14 + bx + head_off[0], -17 + by + head_off[1], aim, recoil, heat, flash, glow)
    return c


def rgba(idx):
    pal = np.array([p + (255,) for p in PALETTE], np.uint8)
    pal[0] = 0
    return pal[idx]


# ---------------------------------------------------------------- effects

def blank():
    c = Canvas()
    c.flash, c.muzzle = None, None
    return c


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
    """Break-up pieces: wing case, skull with snout, leg."""
    a = blank(); shell(a, -12, -4, 0)
    b = blank(); head(b, 6, 0, 20, 3, 0, False, False)
    d = blank(); leg(d, 4, -4, -5, 6, 1, BONES[0])
    return [a, b, d]
