"""Rivevil motions. Same shape as an RMZ3 sequence: [frame, ticks] at 60 Hz.

"loop" motions repeat. The others hold their last frame, and the state machine
in SPEC picks what follows.
"""
from draw import frame

FR, NAMES = [], []


def add(name, **k):
    NAMES.append(name)
    FR.append(dict(k))
    return len(FR) - 1


# --- walk: alternating tripods, 6 frames, 3 px a frame. A planted foot slides
# back exactly as far as the body moves on, so it never skates.
CYCLE = [(-3, 0), (0, 0), (3, 0), (4, 2), (0, 4), (-4, 2)]
walk = []
for i in range(6):
    a, b = CYCLE[i], CYCLE[(i + 3) % 6]
    up = i % 3 == 1
    walk.append(add(f"walk{i}", near=(a, b, a), far=(b, a, b), body=(0, -1 if up else 0),
                    head_off=(0, 1 if up else 0), aim=26))

idle = [add("idle0"), add("idle1", body=(0, 1), aim=31), add("idle2", body=(0, 1), head_off=(0, 1), aim=38)]

SPLAY = dict(near=((-1, 0), (0, 0), (2, 0)), far=((-1, 0), (0, 0), (2, 0)))
turn = add("turn", body=(0, 2), aim=44)

brace = [add("brace0", body=(0, 1), aim=14, **SPLAY), add("brace1", body=(0, 3), aim=0, **SPLAY)]
heat = [add("heat1", body=(0, 3), aim=0, heat=.34, **SPLAY), add("heat2", body=(0, 3), aim=0, heat=.7, **SPLAY),
        add("heat3", body=(1, 3), aim=0, heat=1, **SPLAY)]
shots = []
for n in (1, 2, 3):
    shots.append((
        add(f"shot{n}a", body=(2, 3), aim=0, recoil=6, glow=True, flash=True, slits=n - 1, **SPLAY),
        add(f"shot{n}b", body=(2, 2), aim=-4, recoil=4, slits=n, **SPLAY),
        add(f"shot{n}c", body=(1, 3), aim=0, recoil=2, slits=n, **SPLAY),
        add(f"shot{n}d", body=(0, 3), aim=0, heat=.7, slits=n, **SPLAY) if n < 3 else None,
        add(f"shot{n}e", body=(1, 3), aim=0, heat=1, slits=n, **SPLAY) if n < 3 else None))

SAG = dict(near=((-1, 0), (0, 0), (2, 0)), far=((-1, 0), (0, 0), (2, 0)), slits=3)
opening = [add("open0", body=(0, 3), aim=16, open_=10, **SAG), add("open1", body=(0, 3), aim=30, open_=26, **SAG),
           add("open2", body=(0, 2), aim=38, open_=46, pulse=2, **SAG)]
# the hull heaves and the case rattles on its hinge while heat dumps
vent = [add(f"vent{i}", body=(0, (4, 3, 3)[i]), aim=(44, 40, 37)[i], open_=(35, 38, 42)[i], pulse=i, **SAG) for i in range(3)]
latch = add("latch", body=(0, 4), aim=34, **SPLAY)

ram = [add("ram0", body=(2, 1), aim=6, recoil=4, **SPLAY), add("ram1", body=(5, 2), aim=0, recoil=6, heat=1, **SPLAY),
       add("ram2", body=(-3, 2), aim=0, recoil=-4, glow=True, **SPLAY), add("ram3", body=(-5, 2), aim=0, recoil=-6, glow=True, **SPLAY),
       add("ram4", body=(-2, 2), aim=8, recoil=0, **SPLAY)]
hurt = [add("hurt0", body=(3, -1), aim=-16, recoil=2, open_=7, head_off=(1, -1)), add("hurt1", body=(2, 1), aim=12)]

VOLLEY = []
for n, s in enumerate(shots):
    VOLLEY += [[s[0], 2], [s[1], 3], [s[2], 4]] + ([[s[3], 4], [s[4], 4]] if s[3] is not None else [[s[2], 6]])
OPEN = [[opening[0], 2], [opening[1], 2], [opening[2], 4]]

MOTIONS = {
    "idle": dict(loop=True, seq=[[idle[0], 16], [idle[1], 12], [idle[2], 16], [idle[1], 12]]),
    "walk": dict(loop=True, seq=[[f, 6] for f in walk]),
    "turn": dict(loop=False, seq=[[turn, 4]]),
    "charge": dict(loop=False, seq=[[brace[0], 4], [brace[1], 4], [heat[0], 6], [heat[1], 6], [heat[2], 6]]),
    "volley": dict(loop=False, seq=VOLLEY),
    "open": dict(loop=False, seq=OPEN),
    "vent": dict(loop=True, seq=[[vent[0], 4], [vent[1], 4], [vent[2], 4], [vent[1], 4]]),
    "close": dict(loop=False, seq=[[opening[1], 2], [opening[0], 2], [latch, 5], [brace[0], 3]]),
    "ram": dict(loop=False, seq=[[ram[0], 5], [ram[1], 13], [ram[2], 2], [ram[3], 7], [ram[4], 5], [brace[0], 4]]),
    "hurt": dict(loop=False, seq=[[hurt[0], 4], [hurt[1], 4]]),
}


def render():
    return [frame(**k) for k in FR]
