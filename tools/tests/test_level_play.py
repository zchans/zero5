"""Black-box tests of playing a draft map: tools/level/play.py with the real game, no screen.

Keys come from replay files or from play_keys.gd. play.py runs from a temporary copy of
tools/level and levels beside a link to prototype/, so nothing is written into the repository,
and HOME and XDG_DATA_HOME are temporary, so the settings of this machine are not used.
The expected values come from the maps and tools/level/PLAYTEST.md."""
import copy
import hashlib
import json
import os
from pathlib import Path
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/level"))
import play  # noqa: E402

ENGINE = Path(os.environ.get("GODOT_BIN") or ROOT / "tools/godot-4.7/Godot_v4.7-stable_linux.x86_64")
HAS_GAME = (sys.platform.startswith("linux") and ENGINE.is_file()
            and (ROOT / "prototype/.godot/global_script_class_cache.cfg").is_file())
needs_game = unittest.skipUnless(HAS_GAME, "needs Linux, Godot 4.7 and the imported project")
USER = "godot/app_userdata/Rockman Zero 5 - Ferric Slice"
TEMP = REPO = None


def setUpModule():
    global TEMP, REPO
    TEMP = tempfile.TemporaryDirectory()
    REPO = Path(TEMP.name, "repo").resolve()
    for part in ("tools/level", "levels"):
        shutil.copytree(ROOT / part, REPO / part, ignore=shutil.ignore_patterns("modules", "__pycache__"))
    if HAS_GAME:
        (REPO / "prototype").symlink_to(ROOT / "prototype", target_is_directory=True)


def tearDownModule():
    TEMP.cleanup()


# --- running -----------------------------------------------------------------------

def folder(name):
    return Path(tempfile.mkdtemp(prefix=name + "-", dir=TEMP.name)).resolve()


def environment(home, **more):
    return {**os.environ, "HOME": str(home), "XDG_DATA_HOME": str(home / "xdg"), "GODOT_BIN": str(ENGINE), **more}


class Run:
    """One call of play.py and what it left in its folder."""

    def __init__(self, map_path=None, keys=None, *args, home=None, session=None, stdin=None, env=(), headless=True):
        self.session = session or folder("session")
        self.home = home or folder("home")
        command = [sys.executable, "-B", str(REPO / "tools/level/play.py"), str(map_path or REPO / "levels/demo.tmj"),
                   "--session", str(self.session), "--json", *map(str, args)]
        if keys is not None:
            path = keys if isinstance(keys, Path) else write_keys(folder("keys") / "keys.jsonl", keys)
            command += ["--replay", str(path)] + (["--headless"] if headless else [])
        done = finish(command, environment(self.home, **dict(env)), stdin)
        self.code = done.returncode
        try:
            self.result = json.loads(done.stdout)
        except ValueError:
            raise AssertionError("no result from play.py: %s%s" % (done.stdout, done.stderr)) from None
        self.record = read(self.session / "record.jsonl")

    def lines(self, kind):
        return [line for line in self.record if line["type"] == kind]

    @property
    def ticks(self):
        return self.lines("tick")

    def log(self):
        return (self.session / "game.log").read_text(encoding="utf-8", errors="replace")


def finish(command, env, stdin=None, limit=30):
    """Runs to the end. A game that hangs is stopped together with play.py."""
    child = subprocess.Popen(command, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, start_new_session=os.name == "posix")
    try:
        out, err = child.communicate(stdin, timeout=limit)
    except subprocess.TimeoutExpired:
        os.killpg(child.pid, signal.SIGKILL) if os.name == "posix" else child.kill()
        child.communicate()
        raise AssertionError("the game hung for %d s: %s" % (limit, command)) from None
    return subprocess.CompletedProcess(command, child.returncode, out, err)


def read(path):
    if not path.is_file():
        return []
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]


def write_keys(path, lines):
    path.write_text("".join(json.dumps(line) + "\n" for line in lines), encoding="utf-8")
    return path


def keys(count, *held, press=False, every=0):
    """`count` ticks with these actions held. Pressed on the first tick if `press`;
    with `every`, held and pressed for one tick in so many."""
    out = []
    for i in range(count):
        down = held if not every or i % every == 0 else ()
        line = {"type": "tick", "held": {action: 1 for action in down}}
        if down and (every or press and i == 0):
            line["pressed"] = list(down)
        out.append(line)
    return out


def restart(tick):
    return {"type": "restart", "tick": tick}


# The demo from start to clear: shoot guard A, take the pad to the ledge, shoot guard B.
CLEAR = (keys(18, "move_right", press=True) + keys(36, "sub_attack", every=12)
         + keys(56, "move_right", press=True) + keys(2) + keys(34, "move_right", "jump", press=True)
         + keys(12) + keys(34, "move_right", "jump", press=True) + keys(12)
         + keys(41, "sub_attack", every=12) + keys(150, "move_right"))


def sha256(path):
    return "sha256:" + hashlib.sha256(Path(path).read_bytes()).hexdigest()


def exported(map_path):
    """The bytes and digest of a separate export of the same map."""
    out = folder("export") / "level.json"
    subprocess.run([sys.executable, "-B", str(REPO / "tools/level/export.py"), str(map_path), "-o", str(out)],
                   check=True, capture_output=True, timeout=60)
    return out.read_bytes(), sha256(out)


def files(root):
    """Every file under a folder with its content."""
    return {p.relative_to(root).as_posix(): p.read_bytes() for p in Path(root).rglob("*") if p.is_file()}


# --- maps made from the demo ---------------------------------------------------------

def demo():
    return json.loads((REPO / "levels/demo.tmj").read_text(encoding="utf-8"))


def layer(group, role):
    return next(x for x in group["layers"] if x.get("class") == role)


def find(group, name):
    return next(o for x in group["layers"] for o in x.get("objects", [])
                if {"name": "id", "type": "string", "value": name} in o["properties"])


def setp(node, name, value, kind="string"):
    entries = node.setdefault("properties", [])
    entries[:] = [p for p in entries if p["name"] != name] + [{"name": name, "type": kind, "value": value}]


def tile(group, column, row, gid):
    chunk = next(c for c in layer(group, "terrain")["chunks"] if c["x"] <= column < c["x"] + 16)
    chunk["data"][row * 16 + column - chunk["x"]] = gid


def save(data):
    """The map in a folder of its own, beside the tileset."""
    out = folder("map")
    for name in ("greybox.tsj", "greybox.png"):
        shutil.copy(REPO / "levels" / name, out)
    (out / "made.tmj").write_text(json.dumps(data), encoding="utf-8")
    return out / "made.tmj"


def flat_rooms(*rooms):
    """Rooms with a flat floor and no guards, from (id, spawn x, exit target)."""
    data = demo()
    template = data["layers"][0]
    data["layers"] = []
    for index, (name, spawn, target) in enumerate(rooms):
        group = copy.deepcopy(template)
        setp(group, "id", name)
        group.update(id=10 * index + 1, offsety=64 + 240 * index)
        for number, part in enumerate(group["layers"]):
            part["id"] = 10 * index + 2 + number
            for item in part.get("objects", []):
                item["id"] += 10 * index
        for column in range(30):
            for row in range(5, 9):
                tile(group, column, row, 0)
            tile(group, column, 9, 2)
        objects = layer(group, "objects")
        objects["objects"] = [find(group, "start")]
        objects["objects"][0]["x"] = spawn
        way = find(group, "exit")
        way["y"] = 144
        setp(way, "target", target)
        data["layers"].append(group)
    setp(data, "start", rooms[0][0] + ".start")
    data.update(nextlayerid=10 * len(rooms) + 1, nextobjectid=10 * len(rooms) + 1)
    return save(data)


def guards_swapped(spawn=40):
    """Guard B stands where guard A was and hits; guard A, first in the file, is far away."""
    data = demo()
    room = data["layers"][0]
    far, near = find(room, "guard-a"), find(room, "guard-b")
    far.update(x=400, y=80)
    near.update(x=168, y=144)
    find(room, "start")["x"] = spawn
    return data


# --- the record and what goes with it --------------------------------------------------

@needs_game
class Digest(unittest.TestCase):
    def test_one_digest_and_the_bytes_of_a_separate_export(self):
        path = REPO / "levels/demo.tmj"
        run = Run(path, keys(10))
        level, digest = exported(path)
        self.assertEqual(run.code, 0, run.result)
        self.assertEqual((run.session / "level.json").read_bytes(), level)
        index = json.loads((run.session / "level.index.json").read_text(encoding="utf-8"))
        self.assertEqual([run.result["digest"], index["digest"], run.record[0]["digest"]], [digest] * 3)
        self.assertEqual((run.record[0]["type"], run.record[0]["entrance"]), ("start", "intro.start"))

    def test_unsaved_draft_from_standard_input(self):
        source = REPO / "levels/demo.tmj"
        before = files(REPO / "levels")
        data = demo()
        find(data["layers"][0], "guard-a")["x"] = 184
        run = Run("-", keys(3), "--base", REPO / "levels", stdin=json.dumps(data).encode())
        self.assertEqual(run.code, 0, run.result)
        self.assertEqual(run.result["source"], "stdin")
        x, y = run.ticks[0]["guards"]["intro.guard-a"][:2]
        self.assertTrue(183 <= x <= 184 and abs(y - 144) < 1, (x, y))  # it walks left from 184
        self.assertEqual(files(REPO / "levels"), before)
        self.assertIn(b'"x":168,', source.read_bytes())
        self.assertNotEqual(run.result["digest"], exported(source)[1])  # a moved guard


@needs_game
class Entrance(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.map = flat_rooms(("intro", 40, "hall.start"), ("hall", 72, "tail.start"), ("tail", 56, ""))
        cls.run_ = Run(cls.map, keys(300, "move_right"), "--from", "hall.start")

    def test_starts_in_the_chosen_room_and_only_goes_on(self):
        run = self.run_
        self.assertEqual(run.code, 0, run.result)
        self.assertEqual((run.result["entrance"], run.record[0]["entrance"]), ("hall.start", "hall.start"))
        rooms = run.lines("room")
        self.assertEqual([(r["room"], r["why"], r.get("by")) for r in rooms],
                         [("hall", "start", None), ("tail", "exit", "hall.exit")])
        x, y = run.ticks[0]["player"]
        self.assertTrue(72 <= x <= 74 and abs(y - 144) < 1, (x, y))  # at most one tick of running from 72

    def test_tick_lines_say_the_room(self):
        rooms = [t["room"] for t in self.run_.ticks]
        change = rooms.index("tail")
        self.assertEqual(rooms, ["hall"] * change + ["tail"] * (len(rooms) - change))
        self.assertEqual(change, self.run_.lines("room")[1]["tick"])

    def test_a_replay_starts_at_the_entrance_of_the_record(self):
        again = Run(self.map, self.run_.session / "record.jsonl")
        self.assertEqual((again.code, again.result["entrance"], again.lines("room")[0]["room"]), (0, "hall.start", "hall"))
        self.assertIsNone(again.result["difference"])

    def test_a_room_that_no_exit_leads_to_is_noted_from_the_level_start_only(self):
        path = flat_rooms(("intro", 40, "hall.start"), ("hall", 72, ""), ("lost", 56, ""))
        for args, noted in (([], True), (["--from", "intro.start"], True), (["--from", "hall.start"], False)):
            run = Run(path, keys(2), *args)
            self.assertEqual(run.code, 0, run.result)
            self.assertEqual(run.result["notes"], run.record[0]["notes"])
            if noted:  # about that room, and only about it
                note, = run.result["notes"]
                self.assertIn("房间 lost", note, args)
            else:  # intro is before the start, which is no mistake either
                self.assertEqual(run.result["notes"], [], args)

    def test_the_digest_does_not_depend_on_the_entrance(self):
        level, digest = exported(self.map)
        for run in (self.run_, Run(self.map, keys(2))):
            self.assertEqual((run.result["digest"], run.record[0]["digest"]), (digest, digest))
            self.assertEqual((run.session / "level.json").read_bytes(), level)

    def test_unknown_entrance_is_refused_with_the_choices(self):
        run = Run(self.map, keys(5), "--from", "hall.exit")
        self.assertEqual((run.code, run.result["ok"]), (1, False))
        self.assertEqual([e["code"] for e in run.result["errors"]], ["no_entrance"])
        for choice in ("intro.start", "hall.start", "tail.start"):
            self.assertIn(choice, run.result["errors"][0]["message"])
        self.assertEqual(run.record, [])
        self.assertFalse((run.session / "game.log").exists())


@needs_game
class Recording(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.clear = Run(None, CLEAR)

    def test_ticks_are_numbered_and_hold_the_replayed_keys(self):
        ticks = self.clear.ticks
        self.assertEqual([t["tick"] for t in ticks], list(range(len(ticks))))
        self.assertEqual(self.clear.result["ticks"], len(ticks))
        for tick, given in zip(ticks, CLEAR):
            self.assertEqual(tick["held"], given["held"], tick["tick"])
            self.assertEqual(sorted(tick.get("pressed", [])), sorted(given.get("pressed", [])), tick["tick"])
            self.assertNotIn("released", tick)

    def test_released_edges_and_strength_are_recorded(self):
        given = [{"type": "tick", "held": {"move_right": 0.5}, "pressed": ["move_right"], "direction_edge": 1},
                 {"type": "tick", "held": {}, "released": ["move_right"]},
                 {"type": "tick", "held": {"jump": 1}},
                 {"type": "tick"}]  # nothing held
        run = Run(None, given)
        self.assertEqual((run.code, len(run.ticks), run.ticks[3]["held"]), (0, 4, {}), run.result)
        self.assertNotIn("SCRIPT ERROR:", run.log())
        self.assertNotIn("difference", run.result)  # there is nothing to compare with
        first, second = run.ticks[:2]
        self.assertEqual((first["held"], first["pressed"], first["direction_edge"]),
                         ({"move_right": 0.5}, ["move_right"], 1))
        self.assertEqual((second["held"], second["released"]), ({}, ["move_right"]))

    def test_camera_inside_the_room_and_guards_of_the_map(self):
        ticks = self.clear.ticks
        for tick in ticks:  # a room of 480 x 160 in a view of 240 x 160
            self.assertTrue(0 <= tick["camera"][0] <= 240 and tick["camera"][1] == 0, tick)
            self.assertLessEqual(set(tick["guards"]), {"intro.guard-a", "intro.guard-b"})
        self.assertEqual(set(ticks[0]["guards"]), {"intro.guard-a", "intro.guard-b"})
        self.assertEqual(ticks[-1]["camera"], [240, 0])
        self.assertLess(abs(ticks[0]["guards"]["intro.guard-a"][0] - 168), 1)
        self.assertLess(abs(ticks[0]["guards"]["intro.guard-b"][0] - 432), 1)

    def test_clear_names_the_exit_and_the_defeated_guards(self):
        run = self.clear
        self.assertEqual((run.code, run.result["ok"], run.result["cleared"], run.result["ending"]),
                         (0, True, True, "replayed"))
        self.assertEqual([d["id"] for d in run.lines("defeat")], ["intro.guard-a", "intro.guard-b"])
        clear, = run.lines("clear")
        self.assertEqual((clear["by"], clear["retries"], clear["room"]), ("intro.exit", 0, "intro"))
        self.assertEqual(run.ticks[-1]["tick"], clear["tick"] - 1)
        self.assertEqual(clear["elapsed"], clear["tick"] - 1)  # not counted on the first tick
        self.assertTrue(abs(run.ticks[-1]["player"][0] - 464) < 16)
        self.assertEqual(run.record[-1]["type"], "end")

    def test_the_text_and_result_json(self):
        run = self.clear
        self.assertEqual(run.result["text"],
                         "回放完毕，共 %.1f 秒，过关，重来 0 次，受击 0 次，阵亡 0 次" % (len(run.ticks) / 60))
        self.assertEqual(json.loads((run.session / "result.json").read_text(encoding="utf-8")), run.result)

    def test_restart_after_clearing_clears_again_alike(self):
        count = len(self.clear.ticks)
        again = Run(None, CLEAR[:count] + CLEAR[:count] + [restart(count)])
        self.assertEqual((again.result["restarts"], again.result["retries"]), (1, 0))
        first, second = again.lines("clear")
        self.assertEqual((second["tick"], second["elapsed"], second["retries"]),
                         (first["tick"] + count, first["elapsed"], 0))
        self.assertEqual(state(again.ticks[count:]), state(again.ticks[:count]))

    def test_log_has_no_errors(self):
        log = self.clear.log()
        self.assertEqual([line for line in log.splitlines()
                          if line.startswith(("ERROR:", "SCRIPT ERROR:"))], [])
        self.assertNotIn("still in use", log)

    def test_touch_hit_names_guard_and_tick(self):
        data = guards_swapped()
        setp(find(data["layers"][0], "guard-b"), "cooldown", 600, "int")
        run = Run(save(data), keys(70, "move_right"))
        hit = run.result["hits"][0]
        self.assertEqual((hit["by"], hit["cause"], hit["damage"], hit["hp"]), ("intro.guard-b", "touch", 2, 14))
        tick = run.ticks[hit["tick"]]
        self.assertEqual((run.ticks[hit["tick"] - 1]["hp"], tick["hp"]), (16, 14))
        self.assertLess(abs(tick["player"][0] - tick["guards"]["intro.guard-b"][0]), 24)

    def test_death_by_falling_then_retry(self):
        data = demo()
        room = data["layers"][0]
        for column in (5, 6, 7):
            tile(room, column, 9, 0)
        layer(room, "objects")["objects"].remove(find(room, "guard-a"))
        run = Run(save(data), keys(45, "move_right") + keys(120))
        death, = run.result["deaths"]
        self.assertEqual((death["cause"], death["by"], run.result["hits"]), ("fall", "", []))
        self.assertGreater(death["player"][1], 160 + 20)  # below the room
        self.assertEqual([r["why"] for r in run.lines("room")], ["start", "death"])
        self.assertEqual(run.ticks[-1]["player"], [40, 144])
        self.assertEqual((run.ticks[-1]["hp"], run.result["retries"]), (16, 1))


@needs_game
class Names(unittest.TestCase):
    """How playtests and checks call the objects."""

    def names(self, **objects):
        rooms = {}
        for key, name in objects.items():
            room, item = key.split("__")
            rooms.setdefault(room, []).append({"id": "%s.%s" % (room, item), "name": name})
        return play.names_of({"rooms": [{"objects": found} for found in rooms.values()]})

    def test_names_that_are_shared_get_the_id(self):
        self.assertEqual(self.names(a__g1="守卫", a__g2="守卫", a__g3="哨兵", a__g4=""),
                         {"a.g1": "守卫 g1", "a.g2": "守卫 g2", "a.g3": "哨兵", "a.g4": "a.g4"})

    def test_and_the_room_if_the_id_is_shared_too(self):
        self.assertEqual(self.names(a__g1="守卫", b__g1="守卫", b__g2="守卫"),
                         {"a.g1": "守卫 a.g1", "b.g1": "守卫 b.g1", "b.g2": "守卫 g2"})

    def test_a_cause_without_a_name_tells_the_id(self):
        line = {"cause": "shot", "by": "a.g1"}
        self.assertEqual(play.cause({**line, "name": ""}), "a.g1 的子弹")
        self.assertEqual(play.cause({**line, "name": "守卫 g1"}), "守卫 g1 的子弹")


class Shots(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # A guard 78 px ahead and a wall behind the spawn, so that knockback stays in range.
        data = guards_swapped(90)
        for row in (6, 7, 8):
            tile(data["layers"][0], 4, row, 2)
        # R in the life after the first death, before its first hit.
        cls.shot = Run(save(data), keys(1050) + keys(1, "reset_lab", press=True) + keys(149))

    def test_shot_hit_names_guard_and_tick(self):
        run = self.shot
        # Cooldown 90 ends on tick 89, the shot leaves 12 ticks into the attack.
        hit = run.result["hits"][0]
        self.assertEqual((hit["by"], hit["cause"], hit["damage"], hit["hp"], hit["fired"]),
                         ("intro.guard-b", "shot", 2, 14, 101))
        fired = run.ticks[101]
        self.assertEqual([shot[2] for shot in fired["shots"]], ["intro.guard-b"])
        self.assertEqual(fired["guards"]["intro.guard-b"][2], "fire")
        self.assertNotIn("shots", run.ticks[100])
        self.assertEqual((run.ticks[hit["tick"] - 1]["hp"], run.ticks[hit["tick"]]["hp"]), (16, 14))
        self.assertEqual(hit["name"], "守卫 B")  # as people call it; `by` stays the id
        self.assertIn("守卫 B 的子弹", hit["text"])
        self.assertNotIn("intro.guard-b", hit["text"])

    def test_later_shots_name_the_guard_and_the_tick_fired(self):
        # An idle player is hit again and again. The game once hung on a later hit,
        # when the shots before it had been freed.
        run = self.shot
        self.assertEqual(len(run.ticks), 1200, run.result)
        hits = run.result["hits"]
        self.assertGreaterEqual(len(hits), 8)
        for hit in hits:
            self.assertEqual((hit["by"], hit["cause"]), ("intro.guard-b", "shot"), hit)
            fired = hit["fired"]
            self.assertNotIn("shots", run.ticks[fired - 1], hit)
            (x, _, by), = run.ticks[fired]["shots"]
            guard = run.ticks[fired]["guards"]["intro.guard-b"]
            self.assertEqual((by, guard[2]), ("intro.guard-b", "fire"), hit)
            self.assertLess(abs(x - (guard[0] - 13)), 2.5, hit)  # the muzzle
            self.assertNotIn("shots", run.ticks[hit["tick"]], hit)  # the shot is gone
            self.assertAlmostEqual((x - hit["at"][0]) / 2, hit["tick"] - fired, delta=1.01, msg=hit)  # 120 px/s

    def test_death_by_hits_then_retry(self):
        run = self.shot
        self.assertEqual([h["hp"] for h in run.result["hits"][:8]], [14, 12, 10, 8, 6, 4, 2, 0])
        death = run.result["deaths"][0]
        self.assertEqual((death["cause"], death["by"]), ("shot", "intro.guard-b"))
        self.assertEqual(death["tick"], run.result["hits"][7]["tick"])
        self.assertEqual((death["name"], death["text"]), ("守卫 B", "第 %d 帧阵亡，守卫 B 的子弹" % death["tick"]))
        again = run.lines("room")[1]
        self.assertEqual(again["why"], "death")
        after = run.ticks[again["tick"]]
        self.assertEqual((after["hp"], after["player"]), (16, run.ticks[0]["player"]))
        self.assertEqual(run.lines("room")[2]["why"], "key")  # not "death" once more
        rest = run.ticks[again["tick"]:1050]
        self.assertGreater(len(rest), 80)
        self.assertEqual(state(rest), state(run.ticks[:len(rest)]))
        self.assertGreaterEqual(run.result["retries"], 1)


@needs_game
class TwoShooters(unittest.TestCase):
    def test_guards_close_together_each_get_their_own_shot(self):
        data = demo()
        room = data["layers"][0]
        layer(room, "objects")["objects"].remove(find(room, "pad-1"))
        for name, x in (("guard-a", 210), ("guard-b", 200)):
            find(room, name).update(x=x, y=144)
            setp(find(room, name), "cooldown", 60, "int")
            setp(find(room, name), "patrol", 12, "float")
        find(room, "start")["x"] = 130
        run = Run(save(data), keys(150))
        # Both walk away until they turn on tick 79, and shoot 12 ticks into the attack.
        shots = run.ticks[91]["shots"]
        self.assertEqual(sorted(shot[2] for shot in shots), ["intro.guard-a", "intro.guard-b"], shots)
        for x, _, by in shots:
            self.assertLess(abs(x - (run.ticks[91]["guards"][by][0] - 13)), 2.5, shots)
        hit = run.result["hits"][0]  # the nearer guard's shot arrives first
        self.assertEqual((hit["by"], hit["fired"]), ("intro.guard-b", 91), hit)


def state(ticks):
    return [{key: value for key, value in tick.items() if key not in ("tick", "frame")} for tick in ticks]


# --- no residue, and replaying a record ---------------------------------------------

# A walk into range, shots both ways, a jump and a charge that is still being held.
PART = (keys(25, "move_right", press=True) + keys(70) + keys(48, "sub_attack", every=12)
        + keys(30, "main_attack", press=True) + keys(12, "move_right", "jump", "main_attack", press=True))


@needs_game
class NoResidue(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        size = len(PART)
        script = PART + keys(1) + PART + keys(1) + PART
        orders = [restart(size), restart(2 * size + 1)]
        script += [{"type": "tick", "held": {"reset_lab": 1}, "pressed": ["reset_lab"]}] + PART
        cls.run_ = Run(None, script + orders)

    def test_every_retry_starts_like_the_first(self):
        run, size = self.run_, len(PART)
        self.assertEqual(run.code, 0, run.result)
        self.assertEqual([r["why"] for r in run.lines("room")], ["start", "restart", "restart", "key"])
        self.assertEqual((run.result["restarts"], run.result["retries"]), (2, 1))
        first = state(run.ticks[:size])
        self.assertTrue(run.lines("hit") and any("shots" in t for t in first), "nothing happens in the part")
        for number in (1, 2, 3):
            start = number * (size + 1)
            self.assertEqual(state(run.ticks[start:start + size]), first, "after retry %d" % number)

    def test_replay_of_the_record_has_no_difference(self):
        again = Run(None, self.run_.session / "record.jsonl")
        self.assertEqual((again.code, again.result["difference"]), (0, None))
        self.assertEqual(state(again.ticks), state(self.run_.ticks))

    def test_replay_on_a_moved_guard_reports_the_first_difference(self):
        # The start of the record is enough.
        lines = read(self.run_.session / "record.jsonl")
        record = write_keys(folder("keys") / "start.jsonl", [line for line in lines if line.get("tick", 0) < 90])
        data = demo()
        find(data["layers"][0], "guard-a")["x"] = 184
        difference = Run(save(data), record).result["difference"]
        self.assertEqual((difference["tick"], difference["what"]), (0, "guards"))
        self.assertAlmostEqual(difference["after"]["intro.guard-a"][0] - difference["before"]["intro.guard-a"][0], 16, 1)
        data = demo()
        setp(find(data["layers"][0], "guard-a"), "cooldown", 90, "int")
        difference = Run(save(data), record).result["difference"]
        # Its 75 ticks of cooldown end while it walks away from the player (26 to 78 of its
        # patrol of 12 px at 28 px/s), so it attacks when it turns back, on tick 79. With 90
        # it still walks then.
        self.assertEqual((difference["tick"], difference["what"]), (79, "guards"))
        self.assertEqual((difference["before"]["intro.guard-a"][2], difference["after"]["intro.guard-a"][2]),
                         ("fire", "patrol"))


# --- save data -----------------------------------------------------------------------

SETTINGS = """[general]
assist_jump=true
version=3
active_loadout="B"

[equipment]
A_main="buster"
A_sub="saber"
B_main="saber"
B_sub="buster"

[armor]
body="none"
foot="quick_foot"
head="none"
"""


@needs_game
class SaveData(unittest.TestCase):
    def test_own_settings_are_used_and_left_alone(self):
        home = folder("home")
        own = home / "xdg" / USER
        own.mkdir(parents=True)
        (own / "settings.cfg").write_text(SETTINGS, encoding="utf-8")
        before = files(home)
        script = keys(5) + keys(1, "switch_loadout", press=True) + keys(20, "move_right")
        run = Run(None, script, home=home)
        self.assertEqual(run.code, 0, run.result)
        chosen = {"assist_jump": True, "active_loadout": "B",
                  "loadouts": {"A": {"main": "buster", "sub": "saber"}, "B": {"main": "saber", "sub": "buster"}},
                  "armor_chips": {"head": "none", "body": "none", "foot": "quick_foot"}}
        self.assertEqual(run.record[0]["settings"], chosen)
        copied = (run.session / "data" / USER / "settings.cfg").read_text(encoding="utf-8")
        self.assertIn('active_loadout="A"', copied, "the switch was not saved in the session")
        self.assertEqual(files(home), before)
        # A replay plays with the settings of the record, also for someone who has others.
        other = Run(None, run.session / "record.jsonl")
        self.assertEqual((other.record[0]["settings"], other.result["difference"]), (chosen, None))
        self.assertEqual(files(other.home), {})

    def test_data_folder_outside_the_session_is_refused(self):
        session, outside = folder("session"), folder("home")
        (session / "level.json").write_bytes(exported(REPO / "levels/demo.tmj")[0])
        sibling = Path(str(session) + "-data")  # begins like the session, but is beside it
        for data in (outside / "xdg", sibling):
            done = subprocess.run(
                [str(ENGINE), "--headless", "--fixed-fps", "60", "--quit-after", "120", "--path",
                 str(REPO / "prototype"), "res://editor/play_stage.tscn", "--", "--session=" + session.as_posix(),
                 "--digest=" + sha256(session / "level.json")],
                env=environment(outside, XDG_DATA_HOME=str(data)), capture_output=True, timeout=30)
            self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
            self.assertFalse((session / "record.jsonl").exists())
            self.assertEqual([name for name in files(data) if "/logs/" not in name], [])


# --- failures ------------------------------------------------------------------------

def engine_script(body):
    """A shell script in the place of the engine. It can use "$session"."""
    path = folder("engine") / "godot.sh"
    path.write_text('#!/bin/sh\nfor a; do case "$a" in --session=*) session="${a#--session=}";; esac; done\n'
                    + body + "\n", encoding="utf-8")
    path.chmod(0o755)
    return {"GODOT_BIN": str(path)}


@needs_game
class Failures(unittest.TestCase):
    def setUp(self):
        self.levels = files(REPO / "levels")
        self.addCleanup(lambda: self.assertEqual(files(REPO / "levels"), self.levels, "a map changed"))

    def refused(self, run, code):
        self.assertEqual((run.code, run.result["ok"]), (1, False), run.result)
        self.assertEqual([e["code"] for e in run.result["errors"]], [code], run.result)

    def test_map_with_an_error(self):
        data = demo()
        find(data["layers"][0], "guard-a")["rotation"] = 1
        path = save(data)
        before = path.read_bytes()
        done = subprocess.run([sys.executable, "-B", str(REPO / "tools/level/export.py"), str(path), "--json",
                               "-o", str(folder("export") / "o.json")], capture_output=True, timeout=30)
        run = Run(path, keys(5))
        self.refused(run, "rotated")
        fields = ("code", "message", "pointer", "object")
        self.assertEqual([[e.get(f) for f in fields] for e in run.result["errors"]],
                         [[e.get(f) for f in fields] for e in json.loads(done.stdout)["errors"]])
        self.assertEqual((path.read_bytes(), run.record), (before, []))
        self.assertFalse((run.session / "level.json").exists())

    def test_no_engine(self):
        other = folder("path") / "godot"  # not taken in place of the one that was asked for
        other.write_text("#!/bin/sh\nexit 3\n", encoding="utf-8")
        other.chmod(0o755)
        run = Run(None, keys(5), env={"GODOT_BIN": "/nonexistent/godot", "PATH": str(other.parent)})
        self.refused(run, "no_engine")

    def test_engine_that_crashes(self):
        run = Run(None, keys(5), env=engine_script("exit 3"))
        self.refused(run, "crashed")
        self.assertEqual((run.result["ending"], run.result["ticks"]), ("crashed", 0))

    def test_engine_killed_in_the_middle(self):
        env = engine_script('%s --headless "$@" & game=$!\n'
                            'i=0; while [ $i -lt 400 ]; do i=$((i+1))\n'
                            '  [ "$(cat "$session/record.jsonl" 2>/dev/null | wc -l)" -ge 40 ] && break; sleep 0.05\n'
                            'done\nkill -9 $game; wait $game' % shlex.quote(str(ENGINE)))
        run = Run(None, keys(3000), env=env, headless=False)
        self.refused(run, "crashed")
        self.assertEqual(run.result["ending"], "crashed")
        self.assertGreater(run.result["ticks"], 30)
        text = (run.session / "record.jsonl").read_text(encoding="utf-8")
        self.assertEqual(run.result["ticks"], text.count('{"type":"tick"'))
        self.assertNotIn('"type":"end"', text)

    def test_level_changed_before_the_game_reads_it(self):
        run = Run(None, keys(5), env=engine_script('echo >> "$session/level.json"\nexec %s "$@"'
                                                   % shlex.quote(str(ENGINE))))
        self.refused(run, "refused")
        self.assertIn(sha256(run.session / "level.json"), run.result["errors"][0]["message"])
        self.assertIn(run.result["digest"], run.result["errors"][0]["message"])
        self.assertEqual([line["type"] for line in run.record], ["refused"])

    def test_replay_file_that_is_not_a_record(self):
        path = folder("keys") / "no.jsonl"
        path.write_text('{"type":"start"}\nnot json\n', encoding="utf-8")
        run = Run(None, path)
        self.refused(run, "no_replay")
        self.assertFalse((run.session / "game.log").exists())

    def test_replay_files_that_cannot_be_read(self):
        place = folder("keys")
        (place / "binary.jsonl").write_bytes(bytes(range(256)) * 4)
        (place / "values.jsonl").write_text('[1]\n5\n"tick"\nnull\n{}\n', encoding="utf-8")
        for name in ("missing.jsonl", "binary.jsonl", "values.jsonl", "."):
            with self.subTest(name):
                self.refused(Run(None, place / name), "no_replay")  # Run fails without a JSON result

    def test_closing_the_input_ends_the_game(self):
        session, home = folder("session"), folder("home")
        script = write_keys(folder("keys") / "long.jsonl", keys(3000))
        env = engine_script('exec %s --headless "$@"' % shlex.quote(str(ENGINE)))
        game = subprocess.Popen([sys.executable, "-B", str(REPO / "tools/level/play.py"), str(REPO / "levels/demo.tmj"),
                                 "--replay", str(script), "--session", str(session), "--tied", "--json"],
                                env=environment(home, **env), stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.addCleanup(game.stdout.close)
        self.addCleanup(game.kill)
        wait_for_record(self, session / "record.jsonl")
        self.assertIsNone(game.poll())
        game.stdin.close()
        game.wait(timeout=5)
        started, result = map(json.loads, game.stdout.read().splitlines())
        self.assertEqual(started, {"started": True})
        self.assertEqual((game.returncode, result["ok"], result["ending"]), (0, True, "stopped"), result)
        self.assertTrue(0 < result["ticks"] < 3000)
        last = read(session / "record.jsonl")[-1]
        self.assertEqual((last["type"], last["why"]), ("end", "stopped"))


    def test_tied_game_that_ends_by_itself(self):
        script = write_keys(folder("keys") / "short.jsonl", keys(20))
        command = [sys.executable, "-B", str(REPO / "tools/level/play.py"), str(REPO / "levels/demo.tmj"),
                   "--replay", str(script), "--headless", "--session", str(folder("session")), "--tied"]
        game = subprocess.Popen([*command, "--json"], env=environment(folder("home")),
                                stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        for pipe in (game.stdin, game.stdout, game.stderr):
            self.addCleanup(pipe.close)
        self.addCleanup(game.kill)
        self.assertEqual(game.wait(timeout=20), 0)  # the input is still open
        started, result = map(json.loads, game.stdout.read().splitlines())
        self.assertEqual((started, result["ok"], result["ending"], result["ticks"]), ({"started": True}, True, "replayed", 20))
        self.assertEqual(game.stderr.read(), b"")
        without = finish(command, environment(folder("home")))
        self.assertEqual((without.returncode, without.stdout), (2, b""))

    def test_killing_play_py_stops_the_game(self):
        self.stop_play_py(signal.SIGKILL)

    def test_stopping_play_py_stops_the_game(self):
        self.stop_play_py(signal.SIGTERM)

    def stop_play_py(self, how):
        session, home = folder("session"), folder("home")
        script = write_keys(folder("keys") / "long.jsonl", keys(3000))
        env = engine_script('exec %s --headless "$@"' % shlex.quote(str(ENGINE)))
        self.addCleanup(lambda: [os.kill(pid, signal.SIGKILL) for pid in processes(session)])
        game = subprocess.Popen([sys.executable, "-B", str(REPO / "tools/level/play.py"), str(REPO / "levels/demo.tmj"),
                                 "--replay", str(script), "--session", str(session), "--json"],
                                env=environment(home, **env), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(game.kill)
        wait_for_record(self, session / "record.jsonl")
        self.assertEqual(len(processes(session)), 2)  # play.py and the game
        game.send_signal(how)
        game.wait(timeout=5)
        limit = time.monotonic() + 5
        while processes(session) and time.monotonic() < limit:
            time.sleep(0.05)
        self.assertEqual(processes(session), [], "the game is still running")


def processes(session):
    """The pids of the processes that were started with this session folder."""
    found = []
    for path in Path("/proc").glob("[0-9]*/cmdline"):
        try:
            if str(session).encode() in path.read_bytes():
                found.append(int(path.parent.name))
        except OSError:
            pass
    return found


def wait_for_record(case, record):
    limit = time.monotonic() + 20
    while not (record.is_file() and record.read_bytes().count(b"\n") > 20):
        case.assertLess(time.monotonic(), limit, "the game did not start")
        time.sleep(0.05)


# --- real keyboard events, see play_keys.gd -------------------------------------------

def keyboard(case):
    script = shlex.quote(str(ROOT / "tools/tests/play_keys.gd"))
    env = engine_script('project=$2; shift 3\nexec %s --headless --fixed-fps 60 --path "$project" --script %s "$@" '
                        "--keys=%s" % (shlex.quote(str(ENGINE)), script, case))
    return Run(None, env=env)


@needs_game
class Keyboard(unittest.TestCase):
    def test_restart_retry_menu_and_the_way_back(self):
        run = keyboard("everything")
        self.assertEqual((run.code, run.result["ending"]), (0, "left"), run.result)
        self.assertEqual([r["why"] for r in run.lines("room")],
                         ["start", "restart", "restart", "restart", "key", "menu"])
        self.assertEqual((run.result["restarts"], run.result["retries"]), (3, 2))
        self.assertTrue(run.lines("menu")[-1]["settings"]["assist_jump"])
        self.assertNotIn("\nERROR:", "\n" + run.log())
        self.assertNotIn("SCRIPT ERROR:", run.log())
        self.assertFalse((run.home / "xdg" / USER / "settings.cfg").exists())
        again = Run(None, run.session / "record.jsonl")
        self.assertEqual((again.code, again.result["difference"]), (0, None), again.result)
        self.assertEqual(again.lines("menu"), run.lines("menu"))  # settings, retry and weapons
        self.assertEqual(run.result["text"],
                         "试玩结束，共 %.1f 秒，重来 5 次，受击 %d 次，阵亡 0 次"
                         % (len(run.ticks) / 60, len(run.lines("hit"))))
        self.assertEqual([r["why"] for r in again.lines("room")], [r["why"] for r in run.lines("room")])

    def test_f10_returns_to_the_editor(self):
        run = keyboard("leave")
        self.assertEqual((run.code, run.result["ending"], run.record[-1]["why"]), (0, "left", "left"), run.result)

    def test_f10_bound_to_an_action_keeps_it(self):
        run = keyboard("bound")
        self.assertEqual((run.code, run.result["ending"]), (0, "closed"), run.result)
        self.assertLess(min(t["player"][1] for t in run.ticks), 134)  # it jumped


# --- comparing -----------------------------------------------------------------------

def play_module():
    sys.path.insert(0, str(ROOT / "tools/level"))
    try:
        import play
    finally:
        sys.path.remove(str(ROOT / "tools/level"))
    return play


class Comparing(unittest.TestCase):
    def test_room_and_a_new_shot_are_differences(self):
        old = {"type": "tick", "tick": 0, "room": "a", "player": [0, 0], "guards": {}}
        for key, value in (("room", "b"), ("shots", [[1, 1, "a.guard"]])):
            found = play_module().first_difference([old], [{**old, key: value}])
            self.assertEqual((found["tick"], found["what"], found["after"]), (0, key, value))
        self.assertIsNone(play_module().first_difference([old], [dict(old)]))


# --- tidying -------------------------------------------------------------------------

class Tidy(unittest.TestCase):
    def test_only_old_finished_sessions_are_removed(self):
        play = play_module()
        sessions = folder("sessions")
        finished = ["20260101-000000-%03d" % i for i in range(23)]
        for name in finished:
            (sessions / name / "data").mkdir(parents=True)
            (sessions / name / "result.json").write_text("{}")
        running, abandoned = "20250101-000000-100", "20250101-000000-200"  # no result yet
        others = ["20250101-000000", "20250101-000000-000-keep", "a-folder", "candidate"]
        for name in [running, abandoned, *others]:
            (sessions / name).mkdir()
        (sessions / "20250101-000000-001").write_text("a file with such a name")
        for name in others:  # finished and old, so that only the name keeps them
            (sessions / name / "result.json").write_text("{}")
        for name in [abandoned, *others, "20250101-000000-001"]:
            os.utime(sessions / name, (time.time() - 30 * 3600,) * 2)
        with mock.patch.object(play, "SESSIONS", sessions):
            play.tidy()
        self.assertEqual(play.KEEP, 20)
        self.assertEqual(sorted(p.name for p in sessions.iterdir()),
                         sorted(finished[3:] + [running] + others + ["20250101-000000-001"]))


@needs_game
class Sessions(unittest.TestCase):
    def test_a_used_session_is_refused_and_kept(self):
        session = folder("session")
        Run(None, keys(3), session=session)
        before = files(session)
        again = Run(None, keys(5), session=session)
        self.assertEqual((again.code, [e["code"] for e in again.result["errors"]]), (1, ["used_session"]))
        self.assertEqual(files(session), before)

    def test_a_used_session_in_build_play_without_record_is_kept(self):
        # What a game that crashed at once leaves behind: data, a log and a result.
        session = REPO / "build/play/20200101-000000-001"
        session.mkdir(parents=True)
        self.addCleanup(shutil.rmtree, session, True)
        Run(None, keys(3), session=session, env=engine_script("exit 3"))
        before = files(session)
        self.assertIn("result.json", before)
        again = Run(None, keys(3), session=session)
        self.assertEqual([e["code"] for e in again.result["errors"]], ["used_session"])
        self.assertEqual(files(session), before)

    def test_a_folder_of_build_play_in_which_nothing_was_played_is_removed(self):
        data = demo()
        find(data["layers"][0], "guard-a")["rotation"] = 1
        session = REPO / "build/play/20200101-000000-002"
        session.mkdir(parents=True)
        (session / "draft.tmj").write_text("{}")
        self.assertEqual(Run(save(data), keys(3), session=session).code, 1)
        self.assertFalse(session.exists())


if __name__ == "__main__":
    unittest.main()
