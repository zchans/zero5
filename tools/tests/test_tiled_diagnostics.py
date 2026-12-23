"""Tests of the layout check of the map editor (tools/tiled/diagnostics.js), inside Tiled.

The harness is that of test_tiled_play.py: the scenario runs step by step while the real
tools/level/check.py and the engine work. GODOT_BIN is its small script, keys.ctl says
whether the engine works, fails or is slow."""
import json
import os
from pathlib import Path
import shlex
import shutil
import sys
import time
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from test_tiled_play import HARNESS, NO_TIMERS, PRELUDE, ROOT, Playing  # noqa: E402

COLORS = {"fail": 0xff4a4a, "risk": 0xffa928, "note": 0x7fb8ff}
ROLES = {"view": 0xffffff, "patrol": 0xffa928, "player": 0x4de0ff, "shot": 0xfff04d}  # "bad" has that of the level
LEVELS = {"error": "错误", "fail": "不合规则", "risk": "风险", "note": "提示"}

# What HARNESS does not have: the check instead of the playtest, and maps with findings.
CHECKS = r"""
const d = z.diagnostics;
const checkers = () => {
    const ps = new Process();
    ps.exec(PS, ["-eo", "args"]);
    return ps.readStdOut().split("\n").filter(line => line.indexOf(FOLDER) >= 0 && /check\.py|check_stage/.test(line)).length;
};
const checked = () => { until("check done", () => !d.running()); until("its processes gone", () => checkers() === 0); };
const drafts = () => File.exists(z.path("build/check"))
    ? File.directoryEntries(z.path("build/check"), File.Dirs | File.NoDotAndDotDot) : [];
const findings = () => Object.keys(widgets).filter(key => /^(▶ )?(错误|不合规则|风险|提示)　/.test(key));
// Finding number i, whichever of two pages it is on.
const PAGE = 5;
const turnTo = i => {
    const at = Object.keys(widgets).find(key => /^\d \/ \d$/.test(key));
    if (at && parseInt(at) - 1 !== Math.floor(i / PAGE)) press(i < PAGE ? "上一页" : "下一页");
};
const shownAt = i => findings()[i % PAGE];
const paint = (room, cells) => {
    const edit = z.layer(room, "terrain").edit();
    for (const [column, row] of cells) edit.setTile(column, row, room.map.tilesets[0].tile(5));
    edit.apply();
};
const wall = m => paint(z.rooms(m)[0], [[8, 6], [8, 7], [8, 8]]);  // between the start and guard A
const report = () => ({ status: d.status(), entries: d.last().entries.map(e => [e.level, e.title]) });
"""

CHECKING = r"""
var m, b, other, before, was, seen;
const entry = i => d.last().entries[i];
// Finding number i is clicked while the view is small and far away.
function clickOn(name, find) {
    let i;
    then("", () => {
        i = d.last().entries.findIndex(find);
        m.selectedObjects = [];
        const view = tiled.mapEditor.currentMapView;
        view.scale = 0.5; view.centerOn(3000, 2000);
        turnTo(i);
    });
    then("", () => press(shownAt(i)));
    then(name, () => {
        const e = entry(i), view = tiled.mapEditor.currentMapView, room = z.rooms(m).find(r => r.property("id") === e.room);
        const wanted = e.objects.map(id => obj(m, id));
        const points = e.at ? [e.at] : wanted.map(o => at(o));
        const mean = axis => points.reduce((sum, p) => sum + p[axis], 0) / points.length;
        const layer = a.tool.preview.layerAt(0), cell = layer.region().boundingRect, tile = layer.tileAt(cell.x, cell.y);
        const [x, y, w, h, color] = z.marks(m, room).slice(-1)[0];
        return { index: i, entry: e, room: e.room, selected: ids(m).sort(), objects: e.objects.slice().sort(),
            layer: m.currentLayer === z.layer(room, "terrain"), scale: view.scale,
            centre: [view.center.x, view.center.y], wanted: [room.offset.x + mean(0), room.offset.y + mean(1)],
            marks: z.rooms(m).map(r => z.marks(m, r)), entries: d.last().entries,
            text: e.text in widgets, arrow: shownAt(i).startsWith("▶ "),
            drawn: tile.image ? [tile.image.pixel(Math.round(x), Math.round(y)) >>> 0, (0xff000000 + color) >>> 0] : null };
    });
}

then("unsaved", () => {
    m = demo();
    wall(m);
    const room = z.rooms(m)[0];
    // two more on the screen of guard A, left of the wall; short patrols keep them apart
    for (const [id, x] of [["guard-c", 72], ["guard-d", 104]]) add(m, room, "guard", id, x, 144).setProperty("patrol", 4);
    b = a.addRoom(m, { id: "b", name: "b", width: 640, height: 160 });
    const floor = [];
    for (let c = 0; c < 40; c++) if (c < 12 || c >= 20) floor.push([c, 9]);
    paint(b, floor);
    add(m, b, "player_start", "b1", 40, 144);
    add(m, b, "guard", "g", 250, 80);  // nothing under its feet
    select(m, "intro.guard-b");
    m.currentLayer = z.layer(room, "objects");
    tiled.mapEditor.currentMapView.scale = 0.5;
    before = state(m);
    tiled.trigger("Zero5Check");
    return { running: d.running(), status: d.status(), drafts: drafts().length, same: state(m) === before,
        modified: m.modified };
});
checked();
then("listed", () => {
    const out = Object.assign(report(), { same: state(m) === before, modified: m.modified, drafts: drafts(),
        buttons: findings(), label: d.status() in widgets, chosen: d.chosen(), stale: d.stale() });
    out.marks = z.rooms(m).map(r => z.marks(m, r));
    out.entries_full = d.last().entries;
    // the last change is still the one that undo takes back
    const changed = content(m);
    m.undo(); out.undone = content(m) !== changed; m.redo(); out.redone = content(m) === changed;
    return out;
});
then("", () => { dialogs[0].geometry = Qt.rect(396, 420, 400, 900); d.show(); });  // it shrinks to what is in it
then("", () => {});
then("height", () => [dialogs[0].geometry.height]);
clickOn("in_first_room", e => e.room === "intro" && e.objects.length === 1);
clickOn("several", e => e.objects.length > 1);
clickOn("offset_room", e => e.room === "b" && e.objects.length === 1);
clickOn("no_object", e => !e.objects.length && e.at);
then("other_map_marks", () => [z.marks(demo(), z.rooms(tiled.activeAsset)[0]), b.offset.x + b.offset.y > 0]);

// --- what makes the findings stale ---
const wait = () => { let since; then("", () => { since = Date.now(); }); until("some time", () => Date.now() - since > 600); };
const look = () => { tiled.activeAsset = other; tiled.activeAsset = m; };
const said = () => Object.keys(widgets).some(k => k.startsWith("地图改过了，按 F7 重新检查"));
then("", () => { other = demo(); tiled.activeAsset = m; });
// The first one as a person notices it: the mouse over the canvas.
wait();
then("", () => { select(m, "intro.guard-a"); move(m, "intro.guard-a", 200); });
wait();
then("", () => a.hover(m, z.rooms(m)[0].offset.x + 40, z.rooms(m)[0].offset.y + 40, 0));
then("moved_by_mouse", () => [d.stale(), said()]);
then("", () => { m.undo(); look(); });
then("moved_back", () => [d.stale(), said()]);
const changes = {
    position: () => move(m, "intro.guard-a", 200),
    property: () => m.macro("p", () => obj(m, "intro.guard-a").setProperty("note", "x")),
    cell: () => paint(z.rooms(m)[0], [[2, 2]]),
    name: () => { z.rooms(m)[0].name = "renamed"; },
    start: () => m.setProperty("start", "intro.guard-a"),
    // Changes that the export would refuse.
    rotated: () => m.macro("r", () => { obj(m, "intro.guard-a").rotation = 45; }),
    flipped: () => {
        const layer = z.layer(z.rooms(m)[0], "terrain"), edit = layer.edit();
        edit.setTile(8, 8, layer.tileAt(8, 8), Tile.FlippedHorizontally);
        edit.apply();
    },
    layer_moved: () => m.macro("o", () => { z.layer(z.rooms(m)[0], "objects").offset = Qt.point(16, 0); }),
};
for (const name in changes) {
    then("", () => { changes[name](); look(); });
    then("changed_" + name, () => [d.stale(), said()]);
    then("", () => { m.undo(); look(); });
    then("undone_" + name, () => [d.stale(), said()]);
}
then("harmless", () => {
    const out = {};
    select(m, "intro.guard-a"); look(); out.selected = d.stale();
    m.macro("room", () => { b.offset = Qt.point(b.offset.x + 32, b.offset.y); }); look(); out.room_moved = d.stale();
    m.undo();
    other.setProperty("start", "intro.nothing"); look(); out.other_changed = d.stale();
    tiled.activeAsset = other;
    return out;
});
then("elsewhere", () => ({ said: said(), of: Object.keys(widgets).filter(k => k.startsWith("以下是 ")).length }));
then("", () => { press(findings()[0]); });
then("back", () => [tiled.activeAsset === m]);

// --- closing the panel, deleted objects, a closed map ---
then("", () => { d.pick(0); });
then("", () => { seen = findings(); dialogs[0].geometry = Qt.rect(33, 44, 420, 300); dialogs[0].close(); });
then("", () => { d.pick(0); });  // without a panel
then("", () => { tiled.trigger("Zero5CheckPanel"); });
then("reopened", () => ({ dialogs: dialogs.length, shown: dialogs[1].visible, x: dialogs[1].geometry.x,
    same: JSON.stringify(findings().map(k => k.replace("▶ ", ""))) === JSON.stringify(seen.map(k => k.replace("▶ ", ""))) }));
then("", () => {
    was = d.last().entries.findIndex(e => e.room === "b" && e.objects.length === 1);
    m.macro("remove", () => z.layer(b, "objects").removeObject(obj(m, "b.g")));
    select(m, "intro.guard-a");
    turnTo(was);
});
then("", () => press(shownAt(was)));
then("deleted", () => ({ status: d.status(), selected: ids(m), label: d.status() in widgets }));
then("", () => tiled.close(m));
then("closed", () => [d.last(), d.status(), findings()]);

// Without the mouse: undo is noticed by itself.
then("", () => { m = demo(); wall(m); tiled.trigger("Zero5Check"); });
checked();
then("", () => { m.undo(); });
until("it is noticed", () => said());
then("by_itself", () => [d.stale(), said(), z.marks(m, z.rooms(m)[0]).every(mark => mark[4] === 0xb0b0b0)]);
then("", () => tiled.close(m));

// --- a map with nothing to report, and one that is closed while it is checked ---
then("", () => { m = demo(); tiled.trigger("Zero5Check"); });
checked();
then("clean", () => ({ status: d.status(), entries: d.last().entries.length, buttons: findings(),
    label: d.status() in widgets }));
then("", () => { tiled.close(m); m = demo(); wall(m); tiled.trigger("Zero5Check"); tiled.close(m); });
checked();
then("closed_while_running", () => [d.last(), d.status(), findings(), drafts()]);
"""

# Export errors need no engine, so this is quick: 9 guards outside the room, two with one id.
ERRORS = r"""
var m, before;
then("", () => {
    m = demo();
    const room = z.rooms(m)[0];
    for (let i = 0; i < 9; i++) add(m, room, "guard", i < 2 ? "twin" : "g" + i, 5000 + 16 * i, 144).name = "n" + i;
    m.macro("start", () => m.setProperty("start", "intro.nothing"));
    before = state(m);
    tiled.trigger("Zero5Check");
});
checked();
const page = () => ({ buttons: findings().length, previous: widgets["上一页"].enabled, next: widgets["下一页"].enabled,
    label: Object.keys(widgets).filter(k => / \/ /.test(k)), arrows: findings().filter(k => k.startsWith("▶ ")).length });
then("first_page", () => Object.assign(page(), { total: d.last().entries.length, same: state(m) === before,
    levels: [...new Set(d.last().entries.map(e => e.level))], status: d.status(), drafts: drafts() }));
then("", () => press("下一页"));
then("second_page", page);
then("", () => press(findings()[0]));
then("picked_on_second", () => Object.assign(page(), { chosen: d.chosen() }));
then("", () => press("上一页"));
then("back_again", page);
then("by_number", () => {
    const out = [];
    d.last().entries.forEach((e, i) => {
        if (!e.tiled_id) return;
        m.selectedObjects = [];
        d.pick(i);
        out.push([e.code, m.selectedObjects.map(o => o.id).join() === String(e.tiled_id)]);
    });
    return out;
});
then("whole_map", () => {
    const i = d.last().entries.findIndex(e => !e.room && !e.object && !e.tiled_id);
    select(m, "intro.guard-b");
    const layer = m.currentLayer, status = d.status();
    d.pick(i);
    return { selected: ids(m), layer: m.currentLayer === layer, status: d.status() === status, chosen: d.chosen() === i };
});
then("", () => { tiled.close(m); m = demo(); m.macro("u", () => z.rooms(m)[0].removeProperty("width")); d.start(m); });
checked();
then("unsized", () => { d.pick(0); return "no message"; });
"""

# Starting again, stopping, and a playtest at the same time.
AGAIN = r"""
var m, first, kept;
const slow = () => { File.remove(FOLDER + "/slow"); mode("slow"); };
then("", () => { m = demo(); wall(m); slow(); tiled.trigger("Zero5Check"); });
until("the slow engine", () => File.exists(FOLDER + "/slow"));
then("", () => { first = d.last(); mode(FOLDER + "/walk.jsonl"); m.undo(); tiled.trigger("Zero5Check"); });
checked();
then("newest", () => Object.assign(report(), { first: first, drafts: drafts() }));
then("", () => { kept = d.last(); m.redo(); slow(); d.start(m); });
until("the slow engine", () => File.exists(FOLDER + "/slow"));
then("", () => d.stop());
then("stopping", () => [d.running()]);
until("its processes gone", () => checkers() === 0);
then("", () => {});
then("stopped", () => ({ status: d.status(), running: d.running(), kept: d.last() === kept, drafts: drafts() }));

then("", () => { keys("long"); p.start(m); });
until("game running", () => sessions().length === 1 && record(newest()).length > 30);
then("", () => tiled.trigger("Zero5Check"));
then("both", () => [d.running(), p.running()]);
checked();
then("beside_playtest", () => Object.assign(report(), { playing: p.running(), ticks: record(newest()).length }));
then("", () => p.stop());
idle();
then("playtest_after", () => ({ ending: p.last().result.ending, check: d.last().entries.length }));
"""

FAILURES = r"""
var m, before;
const use = name => { File.remove(FOLDER + "/py"); if (name) File.copy(FOLDER + "/" + name, FOLDER + "/py"); };
const failed = () => Object.assign(report(), { running: d.running(), same: state(m) === before,
    listed: findings().length });
then("no_program", () => {
    m = demo(); wall(m);
    before = state(m);
    tiled.trigger("Zero5Check");
    return { told: told.splice(0), running: d.running(), same: state(m) === before, drafts: drafts().length };
});
then("", () => d.show());
then("", () => press("检查关卡"));
then("no_program_panel", () => ({ status: d.status(), label: d.status() in widgets, running: d.running() }));
then("", () => { use("py.bad"); tiled.trigger("Zero5Check"); });
checked();
then("not_python", failed);
then("", () => { use("py.off"); mode("exit"); tiled.trigger("Zero5Check"); });
checked();
then("engine", failed);
then("", () => { mode(FOLDER + "/walk.jsonl"); tiled.trigger("Zero5Check"); });
checked();
then("recovers", failed);
then("leftovers", () => drafts());
"""

FALLBACK = r"""
var m;
then("", () => { m = tiled.activeAsset; wall(m); tiled.trigger("Zero5Check"); });
checked();
then("finished", () => Object.assign(report(), { refused: typeof zeroRefused === "boolean" && zeroRefused,
    drafts: drafts() }));
"""

QUIT = r"""
then("", () => tiled.trigger("Zero5Check"));
until("engine running", () => File.exists(FOLDER + "/engine-up"));
then("", () => { OUT("checking", [d.running(), checkers() > 1]); realOUT("done", 1); tiled.trigger("Quit"); });
"""


def processes(folder):
    """(pid, command line) of everything that still works for this folder."""
    found = []
    for path in Path("/proc").glob("[0-9]*/cmdline"):
        try:
            line = path.read_bytes().replace(b"\0", b" ").decode("utf-8", "replace")
        except OSError:
            continue
        if str(folder) in line:
            found.append((int(path.parent.name), line))
    return found


class Checking(Playing):
    @classmethod
    def replaced(cls):
        # check.py exports into TMPDIR; so the command line of the engine names our folder.
        # (Playing restores the environment afterwards.)
        os.environ["TMPDIR"] = str(cls.folder / "empty")
        return {}

    def test_nothing_keeps_running(self):
        self.assertEqual(processes(self.folder), [])


class Panel(Checking, unittest.TestCase):
    script = CHECKS + CHECKING

    def test_check_of_an_unsaved_map_changes_nothing(self):
        self.assertEqual(self.record("unsaved"), {
            "running": True, "status": "正在检查……", "drafts": 1, "same": True, "modified": True})
        record = self.record("listed")
        for key, value in {"same": True, "modified": True, "drafts": [], "label": True, "chosen": -1,
                           "stale": False, "undone": True, "redone": True}.items():
            self.assertEqual(record[key], value, key)

    def test_panel_lists_level_and_title(self):
        record = self.record("listed")
        short = lambda title: title if len(title) <= 30 else title[:29] + "…"
        self.assertEqual(record["buttons"], [LEVELS[level] + "　" + short(title) for level, title in record["entries"][:5]])
        titles = " ".join(title for _, title in record["entries"])
        for part in ("子弹被挡住", "守卫", "脚下没有地面", "看不见 (320, 144) 的落点"):
            self.assertIn(part, titles)

    def check_click(self, name, selected):
        record = self.record(name)
        self.assertEqual(record["selected"], record["objects"])
        self.assertEqual(len(record["selected"]) if selected < 2 else min(len(record["selected"]), 2), selected)
        self.assertEqual((record["layer"], record["text"], record["arrow"]), (True, True, True))
        self.assertGreaterEqual(record["scale"], 1)
        for found, wanted in zip(record["centre"], record["wanted"]):
            self.assertAlmostEqual(found, wanted, delta=2)
        self.assertRegex(record["entry"]["text"], "估算|模拟|待实测")
        return record

    def test_click_selects_and_centres(self):
        self.check_click("in_first_room", 1)
        self.check_click("several", 2)
        self.assertEqual(self.check_click("offset_room", 1)["room"], "b")
        self.assertEqual(self.check_click("no_object", 0)["selected"], [])

    def test_panel_is_as_high_as_what_is_in_it(self):
        height, = self.record("height")
        self.assertTrue(200 <= height < 420, height)

    def expected_marks(self, entries, chosen, room):
        found = []
        for index, entry in enumerate(entries):
            for role, x, y, w, h in entry.get("marks", []) if entry["room"] == room else []:
                if role != "bad" and index != chosen:
                    continue
                strength = 0 if role == "view" else 90 if index == chosen else 40
                found.append([x, y, w, h, ROLES.get(role, COLORS[entry["level"]]), strength])
        return found

    def test_marks_of_the_room_and_the_chosen_finding(self):
        record = self.record("listed")
        self.assertEqual(record["marks"], [self.expected_marks(record["entries_full"], -1, r) for r in ("intro", "b")])
        for name in ("in_first_room", "several", "offset_room", "no_object"):
            record = self.record(name)
            self.assertEqual(record["marks"], [self.expected_marks(record["entries"], record["index"], r)
                                               for r in ("intro", "b")], name)
        self.assertEqual(self.record("other_map_marks"), [[], True])

    def test_marks_are_drawn(self):
        for name in ("in_first_room", "offset_room", "no_object"):
            drawn = self.record(name)["drawn"]
            self.assertIsNotNone(drawn, "the preview has no image to read")
            self.assertEqual(*drawn)

    def test_changes_make_the_findings_stale_until_undone(self):
        self.assertEqual(self.record("moved_by_mouse"), [True, True])
        self.assertEqual(self.record("moved_back"), [False, False])
        self.assertEqual(self.record("by_itself"), [True, True, True])
        for name in ("position", "property", "cell", "name", "start", "rotated", "flipped", "layer_moved"):
            self.assertEqual(self.record("changed_" + name), [True, True], name)
            self.assertEqual(self.record("undone_" + name), [False, False], name)

    def test_selection_room_position_and_other_maps_do_not_matter(self):
        self.assertEqual(self.record("harmless"), {"selected": False, "room_moved": False, "other_changed": False})
        self.assertEqual(self.record("elsewhere"), {"said": False, "of": 1})
        self.assertEqual(self.record("back"), [True])

    def test_panel_opens_again_with_the_results(self):
        self.assertEqual(self.record("reopened"), {"dialogs": 2, "shown": True, "x": 33, "same": True})

    def test_deleted_object_and_closed_map_say_so(self):
        record = self.record("deleted")
        self.assertEqual(record, {"status": "b.g 已经不在地图里", "selected": ["intro.guard-a"], "label": True})
        self.assertEqual(self.record("closed"), [None, "", []])

    def test_no_findings(self):
        record = self.record("clean")
        self.assertTrue(record.pop("status").startswith("没有发现问题"))
        self.assertEqual(record, {"entries": 0, "buttons": [], "label": True})

    def test_map_closed_while_it_is_checked(self):
        self.assertEqual(self.record("closed_while_running"), [None, "检查的地图已经关闭", [], []])


class Errors(Checking, unittest.TestCase):
    script = CHECKS + ERRORS

    def test_errors_are_listed_in_pages(self):
        record = self.record("first_page")
        total = record.pop("total")
        self.assertTrue(10 < total <= 15, total)
        self.assertEqual(record.pop("status"), "没有检查，%d 处错误" % total)
        self.assertEqual(record, {"buttons": 5, "previous": False, "next": True, "label": ["1 / 3"], "arrows": 0,
                                  "same": True, "levels": ["error"], "drafts": []})
        second = {"buttons": 5, "previous": True, "next": True, "label": ["2 / 3"], "arrows": 0}
        self.assertEqual(self.record("second_page"), second)
        self.assertEqual(self.record("picked_on_second"), dict(second, arrows=1, chosen=5))
        self.assertEqual(self.record("back_again"), {
            "buttons": 5, "previous": False, "next": True, "label": ["1 / 3"], "arrows": 0})

    def test_click_selects_by_the_number_of_tiled(self):
        record = self.record("by_number")
        self.assertEqual([ok for _, ok in record], [True] * len(record))
        self.assertEqual([code for code, _ in record].count("duplicate-id"), 2)

    def test_error_about_the_whole_map_does_nothing(self):
        self.assertEqual(self.record("whole_map"), {
            "selected": ["intro.guard-b"], "layer": True, "status": True, "chosen": True})

    def test_error_about_an_unsized_room_can_be_clicked(self):
        self.assertEqual(self.record("unsized"), "no message")


class Again(Checking, unittest.TestCase):
    script = CHECKS + AGAIN

    def test_only_the_newest_check_counts(self):
        record = self.record("newest")
        self.assertIsNone(record["first"])
        self.assertTrue(record["status"].startswith("没有发现问题"), record["status"])
        self.assertEqual((record["entries"], record["drafts"]), ([], []))

    def test_stop(self):
        self.assertEqual(self.record("stopping"), [False])
        self.assertEqual(self.record("stopped"), {
            "status": "检查已停止", "running": False, "kept": True, "drafts": []})

    def test_check_and_playtest_at_the_same_time(self):
        self.assertEqual(self.record("both"), [True, 1])
        record = self.record("beside_playtest")
        self.assertEqual(record["playing"], 1)
        self.assertIn("子弹被挡住", record["entries"][0][1])
        self.assertEqual(self.record("playtest_after"), {"ending": "stopped", "check": len(record["entries"])})


class Failures(Checking, unittest.TestCase):
    script = CHECKS + FAILURES
    python = "py"  # not there until the scenario copies one

    @classmethod
    def prepare_python(cls):
        cls.make_program("py.off", 'exec %s "$@"\n' % shlex.quote(sys.executable))
        cls.make_program("py.bad", "echo this is not Python >&2\nexit 3\n")
        return {"ZERO5_PYTHON": str(cls.folder / "py")}

    def test_program_that_does_not_exist(self):
        record = self.record("no_program")
        self.assertEqual(len(record["told"]), 1)
        self.assertIn("没有找到 Python 3", record["told"][0])
        self.assertEqual((record["running"], record["same"]), (False, True))
        record = self.record("no_program_panel")
        self.assertIn("没有找到 Python 3", record["status"])
        self.assertEqual((record["label"], record["running"]), (True, False))

    def check(self, name, status, title):
        record = self.record(name)
        self.assertEqual(record["status"], status)
        (level, text), = record["entries"]
        self.assertEqual(level, "error")
        self.assertIn(title, text)
        self.assertEqual((record["running"], record["same"], record["listed"]), (False, True, 1))

    def test_program_that_is_not_python(self):
        self.check("not_python", "检查程序没有正常运行", "this is not Python")

    def test_engine_that_exits_with_an_error(self):
        self.check("engine", "没有检查，1 处错误", "代码 3")

    def test_the_next_check_works(self):
        self.assertIn("子弹被挡住", self.record("recovers")["entries"][0][1])

    def test_failed_starts_leave_no_copy(self):
        self.assertEqual(self.record("leftovers"), [])


class WithoutTimers(Checking, unittest.TestCase):
    script = CHECKS + FALLBACK

    @classmethod
    def replaced(cls):
        super().replaced()
        return {"tools/tiled/main.js": NO_TIMERS + (ROOT / "tools/tiled/main.js").read_text(encoding="utf-8")}

    def test_a_check_still_ends(self):
        record = self.record("finished")
        self.assertIn("子弹被挡住", record["entries"][0][1])
        self.assertEqual((record["refused"], record["drafts"]), (True, []))


class Quitting(Checking, unittest.TestCase):
    """The engine here only waits until its runner is gone, as the real one does, and check.py
    has a process group of its own. So the end of drive() does not reach them: they have to
    notice that Tiled is gone."""
    script = CHECKS + QUIT
    python = "setsid"

    @classmethod
    def make_program(cls, name, text):
        if name == "engine.sh":
            waiter = ("import pathlib, socket, sys; s = socket.create_connection(('127.0.0.1', int(sys.argv[-1].split('=')[1]))); "
                      "pathlib.Path(%r).touch(); s.recv(1)" % str(cls.folder / "engine-up"))
            text = 'exec %s -c %s "$@"\n' % (shlex.quote(sys.executable), shlex.quote(waiter))
        super().make_program(name, text)

    @classmethod
    def prepare_python(cls):
        cls.make_program("py", 'exec %s %s "$@"\n' % (shlex.quote(shutil.which("setsid")), shlex.quote(sys.executable)))
        return {"ZERO5_PYTHON": str(cls.folder / "py")}

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        end = time.monotonic() + 8
        while processes(cls.folder) and time.monotonic() < end:
            time.sleep(0.1)
        cls.left = processes(cls.folder)
        for pid, _ in cls.left:  # ours: their command lines name the temporary folder
            try:
                os.kill(pid, 9)
            except ProcessLookupError:
                pass

    def test_no_program_is_left(self):
        self.assertEqual(self.record("checking"), [True, True])
        self.assertEqual([line for _, line in self.left], [])


if __name__ == "__main__":
    unittest.main()
