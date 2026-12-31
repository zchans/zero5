"""List the instances affected by a change to a registered guard preset."""
import argparse
import json
from pathlib import Path

import catalog
import export


def affected(level, template, field):
    for room in level["rooms"]:
        for item in room["objects"]:
            if item["kind"] != "guard":
                continue
            props = item["properties"]
            if props["template"] == template and (not field or props.get(field, "inherit") == "inherit"):
                yield item["id"]


def main():
    parser = argparse.ArgumentParser(description="列出共享模板影响的地图和实例，默认检查 levels 下所有 tmj。")
    parser.add_argument("template", choices=catalog.load()["kinds"]["guard"]["properties"]["template"]["values"])
    parser.add_argument("--field", choices=("frame", "fire"), help="只列继承此字段的实例")
    parser.add_argument("maps", nargs="*", type=Path)
    args = parser.parse_intermixed_args()
    paths = args.maps or sorted((Path(__file__).resolve().parents[2] / "levels").rglob("*.tmj"))
    if not paths:
        parser.error("没有地图")
    lines = []
    for path in paths:
        try:
            text, _ = export.export(json.loads(path.read_bytes()), path.parent, path.name)
        except (OSError, ValueError) as exc:
            parser.error(f"{path} 无法核验，清单不完整。{exc}")
        lines.extend(f"{path}  {name}" for name in affected(json.loads(text), args.template, args.field))
    print("\n".join(lines + [f"检查 {len(paths)} 张地图，影响 {len(lines)} 个实例。"]))


if __name__ == "__main__":
    main()
