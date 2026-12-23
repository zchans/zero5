#!/usr/bin/env python3
"""Checks the layout of a Tiled map: guards, crowds, landings and the ways between rooms.

    python3 tools/level/check.py levels/demo.tmj [--json]
    python3 tools/level/check.py - --base levels [--name NAME] < draft.tmj
    python3 tools/level/check.py levels/demo.tmj --record build/play/…/record.jsonl

The rules run in the game itself, see CHECKS.md. A broken rule gives the exit code 1, and
the map does not count as accepted. Records of playtests of the very same level are used
as evidence; without --record, those in build/play are looked through.
"""
import argparse
import json
import math
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
import export  # noqa: E402
import play  # noqa: E402
import validate  # noqa: E402

DRAFTS = validate.ROOT / "build/check"  # where the editor puts its copies
LIMIT = 120      # seconds
RECORDS = 5      # the newest that are looked at
RECORD_VERSION = 2  # of play_stage.gd; earlier ones do not tell when the player stood
LEVELS = {"fail": "不合规则", "risk": "风险", "note": "提示"}
BODY = (30, 18)  # height and width of the player
SHOTS = {"idle": "站射", "run": "跑射"}


def start_of(record):
    first = next(iter(play.read_record(record)), {})
    return first if first.get("type") == "start" else {}


def usable(record, digest):
    start = start_of(record)
    return start.get("digest") == digest and start.get("schema_version") == RECORD_VERSION


def records_of(digest):
    """Playtests of this very level, the newest first."""
    found = sorted((path for path in play.SESSIONS.glob("*/record.jsonl")
                    if play.SESSION_NAME.fullmatch(path.parent.name)), reverse=True)
    return [path for path in found if usable(path, digest)][:RECORDS]


def check(map_path, base, source, records=None, tied=False, folder=None):
    """`records` of playtests are looked for if there are none given. `folder` is where the temporary files go."""
    result, texts = export.run(map_path, base, source)
    if not texts:
        return result
    try:
        for record in records or []:
            if start_of(record).get("digest") != result["digest"]:
                raise play.CannotPlay("other_level", "%s 不是这份地图的试玩记录" % record)
            if not usable(record, result["digest"]):
                raise play.CannotPlay("old_record", "%s 是旧格式的试玩记录，没有写玩家何时落地，请重新试玩" % record)
        records = records_of(result["digest"]) if records is None else records
        with tempfile.TemporaryDirectory(prefix="zero5-check-", dir=folder) as folder:
            folder = Path(folder).resolve()
            export.write(*texts, folder / "level.json")
            answer = folder / "check.json"
            arguments = ["--level=" + (folder / "level.json").as_posix(), "--out=" + answer.as_posix()]
            arguments += ["--record=" + record.resolve().as_posix() for record in records]
            code = None
            try:
                code, _ = play.run_game("res://editor/check_stage.tscn", arguments, folder, tied, headless=True, settings=False, limit=LIMIT)
            except subprocess.TimeoutExpired:
                pass
            log = (folder / "game.log").read_text(encoding="utf-8", errors="replace").strip().splitlines()
            if code is None:
                errors = [line for line in log if "ERROR" in line]
                raise play.CannotPlay("timeout", "检查超过 %d 秒没有结束%s" % (LIMIT, "：" + errors[0] if errors else ""))
            if not answer.is_file():
                raise play.CannotPlay("crashed", "检查意外中断，代码 %d：%s" % (code, log[-1] if log else ""))
            found = json.loads(answer.read_text(encoding="utf-8"))
        if found["problems"]:
            result["errors"] = [{"code": "refused", "message": text, "pointer": ""} for text in found["problems"]]
            raise play.CannotPlay("refused", "")
        for finding in found["findings"]:
            if finding.get("played"):
                finding["played"]["record"] = str(records[finding["played"]["record"]])
        level = json.loads(texts[0])
        visited = [room["id"] for room in found["rooms"]]
        found["findings"] += [{"rule": "unchecked", "level": "note", "room": room["id"], "objects": [], "marks": []}
                              for room in level["rooms"] if room["id"] not in visited]
        describe(found["findings"], level)
        rooms, levels = [room["id"] for room in level["rooms"]] + [""], list(LEVELS)
        found["findings"].sort(key=lambda finding: (levels.index(finding["level"]), rooms.index(finding["room"]), finding.get("at", [0])[0]))
        result.update(rooms=found["rooms"], records=[str(path) for path in records], findings=found["findings"])
        result["ok"] = not any(finding["level"] == "fail" for finding in result["findings"])
    except play.CannotPlay as error:
        result["ok"] = False
        result.setdefault("errors", error.errors)
    except OSError as error:
        result.update(ok=False, errors=[{"code": "unwritable", "message": "写不了临时文件，%s：%s" % (error.filename, error.strerror), "pointer": ""}])
    return result


# --- for people ----------------------------------------------------------------------

def spot(point):
    return "(%d, %d)" % tuple(round(value) for value in point)


def when(played):
    return "试玩 %s 第 %d 帧" % (Path(played["record"]).parent.name, played["tick"])


def describe(findings, level):
    """Adds a `title` and the `lines` of the explanation. Each line starts with where it
    comes from: the geometry, a simulated patrol or a playtest."""
    names = play.names_of(level)
    rooms = play.called({room["id"]: room["name"] for room in level["rooms"]})
    for finding in findings:
        title, lines = globals()["about_" + finding["rule"]](finding, names, rooms)
        subject = "、".join(names[item] for item in finding["objects"]) if len(finding["objects"]) == 1 else rooms.get(finding.get("room"), "")
        finding["title"] = "%s：%s" % (subject, title) if subject else title
        finding["lines"] = ["%s　%s" % line for line in lines]
        finding["text"] = "\n".join([finding["title"]] + finding["lines"])


def about_guard(finding, _names, _rooms):
    failed, at = finding["failed"], finding["at"]
    titles, parts = [], []

    def add(key, title, here, there):
        if key in failed:
            titles.append(title)
            x = round(failed[key]["x"])
            parts.append(here if x == round(at[0]) else there % x)
    if failed.get("buried", {}).get("outside"):
        add("buried", "身体超出房间边缘", "站在脚点上时身体有一部分在房间外", "巡逻到 x=%d 时身体有一部分在房间外")
    else:
        add("buried", "身体埋进地形", "站在脚点上时身体和地形重叠", "巡逻到 x=%d 时身体撞进地形")
    add("floor", "脚下没有地面", "脚点下面没有地面", "巡逻到 x=%d 时脚下没有地面")
    side = "左" if finding["side"] < 0 else "右"
    if "stand" in failed:
        titles.append("没有射击位置")
        parts.append("玩家从%s边过来，离守卫约 %d 到 %d px 的地方都站不稳，要有高度差不超过 %d px、宽 %d px 的平地" % ((side, failed["stand"]["near"], failed["stand"]["far"]) + BODY))
    for why, title in (("miss", "站着打不到"), ("blocked", "子弹被挡住")):
        kinds = [kind for kind in SHOTS if failed.get(kind, {}).get("why") == why]
        if not kinds:
            continue
        titles.append(title)
        shots = "从%s边 %s %s" % (side, spot(finding["stand"]), "和".join(SHOTS[kind] for kind in kinds))
        if why == "miss":
            parts.append("%s，子弹高度对不上，只重叠 %d px，至少要 4 px" % (shots, min(finding["overlap"][kind] for kind in kinds)))
        else:
            parts.append("%s，子弹到不了 x=%d 处的守卫，中间有地形或踏板" % (shots, round(failed[kinds[0]]["x"])))
    lines = [("估算", "。".join(parts))]
    if finding["played"]:
        lines.append(("实测", "%s时被击破" % when(finding["played"])))
    return titles[0], lines


def about_spawn(finding, _names, _rooms):
    if finding["why"] == "buried":
        return "身体埋进地形", [("估算", "出生点 %s 处身体和地形重叠" % spot(finding["at"]))]
    return "脚下没有地面", [("估算", "出生点 %s 悬空，开局会先落下" % spot(finding["at"]))]


def about_close(finding, names, _rooms):
    pairs = ["%s 和 %s 的巡逻范围连身体重叠 %d px" % (names[one], names[other], math.ceil(common)) for one, other, common in finding["pairs"]]
    return "%s 会叠在一起" % "、".join(names[item] for item in finding["objects"]), [
        ("估算", "%s。走到同一处时看起来只有一名，子弹却一样多。%s，或缩小巡逻半径" % (
            "，".join(pairs), "至少再拉开 %d px" % math.ceil(finding["pairs"][0][2]) if len(pairs) == 1 else "每一对都要再拉开这么多"))]


def about_crowd(finding, names, _rooms):
    who = "、".join(names[item] for item in finding["objects"])
    fewer = finding["count"] < len(finding["objects"])  # of an encounter not all are there at once
    view = "左上角在 %s 的一屏里%s %d 名守卫：%s" % (spot(finding["marks"][0][1:3]), "放得下这些守卫，按波次和同时在场上限会有" if fewer else "有",
                                        finding["count"], who)
    seconds = finding["ticks"] / play.TICKS
    if "tick" in finding:
        lines = [("模拟", "%s，最多允许 2 名。观察守卫巡逻 %.0f 秒，第 %d 帧时走到这样的位置" % (view, seconds, finding["tick"]))]
    else:
        lines = [("估算", "%s，最多允许 2 名。只在巡逻恰好凑到一起时发生，观察守卫巡逻 %.0f 秒没有遇到" % (view, seconds))]
    if finding["locked"]:
        lines.append(("说明", "这个房间要清空守卫才放行，人数单独列出，不算不合规则"))
    if finding["played"]:
        lines.append(("实测", "%s画面里有 %d 名，是最多的一刻" % (when(finding["played"]), finding["played"]["count"])))
    if finding["level"] == "risk":
        lines.append(("待实测", "还没有在试玩里遇到"))
    return "同屏 %d 名守卫" % finding["count"] if "tick" in finding else "巡逻时可能同屏 %d 名守卫" % finding["count"], lines


def cut(missing):
    return "、".join("%s差 %d px" % (label, missing[key]) for key, label in (("x", "横向"), ("above", "上方"), ("below", "下方")) if missing[key])


def about_unchecked(_finding, _names, _rooms):
    return "还没有出生点，没有检查", [("待实测", "放一个出生点再检查，守卫、同屏和落点才会量到")]


def about_blind(finding, _names, _rooms):
    start, end, played = finding["from"], finding["to"], finding["played"]
    drop = round(end[1] - start[1])
    way = "，".join(["从 %s 到 %s" % (spot(start), spot(end))] + ["缺口宽 %d px" % finding["gap"]] * bool(finding["gap"])
                   + ["落差 %d px" % drop] * (drop > 0) + ["升高 %d px" % -drop] * (drop < 0))
    lines = [("估算", "%s。离地时镜头里看不全落点，%s。试过的跑、跳、冲刺和下穿都不能先看到它" % (way, cut(finding["missing"])))]
    if not played:
        lines.append(("待实测", "试玩时照这样走一次再检查，会显示实际帧数"))
    else:
        moves = "%s%s，第 %d 帧落地" % (when(played), "起跳" if played["jump"] else "离开地面", played["landed"])
        sight = "落点全程可见" if not any(played["missing"].values()) else \
            "落地时仍看不全" if played["lead"] < 0 else "落地前 %d 帧才看全落点" % played["lead"]
        rule = "起跳时就要看见" if played["jump"] else "至少要 14 帧"
        lines.append(("实测", "%s，%s%s" % (moves, sight, "，" + rule if any(played["missing"].values()) else "")))
    return "看不见 %s 的落点" % spot(end), lines


def about_exit(finding, _names, _rooms):
    if finding["why"] == "floor":
        return "悬空，走不到", [("估算", "站在地面上才能离开，出口 %s 上下 6 px 内没有地面" % spot(finding["at"]))]
    if finding["why"] == "climb":
        return "够不到梯子", [("估算", "从能到的地面走过去或跳起来，都抓不到通往出口的梯子")]
    parts = ["隔 %d px" % finding["gap"]] * bool(finding["gap"])
    parts += ["%s %d px" % (("高", finding["rise"]) if finding["rise"] > 0 else ("低", -finding["rise"]))] * bool(finding["rise"])
    lines = [("估算", "靠跑、跳、冲刺和梯子到不了出口所在的地面，最近的地方是 %s，%s。没有算蹬墙" % (spot(finding["from"]), "，".join(parts) or "中间有墙"))]
    lines.append(("实测", "%s离地，第 %d 帧落在出口所在的地面" % (when(finding["played"]), finding["played"]["landed"])) if finding["played"] else ("待实测", "试玩时走到出口再检查，这一条会变成提示"))
    return "可能走不到", lines


def about_link(finding, names, _rooms):
    more = finding["more"]
    for full in sorted(names, key=len, reverse=True):  # what people call it, instead of the id
        more = more.replace(full, names[full])
    return finding["title"], [("说明", more)]


about_event = about_link


def about_boss(finding, _names, _rooms):
    part = {"hover": "在脚点上方悬停时", "dash": "冲到 x=%d 的路上" % round(finding["to"][0]), "turn": "冲到 x=%d 再升起时" % round(finding["to"][0])}[finding["why"]]
    return "会飞进地形", [("估算", "%s身体%s。首领从脚点朝房间中间冲刺，来回飞，改冲刺距离或脚点" % (
        part, "有一部分在房间外" if finding["outside"] and finding["why"] != "hover" else "和地形重叠"))]


def tell(result):
    """Adds a `text` for people to the result and to everything that it lists."""
    if "findings" in result:
        pending = sum(finding["level"] == "risk" and "played" in finding for finding in result["findings"])
        result["verdict"] = "fail" if not result["ok"] else "pending" if pending else "pass"
        counts = ["%d %s%s" % (count, "条" if key == "note" else "处", label) for key, label in LEVELS.items()
                  if (count := sum(finding["level"] == key for finding in result["findings"]))]
        bosses = sum(room["bosses"] for room in result["rooms"])
        result["text"] = "%s，查了 %d 个房间、%d 名守卫%s%s" % (
            "，".join(counts) or "没有发现问题", len(result["rooms"]), sum(room["guards"] for room in result["rooms"]), "、%d 个首领" % bosses if bosses else "",
            {"fail": "，还不能验收", "pending": "，%d 处待实测" % pending, "pass": ""}[result["verdict"]])
    else:
        result["text"] = "没有检查，%d 处错误" % len(result["errors"])
    play.tell_errors(result.get("errors", []))


def told(result):
    lines = [result["text"]]
    lines += ["  " + (validate.describe(error) if error["pointer"] else error["text"]) for error in result.get("errors", [])]
    for finding in result.get("findings", []):
        lines.append("%s  %s" % (LEVELS[finding["level"]], finding["title"]))
        lines += ["    " + line for line in finding["lines"]]
    if "findings" in result:
        lines.append("摘要  %s" % result["digest"])
        lines += ["记录  %s" % record for record in result["records"]]
    return "\n".join(lines)


def main(argv=None):
    parser = argparse.ArgumentParser(description="检查地图里守卫的位置、同屏人数和落点")
    parser.add_argument("map", metavar="MAP", help="地图文件，可以是草稿的副本，- 表示从标准输入读取")
    parser.add_argument("--base", type=Path, help="图块集路径相对的目录，默认是地图所在目录")
    parser.add_argument("--name", help="结果里写的来源名，默认是地图的位置")
    parser.add_argument("--record", type=Path, action="append", metavar="RECORD", help="用作实测的试玩记录，可以写多次，默认在 build/play 里找")
    parser.add_argument("--tied", action="store_true", help="标准输入关闭时停止检查，供编辑器使用")
    parser.add_argument("--json", action="store_true", help="输出机器可读的结果")
    validate.use_utf8()
    args = parser.parse_args(argv)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    base, source = play.origin(parser, args)
    copy = Path(args.map).resolve().parent
    ours = args.tied and copy.parent == DRAFTS and bool(play.SESSION_NAME.fullmatch(copy.name))  # made by the editor for this run
    result = check(args.map, base, source, args.record, args.tied, copy if ours else None)
    tell(result)
    if ours:
        play.tidy(DRAFTS, keep=0)
        shutil.rmtree(copy, ignore_errors=True)
    if args.json:
        print(json.dumps(result, ensure_ascii=False))
    else:
        print(told(result), file=sys.stdout if result["ok"] else sys.stderr)
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
