"""Check common or a stage directory. Exit nonzero on the first invalid artifact."""

import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
import sys
from PIL import Image, ImageChops
from spec import COMMON, RIGS, ORDINARY, MINI, motions, skeleton


def require(condition, why):
    if not condition:
        raise ValueError(why)


def vector(a, n):
    return isinstance(a, list) and len(a) == n and all(type(i) is int for i in a)


def manifest(root, files):
    source = root / "SOURCE.md"
    require(source.is_file(), "缺少 SOURCE.md")
    entries = {}
    for line in source.read_text(encoding="utf-8").splitlines():
        if not line.startswith("|"):
            continue
        cells = [s.strip() for s in line.strip("|").split("|")]
        if not cells[0].endswith((".json", ".png")):
            continue
        key = cells[0]
        require(len(cells) == 4 and key not in entries, f"{key} 来源行应唯一且含四列")
        _, lic, note, digest = cells
        require(lic in ("自制", "CC0") and note, f"{key} 缺来源说明或许可不允许")
        if lic == "CC0":
            require(
                re.search(r"https?://\S+", note)
                and re.search(r"\b[0-9a-f]{64}\b", note)
                and re.search(r"\d{4}-\d\d-\d\d", note),
                f"{key} 缺原始发布页、日期或原始 SHA-256",
            )
        entries[key] = digest
    for file in files:
        require(file.name in entries, f"SOURCE.md 漏记 {file.name}")
        require(
            entries.pop(file.name) == sha256(file.read_bytes()).hexdigest(),
            f"{file.name} SHA-256 不符",
        )
    require(not entries, f"SOURCE.md 多余记录 {sorted(entries)}")


def read_png(file):
    with Image.open(file) as im:
        require(im.format == "PNG" and not im.is_animated, "需要单张 PNG")
        im = im.convert("RGBA")
    alpha = im.getchannel("A")
    require(not any(alpha.histogram()[1:255]), "存在半透明像素")
    # PNG may retain arbitrary RGB under completely transparent pixels.
    im.paste((0, 0, 0, 0), mask=alpha.point(lambda v: 255 - v))
    return im


def actor(meta, im, name, common):
    data = json.loads(meta.read_text(encoding="utf-8"))
    require(
        isinstance(data, dict)
        and type(data.get("version")) is int
        and data["version"] in (1, 2),
        "未知角色格式",
    )
    rig = data.get("rig")
    require(isinstance(rig, str) and rig in ORDINARY | MINI | {"boss"}, "未知骨架")
    for prop, length in [("frame", 2), ("body", 4), ("foot", 2)]:
        require(vector(data.get(prop), length), f"{prop} 需要 {length} 个整数")
    w, h = data["frame"]
    fx, fy = data["foot"]
    x, y, bw, bh = data["body"]
    require(
        0 < w <= 240 and 0 < h <= 144 and im.height == h and im.width % w == 0,
        "画布或横排 PNG 尺寸错误",
    )
    require(0 <= fx < w and 0 <= fy < h, "脚底点越界")
    require(
        0 <= x < x + bw <= w and 0 <= y < y + bh <= h and x <= fx < x + bw,
        "身体框越界或偏离中线",
    )
    lift = fy + 1 - y - bh
    if rig in ("F", "wing"):
        require(0 < lift <= 20 and lift + bh >= 28, "飞行身体框未覆盖离地 20–28 px")
    else:
        require(bh >= 26 and lift == 0, "地面身体框须贴地且高至少 26 px")
    for shot in [21, 24]:
        require(
            min(lift + bh, shot + 4) - max(lift, shot - 4) >= 4,
            "身体框与射线重叠不足 4 px",
        )
    for code, _, _, rw, rh, _ in RIGS.values():
        if rig == code:
            require((bw, bh) == (rw, rh), "身体框与骨架尺寸不匹配")
    if common:
        require(name in RIGS, "未定义的公共骨架")
        expected = skeleton(name)
        for prop in ("rig", "frame", "foot", "body"):
            require(data[prop] == expected[prop], f"公共骨架 {prop} 与规格不符")
    expected = motions(rig)
    anims = data.get("anims")
    require(isinstance(anims, dict) and expected.keys() <= anims.keys(), "缺少规定动作")
    if common:
        require(anims.keys() == expected.keys(), "公共骨架动作数量错误")
    seen = []
    tells = []
    idle = []
    for action, record in anims.items():
        require(isinstance(record, dict), f"{action} 动作格式错误")
        ids = record.get("frames")
        require(
            isinstance(ids, list)
            and ids
            and vector(ids, expected.get(action, len(ids))),
            f"{action} 帧数或帧号错误",
        )
        ticks = record.get("ticks")
        timing_error = "预告时长" if action.startswith("tell") else "时长"
        if data["version"] == 1:
            require(type(ticks) is int, f"{action} {timing_error}应为整数")
            ticks = [ticks] * len(ids)
        require(
            vector(ticks, len(ids)) and min(ticks) > 0,
            f"{action} {timing_error}应为每格正整数",
        )
        require(type(record.get("loop")) is bool, f"{action} 循环字段错误")
        if action in expected:
            require(
                record["loop"] == (action in ("idle", "move")), f"{action} 循环设置错误"
            )
        if action.startswith("tell"):
            require(18 <= sum(ticks) <= 30, f"{action} 预告时长必须为 18–30 帧")
        for i in ids:
            require(0 <= i < im.width // w, f"{action} 帧号 {i} 越界")
            tile = im.crop((i * w, 0, (i + 1) * w, h))
            alpha = tile.getchannel("A")
            require(alpha.getbbox(), f"{action} 第 {i} 帧为空")
            l, t, r, b = alpha.getbbox()
            if common and data["version"] == 2:
                require(
                    l > 0 and t > 0 and r < w and b < h, f"{action} 第 {i} 帧轮廓触边"
                )
            if action != "death":
                row = b - 1
                left, _, right, _ = alpha.crop((0, row, w, row + 1)).getbbox()
                offset = abs(left + right - 1 - 2 * fx) / 2
                if rig in ("F", "wing"):
                    supported = row < fy
                elif rig == "J" and action == "attack":
                    supported = 0 <= fy - row <= 8 and offset <= bw / 2
                elif action == "idle" or rig in ("T", "vents"):
                    supported = row == fy and offset <= 1.5
                else:
                    supported = row == fy and offset <= bw / 2 + 2
                require(
                    supported,
                    f"{action} 第 {i} 帧脚底偏移，实测 x={(left+right-1)/2} y={row}",
                )
                require(
                    alpha.crop((x, y, x + bw, y + bh)).getbbox(),
                    f"{action} 第 {i} 帧与身体框分离",
                )
            if action.startswith("tell"):
                tells.append((action, alpha))
            elif action == "idle":
                idle.append(alpha)
        seen.extend(ids)
    # Compare masks after resolving all tracks, independent of JSON key order.
    for index, (action, mask) in enumerate(tells):
        area = mask.histogram()[255]
        for other in idle + [m for _, m in tells[:index]]:
            changed = ImageChops.difference(mask, other).histogram()[255]
            require(
                changed >= max(8, 0.03 * min(area, other.histogram()[255])),
                f"{action} 预告轮廓与待机或其他预告过于接近",
            )
    require(sorted(seen) == list(range(im.width // w)), "帧数不符或帧号重复、遗漏")
    return data


def check_folder(root, files):
    common = root.name == "common"
    is_map = root.name == "map"
    if common:
        for n in RIGS:
            for ext in (".png", ".json"):
                require((root / (n + ext)).is_file(), f"缺少 {n+ext}")
    actors = {}
    palette = set()
    for f in files:
        require(
            re.fullmatch("[a-z][a-z0-9]*(-[a-z0-9]+)*", f.stem), f"{f.name} 命名错误"
        )
        if f.suffix == ".json":
            require(f.with_suffix(".png").is_file(), f"{f.name} 缺同名 PNG")
            continue
        try:
            im = read_png(f)
            pixels = im.getcolors(maxcolors=91)
            require(pixels is not None, "色数过多")
            colors = {c for count, c in pixels if c[3]}
            require(colors, "图像全透明")
            if is_map:
                palette.update(colors)
                require(len(palette) <= 90, "地图累计色数超过 90")
                if f.stem in ("far", "mid"):
                    require(im.size == (480, 160), "背景尺寸应为 480×160")
                if f.stem in ("tiles", "hazard"):
                    require(
                        im.width % 16 == 0 and im.height % 16 == 0,
                        "图块尺寸应为 16 的倍数",
                    )
            else:
                require(len(colors) <= 15, "角色色数超过 15")
                meta = f.with_suffix(".json")
                require(meta.is_file(), "缺少同名角色 JSON")
                actors[f.stem] = actor(meta, im, f.stem, common)
        except (ValueError, OSError) as exc:
            raise ValueError(f"{f.name} {exc}") from exc
    manifest(root, files)
    return actors


def check(root):
    require(root.is_dir(), f"{root} 不是素材目录")
    groups = {}
    if root.name == "common":
        groups[root] = []
    elif (root / "common").is_dir():
        groups[root / "common"] = []
    for p in sorted(root.rglob("*")):
        if p.is_file() and p.suffix.lower() in (".json", ".png"):
            require(p.suffix == p.suffix.lower(), f"{p.name} 扩展名需小写")
            groups.setdefault(p.parent, []).append(p)
    require(groups, "未找到素材")
    result = {}
    for folder, files in groups.items():
        try:
            for name, data in check_folder(folder, files).items():
                result[folder / (name + ".png")] = data
        except (ValueError, OSError) as exc:
            raise ValueError(f"{folder}: {exc}") from exc
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path, nargs="?", default=COMMON)
    args = parser.parse_args()
    try:
        checked = check(args.root)
        print(f"PASS {args.root} ({len(checked)} actors)")
    except (ValueError, OSError) as err:
        sys.exit(str(err))
