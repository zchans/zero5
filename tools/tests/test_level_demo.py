"""levels/demo.tmj against hand-computed values. The reader here is deliberately separate from the exporter."""
import copy
import json
from pathlib import Path
import struct
import sys
from tempfile import TemporaryDirectory
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/level"))
import catalog  # noqa: E402

MAP = ROOT / "levels/demo.tmj"
EXPECTED = json.loads((Path(__file__).parent / "fixtures/level_demo_expected.json").read_text(encoding="utf-8"))

# Later modules must not change what this map means, so they are left out.
CATALOG = catalog.load(with_modules=False)
KINDS = CATALOG["kinds"]
SHARED = CATALOG["properties"]  # what rooms and objects have in common: the id
TILED = {"float": ("float", "int")}  # property types as Tiled writes them, where they differ


def properties(node, specs, where, problems):
    """Custom properties that are registered and have a valid value."""
    found = {}
    for entry in node.get("properties", []):
        name, value = entry["name"], entry.get("value")
        spec = specs.get(name)
        if spec is None:
            problems.add(("unknown property", where))
        elif entry.get("type", "string") not in TILED.get(spec["type"], (spec["type"],)):
            problems.add(("property type", where))
        elif catalog.problem(spec, value):
            problems.add(("property value", where))
        else:
            found[name] = value
    for name, spec in specs.items():
        if spec.get("required") and name not in found:
            problems.add(("missing " + name, where))
    return found


def tileset_types(level, base, problems):
    """gid -> terrain kind."""
    types = {}
    for ref in level.get("tilesets", []):
        where = ref.get("source", ref.get("name", "?"))
        try:
            tileset = json.loads((base / ref["source"]).read_text(encoding="utf-8"))
            image = (base / ref["source"]).parent / tileset["image"]
            png = image.read_bytes()[:24]
        except (KeyError, OSError, ValueError):
            problems.add(("tileset missing", where))
            continue
        width, height = struct.unpack(">II", png[16:24]) if png[:8] == b"\x89PNG\r\n\x1a\n" else (0, 0)
        margin, gap = tileset.get("margin", 0), tileset.get("spacing", 0)
        columns, count = tileset.get("columns", 0), tileset.get("tilecount", 0)
        rows = -(-count // columns) if columns else 0
        if ((tileset.get("tilewidth"), tileset.get("tileheight")) != (16, 16)
                or (width, height) != (tileset.get("imagewidth"), tileset.get("imageheight"))
                or (width, height) != tuple(2 * margin + n * 16 + (n - 1) * gap for n in (columns, rows))):
            problems.add(("tileset size", where))
        for tile in tileset.get("tiles", []):
            types[ref.get("firstgid", 1) + tile["id"]] = tile.get("type", tile.get("class", ""))
    return types


def read_object(node, layer, room, problems):
    kind, where = node.get("type", ""), "%s.object#%s" % (room["id"], node.get("id"))
    ids = [p.get("value") for p in node.get("properties", []) if p["name"] == "id"]
    if ids:
        where = "%s.%s" % (room["id"], ids[0])
    if kind not in KINDS:
        problems.add(("unknown kind", where))
        return None
    spec = KINDS[kind]
    written = properties(node, {**SHARED, **spec["properties"]}, where, problems)
    if spec["layer"] != layer:
        problems.add(("wrong layer", where))
    if node.get("rotation", 0):
        problems.add(("rotation", where))
    other = any(node.get(k) for k in ("ellipse", "polygon", "polyline", "gid", "text", "template", "capsule"))
    if spec["shape"] == "point" and (other or not node.get("point")):
        problems.add(("not a point", where))
    if spec["shape"] == "rectangle" and (other or node.get("point") or node.get("width", 0) <= 0):
        problems.add(("not a rectangle", where))
    if node.get("height", 0) != spec.get("height", node.get("height", 0)):
        problems.add(("height", where))
    if node.get("width", 0) < spec.get("min_width", 0):
        problems.add(("width", where))
    x, y, width, height = (node.get(k, 0) for k in ("x", "y", "width", "height"))
    if any(v % 1 for v in (x, y, width, height)):
        problems.add(("not whole px", where))
    # A point needs a pixel of the room to its right and below it.
    if not (0 <= x <= room["size_px"][0] - max(width, 1) and 0 <= y <= room["size_px"][1] - max(height, 1)):
        problems.add(("outside room", where))
    values = {k: written.get(k, v.get("default")) for k, v in spec["properties"].items()}
    item = {"id": where, "kind": kind, "name": node.get("name", ""), "room": [x, y],
            "canvas": [x + room["offset"][0], y + room["offset"][1]],
            "properties": values,
            "defaults": sorted(k for k, v in spec["properties"].items() if values[k] == v.get("default"))}
    dx, dy = spec["runtime"]["offset"]
    if spec["shape"] == "rectangle":
        item["size"] = [width, height]
        item["runtime"] = {"node_centre": [x + width / 2 + dx, y + dy], "pad": [x + width / 2, y, width]}
    else:
        item["runtime"] = {"foot": [x, y]}
        if [dx, dy] != [0, 0]:
            item["runtime"]["node_centre"] = [x + dx, y + dy]
    return item


def read_room(group, types, problems):
    label = group.get("name", "?")
    values = properties(group, {**SHARED, **CATALOG["room"]["properties"]}, label, problems)
    room = {"id": values.get("id", ""), "name": label, "offset": [group.get("offsetx", 0), group.get("offsety", 0)],
            "size_px": [values.get("width", 0), values.get("height", 0)],
            "layer_names": {}, "cells": set(), "objects": []}
    where = room["id"] or label
    if any(v % 16 for v in room["offset"]):
        problems.add(("room offset", where))
    for layer in group.get("layers", []):
        role, inner = layer.get("class", ""), "%s/%s" % (where, layer.get("name", "?"))
        if CATALOG["layers"].get(role, {}).get("type") != layer.get("type") or role in room["layer_names"]:
            problems.add(("unknown layer", inner))
            continue
        room["layer_names"][role] = layer.get("name", "")
        properties(layer, {}, inner, problems)
        if any(layer.get(k, 0) for k in ("offsetx", "offsety", "x", "y")):
            problems.add(("layer offset", inner))
        for node in layer.get("objects", []):
            item = read_object(node, role, room, problems)
            if item:
                room["objects"].append(item)
        if layer.get("encoding", "csv") != "csv" or "data" in layer:
            problems.add(("tile data", inner))
            continue
        for chunk in layer.get("chunks", []):
            for index, gid in enumerate(chunk["data"]):
                if not gid:
                    continue
                column, row = chunk["x"] + index % chunk["width"], chunk["y"] + index // chunk["width"]
                if gid >> 28:
                    problems.add(("rotation", inner))
                if types.get(gid & 0x0FFFFFFF) not in CATALOG["terrain"]:
                    problems.add(("tile type", inner))
                if not (0 <= column * 16 < room["size_px"][0] and 0 <= row * 16 < room["size_px"][1]):
                    problems.add(("tile outside room", inner))
                room["cells"].add((column, row))
    room["objects"].sort(key=lambda item: item["id"])
    return room


def read(level, base):
    """(level values and rooms by id, set of (rule, object or layer))."""
    problems = set()
    head = properties(level, CATALOG["level"]["properties"], "map", problems)
    if head.get("schema_version") not in CATALOG["schema_versions"]:
        problems.add(("map version", "map"))
    if [level.get(k) for k in ("orientation", "tilewidth", "tileheight", "infinite")] != ["orthogonal", 16, 16, True]:
        problems.add(("map format", "map"))
    types, rooms, seen = tileset_types(level, base, problems), {}, set()
    for group in level.get("layers", []):
        if group.get("type") != "group" or group.get("class") != CATALOG["room"]["class"]:
            problems.add(("unknown layer", group.get("name", "?")))
            continue
        room = read_room(group, types, problems)
        if room["id"] in rooms:
            problems.add(("duplicate id", room["id"]))
        rooms[room["id"]] = room
        for item in room["objects"]:
            if item["id"] in seen:
                problems.add(("duplicate id", item["id"]))
            seen.add(item["id"])
    objects = [item for room in rooms.values() for item in room["objects"]]
    starts = {item["id"] for item in objects if item["kind"] == "player_start"}
    if head.get("start") not in starts:
        problems.add(("start", "map"))
    for item in objects:
        if item["properties"].get("target") and item["properties"]["target"] not in starts:
            problems.add(("exit target", item["id"]))
    return {"level": head, "rooms": rooms}, problems


def runs(cells):
    found = []
    for column, row in sorted(cells, key=lambda c: (c[1], c[0])):
        if found and found[-1][0] == row and found[-1][2] == column - 1:
            found[-1][2] = column
        else:
            found.append([row, column, column])
    return found


def rectangles(found, offset):
    """Runs with the same columns in consecutive rows become one rectangle, in px."""
    merged = []
    for row, first, last in found:
        for part in merged:
            if part[:2] == [first, last] and part[3] == row - 1:
                part[3] = row
                break
        else:
            merged.append([first, last, row, row])
    return [[a * 16 + offset[0], top * 16 + offset[1], (b - a + 1) * 16, (low - top + 1) * 16]
            for a, b, top, low in merged]


class LevelDemoTest(unittest.TestCase):
    def setUp(self):
        self.source = json.loads(MAP.read_text(encoding="utf-8"))

    def room(self, level=None):
        data, problems = read(level or self.source, MAP.parent)
        self.assertEqual(problems, set())
        self.assertEqual(list(data["rooms"]), ["intro"])
        return data["rooms"]["intro"]

    def test_level_and_room(self):
        self.assertEqual(read(self.source, MAP.parent)[0]["level"], EXPECTED["level"])
        room, expected = self.room(), EXPECTED["room"]
        for key in ("id", "name", "offset", "size_px"):
            self.assertEqual(room[key], expected[key], key)
        self.assertEqual([v // 16 for v in room["size_px"]], expected["size_cells"])
        self.assertEqual([room["size_px"][0] // 240, room["size_px"][1] // 160], expected["screens"])
        self.assertEqual(room["layer_names"], EXPECTED["layer_names"])

    def test_terrain(self):
        room, expected = self.room(), EXPECTED["terrain"]
        found = runs(room["cells"])
        self.assertEqual(found, expected["runs"])
        self.assertEqual(len(room["cells"]), expected["solid_cells"])
        self.assertEqual(rectangles(found, [0, 0]), expected["rects_room"])
        self.assertEqual(rectangles(found, room["offset"]), expected["rects_canvas"])
        columns, rows = EXPECTED["room"]["size_cells"]
        self.assertEqual(["".join("#" if (c, r) in room["cells"] else "." for c in range(columns))
                          for r in range(rows)], EXPECTED["cells"])

    def test_objects(self):
        found = self.room()["objects"]
        self.assertEqual([o["id"] for o in found], [o["id"] for o in EXPECTED["objects"]])
        for item, expected in zip(found, EXPECTED["objects"]):
            with self.subTest(item["id"]):
                self.assertEqual(item, expected)

    def test_moving_the_room_changes_canvas_only(self):
        moved, expected = copy.deepcopy(self.source), EXPECTED["moved_room"]
        moved["layers"][0]["offsetx"], moved["layers"][0]["offsety"] = expected["offset"]
        before, after = self.room(), self.room(moved)
        self.assertEqual({o["id"]: o["canvas"] for o in after["objects"]}, expected["canvas"])
        self.assertEqual(rectangles(runs(after["cells"]), after["offset"]), expected["rects_canvas"])
        for room in (before, after):
            del room["offset"]
            for item in room["objects"]:
                del item["canvas"]
        self.assertEqual(before, after)

    def test_order_does_not_matter(self):
        shuffled = copy.deepcopy(self.source)
        layers = shuffled["layers"][0]["layers"]
        layers.reverse()
        for layer in layers:
            layer.get("objects", []).reverse()
            layer.get("chunks", []).reverse()
        self.assertEqual(read(shuffled, MAP.parent), read(self.source, MAP.parent))

    def test_hiding_does_not_matter(self):
        hidden = copy.deepcopy(self.source)
        for node in (group(hidden), layer(hidden, "terrain"), layer(hidden, "objects"), find(hidden, "guard-a")):
            node["visible"] = False
        self.assertEqual(read(hidden, MAP.parent), read(self.source, MAP.parent))

    def test_odd_pad_keeps_the_half_pixel(self):
        changed, expected = copy.deepcopy(self.source), EXPECTED["odd_pad"]
        find(changed, "pad-1")["width"] = expected["size"][0]
        item = {o["id"]: o for o in self.room(changed)["objects"]}[expected["id"]]
        self.assertEqual({k: item[k] for k in expected}, expected)

    def test_each_rule_has_a_counter_example(self):
        for label, rule, where, change in COUNTER_EXAMPLES:
            with self.subTest(label):
                changed = copy.deepcopy(self.source)
                change(changed)
                self.assertIn((rule, where), read(changed, MAP.parent)[1])

    def test_tileset_image_must_exist_and_agree(self):
        name = self.source["tilesets"][0]["source"]
        tileset = json.loads((MAP.parent / name).read_text(encoding="utf-8"))
        image = (MAP.parent / name).parent / tileset["image"]
        for rule, change in (("tileset size", {"imagewidth": tileset["imagewidth"] + 16}),
                             ("tileset missing", {"image": "no.png"})):
            with self.subTest(rule), TemporaryDirectory() as folder:
                Path(folder, tileset["image"]).write_bytes(image.read_bytes())
                Path(folder, name).write_text(json.dumps(dict(tileset, **change)), encoding="utf-8")
                self.assertIn((rule, name), read(self.source, Path(folder))[1])


def group(level):
    return level["layers"][0]


def layer(level, role):
    return next(x for x in group(level)["layers"] if x["class"] == role)


def find(level, name):
    return next(o for x in group(level)["layers"] for o in x.get("objects", [])
                if any(p["name"] == "id" and p["value"] == name for p in o.get("properties", [])))


def set_property(node, name, value, kind="string"):
    entries = node.setdefault("properties", [])
    entries[:] = [p for p in entries if p["name"] != name] + [{"name": name, "type": kind, "value": value}]


def put_tile(level, column, row, gid):
    layer(level, "terrain")["chunks"].append({"x": column, "y": row, "width": 1, "height": 1, "data": [gid]})


TERRAIN, OBJECTS = "intro/地形", "intro/对象"
COUNTER_EXAMPLES = [
    ("same object id", "duplicate id", "intro.guard-a", lambda m: set_property(find(m, "guard-b"), "id", "guard-a")),
    ("same room id", "duplicate id", "intro", lambda m: m["layers"].append(copy.deepcopy(group(m)))),
    ("upper case id", "property value", "intro.Guard_A", lambda m: set_property(find(m, "guard-a"), "id", "Guard_A")),
    ("room offset", "room offset", "intro", lambda m: group(m).update(offsetx=100)),
    ("layer offset", "layer offset", OBJECTS, lambda m: layer(m, "objects").update(offsetx=16)),
    ("rotated object", "rotation", "intro.pad-1", lambda m: find(m, "pad-1").update(rotation=90)),
    ("flipped tile", "rotation", TERRAIN, lambda m: put_tile(m, 0, 9, 0x80000001)),
    ("unknown kind", "unknown kind", "intro.guard-a", lambda m: find(m, "guard-a").update(type="turret")),
    ("unknown layer", "unknown layer", "intro/装饰", lambda m: group(m)["layers"].append(
        {"class": "decor", "name": "装饰", "type": "objectgroup", "objects": []})),
    ("kind in wrong layer", "wrong layer", "intro.exit",
     lambda m: layer(m, "objects")["objects"].append(copy.deepcopy(find(m, "exit")))),
    ("unknown property", "unknown property", "intro.guard-a",
     lambda m: set_property(find(m, "guard-a"), "speed", 3, "int")),
    ("cooldown as float", "property type", "intro.guard-b",
     lambda m: set_property(find(m, "guard-b"), "cooldown", 90.5, "float")),
    ("patrol as text", "property type", "intro.guard-b", lambda m: set_property(find(m, "guard-b"), "patrol", "8")),
    ("negative patrol", "property value", "intro.guard-b",
     lambda m: set_property(find(m, "guard-b"), "patrol", -8, "int")),
    ("no id", "missing id", "intro.object#2", lambda m: find(m, "pad-1").update(id=2, properties=[])),
    ("unknown style", "property value", "intro.exit", lambda m: set_property(find(m, "exit"), "style", "door")),
    ("guard as rectangle", "not a point", "intro.guard-a", lambda m: find(m, "guard-a").pop("point")),
    ("pad as point", "not a rectangle", "intro.pad-1", lambda m: find(m, "pad-1").update(point=True)),
    ("narrow pad", "width", "intro.pad-1", lambda m: find(m, "pad-1").update(width=8)),
    ("pad past the edge", "outside room", "intro.pad-1", lambda m: find(m, "pad-1").update(x=450)),
    ("guard above the room", "outside room", "intro.guard-a", lambda m: find(m, "guard-a").update(y=-1)),
    ("guard at the right edge", "outside room", "intro.guard-b", lambda m: find(m, "guard-b").update(x=480)),
    ("guard at the bottom edge", "outside room", "intro.guard-a", lambda m: find(m, "guard-a").update(y=160)),
    ("pad height", "height", "intro.pad-1", lambda m: find(m, "pad-1").update(height=8)),
    ("unknown tile", "tile type", TERRAIN, lambda m: put_tile(m, 0, 0, 999)),
    ("tile right of room", "tile outside room", TERRAIN, lambda m: put_tile(m, 30, 9, 1)),
    ("tile left of room", "tile outside room", TERRAIN, lambda m: put_tile(m, -1, 9, 1)),
    ("no tileset", "tileset missing", "no.tsj", lambda m: m["tilesets"][0].update(source="no.tsj")),
    ("other first gid", "tile type", TERRAIN, lambda m: m["tilesets"][0].update(firstgid=200)),
    ("compressed tiles", "tile data", TERRAIN, lambda m: layer(m, "terrain").update(encoding="base64")),
    ("layer outside a room", "unknown layer", "散图层", lambda m: m["layers"].append(
        {"class": "objects", "name": "散图层", "type": "objectgroup", "objects": []})),
    ("second terrain layer", "unknown layer", TERRAIN,
     lambda m: group(m)["layers"].append(copy.deepcopy(layer(m, "terrain")))),
    ("Tiled template", "not a point", "intro.guard-a", lambda m: find(m, "guard-a").update(template="guard.tj")),
    ("half a pixel", "not whole px", "intro.guard-a", lambda m: find(m, "guard-a").update(x=168.5)),
    ("no start", "missing start", "map",
     lambda m: m.update(properties=[p for p in m["properties"] if p["name"] != "start"])),
    ("start is a guard", "start", "map", lambda m: set_property(m, "start", "intro.guard-a")),
    ("unknown version", "map version", "map", lambda m: set_property(m, "schema_version", 2, "int")),
    ("finite map", "map format", "map", lambda m: m.update(infinite=False)),
    ("room width", "property value", "起步场", lambda m: set_property(group(m), "width", 488, "int")),
    ("missing target", "exit target", "intro.exit",
     lambda m: set_property(find(m, "exit"), "target", "intro.nowhere")),
    ("target is a guard", "exit target", "intro.exit",
     lambda m: set_property(find(m, "exit"), "target", "intro.guard-a")),
]


if __name__ == "__main__":
    unittest.main()
