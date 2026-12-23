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


def skeleton(name):
    rig, w, h, bw, bh, lift = RIGS[name]
    foot = [w // 2, h - 3]
    body = [foot[0] - bw // 2, foot[1] + 1 - lift - bh, bw, bh]
    anims = {}
    i = 0
    for key, count in motions(rig).items():
        ticks = (
            24 // count
            if key.startswith("tell")
            else {"idle": 18, "move": 6, "hurt": 9, "stagger": 10}.get(key, 5)
        )
        anims[key] = dict(
            frames=list(range(i, i + count)), ticks=ticks, loop=key in ("idle", "move")
        )
        i += count
    return dict(version=1, rig=rig, frame=[w, h], foot=foot, body=body, anims=anims)
