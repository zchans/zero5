"""Black-box tests of checking what an AI proposes (tools/level/PROPOSALS.md and ED07 in tasks/EDITOR.md).

Runs in the temporary copy that test_level_context sets up."""
import copy
import json
from pathlib import Path
import random
import sys
import tempfile
import unicodedata
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import test_level_context as shared  # noqa: E402
from test_level_context import embedded_tileset, fixture, level_of  # noqa: E402
from test_level_export import change, command, find, group, layer, setp  # noqa: E402

setUpModule, tearDownModule = shared.setUpModule, shared.tearDownModule

A, B = "east.guard-a", "east.guard-b"


def selection(**extra):
    return {"schema_version": 1, "selection_id": "arena-east", "room": "east", "objects": [A, B], **extra}


def move(name=A, before=(304, 128), after=(320, 128)):
    return {"op": "move", "id": name, "before": list(before), "after": list(after)}


def edit(field, before, after, name=A):
    return {"op": "set", "id": name, "field": field, "before": before, "after": after}


def add(name="east.guard-c", at=(360, 128), kind="guard", **more):
    return {"op": "add", "id": name, "kind": kind, "at": list(at), **more}


def remove(name=A, before=(304, 128)):
    return {"op": "remove", "id": name, "before": list(before)}


def one(*ops, name="g", **more):
    return {"id": name, "reason": "试一下", "ops": list(ops), **more}


def revision(data=None, chosen=None):
    return shared.context.build(shared.draft(data), chosen or selection())["base_revision"]


def answer(groups, data=None, chosen=None):
    chosen = chosen or selection()
    return {"schema_version": 1, "base_revision": revision(data, chosen), "selection_id": chosen["selection_id"], "groups": groups}


def check(*groups, data=None, wanted=None, **extra):
    """(result, map of the candidate) for these groups on the fixture map."""
    chosen = selection(**extra)
    return shared.proposal.check(shared.draft(data), chosen, answer(list(groups), data, chosen), wanted)


def every(result):
    return result["errors"] + [e for g in result.get("groups", []) for e in g["errors"]]


def codes(result):
    return {e["code"] for e in every(result)}


def objects(level):
    return {item["id"]: item for room in level["rooms"] for item in room["objects"]}


def node(data, name):
    return find(data, name.split(".")[1], ["east", "cellar"].index(name.split(".")[0]))


class Case(unittest.TestCase):
    def accepted(self, *groups, **more):
        result, candidate = check(*groups, **more)
        self.assertTrue(result["ok"], every(result))
        self.assertEqual(every(result), [])
        self.assertEqual(shared.export.digest(shared.export.export(candidate, shared.FIXTURE, "x")[0]), result["digest"])
        return result, candidate

    def refused(self, code, *groups, **more):
        result, candidate = check(*groups, **more)
        self.assertFalse(result["ok"])
        self.assertIsNone(candidate)
        self.assertIn(code, codes(result), every(result))
        return result


class CommandTest(Case):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name).resolve()
        self.source = (shared.FIXTURE / "map.tmj").read_bytes()
        self.addCleanup(lambda: self.assertEqual((shared.FIXTURE / "map.tmj").read_bytes(), self.source, "the map was written"))

    def save(self, name, value):
        path = self.folder / name
        path.write_bytes(value if isinstance(value, bytes) else json.dumps(value, ensure_ascii=False).encode())
        return path

    def run_proposal(self, *args, map_path=None, chosen=None, answered=None, **more):
        fixed = shared.FIXTURE
        return command("proposal.py", map_path or fixed / "map.tmj", "--selection", chosen or fixed / "selection.json",
                       "--proposal", answered or fixed / "proposal.json", *args, repo=shared.REPO, **more)

    def result(self, *args, **more):
        run = self.run_proposal(*args, "--json", **more)
        self.assertNotIn(b"Traceback", run.stderr)
        self.assertIn(run.returncode, (0, 1), run.stderr)
        result = json.loads(run.stdout)
        self.assertEqual(result["ok"], run.returncode == 0)
        for error in every(result):
            self.assertTrue(error["code"] and error["message"] and error["text"], error)
        return result

    def test_fixture(self):
        out = self.folder / "deeper/candidate.tmj"
        out.parent.mkdir()
        result = self.result("-o", out)
        self.assertTrue(result["ok"], result)
        self.assertEqual(result["output"], str(out))
        found, = result["groups"]
        self.assertEqual((found["id"], found["ok"], found["chosen"], found["needs"], found["in_view"]), ("delay-contact", True, True, [], [B]))
        changed, = result["changes"]
        self.assertEqual(found["changes"], result["changes"])
        for key, value in {"op": "move", "id": A, "name": "守卫 A", "kind": "guard", "tiled_id": 2, "field": "at",
                           "before": [304, 128], "after": [320, 128]}.items():
            self.assertEqual(changed[key], value, key)
        self.assertIn(A, changed["text"])

        # only one coordinate differs from the export of the map
        expected = level_of(fixture("map.tmj"))
        objects(expected)[A]["at"][0] = 320
        self.assertEqual(fixture("candidate_level.json"), expected)
        exported = self.folder / "level.json"
        run = command("export.py", out, "-o", exported, "--json", repo=shared.REPO, cwd=self.folder)
        self.assertEqual(run.returncode, 0, run.stdout)
        self.assertEqual(json.loads(exported.read_bytes()), expected)
        self.assertEqual(json.loads(run.stdout)["digest"], result["digest"])
        run = command("validate.py", out, repo=shared.REPO, cwd=self.folder)
        self.assertEqual(run.returncode, 0, run.stderr)

        # an existing file is never replaced, whatever it is
        for target in (out, shared.FIXTURE / "map.tmj", self.save("kept.tmj", b"keep")):
            before = target.read_bytes()
            result = self.result("-o", target)
            self.assertEqual([e["code"] for e in result["errors"]], ["unwritable"])
            self.assertNotIn("output", result)
            self.assertEqual(target.read_bytes(), before)
        self.assertEqual([e["code"] for e in self.result("-o", self.folder / "no/c.tmj")["errors"]], ["unwritable"])

    def test_without_output_and_readable(self):
        before = sorted(shared.REPO.rglob("*"))
        run = self.run_proposal()
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertIn(A, run.stdout.decode())
        self.assertEqual([p for p in sorted(shared.REPO.rglob("*")) if "__pycache__" not in p.parts], [p for p in before if "__pycache__" not in p.parts])
        run = self.run_proposal("--group", "nothing")
        self.assertEqual((run.returncode, run.stdout), (1, b""))
        self.assertTrue(run.stderr)

    def test_tied_to_an_editor(self):
        run = self.run_proposal("--tied", "--json")
        self.assertEqual(run.returncode, 0, run.stderr)
        first, rest = run.stdout.split(b"\n", 1)
        self.assertEqual(json.loads(first), {"started": True})
        self.assertTrue(json.loads(rest)["ok"])

    def test_usage(self):
        self.assertEqual(self.run_proposal("-o", self.folder / "out.json").returncode, 2)
        self.assertEqual(command("proposal.py", shared.FIXTURE / "map.tmj", repo=shared.REPO).returncode, 2)

    def test_unsaved_changes(self):
        draft = fixture("map.tmj")
        node(draft, A)["x"] = 296
        moved = json.dumps(draft, ensure_ascii=False).encode()
        run = command("proposal.py", "-", "--base", shared.FIXTURE, "--selection", shared.FIXTURE / "selection.json",
                      "--proposal", shared.FIXTURE / "proposal.json", "-o", self.folder / "out.tmj", "--json", repo=shared.REPO, stdin=moved)
        result = json.loads(run.stdout)
        self.assertEqual(run.returncode, 1, run.stderr)
        self.assertEqual([e["code"] for e in result["errors"]], ["stale", "conflict"])
        conflict = result["errors"][1]
        self.assertEqual((conflict["group"], conflict["step"], conflict["object"]), ("delay-contact", 1, A))
        self.assertIn("296", conflict["message"])
        self.assertFalse((self.folder / "out.tmj").exists())
        # a proposal for the draft fits the draft only
        answered = self.save("proposal.json", answer([one(move(before=(296, 128)))], draft, fixture("selection.json")))
        run = command("proposal.py", "-", "--base", shared.FIXTURE, "--selection", shared.FIXTURE / "selection.json",
                      "--proposal", answered, "--json", repo=shared.REPO, stdin=moved)
        self.assertEqual(run.returncode, 0, run.stdout)
        self.assertIn("stale", codes(self.result(answered=answered)))
        # a change elsewhere, without a conflict
        draft = fixture("map.tmj")
        node(draft, "cellar.vault-keeper")["x"] = 128
        result, candidate = shared.proposal.check(shared.draft(draft), fixture("selection.json"), fixture("proposal.json"))
        self.assertIsNone(candidate)
        self.assertEqual([e["code"] for e in result["errors"]], ["stale"])

    def test_forged_selection_and_context(self):
        answered = fixture("proposal.json")
        for extra, code in (({"selection_id": "arena-west"}, "other-selection"), ({"base_revision": "sha256:" + "0" * 64}, "stale"),
                            ({"selection": selection(locked=[])}, "unknown-field"), ({"objects": [A, B]}, "unknown-field"),
                            ({"area": [0, 0, 480, 160]}, "unknown-field"), ({"locked": []}, "unknown-field"),
                            ({"limit": 50}, "unknown-field")):
            result = self.result(answered=self.save("forged.json", {**answered, **extra}))
            self.assertFalse(result["ok"])
            self.assertIn(code, codes(result), extra)
        for place in ("groups", "ops"):
            forged = copy.deepcopy(answered)
            target = forged["groups"][0] if place == "groups" else forged["groups"][0]["ops"][0]
            target["allowed"] = ["set patrol"]
            self.assertIn("unknown-field", codes(self.result(answered=self.save("forged.json", forged))))
        # widening the selection makes the proposal old, and editing the context gives nothing
        widened = {**fixture("selection.json"), "locked": []}
        self.assertIn("stale", codes(self.result(chosen=self.save("wide.json", widened))))
        widened["allow_all"] = True
        self.assertIn("unknown-field", codes(self.result(chosen=self.save("wide.json", widened))))
        described = fixture("context.json")
        for item in described["objects"]:
            item.update(allowed=["set patrol", "move"], refused={})
        forged = {**answered, "groups": [one(edit("patrol", 12, 20))]}
        self.save("context.json", described)
        result = self.result(answered=self.save("forged.json", forged), cwd=self.folder)
        self.assertEqual(codes(result), {"locked"})

    def test_bad_files(self):
        valid = fixture("proposal.json")
        duplicate = json.dumps(valid).replace('"schema_version": 1', '"schema_version": 1, "schema_version": 1').encode()
        padded = json.dumps(valid).encode() + b" " * (256 * 1024)
        cases = [(b"", "unreadable"), (b"{", "unreadable"), (b"\xff\xfe{}", "unreadable"), (duplicate, "unreadable"),
                 (b"[" * 100000, "unreadable"), (b"[]", "malformed"), (b"null", "malformed"), (padded, "too-large")]
        for content, code in cases:
            path = self.save("bad.json", content)
            for more in ({"answered": path}, {"chosen": path}):
                result = self.result("-o", self.folder / "out.tmj", **more)
                self.assertEqual([e["code"] for e in result["errors"]], [code], (content[:20], more))
        self.assertTrue(self.result(answered=self.save("full.json", padded[:256 * 1024]))["ok"])
        self.assertEqual([e["code"] for e in self.result(answered=self.folder / "none.json")["errors"]], ["unreadable"])
        for version in (0, 2, "1", 1.0, True, None):
            for name, value in (("answered", valid), ("chosen", fixture("selection.json"))):
                result = self.result(**{name: self.save("bad.json", {**value, "schema_version": version})})
                self.assertEqual(codes(result), {"schema-version"}, (name, version))
        # the map comes first: what is wrong with it is told, not the proposal
        broken = fixture("map.tmj")
        node(broken, A)["rotation"] = 90
        result = self.result(map_path=self.save("broken.tmj", broken), answered=self.save("bad.json", b"{"))
        self.assertFalse(result["ok"])

    def test_the_candidate_keeps_an_embedded_tileset(self):
        data = fixture("map.tmj")
        data["tilesets"] = [embedded_tileset("atlas.png")]
        (self.folder / "atlas.png").write_bytes((shared.REPO / "levels/greybox.png").read_bytes())
        map_path = self.save("map.tmj", data)
        out = self.folder / "out/candidate.tmj"
        out.parent.mkdir()
        result = self.result("-o", out, map_path=map_path)
        self.assertTrue(result["ok"], result)
        run = command("validate.py", out, repo=shared.REPO)
        self.assertEqual(run.returncode, 0, run.stderr.decode())


class OperationTest(Case):
    def test_one_error_for_each_object(self):
        result = self.refused("outside-area", one(move(after=(460, 128)), edit("patrol", 12, 30)), area=[240, 0, 240, 160])
        self.assertEqual([(e["object"], e["group"]) for e in result["errors"]], [(A, "g")])

    def test_move_set_add_remove(self):
        result, candidate = self.accepted(one(move(), edit("cooldown", 75, 90), edit("patrol", 12, 24.0),
                                              add(properties={"cooldown": 0}, name="east.guard-c"), remove(B, (432, 128))))
        expected = level_of(fixture("map.tmj"))
        found = objects(expected)
        found[A].update(at=[320, 128], properties={"cooldown": 90, "patrol": 24, "template": "factory_guard"})
        del found[B]
        found["east.guard-c"] = {"id": "east.guard-c", "kind": "guard", "name": "守卫", "at": [360, 128],
                                 "properties": {"cooldown": 0, "patrol": 12, "template": "factory_guard"}}
        expected["rooms"][1]["objects"] = [found[name] for name in sorted(found) if name.startswith("east.")]
        self.assertEqual(level_of(candidate), expected)
        changes = result["changes"]
        self.assertEqual([(c["op"], c["id"], c["field"] or None, c["tiled_id"]) for c in changes[:3]],
                         [("move", A, "at", 2), ("set", A, "cooldown", 2), ("set", A, "patrol", 2)])
        self.assertEqual([(c["before"], c["after"]) for c in changes[:3]], [([304, 128], [320, 128]), (75, 90), (12, 24)])
        added, removed = changes[3:]
        self.assertEqual((added["op"], added["before"], added["after"]["at"], added["after"]["properties"]["cooldown"]), ("add", None, [360, 128], 0))
        self.assertEqual((removed["op"], removed["after"], removed["before"]["at"], removed["tiled_id"]), ("remove", None, [432, 128], 3))
        self.assertFalse(added["field"] or removed["field"])
        self.assertTrue(all(c["text"] and c["name"] and c["kind"] == "guard" for c in changes))
        # what is the default is not written into the map
        self.assertEqual([p["name"] for p in node(candidate, "east.guard-c")["properties"]], ["cooldown", "id"])
        self.assertEqual(node(candidate, "east.guard-c")["id"], 6)
        self.assertEqual(candidate["nextobjectid"], 7)

    def test_back_to_the_default_and_names(self):
        data = fixture("map.tmj")
        setp(node(data, A), "cooldown", 90, "int")
        _, candidate = self.accepted(one(edit("cooldown", 90, 75), add("east.sentry", (352, 128), properties={"patrol": 12}),
                                         {**add("east.lookout", (400, 128)), "name": "哨兵"}), data=data)
        self.assertEqual([p["name"] for p in node(candidate, A)["properties"]], ["id"])
        self.assertEqual([p["name"] for p in node(candidate, "east.sentry")["properties"]], ["id"])
        self.assertEqual(node(candidate, "east.lookout")["name"], "哨兵")
        self.assertEqual([node(candidate, "east." + name)["id"] for name in ("sentry", "lookout")], [6, 7])

    def test_whole_floats_are_the_same_value(self):
        self.accepted(one(edit("patrol", 12.0, 20)))
        _, candidate = self.accepted(one({**move(), "before": [304.0, 128], "after": [320, 128.0]}))
        self.assertEqual(level_of(candidate), fixture("candidate_level.json"))
        self.refused("no-change", one(edit("patrol", 12, 12.0)))
        self.refused("no-change", one(move(after=(304, 128))))
        self.refused("conflict", one(edit("cooldown", "75", 90)))
        self.refused("conflict", one(edit("patrol", None, 20)))

    def test_wrong_old_values(self):
        for op in (move(before=(303, 128)), edit("cooldown", 76, 90), remove(before=(304, 127))):
            result = self.refused("conflict", one(op))
            error = every(result)[0]
            self.assertEqual((error["group"], error["step"], error["object"]), ("g", 1, A))

    def test_invalid_templates_and_values(self):
        cases = [(edit("template", "factory_guard", "turret"), "property-value"), (edit("template", "factory_guard", 5), "property-type"),
                 (edit("template", "factory_guard", None), "property-type"), (edit("patrol", 12, 241), "property-value"),
                 (edit("patrol", 12, 0), "property-value"), (edit("patrol", 12, "20"), "property-type"),
                 (edit("cooldown", 75, 601), "property-value"), (edit("cooldown", 75, -1), "property-value"),
                 (edit("cooldown", 75, 80.5), "property-type"), (edit("cooldown", 75, True), "property-type"),
                 (edit("cooldown", 75, [90]), "property-type"), (edit("speed", 1, 2), "unknown-property"),
                 (edit("id", "guard-a", "guard-z"), "unknown-property"),
                 (add(properties={"template": "turret"}), "property-value"), (add(properties={"speed": 1}), "unknown-property"),
                 (add(properties={"cooldown": "1"}), "property-type"), (add(properties={"id": "other"}), "unknown-property"),
                 (add(kind="turret"), "unknown-kind"), (add(kind="factory_guard"), "unknown-kind"),
                 (add(kind="exit"), "not-allowed"), (add(kind="player_start"), "not-allowed"), (add(kind="pad"), "not-allowed"),
                 (add(name="east.guard-a"), "duplicate-id"), (add(name="east.exit"), "duplicate-id"),
                 (move("east.nobody"), "unknown-object"), (move("east.exit", (464, 128), (448, 128)), "not-selected")]
        for op, code in cases:
            with self.subTest(op=op):
                self.refused(code, one(op))
        self.refused("not-allowed", one(move("east.exit", (464, 128), (448, 128))), objects=["east.exit"])
        self.refused("not-allowed", one(remove("east.start", (40, 128))), objects=["east.start"])
        self.refused("not-allowed", one(edit("style", "hall", "drop", "east.exit")), objects=["east.exit"])

    def test_an_id_in_use_is_told_at_its_step(self):
        error = every(self.refused("duplicate-id", one(move(), add(name="east.exit"))))[0]
        self.assertEqual((error["step"], error["object"]), (2, "east.exit"))

    def test_what_shares_a_screen(self):
        # after the move guard-a patrols 308 to 332, a screen is 240 by 160
        for x, y, seen in ((583, 128, True), (584, 128, False), (432, 287, True), (432, 288, False)):
            data = fixture("map.tmj")
            setp(group(data), "width", 960, "int")
            setp(group(data), "height", 640, "int")
            node(data, B).update(x=x, y=y)
            result, _ = self.accepted(one(move()), data=data)
            self.assertEqual(result["in_view"], [B] if seen else [], (x, y))

    def test_what_the_selection_opens(self):
        self.refused("not-allowed", one(move()), operations=["set", "add", "remove"])
        self.refused("not-allowed", one(edit("cooldown", 75, 90)), operations=["move", "add", "remove"])
        self.refused("not-allowed", one(add()), operations=["move", "set", "remove"])
        self.refused("not-allowed", one(remove()), operations=["move", "set", "add"])
        self.refused("not-allowed", one(edit("cooldown", 75, 90)), fields=["patrol"])
        self.refused("not-allowed", one(add(properties={"cooldown": 1})), fields=["patrol"])
        self.accepted(one(edit("patrol", 12, 13), add(properties={"patrol": 9})), fields=["patrol"])
        self.refused("not-selected", one(move()), objects=[B])
        self.accepted(one(add()), objects=[])

    def test_locks(self):
        def locked(path):
            data = fixture("map.tmj")
            change({"room": group, "other": lambda m: group(m, 1)}.get(path, lambda m: layer(m, path))(data), locked=True)
            return data
        ops = [move(), edit("cooldown", 75, 90), add(), remove()]
        for place in ("objects", "room"):
            for op in ops:
                with self.subTest(place=place, op=op["op"]):
                    self.refused("locked", one(op), data=locked(place))
        for place in ("links", "terrain", "other"):
            self.accepted(one(move(), add()), data=locked(place))
        for op in (move(), edit("cooldown", 75, 90), remove()):
            self.refused("locked", one(op), locked=[A])
        self.accepted(one(move(B, (432, 128), (416, 128))), locked=[A])
        self.refused("locked", one(move()), locked=[A + ".at"])
        self.refused("locked", one(edit("patrol", 12, 20)), locked=[A + ".patrol"])
        self.accepted(one(edit("cooldown", 75, 90)), locked=[A + ".at", A + ".patrol"])
        self.accepted(one(move()), locked=[A + ".patrol"])
        for field in ("at", "patrol", "template"):
            result = self.refused("locked", one(remove()), locked=["%s.%s" % (A, field)])
            self.assertEqual(every(result)[0]["object"], A)
            # nor by taking it away and putting it back
            self.refused("locked", one(remove(), add(name=A)), locked=["%s.%s" % (A, field)])
        self.refused("duplicate-id", one(add(name=A, at=(320, 128))), locked=[A])
        self.refused("twice", one(remove(), name="first"), one(add(name=A), name="second", needs=["first"]))

    def test_locked_after_the_context_was_made(self):
        answered = answer([one(move())])
        for place in (lambda m: layer(m, "objects"), group):
            data = fixture("map.tmj")
            change(place(data), locked=True)
            result, candidate = shared.proposal.check(shared.draft(data), selection(), answered)
            self.assertIsNone(candidate)
            self.assertEqual(codes(result), {"locked"})
        result, candidate = shared.proposal.check(shared.draft(), selection(locked=[A]), answered)
        self.assertIsNone(candidate)
        self.assertIn("stale", codes(result))

    def test_area(self):
        area = [240, 0, 200, 128]
        # 440 is the right edge: the patrol reaches it from 428
        for op in (move(after=(428, 128)), move(after=(252, 128)), add(at=(252, 128)), add(at=(428, 128)), edit("patrol", 12, 64)):
            self.accepted(one(op), area=area)
        for op in (move(after=(251, 128)), move(after=(429, 128)), move(after=(239, 128)), move(after=(441, 128)),
                   move(after=(304, 129)), move(after=(320, 144)), add(at=(251, 128)), add(at=(429, 128)), add(at=(100, 128)),
                   add(at=(360, 144)), add(at=(360, 128), properties={"patrol": 120}), edit("patrol", 12, 65)):
            with self.subTest(op=op):
                self.refused("outside-area", one(op), area=area)
        # the point has to be inside even when the patrol would fit, and both before and after
        self.refused("outside-area", one(move(after=(304, 127))), area=[240, 128, 200, 32])
        self.refused("outside-area", one(move(B, (432, 128), (400, 128))), area=[240, 0, 160, 160])
        self.refused("outside-area", one(remove(B, (432, 128))), area=[240, 0, 160, 160])
        self.refused("outside-area", one(edit("cooldown", 75, 90, B)), area=[240, 0, 160, 160])
        self.refused("outside-area", one(add(name="cellar.guard-c", at=(120, 128))))
        self.refused("not-selected", one(move("cellar.vault-keeper", (120, 128), (128, 128))))

    def test_a_patrol_that_already_stuck_out(self):
        # guard-b patrols 420 to 444, past the right edge of this area: it may stay or shrink where it stands
        area = [240, 0, 195, 160]
        self.accepted(one(edit("cooldown", 75, 90, B)), area=area)
        self.accepted(one(edit("patrol", 12, 8, B)), area=area)
        self.refused("outside-area", one(edit("patrol", 12, 13, B)), area=area)
        self.refused("outside-area", one(move(B, (432, 128), (431, 128))), area=area)
        self.refused("outside-area", one(move(B, (432, 128), (432, 112))), area=area)
        self.accepted(one(move(B, (432, 128), (423, 112))), area=area)

    def test_errors_of_the_exporter(self):
        # the bottom edge is in the area but not in the room
        result = self.refused("outside-room", one(move(after=(304, 160))))
        error = result["groups"][0]["errors"][0]
        self.assertEqual((error["group"], error["object"]), ("g", A))

    def test_the_last_step_failing(self):
        with tempfile.TemporaryDirectory() as folder:
            for name, value in (("s", selection()), ("p", answer([one(move(), edit("cooldown", 75, 90), add(), remove(B, (1, 1)), name="bad"),
                                                                    one(edit("patrol", 12, 20), name="fine")]))):
                Path(folder, name).write_text(json.dumps(value), encoding="utf-8")
            out = Path(folder, "out.tmj")
            run = command("proposal.py", shared.FIXTURE / "map.tmj", "--selection", Path(folder, "s"), "--proposal", Path(folder, "p"),
                          "-o", out, "--json", repo=shared.REPO)
            result = json.loads(run.stdout)
            self.assertEqual(run.returncode, 1, run.stderr)
            self.assertFalse(out.exists())
        bad, fine = result["groups"]
        self.assertEqual((bad["ok"], fine["ok"], fine["errors"]), (False, True, []))
        self.assertEqual([(e["code"], e["group"], e["step"], e["object"]) for e in bad["errors"]], [("conflict", "bad", 4, B)])
        self.assertNotIn("digest", result)
        # the good group alone is taken, and nothing of the bad one comes with it
        result, candidate = check(one(move(), remove(B, (1, 1)), name="bad"), one(edit("patrol", 12, 20), name="fine"), wanted=["fine"])
        self.assertTrue(result["ok"], every(result))
        self.assertEqual(objects(level_of(candidate))[A]["at"], [304, 128])

    def test_field_of_an_error(self):
        error = every(self.refused("property-value", one(move(), edit("patrol", 12, 999))))[0]
        self.assertEqual((error["step"], error["object"], error["field"]), (2, A, "patrol"))
        self.assertTrue(error["pointer"].startswith("/groups/0/ops/1"), error)


class TextTest(Case):
    def test_an_added_object(self):
        result, candidate = self.accepted(one({**add("east.new-1", (360, 128), properties={"cooldown": 30, "patrol": 12}), "name": "守卫 B（east.guard-b）"}))
        told = result["changes"][0]["text"]
        self.assertRegex(told, r"^新增守卫 east\.new-1 在 \(360, 128\)")
        self.assertTrue(told.endswith("「守卫 B（east.guard-b）」"), told)
        self.assertIn("30", told[:told.index("「")])
        self.assertNotIn("巡逻", told)
        _, candidate = self.accepted(one({**add(), "name": ""}))
        self.assertEqual(node(candidate, "east.guard-c")["name"], "")

    def test_foreign_text_is_short(self):
        for op in ({**move(), "op": "x" * 9000}, {**move(), "y" * 9000: 1}, edit("template", "factory_guard", "z" * 9000),
                   edit("cooldown", "w" * 9000, 1), add(properties={"v" * 9000: 1})):
            result, _ = check(one(op))
            self.assertFalse(result["ok"])
            shared.proposal.tell(result)
            self.assertTrue(all(len(e["text"]) < 300 for e in every(result)), [len(e["text"]) for e in every(result)])

    def test_an_emoji_joined_from_two(self):
        reason = "\U0001F468\u200d\U0001F527 调整"
        result, _ = self.accepted({**one(move()), "reason": reason})
        self.assertEqual(result["groups"][0]["reason"], reason)


class GroupTest(Case):
    def groups(self):
        return (one(move(), name="first"), one(edit("cooldown", 75, 90), name="second", needs=["first"]),
                one(add(), name="third", needs=["second"]), one(edit("cooldown", 75, 30, B), name="alone"))

    def test_subset(self):
        result, candidate = self.accepted(*self.groups(), wanted=["alone"])
        self.assertEqual([(g["id"], g["chosen"], g["ok"]) for g in result["groups"]],
                         [("first", False, True), ("second", False, True), ("third", False, True), ("alone", True, True)])
        self.assertEqual([c["id"] for c in result["changes"]], [B])
        self.assertEqual(objects(level_of(candidate))[A], objects(level_of(fixture("map.tmj")))[A])
        result, _ = self.accepted(*self.groups(), wanted=["third", "second", "first"])
        self.assertEqual([c["op"] for c in result["changes"]], ["move", "set", "add"])
        self.assertEqual(sorted(result["groups"][2]["needs"]), ["first", "second"])

    def test_needs(self):
        result = self.refused("needs", *self.groups(), wanted=["third"])
        self.assertTrue(all(g["ok"] for g in result["groups"]))
        self.refused("needs", *self.groups(), wanted=["second", "third"])
        self.refused("unknown-group", one(move(), needs=["none"]))
        self.refused("unknown-group", one(move(), name="first", needs=["second"]), one(add(), name="second"))
        self.refused("unknown-group", one(move(), needs=["g"]))
        self.refused("unknown-group", one(move()), wanted=["other"])
        self.refused("duplicate-id", one(move()), one(add()))
        result, _ = check(one(move(before=(1, 1)), name="first"), one(add(), name="second", needs=["first"]))
        self.assertEqual([(g["ok"], [e["code"] for e in g["errors"]]) for g in result["groups"]], [(False, ["conflict"]), (False, ["needs"])])

    def test_the_same_place_twice(self):
        for first, second in ((move(), move(after=(336, 128))), (edit("cooldown", 75, 90), edit("cooldown", 75, 91)),
                              (remove(), move()), (move(), remove()), (edit("patrol", 12, 20), remove()), (add(), add(at=(400, 128)))):
            with self.subTest(first=first["op"], second=second["op"]):
                self.refused("twice", one(first, second))
                result = self.refused("twice", one(first, name="a"), one(second, name="b"))
                self.assertEqual([g["ok"] for g in result["groups"]], [True, True])
                for name in ("a", "b"):
                    self.accepted(one(first, name="a"), one(second, name="b"), wanted=[name])
        self.accepted(one(move(), name="a"), one(edit("cooldown", 75, 90), name="b"))
        self.refused("twice", one(move(), name="a"), one(move(), name="b", needs=["a"]))

    def test_each_fine_but_not_together(self):
        area = [240, 0, 240, 160]
        groups = (one(move(after=(460, 128)), name="a"), one(edit("patrol", 12, 30), name="b"))
        result = self.refused("outside-area", *groups, area=area)
        self.assertEqual([g["ok"] for g in result["groups"]], [True, True])
        for name in ("a", "b"):
            self.accepted(*groups, area=area, wanted=[name])

    def test_the_group_that_fails_is_the_one_named(self):
        groups = (one(move(after=(460, 128)), name="a"), one(edit("patrol", 12, 30), name="b", needs=["a"]))
        result = self.refused("outside-area", *groups, area=[240, 0, 240, 160])
        first, second = result["groups"]
        self.assertTrue(first["ok"])
        self.assertEqual([(e["code"], e["group"]) for e in second["errors"]], [("outside-area", "b")])

    def test_a_group_on_one_that_fails(self):
        # the second group would mend the patrol, but the first has to be fine by itself
        groups = (one(move(after=(470, 128)), name="a"), one(edit("patrol", 12, 8), name="b", needs=["a"]))
        result = self.refused("needs", *groups)
        first, second = result["groups"]
        self.assertEqual((first["ok"], second["ok"]), (False, False))
        self.assertEqual([(e["code"], e["group"]) for e in second["errors"]], [("needs", "b")])

    def test_limits(self):
        def steps(count):
            return [add("east.extra-%d" % n, (300 + n, 128)) for n in range(count)]
        self.accepted(one(*steps(20)))
        self.refused("too-many", one(*steps(21)))
        self.accepted(one(*steps(50)), limit=50)
        self.refused("too-many", one(*steps(51)), limit=50)
        self.refused("too-many", one(*steps(3)), limit=2)
        self.refused("too-many", one(*steps(2), name="a"), one(add("east.last"), name="b"), limit=2)
        many = [one(add("east.extra-%d" % n, (300 + n, 128)), name="g%d" % n) for n in range(11)]
        self.accepted(*many[:10])
        self.refused("too-many", *many)

    def test_shapes(self):
        cases = [[], [1], [{}], [one()], [one(move(), extra=1)], [one(move(), name="A B")], [{**one(move()), "reason": "x" * 201}],
                 [{**one(move()), "reason": " "}], [one(move(), needs="g")], [one(1)], [one({})], [one({**move(), "field": "patrol"})],
                 [one({key: value for key, value in move().items() if key != "before"})], [one(move(after=(1.5, 1)))],
                 [one({**move(), "after": [1]})], [one({**move(), "after": "1,2"})], [one(add(properties=[]))],
                 [one(add(name="guard-c"))], [one(add(name="east.guard.c"))], [one({**add(), "name": "x" * 41})],
                 [one({**add(), "before": [1, 2]})]]
        for groups in cases:
            with self.subTest(groups=str(groups)[:100]):
                result, candidate = shared.proposal.check(shared.draft(), selection(), answer(groups))
                self.assertIsNone(candidate)
                self.assertTrue(codes(result) & {"malformed", "unknown-field"}, every(result))
        for op in ("script", "exec", "", "Move", 1, ["move"], {"move": 1}):
            self.refused("unknown-operation", one({**move(), "op": op}))


HOSTILE = ["../../../etc/passwd", "/etc/passwd", "C:\\Windows\\system32\\x.dll", "file:///etc/passwd", "res://x.gd", "http://x.test/a",
           "$(touch pwned)", "; touch pwned", "`touch pwned`", "__import__('os').system('touch pwned')", "<script>alert(1)</script>",
           "[img]pwned[/img]", "%s%s%n", "a\x00b", "a\nb", "a\u202eb", "a\x1b[2Jb", "\ud800"]


class HostileTest(Case):
    def places(self, text):
        """(where, proposal) with this text in one place, and whether people may write it there."""
        base = answer([one(move())])

        def with_op(op):
            return {**base, "groups": [one(op)]}
        for key in ("base_revision", "selection_id"):
            yield key, {**base, key: text}, False
        for key in ("id", "ops"):
            yield key, {**base, "groups": [{**one(move()), key: text}]}, False
        yield "needs", {**base, "groups": [one(move(), needs=[text])]}, False
        yield "reason", {**base, "groups": [{**one(move()), "reason": text}]}, True
        for key in ("op", "id", "before", "after"):
            yield "move " + key, with_op({**move(), key: text}), False
        for key in ("field", "before", "after"):
            yield "set " + key, with_op({**edit("template", "factory_guard", "x"), key: text}), False
        for key in ("id", "kind", "at"):
            yield "add " + key, with_op({**add(), key: text}), False
        yield "add name", with_op({**add(), "name": text}), True
        yield "add properties", with_op(add(properties={text: 1})), False
        yield "add value", with_op(add(properties={"template": text})), False
        yield "unknown key", with_op({**move(), text: text}), False
        yield "unknown top", {**base, text: text}, False

    def test_paths_and_scripts_in_proposals(self):
        before = sorted(Path(shared.TEMP.name).rglob("*"))
        for text in HOSTILE:
            for where, answered, free in self.places(text):
                with self.subTest(where=where, text=text):
                    result, candidate = shared.proposal.check(shared.draft(), selection(), answered)
                    if candidate is not None:
                        self.assertTrue(free and text.isprintable(), every(result))
                        self.assertEqual([c["id"] for c in result["changes"]], [A] if where == "reason" else ["east.guard-c"])
                        self.assertEqual(candidate["tilesets"], fixture("map.tmj")["tilesets"])
                    shared.proposal.tell(result)
                    json.dumps(result)
        self.assertEqual(sorted(Path(shared.TEMP.name).rglob("*")), before)

    def test_nothing_hidden_is_told_back(self):
        for text in ("a\u202eb", "a\x1b[2Jb", "a\x9b2Jb", "a\nSECOND"):
            for where, answered, _ in self.places(text):
                with self.subTest(where=where, text=text):
                    result, _ = shared.proposal.check(shared.draft(), selection(), answered)
                    shared.proposal.tell(result)
                    told = shared.proposal.told(result)
                    self.assertEqual([c for c in told if c != "\n" and unicodedata.category(c) in ("Cc", "Cf")], [])
                    self.assertFalse(any(line.startswith("SECOND") for e in every(result) for line in e["text"].split("\n")))
                    self.assertFalse(any("\n" in e["text"] for e in every(result)))

    def test_paths_and_scripts_in_selections(self):
        for text in HOSTILE:
            for key, value in (("selection_id", text), ("room", text), ("objects", [text]), ("locked", [text]), ("fields", [text]),
                               ("operations", [text]), ("area", text), ("limit", text), ("goal", text), (text, 1)):
                with self.subTest(key=key, text=text):
                    try:
                        shared.context.build(shared.draft(), {**selection(), key: value})
                    except shared.validate.MapError:
                        continue
                    self.assertEqual(key, "goal")
                    self.assertTrue(text.replace("\n", "").isprintable())

    def test_a_map_with_a_wrong_next_object_number(self):
        for value in (None, "6", 1.5, -3, 1, 5):
            data = fixture("map.tmj")
            del data["nextobjectid"]
            if value is not None:
                data["nextobjectid"] = value
            with self.subTest(value=value):
                result, candidate = self.accepted(one(add(), add("east.guard-d", (400, 128))), data=data)
                ids = [o["id"] for room in candidate["layers"] for x in room["layers"] for o in x.get("objects", [])]
                self.assertEqual(len(set(ids)), len(ids))
                self.assertTrue(all(type(n) is int for n in ids), ids)
                self.assertGreater(candidate["nextobjectid"], max(ids))


def richer():
    """The fixture with more in the room: a pad, a guard that is not selected and one that is locked."""
    data = fixture("map.tmj")
    for number, own, x in ((6, "guard-c", 80), (7, "guard-d", 200), (8, "guard-e", 360)):
        extra = copy.deepcopy(find(data, "guard-a"))
        extra.update(id=number, name=own, x=x)
        setp(extra, "id", own)
        layer(data, "objects")["objects"].append(extra)
    data["nextobjectid"] = 9
    return data


class NothingElseTest(Case):
    def test_random_proposals(self):
        data = richer()
        chosen = selection(objects=[A, B, "east.guard-e"], area=[240, 0, 224, 144], locked=["east.guard-e.patrol", B + ".at"])
        draft, before = shared.draft(data), level_of(data)
        revised = revision(data, chosen)
        rng = random.Random(7007)
        names = [A, B, "east.guard-c", "east.guard-d", "east.guard-e", "east.exit", "east.start", "cellar.vault-keeper", "east.new-1", "east.new-2",
                 "cellar.new-1"]
        now = objects(before)
        fields = {"patrol": [1, 12, 20, 60, 200], "cooldown": [0, 75, 90, 600, 700], "template": ["factory_guard", "x"], "style": ["drop"]}

        def point():
            return [rng.choice((200, 239, 240, 252, 300, 320, 400, 440, 452, 464, 470)), rng.choice((64, 128, 128, 128, 145))]

        def operation():
            name = rng.choice(names)
            old = now.get(name, {"at": point(), "properties": {}})
            kind = rng.choice(("move", "set", "add", "remove"))
            if kind == "add":
                return add(rng.choice(names[-6:]), point(), rng.choice(("guard", "guard", "guard", "pad", "exit")))
            if kind == "remove":
                return remove(name, old["at"] if rng.random() < 0.9 else point())
            if kind == "move":
                return move(name, old["at"] if rng.random() < 0.9 else point(), point())
            field = rng.choice(list(fields))
            return edit(field, old["properties"].get(field, 0), rng.choice(fields[field]), name)
        taken = 0
        seen = set()
        for number in range(1500):
            groups = [one(*(operation() for _ in range(rng.choice((1, 1, 1, 2, 3)))), name="g%d" % n) for n in range(rng.choice((1, 1, 2)))]
            answered = {"schema_version": 1, "base_revision": revised, "selection_id": "arena-east", "groups": groups}
            result, candidate = shared.proposal.check(draft, chosen, answered)
            if candidate is None:
                self.assertFalse(result["ok"])
                continue
            taken += 1
            with self.subTest(number=number, groups=groups):
                after = level_of(candidate)
                self.assertEqual({k: v for k, v in before.items() if k != "rooms"}, {k: v for k, v in after.items() if k != "rooms"})
                self.assertEqual([{k: v for k, v in r.items() if k != "objects"} for r in before["rooms"]],
                                 [{k: v for k, v in r.items() if k != "objects"} for r in after["rooms"]])
                old, new = objects(before), objects(after)
                changed = {name for name in old.keys() | new.keys() if old.get(name) != new.get(name)}
                self.assertEqual(changed, {c["id"] for c in result["changes"]})
                for name in changed:
                    self.assertTrue(name in chosen["objects"] or name not in old and name.startswith("east."), name)
                    for item in filter(None, (old.get(name), new.get(name))):
                        x, y = item["at"]
                        self.assertTrue(item["kind"] == "guard" and 240 <= x <= 464 and 0 <= y <= 144, item)
                    if name in new:
                        x, way = new[name]["at"][0], new[name]["properties"]["patrol"]
                        self.assertTrue(240 <= x - way and x + way <= 464, new[name])
                if B in changed:
                    self.assertEqual(new[B]["at"], old[B]["at"])
                if "east.guard-e" in changed:
                    self.assertEqual(new["east.guard-e"]["properties"]["patrol"], 12)
                seen.update(c["op"] for c in result["changes"])
        self.assertEqual(seen, {"move", "set", "add", "remove"})
        self.assertGreater(taken, 25)
        self.assertEqual(data, richer())


JUNK = [None, True, False, 0, 1, -1, 1.5, 12.0, 10 ** 30, 1e308, float("nan"), float("inf"), "", " ", "x", "move", "east", A, "../x", "\x00",
        "\ud800", "\u202e", "\x9b", "x" * 5000, [], {}, [None], [1, 2], [[1], [2]], {"a": 1}, {"op": "move"}]


def deep(count, kind):
    value = 1
    for _ in range(count):
        value = [value] if kind else {"a": value}
    return value


def mutate(value, rng):
    target = value
    while True:
        keys = list(target) if isinstance(target, dict) else list(range(len(target)))
        if not keys:
            return
        key = rng.choice(keys)
        if isinstance(target[key], (dict, list)) and target[key] and rng.random() < 0.75:
            target = target[key]
        else:
            break
    what = rng.random()
    if what < 0.2:
        del target[key]
    elif what < 0.25 and isinstance(target, dict):
        target[rng.choice(["extra", "op", "needs", "script", "\ud800"])] = copy.deepcopy(rng.choice(JUNK))
    elif what < 0.3 and isinstance(target, list):
        target += [copy.deepcopy(target[key]) for _ in range(rng.choice((1, 30)))]
    else:
        target[key] = copy.deepcopy(rng.choice(JUNK))


class FuzzTest(Case):
    def setUp(self):
        self.draft = shared.draft()

    def judge(self, chosen, answered):
        result, candidate = shared.proposal.check(self.draft, chosen, answered)
        self.assertEqual(result["ok"], candidate is not None)
        shared.proposal.tell(result)
        shared.proposal.told(result).encode("utf-8", "replace")
        json.dumps(result, ensure_ascii=False).encode("utf-8", "backslashreplace")
        self.assertTrue(result["ok"] or result["errors"] or codes(result))

    def test_mutated_proposals_and_selections(self):
        valid = [fixture("selection.json") | {"locked": [B]},
                 [one(move(), edit("cooldown", 75, 90), name="a"), one(add(properties={"patrol": 20}), remove(B, (432, 128)), name="b", needs=["a"])]]
        answered = answer(valid[1], chosen=valid[0])
        rng = random.Random(3113)
        for number in range(2500):
            chosen, proposed = copy.deepcopy(valid[0]), copy.deepcopy(answered)
            for _ in range(rng.randint(1, 3)):
                mutate(chosen if number % 5 == 0 else proposed, rng)
            if number % 10 == 0:  # the mutated selection with a proposal that fits it
                try:
                    proposed["base_revision"] = shared.context.build(self.draft, chosen)["base_revision"]
                except shared.validate.MapError:
                    pass
            with self.subTest(number=number):
                self.judge(chosen, proposed)

    def test_bytes(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        path = Path(temp.name, "p.json")
        raw = json.dumps(answer([one(move())]), ensure_ascii=False).encode()
        rng = random.Random(9009)
        contents = [b'{"a": %s}' % (b"1" * 5000), b'{"a": 1e999999}', b"\xef\xbb\xbf" + raw, b'{"a": NaN}']
        for _ in range(600):
            mutated = bytearray(raw)
            for _ in range(rng.randint(1, 4)):
                at = rng.randrange(len(mutated))
                mutated[at:at + rng.choice((0, 1, 5))] = rng.choice((b"", b"\xff", b"\x00", b'"', b"{", b"}", b"[", b",", b"\\ud800", b"9" * 30))
            contents.append(bytes(mutated))
        for number, content in enumerate(contents):
            path.write_bytes(content)
            with self.subTest(number=number):
                try:
                    answered = shared.context.read(path, "提案")
                except shared.validate.MapError:
                    continue
                self.judge(selection(), answered)

    def test_deep_nesting(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        folder = Path(temp.name)
        (folder / "s.json").write_text(json.dumps(selection()))
        places = [("set", "before"), ("set", "after"), ("move", "op"), ("add", "properties"), ("move", "before")]
        for kind, key in places:
            for count in (50, 960, 985, 995, 3000, 60000):
                op = {"set": edit("patrol", 12, 20), "move": move(), "add": add()}[kind]
                op[key] = "@" if key != "properties" else {"patrol": "@"}
                text = json.dumps(answer([one(op)])).replace('"@"', "[" * count + "]" * count)
                (folder / "p.json").write_text(text)
                run = command("proposal.py", shared.FIXTURE / "map.tmj", "--selection", folder / "s.json",
                              "--proposal", folder / "p.json", "--json", repo=shared.REPO)
                with self.subTest(op=kind, key=key, count=count):
                    self.assertNotIn(b"Traceback", run.stderr, run.stderr[-300:])
                    self.assertEqual(run.returncode, 1)
                    self.assertFalse(json.loads(run.stdout)["ok"])


if __name__ == "__main__":
    unittest.main()
