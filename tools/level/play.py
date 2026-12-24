#!/usr/bin/env python3
"""Plays a Tiled map in the game without touching the map or the real save data.

    python3 tools/level/play.py levels/demo.tmj [--from hall.start] [--json]
    python3 tools/level/play.py - --base levels [--name NAME] < draft.tmj
    python3 tools/level/play.py levels/demo.tmj --replay build/play/…/record.jsonl [--headless]

Every run gets a folder of its own with the exported level, the save data, the
record of what happened and the result. PLAYTEST.md describes them.
"""
import argparse
import collections
import datetime
import json
import os
from pathlib import Path
import re
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time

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
CAUSES = {"shot": "%s 的子弹", "touch": "碰到 %s", "fall": "掉出房间", "hazard": "危险地形", "spikes": "尖刺"}
STOPPING = 3  # seconds a game gets to end by itself


class CannotPlay(Exception):
    def __init__(self, code, message, **where):
        super().__init__(message)
        self.errors = [{"code": code, "message": message, "pointer": "", **where}]


# --- before the game ---------------------------------------------------------------

def tidy(folder=None, keep=KEEP):
    """Keeps the newest sessions. Only folders with such a name are ever removed, and
    none of a game that may still be running, which has no result yet."""
    yesterday = time.time() - 24 * 3600
    old = sorted(path for path in (folder or SESSIONS).glob("*") if SESSION_NAME.fullmatch(path.name) and path.is_dir()
                 and ((path / "result.json").is_file() or path.stat().st_mtime < yesterday))
    for path in old[:max(0, len(old) - keep)]:
        shutil.rmtree(path, ignore_errors=True)


def new_session(folder=None):
    """A folder named after the time."""
    folder = folder or SESSIONS
    folder.mkdir(parents=True, exist_ok=True)
    while True:
        path = folder / datetime.datetime.now().strftime("%Y%m%d-%H%M%S-%f")[:19]
        try:
            path.mkdir()
            return path
        except FileExistsError:
            continue


def engine():
    given = os.environ.get("GODOT_BIN")
    found = shutil.which(given or str(validate.ROOT / ENGINES.get(sys.platform, "")))
    if given and not found:
        raise CannotPlay("no_engine", "GODOT_BIN 指明的 %s 不能运行" % given)
    found = found or shutil.which("godot")
    if not found:
        raise CannotPlay("no_engine", "没有找到 Godot 4.7，先按 CLOUD_START.md 恢复，或用 GODOT_BIN 指明位置")
    if not (PROJECT / ".godot/global_script_class_cache.cfg").is_file():
        raise CannotPlay("not_imported", "游戏项目还没有导入，先按 CLOUD_START.md 运行一次")
    return found


def user_folder(environment):
    """Where the game keeps its settings and saves."""
    name = re.search(r'^config/name="(.*)"', (PROJECT / "project.godot").read_text(encoding="utf-8"), re.M)[1]
    if sys.platform == "win32":
        base = Path(environment["APPDATA"], "Godot")
    elif sys.platform == "darwin":
        base = Path(environment["HOME"], "Library/Application Support/Godot")
    else:
        base = Path(environment.get("XDG_DATA_HOME") or Path.home() / ".local/share", "godot")
    return base / "app_userdata" / name


def isolated(session, settings=True):
    """The environment of the game, with its save data in the session. It starts from
    a copy of the person's settings, so that keys and volume are the usual ones."""
    variable = {"win32": "APPDATA", "darwin": "HOME"}.get(sys.platform, "XDG_DATA_HOME")
    environment = {**os.environ, variable: str(session / "data")}
    folder = user_folder(environment)
    folder.mkdir(parents=True)
    try:
        if settings:
            shutil.copyfile(user_folder(os.environ) / "settings.cfg", folder / "settings.cfg")
    except (OSError, KeyError, RuntimeError):
        pass  # never saved any, or no home
    return environment


# --- after the game -----------------------------------------------------------------

def read_record(path):
    """The lines of a record. A game that was killed may leave half a line."""
    lines = []
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return lines
    for line in text.splitlines():
        try:
            lines.append(json.loads(line))
        except ValueError:
            break
    return [line for line in lines if isinstance(line, dict) and "type" in line]


def moments(lines, kind):
    return [{key: value for key, value in line.items() if key != "type"} for line in lines if line["type"] == kind]


def summary(lines):
    rooms = [line["why"] for line in lines if line["type"] == "room"]
    return {"ticks": sum(line["type"] == "tick" for line in lines),
            "cleared": any(line["type"] == "clear" for line in lines),
            "retries": sum(why in ("death", "key", "menu") for why in rooms), "restarts": rooms.count("restart"),
            "hits": moments(lines, "hit"), "deaths": moments(lines, "death")}


def story(lines, names):
    """What happened with encounters, for the panel of the editor: each with its object."""
    return [{"tick": row["tick"], "object": row["object"], "text": "第 %d 帧，%s" % (row["tick"], row["text"])}
            for row in happened(lines, names) if row["type"] in ("group", "arrive", "defeat", "event")]


GROUP = {"start": "%s 开始", "wave": "%s 第 %d 波", "clear": "%s 清空"}
ACTIONS = {"open": "打开 %s", "shut": "关上 %s", "start": "开始 %s", "phase": "%s 进第二阶段", "finish": "通关%s"}
WHY = {"start": "从入口开始", "exit": "从 %s 进来", "death": "阵亡后重来", "key": "按键重来", "menu": "从菜单重来", "restart": "从入口重来"}


def happened(lines, names):
    """What went on tick by tick: encounters, events, deaths and rooms. `at` is the tick in the
    room, which counts anew with every entry and stands still while a door is crossed."""
    found = []
    counts = {line["tick"]: line.get("in_room") for line in lines if line["type"] == "tick"}
    for line in lines:
        kind, who = line["type"], names.get(line.get("id"), line.get("id"))
        if kind == "room":
            why = WHY.get(line["why"], line["why"])
            text = "进入 %s，%s" % (names.get(line["room"], line["room"]), why % names.get(line.get("by"), line.get("by")) if "%s" in why else why)
        elif kind == "group":
            text = GROUP[line["does"]] % ((who, line["wave"]) if line["does"] == "wave" else who)
            text += "，之前清空过，不再出现" if line.get("kept") else ""
        elif kind == "arrive":
            text = "%s 出现" % who
        elif kind == "defeat":
            text = "%s 被击破" % who
        elif kind == "event":
            text = "%s：%s" % (who, ACTIONS[line["do"]] % names.get(line["target"], line["target"]))
            text += "，第 %d 次" % line["count"] if line["count"] > 1 else ""
            text += "，已经是这样，没有变化" if line.get("idle") else ""
        elif kind == "death":
            text = "阵亡"
        elif kind == "clear":
            text = "过关，%s" % names.get(line["by"], line["by"])
        else:
            continue
        found.append({"tick": line["tick"], "at": counts.get(line["tick"], line.get("in_room")), "room": line["room"], "type": kind, "object": line.get("id", ""), "text": text})
    return found


def first_difference(old, new):
    """Where two runs part: the tick and what differs."""
    old, new = ([line for line in lines if line["type"] == "tick"] for lines in (old, new))
    for before, after in zip(old, new):
        for key in ("room", "player", "hp", "state", "camera", "guards", "bosses", "shots"):
            if before.get(key) != after.get(key):
                return {"tick": after["tick"], "what": key, "before": before.get(key), "after": after.get(key)}
    if len(old) != len(new):
        return {"tick": len(new), "what": "ticks", "before": len(old), "after": len(new)}
    return None


# --- one playtest ---------------------------------------------------------------------

running = set()  # games of this program, for whoever has to end them from another thread


def run_game(scene, arguments, session, tied=False, headless=False, settings=True, limit=None):
    """(exit code, whether it was stopped). The game connects to a port of this program and
    ends when that closes, so it never outlives it, however this program ends."""
    command = [engine(), *(["--headless", "--fixed-fps", str(TICKS)] if headless else []), "--path", str(PROJECT), scene, "--", *arguments]
    stopped = threading.Event()
    with socket.create_server(("127.0.0.1", 0)) as server, open(session / "game.log", "wb") as log:
        environment = isolated(session, settings)
        try:
            game = subprocess.Popen(command + ["--runner=%d" % server.getsockname()[1]], env=environment,
                                    stdin=subprocess.DEVNULL, stdout=log, stderr=log)
        except OSError as error:
            raise CannotPlay("no_engine", "启动不了 %s：%s" % (command[0], error.strerror)) from error

        def stop():
            while os.read(sys.stdin.fileno(), 4096):  # not sys.stdin.buffer: its lock is still held at exit
                pass
            stopped.set()
            server.close()
            for end in (game.terminate, game.kill):
                try:
                    return game.wait(STOPPING)
                except subprocess.TimeoutExpired:
                    end()
        if tied:
            threading.Thread(target=stop, daemon=True).start()
        running.add(game)
        try:
            return game.wait(limit), stopped.is_set()
        except BaseException:
            game.kill()
            raise
        finally:
            running.discard(game)


def play(map_path, base, source, entrance="", session=None, replay=None, headless=False, tied=False):
    result, texts = export.run(map_path, base, source)
    if not texts:
        return result
    try:
        level = json.loads(texts[0])
        starts = [item["id"] for room in level["rooms"] for item in room["objects"] if item["kind"] == "player_start"]
        old = read_record(Path(replay)) if replay else []
        if replay and not any(line["type"] == "tick" for line in old):
            raise CannotPlay("no_replay", "%s 不是试玩记录" % replay)
        entrance = entrance or next((line.get("entrance") for line in old if line["type"] == "start"), "") or level["start"]
        if entrance not in starts:
            raise CannotPlay("no_entrance", "入口 %s 不是出生点，可选 %s" % (entrance, "、".join(starts)))
        engine()  # before there is a session
        session = Path(session).resolve() if session else new_session()
        if (session / "record.jsonl").exists() or (session / "data").exists():
            raise CannotPlay("used_session", "%s 已经用过，换一个试玩目录" % session)
        export.write(*texts, session / "level.json")
        arguments = ["--session=" + session.as_posix(), "--digest=" + result["digest"], "--from=" + entrance]
        if replay:
            arguments.append("--replay=" + Path(replay).resolve().as_posix())
        code, stopped = run_game("res://editor/play_stage.tscn", arguments, session, tied, headless)
        result.update(entrance=entrance, session=str(session), record=str(session / "record.jsonl"))
        lines = read_record(session / "record.jsonl")
        result.update(summary(lines))
        names = names_of(level)
        for line in result["hits"] + result["deaths"]:
            line["name"] = names.get(line["by"], "")
        result["events"] = story(lines, names)
        first, last = (lines[0], lines[-1]) if lines else ({}, {})
        if first.get("type") != "start":
            # Without a record the reasons are only on the console.
            console = (session / "game.log").read_text(encoding="utf-8", errors="replace").splitlines()
            problems = first.get("problems") or [line for line in console if line.startswith("试玩：")]
            if problems:
                result["errors"] = [{"code": "refused", "message": text, "pointer": ""} for text in problems]
                raise CannotPlay("refused", "")
        result["notes"] = first.get("notes", [])
        result["ending"] = last["why"] if last.get("type") == "end" else "stopped" if stopped else "crashed"
        if result["ending"] == "crashed" or code and not stopped:
            raise CannotPlay("crashed", "游戏意外退出，代码 %d，见 %s" % (code, session / "game.log"))
        if any("player" in line for line in old if line["type"] == "tick"):  # not a list of keys written by hand
            result["difference"] = first_difference(old, lines)
    except CannotPlay as error:
        result["ok"] = False
        result.setdefault("errors", error.errors)
    except OSError as error:
        result.update(ok=False, errors=[{"code": "unwritable", "message": "写不了试玩目录，%s：%s" % (error.filename, error.strerror), "pointer": ""}])
    return result


def called(names):
    """What people call each thing. Copies often share a name, then the id tells them apart,
    with the room if there are such in several rooms."""
    texts = {key: name or key for key, name in names.items()}
    for more in (lambda key: key.split(".")[-1], lambda key: key):
        shared = {text for text, count in collections.Counter(texts.values()).items() if count > 1}
        texts = {key: "%s %s" % (names[key], more(key)) if text in shared and names[key] else text for key, text in texts.items()}
    return texts


def names_of(level):
    return called({item["id"]: item["name"] for room in level["rooms"] for item in room["objects"]})


def cause(line):
    text = CAUSES.get(line["cause"], line["cause"])
    return text % (line.get("name") or line["by"] or "不明对象") if "%s" in text else text


def tell(result):
    """Adds a `text` for people to the result and to everything that it lists."""
    if "ending" in result:
        parts = [{"replayed": "回放完毕", "crashed": "意外退出"}.get(result["ending"], "试玩结束"), "共 %.1f 秒" % (result["ticks"] / TICKS)]
        parts += ["过关"] * result["cleared"] + ["重来 %d 次" % (result["retries"] + result["restarts"]),
                                              "受击 %d 次" % len(result["hits"]), "阵亡 %d 次" % len(result["deaths"])]
        result["text"] = "，".join(parts)
        for hit in result["hits"]:
            hit["text"] = "第 %d 帧，%s，剩 %d 点" % (hit["tick"], cause(hit), hit["hp"])
        for death in result["deaths"]:
            death["text"] = "第 %d 帧阵亡，%s" % (death["tick"], cause(death))
    elif not result["ok"]:
        result["text"] = "没有开始试玩，%d 处错误" % len(result["errors"])
    tell_errors(result.get("errors", []))


def tell_errors(errors):
    for error in errors:
        place = error.get("object") or ("房间 " + error["room"] if error.get("room") else error.get("name"))
        in_group = re.match(r"/groups/(\d+)/", error.get("pointer", ""))
        if not place and in_group and not error.get("group"):  # of a proposal, and without a name to call it by
            place = "第 %d 组" % (int(in_group[1]) + 1)
        if place and "tiled_id" in error and error.get("canvas"):  # two objects may have the same id
            place += "，画布 %s, %s" % tuple(error["canvas"])
        error["text"] = "%s：%s" % (place, error["message"]) if place else error["message"]


def told(result):
    lines = [result["text"]]
    lines += ["  " + (validate.describe(error) if error["pointer"] else error["text"]) for error in result.get("errors", [])]
    lines += ["  " + line["text"] for part in ("hits", "deaths") for line in result.get(part, [])]
    lines += ["  " + note for note in result.get("notes", [])]
    if "difference" in result:
        other = result["difference"]
        lines.append("与原记录一致" if not other else "从第 %d 帧起与原记录不同，%s 原为 %s，现为 %s" % (
            other["tick"], other["what"], other["before"], other["after"]))
    if "record" in result:
        lines.append("入口  %s\n摘要  %s\n记录  %s" % (result["entrance"], result["digest"], result["record"]))
    return "\n".join(lines)


def origin(parser, args):
    """(folder that tilesets are relative to, name for the source). Also answers the editor."""
    stdin = args.map == "-"
    if args.tied and (stdin or not args.json):
        parser.error("--tied 要与 --json 同用，地图也不能从标准输入读取")
    if args.tied:
        print('{"started": true}', flush=True)  # so that the editor can tell this program from another
    name = args.name or args.map
    source = "stdin" if name == "-" else validate.public(name) if Path(name).is_absolute() or name == args.map else name
    return args.base or (Path() if stdin else Path(args.map).parent), source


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
    base, source = origin(parser, args)
    result = play(args.map, base, source, args.entrance, args.session, args.replay, args.headless, args.tied)
    tell(result)
    if "session" in result:
        (Path(result["session"]) / "result.json").write_text(json.dumps(result, ensure_ascii=False) + "\n", encoding="utf-8")
    elif args.session and args.session.resolve().parent == SESSIONS and args.session.is_dir() \
            and os.listdir(args.session) == ["draft.tmj"]:
        shutil.rmtree(args.session, ignore_errors=True)  # made by the editor, and nothing was played
    tidy()
    if args.json:
        print(json.dumps(result, ensure_ascii=False))
    else:
        print(told(result), file=sys.stdout if result["ok"] else sys.stderr)
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
