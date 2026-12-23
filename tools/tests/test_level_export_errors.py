"""Error codes of the level exporter (one counter-example or more each), a mutation test, and modules."""
import copy
import json
from pathlib import Path
import random
import re
import shutil
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import test_level_export as shared  # noqa: E402
from test_level_export import (CJK, MAPS, both, change, command, delp, embedded, find, golden, group, layer, load,  # noqa: E402
                               nodes, resolve, setp, tile)

setUpModule, tearDownModule = shared.setUpModule, shared.tearDownModule


def pointer_of(doc, wanted, at=""):
    if doc is wanted:
        return at
    items = doc.items() if isinstance(doc, dict) else enumerate(doc) if isinstance(doc, list) else ()
    for key, child in items:
        found = pointer_of(child, wanted, "%s/%s" % (at, str(key).replace("~", "~0").replace("/", "~1")))
        if found is not None:
            return found


def order(error):
    return (error.get("room") or "", error.get("object") or "", error.get("tiled_id") or 0,
            error.get("layer_id") or 0, error["code"], error.get("property") or "")


# (label, code, change that returns the node the error is about, expected keys)
def obj(name, tiled_id, **extra):
    return {"room": "intro", "object": "intro." + name, "tiled_id": tiled_id, **extra}


A, B, PAD, EXIT = obj("guard-a", 3), obj("guard-b", 4), obj("pad-1", 2), obj("exit", 5)
ROOM = {"room": "intro"}


def add_layer(m, role, kind, name="多余"):
    extra = {"id": 30, "class": role, "type": kind, "name": name}
    extra.update({"chunks": []} if kind == "tilelayer" else {"objects": []})
    group(m)["layers"].append(extra)
    return extra


def add_top(m, **values):
    m["layers"].append(values)
    return values


def unregistered_tile(m):
    m["tilesets"][0] = embedded()
    m["tilesets"][0]["tiles"][1]["type"] = "lava"
    return layer(m, "terrain")


def move_exit(m):
    node = layer(m, "links")["objects"].pop()
    layer(m, "objects")["objects"].append(node)
    return node


def find_tiled(m, number):
    return next(o for x in group(m)["layers"] for o in x.get("objects", []) if o["id"] == number)


def tiles_as_links(m):
    group(m)["layers"].remove(layer(m, "links"))
    return add_layer(m, "links", "tilelayer")


CASES = [
    ("layers not a list", "malformed", lambda m: change(group(m), layers=5), {}),
    ("x not a number", "malformed", lambda m: change(find(m, "guard-a"), x="8"), {}),
    ("chunk without width", "malformed", lambda m: layer(m, "terrain")["chunks"][0].pop("width") and
     layer(m, "terrain"), {}),
    ("tilesets not a list", "malformed", lambda m: m.update(tilesets={}) or m["tilesets"], {}),
    ("orientation", "map-format", lambda m: change(m, orientation="isometric"), {}),
    ("tile width", "map-format", lambda m: change(m, tilewidth=32), {}),
    ("finite", "map-format", lambda m: change(m, infinite=False), {}),
    ("tileset missing", "tileset", lambda m: change(m["tilesets"][0], source="no.tsj"), {}),
    ("not a tileset", "tileset", lambda m: change(m["tilesets"][0], source="demo.tmj"), {}),
    ("tileset tile size", "tileset", lambda m: m.update(tilesets=[embedded(tilewidth=8)]) or m["tilesets"][0], {}),
    ("image missing", "tileset", lambda m: m.update(tilesets=[embedded(image="no.png")]) or m["tilesets"][0], {}),
    ("image size", "tileset", lambda m: m.update(tilesets=[embedded(imagewidth=80)]) or m["tilesets"][0], {}),
    ("no object id", "missing-property", lambda m: delp(find(m, "pad-1"), "id"),
     {"room": "intro", "tiled_id": 2, "property": "id", "object": None}),
    ("no start", "missing-property", lambda m: delp(m, "start"), {"property": "start", "object": None}),
    ("no level name", "missing-property", lambda m: delp(m, "name"), {"property": "name"}),
    ("no room width", "missing-property", lambda m: delp(group(m), "width"), {**ROOM, "property": "width"}),
    ("object property", "unknown-property", lambda m: setp(find(m, "guard-a"), "speed", 3, "int"),
     {**A, "property": "speed"}),
    ("room property", "unknown-property", lambda m: setp(group(m), "music", "x"), {**ROOM, "property": "music"}),
    ("layer property", "unknown-property", lambda m: setp(layer(m, "terrain"), "speed", 3, "int"),
     {**ROOM, "layer_id": 2, "property": "speed"}),
    ("level property", "unknown-property", lambda m: setp(m, "author", "x"), {"property": "author"}),
    ("cooldown as float", "property-type", lambda m: setp(find(m, "guard-b"), "cooldown", 90.5, "float"),
     {**B, "property": "cooldown"}),
    ("patrol as text", "property-type", lambda m: setp(find(m, "guard-b"), "patrol", "8"),
     {**B, "property": "patrol"}),
    ("fraction in an int", "property-type", lambda m: setp(find(m, "guard-b"), "cooldown", 90.5, "int"),
     {**B, "property": "cooldown"}),
    ("patrol range", "property-value", lambda m: setp(find(m, "guard-b"), "patrol", -8, "float"),
     {**B, "property": "patrol"}),
    ("cooldown range", "property-value", lambda m: setp(find(m, "guard-b"), "cooldown", 601, "int"),
     {**B, "property": "cooldown"}),
    ("style list", "property-value", lambda m: setp(find(m, "exit"), "style", "door"), {**EXIT, "property": "style"}),
    ("id format", "property-value", lambda m: setp(find(m, "guard-a"), "id", "Guard_A"),
     {"room": "intro", "tiled_id": 3, "property": "id", "object": None}),
    ("line break in the level name", "property-value", lambda m: setp(m, "name", "两\n屏"), {"property": "name"}),
    ("line break in an object name", "malformed", lambda m: change(find(m, "guard-a"), name="守\n卫"), {}),
    ("width step", "property-value", lambda m: setp(group(m), "width", 488, "int"), {**ROOM, "property": "width"}),
    ("decor on top", "unknown-layer", lambda m: add_top(m, id=30, name="散", type="objectgroup", objects=[],
                                                       **{"class": "objects"}), {"layer_id": 30, "layer": "散"}),
    ("group not a room", "unknown-layer", lambda m: add_top(m, id=30, name="组", type="group", layers=[],
                                                           **{"class": ""}), {"layer_id": 30}),
    ("unregistered class", "unknown-layer", lambda m: add_layer(m, "decor", "objectgroup"),
     {**ROOM, "layer_id": 30, "layer": "多余"}),
    ("wrong layer type", "unknown-layer", tiles_as_links, {**ROOM, "layer_id": 30}),
    ("two terrain layers", "duplicate-layer", lambda m: add_layer(m, "terrain", "tilelayer"),
     {**ROOM, "layer_id": 30}),
    ("two object layers", "duplicate-layer", lambda m: add_layer(m, "objects", "objectgroup"),
     {**ROOM, "layer_id": 30}),
    ("room offset", "room-offset", lambda m: change(group(m), offsetx=100), ROOM),
    ("layer offset x", "layer-offset", lambda m: change(layer(m, "objects"), offsetx=16), {**ROOM, "layer_id": 3}),
    ("layer offset y", "layer-offset", lambda m: change(layer(m, "terrain"), y=8), {**ROOM, "layer_id": 2}),
    ("base64", "tile-data", lambda m: change(layer(m, "terrain"), encoding="base64", chunks=[
        {"x": 0, "y": 0, "width": 16, "height": 16, "data": "AAAA"}]), {**ROOM, "layer_id": 2}),
    ("short chunk", "tile-data", lambda m: layer(m, "terrain")["chunks"][0]["data"].pop() is None or
     layer(m, "terrain"), {**ROOM, "layer_id": 2}),
    ("gid in no tileset", "unknown-tile", lambda m: tile(m, 0, 0, 999), {**ROOM, "layer_id": 2}),
    ("not terrain", "unknown-tile", unregistered_tile, {**ROOM, "layer_id": 2}),
    ("flipped", "flipped-tile", lambda m: tile(m, 0, 9, 0x80000001), {**ROOM, "layer_id": 2}),
    ("tile right", "tile-outside-room", lambda m: tile(m, 30, 9, 1), {**ROOM, "layer_id": 2}),
    ("tile left", "tile-outside-room", lambda m: tile(m, -1, 9, 1), {**ROOM, "layer_id": 2}),
    ("tile below", "tile-outside-room", lambda m: tile(m, 0, 10, 1), {**ROOM, "layer_id": 2}),
    ("unknown kind", "unknown-kind", lambda m: setp(change(find(m, "guard-a"), type="turret", rotation=45, x=-3.5),
                                                    "speed", 1, "int"), A),
    ("exit among objects", "wrong-layer", move_exit, EXIT),
    ("guard as rectangle", "wrong-shape", lambda m: find(m, "guard-a").pop("point") and
     change(find(m, "guard-a"), width=8, height=8), A),
    ("pad as point", "wrong-shape", lambda m: change(find(m, "pad-1"), point=True), PAD),
    ("template", "wrong-shape", lambda m: change(find(m, "guard-a"), template="guard.tj"), A),
    ("bare template instance", "wrong-shape", lambda m: change(find(m, "guard-a"), template="guard.tj").pop("properties") and
     find_tiled(m, 3), {"room": "intro", "tiled_id": 3, "object": None}),
    ("tile object", "wrong-shape", lambda m: change(find(m, "pad-1"), gid=1), PAD),
    ("ellipse", "wrong-shape", lambda m: change(find(m, "pad-1"), ellipse=True), PAD),
    ("pad height", "wrong-size", lambda m: change(find(m, "pad-1"), height=8), PAD),
    ("narrow pad", "wrong-size", lambda m: change(find(m, "pad-1"), width=8), PAD),
    ("rotated", "rotated", lambda m: change(find(m, "pad-1"), rotation=90), PAD),
    ("half pixel", "not-whole-px", lambda m: change(find(m, "guard-a"), x=168.5), A),
    ("half width", "not-whole-px", lambda m: change(find(m, "pad-1"), width=40.5), PAD),
    ("above", "outside-room", lambda m: change(find(m, "guard-a"), y=-1), A),
    ("right edge", "outside-room", lambda m: change(find(m, "guard-b"), x=480), B),
    ("bottom edge", "outside-room", lambda m: change(find(m, "guard-a"), y=160), A),
    ("pad past edge", "outside-room", lambda m: change(find(m, "pad-1"), x=441), PAD),
    ("target missing", "bad-reference", lambda m: setp(find(m, "exit"), "target", "intro.nowhere"),
     {**EXIT, "property": "target"}),
    ("target is a guard", "bad-reference", lambda m: setp(find(m, "exit"), "target", "intro.guard-a"),
     {**EXIT, "property": "target"}),
    ("target without room", "bad-reference", lambda m: setp(find(m, "exit"), "target", "start"),
     {**EXIT, "property": "target"}),
    ("start missing", "bad-reference", lambda m: setp(m, "start", "intro.nowhere"),
     {"property": "start", "object": None}),
    ("start is a guard", "bad-reference", lambda m: setp(m, "start", "intro.guard-a"), {"property": "start"}),
]
# A missing tileset leaves its tiles without a meaning, and a broken structure may hide what refers into it.
MAY_CASCADE = {"tileset", "malformed", "tile-data", "map-format", "unknown-layer"}


class ErrorTest(unittest.TestCase):
    def errors(self, m, base=None):
        before = json.dumps(m)
        level, errors = shared.validate.check(m, base or shared.REPO / "levels")
        self.assertEqual(json.dumps(m), before, "input modified")
        self.assertIsNone(level) if errors else self.assertIsNotNone(level)
        for error in errors:
            self.assertRegex(error["message"], CJK)
            self.assertIsInstance(error["code"], str)
            self.assertIsInstance(error["pointer"], str)
        self.assertEqual(errors, sorted(errors, key=order))
        return errors

    def test_each_code(self):
        for label, code, edit, expected in CASES:
            with self.subTest(label):
                m = load()
                node = edit(m)
                errors = self.errors(m)
                mine = [e for e in errors if e["code"] == code]
                self.assertTrue(mine, errors)
                if code == "duplicate-layer":
                    self.assertEqual(len(errors), 2, errors)
                    self.assertEqual(sorted([e["layer_id"], *e["others"]] for e in errors),
                                     [[errors[0]["layer_id"], 30], [30, errors[0]["layer_id"]]])
                    mine = [e for e in errors if e.get("layer_id") == 30]
                elif code not in MAY_CASCADE:
                    self.assertEqual(len(errors), 1, errors)
                error = mine[0]
                for key, value in expected.items():
                    self.assertEqual(error.get(key), value, (key, error))
                meant = pointer_of(m, node)
                pointer = error["pointer"]
                found = resolve(m, pointer)
                if code == "map-format":
                    self.assertIn(pointer, ("", "/orientation", "/tilewidth", "/infinite"))
                elif meant == "" and pointer:
                    self.assertTrue(pointer.startswith("/properties"), error)
                else:
                    self.assertTrue(pointer == meant or pointer.startswith(meant + "/"), (meant, error))
                entry = re.search(r"/properties/(\d+)", pointer)
                if entry and "property" in expected:
                    self.assertEqual(resolve(m, pointer[:entry.end()])["name"], expected["property"])
                self.assertIsNotNone(found)
                with self.assertRaises(shared.validate.MapError) as raised:
                    shared.export.export(m, shared.REPO / "levels", "x")
                self.assertEqual(raised.exception.errors, errors)

    def test_schema_version_comes_alone(self):
        for edit in (lambda m: setp(m, "schema_version", 2, "int"), lambda m: delp(m, "schema_version")):
            m = load()
            edit(m)
            find(m, "guard-a").update(rotation=1, type="turret")
            change(m, orientation="isometric", tilesets=[{"firstgid": 1, "source": "no.tsj"}])
            setp(m, "start", "intro.nowhere")
            self.assertEqual([e["code"] for e in self.errors(m)], ["schema-version"])

    def test_context_of_an_object_error(self):
        m = load()
        find(m, "guard-a")["rotation"] = 90
        error = self.errors(m)[0]
        self.assertEqual((error["canvas"], error["layer_id"], error["layer"]), ([264, 208], 3, "对象"))

    def test_an_int_is_a_float(self):
        m = load()
        setp(find(m, "guard-b"), "patrol", 8, "int")
        self.assertEqual(both(m)[0], golden("level_demo")[0])

    def test_a_reference_says_whether_there_is_anything_to_name(self):
        def messages(m):
            return [e["message"] for e in self.errors(m) if e["code"] == "bad-reference"]

        m = load()
        setp(find(m, "exit"), "target", "intro.nowhere")
        self.assertEqual(messages(m), ["通往 target 要填某个出生点的完整编号，写成“房间.对象”，现在的“intro.nowhere”不存在或不是出生点。"])
        layer(m, "objects")["objects"].remove(find(m, "start"))
        found = messages(m)
        self.assertIn("通往 target 指向的“intro.nowhere”不能用，地图里还没有出生点，先摆一个。", found)
        self.assertEqual([text for text in found if "完整编号" in text], [])

    def test_broken_target_is_not_a_bad_reference(self):
        m = load()
        find(m, "start")["rotation"] = 90
        setp(find(m, "exit"), "target", "intro.start")
        self.assertEqual([(e["code"], e["object"]) for e in self.errors(m)], [("rotated", "intro.start")])

    def test_a_hidden_target_is_not_a_bad_reference(self):
        m = load()
        layer(m, "objects")["class"] = ""  # holds the start
        self.assertEqual([e["code"] for e in self.errors(m)], ["unknown-layer"])

    def test_duplicate_ids(self):
        m = load()
        setp(find(m, "guard-b"), "id", "guard-a")
        errors = self.errors(m)
        self.assertEqual([(e["code"], e["object"], e["tiled_id"], e["others"]) for e in errors],
                         [("duplicate-id", "intro.guard-a", 3, [4]), ("duplicate-id", "intro.guard-a", 4, [3])])
        self.assertEqual([resolve(m, e["pointer"].split("/properties")[0])["id"] for e in errors], [3, 4])
        m = load()
        twin = {**copy.deepcopy(group(m)), "id": 40, "layers": []}
        m["layers"].append(twin)
        errors = [e for e in self.errors(m) if e["code"] == "duplicate-id"]
        self.assertEqual([(e["room"], e["layer_id"], e["others"]) for e in errors],
                         [("intro", 1, [40]), ("intro", 40, [1])])
        self.assertEqual([resolve(m, e["pointer"].split("/properties")[0])["id"] for e in errors], [1, 40])

    def test_many_tiles_outside(self):
        m = load()
        for column in range(30, 32):
            for row in range(6):
                tile(m, column, row, 1)
        errors = self.errors(m)
        self.assertEqual([(e["code"], e["count"], len(e["cells"])) for e in errors], [("tile-outside-room", 12, 10)])
        self.assertTrue(all(c in (30, 31) and 0 <= r < 6 for c, r in errors[0]["cells"]))

    def test_all_at_once_in_a_stable_order(self):
        m = load(MAPS[1][0])
        base = shared.FIXTURES
        setp(find(m, "guard-z"), "patrol", 0, "float")
        find(m, "ledge").update(height=8, rotation=2)
        setp(find(m, "exit"), "target", "cellar.pad")
        setp(find(m, "guard-a2", 1), "id", "pad")
        group(m, 1)["offsetx"] = 40
        tile(m, -1, 0, 1)
        setp(m, "extra", 1, "int")
        expected = sorted(["unknown-property", "property-value", "wrong-size", "rotated", "bad-reference",
                           "duplicate-id", "duplicate-id", "room-offset", "tile-outside-room"])

        def strip(errors):
            return [{k: sorted(v) if k == "others" else v for k, v in e.items() if k != "pointer"} for e in errors]
        first = self.errors(m, base)
        self.assertEqual(sorted(e["code"] for e in first), expected)
        for node in list(nodes(m)):
            if isinstance(node, dict):
                for key in ("layers", "objects", "chunks", "properties"):
                    if key in node:
                        node[key].reverse()
        self.assertEqual(strip(self.errors(m, base)), strip(first))

    def test_finite_map_is_one_error(self):
        m = load()
        m["infinite"] = False
        terrain = layer(m, "terrain")
        terrain.update(data=[0] * 300, width=30, height=10)
        del terrain["chunks"]
        self.assertEqual([e["code"] for e in self.errors(m)], ["map-format"])

    def test_unreadable(self):
        self.assertEqual([e["code"] for e in self.errors([])], ["unreadable"])
        with tempfile.TemporaryDirectory() as folder:
            for name, content in (("cut.tmj", b"{"), ("latin.tmj", b'{"a": "\xff"}'), ("list.tmj", b"[1]"),
                                  ("none.tmj", None)):
                if content is not None:
                    Path(folder, name).write_bytes(content)
                for script in ("export.py", "validate.py"):
                    run = command(script, name, "--json", cwd=folder)
                    self.assertEqual(run.returncode, 1, (script, name, run.stderr))
                    result = json.loads(run.stdout)
                    errors = result.get("errors") or result["maps"][0]["errors"]
                    self.assertEqual([e["code"] for e in errors], ["unreadable"], (script, name))
                    self.assertIn("pointer", errors[0])

    def test_mutations(self):
        junk = [None, True, False, -1, 0, 1, 7.5, 16, 10 ** 30, 1e308, float("nan"), float("inf"), "", "x",
                "8", "../", "\x00", "group", "solid", [], {}, [[]], [None], {"a": 1}, 0x80000001]
        originals, base = [load(MAPS[1][0]), load()], [shared.FIXTURES, shared.REPO / "levels"]
        randomness = random.Random(2002)
        for number in range(800):
            m = copy.deepcopy(originals[number % 2])
            for _ in range(randomness.randint(1, 3)):
                node = m
                while True:
                    keys = list(node) if isinstance(node, dict) else range(len(node))
                    key = randomness.choice(list(keys))
                    if isinstance(node[key], (dict, list)) and node[key] and randomness.random() < 0.8:
                        node = node[key]
                    else:
                        break
                if randomness.random() < 0.3:
                    del node[key]
                else:
                    node[key] = copy.deepcopy(randomness.choice(junk))
                if not m:
                    break
            with self.subTest(number=number):
                self.errors(m, base[number % 2])


class ModuleTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.repo = Path(temp.name).resolve()
        shutil.copytree(shared.REPO / "tools/level", self.repo / "tools/level", ignore=shutil.ignore_patterns("__pycache__"))
        shutil.copytree(shared.REPO / "levels", self.repo / "levels")
        (self.repo / "tools/level/modules").mkdir()

    def module(self, **tables):
        data = {"catalog": 1, "module": "extra", "owner": "TEST", **tables}
        (self.repo / "tools/level/modules/extra.json").write_text(json.dumps(data), encoding="utf-8")

    def export(self, m):
        out = self.repo / "out.json"
        run = command("export.py", "-", "--base", self.repo / "levels", "-o", out, "--json",
                      repo=self.repo, stdin=json.dumps(m).encode())
        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
        return json.loads(out.read_bytes())

    def test_new_types_add_only_the_default(self):
        self.module(
            terrain={"spikes": {"label": "尖刺", "edit": "any", "cell": "^", "runtime": "x.gd"}},
            kinds={"crate": {"label": "箱子", "layer": "objects", "shape": "point", "anchor": "feet", "edit": "any",
                             "preview": {}, "runtime": {"source": "x.gd", "offset": [0, 0]}, "properties": {}}},
            extend={"guard": {"facing": {"label": "朝向", "type": "string", "values": ["left", "right"],
                                         "default": "left", "edit": "any"}}})
        expected = json.loads(golden("level_demo")[0])
        for item in expected["rooms"][0]["objects"]:
            if item["kind"] == "guard":
                item["properties"]["facing"] = "left"
        found = self.export(load())
        self.assertEqual(found, expected)
        self.assertEqual(list(found["rooms"][0]["objects"][1]["properties"]),
                         ["cooldown", "facing", "patrol", "template"])
        # a second terrain kind stays apart from the first and sorts by y, x, kind
        m = load()
        m["tilesets"].append({**embedded(firstgid=100), "tilecount": 8, "tiles": [{"id": 0, "type": "spikes"}]})
        tile(m, 0, 8, 100)
        tile(m, 17, 5, 100)
        self.assertEqual([(t["kind"], t["rect"]) for t in self.export(m)["rooms"][0]["terrain"]],
                         [("spikes", [272, 80, 16, 16]), ("solid", [288, 80, 192, 64]),
                          ("spikes", [0, 128, 16, 16]), ("solid", [0, 144, 480, 16])])

    def test_broken_registry(self):
        self.module(terrain={"solid": {"label": "重名", "edit": "any", "runtime": "x.gd"}})
        for script in ("export.py", "validate.py"):
            run = command(script, self.repo / "levels/demo.tmj", "--json", repo=self.repo)
            self.assertEqual(run.returncode, 1, run.stdout + run.stderr)
            result = json.loads(run.stdout)
            errors = result.get("errors") or result["maps"][0]["errors"]
            self.assertEqual({e["code"] for e in errors}, {"catalog"})
            self.assertTrue(all(CJK.search(e["message"]) and "pointer" in e for e in errors))
        self.assertFalse((self.repo / "build").exists())


if __name__ == "__main__":
    unittest.main()
