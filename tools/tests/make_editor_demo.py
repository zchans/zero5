"""The keys of a playtest that ended at the exit, and where they led, for prototype/tests/editor_demo_test.gd.

    python3 tools/tests/make_editor_demo.py build/playtests/<session>/record.jsonl levels/outpost.tmj

Writes prototype/tests/fixtures/editor_demo.json. The record must be of one run without a retry.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "prototype/tests/fixtures/editor_demo.json"
KEYS = ("held", "pressed", "released", "direction_edge")


def fixture(lines, source):
    start, ticks = lines[0], [line for line in lines if line["type"] == "tick"]
    found = {kind: [line for line in lines if line["type"] == kind] for kind in ("clear", "hit", "defeat", "restart", "menu")}
    if not found["clear"]: raise ValueError("这一局没有走到出口")
    if found["restart"] or found["menu"] or [t["tick"] for t in ticks] != list(range(len(ticks))):
        raise ValueError("这一局中途重试过或开过菜单，请从头到尾打一局")
    keys = []
    for line in ticks:
        now = {key: line[key] for key in KEYS if line.get(key)}
        if keys and keys[-1][1] == now: keys[-1][0] += 1
        else: keys.append([1, now])
    return {"map": source, "level": start["level"], "digest": start["digest"], "entrance": start["entrance"], "settings": start["settings"], "keys": keys,
            "path": [[t["tick"], *t["player"], t["hp"], len(t["guards"])] for t in ticks if t["tick"] % 10 == 0 or t is ticks[-1]],
            "hits": [[line["tick"], line["by"], line["cause"]] for line in found["hit"]],
            "defeats": [[line["tick"], line["id"]] for line in found["defeat"]], "clear": found["clear"][0]["tick"]}


def text(data):
    rows = lambda value: "[\n%s\n]" % ",\n".join(json.dumps(row, ensure_ascii=False) for row in value)
    return "{\n%s\n}\n" % ",\n".join('"%s": %s' % (key, rows(value) if key == "keys" else json.dumps(value, ensure_ascii=False)) for key, value in data.items())


if __name__ == "__main__":
    if len(sys.argv) != 3: sys.exit(__doc__)
    record = [json.loads(line) for line in Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()]
    source = Path(sys.argv[2]).resolve().relative_to(ROOT).as_posix()
    try: data = fixture(record, source)
    except ValueError as error: sys.exit(str(error))
    OUT.write_text(text(data), encoding="utf-8")
    print("%d 帧，受击 %s，击破 %s" % (data["clear"], data["hits"], data["defeats"]))
