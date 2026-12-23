"""Black-box tests of the layout check: tools/level/check.py with the real game, no screen.

check.py runs from the temporary copy of tools/level that test_level_play.py sets up, so
build/play and build/check are temporary as well, and the settings of this machine are not
used. The samples are made from levels/demo.tmj, the expected values follow from their
geometry, tools/level/CHECKS.md and task ED06."""
import copy
import functools
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import test_level_play as game  # noqa: E402

ROOT, USER, needs_game = game.ROOT, game.USER, game.needs_game


def setUpModule():
    game.setUpModule()


def tearDownModule():
    game.tearDownModule()


# --- sample maps ---------------------------------------------------------------------

def room_of(data):
    return data["layers"][0]


def add_guard(data, name, x=168, y=144):
    """A copy of guard A, its name included."""
    guard = copy.deepcopy(game.find(room_of(data), "guard-a"))
    guard.update(id=data["nextobjectid"], x=x, y=y)
    data["nextobjectid"] += 1
    game.setp(guard, "id", name)
    game.layer(room_of(data), "objects")["objects"].append(guard)


def remove(data, *names):
    gone = [game.find(room_of(data), name) for name in names]
    objects = game.layer(room_of(data), "objects")
    objects["objects"] = [item for item in objects["objects"] if item not in gone]


# Apart from guard A at x 168 and from each other, so that none stands in another, and left
# of the pad, which would stop shots at them.
BESIDE = {"guard-c": 84, "guard-d": 126}


def stacked(*more):
    """The demo without guard B and with more guards on the screen of guard A."""
    data = game.demo()
    remove(data, "guard-b")
    for name in more:
        add_guard(data, name, BESIDE[name])
    return data


def lowered():
    data = game.demo()
    game.find(room_of(data), "guard-b")["y"] += 16
    return data


def walled(*rows):
    """A column of ground between the player and guard A."""
    data = game.demo()
    for row in rows:
        game.tile(room_of(data), 8, row, 1)
    return data


def bare(cols, rows, floors, exit_at, keep=()):
    """A room with rows of ground (first column, row, end column) and only what is kept."""
    data = game.demo()
    game.setp(room_of(data), "width", cols * 16, "int")
    game.setp(room_of(data), "height", rows * 16, "int")
    width, height = (cols + 15) // 16 * 16, (rows + 15) // 16 * 16
    cells = [0] * (width * height)
    for first, row, end in floors:
        cells[row * width + first:row * width + end] = [1] * (end - first)
    terrain = game.layer(room_of(data), "terrain")
    terrain.update(width=width, height=height, chunks=[{"x": 0, "y": 0, "width": width, "height": height, "data": cells}])
    remove(data, *{"guard-a", "guard-b", "pad-1"}.difference(keep))
    game.find(room_of(data), "exit").update(x=exit_at[0], y=exit_at[1])
    return data


def floors():
    """Three floors 160 px apart, one guard on each, all at the same x."""
    data = bare(30, 30, [(0, 9, 24), (6, 19, 30), (0, 29, 30)], (464, 464), keep=["guard-a"])
    add_guard(data, "guard-c", y=304)
    add_guard(data, "guard-d", y=464)
    return data


def gap(end):
    """One floor with a gap from x=192 to column `end`."""
    return bare(40, 10, [(0, 9, 12), (end, 9, 40)], (600, 144))


def spread():
    """Three guards who only meet in one view at the ends of their long patrols."""
    data = bare(44, 10, [(0, 9, 44)], (660, 144), keep=["guard-a", "guard-b"])
    add_guard(data, "guard-c")
    for name, x in (("guard-a", 150), ("guard-c", 348), ("guard-b", 546)):  # their patrols only touch
        guard = game.find(room_of(data), name)
        guard.update(x=x, y=144)
        game.setp(guard, "patrol", 90, "float")
    return data


def two_rooms():
    """The demo and a copy of it that no exit leads to, with four guards there."""
    data = game.demo()
    other = copy.deepcopy(room_of(data))
    game.setp(other, "id", "side")
    other.update(id=11, offsety=304)
    for number, part in enumerate(other["layers"]):
        part["id"] = 12 + number
        for item in part.get("objects", []):
            item["id"] += 20
    data.update(nextlayerid=20, nextobjectid=40)
    data["layers"].append(other)
    swapped = {"layers": [other], "nextobjectid": 40}
    for name in ("guard-c", "guard-d"):
        add_guard(swapped, name, BESIDE[name])
    return data


SAMPLES = {
    "demo": game.demo, "lowered": lowered, "blocked": lambda: walled(6, 7, 8),
    "stacked": lambda: stacked("guard-c", "guard-d"), "layers": floors,
    "gap128": lambda: gap(20), "gap192": lambda: gap(24),
    "rooms": two_rooms, "spread": spread,
    "drop160": lambda: bare(40, 20, [(0, 9, 20), (0, 19, 40)], (600, 304)),
}


@functools.cache
def sample(name):
    return game.save(SAMPLES[name]())


# --- running -----------------------------------------------------------------------

def script():
    return str(game.REPO / "tools/level/check.py")


def leftovers(temp):
    """Processes whose command line names something in this temporary folder."""
    found = []
    for path in Path("/proc").glob("[0-9]*/cmdline"):
        try:
            if os.fsencode(temp) in path.read_bytes():
                found.append(path.parent.name)
        except OSError:
            pass
    return found


def running(pid):
    """Whether a process still runs; one that nobody has waited for yet does not."""
    try:
        return Path("/proc", pid, "stat").read_text().rsplit(")", 1)[1].split()[0] != "Z"
    except OSError:
        return False


def check(map_path, *args, env=(), home=None, stdin=None, patch=""):
    """(exit code, result) of one check. It has a temporary folder of its own, which has
    to be empty afterwards, and must leave no process and the map as it was."""
    temp, home = game.folder("tmp"), home or game.folder("home")
    start = [script()]
    if patch:
        start = ["-c", "import sys; sys.path.insert(0, %r); import check; %s; sys.exit(check.main())"
                 % (str(game.REPO / "tools/level"), patch)]
    before = None if str(map_path) == "-" else Path(map_path).read_bytes()
    done = game.finish([sys.executable, "-B", *start, str(map_path), *map(str, args)],
                       game.environment(home, TMPDIR=str(temp), **dict(env)), stdin, limit=40)
    assert before is None or Path(map_path).read_bytes() == before, "the map changed"
    assert not list(temp.iterdir()), "left in the temporary folder: %s" % list(temp.iterdir())
    assert not leftovers(str(temp)), "processes left"
    if "--json" not in args:
        return done.returncode, done.stdout.decode() + done.stderr.decode()
    try:
        return done.returncode, json.loads(done.stdout)
    except ValueError:
        raise AssertionError("no result from check.py: %s%s" % (done.stdout, done.stderr)) from None


@functools.cache
def checked(name):
    return check(sample(name), "--json")


def only(case, result, rule, level):
    """The one finding of a result."""
    found = result.get("findings", [])
    case.assertEqual([(f["rule"], f["level"]) for f in found], [(rule, level)], result)
    return found[0]


# --- the samples of the task ---------------------------------------------------------

@needs_game
class Samples(unittest.TestCase):
    def test_untouched_demo_has_no_finding(self):
        code, result = checked("demo")
        self.assertEqual((code, result["ok"], result["verdict"], result["findings"], result["records"]),
                         (0, True, "pass", [], []), result)
        self.assertEqual([(r["id"], r["guards"]) for r in result["rooms"]], [("intro", 2)])
        self.assertEqual(result["digest"], game.exported(sample("demo"))[1])
        self.assertEqual(result["text"], "没有发现问题，查了 1 个房间、2 名守卫")

    def test_lowered_guard(self):
        code, result = checked("lowered")
        finding = only(self, result, "guard", "fail")
        self.assertEqual((code, result["ok"], result["verdict"]), (1, False, "fail"))
        self.assertEqual((finding["room"], finding["objects"], finding["at"]), ("intro", ["intro.guard-b"], [432, 96]))
        self.assertEqual(sorted(finding["failed"]), ["buried", "idle", "run"])
        self.assertEqual({finding["failed"][kind]["why"] for kind in ("idle", "run")}, {"miss"})
        self.assertEqual(finding["title"], "守卫 B：身体埋进地形")
        self.assertIn("身体和地形重叠", finding["text"])
        self.assertIn("只重叠 0 px", finding["text"])
        self.assertTrue(all(line.startswith("估算　") for line in finding["lines"]), finding["lines"])

    def test_blocked_muzzle(self):
        code, result = checked("blocked")
        finding = only(self, result, "guard", "fail")
        self.assertEqual((code, finding["objects"], finding["at"]), (1, ["intro.guard-a"], [168, 144]))
        self.assertEqual({kind: value["why"] for kind, value in finding["failed"].items()},
                         {"idle": "blocked", "run": "blocked"})
        self.assertEqual(finding["title"], "守卫 A：子弹被挡住")
        self.assertIn(["bad", 128, 116, 16, 8], finding["marks"])  # the wall
        shots = [mark[1:] for mark in finding["marks"] if mark[0] == "shot"]
        self.assertTrue(shots, finding["marks"])
        for x, _y, width, _height in shots:  # across the column at x 128 to 144
            self.assertTrue(x < 128 and x + width > 144, shots)

    def test_three_stacked_guards(self):
        code, result = checked("stacked")
        finding = only(self, result, "crowd", "fail")
        self.assertEqual((code, finding["count"], finding["locked"], finding["ticks"]), (1, 3, False, 180))
        self.assertEqual(sorted(finding["objects"]), ["intro.guard-a", "intro.guard-c", "intro.guard-d"])
        self.assertTrue(0 <= finding["tick"] < 180, finding)
        self.assertIn("第 %d 帧时" % finding["tick"], finding["lines"][0])
        for name in ("守卫 A guard-a", "守卫 A guard-c", "守卫 A guard-d"):  # copies share a name
            self.assertIn(name, finding["text"])
        self.assertEqual(sorted(mark[0] for mark in finding["marks"]), ["bad"] * 3 + ["view"])

    def test_one_guard_per_floor_is_no_crowd(self):
        code, result = checked("layers")
        self.assertEqual((code, result["ok"], result["rooms"][0]["guards"]), (0, True, 3), result)
        self.assertLessEqual(result["rooms"][0]["potential"], 2)
        self.assertNotIn("crowd", [f["rule"] for f in result["findings"]])
        self.assertNotIn("fail", [f["level"] for f in result["findings"]])

    def test_blind_jump_and_drop_wait_for_a_playtest(self):
        for name, key, label, more in (("gap128", "x", "横向", "缺口宽 128 px"), ("drop160", "below", "下方", "落差 160 px")):
            with self.subTest(name):
                code, result = checked(name)
                finding = only(self, result, "blind", "risk")
                self.assertEqual((code, result["ok"], result["verdict"], finding["played"]), (0, True, "pending", {}))
                self.assertGreater(finding["missing"][key], 0)
                self.assertIn("%s差 %d px" % (label, finding["missing"][key]), finding["text"])
                self.assertIn(more, finding["text"])
                self.assertTrue(finding["lines"][-1].startswith("待实测　"), finding["lines"])
                self.assertTrue(result["text"].endswith("1 处待实测"), result["text"])

    def test_exit_out_of_reach(self):
        code, result = checked("gap192")
        finding = only(self, result, "exit", "risk")
        self.assertEqual((code, result["verdict"], finding["objects"], finding["gap"]), (0, "pending", ["intro.exit"], 192))
        self.assertIn("隔 192 px", finding["text"])
        self.assertIn("待实测", finding["text"])

    def test_text_from_standard_input(self):
        code, output = check("-", "--base", game.REPO / "levels", stdin=sample("lowered").read_bytes())
        self.assertEqual(code, 1, output)
        for part in ("1 处不合规则", "不合规则  守卫 B：身体埋进地形", "    估算　", "摘要  sha256:"):
            self.assertIn(part, output)


@needs_game
class CounterChecks(unittest.TestCase):
    """A small change of a sample takes its finding away."""

    def clean(self, data):
        code, result = check(game.save(data), "--json")
        self.assertEqual((code, result["verdict"], result["findings"]), (0, "pass", []), result)

    def test_guard_up_16_px_again(self):
        data = lowered()
        game.find(room_of(data), "guard-b")["y"] -= 16
        self.clean(data)

    def test_wall_below_the_shot(self):
        self.clean(walled(8))

    def test_two_guards(self):
        self.clean(stacked("guard-c"))

    def test_gap_of_96_px(self):
        self.clean(gap(18))


@needs_game
class Rooms(unittest.TestCase):
    def test_spawn_in_the_ground_or_in_the_air(self):
        for y, level, title in ((152, "fail", "出生点：身体埋进地形"), (120, "risk", "出生点：脚下没有地面")):
            with self.subTest(y):
                data = game.demo()
                game.find(room_of(data), "start")["y"] = y
                finding = only(self, check(game.save(data), "--json")[1], "spawn", level)
                self.assertEqual((finding["title"], finding["objects"]), (title, ["intro.start"]))

    def test_guard_beyond_the_side_of_the_room(self):
        data = game.demo()
        game.find(room_of(data), "guard-b")["x"] = 479
        finding = only(self, check(game.save(data), "--json")[1], "guard", "fail")
        self.assertEqual(finding["title"], "守卫 B：身体超出房间边缘")

    def test_guards_of_a_locked_gate_are_a_note(self):
        data = stacked("guard-c", "guard-d")
        game.setp(game.find(room_of(data), "exit"), "style", "lock")
        code, result = check(game.save(data), "--json")
        finding = only(self, result, "crowd", "note")
        self.assertEqual((code, result["ok"], result["verdict"], finding["count"], finding["locked"]),
                         (0, True, "pass", 3, True))
        self.assertIn("要清空守卫才放行", finding["text"])

    def test_a_room_that_nothing_leads_to_is_checked(self):
        code, result = checked("rooms")
        self.assertEqual({r["id"]: r["guards"] for r in result["rooms"]}, {"intro": 2, "side": 4}, result)
        self.assertEqual([(f["rule"], f["level"], f["room"]) for f in result["findings"]],
                         [("crowd", "fail", "side"), ("link", "risk", "side")], result)
        self.assertEqual(code, 1)
        crowd, link = result["findings"]
        self.assertTrue(crowd["title"].startswith("起步场 side："), crowd["title"])  # both rooms share a name
        self.assertIn("没有出口通到这里", link["title"])
        self.assertTrue(all(item.startswith("side.") for item in crowd["objects"]), crowd)


@needs_game
class Ways(unittest.TestCase):
    """Where the search for ways through a room went wrong before."""

    def found(self, data):
        return check(game.save(data), "--json")[1]

    def test_low_block_does_not_stop_the_check(self):
        self.assertEqual(self.found(bare(30, 10, [(0, 9, 30), (10, 7, 16)], (464, 144)))["findings"], [])

    def test_step_beyond_a_blind_drop_does_not_excuse_it(self):
        lower = [(0, 9, 20), (0, 19, 40)] + [(30, row, 32) for row in (17, 18)]
        finding = only(self, self.found(bare(40, 20, lower, (600, 304))), "blind", "risk")
        self.assertEqual(finding["from"][1], 144)

    def test_drops_through_a_pad_level_with_solid_ground(self):
        shaft = [(0, 9, 12), (0, 19, 30)] + [(15, row, 16) for row in range(18)]
        data = bare(30, 20, shaft, (100, 304), keep=["pad-1"])
        game.find(room_of(data), "pad-1").update(x=192, y=144, width=48)
        finding = only(self, self.found(data), "blind", "risk")
        self.assertEqual((finding["from"][1], finding["to"][1]), (144, 304))
        self.assertTrue(192 <= finding["from"][0] <= 240, finding)

    def test_exit_in_the_air(self):
        data = game.demo()
        game.find(room_of(data), "exit")["y"] = 40
        result = self.found(data)
        finding = only(self, result, "exit", "fail")
        self.assertEqual((finding["objects"], result["verdict"]), (["intro.exit"], "fail"))
        self.assertIn("悬空", finding["title"])

    def test_guard_that_leaves_no_place_to_shoot(self):
        data = game.demo()
        game.find(room_of(data), "start")["x"] = 12
        game.find(room_of(data), "guard-a")["x"] = 40
        finding = only(self, self.found(data), "guard", "fail")
        self.assertEqual((finding["objects"], finding["title"]), (["intro.guard-a"], "守卫 A：没有射击位置"))

    def test_every_spawn_of_a_room(self):
        data = game.demo()
        other = copy.deepcopy(game.find(room_of(data), "start"))
        other.update(id=data["nextobjectid"], x=250, y=152)
        data["nextobjectid"] += 1
        game.setp(other, "id", "again")
        game.layer(room_of(data), "objects")["objects"].append(other)
        found = self.found(data)["findings"]  # the other one is that no exit leads there
        self.assertEqual([(f["rule"], f["level"], f["objects"]) for f in found],
                         [("spawn", "fail", ["intro.again"]), ("link", "note", ["intro.again"])])

    def test_room_whose_exit_leads_back_into_it(self):
        data = two_rooms()
        game.setp(game.find(data["layers"][1], "exit"), "target", "side.start")
        result = self.found(data)
        self.assertEqual({r["id"]: r["guards"] for r in result["rooms"]}, {"intro": 2, "side": 4}, result)
        self.assertEqual([(f["rule"], f["room"]) for f in result["findings"]], [("crowd", "side"), ("link", "side")])


# --- one-way pads ----------------------------------------------------------------------

def add_pad(data, x, y, width, name):
    pad = copy.deepcopy(game.find(room_of(data), "pad-1"))
    pad.update(id=data["nextobjectid"], x=x, y=y, width=width)
    data["nextobjectid"] += 1
    game.setp(pad, "id", name)
    game.layer(room_of(data), "objects")["objects"].append(pad)


def pad_between(y):
    """A flat floor at y 128, the player left of a guard and a short pad between them."""
    data = bare(30, 10, [(0, 8, 30)], (464, 128), keep=["guard-a", "pad-1"])
    game.find(room_of(data), "start").update(x=270, y=128)
    game.find(room_of(data), "guard-a").update(x=360, y=128)
    game.find(room_of(data), "pad-1").update(x=304, y=y, width=32)
    return data


def standing_keys():
    return game.keys(10, "move_right", press=True) + game.keys(72, "sub_attack", every=12)


def running_keys():
    """Four times: a few steps right, a shot while still running, the same steps back."""
    out = game.keys(5)
    for _ in range(4):
        out += game.keys(5, "move_right", press=True)
        out += [{"type": "tick", "held": {"move_right": 1, "sub_attack": 1}, "pressed": ["sub_attack"]}]
        out += game.keys(6, "move_left", press=True) + game.keys(6)
    return out


# What layout_checks.gd tries from a ground of 64 px, with nothing about it, with a pad and
# with solid ground across the body: [all tries, those that walk off an edge].
TRIES = """extends SceneTree
const Checks := preload("res://scripts/runtime/layout_checks.gd")
func _init() -> void: _run()
func _run() -> void:
	var level := {"y": 144.0, "from": 0, "to": 64, "solid": [Vector2(0, 64)]}
	var found := []
	for group: String in ["", "one_way_platform", "solid"]:
		var body := StaticBody2D.new()
		var shape := CollisionShape2D.new()
		shape.shape = RectangleShape2D.new()
		shape.shape.size = Vector2(160, 6)
		shape.position = Vector2(32, 132)
		body.add_child(shape)
		if group:
			body.add_to_group(group)
			root.add_child(body)
		for _frame in 3: await physics_frame
		var tries := Checks._tries(root.world_2d.direct_space_state, Vector2(15, 30), level)
		found.append([tries.size(), tries.filter(func(one: Array) -> bool: return one[2].y == 0 and one[2].x != 0).size()])
		if group: root.remove_child(body)
		body.free()
	print("TRIES ", JSON.stringify(found))
	quit()
"""


@needs_game
class Pads(unittest.TestCase):
    """A one-way pad stops the shots of the player, and keeps no body out."""

    def test_what_the_check_says_is_what_the_keys_do(self):
        # above the muzzle, in the way of both shots, of the running one only, below the muzzle
        for y, blocked in ((84, []), (104, ["idle", "run"]), (110, ["run"]), (116, [])):
            with self.subTest(y=y):
                path = game.save(pad_between(y))
                found = check(path, "--json")[1]["findings"]
                self.assertEqual([sorted(f["failed"]) for f in found], [blocked] if blocked else [], found)
                if blocked:
                    self.assertEqual(found[0]["title"], "守卫 A：子弹被挡住")
                    self.assertIn("中间有地形或踏板", found[0]["text"])
                for kind, keys in ("idle", standing_keys()), ("run", running_keys()):
                    run = game.Run(path, keys)
                    self.assertEqual(bool(run.lines("defeat")), kind not in blocked, (kind, run.result))

    def test_one_stands_walks_and_shoots_under_a_pad(self):
        # a pad across the body, below the muzzle: over the spawn, every place to shoot from and the patrol
        data = game.demo()
        remove(data, "guard-b")
        for name, x in ("low-1", 8), ("low-2", 72), ("low-3", 136):
            add_pad(data, x, 132, 64, name)
        result = check(game.save(data), "--json")[1]
        self.assertEqual([f for f in result["findings"] if f["rule"] in ("guard", "spawn")], [], result)

    def test_ways_start_under_a_pad(self):
        # the exit is on a ledge, and pads at the height of the body cover the floor below
        data = bare(30, 10, [(0, 9, 30), (18, 5, 30)], (464, 80), keep=["pad-1"])
        game.find(room_of(data), "pad-1").update(x=0, y=120, width=256)
        game.find(room_of(data), "start").update(x=40, y=144)
        result = check(game.save(data), "--json")[1]
        self.assertEqual(result["findings"], [], result)

    def test_the_search_for_ways_starts_under_a_pad(self):
        # no sample of a map tells: there are nearly always other places to start from
        path = game.folder("tries") / "tries.gd"
        path.write_text(TRIES, encoding="utf-8")
        done = game.finish([str(game.ENGINE), "--headless", "--fixed-fps", "60", "--path", str(game.ROOT / "prototype"),
                            "--script", str(path)], game.environment(game.folder("home")))
        line = next((line for line in done.stdout.decode().splitlines() if line.startswith("TRIES ")), None)
        self.assertIsNotNone(line, done.stdout.decode() + done.stderr.decode())
        clear, pad, solid = json.loads(line[6:])
        self.assertEqual(pad, clear)
        self.assertGreater(clear[1], 0)
        self.assertEqual(solid, [0, 0])

    def test_ground_is_not_hidden_by_pads(self):
        data = walled(8)
        game.find(room_of(data), "guard-a")["x"] = 160
        for number in range(6):
            add_pad(data, 130 + number, 116 + number * 3, 64, "more-%d" % number)
        found = check(game.save(data), "--json")[1]["findings"]
        self.assertIn("buried", [key for f in found if f["rule"] == "guard" for key in f["failed"]], found)


# --- guards in each other, and far patrols -------------------------------------------

def patrolling(*guards, patrol=12):
    """Guards at these x on a flat floor, named a, b, c ... in this order."""
    data = bare(60, 10, [(0, 9, 60)], (920, 144), keep=["guard-a"])
    first, *others = guards
    game.find(room_of(data), "guard-a")["x"] = first
    for name, x in zip("bcdefg", others):
        add_guard(data, "guard-" + name, x)
    for name, _ in zip("abcdefg", guards):
        game.setp(game.find(room_of(data), "guard-" + name), "patrol", patrol, "float")
    return data


@needs_game
class Close(unittest.TestCase):
    """A patrol of 12 px and a body of 18 px: centres less than 42 px apart can meet."""

    def found(self, *guards):
        result = check(game.save(patrolling(*guards)), "--json")[1]
        return result, [f for f in result["findings"] if f["rule"] == "close"]

    def test_two_that_meet_are_a_risk_that_does_not_block(self):
        result, (finding,) = self.found(200, 228)
        ids = ["intro.guard-a", "intro.guard-b"]
        self.assertEqual((result["ok"], finding["level"], finding["objects"], finding["pairs"]),
                         (True, "risk", ids, [ids + [14]]), result)
        self.assertEqual(finding["title"], "起步场：守卫 A guard-a、守卫 A guard-b 会叠在一起")
        self.assertIn("守卫 A guard-a 和 守卫 A guard-b 的巡逻范围连身体重叠 14 px", finding["text"])
        self.assertIn("至少再拉开 14 px，或缩小巡逻半径", finding["text"])  # how far, for one pair
        self.assertNotIn("每一对", finding["text"])
        self.assertEqual(sorted(mark[0] for mark in finding["marks"]), ["bad", "patrol", "patrol"])
        self.assertIn(["bad", 207, 114, 14, 30], [[m[0], *map(round, m[1:])] for m in finding["marks"]])

    def test_one_px_counts_and_touching_does_not(self):
        self.assertEqual([f["pairs"][0][2] for f in self.found(200, 241)[1]], [1])
        self.assertEqual(self.found(200, 242)[1], [])

    def test_those_joined_by_others_are_one_finding(self):
        # a meets d, d meets c, c meets b: whatever the order, one finding
        _, (finding,) = self.found(200, 308, 272, 236)
        self.assertEqual(len(finding["objects"]), 4, finding)
        self.assertEqual(sorted([pair[0][-1] + pair[1][-1], pair[2]] for pair in finding["pairs"]),
                         [["ad", 6], ["bc", 6], ["cd", 6]])
        self.assertIn("每一对都要再拉开这么多，或缩小巡逻半径", finding["text"])
        self.assertNotIn("至少再拉开", finding["text"])

    def test_groups_apart_are_told_apart(self):
        _, found = self.found(200, 230, 500, 530)
        self.assertEqual([[o[-1] for o in f["objects"]] for f in found], [["a", "b"], ["c", "d"]], found)


@needs_game
class FarPatrol(unittest.TestCase):
    def test_no_place_to_shoot_tells_where_it_looked(self):
        for radius, x, near, far in (12, 40, 56, 96), (80, 100, 124, 164):
            with self.subTest(radius):
                data = game.demo()
                game.find(room_of(data), "start")["x"] = 12
                guard = game.find(room_of(data), "guard-a")
                guard["x"] = x
                game.setp(guard, "patrol", radius, "float")
                found = check(game.save(data), "--json")[1]["findings"]
                finding, = [f for f in found if f["objects"] == ["intro.guard-a"]]
                self.assertEqual((finding["failed"]["stand"]["near"], finding["failed"]["stand"]["far"]), (near, far))
                self.assertIn("离守卫约 %d 到 %d px 的地方都站不稳，要有高度差不超过 30 px、宽 18 px 的平地" % (near, far),
                              finding["text"])


# --- what playtests showed -----------------------------------------------------------

def jump_keys():
    """Runs to the edge of the 128 px gap and crosses it with a dash jump."""
    leap = [{"type": "tick", "held": {"move_right": 1, "jump": 1, "dash": 1}, "pressed": ["jump", "dash"]}]
    return (game.keys(76, "move_right", press=True) + leap
            + game.keys(45, "move_right", "jump", "dash") + game.keys(20))


@functools.cache
def played(name):
    keys = jump_keys() if name == "gap128" else game.keys(200, "move_right", press=True) + game.keys(20)
    run = game.Run(sample(name), keys)
    assert run.code == 0, run.result
    return run


@needs_game
class Evidence(unittest.TestCase):
    def flight(self, run, finding):
        """The frame numbers have to be a flight of the record itself."""
        at = {line["tick"]: line for line in run.ticks}
        off, landed = finding["played"]["tick"], finding["played"]["landed"]
        self.assertIsInstance(off, int)
        self.assertEqual((at[off].get("on"), at[landed].get("on")), ("floor", "floor"))
        self.assertTrue(landed > off + 1 and not any("on" in at[t] for t in range(off + 1, landed)), finding["played"])
        self.assertAlmostEqual(at[landed]["player"][1], finding["to"][1], delta=1)
        return at[off]["player"], at[landed]["player"]

    def test_blind_jump_that_was_played_fails(self):
        run = played("gap128")
        record = run.session / "record.jsonl"
        code, result = check(sample("gap128"), "--record", record, "--json")
        finding = only(self, result, "blind", "fail")
        self.assertEqual((code, result["verdict"], result["records"]), (1, "fail", [str(record)]), result)
        self.assertEqual((finding["played"]["record"], finding["played"]["jump"]), (str(record), True))
        off, land = self.flight(run, finding)
        self.assertTrue(off[0] < 200 and land[0] > 312, (off, land))
        line = finding["lines"][-1]
        self.assertTrue(line.startswith("实测　试玩 %s 第 %d 帧起跳，第 %d 帧落地"
                                        % (run.session.name, finding["played"]["tick"], finding["played"]["landed"])), line)
        self.assertNotIn("待实测", finding["text"])

    def test_drop_that_was_played_is_a_note(self):
        run = played("drop160")
        code, result = check(sample("drop160"), "--record", run.session / "record.jsonl", "--json")
        finding = only(self, result, "blind", "note")
        self.assertEqual((code, result["ok"], result["verdict"], finding["played"]["jump"]), (0, True, "pass", False))
        self.assertGreaterEqual(finding["played"]["lead"], 14)
        self.flight(run, finding)
        self.assertIn("帧才看全落点", finding["lines"][-1])

    def test_record_of_another_level_is_refused(self):
        code, result = check(sample("drop160"), "--record", played("gap128").session / "record.jsonl", "--json")
        self.assertEqual((code, result["ok"], [e["code"] for e in result["errors"]]), (1, False, ["other_level"]), result)
        self.assertNotIn("findings", result)

    def written(self, name, *lines):
        """A record of this sample with lines written by hand; `on` is None in the air."""
        view = {"type": "tick", "room": "intro", "on": "floor", "camera": [360, 0], "guards": {}}
        lines = [{key: value for key, value in {**view, **line}.items() if value is not None} for line in lines]
        path = game.folder("record") / "record.jsonl"
        start = {"type": "start", "schema_version": 2, "digest": game.exported(sample(name))[1]}
        path.write_text("".join(json.dumps(line) + "\n" for line in [start, *lines]), encoding="utf-8")
        return path

    def test_guards_that_were_in_view_together(self):
        run = game.Run(sample("stacked"), game.keys(10))
        code, result = check(sample("stacked"), "--record", run.session / "record.jsonl", "--json")
        finding = only(self, result, "crowd", "fail")
        self.assertEqual((code, finding["played"]["count"], finding["played"]["tick"]), (1, 3, 0), finding)
        self.assertEqual(finding["lines"][-1], "实测　试玩 %s 第 0 帧画面里有 3 名，是最多的一刻" % run.session.name)

    def test_guard_that_was_defeated(self):
        record = self.written("blocked", {"tick": 41, "player": [140, 144]}, {"type": "defeat", "tick": 42, "id": "intro.guard-a"})
        finding = only(self, check(sample("blocked"), "--record", record, "--json")[1], "guard", "fail")
        self.assertEqual(finding["lines"][-1], "实测　试玩 %s 第 42 帧时被击破" % record.parent.name)

    def test_exit_that_was_reached(self):
        record = self.written("gap192", {"tick": 7, "player": [190, 144]}, {"tick": 8, "player": [300, 120], "on": None},
                              {"tick": 9, "player": [400, 144]})
        code, result = check(sample("gap192"), "--record", record, "--json")
        finding = only(self, result, "exit", "note")
        self.assertEqual((code, result["verdict"]), (0, "pass"))
        self.assertEqual(finding["lines"][-1], "实测　试玩 %s 第 7 帧离地，第 9 帧落在出口所在的地面" % record.parent.name)

    def test_only_the_same_way_counts_as_played(self):
        air = {"tick": 8, "player": [500, 280], "on": None}
        landed = {"tick": 9, "player": [500, 304]}
        for start, level in ([500, 304], "risk"), ([318, 144], "note"):
            with self.subTest(start):
                record = self.written("drop160", {"tick": 7, "player": start}, *[{**air, "tick": 8 + i, "camera": [300, 160]} for i in range(20)],
                                      {**landed, "tick": 28, "camera": [300, 160]})
                result = check(sample("drop160"), "--record", record, "--json")[1]
                only(self, result, "blind", level)
                self.assertEqual(result["verdict"], "pending" if level == "risk" else "pass")

    def test_a_playtest_does_not_rule_out_a_crowd(self):
        record = self.written("spread", {"tick": 3, "player": [40, 144], "guards": {"intro.guard-a": [168, 144]}, "camera": [0, 0]})
        result = check(sample("spread"), "--record", record, "--json")[1]
        finding = only(self, result, "crowd", "risk")
        self.assertEqual((finding["played"]["count"], result["verdict"]), (1, "pending"))
        self.assertEqual([line.split("　")[0] for line in finding["lines"]], ["估算", "实测", "待实测"])

    def test_record_of_an_earlier_version_is_refused(self):
        record = self.written("gap128", {"tick": 7, "player": [190, 144]})
        record.write_text(record.read_text().replace('"schema_version": 2', '"schema_version": 1'))
        code, result = check(sample("gap128"), "--record", record, "--json")
        self.assertEqual((code, [e["code"] for e in result["errors"]]), (1, ["old_record"]), result)

    def test_newest_records_of_the_same_level_are_found(self):
        sessions = game.REPO / "build/play"
        self.assertFalse(sessions.exists())
        self.addCleanup(shutil.rmtree, game.REPO / "build", True)
        same, other = (played(name).session / "record.jsonl" for name in ("gap128", "drop160"))
        names = ["20260101-000000-00%d" % i for i in range(7)]
        for name, record in [(n, same) for n in names] + [("20260102-000000-000", other), ("kept-by-hand", same)]:
            (sessions / name).mkdir(parents=True)
            shutil.copy(record, sessions / name / "record.jsonl")
        code, result = check(sample("gap128"), "--json")
        newest = [str(sessions / name / "record.jsonl") for name in names[:1:-1]]
        self.assertEqual(result["records"], newest, result)
        self.assertIn(only(self, result, "blind", "fail")["played"]["record"], newest)
        self.assertEqual(code, 1)
        self.assertEqual(len(list(sessions.iterdir())), 9)  # nothing tidied away


# --- failures and the editor ---------------------------------------------------------

@needs_game
class Failures(unittest.TestCase):
    def refused(self, outcome, code):
        status, result = outcome
        self.assertEqual((status, result["ok"], [e["code"] for e in result["errors"]]), (1, False, [code]), result)
        self.assertNotIn("findings", result)
        return result["errors"][0]["message"]

    def test_map_with_an_export_error(self):
        data = game.demo()
        game.find(room_of(data), "guard-a")["rotation"] = 1
        path = game.save(data)
        outcome = check(path, "--json")
        self.refused(outcome, "rotated")
        done = game.finish([sys.executable, "-B", str(game.REPO / "tools/level/play.py"), str(path), "--json"],
                           game.environment(game.folder("home")))
        self.assertEqual(outcome[1]["errors"], json.loads(done.stdout)["errors"])
        self.assertEqual(outcome[1]["text"], "没有检查，1 处错误")

    def test_engine_missing_hanging_or_without_answer(self):
        path = sample("demo")
        self.refused(check(path, "--json", env={"GODOT_BIN": "/nonexistent/godot"}), "no_engine")
        began = time.monotonic()
        message = self.refused(check(path, "--json", env=game.engine_script("exec sleep 60"), patch="check.LIMIT = 1"), "timeout")
        self.assertLess(time.monotonic() - began, 10)
        self.assertEqual(message, "检查超过 1 秒没有结束")
        message = self.refused(check(path, "--json", env=game.engine_script("echo boom; exit 3")), "crashed")
        self.assertEqual(message, "检查意外中断，代码 3：boom")

    def test_wrong_arguments(self):
        path = str(sample("demo"))
        for args in ([], [path, "--tied"], ["-", "--tied", "--json"], [path, "--frames"], [path, "--record"]):
            with self.subTest(args=args):
                done = game.finish([sys.executable, "-B", script(), *args], game.environment(game.folder("home")))
                self.assertEqual((done.returncode, done.stdout), (2, b""), done.stderr)

    def test_settings_of_the_person_stay_out_of_it(self):
        home = game.folder("home")
        (home / "xdg" / USER).mkdir(parents=True)
        (home / "xdg" / USER / "settings.cfg").write_text('[keys]\nmine="x"\n', encoding="utf-8")
        before, seen = game.files(home), game.folder("seen") / "list"
        self.refused(check(sample("demo"), "--json", home=home,
                           env=game.engine_script('echo "$XDG_DATA_HOME" >"%s"; find "$XDG_DATA_HOME" >>"%s"' % (seen, seen))), "crashed")
        data, *listed = seen.read_text(encoding="utf-8").splitlines()
        self.assertNotIn(str(home), data)
        self.assertEqual([p for p in listed if p.endswith("settings.cfg")], [])
        self.assertEqual(check(sample("demo"), "--json", home=home)[0], 0)
        self.assertEqual(game.files(home), before)


@needs_game
class Editor(unittest.TestCase):
    """--tied, as the panel in Tiled runs it: standard input stays open while it waits."""

    def draft(self, folder, name="demo"):
        path = game.REPO / "build/check" / folder / "draft.tmj"
        path.parent.mkdir(parents=True)
        self.addCleanup(shutil.rmtree, game.REPO / "build", True)
        shutil.copy(sample(name), path)
        return path

    def start(self, path, env=()):
        temp = game.folder("tmp")
        child = subprocess.Popen([sys.executable, "-B", script(), str(path), "--base", str(game.REPO / "levels"),
                                  "--tied", "--json"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                 env=game.environment(game.folder("home"), TMPDIR=str(temp), **dict(env)))
        self.addCleanup(lambda: [child.kill(), child.wait(), child.stdin.close(), child.stdout.close(), child.stderr.close()])
        self.assertEqual(json.loads(child.stdout.readline()), {"started": True})
        return child, temp

    def end(self, child, temp):
        code = child.wait(30)
        result = json.loads(child.stdout.read())
        self.assertEqual((list(temp.iterdir()), leftovers(str(temp))), ([], []))
        return code, result

    def test_a_check_that_ends_removes_only_the_copy_of_the_editor(self):
        ours = self.draft("20260101-120000-000")
        named = self.draft("made-by-hand")
        elsewhere = game.save(game.demo())
        for path in (ours, named, elsewhere):
            code, result = self.end(*self.start(path))
            self.assertEqual((code, result["ok"], result["findings"]), (0, True, []), result)
        self.assertFalse(ours.parent.exists())
        self.assertTrue(named.is_file() and elsewhere.is_file())

    def test_killing_check_py_stops_the_engine(self):
        """In real time the engine watches the guards of two rooms, for 3 s each."""
        ours, old = self.draft("20260101-120000-002", "rooms"), self.draft("20260101-120000-003")
        started = game.folder("pid") / "engine"
        child, _temp = self.start(ours, game.engine_script(
            'echo $$ >"%s"; shift 3; exec "%s" --headless "$@"' % (started, game.ENGINE)))
        self.wait_for(started)
        time.sleep(2)  # until it has connected
        engine = started.read_text().strip()
        self.assertTrue(running(engine), "the engine ended too early for this test")
        child.kill()
        deadline = time.monotonic() + 3
        while running(engine):
            self.assertLess(time.monotonic(), deadline, "the engine is still running")
            time.sleep(0.05)
        # What was left is removed by a later check.
        for path in (ours, old):
            os.utime(path.parent, (0, 0))
        self.end(*self.start(self.draft("20260101-120000-004")))
        self.assertEqual(list(ours.parent.parent.iterdir()), [])

    def wait_for(self, path):
        deadline = time.monotonic() + 10
        while not (path.is_file() and path.read_text().strip()):
            self.assertLess(time.monotonic(), deadline, "the engine did not start")
            time.sleep(0.02)

    def test_closing_standard_input_stops_the_check(self):
        ours = self.draft("20260101-120000-001")
        pid = game.folder("pid") / "engine"
        child, temp = self.start(ours, game.engine_script('echo $$ >"%s"; exec sleep 60' % pid))
        self.wait_for(pid)
        child.stdin.close()
        began = time.monotonic()
        code, result = self.end(child, temp)
        self.assertLess(time.monotonic() - began, 8)
        self.assertEqual((code, result["ok"]), (1, False), result)
        self.assertFalse(running(pid.read_text().strip()), "the engine is still running")
        self.assertFalse(ours.parent.exists())


# --- where the rules live ------------------------------------------------------------

class Structure(unittest.TestCase):
    def test_the_running_game_does_not_refer_to_the_tests(self):
        sources = [path for folder in ("scripts", "editor") for suffix in ("gd", "tscn")
                   for path in (ROOT / "prototype" / folder).rglob("*." + suffix)]
        self.assertGreater(len(sources), 10)
        self.assertEqual([str(p) for p in sources if "res://tests" in p.read_text(encoding="utf-8")], [])

    def test_the_older_tests_use_the_shared_rules(self):
        own = re.compile(r"^const (VIEW|HUD|HEADROOM|SURFACE|DESCENT_LEAD|STAND|COMMON_PATROL|NORMAL|KINDS)\b(?!.*Checks\.).*",
                         re.MULTILINE)
        for name in ("factory_density.gd", "factory_layout_test.gd", "factory_jump_audit.gd"):
            with self.subTest(name):
                text = (ROOT / "prototype/tests" / name).read_text(encoding="utf-8")
                self.assertIn('preload("res://scripts/runtime/layout_checks.gd")', text)
                self.assertIsNone(own.search(text))


if __name__ == "__main__":
    unittest.main()
