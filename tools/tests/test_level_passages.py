"""Tests of the connections between rooms in the export and in the layout check, without Tiled.

The samples are made from levels/junction.tmj. The check runs as in test_level_check.py,
in a temporary copy of the tools that here has the type modules as well; the expected
values follow from the geometry of the sample."""
import copy
import functools
import json
from pathlib import Path
import shutil
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import test_level_check as checking  # noqa: E402
import test_level_play as game  # noqa: E402
import validate  # noqa: E402  (test_level_play puts tools/level on the path)

ROOT = game.ROOT
SAMPLE = ROOT / "levels/junction.tmj"


def setUpModule():
    game.setUpModule()
    shutil.copytree(ROOT / "tools/level/modules", game.REPO / "tools/level/modules")


def tearDownModule():
    game.tearDownModule()


def junction():
    return json.loads(SAMPLE.read_text(encoding="utf-8"))


def room(data, name):
    return next(group for group in data["layers"] if prop(group, "id") == name)


def prop(node, name):
    return next((entry["value"] for entry in node.get("properties", []) if entry["name"] == name), None)


def find(data, full):
    name, own = full.split(".")
    for layer in room(data, name)["layers"]:
        for item in layer.get("objects", []):
            if prop(item, "id") == own:
                return item
    raise KeyError(full)


def put(data, full, key, value):
    game.setp(find(data, full), key, value)


def layer_of(data, name, kind):
    return next(layer for layer in room(data, name)["layers"] if layer.get("class") == kind)


def add_exit(data, name, own, style, x, y, target=""):
    item = copy.deepcopy(find(data, "hub.east"))
    item.update(id=data["nextobjectid"], name=own, x=x, y=y, properties=[])
    data["nextobjectid"] += 1
    for key, value in (("id", own), ("style", style), ("target", target)):
        game.setp(item, key, value)
    layer_of(data, name, "links")["objects"].append(item)


def ladder(data, name, column, rows):
    """Cells of ladder in a room, over these rows."""
    terrain = layer_of(data, name, "terrain")
    gid = next(entry["firstgid"] for entry in data["tilesets"] if entry["source"] == "ladder.tsj")
    for row in rows:
        chunk = next(c for c in terrain["chunks"] if c["x"] <= column < c["x"] + c["width"]
                     and c["y"] <= row < c["y"] + c["height"])
        chunk["data"][(row - chunk["y"]) * chunk["width"] + column - chunk["x"]] = gid


def built(data):
    level, errors = validate.check(data, ROOT / "levels")
    return (level.data if level else None), errors


def exits(level):
    return {item["id"]: item["properties"] for r in level["rooms"] for item in r["objects"] if item["kind"] == "exit"}


class Export(unittest.TestCase):
    def level(self, data):
        level, errors = built(data)
        self.assertEqual(errors, [])
        return level

    def test_exits_of_the_sample(self):
        found = exits(self.level(junction()))
        self.assertEqual({name: (p["style"], p["target"], p["gate"]) for name, p in found.items()}, {
            "hub.up": ("ladder", "shaft.foot", "style"), "hub.east": ("shutter", "vault.west", "shut"),
            "shaft.down": ("drop", "hub.landing", "style"), "shaft.across": ("hall", "vault.ledge", "style"),
            "vault.finish": ("hall", "", "style")})

    def test_gate_is_by_style_unless_said(self):
        data = junction()
        east = find(data, "hub.east")
        east["properties"] = [entry for entry in east["properties"] if entry["name"] != "gate"]
        self.assertEqual(exits(self.level(data))["hub.east"]["gate"], "style")
        for value in ("open", "shut", "style"):
            put(data, "hub.east", "gate", value)
            self.assertEqual(exits(self.level(data))["hub.east"]["gate"], value)

    def refused(self, data, full, key, value):
        level, errors = built(data)
        self.assertIsNone(level)
        self.assertEqual(len(errors), 1, errors)
        error = errors[0]
        self.assertEqual((error["room"], error["object"], error["property"], error["value"]),
                         (full.split(".")[0], full, key, value), error)
        return error

    def test_bad_gate(self):
        data = junction()
        put(data, "hub.east", "gate", "locked")
        self.refused(data, "hub.east", "gate", "locked")

    def test_target_that_names_an_exit(self):
        data = junction()
        put(data, "hub.east", "target", "vault.finish")
        self.assertEqual(self.refused(data, "hub.east", "target", "vault.finish")["code"], "bad-reference")

    def test_target_that_was_deleted(self):
        data = junction()
        objects = layer_of(data, "vault", "objects")["objects"]
        objects.remove(find(data, "vault.west"))
        self.assertEqual(self.refused(data, "hub.east", "target", "vault.west")["code"], "bad-reference")

    def test_empty_target(self):
        data = junction()
        put(data, "hub.up", "target", "")
        self.assertEqual(exits(self.level(data))["hub.up"]["target"], "")

    def test_order_and_place_of_rooms(self):
        first = self.level(junction())
        data = junction()
        data["layers"].reverse()
        for number, group in enumerate(data["layers"]):
            group.update(offsetx=-1600 + 800 * number, offsety=-320 * number)
        self.assertEqual(exits(self.level(data)), exits(first))


# --- the check -----------------------------------------------------------------------

def ways_out():
    """Faults of exits in the vault, each apart from the others (floor at y 192)."""
    data = junction()
    add_exit(data, "vault", "bare", "ladder", 200, 32)          # nothing to climb
    ladder(data, "vault", 27, range(4))                         # hangs 128 px over the floor,
    add_exit(data, "vault", "high", "ladder", 440, 16)          # far from the platform
    add_exit(data, "vault", "air", "hall", 272, 112)            # no ground within 6 px
    add_exit(data, "vault", "door", "boss", 100, 192)           # its door is on that of vault.finish
    find(data, "vault.west")["x"] = 16                          # the door of hub.east leads here
    add_exit(data, "shaft", "gate", "shutter", 120, 304, "hub.landing")  # at x 320
    return data


def cut_off():
    data = junction()
    put(data, "hub.up", "target", "")  # nothing else leads to the shaft, and hub.east is shut
    return data


def climbed():
    """A ladder from the floor of the vault up to y 32, half behind the top bar of the game."""
    data = junction()
    ladder(data, "vault", 27, range(2, 12))
    add_exit(data, "vault", "high", "ladder", 440, 32)
    return data


def hanging(ceiling):
    """A ladder that ends 64 px over the floor of the vault, open or behind a ceiling. All come
    in on the floor."""
    data = junction()
    put(data, "shaft.across", "target", "vault.west")  # else one comes down from the ledge
    objects = layer_of(data, "vault", "objects")["objects"]
    for name in ("vault.ledge", "vault.step"):
        objects.remove(find(data, name))
    ladder(data, "vault", 27, range(8))
    add_exit(data, "vault", "high", "ladder", 440, 16)
    if ceiling:
        terrain = layer_of(data, "vault", "terrain")
        for chunk in terrain["chunks"]:
            row = 8 - chunk["y"]
            if 0 <= row < chunk["height"]:
                for i in range(chunk["width"]):
                    if chunk["x"] + i < 30:
                        chunk["data"][row * chunk["width"] + i] = 1
    return data


@functools.cache
def checked(name):
    data = {"sample": junction, "ways_out": ways_out, "cut_off": cut_off, "climbed": climbed,
            "open": lambda: hanging(False), "ceiling": lambda: hanging(True)}[name]()
    game.REPO.joinpath("levels").mkdir(exist_ok=True)
    path = game.REPO / "levels" / (name + "-passages.tmj")
    path.write_text(json.dumps(data), encoding="utf-8")
    return checking.check(path, "--json")


@game.needs_game
class Check(unittest.TestCase):
    def found(self, name, rule, why=None, objects=None):
        result = checked(name)[1]
        self.assertIn("findings", result, result)
        found = [f for f in result["findings"] if f["rule"] == rule and (why is None or f.get("why") == why)
                 and (objects is None or sorted(f["objects"]) == objects)]
        self.assertEqual(len(found), 1, result["findings"])
        return found[0]

    def test_sample_has_no_finding(self):
        code, result = checked("sample")
        self.assertEqual((code, result["verdict"], result["findings"]), (0, "pass", []), result)
        self.assertEqual(sorted(r["id"] for r in result["rooms"]), ["hub", "shaft", "vault"])

    def expect(self, why, level, objects, at=None, room_id="vault", rule="link"):
        finding = self.found("ways_out", rule, why, objects)
        self.assertEqual((finding["level"], finding["room"]), (level, room_id), finding)
        if at:
            self.assertEqual(finding["at"], at, finding)
        self.assertTrue(finding["title"] and finding["lines"], finding)
        return finding

    def test_ladder_exit_without_a_ladder(self):
        self.assertEqual(checked("ways_out")[0], 1)
        self.expect("ladder", "fail", ["vault.bare"], [200, 32])

    def test_top_of_a_ladder_is_no_landing(self):
        code, result = checked("climbed")
        self.assertEqual((code, [f for f in result["findings"] if f["rule"] in ("blind", "exit")]), (0, []))

    def test_ladder_that_nobody_can_reach(self):
        self.expect("climb", "risk", ["vault.high"], [440, 16], rule="exit")

    def test_ladder_behind_a_ceiling(self):
        def climbs(name):
            result = checked(name)[1]
            self.assertIn("findings", result, result)
            return [(f["level"], f["objects"]) for f in result["findings"] if f.get("why") == "climb"]

        self.assertEqual(climbs("open"), [])
        self.assertEqual(climbs("ceiling"), [("risk", ["vault.high"])])

    def test_exit_in_the_air(self):
        self.expect("floor", "fail", ["vault.air"], [272, 112], rule="exit")

    def test_two_exits_on_each_other(self):
        finding = self.expect("overlap", "risk", ["vault.door", "vault.finish"])
        for full in ("vault.door", "vault.finish"):  # people read names
            self.assertNotIn(full, finding["text"])
        x, y = finding["at"]
        self.assertTrue(455.5 <= x <= 472 and 186 <= y <= 198, finding)

    def test_spawn_behind_a_door_too_near_and_too_far(self):
        self.expect("near", "note", ["vault.west"], [16, 192])
        self.expect("far", "note", ["hub.landing"], [320, 144], room_id="hub")

    def test_no_other_finding_about_the_ways(self):
        found = [(f["rule"], f["why"]) for f in checked("ways_out")[1]["findings"]
                 if f["rule"] in ("link", "exit") and f["why"] not in ("end", "unused")]
        # The shut door that vault.west is too near to is no ground that one is buried in.
        self.assertFalse([f for f in checked("ways_out")[1]["findings"] if f["rule"] == "spawn"])
        self.assertEqual(sorted(found), sorted([("link", "ladder"), ("exit", "climb"), ("exit", "floor"),
                                                ("link", "overlap"), ("link", "near"), ("link", "far")]))

    def test_room_that_no_exit_leads_to(self):
        finding = self.found("cut_off", "link", "unreachable")
        self.assertEqual((finding["level"], finding["room"], finding["objects"]), ("risk", "shaft", []))
        self.assertNotIn("at", finding)

    def test_room_behind_a_shut_exit(self):
        finding = self.found("cut_off", "link", "shut")
        self.assertEqual((finding["level"], finding["room"], finding["objects"]), ("risk", "vault", []))
        self.assertNotIn("at", finding)
        self.assertIn("进不来", finding["title"])


if __name__ == "__main__":
    unittest.main()
