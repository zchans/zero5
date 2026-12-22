"""Ferric Gharial poses and motions. Durations are ticks at 60 Hz.

A pose is a small dictionary for draw.frame(). Hands that carry weight sit at y = -7,
so the claws end on the floor line. Walk feet slide back exactly as far as he moves.
"""
import draw

FR, NAMES = [], []


def add(name, **k):
    NAMES.append(name)
    FR.append(k)
    return len(FR) - 1


def pose(base, **k):
    return {**base, **k}


IDLE = dict(hip=(6, -29), lean=42, head_=(-17, -39), nod=14, jaw=7, near=(13, 0), far=(-9, 0), nhand=(-9, -15),
            fhand=(-26, -21), ndeg=50, fdeg=28, tail_=(4, 30, 62, 92, 122, 156))
LOW = dict(hip=(12, -17), lean=74, head_=(-20, -16), nod=0, jaw=26, near=(18, 0), far=(6, 0), nhand=(1, -8),
           fhand=(-15, -8), ndeg=8, fdeg=4, nside=1, fside=1)
PLANT = dict(nhand=(-12, -8), fhand=(-27, -8), ndeg=8, fdeg=4)                    # both hands on the floor
sway = lambda t, d: tuple(a + d * n / 5 for n, a in enumerate(t))

# ------------------------------------------------------------------ standing and walking
idle = [add(f"idle{n}", **pose(IDLE, hip=(6, -29 + h), head_=(-17, -39 + h2), nhand=(-9, -15 + h2), fhand=(-26, -21 + h),
                               jaw=j, tail_=sway(IDLE["tail_"], s))) for n, (h, h2, j, s) in enumerate(
    [(0, 0, 7, 0), (0, 1, 7, 5), (1, 1, 6, 9), (1, 0, 6, 4)])]
walk = []
for n in range(6):                                                                # each foot is down for three frames, 4 px a frame
    q = n % 6
    near = [(-10, 0), (-6, 0), (-2, 0), (2, 0), (0, -5), (-7, -5)][q]
    far = [(2, 0), (0, -5), (-7, -5), (-10, 0), (-6, 0), (-2, 0)][q]
    walk.append(add(f"walk{n}", **pose(IDLE, hip=(6, -29 + (q % 3 == 0)), near=(near[0] + 17, near[1]), far=(far[0] - 3, far[1]),
                                       head_=(-17, -39 + (q % 3 == 0)), nhand=(-9 + [2, 1, 0, -2, -1, 0][q], -15), fhand=(-26 - [2, 1, 0, -2, -1, 0][q], -21),
                                       tail_=sway(IDLE["tail_"], [6, 3, 0, -4, -2, 2][q]))))
turn = [add("turn0", **pose(IDLE, hip=(3, -27), lean=22, head_=(-5, -40), nod=26, jaw=3, near=(9, 0), far=(-5, 0), nhand=(-4, -13), fhand=(-15, -16),
                            tail_=(-30, -8, 24, 60, 96, 130)))]

# ------------------------------------------------------------------ 1 bite dash
bite = [add("bite0", **pose(LOW, hip=(12, -24), lean=58, head_=(-14, -30), nod=4, jaw=12, nhand=(-4, -8), fhand=(-20, -8), tail_=(0, 20, 44, 66, 90, 118))),
        add("bite1", **pose(LOW, hip=(16, -17), head_=(-14, -19), nod=-5, jaw=25, tail_=(14, 24, 34, 40, 44, 50), glow=1)),
        add("bite2", **pose(LOW, hip=(17, -16), head_=(-12, -19), nod=-9, jaw=29, tail_=(20, 34, 46, 52, 54, 56), glow=1))]
dash = [add(f"dash{n}", **pose(LOW, hip=(10, -17 - u), head_=(-20, -18 - u), nod=-3, jaw=23, near=nf, far=ff, nhand=nh, fhand=fh, ndeg=160, fdeg=160, nside=-1, fside=-1,
                               tail_=sway((2, 6, 4, 0, -4, -8), s), glow=1)) for n, (nf, ff, nh, fh, s, u) in enumerate([
    ((24, 0), (-6, -2), (12, -10), (2, -8), 0, 0), ((16, -4), (6, 0), (9, -10), (4, -8), 8, 1), ((4, -2), (18, 0), (11, -10), (1, -8), -6, 0)])]
lock = [add("lock0", **pose(LOW, hip=(15, -19), lean=64, head_=(-13, -23), nod=-6, jaw=16, tail_=(16, 44, 70, 90, 100, 96), glow=1)),
        add("lock1", **pose(LOW, hip=(17, -17), head_=(-11, -20), nod=-9, jaw=29, tail_=(22, 54, 82, 100, 104, 96), glow=1))]
snap = [add("snap0", **pose(LOW, hip=(8, -19), lean=80, head_=(-20, -18), jaw=0, near=(16, 0), far=(2, 0), tail_=(-18, -26, -22, -10, 8, 26), nhand=(-12, -8), fhand=(-26, -8), glow=1))]
stuck = [add("stuck0", **pose(LOW, hip=(12, -19), head_=(-20, -17), jaw=3, tail_=(18, 40, 66, 92, 120, 150), nhand=(-12, -8), fhand=(-26, -8))),
         add("stuck1", **pose(LOW, hip=(15, -20), lean=70, head_=(-20, -17), jaw=3, tail_=(6, 22, 44, 70, 96, 124), nhand=(-14, -8), fhand=(-27, -8), eye="shut"))]
yank = [add("yank0", **pose(LOW, hip=(15, -24), lean=48, head_=(-10, -29), nod=-16, jaw=22, tail_=(24, 50, 78, 104, 130, 154), nhand=(-8, -8), fhand=(-20, -8)))]

# ------------------------------------------------------------------ 2 tail hook: the tail comes over his back
hook = [add("hook0", **pose(IDLE, hip=(4, -26), lean=60, head_=(-20, -30), nod=6, jaw=4, tail_=(20, 58, 92, 122, 152, 184), **PLANT)),
        add("hook1", **pose(IDLE, hip=(4, -24), lean=66, head_=(-21, -27), nod=5, jaw=4, tail_=(46, 78, 104, 130, 164, 200), glow=1, **PLANT))]
cast = [add(f"cast{n}", **pose(IDLE, hip=(0, -24), lean=70, head_=(-24, -26), nod=4, jaw=4, tail_=t, hook=False, glow=1, nhand=(-14, -8), fhand=(-29, -8), ndeg=8, fdeg=4))
        for n, t in enumerate([(40, 80, 118, 150, 172, 180), (44, 86, 124, 156, 174, 184)])]
chomp = [add("chomp0", **pose(IDLE, hip=(8, -25), lean=52, head_=(-14, -31), nod=-4, jaw=36, tail_=(20, 50, 82, 112, 140, 170), nhand=(-20, -26), fhand=(-34, -24), ndeg=0, fdeg=-6, glow=1)),
         add("chomp1", **pose(LOW, hip=(4, -21), lean=74, head_=(-24, -20), nod=0, jaw=0, tail_=(-8, 6, 26, 48, 70, 94), nhand=(-18, -8), fhand=(-31, -8), glow=1)),
         add("chomp2", **pose(IDLE, hip=(5, -26), lean=54, head_=(-19, -30), nod=8, jaw=5, tail_=(2, 24, 52, 80, 108, 138), nhand=(-13, -10), fhand=(-28, -12), ndeg=26, fdeg=16))]

# ------------------------------------------------------------------ 3 gather, 4 flip
gather = [add("gather0", **pose(IDLE, hip=(7, -28), lean=24, head_=(-8, -47), nod=-30, jaw=34, nhand=(-14, -34), fhand=(-28, -40), ndeg=-20, fdeg=-30, glow=1)),
          add("gather1", **pose(IDLE, hip=(7, -27), lean=22, head_=(-7, -47), nod=-33, jaw=38, nhand=(-12, -33), fhand=(-26, -41), ndeg=-26, fdeg=-36, glow=1, tail_=sway(IDLE["tail_"], 14))),
          add("gather2", **pose(IDLE, hip=(6, -28), lean=36, head_=(-14, -41), nod=6, jaw=2, nhand=(-3, -24), fhand=(-18, -28), ndeg=-60, fdeg=-60, glow=1, tail_=sway(IDLE["tail_"], -8)))]
flip = [add("flip0", **pose(IDLE, hip=(7, -29), lean=28, head_=(-11, -44), nod=2, jaw=8, nhand=(-14, -40), fhand=(-26, -46), ndeg=-50, fdeg=-50, nside=1, fside=1, glow=1)),
        add("flip1", **pose(IDLE, hip=(7, -31), lean=14, head_=(-6, -50), nod=-8, jaw=10, nhand=(-6, -62), fhand=(-20, -64), ndeg=-90, fdeg=-80, nside=1, fside=1, glow=1)),
        add("flip2", **pose(IDLE, hip=(9, -31), lean=8, head_=(-3, -50), nod=-12, jaw=18, nhand=(0, -64), fhand=(-14, -67), ndeg=-110, fdeg=-100, nside=1, fside=1, glow=1))]
slam = [add("slam0", **pose(IDLE, hip=(4, -20), lean=74, head_=(-22, -25), nod=12, jaw=28, nhand=(-16, -8), fhand=(-31, -8), ndeg=8, fdeg=4, glow=1, tail_=(30, 62, 90, 112, 134, 160)))]
vent = [add("vent0", **pose(IDLE, hip=(6, -21), lean=66, head_=(-19, -27), nod=22, jaw=20, tail_=(-8, 4, 14, 24, 34, 46), eye="shut", **PLANT)),
        add("vent1", **pose(IDLE, hip=(6, -22), lean=62, head_=(-18, -28), nod=20, jaw=12, tail_=(-6, 8, 20, 30, 40, 52), eye="shut", **PLANT))]

# ------------------------------------------------------------------ 5 pincer
roar = [add("roar0", **pose(IDLE, hip=(8, -26), lean=16, head_=(-5, -45), nod=-14, jaw=8, nhand=(-10, -22), fhand=(-20, -30), ndeg=-10, fdeg=-10, glow=1)),
        add("roar1", **pose(IDLE, hip=(5, -28), lean=38, head_=(-15, -42), nod=-8, jaw=40, nhand=(-22, -20), fhand=(-34, -30), ndeg=10, fdeg=-10, glow=1, tail_=(20, 52, 86, 118, 146, 170)))]
leap = [add("leap0", **pose(IDLE, hip=(6, -30), lean=50, head_=(-16, -41), nod=0, jaw=10, near=(16, -8), far=(0, -10), nhand=(-8, -20), fhand=(-24, -24), ndeg=70, fdeg=60,
                            tail_=(-30, -24, -10, 10, 32, 56), glow=1))]

# ------------------------------------------------------------------ hurt, open and down
hurt = [add("hurt0", **pose(IDLE, hip=(9, -27), lean=22, head_=(-10, -42), nod=-22, jaw=20, nhand=(4, -16), fhand=(-20, -30), eye="shut")),
        add("hurt1", **pose(IDLE, hip=(8, -27), lean=34, head_=(-14, -39), nod=0, jaw=12, nhand=(-4, -13), fhand=(-23, -22), eye="shut", tail_=sway(IDLE["tail_"], -14)))]
trip = [add("trip0", **pose(LOW, hip=(8, -20), lean=86, head_=(-22, -14), nod=8, jaw=4, near=(24, -8), far=(14, -3), nhand=(-6, -8), fhand=(-22, -8), eye="shut", tail_=(50, 74, 92, 104, 118, 134)))]
daze = [add("daze0", **pose(IDLE, hip=(8, -20), lean=62, head_=(-15, -24), nod=22, jaw=13, nhand=(-8, -8), fhand=(-22, -8), ndeg=8, fdeg=4, eye="shut", tail_=(-14, -10, -4, 4, 10, 14))),
        add("daze1", **pose(IDLE, hip=(8, -19), lean=66, head_=(-16, -22), nod=20, jaw=9, nhand=(-8, -8), fhand=(-22, -8), ndeg=8, fdeg=4, eye="shut", tail_=(-16, -14, -8, -2, 4, 8)))]
down = [add("down0", **pose(IDLE, hip=(9, -22), lean=14, head_=(-2, -40), nod=-26, jaw=30, near=(15, 0), far=(-7, 0), nhand=(2, -10), fhand=(-16, -14), eye="shut", tail_=(0, 16, 30, 44, 60, 80))),
        add("down1", **pose(IDLE, hip=(8, -18), lean=48, head_=(-12, -26), nod=30, jaw=10, near=(16, 0), far=(-6, 0), eye="shut", tail_=(-16, -10, -4, 2, 6, 8), nhand=(-8, -8), fhand=(-22, -8), ndeg=8, fdeg=4)),
        add("down2", **pose(IDLE, hip=(9, -18), lean=60, head_=(-14, -21), nod=14, jaw=3, near=(22, 0), far=(-5, 0), eye="shut", core="off", tail_=(-18, -14, -8, -2, 2, 4), nhand=(-7, -8), fhand=(-21, -8), ndeg=8, fdeg=4))]

# frame, ticks. A loop repeats, anything else holds its last frame.
MOTIONS = {
    "idle": (True, list(zip(idle, (12, 10, 12, 10)))), "walk": (True, [(f, 8) for f in walk]), "turn": (False, [(turn[0], 8)]),
    "bite": (False, [(bite[0], 6), (bite[1], 6), (bite[2], 6), (bite[1], 6)]), "dash": (True, [(f, 4) for f in dash]),
    "stuck": (True, [(snap[0], 4)] + [(stuck[0], 9), (stuck[1], 9)] * 3 + [(stuck[1], 6)]), "yank": (False, [(yank[0], 6), (chomp[2], 4)]),
    "rewind": (False, [(turn[0], 5), (bite[0], 5), (bite[1], 7), (bite[2], 7)]),
    "hook": (False, [(hook[0], 9), (hook[1], 13)]), "cast": (True, [(cast[0], 5), (cast[1], 5)]), "reel": (False, [(hook[0], 8), (idle[2], 10)]),
    "parried": (False, [(hurt[0], 6), (hurt[1], 6), (vent[0], 10), (vent[1], 10), (vent[0], 10), (hurt[1], 6)]),
    "chomp": (False, [(chomp[0], 15), (chomp[1], 8), (chomp[2], 7)]),
    "gather": (True, [(gather[0], 6), (gather[1], 6)]), "seal": (False, [(gather[2], 14)]),
    "flip": (False, [(flip[0], 6), (flip[1], 8), (flip[2], 12)]), "slam": (False, [(slam[0], 10)]), "vent": (True, [(vent[0], 14), (vent[1], 14)]),
    "roar": (False, [(roar[0], 12), (roar[1], 22)]), "leap": (False, [(leap[0], 34)]), "lock": (False, [(lock[0], 10), (lock[1], 22)]),
    "clamp": (True, [(f, 4) for f in dash]), "weak": (False, [(trip[0], 10), (daze[1], 14), (daze[0], 14), (daze[1], 14), (daze[0], 14), (daze[1], 14), (yank[0], 10)]),
    "daze": (True, [(daze[0], 13), (daze[1], 13)]), "hurt": (False, [(hurt[0], 3), (hurt[1], 5)]),
    "down": (False, [(down[0], 40), (down[1], 60), (down[2], 50)]), "intro": (False, [(idle[n % 4], 12) for n in range(12)] + [(roar[0], 16), (roar[1], 50)]),
}


def render():
    return [draw.frame(**k) for k in FR]
