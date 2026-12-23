#!/usr/bin/env python3
"""Compares one or two plans of an AI with the map as it is. The map is never changed.

    python3 tools/level/compare.py levels/demo.tmj --request request.json [-o FOLDER] [--json]
    python3 tools/level/compare.py - --base levels --request request.json < draft.tmj

The request holds the selection and the plans, see REVIEW.md. proposal.py tries every
plan on a copy, then check.py looks at the original and the copies, which tells the
findings that a plan would add or remove.
"""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import shutil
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
SAME = ("rule", "level", "room", "objects", "title")  # two findings with these alike are the same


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


def without(findings, others):
    """The findings that are not among the others."""
    def key(finding):
        return json.dumps([finding.get(name) for name in SAME])
    known, found = Counter(map(key, others)), []
    for finding in findings:
        known[key(finding)] -= 1
        if known[key(finding)] < 0:
            found.append(finding)
    return found


def compare(draft, request, source, folder, tied=False):
    """Leaves the candidates in the folder, as plan-1.tmj and plan-2.tmj."""
    result = {"ok": True, "source": source, "plans": []}
    paths = [folder / "original.tmj"]
    context.save(paths[0], proposal.candidate_text(draft.data, draft.base, paths[0]))
    for number, plan in enumerate(request["plans"], 1):
        found, data = proposal.check(draft, request["selection"], plan["proposal"], plan.get("groups"))
        proposal.tell(found)
        entry = {"label": plan["label"], "ok": found["ok"], "text": found["text"], "proposal": found}
        result["plans"].append(entry)
        if data and not found["changes"]:
            entry.update(ok=False, text="没有选中任何一组")
        elif data:
            paths.append(folder / ("plan-%d.tmj" % number))
            context.save(paths[-1], proposal.candidate_text(data, draft.base, paths[-1]))
            entry["map"] = str(paths[-1])
    # Playtests do not count here: there are none of a plan, which alone would be a difference.
    with ThreadPoolExecutor() as pool:
        checks = dict(zip(map(str, paths), pool.map(lambda path: check.check(path, folder, source, (), tied, folder), paths)))
    paths[0].unlink()
    for found in checks.values():
        check.tell(found)
    original = checks[str(paths[0])]
    for found in checks.values():
        if "findings" not in found:  # the game did not run, so nothing can be told about any plan
            return {"ok": False, "text": found["text"], "errors": found["errors"]}
    result.update(digest=original["digest"], findings=original["findings"])
    for entry in result["plans"]:
        if "map" in entry:
            judge(entry, original["findings"], checks[entry["map"]])
    result["text"] = "比较了 %d 个方案，原稿有 %d 条提醒" % (len(result["plans"]), len(original["findings"]))
    return result


def judge(entry, before, found):
    """What the findings say about a plan. One that breaks another rule cannot be taken."""
    entry.update(findings=found["findings"], new=without(found["findings"], before), gone=without(before, found["findings"]))
    broken = sum(finding["level"] == "fail" for finding in entry["new"])
    entry["ok"] = not broken
    parts = ["不能采纳，会多出 %d 处不合规则" % broken if broken else entry["text"]]
    parts += ["%s %d 条提醒" % (word, count) for word, count in (("多出", len(entry["new"]) - broken), ("消除", len(entry["gone"]))) if count]
    entry["text"] = "，".join(parts)


def told(result):
    lines = [result["text"]] if result["ok"] else [result["text"]] + ["  " + error["text"] for error in result["errors"]]
    for entry in result.get("plans", []):
        lines += ["", "方案 %s：%s" % (entry["label"], entry["text"])] + proposal.told(entry["proposal"]).split("\n")[1:]
        for key, word in (("new", "新增"), ("gone", "消除")):
            for finding in entry.get(key, []):
                lines.append("%s  %s  %s" % (word, check.LEVELS[finding["level"]], finding["title"]))
                lines += ["    " + line for line in finding["lines"]]
        if "map" in entry:
            lines.append("候选  %s" % entry["map"])
    return "\n".join(lines)


def main(argv=None):
    parser = argparse.ArgumentParser(description="比较原稿和一到两个方案，只在副本上试，不改地图")
    parser.add_argument("map", metavar="MAP", help="地图文件，可以是草稿的副本，- 表示从标准输入读取")
    parser.add_argument("--base", type=Path, help="图块集路径相对的目录，默认是地图所在目录")
    parser.add_argument("--name", help="结果里写的来源名，默认是地图的位置")
    parser.add_argument("--request", type=Path, required=True, metavar="FILE", help="比较请求，写有选区和方案")
    parser.add_argument("-o", "--output", type=Path, metavar="FOLDER", help="把候选地图留在这个目录里")
    parser.add_argument("--tied", action="store_true", help="标准输入关闭时停止，供编辑器使用")
    parser.add_argument("--json", action="store_true", help="输出机器可读的结果")
    validate.use_utf8()
    args = parser.parse_args(argv)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    base, source = play.origin(parser, args)
    folder = args.output or Path(tempfile.mkdtemp(prefix="zero5-compare-"))
    try:
        folder.mkdir(parents=True, exist_ok=True)
        request = read_request(args.request)
        result = compare(context.read_map(args.map, base), request, source, folder.resolve(), args.tied)
    except validate.MapError as error:
        result = {"ok": False, "text": "没有比较，%d 处错误" % len(error.errors), "errors": error.errors}
        play.tell_errors(result["errors"])
    except OSError as error:
        parser.error("写不了 %s：%s" % (folder, error.strerror))
    if not args.output:
        shutil.rmtree(folder, ignore_errors=True)
        for entry in result.get("plans", []):
            entry.pop("map", None)
    elif args.tied and folder.resolve().parent == DRAFTS:
        (folder / "result.json").write_text(json.dumps(result, ensure_ascii=False) + "\n", encoding="utf-8")  # it is done, for tidy()
        play.tidy(DRAFTS)
    print(json.dumps(result, ensure_ascii=False) if args.json else told(result))
    return 0 if result["ok"] and all(entry["ok"] for entry in result["plans"]) else 1


if __name__ == "__main__":
    sys.exit(main())
