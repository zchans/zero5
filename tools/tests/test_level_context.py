"""Black-box tests of what an AI is told about a selection (tools/level/PROPOSALS.md).

Runs in a temporary copy of tools/level (without modules), levels and fixtures, so later
modules do not change the fixtures and nothing is written into the repository."""
import copy
import importlib
import json
from pathlib import Path
import re
import shutil
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_level_export import ROOT, change, command, find, group, layer, setp  # noqa: E402

FOLDER = "tools/tests/fixtures/proposal_move"
MODULES = ("catalog", "validate", "export", "play", "context", "proposal")


def setUpModule():
    global TEMP, REPO, FIXTURE, validate, export, context, proposal
    TEMP = tempfile.TemporaryDirectory()
    REPO = Path(TEMP.name, "repo").resolve()
    shutil.copytree(ROOT / "tools/level", REPO / "tools/level", ignore=shutil.ignore_patterns("modules", "__pycache__"))
    shutil.copytree(ROOT / "levels", REPO / "levels")
    shutil.copytree(ROOT / FOLDER, REPO / FOLDER)
    FIXTURE = REPO / FOLDER
    # Import the copy, without disturbing what other test files have imported.
    saved = {name: sys.modules.pop(name) for name in MODULES if name in sys.modules}
    sys.path.insert(0, str(REPO / "tools/level"))
    try:
        validate, export, context, proposal = (importlib.import_module(name) for name in ("validate", "export", "context", "proposal"))
    finally:
        sys.path.remove(str(REPO / "tools/level"))
        for name in MODULES:
            sys.modules.pop(name, None)
        sys.modules.update(saved)


def tearDownModule():
    TEMP.cleanup()


def fixture(name):
    return json.loads((FIXTURE / name).read_text(encoding="utf-8"))


def level_of(data, base=None):
    return json.loads(export.export(data, base or FIXTURE, "x")[0])


def draft(data=None):
    return context.Draft(data or fixture("map.tmj"), FIXTURE)


def embedded_tileset(image):
    return {**json.loads((REPO / "levels/greybox.tsj").read_text(encoding="utf-8")), "firstgid": 1, "image": image}


def east():
    return {"schema_version": 1, "selection_id": "arena-east", "room": "east", "objects": ["east.guard-a", "east.guard-b"]}


def build(data=None, selection=None, checked=None):
    return context.build(draft(data), selection or east(), checked)


def allowed(described):
    return {item["id"]: item["allowed"] for item in described["objects"]}


ALL = ["move", "remove", "set cooldown", "set patrol", "set template"]


class CommandTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name).resolve()

    def run_context(self, *args, **more):
        return command("context.py", *args, "--json", repo=REPO, **more)

    def test_fixture(self):
        source = (FIXTURE / "map.tmj").read_bytes()
        out = self.folder / "context.json"
        run = self.run_context(FIXTURE / "map.tmj", "--selection", FIXTURE / "selection.json", "-o", out)
        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
        result = json.loads(run.stdout)
        self.assertEqual(result["context"], fixture("context.json"))
        self.assertEqual(json.loads(out.read_bytes()), fixture("context.json"))
        self.assertTrue(result["shares"])
        self.assertEqual((FIXTURE / "map.tmj").read_bytes(), source)
        # an unsaved map that equals the file is the same map
        run = self.run_context("-", "--base", FIXTURE, "--selection", FIXTURE / "selection.json", stdin=source)
        self.assertEqual(json.loads(run.stdout)["context"], fixture("context.json"), run.stderr)

    def test_readable_output_lists_what_is_shared(self):
        run = command("context.py", FIXTURE / "map.tmj", "--selection", FIXTURE / "selection.json", repo=REPO)
        self.assertEqual(run.returncode, 0, run.stderr)
        for part in (fixture("context.json")["base_revision"], "east.guard-a", "arena-east"):
            self.assertIn(part, run.stdout.decode())

    def test_nothing_is_overwritten(self):
        other = self.folder / "old.json"
        other.write_bytes(b"keep")
        for out in (other, FIXTURE / "map.tmj", FIXTURE / "selection.json", self.folder, self.folder / "no/such.json"):
            before = out.read_bytes() if out.is_file() else None
            run = self.run_context(FIXTURE / "map.tmj", "--selection", FIXTURE / "selection.json", "-o", out)
            self.assertEqual(run.returncode, 1, (out, run.stderr))
            self.assertEqual([e["code"] for e in json.loads(run.stdout)["errors"]], ["unwritable"])
            self.assertEqual(out.read_bytes() if out.is_file() else None, before)

    def test_bad_input(self):
        broken = fixture("map.tmj")
        find(broken, "guard-a")["rotation"] = 90
        (self.folder / "selection.json").write_bytes(b"{")
        (self.folder / "large.json").write_bytes(json.dumps({**east(), "goal": "x"}).encode() + b" " * 256 * 1024)
        cases = [(["-", "--base", FIXTURE, "--selection", FIXTURE / "selection.json"], json.dumps(broken).encode(), "rotated"),
                 ([FIXTURE / "map.tmj", "--selection", self.folder / "selection.json"], None, "unreadable"),
                 ([FIXTURE / "map.tmj", "--selection", self.folder / "none.json"], None, "unreadable"),
                 ([FIXTURE / "map.tmj", "--selection", self.folder / "large.json"], None, "too-large"),
                 ([self.folder / "none.tmj", "--selection", FIXTURE / "selection.json"], None, "unreadable")]
        for args, stdin, code in cases:
            with self.subTest(code=code, args=args[0]):
                run = self.run_context(*args, "-o", self.folder / "out.json", stdin=stdin)
                self.assertEqual(run.returncode, 1, run.stderr)
                self.assertNotIn(b"Traceback", run.stderr)
                self.assertEqual(json.loads(run.stdout)["errors"][0]["code"], code)
                self.assertFalse((self.folder / "out.json").exists())
        self.assertEqual(self.run_context(FIXTURE / "map.tmj").returncode, 2)

    def test_tied_to_an_editor(self):
        run = self.run_context(FIXTURE / "map.tmj", "--selection", FIXTURE / "selection.json", "--tied")
        self.assertEqual(run.returncode, 0, run.stderr)
        first, rest = run.stdout.split(b"\n", 1)
        self.assertEqual(json.loads(first), {"started": True})
        self.assertEqual(json.loads(rest)["context"], fixture("context.json"))

    def test_privacy(self):
        data = fixture("map.tmj")
        data["tilesets"] = [{"firstgid": 1, "source": "secret-tileset.tsj"}]
        tileset = json.loads((REPO / "levels/greybox.tsj").read_text())
        tileset.update(name="secret-atlas", image="secret-art.png")
        folder = self.folder / "private-folder"
        folder.mkdir()
        (folder / "secret-tileset.tsj").write_text(json.dumps(tileset))
        shutil.copy(REPO / "levels/greybox.png", folder / "secret-art.png")
        (folder / "secret-draft.tmj").write_text(json.dumps(data), encoding="utf-8")
        session = "20261223-101010-001"
        checked = {"ok": False, "digest": export.digest(export.export(data, folder, "x")[0]), "source": str(folder / "secret-draft.tmj"),
                   "records": [str(folder / session / "record.jsonl")], "findings": [
                       {"rule": "blind", "level": "risk", "room": "east", "objects": ["east.guard-a"], "at": [304, 128], "title": "看不见落点",
                        "lines": ["实测　试玩 %s 第 30 帧离地" % session], "text": "看不见落点",
                        "played": {"record": str(folder / session / "record.jsonl"), "tick": 30}},
                       {"rule": "guard", "level": "fail", "room": "cellar", "objects": ["cellar.vault-keeper"], "at": [120, 128],
                        "title": "暗格看守打不到", "lines": ["估算　打不到"], "text": "暗格看守打不到"}]}
        (self.folder / "check.json").write_text(json.dumps(checked), encoding="utf-8")
        out = self.folder / "out.json"
        run = self.run_context(folder / "secret-draft.tmj", "--selection", FIXTURE / "selection.json",
                               "--check", self.folder / "check.json", "-o", out)
        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
        for told in (out.read_text(encoding="utf-8"), json.dumps(json.loads(run.stdout)["context"], ensure_ascii=False)):
            for secret in ("secret", "private-folder", str(self.folder), str(REPO), str(Path.home()), "greybox", ".tsj", ".png",
                           ".tmj", "record", session, "cellar", "vault", "地下金库", "暗格"):
                self.assertNotIn(secret, told)
        finding, = json.loads(out.read_bytes())["findings"]
        self.assertEqual((finding["rule"], finding["objects"], finding["lines"]), ("blind", ["east.guard-a"], ["实测　试玩第 30 帧离地"]))

    def test_an_exit_into_another_room(self):
        data = fixture("map.tmj")
        setp(find(data, "exit"), "target", "cellar.vault-start")
        hidden = copy.deepcopy(find(data, "start", 0))
        hidden.update(id=6, name="暗格入口")
        setp(hidden, "id", "vault-start")
        layer(data, "objects", 1)["objects"].append(hidden)
        data["nextobjectid"] = 7
        described = build(data)
        self.assertNotIn("cellar", json.dumps(described, ensure_ascii=False))
        self.assertEqual(described["nearby"]["objects"][0]["properties"]["target"], "其他房间")
        described = build(data, {**east(), "objects": ["east.exit"]})
        self.assertNotIn("cellar", json.dumps(described, ensure_ascii=False))
        setp(find(data, "exit"), "target", "east.start")
        self.assertEqual(build(data)["nearby"]["objects"][0]["properties"]["target"], "east.start")

    def test_check_of_another_map_or_nonsense(self):
        digest = draft().digest
        finding = {"rule": "note", "level": "note", "room": "east", "objects": [], "title": "a", "lines": []}
        (self.folder / "selection.json").write_text(json.dumps(east()))
        self.assertEqual(len(build(checked={"digest": digest, "findings": [finding]})["findings"]), 1)
        cases = [{"digest": "sha256:0", "findings": []}, {"findings": []}, {"digest": digest}, {"digest": digest, "findings": {}},
                 {"digest": digest, "findings": [1]}, {"digest": digest, "findings": [{}]},
                 {"digest": digest, "findings": [{"room": "east"}]}, {"digest": digest, "findings": [{**finding, "lines": 5}]},
                 {"digest": digest, "findings": [{**finding, "played": "x"}]}]
        for number, checked in enumerate(cases):
            with self.subTest(number=number, checked=checked):
                (self.folder / "check.json").write_text(json.dumps(checked))
                run = self.run_context(FIXTURE / "map.tmj", "--selection", self.folder / "selection.json", "--check", self.folder / "check.json")
                self.assertNotIn(b"Traceback", run.stderr)
                self.assertIn(run.returncode, (0, 1))
                if run.returncode:
                    self.assertIn([e["code"] for e in json.loads(run.stdout)["errors"]], (["other-level"],) if number < 4 else (["malformed"],))
                else:
                    self.assertGreaterEqual(number, 4)


class PermissionTest(unittest.TestCase):
    def test_by_default_everything_registered_for_an_ai(self):
        described = build()
        self.assertEqual(allowed(described), {"east.guard-a": ALL, "east.guard-b": ALL})
        self.assertEqual(described["area"], [0, 0, 480, 160])
        self.assertEqual(list(described["kinds"]), ["guard"])
        self.assertTrue(described["kinds"]["guard"]["add"])
        self.assertEqual((described["answer"]["limits"]["ops"], described["answer"]["limits"]["groups"]), (20, 10))

    def test_kinds_for_people(self):
        described = build(selection={**east(), "objects": ["east.start", "east.exit"]})
        self.assertEqual(allowed(described), {"east.start": [], "east.exit": []})
        for item in described["objects"]:
            self.assertEqual(set(item["refused"]), {"move", "remove"} | {"set " + name for name in item["properties"]})
        self.assertEqual(list(described["kinds"]), ["guard"])

    def test_operations_fields_and_locks(self):
        cases = [({"operations": ["move"]}, ["move"], ["move"], False),
                 ({"operations": ["add"]}, [], [], True),
                 ({"operations": ["set", "remove"]}, ["remove", "set cooldown", "set patrol", "set template"],
                  ["remove", "set cooldown", "set patrol", "set template"], False),
                 ({"fields": ["patrol"]}, ["move", "remove", "set patrol"], ["move", "remove", "set patrol"], True),
                 ({"fields": []}, ["move", "remove"], ["move", "remove"], True),
                 ({"locked": ["east.guard-a"]}, [], ALL, True),
                 ({"locked": ["east.guard-a.at"]}, ["set cooldown", "set patrol", "set template"], ALL, True),
                 ({"locked": ["east.guard-a.patrol", "east.guard-a.cooldown"]}, ["move", "set template"], ALL, True),
                 ({"locked": ["east.guard-a", "east.guard-a.at"]}, [], ALL, True),
                 ({"locked": ["east.guard-a.at", "east.guard-a"]}, [], ALL, True),
                 ({"area": [240, 0, 64, 128]}, ALL, [], True),
                 ({"area": [304, 128, 128, 32]}, ALL, ALL, True),
                 ({"area": [305, 0, 100, 160]}, [], [], True),
                 ({"area": [240, 0, 240, 127]}, [], [], True),
                 ({"objects": []}, None, None, True)]
        for extra, first, second, add in cases:
            with self.subTest(extra):
                described = build(selection={**east(), **extra})
                if first is not None:
                    self.assertEqual(allowed(described), {"east.guard-a": first, "east.guard-b": second})
                if "guard" in described["kinds"]:
                    self.assertEqual(described["kinds"]["guard"]["add"], add)
                else:
                    self.assertFalse(add)
                self.assertEqual(list(described["answer"]["operations"]), extra.get("operations", ["move", "set", "add", "remove"]))
        described = build(selection={**east(), "fields": ["patrol"], "limit": 3})
        self.assertEqual(list(described["kinds"]["guard"]["properties"]), ["patrol"])
        self.assertEqual(described["answer"]["limits"]["ops"], 3)

    def test_locked_layers_and_rooms(self):
        for edit, frozen, add in ((lambda m: change(layer(m, "objects"), locked=True), True, False),
                                  (lambda m: change(group(m), locked=True), True, False),
                                  (lambda m: change(layer(m, "links"), locked=True), False, True),
                                  (lambda m: change(layer(m, "terrain"), locked=True), False, True),
                                  (lambda m: change(group(m, 1), locked=True), False, True)):
            data = fixture("map.tmj")
            edit(data)
            described = build(data)
            self.assertEqual(allowed(described)["east.guard-a"], [] if frozen else ALL)
            self.assertEqual(described["kinds"]["guard"]["add"], add)

    def test_around_the_area(self):
        data = fixture("map.tmj")
        setp(group(data), "width", 960, "int")
        setp(group(data), "height", 640, "int")
        find(data, "exit")["x"] = 900
        described = build(data, {**east(), "objects": [], "area": [480, 320, 80, 32]})
        self.assertEqual(described["nearby"]["area"], [240, 160, 560, 352])
        self.assertEqual(described["nearby"]["objects"], [])
        self.assertEqual(described["nearby"]["terrain"], [])
        self.assertEqual(described["used_ids"], ["east.exit", "east.guard-a", "east.guard-b", "east.start"])
        described = build(data, {**east(), "objects": [], "area": [480, 0, 80, 32]})
        self.assertEqual(described["nearby"]["area"], [240, 0, 560, 192])
        self.assertEqual([item["id"] for item in described["nearby"]["objects"]], ["east.guard-a", "east.guard-b"])
        self.assertEqual(described["nearby"]["terrain"], [{"kind": "solid", "rect": [240, 128, 240, 32]}])

    def test_revision(self):
        first = build()["base_revision"]
        self.assertRegex(first, r"^sha256:[0-9a-f]{64}$")

        def revision(edit=None, selection=None):
            data = fixture("map.tmj")
            if edit:
                edit(data)
            return build(data, selection)["base_revision"]
        for edit in (lambda m: change(group(m), offsetx=480, offsety=0), lambda m: change(layer(m, "objects"), visible=False),
                     lambda m: change(group(m), locked=True), lambda m: m.update(tilesets=[embedded_tileset(str(REPO / "levels/greybox.png"))])):
            self.assertEqual(revision(edit), first)
        others = [revision(lambda m: change(find(m, "guard-a"), x=305)),
                  revision(lambda m: change(find(m, "vault-keeper", 1), x=121)),
                  revision(lambda m: change(find(m, "guard-b"), name="哨兵")),
                  revision(selection={**east(), "objects": ["east.guard-a"]}),
                  revision(selection={**east(), "goal": "改一改"}),
                  revision(selection={**east(), "locked": ["east.guard-b"]})]
        self.assertEqual(len({first, *others}), len(others) + 1)
        found = draft()
        found.registry["kinds"]["guard"]["properties"]["patrol"]["max"] = 100
        self.assertNotEqual(context.build(found, east())["base_revision"], first)

    def test_selections_that_cannot_be_used(self):
        cases = [({"schema_version": 2}, "schema-version"), ({"schema_version": "1"}, "schema-version"),
                 ({"schema_version": 1.0}, "schema-version"), ({"schema_version": True}, "schema-version"),
                 ({"allow_all": True}, "unknown-field"), ({"permissions": ["*"]}, "unknown-field"),
                 ({"selection_id": "A B"}, "malformed"), ({"room": "../east"}, "malformed"), ({"room": "west"}, "unknown-room"),
                 ({"objects": ["east.nobody"]}, "unknown-object"), ({"objects": ["cellar.vault-keeper"]}, "unknown-object"),
                 ({"objects": ["east.guard-a"] * 2}, "malformed"), ({"objects": "east.guard-a"}, "malformed"),
                 ({"area": [0, 0, 481, 160]}, "outside-room"), ({"area": [-1, 0, 100, 100]}, "outside-room"),
                 ({"area": [0, -1, 100, 100]}, "outside-room"), ({"area": [0, 0, 480, 161]}, "outside-room"),
                 ({"area": [0, 0, 0, 1]}, "outside-room"), ({"area": [0, 0, 1.5, 1]}, "malformed"), ({"area": [0, 0, 1]}, "malformed"),
                 ({"operations": []}, "malformed"), ({"operations": ["script"]}, "malformed"), ({"operations": [[]]}, "malformed"),
                 ({"fields": ["speed"]}, "unknown-property"), ({"locked": ["east.nobody"]}, "unknown-object"),
                 ({"locked": ["east.guard-a.speed"]}, "unknown-object"), ({"locked": ["east"]}, "unknown-object"),
                 ({"limit": 0}, "malformed"), ({"limit": 51}, "malformed"), ({"limit": True}, "malformed"),
                 ({"goal": "x" * 2001}, "malformed"), ({"goal": "a\u202eb"}, "malformed"), ({"goal": "a\x1bb"}, "malformed"),
                 ({"goal": " "}, "malformed")]
        for extra, code in cases:
            with self.subTest(extra=str(extra)[:80]):
                with self.assertRaises(validate.MapError) as raised:
                    build(selection={**east(), **extra})
                self.assertIn(code, [e["code"] for e in raised.exception.errors])
        for name in ("schema_version", "selection_id", "room"):
            with self.assertRaises(validate.MapError):
                build(selection={key: value for key, value in east().items() if key != name})
        self.assertEqual(build(selection={**east(), "goal": "第一行\n第二行" + "x" * 1900, "limit": 50})["answer"]["limits"]["ops"], 50)

    def test_goal_with_line_ends_and_tabs(self):
        goal = "第一行\r\n\t第二行"
        self.assertEqual(build(selection={**east(), "goal": goal})["goal"], goal)

    def test_the_map_is_not_changed(self):
        data = fixture("map.tmj")
        before = copy.deepcopy(data)
        context.build(context.Draft(data, FIXTURE), east())
        self.assertEqual(data, before)

    def test_the_rules_tell_what_the_game_does(self):
        scripts = ROOT / "prototype/scripts"
        text = {name: (scripts / (name + ".gd")).read_text(encoding="utf-8") for name in ("rmz_classic_enemy", "factory_guard", "feel_tuning")}

        def number(name, pattern):
            found = re.findall(pattern, text[name])
            self.assertEqual(len(found), 1, pattern)
            return float(found[0])

        enemy, tuning = (lambda pattern: number("rmz_classic_enemy", pattern)), (lambda pattern: number("feel_tuning", pattern))
        aim, shot = enemy(r"_set_state\(&\"fire\", (\d+), 0\)"), enemy(r"HUNTER_SHOT_TICK := (\d+)")
        pause = enemy(r"state_ticks <= 0:\n\t+cooldown_ticks = (\d+)\n\t+_set_state\(&\"patrol\"")
        shots = enemy(r"MAX_HP := \[(\d+),") / tuning(r"BUSTER_NORMAL_DAMAGE := (\d+)")
        told = "".join(context.RULES)
        for words, value in {
            "守卫以每秒 %g px": enemy(r"HUNTER_WALK_SPEED := ([\d.]+)"),
            "左右相距不超过 %g px": number("factory_guard", r"minf\(max_x, (\d+)\)"),
            "高低差不超过 %g px": number("factory_guard", r"minf\(max_y, (\d+)\)"),
            "瞄准 %g 帧": aim - shot,
            "上方 %g px": enemy(r"direction\) \* 13\.0, -([\d.]+)\)\)"),
            "飞出，每秒 %g px": enemy(r"direction\) \* ([\d.]+), 0\), Vector2\(float\(direction\) \* 13"),
            "至少隔 %g 帧": aim + pause,
            "玩家每秒跑 %g px": tuning(r"RUN_SPEED := ([\d.]+)"),
            "最快每 %g 帧一发": tuning(r"BUSTER_COOLDOWN_TICKS := (\d+)"),
            "一发，每秒飞 %g px": tuning(r"BUSTER_NORMAL_SPEED := ([\d.]+)"),
            "%g 发打倒": shots,
        }.items():
            self.assertIn(words % value, told)


if __name__ == "__main__":
    unittest.main()
