"""Preview validated sprites in stage coordinates; all output is outside the source tree."""

from argparse import ArgumentParser
from pathlib import Path
import sys
from PIL import Image, ImageDraw
from check import check, require, read_png
from spec import COMMON, ORDINARY

GROUND = 127


def scenery(root, bright, offset, stamps):
    im = Image.new("RGBA", (240, 160), "#d4d9de" if bright else "#17213a")
    pen = ImageDraw.Draw(im)
    for x in range(0, 240, 16):
        pen.line((x, 16, x, 159), "#bcc6cf" if bright else "#222f48")
    for y in range(16, 160, 16):
        pen.line((0, y, 239, y), "#bcc6cf" if bright else "#222f48")
    folder = root if root.name == "map" else root / "map"
    for layer in ["far", "mid"]:
        file = folder / (layer + ".png")
        if file.is_file():
            bg = read_png(file)
            start = (offset // 2 if layer == "far" else offset) % 480
            im.alpha_composite(bg, (-start, 0))
            im.alpha_composite(bg, (480 - start, 0))
    file = folder / "tiles.png"
    if file.is_file():
        tile = read_png(file).crop((0, 0, 16, 16))
        for x in range(0, 240, 16):
            for y in (128, 144):
                im.alpha_composite(tile, (x, y))
    else:
        pen.rectangle((0, 128, 239, 159), "#273750")
        for x in range(0, 240, 16):
            pen.rectangle((x, 128, x + 14, 130), "#596681")
            pen.line((x, 128, x + 14, 128), "#89b3cb")
    for spec in stamps:
        name, *values = spec.split(":")
        require(
            len(values) == 5 and Path(name).name == name,
            "--stamp 格式为 name:x:y:w:h:index",
        )
        x, y, w, h, i = map(int, values)
        src = read_png(folder / (name + ".png"))
        require(
            w > 0
            and h > 0
            and src.width % w == 0
            and src.height % h == 0
            and 0 <= i < src.width // w * (src.height // h),
            "图块尺寸或帧号错误",
        )
        u, v = i % (src.width // w) * w, i // (src.width // w) * h
        require(0 <= x <= 240 - w and 16 <= y <= 160 - h, "图块越界或进入状态栏")
        im.alpha_composite(src.crop((u, v, u + w, v + h)), (x, y))
    pen.rectangle((0, 0, 239, 15), "#0e1629")
    pen.text((5, 1), "AS01   /   240 x 160", fill="#98e8d9", font_size=10)
    return im


def select(actors, requests):
    names = {k.stem: k for k in actors}
    if not requests:
        requests = []
        has_turret = False
        for name, path in names.items():
            rig = actors[path]["rig"]
            if rig not in ORDINARY or (rig == "T" and has_turret):
                continue
            requests.append(name)
            has_turret |= rig == "T"
            if len(requests) == 2:
                break
        if not requests:
            requests = list(names)[:1]
    require(len(requests) <= 2, "单屏最多两名敌人")
    selected = []
    for req in requests:
        name, *parts = req.split(":")
        require(name in names and len(parts) <= 2, f"角色未找到或参数错误 {req}")
        path = names[name]
        data = actors[path]
        key = parts[0] if parts else "idle"
        i = int(parts[1]) if len(parts) == 2 else 0
        require(
            key in data["anims"] and 0 <= i < len(data["anims"][key]["frames"]),
            f"动作或帧号不存在 {req}",
        )
        selected.append((path, data, data["anims"][key]["frames"][i]))
    if len(selected) == 2:
        rigs = [data["rig"] for _, data, _ in selected]
        require(
            all(r in ORDINARY for r in rigs) and rigs.count("T") <= 1,
            "小头目、Boss 单独预览，炮台最多一个",
        )
    return selected


def render(args):
    actors = check(args.root)
    selected = select(actors, args.actor)
    im = scenery(args.root, args.bright, args.offset, args.stamp)
    d = ImageDraw.Draw(im)
    d.rectangle((24, GROUND - 29, 38, GROUND), fill="#15414f", outline="#79f9da")
    d.line((28, GROUND - 24, 38, GROUND - 24), "#e5fff6")
    if args.guides:
        for y, c in [(24, "#69f0de"), (21, "#f3b569")]:
            for x in range(39, 240, 5):
                d.line((x, GROUND - y, x + 2, GROUND - y), c)
    positions = [113, 195] if len(selected) == 2 else [145]
    for pos, (path, data, i) in zip(positions, selected):
        w, h = data["frame"]
        fx, fy = data["foot"]
        tile = read_png(path).crop((i * w, 0, (i + 1) * w, h))
        left = pos - fx
        top = GROUND - fy
        box = tile.getbbox()
        require(
            0 <= left + box[0]
            and left + box[2] <= 240
            and 16 <= top + box[1]
            and top + box[3] <= 160,
            "角色超出画面或占用状态栏",
        )
        im.alpha_composite(tile, (left, top))
        if args.guides:
            x, y, bw, bh = data["body"]
            d.rectangle(
                (left + x, top + y, left + x + bw - 1, top + y + bh - 1),
                outline="#ffbc57",
            )
            d.line((pos - 2, GROUND, pos + 2, GROUND), "#ff6682")
    return im


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path, nargs="?", default=COMMON)
    parser.add_argument("--actor", action="append", metavar="NAME[:ACTION[:INDEX]]")
    parser.add_argument(
        "--stamp", action="append", default=[], metavar="NAME:X:Y:W:H:INDEX"
    )
    parser.add_argument("--offset", type=int, default=0)
    parser.add_argument("--bright", action="store_true")
    parser.add_argument("--guides", action="store_true")
    parser.add_argument("--out", type=Path, default=COMMON.parents[3] / "build/as01")
    args = parser.parse_args()
    try:
        require(
            not args.out.resolve().is_relative_to(args.root.resolve()),
            "预览目录不能写进素材目录",
        )
        im = render(args)
        args.out.mkdir(parents=True, exist_ok=True)
        for factor in (1, 4):
            file = args.out / f"preview-{factor}x.png"
            im.resize((240 * factor, 160 * factor), Image.Resampling.NEAREST).save(file)
            print(file)
    except (ValueError, OSError) as err:
        sys.exit(str(err))
