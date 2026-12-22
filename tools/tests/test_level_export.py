"""Black-box tests of the level exporter: golden files, equivalent maps, error codes, commands.

Everything runs in a temporary copy of tools/level (without modules), levels and fixtures,
so later modules do not change the golden files and nothing is written into the repository."""
import copy
import importlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
CJK = re.compile("[\u4e00-\u9fff]")


def setUpModule():
    global TEMP, REPO, FIXTURES, validate, export
    TEMP = tempfile.TemporaryDirectory()
    REPO = Path(TEMP.name, "repo").resolve()
    shutil.copytree(ROOT / "tools/level", REPO / "tools/level",
                    ignore=shutil.ignore_patterns("modules", "__pycache__"))
    shutil.copytree(ROOT / "levels", REPO / "levels")
    shutil.copytree(ROOT / "tools/tests/fixtures", REPO / "tools/tests/fixtures")
    FIXTURES = REPO / "tools/tests/fixtures"
    # Import the copy, without disturbing what other test files have imported.
    names = ("catalog", "validate", "export")
    saved = {n: sys.modules.pop(n) for n in names if n in sys.modules}
    sys.path.insert(0, str(REPO / "tools/level"))
    try:
        validate, export = (importlib.import_module(n) for n in ("validate", "export"))
    finally:
        sys.path.remove(str(REPO / "tools/level"))
        for n in names:
            sys.modules.pop(n, None)
        sys.modules.update(saved)


def tearDownModule():
    TEMP.cleanup()


# (map in the repository, its golden files)
MAPS = [("levels/demo.tmj", "level_demo"), ("tools/tests/fixtures/level_two_rooms.tmj", "level_two_rooms")]


def load(path=MAPS[0][0]):
    return json.loads((REPO / path).read_text(encoding="utf-8"))


def golden(stem):
    return tuple((FIXTURES / (stem + ext)).read_bytes() for ext in (".json", ".index.json"))


def both(data, base=None, source="levels/demo.tmj"):
    return tuple(t.encode() for t in export.export(data, base or REPO / "levels", source))


def command(script, *args, cwd=None, stdin=None, repo=None):
    path = (repo or REPO) / "tools/level" / script
    return subprocess.run([sys.executable, "-B", str(path), *map(str, args)], cwd=cwd or repo or REPO,
                          input=stdin, capture_output=True, timeout=60)


# ---- helpers that edit a map -------------------------------------------------------------------
def group(m, n=0):
    return m["layers"][n]


def layer(m, role, n=0):
    return next(x for x in group(m, n)["layers"] if x.get("class") == role)


def find(m, name, n=0):
    return next(o for x in group(m, n)["layers"] for o in x.get("objects", [])
                if any(p["name"] == "id" and p["value"] == name for p in o.get("properties", [])))


def setp(node, name, value, kind="string"):
    entries = node.setdefault("properties", [])
    entries[:] = [p for p in entries if p["name"] != name] + [{"name": name, "type": kind, "value": value}]
    return node


def delp(node, name):
    node["properties"] = [p for p in node["properties"] if p["name"] != name]
    return node


def tile(m, column, row, gid):
    chunks = layer(m, "terrain")["chunks"]
    x, y = column // 16 * 16, row // 16 * 16
    chunk = next((c for c in chunks if (c["x"], c["y"]) == (x, y)), None)
    if chunk is None:
        chunk = {"x": x, "y": y, "width": 16, "height": 16, "data": [0] * 256}
        chunks.append(chunk)
    chunk["data"][(row - y) * 16 + column - x] = gid
    return layer(m, "terrain")


def change(node, **values):
    node.update(values)
    return node


def nodes(value):
    yield value
    for child in value.values() if isinstance(value, dict) else value if isinstance(value, list) else ():
        yield from nodes(child)


def resolve(doc, pointer):
    for part in pointer.split("/")[1:]:
        part = part.replace("~1", "/").replace("~0", "~")
        doc = doc[int(part)] if isinstance(doc, list) else doc[part]
    return doc


class GoldenTest(unittest.TestCase):
    def test_api(self):
        for path, stem in MAPS:
            data = load(path)
            before = copy.deepcopy(data)
            for attempt in (data, data, json.loads(json.dumps(data))):
                level, errors = validate.check(attempt, (REPO / path).parent)
                self.assertEqual(errors, [], path)
                self.assertEqual(getattr(level, "data", level), json.loads(golden(stem)[0]), path)
                self.assertEqual(both(attempt, (REPO / path).parent, path), golden(stem), path)
            self.assertEqual(data, before)

    def test_commands(self):
        with tempfile.TemporaryDirectory() as folder:
            out = Path(folder, "out.json")
            for path, stem in MAPS:
                for cwd, arg in ((REPO, path), (REPO, path), (folder, REPO / path),
                                 ((REPO / path).parent, Path(path).name)):
                    run = command("export.py", arg, "-o", out, "--json", cwd=cwd)
                    self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
                    index = Path(folder, "out.index.json")
                    self.assertEqual((out.read_bytes(), index.read_bytes()), golden(stem), (path, cwd))
                    result = json.loads(run.stdout)
                    self.assertEqual(sorted(result), ["digest", "index", "level", "ok", "output", "source"])
                    self.assertEqual((result["ok"], result["source"], result["level"], result["digest"]),
                                     (True, path, json.loads(golden(stem)[0])["id"],
                                      json.loads(golden(stem)[1])["digest"]))
                    for key, expected in (("output", out), ("index", index)):
                        given = Path(result[key])
                        self.assertIn(expected.resolve(), [(Path(b) / given).resolve() for b in (cwd, REPO)])

    def test_stdin(self):
        path, stem = MAPS[1]
        snapshot = json.dumps(load(path)).encode()
        base = (REPO / path).parent
        with tempfile.TemporaryDirectory() as folder:
            out = Path(folder, "s.json")
            for args, cwd, source in ((["--base", base, "--name", path], folder, path),
                                      (["--base", base], folder, "stdin"), ([], base, "stdin")):
                run = command("export.py", "-", *args, "-o", out, "--json", cwd=cwd, stdin=snapshot)
                self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
                self.assertEqual(json.loads(run.stdout)["source"], source)
                self.assertEqual(out.read_bytes(), golden(stem)[0])
                index = json.loads(Path(folder, "s.index.json").read_bytes())
                self.assertEqual(index, {**json.loads(golden(stem)[1]), "source": source})

    def test_default_output(self):
        self.addCleanup(shutil.rmtree, REPO / "build", True)
        for path, stem in MAPS:
            run = command("export.py", REPO / path, cwd=TEMP.name)
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
            self.assertRegex((run.stdout + run.stderr).decode(), CJK)
            name = json.loads(golden(stem)[0])["id"]
            self.assertEqual(tuple((REPO / "build/levels" / (name + ext)).read_bytes()
                                   for ext in (".json", ".index.json")), golden(stem))

    def test_validate_command(self):
        bad = load()
        find(bad, "guard-a")["rotation"] = 1
        with tempfile.TemporaryDirectory() as folder:
            broken = Path(folder, "broken.tmj")
            broken.write_text(json.dumps(change(bad, tilesets=[embedded()])), encoding="utf-8")
            shutil.copy(REPO / "levels/greybox.png", folder)
            run = command("validate.py", MAPS[0][0], MAPS[1][0], "--json")
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
            result = json.loads(run.stdout)
            self.assertEqual(result, {"ok": True, "maps": [
                {"ok": True, "source": path, "level": json.loads(golden(stem)[0])["id"],
                 "digest": json.loads(golden(stem)[1])["digest"]} for path, stem in MAPS]})
            run = command("validate.py", broken, MAPS[0][0], "--json")
            self.assertEqual(run.returncode, 1)
            result = json.loads(run.stdout)
            self.assertEqual((result["ok"], [m["ok"] for m in result["maps"]]), (False, [False, True]))
            self.assertEqual(sorted(result["maps"][0]), ["errors", "ok", "source"])
            self.assertEqual(result["maps"][0]["source"], "broken.tmj")
            self.assertEqual([e["code"] for e in result["maps"][0]["errors"]], ["rotated"])
            run = command("validate.py", broken)
            self.assertEqual(run.returncode, 1)
            self.assertRegex(run.stderr.decode(), CJK)
        self.assertFalse((REPO / "build").exists())


def embedded(**extra):
    tileset = json.loads((REPO / "levels/greybox.tsj").read_text(encoding="utf-8"))
    return {**tileset, "firstgid": 1, **extra}


class EquivalenceTest(unittest.TestCase):
    path, stem = MAPS[1]

    def same(self, m, base=None, drop=(), source=None):
        """The level is byte identical; the index too, except for the keys in drop."""
        level, index = both(m, base or (REPO / self.path).parent, source or self.path)
        self.assertEqual(level, golden(self.stem)[0])
        found, expected = json.loads(index), json.loads(golden(self.stem)[1])
        if not drop and not source:
            self.assertEqual(index, golden(self.stem)[1])
        for doc in (found, expected):
            for entry in [*doc["rooms"].values(), *doc["objects"].values()]:
                for key in drop:
                    entry.pop(key, None)
        self.assertEqual(found, {**expected, "source": source or self.path})
        return json.loads(index)

    def check_pointers(self, m, index):
        for name, entry in index["objects"].items():
            node = resolve(m, entry["pointer"])
            self.assertEqual((node["id"], [p["value"] for p in node["properties"] if p["name"] == "id"]),
                             (entry["tiled_id"], [name.split(".")[1]]))
        for entry in index["rooms"].values():
            self.assertEqual(resolve(m, entry["pointer"])["id"], entry["layer_id"])

    def test_order(self):
        m = load(self.path)
        for node in list(nodes(m)):
            if isinstance(node, dict):
                for key in ("layers", "objects", "chunks", "properties", "tiles", "tilesets"):
                    if key in node:
                        node[key].reverse()
        index = self.same(m, drop=("pointer",))
        self.check_pointers(m, index)

    def test_first_gid(self):
        m = load(self.path)
        m["tilesets"][0]["firstgid"] = 101
        for node in nodes(m):
            if isinstance(node, dict) and "data" in node:
                node["data"] = [gid + 100 if gid else 0 for gid in node["data"]]
        unused = embedded(name="unused")
        m["tilesets"].insert(0, unused)
        shutil.copy(REPO / "levels/greybox.png", FIXTURES / "greybox.png")
        try:
            self.same(m)
        finally:
            (FIXTURES / "greybox.png").unlink()

    def test_tiled_numbers(self):
        m = load(self.path)
        for node in nodes(m):
            if isinstance(node, dict) and "id" in node and ("rotation" in node or "layers" in node or "class" in node):
                node["id"] += 50
        self.same(m, drop=("tiled_id", "layer_id", "terrain_layer_id"))

    def test_moved_room(self):
        m = load(self.path)
        group(m).update(offsetx=1600, offsety=-960)
        index = self.same(m, drop=("canvas",))
        self.assertEqual(index["rooms"]["yard"]["canvas"], [1600, -960])
        self.assertEqual(index["objects"]["yard.ledge"]["canvas"], [1901, -736])
        self.assertEqual(index["objects"]["cellar.pad"]["canvas"], [256, 554])

    def test_editor_only_settings(self):
        m = load(self.path)
        for node in list(nodes(m)):
            if isinstance(node, dict) and ("class" in node or "rotation" in node):
                node.update(visible=False, locked=True, opacity=0.25)
                if node.get("type") in ("group", "tilelayer", "objectgroup"):
                    node.update(tintcolor="#ff00ff", color="#000000")
        self.same(m)

    def test_chunk_layout(self):
        m = load(self.path)
        for n in (0, 1):
            terrain = layer(m, "terrain", n)
            cells = {(c["x"] + i % c["width"], c["y"] + i // c["width"]): gid
                     for c in terrain["chunks"] for i, gid in enumerate(c["data"])}
            # 5 x 3 chunks starting off the usual grid, padded with empty cells on every side
            terrain["chunks"] = [{"x": x, "y": y, "width": 5, "height": 3,
                                  "data": [cells.get((x + i % 5, y + i // 5), 0) for i in range(15)]}
                                 for y in range(-23, 49, 3) for x in range(-22, 48, 5)]
        self.same(m)

    def test_embedded_tileset(self):
        m = load(self.path)
        m["tilesets"] = [embedded()]
        self.same(m, base=REPO / "levels")

    def test_renamed_file(self):
        with tempfile.TemporaryDirectory() as folder:
            for name in ("greybox.tsj", "greybox.png"):
                shutil.copy(REPO / "levels" / name, folder)
            Path(folder, "renamed.tmj").write_bytes((REPO / "levels/demo.tmj").read_bytes())
            run = command("export.py", "renamed.tmj", "-o", "r.json", "--json", cwd=folder)
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
            self.assertEqual(Path(folder, "r.json").read_bytes(), golden("level_demo")[0])
            self.assertEqual(json.loads(Path(folder, "r.index.json").read_bytes()),
                             {**json.loads(golden("level_demo")[1]), "source": "renamed.tmj"})

    def test_round_trip_of_coordinates(self):
        registry = json.loads((REPO / "tools/level/catalog.json").read_text(encoding="utf-8"))
        kinds = registry["kinds"]
        for path, stem in MAPS:
            level, index = (json.loads(t) for t in golden(stem))
            source = load(path)
            rebuilt = {**source, "layers": [], "tilesets": [embedded()]}
            for room in level["rooms"]:
                where = index["rooms"][room["id"]]
                offset = where["canvas"]
                chunks = [{"x": x // 16, "y": y // 16, "width": w // 16, "height": h // 16,
                           "data": [1] * (w // 16 * (h // 16))}
                          for x, y, w, h in (r["rect"] for r in room["terrain"])]
                layers = {"terrain": {"class": "terrain", "type": "tilelayer", "name": "t",
                                      "id": where["terrain_layer_id"], "chunks": chunks}}
                for item in room["objects"]:
                    entry, spec = index["objects"][item["id"]], kinds[item["kind"]]
                    x, y = item["at"]
                    self.assertEqual(entry["canvas"], [x + offset[0], y + offset[1]])
                    original = resolve(source, entry["pointer"])
                    self.assertEqual([original["x"], original["y"]], [x, y])
                    target = layers.setdefault(spec["layer"], {
                        "class": spec["layer"], "type": "objectgroup", "name": entry["layer"],
                        "id": entry["layer_id"], "objects": []})
                    node = {"id": entry["tiled_id"], "type": item["kind"], "name": item["name"],
                            "x": entry["canvas"][0] - offset[0], "y": entry["canvas"][1] - offset[1],
                            "width": 0, "height": 0, "rotation": 0}
                    if "size" in item:
                        node["width"], node["height"] = item["size"]
                    else:
                        node["point"] = True
                    setp(node, "id", item["id"].split(".")[1])
                    for name, value in item["properties"].items():
                        setp(node, name, value, spec["properties"][name]["type"])
                    target["objects"].append(node)
                made = {"class": "room", "type": "group", "name": room["name"], "id": where["layer_id"],
                        "offsetx": offset[0], "offsety": offset[1], "layers": list(layers.values())}
                setp(made, "id", room["id"])
                setp(made, "width", room["size"][0], "int")
                setp(made, "height", room["size"][1], "int")
                rebuilt["layers"].append(made)
            again = both(rebuilt, REPO / "levels", path)
            self.assertEqual(again[0], golden(stem)[0])
            second = json.loads(again[1])["objects"]
            for name, entry in index["objects"].items():
                self.assertEqual((second[name]["canvas"], second[name]["tiled_id"]),
                                 (entry["canvas"], entry["tiled_id"]))


class FilesTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        m = load()
        find(m, "guard-a")["rotation"] = 90
        m["tilesets"] = [embedded()]
        self.bad = json.dumps(m).encode()
        (self.folder / "bad.tmj").write_bytes(self.bad)
        shutil.copy(REPO / "levels/greybox.png", self.folder)

    def snapshot(self):
        return {str(p.relative_to(self.folder)): (p.read_bytes(), p.stat().st_mtime_ns) if p.is_file() else None
                for p in self.folder.rglob("*")}

    def test_failure_keeps_the_last_good_files(self):
        out = self.folder / "out.json"
        self.assertEqual(command("export.py", REPO / MAPS[0][0], "-o", out).returncode, 0)
        for path in (out, self.folder / "out.index.json"):
            os.utime(path, ns=(10 ** 18, 10 ** 18))
        before = self.snapshot()
        for args, stdin in (((self.folder / "bad.tmj",), None), (("-", "--base", self.folder), self.bad),
                            (("-", "--base", self.folder), b"{")):
            run = command("export.py", *args, "-o", out, stdin=stdin)
            self.assertEqual(run.returncode, 1, run.stderr)
            self.assertRegex(run.stderr.decode(), CJK)
            self.assertEqual(self.snapshot(), before)

    def test_first_failure_creates_nothing(self):
        before = self.snapshot()
        run = command("export.py", self.folder / "bad.tmj", "-o", self.folder / "new/out.json", "--json")
        self.assertEqual(run.returncode, 1)
        result = json.loads(run.stdout)
        self.assertEqual((sorted(result), result["ok"], result["source"]),
                         (["errors", "ok", "source"], False, "bad.tmj"))
        self.assertEqual([(e["code"], e["object"]) for e in result["errors"]], [("rotated", "intro.guard-a")])
        self.assertEqual(command("export.py", self.folder / "bad.tmj").returncode, 1)
        self.assertEqual(self.snapshot(), before)
        self.assertFalse((REPO / "build").exists())

    def test_interrupted_write(self):
        out = self.folder / "out.json"
        out.write_bytes(b"old level")
        (self.folder / "out.index.json").write_bytes(b"old index")
        before = self.snapshot()
        with mock.patch("os.replace", side_effect=OSError("disk full")), self.assertRaises(OSError):
            export.write("{}\n", "{}\n", out)
        self.assertEqual(self.snapshot(), before)
        # The first file is already replaced when the second fails.
        replace = os.replace
        for index in (b"old index", None):
            if index is None:
                (self.folder / "out.index.json").unlink()
            before = self.snapshot()

            def second_fails(source, target):
                if Path(target) == out:
                    raise OSError("locked")
                replace(source, target)
            with mock.patch("os.replace", side_effect=second_fails), self.assertRaises(OSError):
                export.write("{}\n", "{}\n", out)
            self.assertEqual(self.snapshot(), before)
        export.write("{}\n", "[]\n", out)
        self.assertEqual({k: v[0] for k, v in self.snapshot().items() if k.startswith("out")},
                         {"out.json": b"{}\n", "out.index.json": b"[]\n"})
        self.assertEqual(sorted(self.snapshot()), sorted([*before, "out.index.json"]))

    def test_unwritable_output(self):
        run = command("export.py", MAPS[0][0], "-o", self.folder / "bad.tmj/out.json", "--json")
        self.assertEqual((run.returncode, [e["code"] for e in json.loads(run.stdout)["errors"]]), (1, ["unwritable"]))

    def test_wrong_usage(self):
        for script, args in (("export.py", ()), ("validate.py", ()), ("export.py", ("--nope",)),
                             ("validate.py", ("--nope",)), ("export.py", (MAPS[0][0], MAPS[1][0])),
                             ("export.py", (MAPS[0][0], "-o", self.folder / "bad.tmj"))):
            self.assertEqual(command(script, *args).returncode, 2, (script, args))
        self.assertFalse((REPO / "build").exists())
        self.assertEqual((self.folder / "bad.tmj").read_bytes(), self.bad)


if __name__ == "__main__":
    unittest.main()
