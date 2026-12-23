"""Rebuild the nine mechanical grey models with no input images."""

import argparse


import json
from math import cos, sin, tau
from pathlib import Path
from PIL import Image, ImageDraw
from spec import COMMON, RIGS, skeleton

INK = [
    "#101420",
    "#232b3a",
    "#394555",
    "#556477",
    "#798899",
    "#a2b1be",
    "#d2dce0",
    "#f8fcf8",
]


class Model:
    def __init__(self, meta):
        self.image = Image.new("RGBA", meta["frame"])
        self.pen = ImageDraw.Draw(self.image)
        self.x, self.y = meta["foot"]

    def at(self, x, y):
        return self.x + round(x), self.y - round(y)

    def box(self, c, x, y, w, h):
        self.pen.rectangle([self.at(x, y + h - 1), self.at(x + w - 1, y)], INK[c])

    def line(self, c, *pts, width=1):
        self.pen.line(
            [self.at(x, y) for x, y in zip(pts[::2], pts[1::2])], INK[c], width
        )

    def poly(self, c, *pts):
        self.pen.polygon([self.at(x, y) for x, y in zip(pts[::2], pts[1::2])], INK[c])

    def disk(self, c, x, y, r):
        self.pen.ellipse([self.at(x - r, y + r), self.at(x + r, y - r)], INK[c])

    def hub(self, x, y, r=3):
        for i, col in enumerate([0, 5, 2, 6][: r + 1]):
            self.disk(col, x, y, r - i)
        self.box(7, x - 1, y + r - 1, 2, 1)

    def piston(self, x, y, u, v, r=2):
        for i, c in enumerate([0, 3, 5][: r + 1]):
            self.line(c, x, y, u, v, width=2 * (r - i) + 1)
            self.disk(c, x, y, r - i)
            self.disk(c, u, v, r - i)

    def panel(self, x, y, w, h, c=5):
        # Chamfered plates with a separate rim and undercut.
        r = x + w - 1
        t = y + h - 1
        self.poly(
            0,
            x,
            y + 2,
            x + 2,
            y,
            r - 2,
            y,
            r,
            y + 2,
            r,
            t - 2,
            r - 2,
            t,
            x + 2,
            t,
            x,
            t - 2,
        )
        self.poly(
            c,
            x + 1,
            y + 2,
            x + 2,
            y + 1,
            r - 2,
            y + 1,
            r - 1,
            y + 2,
            r - 1,
            t - 2,
            r - 2,
            t - 1,
            x + 2,
            t - 1,
            x + 1,
            t - 2,
        )
        self.line(max(c - 2, 1), x + 2, y + 2, r - 3, y + 2, r - 2, y + 3, r - 2, t - 3)
        self.line(7 if c > 3 else 4, x + 1, t - 3, x + 3, t - 1, r - 3, t - 1)

    def head(self, x, y, w=14):
        self.panel(x - w // 2, y - 5, w, 11)
        self.poly(
            0, x - 3, y + 1, x + w // 2 + 2, y + 2, x + w // 2 - 2, y - 3, x - 2, y - 3
        )
        self.line(7, x + 1, y - 1, x + w // 2 - 1, y)
        self.hub(x - w // 2 + 1, y - 1, 2)
        self.box(2, x, y - 5, 4, 2)

    def boot(self, x, h, side):
        self.panel(x - 4, h + 1, 9, 6, 5 if side > 0 else 3)
        self.box(0, x - 5, h, 11, 2)
        self.box(6 if side > 0 else 3, x - 3, h + 1, 6, 1)

    def legs(self, span, y, step):
        # Sole endpoints remain symmetric even when one knee comes up.
        for side in [-1, 1]:
            x = side * (span - abs(step))
            knee = x + 2 + side * step
            self.piston(side * (span // 2), y, knee, 8)
            self.piston(knee, 8, x, 4)
            self.hub(knee, 8, 2)
            self.boot(x, 0, side)

    def humanoid(self, shield, bob, step, wind, hit):
        y = 16 + bob + (3 if shield else 0)
        x = hit - 2 * wind
        self.legs(7 if shield else 6, y - 3, step)
        self.piston(x - 4, y, x - 10 - step, y - 5)
        self.panel(x - 14 - step, y - 10, 8, 8, 3)
        self.panel(x - 8, y - 6, 15, 12, 4)
        self.box(1, x - 4, y - 3, 8, 3)
        self.box(6, x - 3, y - 2, 5, 1)
        self.head(x + 2, y + 8)
        self.poly(0, x - 6, y + 11, x - 9, y + 16, x - 1, y + 13)
        self.line(6, x - 7, y + 14, x - 4, y + 12)
        elbow = x + 2 - step - wind * 2
        wrist = x + 8 + hit * 2 - wind * 3 - step
        high = y - 3 + wind * 3 + hit
        self.piston(x - 3, y + 2, elbow, y - 3, 3)
        self.piston(elbow, y - 3, wrist, high)
        self.hub(x - 3, y + 2)
        if shield:
            u = wrist + 4
            self.panel(u - 3, high - 11, 9, 24, 5)
            self.panel(u - 4, high - 5, 10, 11, 2)
            self.hub(u + 1, high, 3)
            self.box(7, u + 4, high - 8, 1, 17)
            self.line(2, u - 1, high + 9, u + 1, high + 7)
        else:
            self.panel(wrist - 4, high - 4, 10, 9)
            self.box(1, wrist + 3, high - 2, 3, 5)
            self.box(6, wrist + 4, high - 1, 1, 3)

    def beast(self, large, bob, step, wind, hit, second):
        k = 2 if large else 1
        x = hit - 2 * wind
        y = (23 if large else 15) + bob - wind
        for far in (True, False):
            span = (7 if far else 15) if large else (4 if far else 10)
            for side in [-1, 1]:
                u = side * (span - abs(step) // 2)
                h = u + side * (3 * k + (step if far else -step))
                self.piston(side * 6 * k + x, y - 2, h, 10, 3 if large else 2)
                self.piston(h, 10, u, 4)
                self.boot(u, 0, side if not far else -1)
                self.hub(h, 10, 3 if large else 2)
            if far:
                self.panel(x - 10 * k, y - 6 * k, 20 * k, 12 * k, 3)
                self.poly(
                    0,
                    x - 6 * k,
                    y + 1,
                    x - 13 * k,
                    y + 6 * k + wind * 2,
                    x - 8 * k,
                    y - 4,
                )
                self.line(6, x - 9 * k, y + 1, x - 12 * k, y + 5 * k + wind * 2)
        for i in range(3):
            u = x + (i - 1) * 6 * k
            top = y + 3 * k + (1 if i == 1 else 0) + wind * (i + 1)
            if second:
                top += (hit + wind) * (3 - i)
            self.panel(u - 4 * k, top - 4 * k, 8 * k, 8 * k, 5 if i != 0 else 4)
            self.box(2, u - 2, top - 1, 4, 2)
            self.box(6, u - 2, top, 3, 1)
        h = y + 2 + (hit + wind) * (2 if second else 0)
        face = x + 8 * k + hit * 2
        self.piston(x + 6 * k, y, face, h, 3)
        self.head(face, h, 12 + 2 * k)
        self.poly(0, face + 2, h - 4, face + 7, h - 11, face + 8, h - 3)
        self.line(7, face + 4, h - 4, face + 7, h - 8)
        if large:
            for j in range(3):
                self.box(2, x - 7 + j * 5, y - 8, 3, 5)
            self.poly(
                0,
                face - 4,
                h + 3,
                face + 9,
                h + 4,
                face + 16,
                h + 13 + wind,
                face + 5,
                h + 9,
            )
            self.line(6, face, h + 6, face + 7, h + 6, face + 13, h + 11 + wind)
            self.hub(x - 11, y - 3, 5)
        else:
            self.poly(0, face - 6, h + 3, face - 11, h + 11 + wind, face + 1, h + 5)
            self.line(6, face - 7, h + 7, face - 3, h + 5)

    def cannon(self, bob, step, wind, hit):
        self.box(0, -12, 0, 25, 3)
        self.panel(-10, 1, 21, 9, 3)
        self.box(1, -6, 6, 13, 12)
        h = 21 + bob + wind * 2
        self.panel(-9, 9, 18, h - 3, 4)
        for y in (10, 13, 16):
            self.box(1, -5, y, 7, 1)
        self.panel(-13, h - 4, 8, 12 + wind * 2, 3)
        u = 13 - wind * 3 + hit * 3
        self.panel(2, h - 3, u, 8)
        self.box(0, u - 2, h - 4, 6, 10)
        self.box(5, u - 1, h - 3, 3, 8)
        self.box(7, u + 2, h - 2, 1, 6)
        self.hub(-3, h, 5)
        self.box(1, -6 + step, h + 6, 9, 4)
        self.box(7, step, h + 7, 2, 2)

    def flyer(self, large, bob, step, wind, hit, second):
        k = 2 if large else 1
        h = 24 + bob if large else max(23, 24 + bob)
        for sign in [-1, 1]:
            y = h + 3 * k + sign * step + wind * (4 if second else -2 if large else 2)
            if not large:
                y = max(27, y)
            u = sign * (16 * k - wind * 3 + hit)
            self.piston(0, h, u, y, 2 + k)
            if large:
                for i in range(3):
                    x = u + sign * (15 - i * 4)
                    top = y + 16 - i * 9 + step * 2 + (hit * 3 if second else 0)
                    self.poly(
                        0,
                        u - sign * 9,
                        y - 6,
                        u - sign * 7,
                        y + 7,
                        x,
                        top,
                        x - sign * 5,
                        top - 8,
                    )
                    self.poly(
                        5 - i,
                        u - sign * 6,
                        y - 3,
                        u - sign * 5,
                        y + 5,
                        x - sign * 2,
                        top - 2,
                        x - sign * 6,
                        top - 6,
                    )
                    self.line(7, u - sign * 4, y + 5, x - sign * 3, top - 2)
            else:
                self.line(0, u - 8 + step, y + 5, u + 8 - step, y + 5, width=3)
                self.line(6, u - 7 + step, y + 5, u + 7 - step, y + 5)
            self.panel(u - 4, y - 6, 9, 11)
            self.box(0, u - 3, y - 7, 7, 2)
            self.line(6, u, y - 8, u, y - 10)
        self.panel(-7, 4 if large else 16, 15, 21 if large else 9, 3)
        self.panel(-9 * k, h - 5 * k, 18 * k, 11 * k, 4)
        if large:
            for i in range(3):
                self.line(2, -10 + i * 5, h + 8, -7 + i * 5, h + 5)
            self.box(2, -11, h - 7, 21, 2)
        self.head(4 * k + hit, h + 1, 10 * k)
        if large:
            self.hub(-6, h, 6)
            self.panel(-8, 6, 15, 9)
            self.poly(0, 10, h, 22 + hit, h - 2, 14, h - 6)
            self.line(6, 12, h - 1, 18 + hit, h - 2)
        # Bottom edge of the stabiliser defines the hover height.
        self.box(0, -4, 4 if large else 16, 9, 2)

    def vents(self, bob, step, wind, hit, second):
        u = step * 6 if abs(step) == 3 else -17 if second else 0
        y = 30 + bob + hit * 3 - wind * 4 - (4 if step else 0)
        self.box(0, -29, 0, 59, 5)
        self.panel(-27, 2, 55, 10, 3)
        self.piston(u, 9, u, y, 5)
        for h in range(12, y, 5):
            self.panel(u - 7, h - 2, 15, 6, 4)
        for x in [-18, 0, 18]:
            self.panel(x - 8, 5, 17, 10)
            self.box(0, x - 6, 10, 13, 4)
            self.box(6, x - 5, 7, 10, 1)
            if abs(x - u) < 6:
                self.box(3, u - 4, 11, 9, 5)
        self.panel(u - 10, y - 8, 21, 15, 3)
        self.head(u + 2, y + 2, 18)
        self.panel(u + 2, y - 7, 11 + hit * 2, 7)
        self.hub(u - 5, y - 3, 4)
        if wind and not second:
            self.poly(0, u - 7, y + 4, u - 8 - 3 * wind, y + 8 + wind, u + 1, y + 5)
            self.line(6, u - 6, y + 5, u - 6 - 3 * wind, y + 7 + wind)
        if second:
            self.panel(u - 7, y + 6, 14, 6 + wind * 3 + hit * 2)

    def giant(self, bob, step, wind, hit, second):
        y = 26 + bob
        x = hit - wind
        self.legs(10, 17, step)
        self.panel(x - 10, y - 12, 20, 18, 3)
        self.panel(x - 14, y - 4, 28, 15)
        self.hub(x, y, 5)
        self.head(x + 3, y + 13, 16)
        for side in [-1, 1]:
            sx = x + side * 13
            lift = wind * 8 + hit * 5 if second else wind * 5 if side == 1 else 0
            strike = hit * 5 if not second and side == 1 else 0
            wx = sx + side * (5 + step - wind * 2) + strike
            wy = y - 11 + lift + strike // 2
            self.piston(sx, y + 4, wx, wy, 4)
            self.hub(sx, y + 4, 6)
            self.panel(wx - 6, wy - 7, 14, 15, 4)
            self.box(1, wx - 4, wy - 4, 9, 3)
            self.box(6, wx - 4, wy - 3, 7, 1)

    def explosion(self, i):
        for j in range(7):
            ang = tau * j / 7 + i * 0.3
            r = 3 + i * 4
            x = round(cos(ang) * r)
            y = 19 + round(sin(ang) * r)
            self.disk(0, x, y, 5 - i)
            self.disk(6, x, y, 4 - i)
            self.disk(2, x + 1, y, 3 - i)
        if i < 3:
            self.disk(7, 0, 19, 8 - i * 2)
            self.poly(7, -16, 19, -1, 21, 0, 36, 2, 21, 17, 19, 1, 18, 0, 3, -1, 18)

    def paint(self, name, action, i):
        if action == "death":
            self.explosion(i)
            return self.image
        step = (1, 3, -1, -3)[i] if action == "move" else 0
        bob = (0, -2, 1, -1)[i] if action == "move" else i if action == "idle" else 0
        wind = i + 1 if action.startswith("tell") else 0
        hit = (2, 3, 1)[i] if action.startswith("attack") else 0
        if action == "hurt":
            wind, bob = 1, -3
        if action == "stagger":
            wind, bob = (2, 1, 0)[i], (-4, -5, -3)[i]
        second = action.endswith("2")
        if name in ("walker", "shield"):
            self.humanoid(name == "shield", bob, step, wind, hit)
        elif name in ("heavy", "jumper"):
            self.beast(name == "heavy", bob, step, wind, hit, second)
        elif name in ("flier", "wing"):
            self.flyer(name == "wing", bob, step, wind, hit, second)
        elif name == "turret":
            self.cannon(bob, step, wind, hit)
        elif name == "vents":
            if action == "stagger":
                step = -3
            self.vents(bob, step, wind, hit, second)
        else:
            self.giant(bob, step, wind, hit, second)
        return self.image


def build(name):
    data = skeleton(name)
    w, h = data["frame"]
    sheet = Image.new(
        "RGBA", (w * sum(len(a["frames"]) for a in data["anims"].values()), h)
    )
    for anim, track in data["anims"].items():
        for i, idx in enumerate(track["frames"]):
            tile = Model(data).paint(name, anim, i)
            sheet.paste(tile, (idx * w, 0))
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
