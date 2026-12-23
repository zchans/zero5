#!/usr/bin/env python3
"""Compares one or two plans of an AI with the map as it is. The map is never changed.

    python3 tools/level/compare.py levels/demo.tmj --request request.json [-o FOLDER] [--json]
    python3 tools/level/compare.py - --base levels --request request.json < draft.tmj

The request holds the selection and the plans, see REVIEW.md. proposal.py tries every
plan on a copy, then check.py looks at the original and the copies, which tells the
findings that a plan would add or remove.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import signal
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check  # noqa: E402
import context  # noqa: E402
import play  # noqa: E402
import proposal  # noqa: E402
import validate  # noqa: E402

DRAFTS = validate.ROOT / "build/review"  # where the editor puts its copies
PLANS = 2
LEVELS = list(check.LEVELS)  # the worst first
HITS = 3  # that the text of a playtest tells


def read_request(path):
    """Only what is around the selection and the proposals, which have checks of their own."""
    request, problems = context.read(path, "比较请求", (PLANS + 1) * context.FILE_LIMIT), context.Problems()
    context.version(request, "比较请求", problems)
    anything = lambda _value: ""  # noqa: E731
    if context.shape(request, {"schema_version": anything, "selection": anything, "plans": _plans}, {}, "", problems):
        for index, plan in enumerate(request["plans"]):
            context.shape(plan, {"label": context.text(20), "proposal": anything},
                          {"groups": context.entries(context.own_id, context.GROUPS)}, "/plans/%d" % index, problems)
    problems.stop()
    return request


def _plans(value):
    return "" if isinstance(value, list) and 1 <= len(value) <= PLANS else "应为 1 到 %d 个方案" % PLANS


def covers(old, new):
    """Whether a finding tells nothing that another one did not tell already."""
    if any(old.get(name) != new.get(name) for name in ("rule", "room")) or LEVELS.index(old["level"]) > LEVELS.index(new["level"]):
        return False
    if new["rule"] == "crowd":  # fewer of the same guards are nothing new
        return set(new["objects"]) <= set(old["objects"])
    if new["rule"] == "close":  # nor those that are less in each other
        known = {frozenset(pair[:2]): pair[2] for pair in old["pairs"]}
        return all(known.get(frozenset(pair[:2]), 0) >= pair[2] for pair in new["pairs"])
    if old["objects"] != new["objects"]:
        return False
    if new["rule"] == "guard":
        return _faults(new) <= _faults(old)
    return all(old.get(name) == new.get(name) for name in ("title", "why", "from", "to"))


def _faults(finding):
    return {(kind, fault.get("why")) for kind, fault in finding["failed"].items()}


def differences(before, after):
    """The findings that a plan adds, those that it makes milder, and those that it removes."""
    new = [finding for finding in after if not any(covers(old, finding) for old in before)]
    eased = [finding for finding in after if finding not in new and not any(covers(finding, old) for old in before)]
    gone = [old for old in before if not any(covers(finding, old) for finding in after) and not any(covers(old, finding) for finding in eased)]
    return {"new": new, "eased": eased, "gone": gone}


def compare(draft, request, source, folder, tied=False, record=None):
    """Leaves the candidates in the folder, as plan-1.tmj and plan-2.tmj. The keys of the
    `record` of a playtest are played on the map and on every candidate."""
    result = {"ok": True, "source": source, "plans": []}
    maps = []
    for number, plan in enumerate(request["plans"], 1):
        found, data = proposal.check(draft, request["selection"], plan["proposal"], plan.get("groups"))
        proposal.tell(found)
        entry = {"label": plan["label"], "ok": found["ok"], "text": found["text"], "proposal": found}
        result["plans"].append(entry)
        if data and not found["changes"]:
            entry.update(ok=False, text="没有选中任何一组")
        elif data:
            maps.append(folder / ("plan-%d.tmj" % number))
            context.save(maps[-1], proposal.candidate_text(data, draft.base, maps[-1]))
            entry["map"] = str(maps[-1])
    # Playtests do not count here: there are none of a plan, which alone would be a difference.
    with tempfile.TemporaryDirectory(prefix="zero5-compare-") as temporary, ThreadPoolExecutor() as pool:
        copy = Path(temporary).resolve() / "original.tmj"
        context.save(copy, proposal.candidate_text(draft.data, draft.base, copy))
        original, *others = pool.map(lambda path: check.check(path, path.parent, source, [], tied, temporary), [copy] + maps)
        played = list(pool.map(lambda path: replay(path, source, record, temporary, tied), [copy] + maps)) if record else []
    for found in [original] + others:
        check.tell(found)
        if "findings" not in found:  # the game did not run, so nothing can be told about any plan
            return {"ok": False, "text": found["text"], "errors": found["errors"]}
    result.update(digest=original["digest"], findings=original["findings"])
    tried = [entry for entry in result["plans"] if "map" in entry]
    for entry, found in zip(tried, others):
        judge(entry, original["findings"], found, request["selection"]["room"])
    for entry, found in zip([result] + tried, played):
        entry["played"] = found
    result["text"] = "比较了 %d 个方案，原稿有 %d 条提醒" % (len(result["plans"]), len(original["findings"]))
    return result


def replay(path, source, record, folder, tied):
    """What happens on a map with the keys of a playtest."""
    session = Path(folder).resolve() / ("play-" + path.stem)
    session.mkdir()
    found = play.play(path, path.parent, source, session=session, replay=record, headless=True, tied=tied)
    play.tell(found)
    if not found["ok"]:
        return {"ok": False, "text": "，".join([found["text"]] + [error["text"] for error in found["errors"]])}
    ticks = "、".join(str(hit["tick"]) for hit in found["hits"][:HITS]) + "……" * (len(found["hits"]) > HITS)
    parts = ["受击 %d 次" % len(found["hits"]) + ("（第 %s 帧）" % ticks if ticks else ""), "阵亡 %d 次" % len(found["deaths"]),
             "通关" if found["cleared"] else "没有走到出口"]
    return {"ok": True, "text": "，".join(parts), **{key: found[key] for key in ("ticks", "cleared", "hits", "deaths")}}


def judge(entry, before, found, room):
    """What the findings say about a plan. One that breaks another rule cannot be taken."""
    entry.update(differences(before, found["findings"]), findings=found["findings"])
    broken = sum(finding["level"] == "fail" for finding in entry["new"])
    entry["ok"] = not broken
    parts = ["不能采纳，会多出 %d 处不合规则" % broken if broken else entry["text"]]
    parts += ["%s %d 条提醒" % (word, count) for word, count in (
        ("多出", len(entry["new"]) - broken), ("减轻", len(entry["eased"])), ("消除", len(entry["gone"]))) if count]
    if any(finding["rule"] == "unchecked" and finding["room"] == room for finding in found["findings"]):
        parts.append("但这个房间还没有出生点，守卫和同屏人数都没有检查")
    entry["text"] = "，".join(parts)


def told(result):
    lines = [result["text"]] if result["ok"] else [result["text"]] + ["  " + error["text"] for error in result["errors"]]
    lines += ["按键对照  原稿，" + result["played"]["text"]] if "played" in result else []
    for entry in result.get("plans", []):
        lines += ["", "方案 %s：%s" % (entry["label"], entry["text"])] + proposal.told(entry["proposal"]).split("\n")[1:]
        lines += ["按键对照  " + entry["played"]["text"]] if "played" in entry else []
        for key, word in (("new", "多出"), ("eased", "减轻"), ("gone", "消除")):
            for finding in entry.get(key, []):
                lines.append("%s  %s  %s" % (word, check.LEVELS[finding["level"]], finding["title"]))
                lines += ["    " + line for line in finding["lines"]]
        if "map" in entry:
            lines.append("候选  %s" % entry["map"])
    return "\n".join(lines)


def leave(*_):
    """Not without the games, which other threads wait for."""
    for game in list(play.running):
        game.kill()
    sys.exit(1)


def main(argv=None):
    parser = argparse.ArgumentParser(description="比较原稿和一到两个方案，只在副本上试，不改地图")
    parser.add_argument("map", metavar="MAP", help="地图文件，可以是草稿的副本，- 表示从标准输入读取")
    parser.add_argument("--base", type=Path, help="图块集路径相对的目录，默认是地图所在目录")
    parser.add_argument("--name", help="结果里写的来源名，默认是地图的位置")
    parser.add_argument("--request", type=Path, required=True, metavar="FILE", help="比较请求，写有选区和方案")
    parser.add_argument("-o", "--output", type=Path, metavar="FOLDER", help="把候选地图留在这个目录里")
    parser.add_argument("--replay", type=Path, metavar="RECORD", help="用一份试玩记录里的按键在原稿和每个方案上各跑一遍")
    parser.add_argument("--tied", action="store_true", help="标准输入关闭时停止，供编辑器使用")
    parser.add_argument("--json", action="store_true", help="输出机器可读的结果")
    validate.use_utf8()
    args = parser.parse_args(argv)
    signal.signal(signal.SIGTERM, leave)
    base, source = play.origin(parser, args)
    with tempfile.TemporaryDirectory(prefix="zero5-compare-") as temporary:
        folder = args.output or Path(temporary)
        try:
            folder.mkdir(parents=True, exist_ok=True)
            request = read_request(args.request)
            result = compare(context.read_map(args.map, base), request, source, folder.resolve(), args.tied, args.replay)
        except validate.MapError as error:
            lost = all(item["code"] in ("unknown-object", "unknown-room") for item in error.errors)  # by the selection
            result = {"ok": False, "errors": error.errors, "text": "没有比较，" + (
                "选区里的内容已经不在地图里。撤销回去，或按现在的地图重新提" if lost else "%d 处错误" % len(error.errors))}
            play.tell_errors(result["errors"])
        except OSError as error:
            parser.error("写不了 %s：%s" % (folder, error.strerror))
    if not args.output:
        for entry in result.get("plans", []):
            entry.pop("map", None)
    elif args.tied and folder.resolve().parent == DRAFTS:
        (folder / "result.json").write_text(json.dumps(result, ensure_ascii=False) + "\n", encoding="utf-8")  # it is done, for tidy()
        play.tidy(DRAFTS)
    print(json.dumps(result, ensure_ascii=False) if args.json else told(result))
    return 0 if result["ok"] and all(entry["ok"] for entry in result["plans"]) else 1


if __name__ == "__main__":
    sys.exit(main())
