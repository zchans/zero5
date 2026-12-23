#!/usr/bin/env python3
"""Plays a Tiled map in the game without touching the map or the real save data.

    python3 tools/level/play.py levels/demo.tmj [--from hall.start] [--json]
    python3 tools/level/play.py - --base levels [--name NAME] < draft.tmj
    python3 tools/level/play.py levels/demo.tmj --replay build/play/…/record.jsonl [--headless]

Every run gets a folder of its own with the exported level, the save data, the
record of what happened and the result. PLAYTEST.md describes them.
"""
import argparse
import datetime
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import threading

sys.path.insert(0, str(Path(__file__).resolve().parent))
import export  # noqa: E402
import validate  # noqa: E402

PROJECT = validate.ROOT / "prototype"
SESSIONS = validate.ROOT / "build/play"
SESSION_NAME = re.compile(r"\d{8}-\d{6}-\d{3}")
KEEP = 20
TICKS = 60  # per second
ENGINES = {"win32": "tools/godot-4.7-windows/Godot_v4.7-stable_win64_console.exe",
           "linux": "tools/godot-4.7/Godot_v4.7-stable_linux.x86_64"}
CAUSES = {"shot": "%s 的子弹", "touch": "碰到 %s", "fall": "掉出房间", "hazard": "危险地形"}
ENDINGS = {"left": "返回编辑器", "closed": "关闭窗口", "replayed": "回放完毕", "stopped": "从外面结束"}


class CannotPlay(Exception):
    def __init__(self, code, message, **where):
        super().__init__(message)
        self.errors = [{"code": code, "message": message, "pointer": "", **where}]


# --- before the game ---------------------------------------------------------------

def tidy():
    """Keeps the newest sessions. Only folders with such a name are ever removed."""
    old = sorted(path for path in SESSIONS.glob("*") if SESSION_NAME.fullmatch(path.name) and path.is_dir())
    for path in old[:-KEEP]:
        shutil.rmtree(path, ignore_errors=True)


def new_session():
    """A folder named after the time."""
    SESSIONS.mkdir(parents=True, exist_ok=True)
    while True:
        path = SESSIONS / datetime.datetime.now().strftime("%Y%m%d-%H%M%S-%f")[:19]
        try:
            path.mkdir()
            return path
        except FileExistsError:
            continue


def engine():
    given = os.environ.get("GODOT_BIN") or validate.ROOT / ENGINES.get(sys.platform, "")
    if Path(given).is_file():
        return str(given)
    found = shutil.which(str(given)) or shutil.which("godot")
    if not found:
        raise CannotPlay("no_engine", "没有找到 Godot 4.7，先按 CLOUD_START.md 恢复，或用 GODOT_BIN 指明位置")
    return found


def user_folder(environment):
    """Where the game keeps its settings and saves."""
    name = re.search(r'^config/name="(.*)"', (PROJECT / "project.godot").read_text(encoding="utf-8"), re.M)[1]
    if sys.platform == "win32":
        base = Path(environment["APPDATA"], "Godot")
    elif sys.platform == "darwin":
        base = Path(environment["HOME"], "Library/Application Support/Godot")
    else:
        base = Path(environment.get("XDG_DATA_HOME") or Path(environment["HOME"], ".local/share"), "godot")
    return base / "app_userdata" / name


def isolated(session):
    """The environment of the game, with its save data in the session. It starts from
    a copy of the person's settings, so that keys and volume are the usual ones."""
    variable = {"win32": "APPDATA", "darwin": "HOME"}.get(sys.platform, "XDG_DATA_HOME")
    environment = {**os.environ, variable: str(session / "data")}
    folder = user_folder(environment)
    folder.mkdir(parents=True)
    try:
        shutil.copyfile(user_folder(os.environ) / "settings.cfg", folder / "settings.cfg")
    except (OSError, KeyError):
        pass  # never saved any
    return environment


# --- after the game -----------------------------------------------------------------

def read_record(path):
    """The lines of a record. A game that was killed may leave half a line."""
    lines = []
    try:
        text = path.read_text(encoding="utf-8")
    except OSError:
        return lines
    for line in text.splitlines():
        try:
            lines.append(json.loads(line))
        except ValueError:
            break
    return lines


def moments(lines, kind):
    return [{key: value for key, value in line.items() if key != "type"} for line in lines if line["type"] == kind]


def summary(lines):
    rooms = [line["why"] for line in lines if line["type"] == "room"]
    return {"ticks": sum(line["type"] == "tick" for line in lines),
            "cleared": any(line["type"] == "clear" for line in lines),
            "retries": sum(why in ("death", "key", "menu") for why in rooms), "restarts": rooms.count("restart"),
            "hits": moments(lines, "hit"), "deaths": moments(lines, "death")}


def first_difference(old, new):
    """Where two runs part: the tick and what differs. Only what the old record holds is
    compared, so a list of keys written by hand is a valid old record."""
    old, new = ([line for line in lines if line["type"] == "tick"] for lines in (old, new))
    for before, after in zip(old, new):
        for key in ("player", "hp", "state", "camera", "guards", "shots"):
            if key in before and before[key] != after.get(key):
                return {"tick": after["tick"], "what": key, "before": before[key], "after": after.get(key)}
    if len(old) != len(new):
        return {"tick": len(new), "what": "ticks", "before": len(old), "after": len(new)}
    return None


# --- one playtest ---------------------------------------------------------------------

def play(map_path, base, source, entrance="", session=None, replay=None, headless=False, tied=False):
    session = Path(session).resolve() if session else new_session()
    result, texts = export.run(map_path, base, source)
    result["session"] = str(session)
    if not texts:
        return result
    try:
        level = json.loads(texts[0])
        starts = [item["id"] for room in level["rooms"] for item in room["objects"] if item["kind"] == "player_start"]
        entrance = entrance or level["start"]
        if entrance not in starts:
            raise CannotPlay("no_entrance", "入口 %s 不是出生点，可选 %s" % (entrance, "、".join(starts)))
        old = read_record(Path(replay)) if replay else []
        if replay and not any(line.get("type") == "tick" for line in old):
            raise CannotPlay("no_replay", "%s 不是试玩记录" % replay)
        godot = engine()
        if not (PROJECT / ".godot/global_script_class_cache.cfg").is_file():
            raise CannotPlay("not_imported", "游戏项目还没有导入，先按 CLOUD_START.md 运行一次")
        level_path = session / "level.json"
        export.write(*texts, level_path)
        written = export.digest(level_path.read_text(encoding="utf-8"))
        assert written == json.loads(export.index_path(level_path).read_text(encoding="utf-8"))["digest"]
        result.update(entrance=entrance, record=str(session / "record.jsonl"))
        command = [godot, *(["--headless", "--fixed-fps", str(TICKS)] if headless else []), "--path", str(PROJECT),
                   "res://editor/play_stage.tscn", "--", "--session=" + session.as_posix(), "--digest=" + written,
                   "--from=" + entrance]
        if replay:
            command.append("--replay=" + Path(replay).resolve().as_posix())
        stopped = threading.Event()
        with open(session / "game.log", "wb") as log:
            game = subprocess.Popen(command, env=isolated(session), stdin=subprocess.DEVNULL, stdout=log, stderr=log)
            if tied:
                def stop():
                    sys.stdin.buffer.read()
                    stopped.set()
                    game.terminate()
                threading.Thread(target=stop, daemon=True).start()
            try:
                code = game.wait()
            except BaseException:
                game.kill()
                raise
        lines = read_record(session / "record.jsonl")
        result.update(summary(lines))
        first = lines[0] if lines else {}
        if first.get("type") == "refused":
            result["errors"] = [{"code": "refused", "message": text, "pointer": ""} for text in first["problems"]]
            raise CannotPlay("refused", "")
        result["notes"] = first.get("notes", [])
        end = lines[-1] if lines and lines[-1]["type"] == "end" else {}
        result["ending"] = end.get("why") or ("stopped" if stopped.is_set() else "crashed")
        if result["ending"] == "crashed" or code and not stopped.is_set():
            raise CannotPlay("crashed", "游戏意外退出，代码 %d，见 %s" % (code, session / "game.log"))
        if replay:
            result["difference"] = first_difference(old, lines)
    except CannotPlay as error:
        result["ok"] = False
        result.setdefault("errors", error.errors)
    except OSError as error:
        result.update(ok=False, errors=[{"code": "unwritable", "message": "试玩目录 %s：%s" % (session, error.strerror), "pointer": ""}])
    return result


def cause(line):
    text = CAUSES.get(line["cause"], line["cause"])
    return text % (line["by"] or "不明对象") if "%s" in text else text


def tell(result):
    """Adds a `text` for people to the result and to everything that it lists."""
    if "ending" in result:
        result["text"] = "%s，%.1f 秒%s，重试 %d 次，受击 %d 次，阵亡 %d 次" % (
            ENDINGS.get(result["ending"], "意外退出"), result["ticks"] / TICKS, "过关" if result["cleared"] else "",
            result["retries"] + result["restarts"], len(result["hits"]), len(result["deaths"]))
        for hit in result["hits"]:
            hit["text"] = "第 %d 帧，%s，剩 %d 点" % (hit["tick"], cause(hit), hit["hp"])
        for death in result["deaths"]:
            death["text"] = "第 %d 帧阵亡，%s" % (death["tick"], cause(death))
    else:
        result["text"] = "没有开始试玩，%d 处错误" % len(result["errors"])
    for error in result.get("errors", []):
        error["text"] = validate.describe(error)


def told(result):
    lines = [result["text"]]
    for part in ("errors", "hits", "deaths"):
        lines += ["  " + line["text"] for line in result.get(part, [])]
    lines += ["  " + note for note in result.get("notes", [])]
    if "difference" in result:
        other = result["difference"]
        lines.append("与原记录一致" if not other else "从第 %d 帧起与原记录不同，%s 原为 %s，现为 %s" % (
            other["tick"], other["what"], other["before"], other["after"]))
    if "record" in result:
        lines.append("入口  %s\n摘要  %s\n记录  %s" % (result["entrance"], result["digest"], result["record"]))
    return "\n".join(lines)


def main(argv=None):
    parser = argparse.ArgumentParser(description="试玩 Tiled 地图，不改地图和正式存档")
    parser.add_argument("map", metavar="MAP", help="地图文件，可以是草稿的副本，- 表示从标准输入读取")
    parser.add_argument("--from", dest="entrance", default="", metavar="ID", help="从哪个出生点开始，如 hall.start，默认是关卡起点")
    parser.add_argument("--base", type=Path, help="图块集路径相对的目录，默认是地图所在目录")
    parser.add_argument("--name", help="索引里记录的来源名，默认是地图的位置")
    parser.add_argument("--session", type=Path, help="试玩目录，默认在 build/play 里新建")
    parser.add_argument("--replay", type=Path, metavar="RECORD", help="用一份记录里的按键代替玩家，并逐帧对照")
    parser.add_argument("--headless", action="store_true", help="不开窗口，尽快跑完，只能与 --replay 同用")
    parser.add_argument("--tied", action="store_true", help="标准输入关闭时结束试玩，供编辑器使用")
    parser.add_argument("--json", action="store_true", help="输出机器可读的结果")
    validate.use_utf8()
    args = parser.parse_args(argv)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))  # so that the game goes as well
    if args.headless and not args.replay:
        parser.error("--headless 只能与 --replay 同用")
    stdin = args.map == "-"
    if stdin and args.tied:
        parser.error("地图从标准输入读取时不能用 --tied")
    base = args.base or (Path() if stdin else Path(args.map).parent)
    name = args.name or args.map
    source = "stdin" if name == "-" else validate.public(name) if Path(name).is_absolute() or name == args.map else name
    result = play(args.map, base, source, args.entrance, args.session, args.replay, args.headless, args.tied)
    tell(result)
    tidy()
    if args.json:
        print(json.dumps(result, ensure_ascii=False))
    else:
        print(told(result), file=sys.stdout if result["ok"] else sys.stderr)
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
