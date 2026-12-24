"""AS01 original pixels. All coordinates are relative to the actor root, Y down."""

import argparse
import json
from math import cos, sin, pi, atan2
from pathlib import Path
from PIL import Image, ImageDraw
from spec import COMMON, RIGS, skeleton

# Steel, enamel, secondary plating and sensor light. Dark rims follow the material.
COLORS = {
    "walker": "181838 383858 506890 98b8d0 f8f8f0 882838 d84818 f88820 f8d058 083870 0078b0 28c8e8 98f8f8 f83850 f8a898",
    "shield": "181838 383060 506098 a0c0e0 f8f8f0 103860 086878 08b898 78f8b8 904028 e87818 f8c830 f8f898 f82048 f87880",
    "flier": "181040 302858 485890 90c0e8 f8f8f8 402078 7830b8 b060e8 f8a8f8 006890 10b8e8 68f0f8 a8f8f8 f83848 f8d830",
    "turret": "281838 483058 706078 a8b0c0 f8f0e0 882040 c83040 f85848 ffa880 983018 f88010 f8c838 f8f898 08b8e0 88f8f8",
    "jumper": "102038 303858 486088 98b8c8 f8f8e8 204048 388040 80c828 d8f868 982830 e85818 f8a820 f8e878 f82858 f8a0b0",
    "heavy": "181830 302850 585888 9898c0 f8f8f0 183060 205098 3088d8 78d8f8 903028 d86820 f8b828 f8f888 f82840 ffa090",
    "wing": "201040 402868 5860a8 b0b8e8 f8f0f8 382080 6830b8 9858f8 e098f8 903040 f07028 f8c828 f8f898 08c8e0 98f8f8",
    "vents": "281038 502050 785080 b0a8c8 f8f0e8 882038 d02840 f86038 f8b860 005058 008878 18c8a0 78f8c0 f8a818 f8f898",
    "biped": "101838 282850 485888 a8b0d8 f0f8f8 083850 087078 18b090 90f8a8 882040 e84818 f8a020 f8f880 f81868 ffa8c8",
}
# Stamps use . for clear pixels and / for line breaks. Keep each row editable.
KEYS = "#vsbwdtgmcoykrp"
SHADOW = str.maketrans(KEYS, "##vsb#dtg#coycr")


class Art:
    def __init__(self, name, data):
        self.img = Image.new("RGBA", data["frame"])
        self.pen = ImageDraw.Draw(self.img)
        self.p = dict(zip(KEYS, ("#" + c for c in COLORS[name].split()), strict=True))
        self.origin = data["foot"]

    def xy(self, x, y):
        return (self.origin[0] + round(x), self.origin[1] + round(y))

    def line(self, c, *coords, w=1):
        self.pen.line(
            [self.xy(x, y) for x, y in zip(coords[::2], coords[1::2])],
            self.p[c],
            width=w,
        )

    def poly(self, c, *coords):
        self.pen.polygon(
            [self.xy(x, y) for x, y in zip(coords[::2], coords[1::2])], self.p[c]
        )

    def dot(self, c, x, y, r=0, h=None):
        if h == None:
            h = r
        self.pen.ellipse([self.xy(x - r, y - h), self.xy(x + r, y + h)], self.p[c])

    def chip(self, x, y, rows, flip=False, shadow=False):
        for dy, row in enumerate(rows.split("/")):
            if flip:
                row = row[::-1]
            if shadow:
                row = row.translate(SHADOW)
            for dx, c in enumerate(row):
                if c in self.p:
                    self.pen.point(self.xy(x + dx, y + dy), self.p[c])

    def joint(self, x, y, r=3, colors="#bs#"):
        for i, c in enumerate(colors):
            if r >= i:
                self.dot(c, x, y, r - i)
        self.dot("w", x - 1, y - r + 1)

    def rod(self, u, v, r=2, colors="#vs"):
        for i, c in enumerate(colors[: r + 1]):
            self.line(c, *u, *v, w=2 * (r - i) + 1)
            for pt in (u, v):
                self.dot(c, *pt, r - i)

    def blade(self, u, v, width, colors="#sbw"):
        x, y = u
        dx, dy = v[0] - x, v[1] - y
        a = atan2(dy, dx)

        def pt(t, h):
            return (x + t * dx - h * sin(a), y + t * dy + h * cos(a))

        self.poly(
            colors[0],
            *pt(0, 0),
            *pt(0.18, -width),
            *v,
            *pt(0.52, width * 0.6),
            *pt(0.13, width * 0.84)
        )
        self.poly(
            colors[1],
            *pt(0.04, 0),
            *pt(0.19, 1 - width),
            *pt(0.92, 0),
            *pt(0.51, width * 0.6 - 1),
            *pt(0.16, width * 0.84 - 1)
        )
        self.poly(
            colors[2], *pt(0.1, 0), *pt(0.2, 1 - width), *pt(0.86, 0), *pt(0.35, 0)
        )
        self.line(colors[3], *pt(0.2, 1 - width), *pt(0.68, -1))

    def gleam(self, x, y, r):
        self.line("w", x - r, y, x + r, y)
        self.line("w", x, y - r, x, y + r)
        self.dot("w", x, y, 1)


def gait(i, stride):
    # Far then near foot. The knee overtakes the heel on the passing frames.
    return [
        ((-stride, -2), (stride, 0)),
        ((3, -5), (-3, 0)),
        ((stride, 0), (-stride, -2)),
        ((-3, 0), (3, -5)),
    ][i]


def shank(a, x, y, foot, knee, far, shield=False):
    u, v = foot
    j = (knee, v - 9)
    a.rod((x, y), j, 2, "#vs" if far else "#sb")
    a.rod(j, (u, v - 4), 3, "#dt" if far else "#tg")
    a.chip(
        u - 4,
        v - 10,
        "...ddddd../"
        "..dtggmmd./"
        "..dgggmgt./"
        "..dttggtd./"
        ".dgggttd../"
        ".dmggtdd../"
        "dmmgggtd../"
        "dggttgttdd./"
        "dttddtggmmd/"
        "ddd#ssbbbs#/"
        "####vvvvv##",
        shadow=far,
    )
    a.chip(knee - 2, v - 11, "..###./.#wwbs#/#bbsbs#/#sssv#/.#vv#", shadow=far)
    if shield:
        a.chip(u - 4, v - 7, "cykkyo/cyyooc/.ccc..", shadow=far)


def walker(a, action, i):
    walking = action == "move"
    tell = action == "tell"
    attack = action == "attack"
    x, y = 1, -20
    if action == "idle":
        y -= i
    if walking:
        y += [0, -2, 1, -1][i]
    if tell:
        x, y = [(-2, -19), (-4, -18)][i]
    if attack:
        x, y = [(3, -21), (5, -19), (2, -18)][i]
    if action == "hurt":
        x, y = -4, -19
    feet = gait(i, 7) if walking else [(-6, 0), (6, 0)]
    shank(a, x - 2, y + 4, feet[0], feet[0][0] + 2, True)
    # Counterbalance, backpack with lifting lugs.
    hand = x + 10 + ([4, 2, -5, -1][i] if walking else -9 if attack else 0)
    a.rod((x, y - 4), (hand, y + 1), 2)
    a.chip(hand - 3, y - 2, "..####./.#sbbs#/#bsbsv#/#s#sv##/.#vv##/..##..")
    a.chip(
        x - 15,
        y - 11,
        "..####..##../"
        ".#sbss##ss#./"
        ".#sbbs#bbs#./"
        "#ssvvssvv##./"
        "#bsvssbss#../"
        "#ssvssbsv#../"
        "#vvvssbsv#../"
        "#sbsssbsv#../"
        "#bssvvssv#../"
        "#ssvvvssv#../"
        "#vvssbsvv#../"
        ".##sssvv#.../"
        "..#vvv###.../"
        "...###......",
    )
    a.chip(
        x - 12,
        y - 8,
        "cc....cc/"
        "coyyyyoc/"
        "cokkoocc/"
        ".ccccc../"
        "..#ss#../"
        "..#ss#../"
        ".ccccc../"
        "coooyyoc/"
        "cyyyyooc/"
        ".ccccc..",
    )
    a.chip(
        x - 6,
        y - 7,
        "....######../"
        "..##svbbss##/"
        ".#sbwbgmggtd/"
        "#vsbgmmgmtgd/"
        "#vvsggtyygtd/"
        ".#sdtgooygtd/"
        ".#bvdttggtd#/"
        "..#s#ddttd#./"
        "..#vssvvv#../"
        "..#vbbssv#../"
        ".#ssvbbbs#../"
        ".#svv##sv#../"
        "..#######...",
    )
    shank(a, x + 1, y + 4, feet[1], feet[1][0] + 3, False)
    # Miner helmet with an offset lamp, narrow cyan mask and exhaust.
    hx = x + (1 if action == "hurt" else 4)
    a.chip(
        hx - 6,
        y - 17,
        "...ddddd..../"
        "..dtgmmgd.../"
        ".dtgmggggd../"
        ".dggggttttd./"
        "dggtggtddggd/"
        "dtttddgbwbgd/"
        "ddddtgtbwbtd/"
        "#sccgggggggdd/"
        "sbkcddttgggmmmd/"
        "#yocv#########/"
        ".##bv#oykkwc../"
        "..#s#cokyoc#.../"
        "...#sss#cc#..../"
        "....#vssb#..../"
        ".....####.....",
    )
    sx = x - 3
    sy = y - 4
    if walking:
        gx, gy = [(x - 10, y + 6), (x - 4, y + 7), (x + 8, y + 4), (x + 1, y + 6)][i]
    elif tell:
        gx, gy = [(-11, -22), (-17, -28)][i]
    elif attack:
        gx, gy = [(8, -28), (15, -22), (9, -17)][i]
    elif action == "hurt":
        gx, gy = -15, -14
    else:
        gx, gy = x - 9, y + 4
    el = (round((gx + sx) / 2) - 3, round((gy + sy) / 2) + 3)
    a.rod((sx, sy), el, 2, "#sb")
    a.rod(el, (gx, gy), 3, "#tg")
    a.chip(
        sx - 5,
        sy - 4,
        "....dddd.../"
        "..ddgmmgd../"
        ".dtgmwmggd./"
        ".dggmgggttd/"
        "dggggtttcod/"
        "dttgtdtkkyc/"
        ".ddtttdoyc./"
        "..dddd.cc..",
    )
    a.joint(gx, gy, 3, "#yov")
    if attack or tell and i == 1:
        a.chip(
            gx + 2,
            gy - 6,
            ".....####../"
            "...##bwbb#./"
            "..#bwbs##../"
            ".#bws#...../"
            "#ybbs#...../"
            "cybs#....../"
            "cybs#....../"
            "#ybbs#...../"
            ".#bws#...../"
            "..#bwbs##../"
            "...##bwbb#./"
            ".....####..",
        )
    else:
        a.chip(
            gx - 3,
            gy + 2,
            "..#bb#.../.#bbs#.../#bws#..#./#bwbs##w#/#sbwwwws#/.#ssbbs#../..#####...",
        )


def shield(a, action, i):
    wind = i + 1 if action == "tell" else 0
    hit = [2, 4, 1][i] if action == "attack" else 0
    step = [1, 0, -1, 0][i] if action == "move" else 0
    x = hit - wind - 2
    y = (
        -21
        + wind
        + abs(step)
        + (3 if action == "hurt" else -i if action == "idle" else 0)
    )
    feet = gait(i, 8) if action == "move" else [(-9, 0), (7, 0)]
    shank(a, x + 2, y + 5, feet[0], feet[0][0] + 2, True, True)
    # Rear pennant and segmented collar.
    a.blade((x - 4, y - 6), (x - 19, y - 9 + step * 3), 4, "#dtg")
    a.blade((x - 3, y - 5), (x - 15, y + 1 + step * 3), 3, "#dtg")
    a.chip(
        x - 8,
        y - 9,
        "...##########..../"
        "..#vbsbbbsbbv#.../"
        ".#bcoykkkyoocb#../"
        "#bscoyyyyyocssv#./"
        "#ssscoyyyocsvvv#./"
        ".#vvscoyocsbbb#../"
        "..#vvscccsbss#.../"
        "...#vssbbsss#..../"
        "...#vvvssvv#..../"
        "...#bssvvbs#..../"
        "..#ssbbsssbv#.../"
        "..#vvssbbssv#.../"
        "..#tsvvvvstt#.../"
        "..#tgtd#dggt#...",
    )
    shank(a, x - 2, y + 5, feet[1], feet[1][0] + 2, False, True)
    a.chip(
        x - 5,
        y - 20,
        "....c......./"
        "...cyc....../"
        "..coyc..ddd./"
        "..cyocddgmgd/"
        "..cyycgmmggtd/"
        ".dcykogggggtd/"
        "dgtcyogggtgtd/"
        "dmgtcogttttdd/"
        "dgggctttddgggd/"
        "dtttdcdcokyyyoc/"
        ".ddtdcyoc#####/"
        ".#sv#cyc#rppw#/"
        ".#bbscoc#crr#./"
        "..#bsv#ss###../"
        "...##vvbss#.../"
        ".....#ssb#..../"
        "......###.....",
    )

    u = 10 + hit * 3 - wind * 4 + step
    v = y - 1 - wind * 2
    el = (x + 1 + hit, y + 4 - wind)
    a.rod((x - 5, y - 4), el, 2, "#sb")
    a.rod(el, (u, v), 3, "#dtg")
    a.chip(
        el[0] - 4,
        el[1] - 4,
        "..ddddd../"
        ".dtgmmgd./"
        "dtggytggd/"
        "dttcyyttd/"
        "dtdcooctd/"
        "dtdtddttd/"
        ".dtttttd./"
        "..ddddd..",
    )
    a.chip(
        x - 11,
        y - 8,
        "...ddddd.../"
        "..dgmmggdd./"
        ".dgmmggggtd/"
        "dgmggtttgtd/"
        "dgttcyyctgd/"
        "dttcykyocdd/"
        ".ddcooocd../"
        "...ddddd...",
    )
    # Kite shield has a sharp gold keel, recessed jewel and swept tips.
    a.chip(
        u - 7,
        v - 13,
        ".....cc....../"
        "....cyoc...../"
        "...cokyocc..../"
        "..coykyyyoc../"
        ".cokkygtgyoc./"
        ".cyygmmmggyoc/"
        "coggmmgggtgoc/"
        "cytyggttgtgoc/"
        "cygtgtdtdtyoc/"
        "cyggtdccdgtoc/"
        "cygtcoycoctoc/"
        "cytcoykyyococ/"
        "cygcy#pp#ycoc/"
        "cygcy#wr#ycoc/"
        "cytcoyyyoccoc/"
        "cogtcooocgtoc/"
        ".cyggtctggoc./"
        ".cygtgggtgoc./"
        ".coggggttoc../"
        "..cytggtgoc../"
        "..coytgtoc.../"
        "...cyggtoc.../"
        "...coygoc..../"
        "....cyoc...../"
        "....coc....../"
        ".....c.......",
    )


def flier(a, action, i):
    # Lift vanes fold into a lance during the dive.

    y = (
        -25
        + {
            "idle": [0, 2],
            "move": [-2, 0, 2, 0],
            "tell": [-3, -4],
            "attack": [-1, 2, 1],
            "hurt": [3],
        }[action][i]
    )
    x = {"idle": 0, "move": 1, "tell": -4, "attack": 4, "hurt": -3}[action]
    slope = {
        "idle": [3, 5],
        "move": [10, -3, -9, 3],
        "tell": [12, 11],
        "attack": [-1, 0, 5],
        "hurt": [-5],
    }[action][i]
    reach = 17 - abs(slope) // 2
    for s in [-1, 1]:
        u = x - 3 + s * reach
        v = max(-43, y - slope - 4)
        if action == "attack":
            u = x - 21 + i * 2
            v = y + s * (5 - i)
        a.blade((x - 3, y), (u, v), 4, "#dtm")
        a.blade((x - 4, y + 1), (u - s * 2, v + 6), 3, "#dgm")
    a.chip(
        x - 10,
        y - 8,
        "..dd....cc........./"
        ".dtgd..cyyc......../"
        ".dgmtd.cyyd..dddd../"
        "..dgmgddctddtgmgtd./"
        "..dtgmggdtgmmgggtd./"
        ".dtggggggggggtttd../"
        "dtmgggttggtddddd.../"
        "dgggtdbgdt#v####.../"
        "dtgtdbwb#v#rppw#.../"
        ".dtdbsbv##pppr#..../"
        "..ddsv#sv####dt..../"
        "...#vv#bssbbsgmd.../"
        "....###vsvssvtd.../"
        "......#vvvv##d...../"
        ".......####........",
    )
    a.joint(x - 4, y, 4, "#oycw")
    a.blade(
        (x + 5, y + 2),
        (
            x + (23 if action == "attack" else 13),
            y + 4 + (2 if action == "attack" else 0),
        ),
        3,
        "#cyk",
    )
    if action == "tell":
        a.joint(x + 10, y + 3, 2 + i, "#oykw")
        if i:
            a.gleam(x + 10, y + 3, 6)


def turret(a, action, i):
    # One-eyed hermit on a screw spindle. Aim, lock, then telescope.
    r = {
        "idle": [0, 1],
        "move": [2, 4, -1, -2],
        "tell": [3, 6],
        "attack": [1, -2, 0],
        "hurt": [-4],
    }[action][i]
    kick = [4, 8, 2][i] if action == "attack" else 0
    x = -kick // 2
    y = -19 - r
    a.chip(
        -13,
        -10,
        ".....#######...#######...../"
        "....#sssssb#####bsssss#..../"
        "...#bbbbbbvvvvvvvbbbbbb#.../"
        "..#vvvsbbbsssssbbbsvvvv#.../"
        "..#vv#bbbsssssssbbb#vv#.../"
        ".#ss#bssssvvvssssssb#ss#../"
        ".#bs#ssvvooyyyovvvss#sb#../"
        "#bb##vcccykkyyyocccv##bb#./"
        "#ss#vssssbbbbbssssssv#ss#./"
        "#vv#bbbbsssssbbbbbbbb#vv#./"
        "###########################",
    )
    for yy in range(-9, y, -3):
        a.line("#", -6, yy, 6, yy, w=3)
        a.line("b", -5, yy - 1, 4, yy - 1)
        a.line("s", -3, yy, 4, yy)
    a.chip(
        x - 14,
        y - 11,
        "........dddddddd......./"
        "......ddtggmmggtdd...../"
        "....ddtgmmwwmmgggtd..../"
        "...dtgmmmmmgggggggtd.../"
        "..dtmmgggggggtttttttd../"
        ".dtmggtttttdddddtggttd./"
        ".dggttdddddggmmgdtgggd./"
        "dtgtdgmmgddtgggggdtggtd/"
        "dggtdtggtdtttttttdtggtd/"
        "dgtdtvdddvdddddddvdtgtd/"
        "dttdvv#svvbbbbsssvvdtdd/"
        ".dt#vv#vbbssv####vv#dd./"
        ".dd#bs#bbsv##rppw#s#.../"
        "..#bws#bs###ppprr#v#.../"
        "..#sbs#svvv######v#..../"
        "...#sv#vvssbbbsbs#...../"
        "....##v#vvsssssv#....../"
        "......##########.......",
    )
    a.joint(x - 9, y + 1, 5, "#coyk#")
    u = 12 + kick * 2 - r // 2 - kick // 2
    a.rod((x + 1, y - 4), (u - 2, y - 4), 3, "#sb")
    a.chip(
        x - 3,
        y - 9,
        "..dddddddddd../"
        ".dtggmmmmggtd./"
        "dtgmwwgggggttd/"
        "dggmggtttttttd/"
        "dgggttdddddddd/"
        "dttddddd#ssv#./"
        ".ddd#ssvvbbv#./"
        "....#vvvvvvv#.",
    )
    if kick:
        for v in range(7, u - 4, 5):
            a.line("v", v, y - 7, v, y - 2)
            a.line("w", v + 1, y - 6, v + 1, y - 5)
    a.chip(
        u - 4,
        y - 9,
        "..#####../"
        ".#cykyc#./"
        "#scooocv#/"
        "#scykocb#/"
        "#scykocw#/"
        "#scykocp#/"
        "#scyoocw#/"
        "#scyoocb#/"
        "#vcccccv#/"
        ".#######.",
    )
    if action == "tell":
        a.gleam(u + 3, y - 4, 2 + i * 2)
    if action == "attack" and i == 0:
        a.gleam(u + 4, y - 4, 5)


def jumper(a, action, i):
    crouch = (i + 1) * 3 if action == "tell" else 0
    launch = [2, 4, 1][i] if action == "attack" else 0
    bob = (
        [0, -3, 1, -2][i]
        if action == "move"
        else (i if action == "idle" else 2 if action == "hurt" else 0)
    )
    x = launch - crouch // 2 + ([1, -1, 2, -2][i] if action == "move" else 0)
    y = -17 + crouch + bob - 2 * launch
    # Hinged antennae, long folded hocks and a forward buck-toothed mask.
    for s in [-1, 1]:
        up = (3 if (action == "move" and i == (1 if s == 1 else 3)) else 0) + launch
        u = x + 2 + s * 5
        a.rod((u, y + 4), (u - 6, -7 - up), 2)
        a.rod((u - 6, -7 - up), (u + 3, -3 - up), 2, "#tg")
        a.chip(
            u - 3,
            -5 - up,
            ".dddddd.../.dgmmggdd./dggggttgtd/dtttttdddd/#vbbbsbbbs/#####.####",
            shadow=s < 0,
        )
    a.blade((x - 7, y), (x - 17 - crouch, y - 5 + launch), 4, "#cyk")
    a.dot("#", x - 2, y, 10, 8)
    a.dot("t", x - 2, y - 1, 9, 7)
    a.dot("g", x - 3, y - 3, 8, 5)
    a.dot("m", x - 5, y - 5, 4, 2)
    for s in (1, -1):
        u = x + 6 + s * 2
        a.blade(
            (u, y - 2),
            (
                u - 8 + s * 5 - crouch - launch * 3,
                y - 17 + crouch * 2 + launch * 3 + s * 3,
            ),
            3,
            "#cyk" if s < 0 else "#dtm",
        )
    a.chip(
        x + 1,
        y - 7,
        "....ddddd..../"
        "..ddgmmmgd.../"
        ".dtgmwmgmgd../"
        ".dggmgttgggd./"
        "dgggttddtggtd/"
        "dgtdddvvddttd/"
        "dtdd#rrppw###/"
        "ddsv#prrr#bss#/"
        ".#bv####bssb#./"
        "..#ssvv#wbw#../"
        "...#bss#b#b#../"
        "....##v##.#../"
        "......#......",
    )
    k = x - 5 - (launch * 2 if launch else 0)
    a.chip(
        k - 6,
        y - 5,
        "...dddddd.../"
        "..dtgmmmgd../"
        ".dtgmmggggd./"
        "dtgmgggggttd/"
        "dgggttttggtd/"
        "dgttdddddttd/"
        "dgtdcyyyocdd/"
        "dttcykkoocd./"
        ".ddcoooocd../"
        "..ddddddd...",
    )
    a.joint(k, y + 1, 3, "#yoc")
    endx = -10 - launch * 3 + (3 if action == "move" and i == 1 else 0)
    endy = -3 - launch * 2 - (4 if action == "move" and i == 1 else 0)
    a.rod((k, y + 4), (endx, endy), 2, "#sb")
    a.chip(
        endx - 3,
        endy - 3,
        "...dddd..../"
        "..dggggd.../"
        ".dgmgggtd../"
        ".dggttttdd./"
        "dttdgmgmgtd/"
        "#ssbbbbbbbs/"
        "###########",
    )
    if launch:
        a.blade((x + 5, y + 4), (x + 16 + launch, y + 5), 3, "#sbw")


def heavy(a, action, i):
    # Furnace ox. Three shock plates lock forward for the charge, or open into a mortar.
    walk = action == "move"
    hurt = action == "hurt"
    ram = action.endswith("1")
    wind = i + 1 if action.startswith("tell") else 0
    hit = [3, 5, 1][i] if action.startswith("attack") else 0
    stagger = [3, 5, 2][i] if action == "stagger" else 0
    dx = hit - wind if ram else -hit
    y = -25 + (
        [1, -1, 0, -2][i]
        if walk
        else -i if action == "idle" else 2 if hurt else wind + stagger
    )
    if hurt:
        dx = -6
    for far in [True, False]:
        for side in [-1, 1]:
            stride = (1 if far else -1) * side
            footstep = gait(i, 5)[int(stride == 1)] if walk else (side * wind, 0)
            u = side * (10 if far else 17) + footstep[0]
            v = footstep[1]
            knee = (u + side * 2, v - 10)
            a.rod((dx + side * 12, y + 6), knee, 4, "#vs")
            a.rod(knee, (u, v - 4), 4, "#dtg")
            a.chip(
                u - 7,
                v - 12,
                "..ddddddddd.../"
                ".dggmmmmgttd../"
                ".dtgggggtttd../"
                "..ddttttddd.../"
                "..dooyyyyocd../"
                ".dgggttttttd../"
                "dgmmggggggttd./"
                "dgggggttttdgtd/"
                "dttttddbbssbdd/"
                "#d#bbbs#bbbs##/"
                "#sssbbbs#sbbs#/"
                "#vvvsbwv#vsbs#/"
                "##############",
                shadow=far,
            )
            if not far:
                a.joint(*knee, 3, "#coy")
        if far:
            a.dot("#", dx, y, 20, 13)
            a.dot("v", dx, y, 19, 12)
            for k in range(-14, 13, 5):
                a.line("s", dx + k, y + 8, dx + k + 3, y + 2, w=2)
            a.blade((dx - 14, y - 1), (dx - 31, y - 8 + (i % 2) * 6), 5, "#dtm")
    for j in range(3):
        u = dx - 15 + 10 * j
        v = y - (5 if j == 1 else 2)
        lift = 0 if ram else (wind * 3 + hit * 2) * (3 - j) // 3
        if lift:
            a.rod((u, v), (u - 3, v - lift - 4), 3, "#sb")
            a.chip(
                u - 7,
                v - lift - 9,
                "..######../.#bbbbbs#./.#vv##vv#./#syyyyoos#/#vsssssvv#/.#vvvvvv#.",
            )
        a.chip(
            u - 7,
            v - lift - 11,
            ".....dddddddd.../"
            "....dgmmmmmmgd../"
            "...dgmwwmmgggtd./"
            "..dgmwmmmgggggtd/"
            "..dmmmggggggggtd/"
            ".dgmmgggggtttttd/"
            ".dmggggttttttddd/"
            "dgggggttttdddttd/"
            "dggggtdcyyccdgtd/"
            "dttttdcykkycdgtd/"
            "ddtttdcoooocdttd/"
            ".ddddtddddddttd./"
            "..#vsdttttttdd../"
            "...#vssdddddv#../"
            "....###vvvv##...",
        )
        for k in range(2):
            a.line("d", u - 3 + k * 3, v - lift - 6, u - 5 + k * 3, v - lift - 4)
    a.joint(dx - 12, y + 3, 7, "#dtgm")
    a.joint(dx - 12, y + 3, 4, "#cyo#")
    # Lowered brow, split jaw and gold plough horn.
    x = dx + 14 + (hit if ram else 0)
    v = y + 2 + (wind if ram else -hit) + stagger
    a.chip(
        x - 9,
        v - 11,
        ".....ddddddd........../"
        "...ddggmmgggdd......../"
        "..dggmwwmmggggdd....../"
        ".dgmmgggggggggttd...../"
        "dgmmggggttttttgggdd.../"
        "dgggttttddddggttgggdd./"
        "dgtddttgggggggttttgggd/"
        "dttdgggmgggttttddddddt/"
        "dtddggggttdddddvvvvv##/"
        "dd#cdddttd#vrrrppww#../"
        ".#cyyycdd#sv#crrrcc#../"
        ".#ykkocbsssvv######vv#/"
        ".##occvbbbsbbbsbbbbbs#/"
        "..#v##vsbbsbbbbbbwbbsv/"
        "..#sbsvvvsvbsssssbbsv#/"
        "...#vsss##svvvsvvvvv#./"
        "....####vbbsbbsvvvs#../"
        "........#sbwwbsbbs#.../"
        ".........#########....",
    )
    a.blade(
        (x + 7, v - 3),
        (x + 17 + (3 if ram else 0), v - 16 + (wind * 2 if ram else -hit)),
        5,
        "#coy",
    )
    a.line(
        "k",
        x + 6,
        v - 6,
        x + 11,
        v - 9,
        x + 16 + (3 if ram else 0),
        v - 15 + (wind * 2 if ram else -hit),
    )
    a.blade((x + 8, v + 4), (x + 16, v + 1), 3)
    a.joint(x - 5, v + 1, 4, "#oycs")
    if hit and not ram:
        a.gleam(dx - 18, y - 14 - hit * 2, 4 + i)


def wing(a, action, i):
    # Wind kite. Primary feathers scissor for a dive, spread and expose the fan for gust.
    pull = i + 1 if action.startswith("tell") else 0
    strike = [2, 4, 1][i] if action.startswith("attack") else 0
    flap = (
        [-6, 9, 15, 2][i]
        if action == "move"
        else (i * 6 - 3 if action == "idle" else 0)
    )
    v = -30 + (
        [2, 0, -3, -1][i] if action == "move" else 2 * i if action == "idle" else 0
    )
    spread, tilt = 0, 0
    if action.endswith("1"):
        v += strike * 2 - pull * 2
        tilt = pull * 4 - strike * 3
    if action.endswith("2"):
        spread = pull * 2 + strike * 2
        tilt = -pull * 3 + strike * 2
    if action == "stagger":
        tilt = [-10, -16, -7][i]
        v += 5
    if action == "hurt":
        tilt = -11
        v += 3
        flap = 4
    x = 3 + strike - pull
    for k in [-1, 0, 1]:
        a.blade(
            (x - 4, v + 5), (x - 31 + abs(k) * 4, v + 11 + k * 6 + flap // 2), 4, "#dtm"
        )

    def fan(side):
        u = x + side * 5 - 2
        h = v - 2
        j = u + side * (14 + spread // 2)
        w = h - 6 - tilt - flap
        a.rod((u, h), (j, w), 4, "#dtg")
        for k in range(3, -1, -1):
            end = j + side * (21 - k * 3 + spread // 2) - 4
            ey = w - 13 + k * 8 + tilt // 3 - flap // 2 + spread // 2
            a.blade(
                (j - side * k * 2, w + 3),
                (end, ey),
                5,
                "#dtm" if k % 2 == 0 else "#sbw",
            )
            a.line("g" if k % 2 == 0 else "b", j, w + 2, end - side * 3, ey)
        a.blade((u, h + 2), (j + side * 9, w - 4), 7, "#ctg")
        a.blade((u, h - 4), (j + side * 7, w - 6), 4, "#cyk")
        a.joint(j, w, 5, "#dtgm")
        a.joint(j, w, 3, "#yoc")

    fan(1)
    for offset in (-7, 4):
        a.rod((x + offset, v + 4), (x + offset - 2, v + 11), 2, "#sb")
        a.chip(
            x + offset - 5,
            v + 9,
            "..cccccc.../"
            ".coykkyyc../"
            "cyyyoyoooc./"
            "cococcoyoc./"
            "c.cc..cyoc./"
            "......coc../"
            "......c....",
        )
    a.chip(
        x - 12,
        v - 12,
        ".......dddddddd....../"
        ".....ddgmmmmggtdd..../"
        "...ddgmwwwmmggggtd../"
        "..dtgmwmgggggggggtd./"
        ".dtggggggttttttttttd/"
        ".dtttttdddbbbbbbsttd/"
        "dgggtddbbwwwwwbbbsdd/"
        "dttddbbwwbbbbbbbsbv#/"
        "ddtbsbwbsbbbbbbssss#/"
        "..#bsssbbsbbbbbbssv#/"
        "..#vsscoyyyyyyocsvv#/"
        "...#vcoykkkkkyyocv#../"
        "...#scykooooooyoc#.../"
        "....#coobwwwbsooc#.../"
        "....#vsbwwwwbbsv#..../"
        ".....#vbbbbbssv#...../"
        "......#vsssvvv#....../"
        ".......#######.......",
    )
    fan(-1)
    a.chip(
        x - 1,
        v - 17,
        "dd.................../"
        "dtggdd.............../"
        ".dgmgggddd...ddd...../"
        "..dgmmggggdddgmgdd.../"
        "...dtgmgggggmmwmgtd../"
        "...ddttgggggggggggtd/"
        "....dttttggttttttttd/"
        "...#bwwbbdddddttddd../"
        "..#bsbbbbsv#rrppw#.../"
        "..#bsssssv##rppw#..../"
        "..#ssbbbsvv#####cc.../"
        "...#sbwwbbssvcyykyoc./"
        "....#svbbbsscooyykkyc/"
        ".....#vvssv#cccooyyyc/"
        "......####.....ccccoc/"
        "..................cc.",
    )
    a.joint(x - 2, v + 4, 5, "#cyo#")
    a.dot("r", x - 2, v + 4, 2)
    a.dot("p", x - 3, v + 3, 1)
    if strike and action.endswith("2"):
        a.gleam(x - 2, v + 4, 5 + strike)


def vents(a, action, i):
    # Three fixed pressure valves. The serpent retracts, then breaches another port.
    x = -18 if action.endswith("2") else 0
    height = 31 + i if action == "idle" else 31
    if action == "move":
        x = [0, 18, 18, -18][i]
        height = [19, 24, 37, 22][i]
    if action.startswith("tell"):
        height = [27, 23, 18][i]
    if action.startswith("attack"):
        height = [40, 45, 34][i]
    if action == "hurt":
        height = 21
        x = 18
    if action == "stagger":
        height = [24, 19, 17][i]
        x = 18
    reach = [8, 13, 5][i] if action == "attack1" else -4 if action == "hurt" else 0
    for z in (-18, 0, 18):
        a.chip(
            z - 10,
            -10,
            "....###########...../"
            "..##bbbwwwwbbbb##.../"
            ".#bssbbbbbssssssb#../"
            "#bs#############sb#./"
            "#sv#vvvvvvvvvvv#vs#./"
            "#vvv###########vvv#./"
            "#bbbbssvvvvvssbbbb#./"
            "#sbbbsbwwwwwbsbbbs#./"
            "#ssvvsvbbbbsvsvvss#./"
            "#vvssvvsbbbsvvssvv#./"
            "###################.",
        )
        a.line("r" if z == x else "v", z - 4, -4, z + 3, -4, w=2)
    a.line("#", -29, 0, 29, 0)
    neck = []
    for k in range(6):
        t = k / 5
        u = x + round(t * reach - 6 * sin(t * pi) + 4 * sin(t * pi * 2 + i * 0.6))
        v = -8 - round((height - 8) * t)
        neck.append((u, v))
        a.rod(neck[-2] if k else (x, -7), (u, v), 4, "#dtg")
    for u, v in neck:
        a.chip(
            u - 7,
            v - 4,
            "...ddddddddd.../"
            "..dggmmwwmmgd../"
            ".dtgggggggggtd./"
            "dgggtttttttttd./"
            "dttddcokkkocdd./"
            ".dddcooyyyocd../"
            "...#ccccccc#.../"
            "....#bsssb#..../"
            ".....#####.....",
        )
        a.blade((u - 4, v), (u - 12, v - 6), 3, "#coy")
    a.chip(
        x - 9,
        -9,
        "##..............##/"
        "#b##############b#/"
        "#sbwwwwwwwwwwwwbs#/"
        "#sbssssssssssssbs#/"
        "#vsbbssvvvvssbbsv#/"
        "###vvvvvvvvvvvv###",
    )
    u, v = neck[-1]
    jaw = [4, 7, 3][i] if action.startswith("attack") else 1
    a.rod((u - 4, v - 2), (u - 3, v + jaw + 1), 2, "#sb")
    a.chip(
        u - 4,
        v + jaw,
        "##....#....#...#../"
        "#b#..#w#..#w#.#w#./"
        ".#ssbbbsbbbsbbbs#./"
        "..#ssvvvvvvvvss#../"
        "...############...",
    )
    a.chip(
        u - 11,
        v - 12,
        "....ddd................/....dggdd...........dd./dd..dtmmgd....ddddddgd./.dggddtgggdddgmmmgggtd./..dtggggggggmwwmggttd../.dttggmmggggggtttgddd../dtggggggttttttdddgtttd./dtttttdcoykkkyyoccddgtd/.dddddcoyyooyyyoccddttd/...#bb#vv##rppppw##vddd./..#bbwbs#vv#rrrc#vssbb##/..#sbbbsbbsv####bbsbwwbs#/...#svvvvsbbsssbbsbssvv#/....#sbbbs###w##w##w###../.....####...#b.#b.#b...../.............#..#.#!.....",
    )
    a.joint(u - 5, v - 1, 4, "#cyoc")
    if action.endswith("2"):
        for side in (-1, 1):
            a.blade((u, v - 7), (u + side * (7 + 2 * i), v - 18 - i * 2), 4, "#cyk")
        if action == "attack2":
            a.gleam(u + 9, v - 4, 5 + i)
    if action == "hurt":
        a.gleam(u - 3, v - 5, 6)


def biped(a, action, i):
    # Orchard cutter. One sickle guards low while the other winds up over the crest.
    wind = i + 1 if action.startswith("tell") else 0
    strike = [2, 4, 1][i] if action.startswith("attack") else 0
    step = action == "move"
    high = action.endswith("2")
    flinch = action in ("hurt", "stagger")
    x = (strike * 2 - wind if not high else 0) + (
        -7 if action == "hurt" else -4 if flinch else 0
    )
    y = (
        -30
        + (wind if high else -wind)
        + (
            [0, -3, 1, -2][i]
            if step
            else i if action == "idle" else 4 + i * 2 if flinch else 0
        )
    )
    feet = gait(i, 10) if step else [(-10, 0), (10, 0)]
    for k, (u, v) in enumerate(feet):
        knee = (u + 3, v - 13)
        a.rod((x - 3 + k * 6, y + 9), knee, 3, "#vs")
        a.rod(knee, (u, v - 5), 3, "#tg")
        a.blade(knee, (u - 6, v - 20), 3, "#dtm")
        a.chip(
            u - 6,
            v - 13,
            ".....ddddd..../"
            "....dgmmggd.../"
            "...dgmmgggtd../"
            "...dggggttdd../"
            "..dtgtttttd.../"
            "..dgtyyyotd.../"
            "..dgykoyctd.../"
            ".dgtcooctd..../"
            ".dgttddttdd.../"
            "dggtgmmgggdd../"
            "dgggmmggggttd./"
            "dttttttttttdd#/"
            "dttddsbbsbbsb#/"
            "####vvvvvvvv##",
            shadow=not k,
        )
        a.joint(*knee, 3, "#cyk")

    def scythe(side):
        sx = x + side * 9
        sy = y - 5
        if high:
            wx = x + side * (18 + wind * 4 - strike * 3)
            wy = y - 9 - wind * 5 + strike * 3
            tip = (wx - side * (14 + strike * 3), wy - 10 + strike * 4)
        elif side == 1:
            wx = x + 16 + strike * 2 - wind * 3
            wy = y + 4 - wind * 7 - strike * 2
            tip = (wx + (7 if strike else 5), wy - 16 + strike * 7)
        else:
            wx = x - 16 - wind * 3 - strike
            wy = y + 9 + wind - strike * 2
            tip = (wx - 12, wy - 17)
        if step:
            wx += side * [4, 0, -4, 1][i]
            wy += side * [-3, 1, 4, -1][i]
            tip = (wx + side * 10, wy - 17)
        if flinch:
            wx = x + side * 18
            wy = y + 9
            tip = (wx + side * 15, wy + 6)
        elif action == "idle":
            wy -= i * 2
        elbow = (sx + side * (10 + wind), sy + 8 - 3 * wind)
        a.rod((sx, sy), elbow, 3, "#vs")
        a.rod(elbow, (wx, wy), 3, "#dtg")
        a.blade((sx, sy + 4), (sx + side * 12, sy - 10), 5, "#dtm")
        a.joint(sx, sy, 5, "#tgmc")
        a.joint(wx, wy, 4, "#coy")
        # Split curved edge. Thin bright cutting side and a dark spine.
        ex, ey = tip
        mx = (ex + wx) // 2 + side * 6
        my = (ey + wy) // 2
        a.rod((wx, wy), (mx, my), 3, "#sb")
        a.blade((mx, my), (ex, ey), 4)
        a.line("w", wx, wy, mx - side, my, ex, ey)
        a.line("m", wx + side, wy - 2, mx + side * 2, my, ex, ey)

    scythe(1)
    for side in [-1, 1]:
        a.blade(
            (x, y + 1), (x - 17 + side * 5, y - 17 - wind * 2 + side * 5), 5, "#dtg"
        )
    a.chip(
        x - 10,
        y - 11,
        "....ddddd###ddddd..../"
        "...dtgggggvgggggtd.../"
        "..dtmmmgggdgggmmgtd../"
        ".dgmwmgggtdtggmwmgtd./"
        ".dmgtttggtdtggtttgmd./"
        "dggttdddtogotdddttggd/"
        "dgtdbwwbcykycbwwbdtgd/"
        "dtdbsbsscykycssbsbdtd/"
        ".ddsvvvvcykycvvvvsdd./"
        "..#svss#cocc#ssvs#.../"
        "...#bssv#pr#vssb#..../"
        "....#bsv#wr#vsb#...../"
        ".....#vss##ssv#....../"
        "....dt#vssssv#td...../"
        "...dgtd#vssv#dtgd..../"
        "..dmggtd#vv#dtggmd.../"
        ".dgggttdtggtdttgggd../"
        "dggttddggmmggddttggd./"
        "dttdd.dttggttd.ddttd./"
        "ddd...#vvvvvv#...ddd./"
        ".....#sv####vs#......",
    )
    a.chip(
        x - 7,
        y - 26,
        "c............c./"
        "cyc........cyc./"
        ".cyc..dd..cyc../"
        ".cyyddggddyyc../"
        "..cydgmmgdyc.../"
        "..dgdgmwgdgd.../"
        ".dmmgdmmdggmd../"
        ".dgggdtgdgggd../"
        ".dtttdogodttd../"
        ".#sddcyyycdds#./"
        "#bbc#vooov#cbb#/"
        "#sbv#rpppr#vbs#/"
        ".#sv#vrrrv#vs#./"
        "..##bsvvvbs##../"
        "....#bsbsb#..../"
        ".....#sss#...../"
        "......###......",
    )
    a.chip(
        x - 3,
        y - 17,
        "dgggtttdd../"
        "#vddtyyoc#./"
        "#bsv###rpw#/"
        ".#s#vprrr#./"
        "..#bbs###../"
        "...#sss#.../"
        "....###....",
    )
    scythe(-1)


def burst(a, i):
    # Shared destruction FX use each actor's enamel and light colours.
    for j in range(7):
        angle = 2 * pi * j / 7 + i * 0.34
        x = round((i * 4 + 4) * cos(angle))
        y = round((i * 4 + 4) * sin(angle)) - 21
        for k, c in enumerate("#toyk"):
            r = 6 - i - k
            if r >= 1:
                a.dot(c, x, y, r)
        a.dot("w", x - 1, y - 1)
    if i < 3:
        a.gleam(0, -20, 16 - i * 4)
        a.dot("w", 0, -20, 7 - 2 * i)


MODELS = {
    "walker": walker,
    "shield": shield,
    "flier": flier,
    "turret": turret,
    "jumper": jumper,
    "heavy": heavy,
    "wing": wing,
    "vents": vents,
    "biped": biped,
}


def build(name):
    data = skeleton(name)
    w, h = data["frame"]
    sheet = Image.new(
        "RGBA", (w * sum(len(a["frames"]) for a in data["anims"].values()), h)
    )
    for key, track in data["anims"].items():
        for i, index in enumerate(track["frames"]):
            a = Art(name, data)
            if key == "death":
                burst(a, i)
            else:
                MODELS[name](a, key, i)
            box = a.img.getbbox()
            if not box or min(box[:2]) < 1 or box[2] >= w or box[3] >= h:
                raise ValueError((name, key, i, box))
            sheet.paste(a.img, (index * w, 0))
    return sheet, data


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", nargs="?", type=Path, default=COMMON)
    out = parser.parse_args().out
    out.mkdir(parents=True, exist_ok=True)
    for name in RIGS:
        im, spec = build(name)
        im.save(out / (name + ".png"))
        (out / (name + ".json")).write_text(
            json.dumps(spec, indent=2) + "\n", encoding="utf-8"
        )
