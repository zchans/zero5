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
    "terrain": {"spikes": {"label": "尖刺", "edit": "any"}},
    "kinds": {"spike_strip": {
        "label": "尖刺带", "layer": "objects", "shape": "rectangle", "anchor": "top-left", "edit": "any",
        "properties": {"damage": {"label": "伤害", "type": "int", "unit": "hp", "min": 1, "default": 2, "edit": "any"}},
    }},
    "templates": {"heavy_guard": {"label": "重装守卫", "kind": "guard"}},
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
            (self.folder / "modules" / (name + ".json")).write_text(json.dumps(data))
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
        self.assertIn("guard.patrol_distance = %d\n" % guard["patrol"]["default"], lab)
        self.assertIn("guard.cooldown_ticks = %d\n" % guard["cooldown"]["default"], lab)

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

    def test_bad_modules(self):
        guard = {"label": "x", "type": "int", "default": 1, "edit": "any"}
        for change, text in [
            ({"catalog": 2}, "version 2 is not supported"),
            ({"module": "other"}, "needs its file name"),
            ({"owner": ""}, "needs its file name"),
            ({"schema_versions": [2]}, "cannot set schema_versions"),
            ({"kinds": {"guard": {}}}, "kinds guard is already registered"),
            ({"extend": {"guard": {"patrol": guard}}}, "guard.patrol is already registered"),
            ({"extend": {"guard": {"id": guard}}}, "guard.id is already registered"),
            ({"extend": {"ghost": {"speed": guard}}}, "unknown kind ghost"),
            ({"extend": {"room": {"dark": {"label": "x", "type": "bool", "required": True, "edit": "any"}}}}, "room.dark needs a default"),
            ({"extend": {"guard": {"speed": {**guard, "unit": "mph"}}}}, "guard.speed: unknown unit mph"),
            ({"extend": {"guard": {"speed": {**guard, "default": "fast"}}}}, "guard.speed: default 'fast' is not of type int"),
            ({"extend": {"guard": {"speed": {**guard, "edit": "ai"}}}}, "guard.speed: needs a label"),
            ({"extend": {"guard": {"speed": {**guard, "maximum": 3}}}}, "guard.speed: unknown field maximum"),
            ({"extend": {"guard": {"leader": {**guard, "ref": "ghost"}}}}, "guard.leader: refers to unknown kind ghost"),
            ({"templates": {"ghost": {"label": "x", "kind": "ghost"}}}, "template ghost: unknown kind"),
        ]:
            with self.subTest(text):
                found = self.problems(hazards={**HAZARDS, **change})
                self.assertTrue(any(text in line for line in found), found)

    def test_two_modules_cannot_claim_one_name(self):
        found = self.problems(hazards=HAZARDS, traps={"catalog": 1, "module": "traps", "owner": "ED15", "kinds": HAZARDS["kinds"]})
        self.assertEqual(found, ["traps: kinds spike_strip is already registered"])

    def test_bad_core(self):
        core = copy.deepcopy(CORE)
        core["kinds"]["pad"].update(layer="terrain", shape="circle")
        core["kinds"]["guard"]["properties"]["patrol"]["default"] = -1
        found = "\n".join(self.problems(core))
        for text in ("pad: needs a label", "pad: unknown object layer terrain", "guard.patrol: default -1 is outside 1 to 240"):
            self.assertIn(text, found)
        self.assertIn("version 9", self.problems({**CORE, "catalog": 9})[0])

    def test_values(self):
        guard = catalog.load()["kinds"]["guard"]["properties"]
        room = catalog.load()["room"]["properties"]
        name = catalog.load()["properties"]["id"]
        for spec, good, bad in [
            (guard["patrol"], [1, 12, 7.5, 240], [0, -1, 241, "12", True, None, float("nan")]),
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
