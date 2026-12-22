"""Edge cases of the level exporter: strict reading, tileset ranges, references, output files and messages."""
import io
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
import tracemalloc
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import test_level_export as shared  # noqa: E402
import test_level_export_errors as more  # noqa: E402
from test_level_export import (CJK, MAPS, both, change, command, embedded, find, golden, group, layer,  # noqa: E402
                               load, resolve, setp, tile)

setUpModule, tearDownModule = shared.setUpModule, shared.tearDownModule
BOM = b"\xef\xbb\xbf"


def chunk(m):
    return layer(m, "terrain")["chunks"][0]


def add_chunk(m, x, y, width=16, height=16, first=False, data=None):
    made = {"x": x, "y": y, "width": width, "height": height, "data": data or [0] * max(width * height, 0)}
    chunks = layer(m, "terrain")["chunks"]
    chunks.insert(0 if first else len(chunks), made)


def add_room(m, ident, layers):
    setp(more.add_top(m, id=40, name="b", type="group", layers=layers, **{"class": "room"}), "id", ident)


def stray(m, role=""):
    more.add_top(m, id=41, name="s", type="objectgroup", objects=[], **{"class": role})


# (label, change, code of the only error)
SINGLE = [
    ("no chunks", lambda m: layer(m, "terrain").pop("chunks"), "malformed"),
    ("no objects", lambda m: layer(m, "links").pop("objects"), "malformed"),
    ("no room layers", lambda m: group(m).pop("layers"), "malformed"),
    ("no map layers", lambda m: m.pop("layers"), "malformed"),
    ("true as a number", lambda m: find(m, "guard-a").update(x=True), "malformed"),
    ("property twice", lambda m: find(m, "guard-a")["properties"].extend(
        [{"name": "patrol", "type": "float", "value": 9}] * 2), "malformed"),
    ("chunk of width 0", lambda m: add_chunk(m, 64, 0, 0), "tile-data"),
    ("chunk of negative size", lambda m: add_chunk(m, 64, 0, -1, -1, data=[0]), "tile-data"),
    ("same place, only zeros", lambda m: add_chunk(m, 0, 0), "tile-data"),
    ("zeros listed first", lambda m: add_chunk(m, 0, 0, first=True), "tile-data"),
    ("partly over, only zeros", lambda m: add_chunk(m, -15, -15), "tile-data"),
    ("data and chunks", lambda m: layer(m, "terrain").update(data=[]), "tile-data"),
    *(("flip %x" % bit, lambda m, bit=bit: tile(m, 0, 9, bit | 1), "flipped-tile")
      for bit in (0x80000000, 0x40000000, 0x20000000, 0x10000000)),
    ("tile above", lambda m: tile(m, 0, -1, 1), "tile-outside-room"),
    ("object left", lambda m: change(find(m, "guard-a"), x=-1), "outside-room"),
    ("offsety", lambda m: change(group(m), offsety=8), "room-offset"),
    ("map tile height", lambda m: m.update(tileheight=32), "map-format"),
    ("tileset tile height", lambda m: m.update(tilesets=[embedded(tileheight=32)]), "tileset"),
    ("room class on an object layer", lambda m: stray(m, "room"), "unknown-layer"),
    ("version as string type", lambda m: setp(m, "schema_version", 1, "string"), "schema-version"),
    ("empty start", lambda m: setp(m, "start", ""), "bad-reference"),
    *((key, lambda m, key=key, value=value: find(m, "pad-1").update({key: value}), "wrong-shape") for key, value in (
        ("polygon", [{"x": 0, "y": 0}]), ("polyline", [{"x": 0, "y": 0}]), ("text", {"text": "a"}), ("capsule", True))),
    ("two objects, one Tiled id", lambda m: find(m, "guard-b").update(id=3), "malformed"),
    ("two layers, one Tiled id", lambda m: layer(m, "links").update(id=3), "malformed"),
    ("room and layer, one Tiled id", lambda m: layer(m, "links").update(id=1), "malformed"),
]
BIG_PLACES = [  # the first three have to give "malformed" for a negative number too
    lambda m, n: find(m, "guard-a").update(x=n), lambda m, n: find(m, "pad-1").update(width=n),
    lambda m, n: find(m, "pad-1").update(rotation=n), lambda m, n: find(m, "guard-a").update(id=n),
    lambda m, n: group(m).update(offsetx=n), lambda m, n: layer(m, "objects").update(offsety=n),
    lambda m, n: setp(find(m, "guard-a"), "cooldown", n, "int"),
    lambda m, n: setp(find(m, "guard-a"), "patrol", -n, "float"), lambda m, n: setp(group(m), "width", n, "int"),
    lambda m, n: chunk(m).update(x=n), lambda m, n: chunk(m).update(height=n),
    lambda m, n: m["tilesets"][0].update(firstgid=n),
]
# what goes wrong with the start object or around it; none of it makes the reference a bad one
HIDING = [
    ("unknown kind", lambda m: find(m, "start").update(type="spawn")),
    ("template instance", lambda m: find(m, "start").update(template="s.tj")),
    ("template instance of another kind", lambda m: find(m, "start").update(template="s.tj", type="guard")),
    ("malformed", lambda m: find(m, "start").update(x="a")),
    ("no Tiled id", lambda m: find(m, "start").pop("id")),
    ("invalid id", lambda m: setp(find(m, "start"), "id", "Bad")),
    ("unreadable layer", lambda m: layer(m, "objects").update(objects=5)),
    ("entry not an object", lambda m: layer(m, "objects").update(objects=[5])),
    ("room without valid id", lambda m: setp(group(m), "id", "Bad")),
    ("an empty room without valid id", lambda m: (setp(find(m, "exit"), "target", "other.start"),
                                                  add_room(m, "Bad", []))),
    ("room group without class", lambda m: group(m).update({"class": ""})),
]


class EdgeTest(unittest.TestCase):
    errors = more.ErrorTest.errors  # also checks messages, order and that the input is not changed

    def folder(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        shutil.copy(shared.REPO / "levels/greybox.png", temp.name)
        return Path(temp.name).resolve()

    def demo(self):
        return change(load(), tilesets=[embedded()])

    def codes(self, m, base=None):
        return [e["code"] for e in self.errors(m, base)]

    def test_single_errors(self):
        for label, edit, code in SINGLE:
            with self.subTest(label):
                m = load()
                edit(m)
                errors = self.errors(m)
                self.assertEqual([e["code"] for e in errors], [code], errors)
                resolve(m, errors[0]["pointer"])
        m = load()
        chunk(m)["data"][0] = -1
        self.assertIn("tile-data", self.codes(m))

    def test_strict_reading(self):
        raw = (shared.REPO / "levels/demo.tmj").read_bytes()
        for old, new in ((b"{", b'{"type": "map",'), (b'"point":true', b'"point":true, "point":false')):
            self.assertIn(old, raw)
            data, errors = shared.validate.parse(raw.replace(old, new, 1))
            self.assertEqual((data, [e["code"] for e in errors]), (None, ["unreadable"]), new)
        message = shared.validate.parse(b'{"\\ud800": 1, "\\ud800": 2}')[1][0]["message"]
        self.assertIn("写了两次", message)
        message.encode("utf-8")
        folder, tileset = self.folder(), (shared.REPO / "levels/greybox.tsj").read_bytes()
        (folder / "greybox.tsj").write_bytes(tileset.replace(b"{", b'{"tilecount": 8,', 1))
        self.assertEqual(self.codes(load(), folder), ["tileset"])
        (folder / "greybox.tsj").write_bytes(BOM + tileset)
        data, errors = shared.validate.parse(BOM + raw)
        self.assertEqual(errors, [])
        self.assertEqual(both(data, folder), golden("level_demo"))

    def test_large_and_strange_numbers(self):
        for number in (2 ** 31 + 1, -2 ** 31 - 1, 10 ** 4299):
            for index, edit in enumerate(BIG_PLACES):
                with self.subTest((index, str(number)[:5])):
                    m = load()
                    edit(m, number)
                    errors = self.errors(m)
                    self.assertTrue(errors)
                    if number < 0 and index < 3:
                        self.assertEqual(errors[0]["code"], "malformed")
                    for error in errors:
                        shared.validate.describe(error)
                        json.dumps(error, ensure_ascii=False).encode()
        for edit in (lambda m: tile(m, 0, 9, 10 ** 4299), lambda m: m.update(tilewidth=10 ** 4299)):
            m = load()
            edit(m)
            self.assertTrue(self.errors(m))
        errors = shared.validate.parse(b'{"x": 1%s}' % (b"0" * 5000))[1]
        self.assertEqual([e["code"] for e in errors], ["unreadable"])
        for value in (float("inf"), float("nan")):
            m = load()
            setp(find(m, "guard-a"), "patrol", value, "float")
            self.assertEqual(self.errors(m)[0]["value"], str(value))
        shared.export.export(load(), shared.REPO / "levels", "a\udcff")[1].encode()

    def test_tileset_ranges(self):
        grown = embedded(firstgid=5, tilecount=3, tiles=[{"id": 0, "type": "solid"}, {"id": 1, "type": "solid"},
                                                         {"id": 2, "type": "lava"}])
        cases = [(embedded(firstgid=100), gid, None if known else "") for gid, known in
                 ((99, False), (100, True), (107, True), (108, False), (8, True), (9, False))]
        cases += [(grown, 4, None), (grown, 7, "lava"), (grown, 8, "不在任何图块集")]
        for second, gid, word in cases:
            for order in (1, -1):
                with self.subTest(order=order, gid=gid):
                    m = self.demo()
                    m["tilesets"] = [*m["tilesets"], second][::order]
                    tile(m, 0, 0, gid)
                    errors = self.errors(m)
                    self.assertEqual([e["code"] for e in errors], [] if word is None else ["unknown-tile"])
                    if word:
                        self.assertIn(word, errors[0]["message"])
        m = self.demo()
        m["tilesets"].append(embedded())
        self.assertEqual([(e["code"], e["pointer"]) for e in self.errors(m)], [("tileset", "/tilesets/1")])

    def test_huge_tilecount(self):
        m = self.demo()
        m["tilesets"][0]["tilecount"] = 10 ** 12
        tracemalloc.start()
        try:
            level = both(m)[0]
            peak = tracemalloc.get_traced_memory()[1]
        finally:
            tracemalloc.stop()
        self.assertEqual(level, golden("level_demo")[0])
        self.assertLess(peak, 5_000_000)

    def test_no_folders_in_messages(self):
        folder = self.folder() / "private-dir"
        folder.mkdir()
        shutil.copy(shared.REPO / "levels/demo.tmj", folder / "map.tsj")
        for source in (str(folder / "map.tsj"), str(folder / "none.tsj"), "/home/private-dir/a.tsj",
                       "C:\\Users\\private-dir\\a.tsj", "C:/private-dir/a.tsj", "\\\\host\\private-dir\\a.tsj"):
            with self.subTest(source):
                m = load()
                m["tilesets"][0]["source"] = source
                errors = self.errors(m)
                self.assertEqual([e["code"] for e in errors], ["tileset"])
                self.assertNotIn("private-dir", json.dumps(errors) + shared.validate.describe(errors[0]))
                self.assertIn(errors[0]["value"], ("map.tsj", "none.tsj", "a.tsj"))

    def test_references(self):
        for label, edit in HIDING:
            with self.subTest(label):
                m = load()
                setp(find(m, "exit"), "target", "intro.start")
                edit(m)
                codes = self.codes(m)
                self.assertTrue(codes)
                self.assertNotIn("bad-reference", codes)
        for edits in ((lambda m: add_room(m, "other", 5),), (stray,), (lambda m: add_room(m, "other", 5), stray)):
            m = load()
            setp(find(m, "exit"), "target", "intro.nowhere")
            for edit in edits:
                edit(m)
            found = [(e.get("property"), e.get("value")) for e in self.errors(m) if e["code"] == "bad-reference"]
            self.assertEqual(found, [("target", "intro.nowhere")], edits)
        m = load()  # no room can hold a name without a dot
        setp(m, "start", "")
        stray(m)
        self.assertEqual(self.codes(m), ["bad-reference", "unknown-layer"])

    def test_property_messages_show_the_value(self):
        for name, value, kind, shown in (
                ("patrol", "8", "string", '"8"'), ("cooldown", 601, "int", "601"), ("cooldown", True, "int", "true"),
                ("template", "boss", "string", '"boss"'), ("patrol", 0.5, "float", "0.5"),
                ("id", "guard-a_", "string", '"guard-a_"')):
            m = load()
            setp(find(m, "guard-a"), name, value, kind)
            errors = self.errors(m)
            self.assertEqual((len(errors), errors[0]["value"]), (1, value))
            self.assertIn(shown, errors[0]["message"].partition("现在")[2])

    def test_other_messages(self):
        for height in (8, 0, -6):
            m = load()
            find(m, "pad-1")["height"] = height
            self.assertEqual([(e["code"], e["property"], e["value"]) for e in self.errors(m)],
                             [("wrong-size", "height", height)])
        for edit in (lambda m: group(m).update(offsetx=8), lambda m: more.delp(group(m), "width"),
                     lambda m: setp(group(m), "music", "x"), lambda m: setp(group(m), "width", 488, "int")):
            m = load()
            edit(m)
            errors = self.errors(m)
            self.assertEqual((len(errors), "layer" in errors[0]), (1, False))
            line = shared.validate.describe(errors[0])
            self.assertTrue(line.startswith("房间 intro"), line)
            self.assertNotIn("图层", line)
        m = load()
        setp(group(m), "id", "Bad")
        self.assertTrue(shared.validate.describe(self.errors(m)[0]).startswith("房间（"))
        for edit in (lambda n: n.update(type=""), lambda n: n.pop("type")):
            m = load()
            edit(find(m, "guard-a"))
            errors = self.errors(m)
            self.assertEqual([e["code"] for e in errors], ["unknown-kind"])
            self.assertIn("没有填类别", errors[0]["message"])
        errors = self.errors(change(load(), orientation="isometric", tilewidth=8, tileheight=32, infinite=1))
        self.assertEqual(sorted(e["pointer"] for e in errors),
                         ["/infinite", "/orientation", "/tileheight", "/tilewidth"])
        self.assertEqual(len({e["message"] for e in errors}), 4)
        m = load()
        tile(m, -1, -1, 1)
        self.assertEqual([(e["canvas"], e["cells"]) for e in self.errors(m)], [([80, 48], [[-1, -1]])])

    def main(self, *args, stdin=b""):
        """(exit code, stdout) of export.main in this process."""
        out, err = (io.TextIOWrapper(io.BytesIO(), encoding="utf-8") for _ in range(2))
        with mock.patch("sys.stdout", out), mock.patch("sys.stderr", err), \
                mock.patch("sys.stdin", io.TextIOWrapper(io.BytesIO(stdin))):
            try:
                code = shared.export.main([str(a) for a in args])
            except SystemExit as stop:
                code = stop.code
            out.flush()
        return code, out.buffer.getvalue().decode("utf-8")

    def files(self, folder):
        return {p.name: p.read_bytes() for p in folder.iterdir()}

    def test_only_an_earlier_export_is_replaced(self):
        folder = self.folder()
        source, out = folder / "map.json", folder / "out.json"
        source.write_text(json.dumps(self.demo()), encoding="utf-8")
        shutil.copy(shared.REPO / "levels/greybox.tsj", folder / "set.json")
        for name, content in (("other.json", b'{"format": "x"}'), ("note.json", b"not JSON"), ("list.json", b"[1]"),
                              ("new.index.json", b"{}"), ("swap.json", golden("level_demo")[1])):
            (folder / name).write_bytes(content)
        before = self.files(folder)
        self.assertEqual(self.main(source, "-o", folder / "x.index.json")[0], 2)
        for name in ("map.json", "set.json", "other.json", "note.json", "list.json", "new.json", "swap.json"):
            code, text = self.main(source, "-o", folder / name, "--json")
            self.assertEqual((code, [e["code"] for e in json.loads(text)["errors"]]), (1, ["unwritable"]), name)
            self.assertEqual(self.files(folder), before, name)
        self.assertEqual(self.main(source, "-o", out)[0], 0)
        source.write_text(json.dumps(setp(self.demo(), "name", "改过")), encoding="utf-8")
        self.assertEqual(self.main(source, "-o", out)[0], 0)
        self.assertEqual(json.loads(out.read_bytes())["name"], "改过")

    def test_source_name(self):
        folder = self.folder()
        raw, out = json.dumps(self.demo()).encode(), folder / "o.json"
        for name, expected in ((shared.REPO / "levels/x.tmj", "levels/x.tmj"), (folder / "sub/y.tmj", "y.tmj")):
            code, text = self.main("-", "--base", folder, "--name", name, "-o", out, "--json", stdin=raw)
            self.assertEqual((code, json.loads(text)["source"]), (0, expected))
            self.assertEqual(json.loads((folder / "o.index.json").read_bytes())["source"], expected)
        source = folder / os.fsdecode(b"a\xff.tmj")  # not UTF-8
        try:
            source.write_bytes(raw)
        except (OSError, ValueError):
            self.skipTest("the file system refuses the name")
        run = command("export.py", source, "-o", out, "--json", cwd=folder)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(json.loads(run.stdout.decode("utf-8"))["source"], "a?.tmj")
        self.assertEqual(json.loads((folder / "o.index.json").read_bytes())["source"], "a?.tmj")

    def test_utf8_whatever_the_console(self):
        folder = self.folder()
        (folder / "bad.tmj").write_text(json.dumps(setp(self.demo(), "start", "intro.nowhere")), encoding="utf-8")
        good, bad, out = shared.REPO / MAPS[0][0], folder / "bad.tmj", folder / "o.json"
        for encoding in ("cp1252", "cp936"):
            with mock.patch.dict(os.environ, PYTHONIOENCODING=encoding):
                for script, args, code, stream in (("export.py", (good, "-o", out), 0, "stdout"),
                                                   ("export.py", (bad, "--json"), 1, "stdout"),
                                                   ("validate.py", (bad,), 1, "stderr")):
                    run = command(script, *args)
                    self.assertEqual(run.returncode, code, (encoding, run.stderr))
                    self.assertRegex(getattr(run, stream).decode("utf-8"), CJK)

    def test_interrupted_between_the_files(self):
        folder = self.folder()
        out, replace = folder / "out.json", os.replace

        def interrupted(source, target):
            if Path(target) == out:
                raise KeyboardInterrupt
            replace(source, target)
        for name in ("out.json", "out.index.json"):
            (folder / name).write_bytes(b"old " + name.encode())
        for _ in ("with an index", "without"):
            before = self.files(folder)
            with mock.patch("os.replace", interrupted), self.assertRaises(KeyboardInterrupt):
                shared.export.write("{}\n", "{}\n", out)
            self.assertEqual(self.files(folder), before)
            (folder / "out.index.json").unlink(missing_ok=True)


class FloatTest(unittest.TestCase):
    setUp, module, export = more.ModuleTest.setUp, more.ModuleTest.module, more.ModuleTest.export

    def test_floats_of_a_module(self):
        self.module(extend={"guard": {"speed": {"label": "速度", "type": "float", "default": 3.0, "edit": "any"}}})
        m = load()
        setp(find(m, "guard-b"), "patrol", 8.0, "float")
        items = {o["id"]: o["properties"] for o in self.export(m)["rooms"][0]["objects"]}
        found = [items["intro.guard-b"]["patrol"], items["intro.guard-b"]["speed"], items["intro.guard-a"]["speed"]]
        self.assertEqual([(v, type(v)) for v in found], [(8, int), (3, int), (3, int)])
        for value in (1e30, -1e30):  # the property has no range of its own
            setp(find(m, "guard-b"), "speed", value, "float")
            run = command("export.py", "-", "--base", self.repo / "levels", "-o", self.repo / "no.json", "--json",
                          repo=self.repo, stdin=json.dumps(m).encode())
            self.assertEqual([e["code"] for e in json.loads(run.stdout)["errors"]], ["property-value"], run.stderr)


if __name__ == "__main__":
    unittest.main()
