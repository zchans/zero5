"""AS01. Pixel units, exclusive body end, inclusive foot, 60 Hz time."""

from pathlib import Path

COMMON = Path(__file__).resolve().parents[2] / "prototype/assets/stages/common"
# filename, rig id, frame width/height, body width/height, height above ground
RIGS = {
    "walker": ("W", 56, 48, 18, 26, 0),
    "shield": ("S", 64, 48, 24, 30, 0),
    "flier": ("F", 64, 48, 20, 16, 16),
    "turret": ("T", 64, 48, 16, 28, 0),
    "jumper": ("J", 64, 48, 24, 26, 0),
    "heavy": ("heavy", 96, 72, 48, 40, 0),
    "wing": ("wing", 112, 80, 48, 40, 4),
    "vents": ("vents", 96, 72, 48, 40, 0),
    "biped": ("biped", 96, 80, 48, 40, 0),
}
ORDINARY = {"W", "S", "F", "T", "J"}
MINI = {"heavy", "wing", "vents", "biped"}


def motions(rig):
    counts = {"idle": 4 if rig == "boss" else 2, "move": 4}
    if rig in ORDINARY:
        counts.update(tell=2, attack=3)
    else:
        for i in range(1, 5 if rig == "boss" else 3):
            counts["tell" + str(i)] = 3
            counts["attack" + str(i)] = 4 if rig == "boss" else 3
        if rig == "boss":
            counts["half"] = 6
        counts["stagger"] = 3
    counts.update(hurt=1, death=5 if rig == "boss" else 4)
    return counts


# Each entry is a sequence of pose holds in 60 Hz ticks.
PACE = {
    "walker": dict(idle=[20, 16], move=[9, 10, 9, 10], tell=[9, 13], attack=[3, 5, 10]),
    "shield": dict(
        idle=[23, 19], move=[12, 10, 12, 10], tell=[10, 16], attack=[4, 7, 12]
    ),
    "flier": dict(idle=[9, 8], move=[5, 4, 6, 5], tell=[7, 11], attack=[3, 7, 6]),
    "turret": dict(
        idle=[24, 20], move=[8, 12, 8, 12], tell=[11, 15], attack=[3, 6, 12]
    ),
    "jumper": dict(idle=[14, 10], move=[6, 5, 8, 4], tell=[8, 14], attack=[5, 9, 6]),
    "heavy": dict(
        idle=[24, 18],
        move=[12, 11, 12, 11],
        tell1=[6, 9, 13],
        attack1=[5, 11, 9],
        tell2=[9, 10, 11],
        attack2=[4, 8, 13],
    ),
    "wing": dict(
        idle=[12, 9],
        move=[7, 6, 9, 6],
        tell1=[5, 6, 9],
        attack1=[4, 8, 6],
        tell2=[6, 8, 12],
        attack2=[3, 6, 11],
    ),
    "vents": dict(
        idle=[17, 13],
        move=[6, 5, 11, 7],
        tell1=[7, 8, 9],
        attack1=[4, 9, 8],
        tell2=[6, 9, 14],
        attack2=[5, 10, 7],
    ),
    "biped": dict(
        idle=[16, 14],
        move=[9, 8, 9, 8],
        tell1=[4, 6, 9],
        attack1=[3, 5, 10],
        tell2=[7, 9, 12],
        attack2=[3, 7, 12],
    ),
}
REACTION = dict(hurt=[9], stagger=[6, 16, 8], death=[4, 5, 6, 8])


def skeleton(name):
    rig, w, h, bw, bh, lift = RIGS[name]
    foot = [w // 2, h - 3]
    body = [foot[0] - bw // 2, foot[1] + 1 - lift - bh, bw, bh]
    anims = {}
    i = 0
    for key, count in motions(rig).items():
        ticks = (REACTION[key] if key in REACTION else PACE[name][key]).copy()
        anims[key] = dict(
            frames=list(range(i, i + count)), ticks=ticks, loop=key in ("idle", "move")
        )
        i += count
    return dict(version=2, rig=rig, frame=[w, h], foot=foot, body=body, anims=anims)
