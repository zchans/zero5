"""Unit tests of the level type registry and its module interface."""
from contextlib import redirect_stderr, redirect_stdout
import copy
import io
import json
from pathlib import Path
import re
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/level"))
import catalog  # noqa: E402

CORE = json.loads((catalog.HERE / "catalog.json").read_text(encoding="utf-8"))
HAZARDS = {
    "catalog": 1, "module": "hazards", "owner": "ED13",
    "units": {"hp": "伤害点数"},
    "terrain": {"spikes": {"label": "尖刺", "edit": "any", "runtime": "spikes.gd", "cell": "^"}},
    "kinds": {"spike_strip": {
        "label": "尖刺带", "layer": "objects", "shape": "rectangle", "anchor": "top-left", "edit": "any",
        "preview": {"color": "#ff0000"}, "runtime": {"source": "spikes.gd", "offset": [0, 0]},
        "properties": {"damage": {"label": "伤害", "type": "int", "unit": "hp", "min": 1, "default": 2, "edit": "any"}},
    }},
    "templates": {"heavy_guard": {"label": "重装守卫", "kind": "guard", "runtime": "heavy.gd"},
                  "wide_spikes": {"label": "宽尖刺", "kind": "spike_strip", "runtime": "spikes.gd"}},
    "extend": {"guard": {"facing": {"label": "朝向", "type": "string", "values": ["left", "right"], "default": "left", "edit": "any"}}},
}


class CatalogTest(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)

    def load(self, core=CORE, **modules):
        (self.folder / "modules").mkdir(exist_ok=True)
        (self.folder / "catalog.json").write_text(json.dumps(core))
        for name, data in modules.items():
            text = data if isinstance(data, str) else json.dumps(data)
            (self.folder / "modules" / (name + ".json")).write_text(text)
        return catalog.load(self.folder)

    def problems(self, core=CORE, **modules):
        with self.assertRaises(catalog.CatalogError) as caught:
            self.load(core, **modules)
        return caught.exception.problems

    def test_committed_registry(self):
        data = catalog.load()
        self.assertEqual(data["schema_versions"], [1])
        self.assertLessEqual({"player_start", "guard", "pad", "exit"}, data["kinds"].keys())
        guard = data["kinds"]["guard"]["properties"]
        self.assertEqual((guard["patrol"]["default"], guard["cooldown"]["default"]), (12, 75))
        self.assertIn("factory_guard", guard["template"]["values"])
        self.assertEqual({name: (k["layer"], k["shape"], k["anchor"], k["edit"], k.get("height"), k.get("min_width"),
                                 {p: s["edit"] for p, s in k["properties"].items()}) for name, k in CORE["kinds"].items()}, {
            "player_start": ("objects", "point", "feet", "human", None, None, {}),
            "guard": ("objects", "point", "feet", "any", None, None, dict.fromkeys(("template", "patrol", "cooldown"), "any")),
            "pad": ("objects", "rectangle", "top-left", "any", 6, 16, {}),
            "exit": ("links", "point", "feet", "human", None, None, {"style": "human", "target": "human"}),
        })
        room = data["room"]["properties"]
        self.assertEqual([(room[k]["min"], room[k]["step"]) for k in ("width", "height")], [(240, 16), (160, 16)])
        for entry in [*data["terrain"].values(), *data["templates"].values()]:
            self.assertTrue((ROOT / entry["runtime"]).is_file(), entry)
        for kind in data["kinds"].values():
            self.assertTrue((ROOT / kind["runtime"]["source"]).is_file(), kind["label"])

    def test_matches_the_runtime(self):
        zone = (ROOT / "prototype/scripts/runtime/stage_zone.gd").read_text(encoding="utf-8")
        exits = re.search(r"enum Exit \{([^}]*)\}", zone)[1].lower().replace(" ", "").split(",")
        data = catalog.load()
        self.assertEqual(data["kinds"]["exit"]["properties"]["style"]["values"], exits)
        self.assertIn('"%s": 0x1,' % data["terrain"]["solid"]["cell"], zone)
        lab = (ROOT / "prototype/scripts/repair_lab.gd").read_text(encoding="utf-8")
        guard = data["kinds"]["guard"]["properties"]
        self.assertIn('"patrol": %d, "cooldown": %d, "id": ""}\n' % (guard["patrol"]["default"], guard["cooldown"]["default"]), zone)
        self.assertIn("guard.patrol_distance = spec.patrol\n", lab)
        self.assertIn("guard.cooldown_ticks = spec.cooldown\n", lab)
        kinds = data["kinds"]
        self.assertEqual([kinds[k]["runtime"]["offset"] for k in ("player_start", "guard", "pad", "exit")],
                         [[0, -15], [0, 0], [0, 3], [0, 0]])
        for line in ("player.position = came.arrives-Vector2(0,15)\n", "guard.position = spec.at\n",
                     "pad.position = Vector2(spec[0],spec[1]+3)\n"):
            self.assertIn(line, lab)
        pad = (ROOT / "prototype/scripts/one_way_platform.gd").read_text(encoding="utf-8")
        self.assertIn("platform_size := Vector2(48, %d)\n" % kinds["pad"]["height"], pad)

    def test_elements(self):
        """The inventory covers the read interface and agrees with its table and the registry."""
        rows = json.loads((catalog.HERE / "elements.json").read_text(encoding="utf-8"))
        names = {"editable": "可编辑", "read-only": "只读", "pending": "待接入", "missing": "缺代码"}
        listed = {r["id"]: (r["label"], names[r["status"]], r["owner"]) for r in rows}
        self.assertEqual(len(listed), len(rows))
        page = (catalog.HERE / "ELEMENTS.md").read_text(encoding="utf-8")
        table = [line.split(" | ") for line in page.splitlines() if re.match(r"\| [^|]+ `[a-z0-9-]+` \|", line)]
        self.assertEqual({c[0].split("`")[1]: (c[0][2:].split(" `")[0], c[1], c[4][:4]) for c in table}, listed)
        for status, name in names.items():
            self.assertIn("| %s | %d |" % (name, sum(r["status"] == status for r in rows)), page)

        tasks = re.findall(r"^\| (ED\d\d) \|", (ROOT / "TASKS.md").read_text(encoding="utf-8"), re.M)
        for row in rows:
            self.assertLessEqual({row["owner"], *row.get("also", [])}, set(tasks), row["id"])
            self.assertTrue((ROOT / row["source"]).is_file(), row["id"])
        covered = {name for row in rows for name in row.get("covers", [])}
        zone = (ROOT / "prototype/scripts/runtime/stage_zone.gd").read_text(encoding="utf-8")
        backdrop = (ROOT / "prototype/scripts/runtime/factory_backdrop.gd").read_text(encoding="utf-8")
        needed = {"field:" + f for f in re.findall(r'^\t"(\w+)": ', zone, re.M)}
        needed |= {"cell:" + c for c in re.findall(r'"(.)":', re.search(r"const CELL_KINDS := .*", zone)[0])}
        needed |= {"exit:" + e for e in re.search(r"enum Exit \{ (.*) \}", zone)[1].split(", ")}
        needed |= {"backdrop:" + k for k in re.search(r"enum Kind \{ ?(.*?) ?\}", backdrop)[1].split(", ")}
        needed |= {"scene:" + p.stem for p in (ROOT / "prototype/scenes/components").glob("*.tscn")}
        self.assertEqual(covered, needed)

    def test_module_adds_to_the_registry(self):
        data = self.load(hazards=HAZARDS)
        self.assertEqual(data["modules"], ["hazards"])
        self.assertIn("spike_strip", data["kinds"])
        self.assertIn("spikes", data["terrain"])
        self.assertEqual(data["kinds"]["guard"]["properties"]["facing"]["default"], "left")
        self.assertEqual(data["kinds"]["guard"]["properties"]["template"]["values"], ["factory_guard", "heavy_guard"])

    def test_core_alone(self):
        self.load(hazards=HAZARDS)
        data = catalog.load(self.folder, with_modules=False)
        self.assertEqual((data["modules"], list(data["kinds"])), ([], list(CORE["kinds"])))

    def test_bad_modules(self):
        good = {"label": "x", "type": "int", "default": 1, "edit": "any"}
        kind = HAZARDS["kinds"]["spike_strip"]

        def speed(**change):
            return {"extend": {"guard": {"speed": {**good, **change}}}}

        for change, text in [
            ({"catalog": 2}, "hazards.json: needs catalog version 1"),
            ({"module": "other"}, "needs its file name"),
            ({"owner": ""}, "needs its file name"),
            ({"schema_versions": [2]}, "cannot set schema_versions"),
            ({"kinds": []}, "kinds is not an object"),
            ({"extend": None}, "extend is not an object"),
            ({"kinds": {"guard": {}}}, "kinds guard is already registered"),
            ({"templates": {"factory_guard": {}}}, "templates factory_guard is already registered"),
            ({"kinds": {"room": kind}}, "kinds room: not a valid name"),
            ({"kinds": {"spike.strip": kind}}, "kinds spike.strip: not a valid name"),
            ({"kinds": {"spike_strip": None}}, "kinds spike_strip: is not an object"),
            ({"kinds": {"spike_strip": {**kind, "properties": []}}}, "properties has the wrong type"),
            ({"kinds": {"spike_strip": {**kind, "banana": 1}}}, "unknown field banana"),
            ({"kinds": {"spike_strip": {**kind, "edit": "ai"}}}, "unknown edit right ai"),
            ({"kinds": {"spike_strip": {**kind, "shape": "circle"}}}, "unknown shape circle"),
            ({"kinds": {"spike_strip": {**kind, "layer": "terrain"}}}, "unknown object layer terrain"),
            ({"kinds": {"spike_strip": {**kind, "runtime": {"source": "a.gd", "offset": ["width / 2", 0]}}}}, "needs a source and an offset"),
            ({"kinds": {"spike_strip": {**kind, "properties": {"id": good}}}}, "every object already has this property"),
            *[({"kinds": {"spike_strip": {k: v for k, v in kind.items() if k != field}}}, "kinds spike_strip: needs " + field)
              for field in ("label", "anchor", "preview", "runtime")],
            ({"terrain": {"spikes": {**HAZARDS["terrain"]["spikes"], "cell": "#"}}}, "two entries use the same cell"),
            ({"layers": {"decor": {"label": "装饰", "type": "banana"}}}, "unknown type banana"),
            ({"units": {"hp": None}}, "units hp: needs a description"),
            ({"templates": {"ghost": {"label": "x", "kind": "ghost", "runtime": "a.gd"}}}, "templates ghost: unknown kind"),
            ({"extend": {"guard": {"patrol": good}}}, "guard.patrol is already registered"),
            ({"extend": {"guard": {"id": good}}}, "guard.id is already registered"),
            ({"extend": {"ghost": {"speed": good}}}, "cannot extend ghost"),
            ({"extend": {"guard": ["speed"]}}, "cannot extend guard"),
            ({"extend": {"guard": {"speed": ["default"]}}}, "guard.speed needs a default"),
            ({"extend": {"room": {"dark": {"label": "x", "type": "bool", "required": True, "edit": "any"}}}}, "room.dark needs a default"),
            ({"extend": {"level": {"mood": {**good, "type": "string", "default": "a", "values": "templates"}}}}, "values must be a list"),
            (speed(unit="mph"), "guard.speed: unknown unit mph"),
            (speed(unit=["px"]), "unit has the wrong type"),
            (speed(type="colour"), "unknown type colour"),
            (speed(default="fast"), "guard.speed: default 'fast' is not of type int"),
            (speed(required=True), "needs either a default or required"),
            (speed(edit="ai"), "unknown edit right ai"),
            (speed(maximum=3), "unknown field maximum"),
            (speed(step=0), "step must be positive"),
            (speed(min="0"), "min has the wrong type"),
            (speed(format="id"), "only a string can have a format"),
            (speed(values=[]), "values must be a list that is not empty"),
            (speed(values=[2], labels={"3": "快"}), "labels must name every one of the values"),
            (speed(labels={}), "labels must name every one of the values"),
            (speed(type="float", default=float("inf")), "is not of type float"),
            (speed(type="string", default="", ref="ghost"), "refers to unknown kind ghost"),
            (speed(type="string", default="intro.start", ref="player_start"), "can only default to an empty string"),
        ]:
            with self.subTest(text):
                found = self.problems(hazards={**HAZARDS, **change})
                self.assertTrue(any(text in line for line in found), found)
        for text in ("{", "[]", "null"):
            with self.subTest(text):
                self.assertIn("hazards.json: ", self.problems(hazards=text)[0])

    def test_modules_together(self):
        clash = {"catalog": 1, "module": "traps", "owner": "ED15", "kinds": HAZARDS["kinds"]}
        self.assertEqual(self.problems(hazards=HAZARDS, traps=clash), ["traps.json: kinds spike_strip is already registered"])
        (self.folder / "modules/traps.json").unlink()
        first = {"catalog": 1, "module": "a", "owner": "ED15", "extend": {"spike_strip": {
            "slow": {"label": "减速", "type": "bool", "default": False, "edit": "any"}}}}
        self.assertIn("slow", self.load(hazards=HAZARDS, a=first)["kinds"]["spike_strip"]["properties"])

    def test_bad_core(self):
        core = copy.deepcopy(CORE)
        core["kinds"]["guard"]["properties"]["patrol"]["default"] = -1
        core["level"]["properties"]["name"].pop("required")
        core["room"]["properties"]["width"]["unit"] = "mph"
        core["properties"]["id"]["type"] = "colour"
        found = "\n".join(self.problems(core))
        for text in ("guard.patrol: default -1 is outside 1 to 240", "level.name: needs either", "room.width: unknown unit",
                     "object.id: unknown type"):
            self.assertIn(text, found)
        for change in ({"catalog": 9}, {"schema_versions": []}, {"room": None}, {"level": {}}, {"kinds": []}):
            with self.subTest(change):
                self.assertIn("catalog.json: ", self.problems({**CORE, **change})[0])

    def test_values(self):
        guard = catalog.load()["kinds"]["guard"]["properties"]
        room = catalog.load()["room"]["properties"]
        name = catalog.load()["properties"]["id"]
        for spec, good, bad in [
            (guard["patrol"], [1, 12, 7.5, 240], [0, -1, 241, "12", True, None, float("nan"), float("inf")]),
            (guard["cooldown"], [0, 75], [75.0, False, 601]),
            (guard["template"], ["factory_guard"], ["", "ghost", 1]),
            (room["width"], [240, 480], [0, 232, 250]),
            (name, ["a", "guard-a", "pad-1"], ["", "A", "1a", "a b", "a--b", "a-", "a.b", "守卫", "a\n"]),
        ]:
            for value in good:
                self.assertEqual(catalog.problem(spec, value), "", value)
            for value in bad:
                self.assertNotEqual(catalog.problem(spec, value), "", value)

    def test_command(self):
        with redirect_stdout(io.StringIO()) as out:
            self.assertEqual(catalog.main(), 0)
        self.assertIn("guard  守卫", out.getvalue())
        with mock.patch.object(catalog, "load", side_effect=catalog.CatalogError(["broken"])), redirect_stderr(io.StringIO()) as err:
            self.assertEqual(catalog.main(), 1)
        self.assertEqual(err.getvalue(), "broken\n")


if __name__ == "__main__":
    unittest.main()
