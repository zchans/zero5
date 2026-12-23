#!/usr/bin/env python3
"""Lists what happened in a playtest, tick by tick: encounters, waves, events and phases.

    python3 tools/level/timeline.py [build/play/…/record.jsonl] [--json]

Without a record the newest one is taken. ENCOUNTERS.md explains the table.
"""
import argparse
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import play  # noqa: E402
import validate  # noqa: E402


def read(record):
    """The rows of the table, each with who was there and where the player stood."""
    lines = play.read_record(record)
    try:
        level = json.loads((record.parent / "level.json").read_text(encoding="utf-8"))
        names = {**play.names_of(level), **play.called({room["id"]: room["name"] for room in level["rooms"]})}
    except (OSError, ValueError):
        names = {}  # a record that was moved: the ids do as well
    ticks = {line["tick"]: line for line in lines if line["type"] == "tick"}
    rows = play.happened(lines, names)
    for row in rows:
        now = ticks.get(row["tick"], {})
        row["x"] = now.get("player", [None])[0]
        row["there"] = [names.get(item, item) for item in now.get("guards", {})]
        row["there"] += ["%s %d 点" % (names.get(item, item), boss[2]) for item, boss in now.get("bosses", {}).items()]
    return rows


def table(rows):
    lines = ["| 帧 | 进房间后 | 玩家 x | 发生了什么 | 这一帧在场 |", "| --- | --- | --- | --- | --- |"]
    return "\n".join(lines + ["| %d | %s | %s | %s | %s |" % (
        row["tick"], "" if row["at"] is None else str(row["at"]), "" if row["x"] is None else round(row["x"]), row["text"], "、".join(row["there"])) for row in rows])


def main(argv=None):
    parser = argparse.ArgumentParser(description="列出一次试玩里逐帧发生了什么")
    parser.add_argument("record", metavar="RECORD", type=Path, nargs="?", help="试玩记录，默认是最新的一份")
    parser.add_argument("--json", action="store_true", help="输出机器可读的结果")
    validate.use_utf8()
    args = parser.parse_args(argv)
    record = args.record or max(play.SESSIONS.glob("*/record.jsonl"), default=None)
    if not record or not any(line["type"] in ("start", "tick", "room") for line in play.read_record(record)):
        print("没有试玩记录%s" % ("：%s" % record if record else "，先试玩一次"), file=sys.stderr)
        return 1
    rows = read(record)
    print(json.dumps(rows, ensure_ascii=False) if args.json else table(rows))
    return 0


if __name__ == "__main__":
    sys.exit(main())
