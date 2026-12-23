"""Black-box tests of comparing plans: tools/level/compare.py with the real game, no screen.

It runs from the temporary copy that test_level_play.py sets up. The maps are made from
levels/demo.tmj (one screen is 240 px wide), the expected values follow from their geometry,
tools/level/REVIEW.md and task ED08."""
import contextlib
import json
import os
from pathlib import Path
import shlex
import shutil
import signal
import subprocess
import sys
import time
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import test_level_play as game  # noqa: E402
import test_level_check as layout  # noqa: E402

needs_game = game.needs_game
A, B, C, D = ("intro.guard-" + name for name in "abcd")


def setUpModule():
    game.setUpModule()


def tearDownModule():
    game.tearDownModule()


# --- requests ------------------------------------------------------------------------

def selection(*objects, **extra):
    return {"schema_version": 1, "selection_id": "arena", "room": "intro", "objects": list(objects or (A, B)), **extra}


def move(name, before, after):
    return {"op": "move", "id": name, "before": before, "after": after}


def patrol(name, before, after):
    return {"op": "set", "id": name, "field": "patrol", "before": before, "after": after}


def add(name, at):
    return {"op": "add", "id": name, "kind": "guard", "at": at}


def remove(name, before):
    return {"op": "remove", "id": name, "before": before}


def group(name, *ops, **more):
    return {"id": name, "reason": "试一下", "ops": list(ops), **more}


def revision(map_path, chosen):
    path = game.folder("selection") / "selection.json"
    path.write_text(json.dumps(chosen))
    done = subprocess.run([sys.executable, "-B", str(game.REPO / "tools/level/context.py"), str(map_path),
                           "--selection", str(path), "--json"], capture_output=True, timeout=30)
    return json.loads(done.stdout)["context"]["base_revision"]


def request(map_path, *plans, chosen=None):
    """A request whose plans are lists of groups, or (groups, ticked ones)."""
    chosen = chosen or selection()
    base = revision(map_path, chosen)
    found = []
    for label, plan in zip("AB", plans):
        groups, ticked = plan if isinstance(plan, tuple) else (plan, None)
        found.append({"label": label, "proposal": {"schema_version": 1, "base_revision": base, "selection_id": "arena",
                                                   "groups": groups}, **({} if ticked is None else {"groups": ticked})})
    return {"schema_version": 1, "selection": chosen, "plans": found}


# In the demo without guard B: each of these leaves two guards, both together put three on a screen.
THIRD = [group("c", add(C, [84, 144])), group("d", add(D, [126, 144]))]  # apart from guard A and each other
SHIFT = [group("shift", move(A, [168, 144], [184, 144]), patrol(A, 12, 8))]
FEWER = [group("fewer", remove(B, [432, 80]))]


# --- running -------------------------------------------------------------------------

def command(map_path, request_path, *args):
    return [sys.executable, "-B", str(game.REPO / "tools/level/compare.py"), str(map_path), "--request", str(request_path), *map(str, args)]


class Case(unittest.TestCase):
    def setUp(self):
        self.temp, self.home = game.folder("tmp"), game.folder("home")

    def save_request(self, value):
        path = game.folder("request") / "request.json"
        path.write_bytes(value if isinstance(value, bytes) else json.dumps(value, ensure_ascii=False).encode())
        return path

    def run_compare(self, map_path, wanted, *args, stdin=None, env=(), request_path=None):
        """One run, which must leave no temporary file, no process, and the map and the request as they were."""
        path = request_path or self.save_request(wanted)
        files = [p for p in (Path(map_path), Path(path)) if str(map_path) != "-" or p != Path(map_path)]
        files = [p for p in files if p.is_file()]
        before = [(p.read_bytes(), p.stat().st_mtime_ns) for p in files]
        done = game.finish(command(map_path, path, *args), game.environment(self.home, TMPDIR=str(self.temp), **dict(env)), stdin, limit=60)
        self.assertNotIn(b"Traceback", done.stderr, done.stderr.decode(errors="replace"))
        self.assertEqual([(p.read_bytes(), p.stat().st_mtime_ns) for p in files], before, "an input was written")
        self.assertEqual(list(self.temp.iterdir()), [], "left in the temporary folder")
        self.assertEqual(layout.leftovers(str(self.temp)), [])
        return done

    def result(self, map_path, wanted, *args, code=0, **more):
        done = self.run_compare(map_path, wanted, "--json", *args, **more)
        self.assertEqual(done.returncode, code, done.stdout.decode() + done.stderr.decode())
        return json.loads(done.stdout.decode().splitlines()[-1])

    def refused(self, result):
        """A comparison that was not made."""
        self.assertFalse(result["ok"], result)
        self.assertTrue(result["text"] and result["errors"], result)
        for error in result["errors"]:
            self.assertTrue(error["text"], error)
        self.assertNotIn("plans", result)

    def names(self, findings):
        return [(f["rule"], f["level"], sorted(f["objects"])) for f in findings]


@needs_game
class Plans(Case):
    def test_one_plan(self):
        source = game.save(game.demo())
        out = game.folder("out") / "candidates"
        result = self.result(source, request(source, SHIFT), "-o", out)
        self.assertEqual((result["ok"], result["findings"], result["digest"]), (True, [], game.exported(source)[1]))
        plan, = result["plans"]
        self.assertEqual((plan["label"], plan["ok"], plan["findings"], plan["new"], plan["eased"], plan["gone"]),
                         ("A", True, [], [], [], []))
        self.assertEqual([(c["id"], c["field"], c["after"]) for c in plan["proposal"]["changes"]],
                         [(A, "at", [184, 144]), (A, "patrol", 8)])
        self.assertEqual(sorted(p.name for p in out.iterdir()), ["plan-1.tmj"])
        self.assertEqual(plan["map"], str(out / "plan-1.tmj"))
        # the candidate is the map with exactly this, and has the digest that was promised
        made, _ = game.exported(out / "plan-1.tmj")
        expected = json.loads(game.exported(source)[0])
        guard = next(o for o in expected["rooms"][0]["objects"] if o["id"] == A)
        guard["at"] = [184, 144]
        guard["properties"]["patrol"] = 8
        self.assertEqual(json.loads(made), expected)
        self.assertEqual(game.exported(out / "plan-1.tmj")[1], plan["proposal"]["digest"])

    def test_two_plans_without_a_folder_and_for_people(self):
        source = game.save(game.demo())
        wanted = request(source, SHIFT, FEWER)
        result = self.result(source, wanted)
        self.assertEqual([(p["label"], p["ok"], "map" in p) for p in result["plans"]], [("A", True, False), ("B", True, False)])
        self.assertEqual([c["op"] for c in result["plans"][1]["proposal"]["changes"]], ["remove"])
        done = self.run_compare(source, wanted)
        self.assertEqual(done.returncode, 0, done.stderr)
        for part in ("方案 A", "方案 B", "intro.guard-b"):
            self.assertIn(part, done.stdout.decode())

    def test_groups_that_crowd_a_screen_only_together(self):
        data = game.demo()
        layout.remove(data, "guard-b")
        source = game.save(data)
        out = game.folder("out")
        result = self.result(source, request(source, THIRD, (THIRD, ["c"]), chosen=selection(A)), "-o", out, code=1)
        both, only = result["plans"]
        self.assertEqual((result["ok"], both["ok"], only["ok"]), (True, False, True), result)
        self.assertTrue(both["proposal"]["ok"], "the proposal itself is fine")
        self.assertEqual(self.names(both["new"]), [("crowd", "fail", [A, C, D])])
        self.assertIn("不能采纳", both["text"])
        self.assertEqual((only["new"], only["gone"]), ([], []))
        self.assertEqual([c["id"] for c in only["proposal"]["changes"]], [C])
        other = self.result(source, request(source, (THIRD, ["d"]), chosen=selection(A)))
        self.assertEqual((other["plans"][0]["ok"], other["plans"][0]["new"]), (True, []))

    def row(self, *guards):
        """A flat floor of 960 px with a guard at each x, and a selection of all of them."""
        data = layout.bare(60, 10, [(0, 9, 60)], (920, 144), keep=["guard-a"])
        (first, x), *others = guards
        self.assertEqual(first, "a")
        game.find(data["layers"][0], "guard-a")["x"] = x
        for name, x in others:
            layout.add_guard(data, "guard-" + name, x)
        return game.save(data), selection(*["intro.guard-" + name for name, _ in guards])

    def test_another_crowded_screen_is_new(self):
        source, chosen = self.row(("a", 150), ("c", 195), ("d", 240))
        far = [group("far", *[add("intro.guard-" + name, [x, 144]) for name, x in zip("efg", (630, 675, 720))])]
        result = self.result(source, request(source, far, chosen=chosen), code=1)
        self.assertEqual(self.names(result["findings"]), [("crowd", "fail", [A, C, D])])
        plan, = result["plans"]
        there = ["intro.guard-" + name for name in "efg"]
        self.assertEqual((plan["ok"], self.names(plan["new"]), plan["eased"], plan["gone"]),
                         (False, [("crowd", "fail", there)], [], []))

    def test_a_crowd_with_fewer_guards_is_eased(self):
        source, chosen = self.row(("a", 150), ("c", 195), ("d", 240), ("e", 285))
        three = [group("three", remove("intro.guard-e", [285, 144]))]
        two = [group("two", remove("intro.guard-e", [285, 144]), remove(D, [240, 144]))]
        result = self.result(source, request(source, three, two, chosen=chosen))
        first, second = result["plans"]
        self.assertEqual((first["ok"], first["new"], self.names(first["eased"]), first["gone"]),
                         (True, [], [("crowd", "fail", [A, C, D])], []))
        self.assertIn("减轻 1", first["text"])
        self.assertEqual((second["ok"], second["new"], second["eased"], self.names(second["gone"])),
                         (True, [], [], [("crowd", "fail", [A, C, D, "intro.guard-e"])]))

    def test_a_crowd_that_was_a_risk_and_is_seen_now_is_new(self):
        data = layout.spread()
        source = game.save(data)
        # short patrols, so that they can come close without standing in each other
        closer = [group("closer", *[patrol(name, 90, 12) for name in (A, B, C)],
                        move(C, [348, 144], [200, 144]), move(B, [546, 144], [250, 144]))]
        result = self.result(source, request(source, closer, chosen=selection(A, B, C)), code=1)
        self.assertEqual(self.names(result["findings"]), [("crowd", "risk", [A, B, C])])
        plan, = result["plans"]
        self.assertEqual((plan["ok"], self.names(plan["new"]), plan["gone"]), (False, [("crowd", "fail", [A, B, C])], []))

    def meeting(self, start, *ends):
        """Guards a, c, d at `start`, one plan for each of `ends`; {label: (new, eased, gone)}
        of what is told about guards in each other."""
        names = "acd"[:len(start)]
        source, chosen = self.row(*zip(names, start))
        plans = [[group("to", *[move("intro.guard-" + n, [a, 144], [b, 144]) for n, a, b in zip(names, start, end) if a != b])]
                 for end in ends]
        result = self.result(source, request(source, *plans, chosen=chosen))
        return [tuple(len([f for f in plan[key] if f["rule"] == "close"]) for key in ("new", "eased", "gone"))
                for plan in result["plans"]]

    def test_guards_deeper_in_each_other_are_new_and_less_so_eased(self):
        # 42 px apart is where they start to meet
        self.assertEqual(self.meeting([200, 241], [200, 208]), [(1, 0, 0)])  # 1 px to 34 px
        self.assertEqual(self.meeting([200, 208], [200, 230], [200, 250]), [(0, 1, 0), (0, 0, 1)])

    def test_other_pairs_of_the_same_guards_are_new(self):
        # first a meets c and c meets d; then d stands between them, so that a meets d and no
        # longer c, which is told as new and as gone; in the other plan c and d leave each other
        self.assertEqual(self.meeting([200, 230, 260], [200, 260, 230], [200, 230, 290]),
                         [(1, 0, 1), (0, 1, 0)])

    def test_a_guard_with_one_more_or_one_less_fault(self):
        def at(x):
            data = layout.walled(6, 7, 8)
            game.find(data["layers"][0], "guard-a")["x"] = x
            return game.save(data)
        # behind the wall a guard at x 168 cannot be shot; at 160 it walks into the wall as well
        for start, end, worse in (168, 160, True), (160, 168, False):
            with self.subTest(worse=worse):
                source = at(start)
                wanted = request(source, [group("to", move(A, [start, 144], [end, 144]))])
                result = self.result(source, wanted, code=int(worse))
                before, = result["findings"]
                plan, = result["plans"]
                after, = plan["findings"]
                fewer, more = (before, after) if worse else (after, before)
                self.assertLess(set(fewer["failed"]), set(more["failed"]), "the sample is not what it should be")
                self.assertEqual((plan["ok"], plan["new"], plan["eased"], plan["gone"]),
                                 (False, [after], [], plan["gone"]) if worse else (True, [], [after], []))
                if not worse:
                    done = self.run_compare(source, wanted)
                    self.assertIn("减轻", done.stdout.decode())

    def test_guards_of_the_same_name_are_told_apart(self):
        source = game.save(layout.lowered())  # "守卫 B" is below its floor
        twin = [group("twin", {**add(C, [120, 144]), "name": "守卫 B"})]
        plan, = self.result(source, request(source, twin))["plans"]
        self.assertEqual((plan["ok"], plan["new"], plan["eased"], plan["gone"]), (True, [], [], []), plan)

    def test_findings_that_go_away_stay_or_only_change(self):
        source = game.save(layout.lowered())  # guard B is 16 px below its floor
        fix = [group("fix", move(B, [432, 96], [432, 80]))]
        still = [group("still", move(B, [432, 96], [430, 96]))]
        elsewhere = [group("other", move(A, [168, 144], [184, 144]))]
        result = self.result(source, request(source, fix, still))
        self.assertEqual(self.names(result["findings"]), [("guard", "fail", [B])])
        fixed, same = result["plans"]
        self.assertEqual((fixed["ok"], fixed["new"], self.names(fixed["gone"])), (True, [], [("guard", "fail", [B])]))
        self.assertIn("消除 1", fixed["text"])
        # same rule, level, object and title, so neither new nor gone
        self.assertEqual((same["ok"], same["new"], same["gone"]), (True, [], []))
        self.assertEqual(self.names(same["findings"]), [("guard", "fail", [B])])
        other, = self.result(source, request(source, elsewhere))["plans"]
        self.assertEqual((other["ok"], other["new"], other["gone"]), (True, [], []), "what was there before does not block")

    def test_a_new_risk_is_told_but_does_not_block(self):
        data = layout.spread()
        names = (A, B, C)
        for name in names:
            game.setp(game.find(data["layers"][0], name.split(".")[1]), "patrol", 12, "float")
        source = game.save(data)
        wide = [group("wide", *[patrol(name, 12, 90) for name in names])]
        result = self.result(source, request(source, wide, chosen=selection(*names)))
        plan, = result["plans"]
        self.assertEqual(result["findings"], [])
        self.assertEqual((plan["ok"], self.names(plan["new"])), (True, [("crowd", "risk", [A, B, C])]), plan)
        self.assertIn("多出 1", plan["text"])

    def test_a_room_that_cannot_be_checked_is_told(self):
        data = layout.two_rooms()
        other = data["layers"][1]
        objects = game.layer(other, "objects")
        objects["objects"] = [item for item in objects["objects"] if item is not game.find(other, "start")]
        source = game.save(data)
        words = "还没有出生点"
        for room, mentioned in ("side", True), ("intro", False):
            with self.subTest(room):
                chosen = selection(room + ".guard-a", room=room)
                wanted = request(source, [group("on", move(room + ".guard-a", [168, 144], [176, 144]))], chosen=chosen)
                result = self.result(source, wanted)
                self.assertEqual([(f["level"], f["room"]) for f in result["findings"] if f["rule"] == "unchecked"], [("note", "side")])
                plan, = result["plans"]
                self.assertEqual((plan["ok"], words in plan["text"]), (True, mentioned), plan["text"])

    def test_proposals_that_fail_in_part(self):
        source = game.save(game.demo())
        good = group("good", move(A, [168, 144], [184, 144]))
        bad = group("bad", move(B, [400, 80], [384, 80]))  # that is not where it is
        out = game.folder("out")
        result = self.result(source, request(source, [good, bad], ([good, bad], ["good"])), "-o", out, code=1)
        whole, part = result["plans"]
        self.assertEqual((result["ok"], whole["ok"], part["ok"]), (True, False, True), result)
        self.assertIn("conflict", [e["code"] for e in whole["proposal"]["errors"]])
        self.assertNotIn("map", whole)
        self.assertEqual(sorted(p.name for p in out.iterdir()), ["plan-2.tmj"])

    def test_no_group_chosen(self):
        source = game.save(game.demo())
        out = game.folder("out")
        result = self.result(source, request(source, (SHIFT, [])), "-o", out, code=1)
        plan, = result["plans"]
        self.assertEqual((plan["ok"], plan["text"]), (False, "没有选中任何一组"))
        self.assertEqual(list(out.iterdir()), [])

    def test_unsaved_map_from_standard_input(self):
        data = game.demo()
        game.find(data["layers"][0], "guard-a")["x"] = 184  # moved by hand, not saved
        draft = game.save(data)
        folder = game.REPO / "levels"
        wanted = request(draft, [group("on", move(A, [184, 144], [190, 144]))])
        out = game.folder("out")
        result = self.result("-", wanted, "--base", folder, "-o", out, stdin=draft.read_bytes())
        self.assertEqual((result["plans"][0]["ok"], result["digest"]), (True, game.exported(draft)[1]))
        self.assertEqual(game.exported(out / "plan-1.tmj")[1], result["plans"][0]["proposal"]["digest"])

    def test_nothing_is_overwritten(self):
        source = game.save(game.demo())
        wanted = request(source, SHIFT)
        out = game.folder("out")
        (out / "plan-1.tmj").write_bytes(b"keep")
        self.refused(self.result(source, wanted, "-o", out, code=1))
        self.assertEqual((out / "plan-1.tmj").read_bytes(), b"keep")
        # the copy of the original is not made there, so a file of that name does not matter
        out = game.folder("out")
        (out / "original.tmj").write_bytes(b"keep")
        self.result(source, wanted, "-o", out)
        self.assertEqual((out / "original.tmj").read_bytes(), b"keep")

    def test_playtests_do_not_count(self):
        data = layout.bare(40, 20, [(0, 9, 20), (0, 19, 40)], (600, 304), keep=["guard-a"])
        source = game.save(data)  # a blind drop that only a playtest can judge
        wanted = request(source, [group("shift", move(A, [168, 144], [176, 144]))], chosen=selection(A))
        without = self.result(source, wanted)
        self.assertEqual(self.names(without["findings"]), [("blind", "risk", [])])
        # a playtest of the original that saw the landing early enough, as in test_level_check
        air = {"type": "tick", "room": "intro", "camera": [300, 160], "guards": {}, "player": [500, 280]}
        lines = [{"type": "start", "schema_version": 2, "digest": game.exported(source)[1]},
                 {**air, "tick": 7, "on": "floor", "player": [318, 144]}, *[{**air, "tick": 8 + i} for i in range(20)],
                 {**air, "tick": 28, "on": "floor", "player": [500, 304]}]
        session = game.REPO / "build/play/20260101-000000-000"
        session.mkdir(parents=True)
        self.addCleanup(shutil.rmtree, game.REPO / "build/play", True)
        (session / "record.jsonl").write_text("".join(json.dumps(line) + "\n" for line in lines))
        result = self.result(source, wanted)
        self.assertEqual(self.names(result["findings"]), [("blind", "risk", [])], "the record was used for the original")
        self.assertEqual((result["plans"][0]["new"], result["plans"][0]["gone"]), ([], []))


@needs_game
class Replay(Case):
    """--replay: the keys of one playtest, a walk into guard A, on the map and on every plan."""

    @classmethod
    def setUpClass(cls):
        cls.source = game.save(game.demo())
        run = game.Run(cls.source, game.keys(150, "move_right"))
        cls.record, cls.hits = run.session / "record.jsonl", run.result["hits"]
        cls.plans = request(cls.source, FEWER, [group("gone", remove(A, [168, 144]))])

    def replay(self, record, wanted=None, *args, code=0):
        path = Path(record)
        before = path.is_file() and (path.read_bytes(), path.stat().st_mtime_ns)
        result = self.result(self.source, wanted or self.plans, "--replay", path, *args, code=code)
        self.assertEqual(path.is_file() and (path.read_bytes(), path.stat().st_mtime_ns), before, "the record was written")
        return result

    def key(self, hits):
        return [(hit["tick"], hit["by"], hit["cause"]) for hit in hits]

    def test_every_map_is_played_with_the_same_keys(self):
        out = game.folder("out")
        sessions = set((game.REPO / "build/play").glob("*"))
        result = self.replay(self.record, None, "-o", out)
        self.assertEqual(set((game.REPO / "build/play").glob("*")), sessions, "a comparison is no playtest to keep")
        without_b, without_a = result["plans"]
        for played in result["played"], without_b["played"], without_a["played"]:
            self.assertEqual(sorted(played), ["cleared", "deaths", "hits", "ok", "text", "ticks"])
            self.assertEqual((played["ok"], played["ticks"]), (True, 150))
        self.assertEqual(self.key(result["played"]["hits"]), self.key(self.hits))
        self.assertIn(A, [hit["by"] for hit in self.hits], "the keys should walk into guard A")
        # guard B is far away, so only the plan without guard A plays differently
        self.assertEqual(self.key(without_b["played"]["hits"]), self.key(self.hits))
        self.assertEqual(without_a["played"]["hits"], [])
        self.assertIn("受击 %d 次" % len(self.hits), result["played"]["text"])
        for hit in self.hits[:3]:
            self.assertIn(str(hit["tick"]), result["played"]["text"])
        self.assertEqual((result["played"]["cleared"], len(result["played"]["deaths"])), (False, 0))
        self.assertIn("没有走到出口", result["played"]["text"])
        self.assertIn("受击 0 次", without_a["played"]["text"])
        # the same as a playtest of the candidate
        alone = game.Run(out / "plan-2.tmj", self.record)
        self.assertEqual((alone.result["hits"], alone.result["ticks"]), ([], 150))

    def test_for_people_and_only_the_plans_that_can_be_made(self):
        done = self.run_compare(self.source, self.plans, "--replay", self.record)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(done.stdout.decode().count("按键对照"), 3)
        self.assertIn("按键对照  原稿，", done.stdout.decode())
        wrong = [group("wrong", move(B, [400, 80], [384, 80]))]
        result = self.replay(self.record, request(self.source, wrong, FEWER), code=1)
        broken, fine = result["plans"]
        self.assertNotIn("played", broken)
        self.assertEqual((result["played"]["ok"], fine["played"]["ok"]), (True, True))
        self.assertEqual(self.key(fine["played"]["hits"]), self.key(self.hits))
        self.assertNotIn("played", self.result(self.source, self.plans))

    def test_records_that_cannot_be_replayed(self):
        folder = game.folder("record")
        lines = self.record.read_bytes().splitlines(keepends=True)
        contents = {"not a record": b"\xff\xfe\x00\nnot json\n", "no ticks": lines[0], "a map": self.source.read_bytes()}
        paths = {"missing": folder / "no-such.jsonl"}
        one = {**self.plans, "plans": self.plans["plans"][:1]}
        for number, (name, content) in enumerate(contents.items()):
            paths[name] = folder / ("%d.jsonl" % number)
            paths[name].write_bytes(content)
        for name, path in paths.items():
            with self.subTest(name):
                result = self.replay(path, one)
                self.assertTrue(result["ok"], "the comparison itself is made")
                for played in [result["played"]] + [plan["played"] for plan in result["plans"]]:
                    self.assertEqual((played["ok"], "hits" in played), (False, False), played)
                    self.assertIn("不是试玩记录", played["text"])
                    self.assertIn(str(path), played["text"])

    def test_a_record_from_an_entrance_that_is_gone_or_cut_off(self):
        lines = self.record.read_text(encoding="utf-8").splitlines()
        folder = game.folder("record")
        start = {**json.loads(lines[0]), "entrance": "intro.nowhere"}
        (folder / "gone.jsonl").write_text("\n".join([json.dumps(start)] + lines[1:]) + "\n", encoding="utf-8")
        result = self.replay(folder / "gone.jsonl")
        for played in [result["played"]] + [plan["played"] for plan in result["plans"]]:
            self.assertFalse(played["ok"])
            self.assertIn("intro.nowhere 不是出生点", played["text"])
        ticks = [number for number, line in enumerate(lines) if '"tick"' in line and json.loads(line)["type"] == "tick"]
        (folder / "cut.jsonl").write_text("\n".join(lines[:ticks[20]]) + '\n{"type": "ti', encoding="utf-8")
        result = self.replay(folder / "cut.jsonl")
        self.assertEqual([plan["played"]["ticks"] for plan in result["plans"]] + [result["played"]["ticks"]], [20, 20, 20])


class Differences(unittest.TestCase):
    """compare.differences on findings written by hand."""

    @classmethod
    def setUpClass(cls):
        names = ("catalog", "validate", "export", "play", "context", "proposal", "check", "compare")
        saved = {name: sys.modules.pop(name) for name in names if name in sys.modules}
        sys.path.insert(0, str(game.ROOT / "tools/level"))
        try:
            import compare
        finally:
            sys.path.remove(str(game.ROOT / "tools/level"))
            for name in names:
                sys.modules.pop(name, None)
            sys.modules.update(saved)
        cls.differences = staticmethod(compare.differences)

    def guard(self, room="intro", title="t", **failed):
        return {"rule": "guard", "level": "fail", "room": room, "objects": [A], "title": title,
                "failed": {kind: ({"why": why} if why else {}) for kind, why in failed.items()}}

    def told(self, before, after):
        found = self.differences(before, after)
        return tuple(len(found[key]) for key in ("new", "eased", "gone"))

    def test_guards(self):
        both = self.guard(floor="", idle="miss")
        self.assertEqual(self.told([both], [self.guard(title="other words", floor="", idle="miss")]), (0, 0, 0))
        self.assertEqual(self.told([both], [self.guard(idle="miss")]), (0, 1, 0))
        self.assertEqual(self.told([self.guard(idle="miss")], [both])[0], 1)
        self.assertEqual(self.told([both], [self.guard(floor="", idle="blocked")])[0], 1)
        self.assertEqual(self.told([both], [self.guard("side", floor="", idle="miss")]), (1, 0, 1))
        self.assertEqual(self.told([both], []), (0, 0, 1))

    def test_landings_at_another_place_are_others(self):
        blind = lambda title: {"rule": "blind", "level": "risk", "room": "intro", "objects": [], "title": title}  # noqa: E731
        self.assertEqual(self.told([blind("(1, 2)")], [blind("(1, 2)")]), (0, 0, 0))
        self.assertEqual(self.told([blind("(1, 2)")], [blind("(3, 2)")]), (1, 0, 1))


class Requests(Case):
    """These stop before the game is needed."""

    def setUp(self):
        super().setUp()
        self.source = game.save(game.demo())

    def test_requests_that_are_not_understood(self):
        plan = {"label": "A", "proposal": {}}
        good = {"schema_version": 1, "selection": selection(), "plans": [plan]}
        without = lambda key: {name: value for name, value in good.items() if name != key}  # noqa: E731
        plans = lambda *changed: {**good, "plans": list(changed)}  # noqa: E731
        bad = {
            "not json": b"{", "not utf-8": b"\xff\xfe", "empty": b"", "a list": [], "a number": 3,
            "too deep": b"[" * 100000, "too large": b" " * (900 * 1024),
            "no version": without("schema_version"), "other version": {**good, "schema_version": 2},
            "version true": {**good, "schema_version": True},
            "no selection": without("selection"), "no plans": without("plans"), "extra field": {**good, "output": "x"},
            "no plan": plans(), "three plans": plans(plan, plan, plan), "plans an object": {**good, "plans": {}},
            "plan a text": plans("A"), "no label": plans({"proposal": {}}), "no proposal": plans({"label": "A"}),
            "label a number": plans({**plan, "label": 1}), "long label": plans({**plan, "label": "x" * 21}),
            "label with newline": plans({**plan, "label": "A\nB"}), "label half a letter": plans({**plan, "label": "\ud800"}),
            "plan with path": plans({**plan, "map": "x.tmj"}), "groups a text": plans({**plan, "groups": "c"}),
            "group a number": plans({**plan, "groups": [1]}), "group twice": plans({**plan, "groups": ["c", "c"]}),
        }
        for name, value in bad.items():
            with self.subTest(name):
                raw = value if isinstance(value, bytes) else json.dumps(value).encode()
                self.refused(self.result(self.source, raw, code=1))
        with self.subTest("for people"):
            done = self.run_compare(self.source, b"{")
            self.assertEqual(done.returncode, 1)
            self.assertIn("没有比较", (done.stdout + done.stderr).decode())
        for name, path in ("missing", self.temp.parent / "no-such.json"), ("a folder", self.source.parent):
            with self.subTest(name):
                self.refused(self.result(self.source, None, request_path=path, code=1))

    def test_map_that_cannot_be_read(self):
        wanted = {"schema_version": 1, "selection": selection(), "plans": [{"label": "A", "proposal": {}}]}
        broken = game.folder("map") / "broken.tmj"
        broken.write_text("{")
        for source in broken, broken.parent / "no-such.tmj":
            self.refused(self.result(source, wanted, code=1))

    def test_wrong_command_lines(self):
        path = self.save_request({})
        target = game.folder("out") / "file"
        target.write_bytes(b"keep")
        for args in (["--unknown"], ["-o", target], ["--tied"]):
            with self.subTest(args):
                self.assertEqual(self.run_compare(self.source, None, *args, request_path=path).returncode, 2)
        done = game.finish([sys.executable, "-B", str(game.REPO / "tools/level/compare.py"), str(self.source)],
                           game.environment(self.home), None)
        self.assertEqual(done.returncode, 2)
        self.assertEqual(target.read_bytes(), b"keep")


@needs_game
class Contents(Case):
    def test_selection_and_proposals_that_are_wrong(self):
        source = game.save(game.demo())
        good = request(source, SHIFT)
        proposal = good["plans"][0]["proposal"]
        plans = lambda **others: {**good, "plans": [{"label": label, **plan} for label, plan in zip("AB", others.values())]}  # noqa: E731
        cases = {
            "selection a text": {**good, "selection": "intro"},
            "selection of no room": {**good, "selection": selection(room="nowhere")},
            "proposal a text or empty": plans(a={"proposal": "x"}, b={"proposal": {}}),
            "old proposal or unknown group": plans(a={"proposal": {**proposal, "base_revision": "sha256:0"}},
                                                   b={"proposal": proposal, "groups": ["nope"]}),
        }
        for name, value in cases.items():
            with self.subTest(name):
                out = game.folder("out")
                result = self.result(source, value, "-o", out, code=1)
                for plan in result["plans"]:
                    self.assertFalse(plan["ok"])
                    self.assertTrue(plan["text"] and plan["proposal"]["errors"], plan)
                self.assertEqual(list(out.iterdir()), [])
        done = self.run_compare(source, cases["old proposal or unknown group"])
        self.assertEqual(done.returncode, 1)
        self.assertIn("方案 A", done.stdout.decode())

    def test_engine_that_fails(self):
        source = game.save(game.demo())
        engine = game.folder("engine") / "engine.sh"
        engine.write_text("#!/bin/sh\nexit 3\n")
        engine.chmod(0o755)
        for name in engine, engine.parent / "no-such-engine":
            out = game.folder("out")
            self.refused(self.result(source, request(source, SHIFT), "-o", out, env={"GODOT_BIN": str(name)}, code=1))


@needs_game
class Tied(Case):
    """As the editor calls it."""

    def setUp(self):
        super().setUp()
        self.drafts = game.REPO / "build/review"
        self.drafts.mkdir(parents=True, exist_ok=True)
        self.addCleanup(shutil.rmtree, self.drafts, True)

    def test_only_the_newest_20_folders_are_kept(self):
        old = ["20200101-000000-%03d" % i for i in range(25)]
        for name in old + ["kept-by-hand"]:
            (self.drafts / name).mkdir()
            (self.drafts / name / "result.json").write_text("{}")
        (self.drafts / "20200102-000000-000").mkdir()  # no result yet, and fresh: it may still run
        source = game.save(game.demo())
        wanted = self.save_request(request(source, SHIFT))
        new = self.drafts / "20990101-000000-000"
        child = subprocess.Popen(command(source, wanted, "-o", new, "--tied", "--json"), stdin=subprocess.PIPE,
                                 stdout=subprocess.PIPE, env=game.environment(self.home, TMPDIR=str(self.temp)))
        try:
            first = child.stdout.readline()
            self.assertEqual(json.loads(first), {"started": True})
            result = json.loads(child.stdout.readline())  # the input is still open
            self.assertEqual(child.wait(30), 0)
        finally:
            child.kill()
            child.stdin.close()
            child.stdout.close()
        self.assertTrue(result["ok"] and result["plans"][0]["ok"], result)
        self.assertEqual(sorted(p.name for p in self.drafts.iterdir()),
                         old[6:] + ["20200102-000000-000", new.name, "kept-by-hand"])
        self.assertEqual(sorted(p.name for p in new.iterdir()), ["plan-1.tmj", "result.json"])

    def test_folder_elsewhere_is_left_alone(self):
        source = game.save(game.demo())
        out = game.folder("out")
        done = self.run_compare(source, request(source, SHIFT), "-o", out, "--tied", "--json", stdin=None)
        self.assertEqual(json.loads(done.stdout.decode().splitlines()[0]), {"started": True})
        self.assertNotIn("result.json", [p.name for p in out.iterdir()])

    def test_closing_the_input_stops_it(self):
        self.stop(lambda child: child.communicate(timeout=20))  # closes the input

    @unittest.skipUnless(os.name == "posix", "needs signals")
    def test_being_terminated_leaves_no_folder(self):
        def terminate(child):
            child.terminate()
            child.wait(6)  # the input stays open meanwhile
            return child.communicate(timeout=20)
        self.stop(terminate, result=False)

    def stop(self, way, result=True):
        folder = game.folder("engine")
        up, engine = folder / "up", folder / "engine.sh"
        engine.write_text("#!/bin/sh\nexec %s -c %s \"$@\"\n" % (shlex.quote(sys.executable), shlex.quote(
            "import pathlib, time; pathlib.Path(%r).touch(); time.sleep(40)" % str(up))))
        engine.chmod(0o755)
        source = game.save(game.demo())
        out = self.drafts / "20990101-000000-000"
        child = subprocess.Popen(command(source, self.save_request(request(source, SHIFT)), "-o", out, "--tied", "--json"),
                                 stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                 env=game.environment(self.home, TMPDIR=str(self.temp), GODOT_BIN=str(engine)),
                                 start_new_session=os.name == "posix")
        try:
            end = time.monotonic() + 20
            while not up.exists() and time.monotonic() < end:
                time.sleep(0.05)
            self.assertTrue(up.exists(), "the engine did not start")
            stopped = time.monotonic()
            output, errors = way(child)
            self.assertLess(time.monotonic() - stopped, 10)
        finally:  # with the engine that it started
            with contextlib.suppress(ProcessLookupError):
                os.killpg(child.pid, signal.SIGKILL) if os.name == "posix" else child.kill()
        self.assertNotIn(b"Traceback", errors)
        self.assertEqual(child.returncode, 1)
        if result:
            self.assertFalse(json.loads(output.decode().splitlines()[-1])["ok"])
        end = time.monotonic() + 5
        while layout.leftovers(str(out)) and time.monotonic() < end:
            time.sleep(0.1)
        self.assertEqual(layout.leftovers(str(out)), [])
        self.assertEqual(list(self.temp.iterdir()), [])
        self.assertNotIn("original.tmj", [p.name for p in out.iterdir()])


if __name__ == "__main__":
    unittest.main()
