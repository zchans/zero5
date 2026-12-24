"""Tests of encounters and events on the command line: registry, export, layout check, playtest and
timeline, without Tiled. The expected values come from tools/level/ENCOUNTERS.md.

Maps are made from levels/ambush.tmj and levels/demo.tmj. The game runs as in test_level_play.py,
in a temporary copy of the tools that here has the type modules as well. The boss needs the
local private assets."""
from concurrent.futures import ThreadPoolExecutor
import copy
import functools
import json
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import test_level_catalog as registry  # noqa: E402
import test_level_check as checking  # noqa: E402
import test_level_passages as passages  # noqa: E402
import test_level_play as game  # noqa: E402
import catalog  # noqa: E402  (test_level_play puts tools/level on the path)
import play  # noqa: E402

ROOT, needs_game, keys = game.ROOT, game.needs_game, game.keys
find, put, room, layer_of, built = passages.find, passages.put, passages.room, passages.layer_of, passages.built
ASSETS = ROOT / "prototype/assets_local/rmz3_world/actors/dynamic/hellbat"
needs_boss = unittest.skipUnless(ASSETS.is_dir(), "needs the local private assets")


def setUpModule():
    game.setUpModule()
    shutil.copytree(ROOT / "tools/level/modules", game.REPO / "tools/level/modules")


def tearDownModule():
    game.tearDownModule()


# --- sample maps ---------------------------------------------------------------------

def ambush():
    return json.loads((ROOT / "levels/ambush.tmj").read_text(encoding="utf-8"))


def add(data, room_id, layer, kind, own, x, y, size=None, name="", **props):
    """A new object; a rectangle if it has a size, else a point."""
    item = {"id": data["nextobjectid"], "name": name or own, "type": kind, "x": x, "y": y, "rotation": 0,
            "width": size[0] if size else 0, "height": size[1] if size else 0, "visible": True, "properties": []}
    if not size:
        item["point"] = True
    data["nextobjectid"] += 1
    for key, value in {"id": own, **props}.items():
        game.setp(item, key, value, "int" if isinstance(value, int) else "string")
    layer_of(data, room_id, layer)["objects"].append(item)
    return item


def group(data, room_id, own, x=100, y=96, size=(32, 48), **props):
    return add(data, room_id, "events", "encounter", own, x, y, size, **props)


def event(data, room_id, own, **props):
    return add(data, room_id, "events", "event", own, 120, 24, **props)


def delete(data, full):
    name, _own = full.split(".")
    item = find(data, full)
    for layer in room(data, name)["layers"]:
        if item in layer.get("objects", []):
            layer["objects"].remove(item)


def block(data, room_id, column, row):
    game.tile(room(data, room_id), column, row, 1)


# --- the registry --------------------------------------------------------------------

class Registry(unittest.TestCase):
    def problems(self, **spec):
        with TemporaryDirectory() as folder:
            folder = Path(folder)
            (folder / "modules").mkdir()
            (folder / "catalog.json").write_text(json.dumps(registry.CORE))
            extra = {"label": "x", "type": "string", "default": "", "edit": "any", **spec}
            (folder / "modules/traps.json").write_text(json.dumps(
                {"catalog": 1, "module": "traps", "owner": "ED13", "extend": {"guard": {"link": extra}}}))
            try:
                catalog.load(folder)
            except catalog.CatalogError as error:
                return error.problems
            return []

    def test_refs(self):
        self.assertEqual(catalog.refs({}), [])
        self.assertEqual(catalog.refs({"ref": "exit"}), ["exit"])
        self.assertEqual(catalog.refs({"ref": ["exit", "guard"]}), ["exit", "guard"])
        kinds = catalog.load()["kinds"]
        self.assertEqual(catalog.refs(kinds["event"]["properties"]["source"]), ["encounter", "boss"])
        self.assertEqual(catalog.refs(kinds["event"]["properties"]["target"]), ["exit", "encounter", "boss"])
        self.assertEqual(catalog.refs(kinds["guard"]["properties"]["group"]), ["encounter"])

    def test_good_and_bad_properties(self):
        self.assertEqual(self.problems(ref=["exit", "guard"], scope="room"), [])
        for spec, text in [({"ref": ["exit", "ghost"]}, "refers to unknown kind"),
                           ({"ref": []}, "refers to unknown kind"),
                           ({"scope": "room"}, "only a ref can have it"),
                           ({"ref": "exit", "scope": "level"}, "scope must be room")]:
            with self.subTest(spec):
                found = self.problems(**spec)
                self.assertTrue(any(text in line for line in found), found)


# --- validation and export -----------------------------------------------------------

class Validation(unittest.TestCase):
    def one(self, data, code, **expected):
        level, errors = built(data)
        self.assertIsNone(level)
        self.assertEqual([e["code"] for e in errors], [code], errors)
        for key, value in expected.items():
            self.assertEqual(errors[0].get(key), value, errors[0])
        return errors[0]

    def test_references(self):
        # object, property, then a missing object, one of a wrong kind, one in another room
        for full, key, missing, wrong, elsewhere in [
                ("yard.first", "group", "yard.nobody", "yard.gate", "nest.fight"),
                ("nest.bat", "group", "nest.nobody", "nest.end", "yard.ambush"),
                ("yard.gate-opens", "source", "yard.nobody", "yard.gate", "nest.fight"),
                ("yard.gate-opens", "target", "yard.nobody", "yard.first", "nest.fight")]:
            for value in (missing, wrong, elsewhere):
                with self.subTest(full=full, key=key, value=value):
                    data = ambush()
                    put(data, full, key, value)
                    error = self.one(data, "bad-reference", object=full, property=key, value=value)
                    self.assertIn(value, error["message"])
                    if value == elsewhere:
                        self.assertIn("别的房间", error["message"])

    def test_empty_references(self):
        data = ambush()
        for full, key in (("yard.first", "group"), ("nest.bat", "group"), ("yard.gate-opens", "source"),
                          ("yard.gate-opens", "target")):
            put(data, full, key, "")
        self.assertEqual(built(data)[1], [])

    def test_values_out_of_range(self):
        for full, key, value in (("yard.first", "wave", 0), ("nest.bat", "wave", 0), ("yard.ambush", "limit", 9),
                                 ("yard.ambush", "gap", 601), ("nest.rage", "hp", 100),
                                 ("nest.rage", "delay", 601), ("nest.rage", "times", 0)):
            with self.subTest(full=full, key=key):
                data = ambush()
                game.setp(find(data, full), key, value, "int")
                self.one(data, "property-value", object=full, property=key)

    def test_narrow_encounter(self):
        data = ambush()
        find(data, "yard.ambush")["width"] = 15
        self.one(data, "wrong-size", object="yard.ambush", property="width")
        data = ambush()
        find(data, "yard.ambush")["height"] = 7
        self.one(data, "wrong-size", object="yard.ambush", property="height")

    def test_wrong_layer(self):
        for full, layer in (("yard.ambush", "objects"), ("yard.gate-opens", "links")):
            with self.subTest(full):
                data = ambush()
                item = find(data, full)
                delete(data, full)
                layer_of(data, "yard", layer)["objects"].append(item)
                errors = built(data)[1]
                self.assertIn(("wrong-layer", full), [(e["code"], e.get("object")) for e in errors], errors)

    def test_defaults_and_size(self):
        data = ambush()
        group(data, "yard", "bare")
        event(data, "yard", "blank")
        level, errors = built(data)
        self.assertEqual(errors, [])
        found = {item["id"]: item for r in level["rooms"] for item in r["objects"]}
        self.assertEqual((found["yard.bare"]["size"], found["yard.bare"]["properties"]),
                         ([32, 48], {"again": "reset", "gap": 45, "limit": 2, "trigger": "area"}))
        self.assertEqual(found["yard.blank"]["properties"],
                         {"delay": 0, "do": "open", "hp": 50, "source": "", "target": "", "times": 1, "when": "clear"})
        self.assertEqual(found["yard.ambush"]["size"], [32, 96])
        self.assertEqual(found["nest.bat"]["properties"],
                         {"dash": 160, "group": "nest.fight", "template": "factory_hellbat", "wave": 1})
        self.assertEqual((found["yard.first"]["properties"]["group"], found["yard.first"]["properties"]["wave"]),
                         ("yard.ambush", 1))


class Export(unittest.TestCase):
    def bytes_of(self, path, tools=None):
        with TemporaryDirectory() as folder:
            out = Path(folder, "level.json")
            done = subprocess.run([sys.executable, "-B", str((tools or ROOT / "tools/level") / "export.py"), str(path),
                                   "-o", str(out)], capture_output=True, timeout=60)
            self.assertEqual(done.returncode, 0, done.stderr)
            return out.read_bytes(), out.with_suffix(".index.json").read_bytes()

    def test_sample_is_deterministic(self):
        first = self.bytes_of(ROOT / "levels/ambush.tmj")
        self.assertEqual(self.bytes_of(ROOT / "levels/ambush.tmj"), first)
        data = ambush()
        for name in ("yard", "nest"):
            for layer in room(data, name)["layers"]:
                layer.get("objects", []).reverse()
        self.assertEqual(self.bytes_of(game.save(data))[0], first[0])

    def test_old_maps_only_gain_group_and_wave(self):
        with TemporaryDirectory() as folder:
            before = Path(folder, "tools/level")
            shutil.copytree(ROOT / "tools/level", before, ignore=shutil.ignore_patterns("events.json", "__pycache__"))
            for name in ("demo", "junction"):
                with self.subTest(name):
                    path = ROOT / "levels" / (name + ".tmj")
                    old = json.loads(self.bytes_of(path, before)[0])
                    new = json.loads(self.bytes_of(path)[0])
                    guards = 0
                    for r in new["rooms"]:
                        for item in r["objects"]:
                            if item["kind"] == "guard":
                                guards += 1
                                self.assertEqual((item["properties"].pop("group"), item["properties"].pop("wave")), ("", 1))
                    self.assertGreater(guards, 0)
                    self.assertEqual(new, old)


# --- the check: events and bosses ----------------------------------------------------

def unfit():
    """Events that cannot happen, groups that never matter and an exit that stays shut."""
    data = ambush()
    delete(data, "yard.gate-opens")
    put(data, "yard.gate", "gate", "style")
    event(data, "yard", "no-source", name="没填条件", target="yard.gate")
    event(data, "nest", "bad-source", name="条件选错", source="nest.bat", when="clear", do="finish")
    event(data, "yard", "bad-target", name="动作选错", source="yard.ambush", target="yard.gate", do="phase")
    event(data, "yard", "close", name="关门", source="yard.ambush", when="start", do="shut", target="yard.gate")
    group(data, "nest", "never", name="没人叫", trigger="event")
    add(data, "nest", "objects", "guard", "waiting", 170, 144, group="nest.never")
    group(data, "nest", "hollow", x=120, name="空组")
    return data


def doubtful():
    """Only risks and notes: areas out of reach, a loop and a wave number that is missing."""
    data = ambush()
    for own in ("yard.left", "yard.right"):
        game.setp(find(data, own), "wave", 3, "int")
    event(data, "yard", "again", name="再来一组", source="yard.ambush", do="start", target="yard.ambush", times=3)
    group(data, "nest", "sky", x=100, y=0, size=(32, 16), name="天上")
    group(data, "nest", "high", x=100, y=48, size=(32, 32), name="高处")
    add(data, "nest", "objects", "guard", "one", 150, 144, group="nest.sky")
    add(data, "nest", "objects", "guard", "two", 220, 144, group="nest.high")
    return data


def hovering():
    data = ambush()
    block(data, "nest", 13, 4)  # x 208, y 64: above the feet at x 216, over the path of the dash
    return data


def dashing():
    data = ambush()
    block(data, "nest", 8, 6)  # x 128, y 96
    return data


def turning():
    data = ambush()
    block(data, "nest", 3, 4)  # x 48, y 64: above the far end at x 56
    return data


def leaving():
    data = ambush()
    find(data, "nest.bat")["x"] = 100
    game.setp(find(data, "nest.bat"), "dash", 208, "int")
    return data


def unopened():
    data = ambush()
    delete(data, "yard.gate-opens")
    return data


def never_opened():
    data = ambush()
    put(data, "yard.ambush", "trigger", "event")
    return data


def never_finished():
    data = ambush()
    put(data, "nest.fight", "trigger", "event")
    return data


def no_finish():
    data = ambush()
    delete(data, "nest.end")
    return data


# --- the check: crowds ---------------------------------------------------------------

ROOMS = ("waves", "two", "three", "arrive", "both", "after", "apart", "together", "buried")


def crowds():
    """One flat room for each case, all linked in a row."""
    rooms = [(name, 40, "%s.start" % ROOMS[i + 1] if i + 1 < len(ROOMS) else "") for i, name in enumerate(ROOMS)]
    data = json.loads(game.flat_rooms(*rooms).read_text(encoding="utf-8"))
    for name in ROOMS:
        room(data, name)["layers"].append({"id": data["nextlayerid"], "name": "事件", "class": "events",
                                           "type": "objectgroup", "objects": [], "x": 0, "y": 0, "visible": True})
        data["nextlayerid"] += 1

    def guards(name, own, spots, **props):
        for i, (x, wave) in enumerate(spots):
            add(data, name, "objects", "guard", "%s%d" % (own, i), x, 144, group="%s.%s" % (name, own), wave=wave,
                patrol=1, **props)

    for name, waves, props in (("waves", (1, 2, 3), {}), ("two", (1, 1, 1), {"limit": 2}),
                               ("three", (1, 1, 1), {"limit": 3}), ("arrive", (1, 1, 1), {"limit": 3, "trigger": "room"})):
        group(data, name, "g", **props)
        guards(name, "g", list(zip((200, 250, 300), waves)))
    for name, trigger in (("both", "area"), ("after", "event")):
        group(data, name, "a")
        group(data, name, "b", x=140, trigger=trigger)
        guards(name, "a", [(190, 1), (230, 1)])
        guards(name, "b", [(270, 1), (310, 1)])
    event(data, "after", "next", source="after.a", do="start", target="after.b")
    for name, wave in (("apart", 2), ("together", 1)):
        group(data, name, "g")
        guards(name, "g", [(220, 1), (220, wave)])
    group(data, "buried", "g")
    guards("buried", "g", [(220, 1), (300, 2)])
    find(data, "buried.g1")["y"] = 152
    return data


SAMPLES = {"sample": ambush, "unfit": unfit, "doubtful": doubtful, "hover": hovering, "dash": dashing,
           "turn": turning, "outside": leaving, "unopened": unopened, "never_opened": never_opened,
           "never_finished": never_finished, "no_finish": no_finish, "crowds": crowds}


@functools.cache
def path_of(name):
    return game.save(SAMPLES[name]())


@functools.cache
def checked(name):
    return checking.check(path_of(name), "--json")


def prefetch(*names):
    for name in names:
        path_of(name)
    with ThreadPoolExecutor(4) as pool:
        list(pool.map(checked, names))


class Checked(unittest.TestCase):
    def findings(self, name, rule=None):
        result = checked(name)[1]
        self.assertIn("findings", result, result)
        return [f for f in result["findings"] if rule is None or f["rule"] == rule]

    def whys(self, name, *rules):
        return sorted((f["rule"], f["level"], f["why"], f["room"], tuple(f["objects"]))
                      for f in self.findings(name) if f["rule"] in rules)


@needs_game
@needs_boss
class Events(Checked):
    @classmethod
    def setUpClass(cls):
        prefetch("sample", "unfit", "doubtful", "unopened", "never_opened", "never_finished", "no_finish")

    def test_sample_has_no_finding(self):
        code, result = checked("sample")
        self.assertEqual((code, result["ok"], result["verdict"], result["findings"]), (0, True, "pass", []), result)
        self.assertEqual(sorted((r["id"], r["guards"], r["bosses"]) for r in result["rooms"]),
                         [("nest", 0, 1), ("yard", 3, 0)])

    def test_events_and_groups_that_do_not_work(self):
        code, result = checked("unfit")
        self.assertEqual(self.whys("unfit", "event", "link"), sorted([
            ("event", "fail", "unfit", "yard", ("yard.no-source",)),
            ("event", "fail", "unfit", "nest", ("nest.bad-source",)),
            ("event", "fail", "unfit", "yard", ("yard.bad-target",)),
            ("event", "risk", "idle", "nest", ("nest.never",)),
            ("event", "risk", "empty", "nest", ("nest.hollow",)),
            ("event", "risk", "closed", "yard", ("yard.close",))]))
        self.assertEqual((code, result["ok"], result["verdict"]), (1, False, "fail"))
        names = {"yard.no-source": "没填条件", "nest.bad-source": "条件选错", "yard.bad-target": "动作选错",
                 "nest.never": "没人叫", "nest.hollow": "空组", "yard.close": "关门"}
        for finding in self.findings("unfit", "event"):
            own = finding["objects"][0]
            self.assertTrue(finding["title"].startswith(names[own] + "："), finding["title"])
            for full in ("yard.", "nest."):  # people read names
                self.assertNotIn(full, finding["text"])

    def test_risks_and_notes_do_not_fail(self):
        code, result = checked("doubtful")
        self.assertEqual(self.whys("doubtful", "event"), sorted([
            ("event", "note", "wave", "yard", ("yard.ambush",)),
            ("event", "note", "loop", "yard", ("yard.ambush",)),
            ("event", "note", "jump", "nest", ("nest.high",)),
            ("event", "risk", "far", "nest", ("nest.sky",))]))
        self.assertEqual((code, result["ok"], result["verdict"]), (0, True, "pass"), result["text"])
        text = {f["why"]: f["text"] for f in self.findings("doubtful", "event")}
        self.assertIn("没有第 2 波", text["wave"])
        self.assertIn("伏兵：", text["loop"])
        self.assertIn("由 再来一组 再次开始，最多再来 3 次", text["loop"])
        self.assertIn("天上：", text["far"])
        self.assertIn("高处：", text["jump"])

    def test_shut_exit_without_an_event_that_opens_it(self):
        for name in ("unopened", "never_opened"):  # no event, or one that can never happen
            with self.subTest(name):
                self.assertIn(("link", "risk", "shut", "nest", ()), self.whys(name, "link"))

    def test_an_end_that_is_an_event(self):
        # The sample has no finding, although its only end is a `finish` event.
        for name in ("no_finish", "never_finished"):
            with self.subTest(name):
                self.assertIn(("link", "note", "endless", "", ()), self.whys(name, "link"))


@needs_game
@needs_boss
class Bosses(Checked):
    @classmethod
    def setUpClass(cls):
        prefetch("hover", "dash", "turn", "outside")

    def one(self, name, why):
        code, result = checked(name)
        found = self.findings(name, "boss")
        self.assertEqual([(f["level"], f["why"], f["objects"]) for f in found], [("fail", why, ["nest.bat"])], result)
        self.assertEqual((code, result["ok"]), (1, False))
        self.assertTrue(found[0]["title"].startswith("地狱蝙蝠："), found[0]["title"])
        return found[0]["text"]

    def test_into_terrain(self):
        for name, part in (("hover", "悬停时"), ("dash", "冲到 x=56 的路上"), ("turn", "冲到 x=56 再升起时")):
            with self.subTest(name):
                text = self.one(name, name)
                self.assertIn(part, text)
                self.assertIn("和地形重叠", text)

    def test_leaves_the_room(self):
        self.assertIn("有一部分在房间外", self.one("outside", "dash"))


@needs_game
class Crowds(Checked):
    def rooms(self, rule):
        return {f["room"] for f in self.findings("crowds", rule)}

    def test_who_can_be_on_one_screen(self):
        # Not: three waves, a limit of 2, or a group that waits for the other one.
        self.assertEqual(self.rooms("crowd"), {"three", "arrive", "both"}, self.findings("crowds", "crowd"))
        counts = {f["room"]: (f["count"], len(f["objects"])) for f in self.findings("crowds", "crowd")}
        self.assertEqual(counts, {"three": (3, 3), "arrive": (3, 3), "both": (4, 4)})
        # Three of one wave are seen together, two groups only may be.
        levels = {f["room"]: (f["level"], "tick" in f) for f in self.findings("crowds", "crowd")}
        self.assertEqual(levels, {"three": ("fail", True), "arrive": ("fail", True), "both": ("risk", False)})

    def test_close_only_in_the_same_wave(self):
        self.assertEqual(self.rooms("close"), {"together"}, self.findings("crowds", "close"))

    def test_guard_of_a_later_wave_is_still_checked(self):
        self.assertEqual([(f["room"], f["objects"], f["level"]) for f in self.findings("crowds", "guard")],
                         [("buried", ["buried.g1"], "fail")])


# --- what happened -------------------------------------------------------------------

def told(lines, names=None):
    return [(row["tick"], row["at"], row["text"]) for row in play.happened(lines, names or {})]


def tick(number, in_room):
    return {"type": "tick", "tick": number, "in_room": in_room}


class Happened(unittest.TestCase):
    NAMES = {"r": "房间", "r.g": "伏兵", "r.e": "清空开门", "r.d": "门", "r.a": "守卫"}

    def test_texts(self):
        lines = [
            {"type": "room", "tick": 0, "room": "r", "why": "start"},
            {"type": "group", "tick": 0, "in_room": 1, "room": "r", "id": "r.g", "does": "clear", "kept": True},
            {"type": "event", "tick": 4, "in_room": 5, "room": "r", "id": "r.e", "do": "open", "target": "r.d", "count": 1},
            {"type": "event", "tick": 6, "in_room": 7, "room": "r", "id": "r.e", "do": "start", "target": "r.g",
             "count": 2, "idle": True},
            {"type": "death", "tick": 9, "room": "r"},
            {"type": "room", "tick": 100, "room": "r", "why": "death"},
            {"type": "room", "tick": 200, "room": "r", "why": "exit", "by": "r.d"},
            tick(0, 1), tick(9, 10), tick(100, 0), tick(200, 0),
        ]
        self.assertEqual(told(lines, self.NAMES), [
            (0, 1, "进入 房间，从入口开始"), (0, 1, "伏兵 清空，之前清空过，不再出现"), (4, 5, "清空开门：打开 门"),
            (6, 7, "清空开门：开始 伏兵，第 2 次，已经是这样，没有变化"), (9, 10, "阵亡"),
            (100, 0, "进入 房间，阵亡后重来"), (200, 0, "进入 房间，从 门 进来")])

    def test_unknown_ids(self):
        lines = [{"type": "room", "tick": 0, "room": "x", "why": "start"},
                 {"type": "arrive", "tick": 2, "in_room": 3, "room": "x", "id": "x.who"},
                 {"type": "defeat", "tick": 4, "room": "x", "id": "x.who"},
                 {"type": "event", "tick": 5, "in_room": 6, "room": "x", "id": "x.e", "do": "finish", "target": "", "count": 1},
                 {"type": "clear", "tick": 6, "in_room": 7, "room": "x", "by": "x.e"},
                 {"type": "hit", "tick": 7, "room": "x"}, tick(0, 1), tick(4, 5)]
        self.assertEqual(told(lines), [(0, 1, "进入 x，从入口开始"), (2, 3, "x.who 出现"), (4, 5, "x.who 被击破"),
                                       (5, 6, "x.e：通关"), (6, 7, "过关，x.e")])

    def test_one_count_in_a_room_after_a_retry(self):
        # A record holds `in_room` for some lines only; the others of the same tick have to agree.
        # Defeats come before the room has counted the tick.
        lines = [{"type": "room", "tick": 100, "room": "r", "why": "death"},
                 {"type": "defeat", "tick": 150, "room": "r", "id": "r.a"},
                 {"type": "group", "tick": 150, "in_room": 51, "room": "r", "id": "r.g", "does": "clear"}, tick(150, 51)]
        rows = told(lines, self.NAMES)
        self.assertEqual(rows[1][1], rows[2][1], rows)

    def test_first_difference_sees_a_boss(self):
        line = {"type": "tick", "tick": 3, "room": "r", "guards": {}, "bosses": {"r.b": [10, 20, 36, 1]}}
        other = copy.deepcopy(line)
        self.assertIsNone(play.first_difference([line], [other]))
        other["bosses"]["r.b"][2] = 35
        self.assertEqual(play.first_difference([line], [other]),
                         {"tick": 3, "what": "bosses", "before": line["bosses"], "after": other["bosses"]})


# --- playing and the timeline --------------------------------------------------------

# Walk to x 210 and shoot both waves, go through the east gate and shoot the boss.
FIGHT = keys(85, "move_right", press=True) + keys(290, "sub_attack", every=12)
THROUGH = (FIGHT + keys(260, "move_right", press=True) + keys(150, "move_right", press=True) + keys(2)
           + keys(900, "sub_attack", every=8))
RESTARTED = FIGHT + [game.restart(380)] + keys(10) + FIGHT + keys(20)


@functools.cache
def played(name):
    return game.Run(game.REPO / "levels/ambush.tmj", {"through": THROUGH, "restarted": RESTARTED}[name])


def timeline(*args):
    done = subprocess.run([sys.executable, "-B", str(game.REPO / "tools/level/timeline.py"), *map(str, args)],
                          capture_output=True, timeout=30, cwd=game.REPO)
    return done.returncode, done.stdout.decode(), done.stderr.decode()


@functools.cache
def rows_of(name):
    code, out, err = timeline(played(name).session / "record.jsonl", "--json")
    assert code == 0, err
    return json.loads(out)


def row(rows, text):
    return next(r for r in rows if r["text"] == text)


@needs_game
@needs_boss
class Playing(unittest.TestCase):
    def test_lines_of_the_record(self):
        run = played("through")
        self.assertEqual((run.code, run.result["cleared"]), (0, True), run.result)
        found = [(line["type"], line.get("id"), line.get("does") or line.get("do")) for line in run.record
                 if line["type"] in ("group", "arrive", "event", "defeat") and line["room"] == "yard"]
        self.assertEqual(found, [
            ("group", "yard.ambush", "start"), ("group", "yard.ambush", "wave"), ("arrive", "yard.first", None),
            ("defeat", "yard.first", None), ("group", "yard.ambush", "wave"), ("arrive", "yard.left", None),
            ("arrive", "yard.right", None), ("defeat", "yard.left", None), ("defeat", "yard.right", None),
            ("group", "yard.ambush", "clear"), ("event", "yard.gate-opens", "open")])
        lines = {(line["type"], line.get("id"), line.get("does")): line for line in reversed(run.record)}
        start, arrive = lines["group", "yard.ambush", "start"], lines["arrive", "yard.first", None]
        self.assertEqual(arrive["tick"] - start["tick"], 30)  # the mark before somebody appears
        second = [line for line in run.lines("group") if line["does"] == "wave" and line["id"] == "yard.ambush"][1]
        self.assertEqual((second["wave"], second["tick"] - lines["defeat", "yard.first", None]["tick"]), (2, 45))
        self.assertEqual([(line["id"], line["do"], line["target"], line["count"]) for line in run.lines("event")][1:],
                         [("nest.rage", "phase", "nest.bat", 1), ("nest.end", "finish", "", 1)])

    def test_replaying_the_record(self):
        first = played("through")
        again = game.Run(game.REPO / "levels/ambush.tmj", first.session / "record.jsonl")
        self.assertEqual((again.code, again.result["difference"]), (0, None), again.result)
        play.tell(again.result)
        self.assertIn("与原记录一致", play.told(again.result))
        same = [[{k: v for k, v in line.items() if k != "frame"} for line in run.record] for run in (first, again)]
        self.assertEqual(same[0], same[1])

    def test_table_in_the_guide(self):
        code, out, err = timeline(played("through").session / "record.jsonl")
        self.assertEqual(code, 0, err)
        self.assertIn(out, (ROOT / "tools/level/ENCOUNTERS.md").read_text(encoding="utf-8"))

    def test_table(self):
        rows = rows_of("through")
        self.assertEqual([r["text"] for r in rows if r["type"] != "defeat" or r["room"] == "yard"], [
            "进入 货场，从入口开始", "伏兵 开始", "伏兵 第 1 波", "守卫 1 出现", "守卫 1 被击破", "伏兵 第 2 波",
            "守卫 2 出现", "守卫 3 出现", "守卫 2 被击破", "守卫 3 被击破", "伏兵 清空", "清空开门：打开 东门",
            "进入 蝙蝠巢，从 东门 进来", "首领战 开始", "首领战 第 1 波", "地狱蝙蝠 出现", "半血换阶段：地狱蝙蝠 进第二阶段",
            "首领战 清空", "打倒就通关：通关", "过关，打倒就通关"])
        self.assertEqual((rows[0]["tick"], rows[0]["at"], round(rows[0]["x"])), (0, 1, 42))
        for r in rows:
            if r["room"] == "yard":
                self.assertEqual(r["at"], r["tick"] + 1, r)
        self.assertEqual(row(rows, "进入 蝙蝠巢，从 东门 进来")["at"], 0)
        self.assertEqual(row(rows, "守卫 2 出现")["there"], ["守卫 2", "守卫 3"])
        code, out, err = timeline(played("through").session / "record.jsonl")
        self.assertEqual(code, 0, err)
        lines = out.splitlines()
        self.assertEqual(lines[:2], ["| 帧 | 进房间后 | 玩家 x | 发生了什么 | 这一帧在场 |", "| --- | --- | --- | --- | --- |"])
        self.assertEqual(len(lines), len(rows) + 2)
        self.assertEqual(lines[2], "| 0 | 1 | 42 | 进入 货场，从入口开始 |  |")
        self.assertNotIn("yard.", out)
        self.assertNotIn("nest.", out)

    def test_the_boss_is_in_the_record(self):
        run = played("through")
        arrived = next(line for line in run.lines("arrive") if line["id"] == "nest.bat")
        after = next(line for line in run.ticks if line["tick"] == arrived["tick"] + 1)
        self.assertIn("nest.bat", after.get("bosses", {}), after)
        self.assertIn("nest.bat", [line["id"] for line in run.lines("defeat")])
        self.assertIn("地狱蝙蝠 36 点", row(rows_of("through"), "地狱蝙蝠 出现")["there"])

    def test_ticks_in_a_room_behind_a_door(self):
        # Waves and events pause while a door is crossed; the column must count the same way in all rows.
        rows = rows_of("through")
        finish, clear = row(rows, "打倒就通关：通关"), row(rows, "过关，打倒就通关")
        self.assertEqual(clear["at"] - finish["at"], clear["tick"] - finish["tick"], (finish, clear))

    def test_ticks_in_a_room_after_a_restart(self):
        run = played("restarted")
        self.assertEqual(run.code, 0, run.result)
        rows = rows_of("restarted")
        again = rows[rows.index(row(rows, "进入 货场，从入口重来")):]
        cleared, defeat = row(again, "伏兵 清空"), row(again, "守卫 3 被击破")
        self.assertEqual(cleared["tick"], defeat["tick"])
        self.assertEqual(cleared["at"], defeat["at"], (defeat, cleared))


@needs_game
class Timeline(unittest.TestCase):
    def refused(self, *args):
        code, out, err = timeline(*args)
        self.assertEqual((code, out), (1, ""), err)
        self.assertIn("没有试玩记录", err)
        self.assertNotIn("Traceback", err)

    def test_no_record_at_all(self):
        self.assertFalse(list((game.REPO / "build/play").glob("*/record.jsonl")))
        self.refused()

    def test_file_that_is_no_record(self):
        folder = game.folder("none")
        (folder / "text.jsonl").write_text("not a record\n", encoding="utf-8")
        (folder / "bytes.jsonl").write_bytes(bytes(range(256)))
        (folder / "empty.jsonl").write_text("")
        for path in (folder / "text.jsonl", folder / "bytes.jsonl", folder / "empty.jsonl", folder / "missing", folder):
            with self.subTest(path.name):
                self.refused(path)

    def test_a_map_is_no_record(self):
        self.refused(game.REPO / "levels/ambush.tmj")  # one line of JSON with a "type"

    def test_newest_record(self):
        # Also a record that was moved: without the level beside it the ids are shown.
        for number, name in ((1, "old"), (2, "new")):
            session = game.REPO / ("build/play/20200101-00000%d-000" % number)
            session.mkdir(parents=True)
            self.addCleanup(shutil.rmtree, session, True)
            game.write_keys(session / "record.jsonl", [{"type": "room", "tick": 0, "room": name, "why": "start"}])
        code, out, err = timeline()
        self.assertEqual(code, 0, err)
        self.assertIn("进入 new，从入口开始", out)
        self.assertNotIn("old", out)


if __name__ == "__main__":
    unittest.main()
