"""Tests of playing the map of the editor in the game (tools/tiled/play.js), inside Tiled.

As in test_tiled_author.py a script runs in the editor without a screen, but here it goes on over
real time, step by step from a QML timer, because a playtest takes seconds. The engine is real too:
GODOT_BIN is a small script that runs it headless with keys written by hand. Which keys, or how it
is to fail, stands in the file keys.ctl, so a scenario can change that between two playtests."""
import json
import os
from pathlib import Path
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from test_tiled_author import PRELUDE, ROOT, InTiled, drive, environment  # noqa: E402

PROTOTYPE = (ROOT / "prototype").resolve()
LINUX = "tools/godot-4.7/Godot_v4.7-stable_linux.x86_64"
ENGINE = next((str(Path(path).resolve()) for path in
               (os.environ.get("GODOT_BIN"), ROOT / LINUX, HERE.parents[1] / LINUX) if path and Path(path).is_file()), None)


def left_over(folder):
    """(pid, command line) of the processes that still belong to a playtest under this folder."""
    found = []
    for path in Path("/proc").glob("[0-9]*/cmdline"):
        try:
            line = path.read_bytes().replace(b"\0", b" ").decode("utf-8", "replace")
        except OSError:
            continue
        if str(folder) in line and ("play.py" in line or "play_stage" in line or "engine.sh" in line):
            found.append((int(path.parent.name), line))
    return found


# The driver of test_tiled_author.py says "done" after some turns of the event loop. That is
# held back here until the steps of the scenario have run.
HARNESS = r"""
var realOUT = OUT;
OUT = (name, value) => { if (name !== "done") realOUT(name, value); };
var p = z.play, told = [], combos = [];
z.tell = text => told.push(text);
const Remembering = Dialog;
Dialog = function (title) {
    return new Proxy(Remembering(title), {
        set(target, key, value) { target[key] = value; return true; },
        get(target, key) {
            const value = target[key];
            if (key === "clear") return () => { combos = []; value(); };
            if (key === "addComboBox") return (...args) => { const made = value(...args); combos.push(made); return made; };
            return value;
        }
    });
};
Dialog.ManualRows = Remembering.ManualRows;

const queue = [];
const then = (name, fn) => queue.push({ name: name, fn: fn });
const until = (what, condition, ticks) => queue.push({ what: what, condition: condition, ticks: ticks || 200 });
const idle = () => {
    until("no game running", () => p.running() === 0);
    until("its processes gone", () => running() === 0);  // the result is read just before they exit
};
var ticker = Qt.createQmlObject("import QtQml 2.0; Timer { interval: 40; repeat: true }", tiled.mapEditor), waited = 0;
ticker.triggered.connect(function () {
    const item = queue[0];
    if (!item) { ticker.stop(); realOUT("done", 1); return; }
    if (item.condition) {
        let met = false;
        try { met = item.condition(); } catch (e) { met = false; }
        if (!met && ++waited < item.ticks) return;
        if (!met) OUT("timeout " + item.what, p.status());
        waited = 0;
        queue.shift();
        return;
    }
    queue.shift();
    run(item.name, item.fn);
});
ticker.start();

const keys = what => write(FOLDER + "/keys.ctl", FOLDER + "/" + what + ".jsonl\n");
const mode = what => write(FOLDER + "/keys.ctl", what + "\n");
const sessions = () => File.exists(z.path("build/play")) ? File.directoryEntries(z.path("build/play"),
    File.Dirs | File.NoDotAndDotDot, File.Name).filter(name => /^\d{8}-/.test(name)).sort() : [];
const record = session => {
    const path = session + "/record.jsonl", lines = [];
    if (File.exists(path))
        for (const text of read(path).split("\n")) { try { lines.push(JSON.parse(text)); } catch (e) { break; } }
    return lines;
};
const newest = () => z.path("build/play/" + sessions().slice(-1)[0]);
const running = () => {
    const ps = new Process();
    ps.exec(PS, ["-eo", "args"]);
    return ps.readStdOut().split("\n").filter(line => line.indexOf(z.root) >= 0 && /play\.py|play_stage/.test(line)).length;
};
const ids = m => m.selectedObjects.map(o => z.fullId(o));
const move = (m, id, x) => m.macro("move", () => { const o = obj(m, id); o.pos = Qt.point(x, o.y); });
const press = label => widgets[label].click();
// Everything a playtest has to leave alone.
const state = m => JSON.stringify([read(m.fileName), m.fileName, m.modified, ids(m), m.currentLayer && m.currentLayer.name, content(m)]);
"""


class Playing(InTiled):
    """One Tiled start; the scenario may run the game."""
    game = True
    python = None  # what ZERO5_PYTHON names; else the one of the machine

    @classmethod
    def setUpClass(cls):
        tiled = os.environ.get("TILED_BIN") or shutil.which("tiled")
        if not tiled:
            raise unittest.SkipTest("needs Tiled 1.12.x: set TILED_BIN or put tiled on PATH")
        if cls.game and not (ENGINE and (PROTOTYPE / ".godot/global_script_class_cache.cfg").is_file()):
            raise unittest.SkipTest("needs the engine and the imported project")
        temporary = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temporary.cleanup)
        cls.folder = folder = Path(temporary.name).resolve()
        version = subprocess.run([tiled, "--version"], env=environment(folder), capture_output=True, timeout=20).stdout
        if b" 1.12." not in version:
            raise unittest.SkipTest("needs Tiled 1.12.x, found %r" % version.decode().strip())
        (folder / "repo").mkdir()
        (folder / "repo/prototype").symlink_to(PROTOTYPE)  # play.py takes the project next to itself
        (folder / "empty").mkdir()
        cls.make_keys("walk", [{"move_right": 1}] * 100 + [{}] * 10)  # into guard A, hit at about tick 60
        cls.make_keys("idle", [{}] * 20)
        cls.make_keys("long", [{}] * 60000)  # still running when it is told to stop
        sleep = shlex.quote(shutil.which("sleep"))
        cls.make_program("engine.sh", 'read -r keys < %s\n'
                         'case "$keys" in\n'
                         '  exit) exit 3 ;;\n'
                         '  real) exec %s %s --headless "$@" --replay=%s ;;\n'  # real time, and alone in its group'
                         '  slow) trap "" TERM; : > %s; %s 3; exit 0 ;;\n'  # an engine that is slow to stop
                         'esac\n'
                         'exec %s --headless --fixed-fps 60 "$@" --replay="$keys"\n'
                         % (shlex.quote(str(folder / "keys.ctl")), shlex.quote(shutil.which("setsid")),
                            shlex.quote(ENGINE or "/bin/false"), shlex.quote(str(folder / "long.jsonl")),
                            shlex.quote(str(folder / "slow")), sleep,
                            shlex.quote(ENGINE or "/bin/false")))
        (folder / "keys.ctl").write_text(str(folder / "walk.jsonl") + "\n")
        changes = {"GODOT_BIN": str(folder / "engine.sh")}
        if cls.python:
            changes.update(cls.prepare_python(), PATH=str(folder / "empty"))
        head = "const FOLDER = %s, PS = %s;\n" % (json.dumps(str(folder)), json.dumps(shutil.which("ps")))
        with mock.patch.dict(os.environ, changes):
            if not cls.python:
                os.environ.pop("ZERO5_PYTHON", None)
            cls.records, cls.repo = drive(tiled, folder, PRELUDE + head + HARNESS + cls.script, cls.replaced())

    @classmethod
    def make_keys(cls, name, held):
        (cls.folder / (name + ".jsonl")).write_text(
            "".join(json.dumps({"type": "tick", "held": keys}) + "\n" for keys in held))

    @classmethod
    def make_program(cls, name, text):
        (cls.folder / name).write_text("#!/bin/sh\n" + text)
        (cls.folder / name).chmod(0o755)

    @classmethod
    def prepare_python(cls):
        return {"ZERO5_PYTHON": cls.python}

    @classmethod
    def replaced(cls):
        return {}

    def record(self, name):
        for key, value in self.records.items():
            if key.startswith("timeout "):
                self.fail("%s: %s" % (key, value))
        return super().record(name)

    def test_nothing_keeps_running(self):
        self.assertEqual(left_over(self.folder), [])


# --- one playtest and what comes after it ----------------------------------------------

PLAYTEST = r"""
var m, disk, before;
const objects = () => z.layer(z.rooms(m)[0], "objects");
then("unsaved", () => {
    m = tiled.activeAsset;
    disk = read(m.fileName);
    move(m, "intro.guard-a", 200);
    select(m, "intro.guard-b");
    m.currentLayer = objects();
    before = state(m);
    p.start(m);
    return [p.running(), state(m) === before, m.modified];
});
idle();
then("after", () => {
    const result = p.last().result, lines = record(result.session), tick = lines.find(l => l.type === "tick");
    const out = { ok: result.ok, ending: result.ending, entrance: result.entrance, same: state(m) === before,
        disk: read(m.fileName) === disk, guard: tick.guards["intro.guard-a"].slice(0, 2), map: p.last().map === m,
        hit: result.hits.length && result.hits[0].by, running: running() };
    m.undo();
    out.one = [obj(m, "intro.guard-a").x, m.modified];
    m.redo();
    out.redone = [obj(m, "intro.guard-a").x, m.modified];
    return out;
});
then("panel", () => ({ dialogs: dialogs.length, shown: dialogs[0].visible,
    list: [combos[1].count, p.last().moments.length], whole: widgets[""].text === p.last().moments[0].text,
    first: combos[1].currentText === "1/" + p.last().moments.length + "  " + p.last().moments[0].text,
    status: p.status() === p.last().result.text && p.status() in widgets, stop: "结束试玩" in widgets }));
then("", () => {
    m.selectedObjects = [];
    m.currentLayer = z.layer(z.rooms(m)[0], "terrain");
    tiled.mapEditor.currentMapView.scale = 0.5;
    tiled.mapEditor.currentMapView.centerOn(2000, 900);
});
then("locate", () => {
    const moment = p.last().moments[0], guard = obj(m, "intro.guard-a"), room = z.rooms(m)[0];
    press("在地图上定位");
    const view = tiled.mapEditor.currentMapView;
    return { selected: ids(m), layer: m.currentLayer.name, scale: view.scale,
        centre: [view.center.x, view.center.y],
        wanted: [room.offset.x + (moment.player[0] + guard.x) / 2, room.offset.y + (moment.player[1] + guard.y) / 2] };
});
// A shot comes from far away, so the middle is well away from both.
then("far", () => {
    const guard = obj(m, "intro.guard-a"), room = z.rooms(m)[0], view = tiled.mapEditor.currentMapView;
    p.locate({ by: "intro.guard-a", player: [40, 64] });
    return { centre: [view.center.x, view.center.y],
        wanted: [room.offset.x + (40 + guard.x) / 2, room.offset.y + (64 + guard.y) / 2] };
});
then("saved", () => {
    tiled.trigger("Save");
    return { saved: !m.modified, session: p.last().result.session,
        kept: JSON.parse(read(p.last().result.session + "/result.json")).digest === p.last().result.digest, digest: p.last().result.digest, map: m.fileName };
});
then("", () => m.macro("remove", () => objects().removeObject(obj(m, "intro.guard-a"))));
then("", () => press("在地图上定位"));
then("deleted", () => {
    const status = p.status();
    m.undo();
    return status;
});
var other;
then("", () => { select(m, "intro.guard-b"); p.start(m); other = demo(); });
idle();
then("other_active", () => [other !== m, tiled.activeAsset === m, ids(m), m.modified]);
then("", () => { p.start(m); tiled.close(m); });
idle();
then("closed", () => {
    const out = { ending: p.last().result.ending, open: tiled.openAssets.includes(p.last().map) };
    try { p.locate(p.last().moments[0]); } catch (e) { out.thrown = e.message; }
    return out;
});
then("", () => press("在地图上定位"));
then("closed_button", () => p.status());
// A room that nobody can reach is only worth a note.
var shown;
then("", () => { dialogs[0].close(); });
then("", () => {
    m = demo();
    a.addRoom(m, newRoom("b"));
    select(m, "intro.start");
    m.currentLayer = z.layer(z.rooms(m)[0], "objects");
    keys("idle");
    shown = dialogs.length;
    p.start(m);
});
idle();
then("notes_only", () => ({ notes: p.last().result.notes.length, moments: p.last().moments.length,
    opened: dialogs.length - shown }));
"""


class Playtest(Playing, unittest.TestCase):
    script = PLAYTEST

    def test_unsaved_change_is_played_and_nothing_else_changes(self):
        self.assertEqual(self.record("unsaved"), [1, True, True])
        record = self.record("after")
        x, y = record.pop("guard")
        self.assertAlmostEqual(x, 200, delta=3)  # 168 in the file
        self.assertAlmostEqual(y, 144, delta=3)
        self.assertEqual(record, {"ok": True, "ending": "replayed", "entrance": "intro.start", "same": True,
                                  "disk": True, "map": True, "hit": "intro.guard-a", "running": 0,
                                  "one": [168, False], "redone": [200, True]})

    def test_digest_is_that_of_the_export(self):
        record = self.record("saved")
        self.assertTrue(record["saved"])
        self.assertTrue(record["kept"])
        out = self.folder / "export.json"
        run = subprocess.run([sys.executable, "-B", str(self.repo / "tools/level/export.py"), record["map"],
                              "-o", str(out)], capture_output=True, timeout=30)
        self.assertEqual(run.returncode, 0, run.stderr.decode())
        index = json.loads(out.with_suffix(".index.json").read_bytes())
        self.assertEqual(record["digest"], index["digest"])
        self.assertEqual((Path(record["session"]) / "level.json").read_bytes(), out.read_bytes())

    def test_panel_lists_the_hits(self):
        record = self.record("panel")
        count, moments = record.pop("list")
        self.assertEqual(count, moments)
        self.assertGreaterEqual(count, 1)
        self.assertEqual(record, {"dialogs": 1, "shown": True, "whole": True, "first": True, "status": True,
                                  "stop": False})

    def test_locate_selects_the_guard_and_centres(self):
        record = self.record("locate")
        for found, wanted in zip(record.pop("centre"), record.pop("wanted")):
            self.assertAlmostEqual(found, wanted, delta=2)
        self.assertEqual(record, {"selected": ["intro.guard-a"], "layer": "对象", "scale": 1})
        record = self.record("far")  # between the player and what hit it
        for found, wanted in zip(record["centre"], record["wanted"]):
            self.assertAlmostEqual(found, wanted, delta=2)

    def test_locate_of_a_deleted_guard_says_so(self):
        self.assertEqual(self.record("deleted"), "intro.guard-a 已经不在地图里")

    def test_locate_in_a_closed_map_says_so(self):
        self.assertEqual(self.record("closed"), {"ending": "replayed", "open": False, "thrown": "试玩的地图已经关闭"})
        self.assertEqual(self.record("closed_button"), "试玩的地图已经关闭")

    def test_notes_alone_do_not_open_the_panel(self):
        self.assertEqual(self.record("notes_only"), {"notes": 1, "moments": 1, "opened": 0})

    def test_played_map_becomes_active_again(self):
        self.assertEqual(self.record("other_active"), [True, True, ["intro.guard-b"], False])


# --- stopping, starting again, the panel while running ---------------------------------

RUNNING = r"""
var m, first, firstDigest, ticks;
const playing = () => until("game running", () => {
    const all = sessions();
    return all.length > ticks && record(newest()).length > 30;
});
const begin = () => { ticks = sessions().length; };
then("", () => { m = tiled.activeAsset; add(m, z.rooms(m)[0], "player_start", "s2", 300, 144); p.show(); });
then("", () => { select(m, "intro.start"); });
then("", () => { keys("long"); begin(); pick_entrance("intro.s2"); });
function pick_entrance(id) { combos[0].currentIndex = 1 + p.starts(m).map(s => s.id).indexOf(id); }
then("", () => press("从这里试玩"));
playing();
then("button_started", () => ({ running: p.running(), stop: "结束试玩" in widgets, lists: combos.length, processes: running() > 0,
    entrance: record(newest())[0].entrance, selected: ids(m) }));
then("", () => press("结束试玩"));
idle();
then("button_stopped", () => ({ ending: p.last().result.ending, stop: "结束试玩" in widgets,
    processes: running(), status: p.status() === p.last().result.text }));

then("", () => { p.choose(""); keys("long"); begin(); p.start(m); });
playing();
then("", () => { first = newest(); firstDigest = record(first)[0].digest; keys("walk"); move(m, "intro.guard-a", 200); p.start(m); });
then("second_start", () => [p.running()]);
idle();
then("replaced", () => {
    const lines = record(first), last = p.last().result;
    const end = lines[lines.length - 1];
    return { newer: last.session !== first && last.digest !== firstDigest, ending: last.ending,
        older_stopped: end.why === "stopped" && lines.filter(l => l.type === "tick").length < 60000,
        processes: running() };
});

// The old one ends while the new one is still being played.
then("", () => { keys("long"); begin(); p.start(m); });
playing();
then("", () => { first = newest(); p.start(m); });
until("only the newer running", () => p.running() === 1);
// The hits of the last playtest are put away meanwhile; only the box of entrances stays.
then("meanwhile", () => [p.status().indexOf("正在试玩") === 0, p.last().result.session !== first,
    p.last().moments.length > 0, combos.length]);
then("", () => p.stop());
idle();

then("", () => { mode("slow"); p.start(m); });
until("the slow engine", () => File.exists(FOLDER + "/slow"));
then("", () => { keys("walk"); p.start(m); });
idle();
then("overtaken", () => ({ ending: p.last().result.ending, hits: p.last().result.hits.length > 0 }));

// The newer one does not even start the game, and ends while the old one is still busy.
then("", () => { File.remove(FOLDER + "/slow"); mode("slow"); p.start(m); });
until("the slow engine", () => File.exists(FOLDER + "/slow"));
then("", () => { move(m, "intro.guard-a", 9999); p.start(m); });
idle();
then("error_overtaken", () => [p.last().result.ok, p.status()]);
"""


class Running(Playing, unittest.TestCase):
    script = RUNNING

    def test_buttons_start_and_stop_from_the_chosen_entrance(self):
        self.assertEqual(self.record("button_started"), {
            "running": 1, "stop": True, "lists": 1, "processes": True, "entrance": "intro.s2", "selected": ["intro.start"]})
        self.assertEqual(self.record("button_stopped"), {
            "ending": "stopped", "stop": False, "processes": 0, "status": True})

    def test_a_new_start_stops_the_old_one(self):
        self.assertEqual(self.record("second_start"), [2])
        self.assertEqual(self.record("replaced"), {
            "newer": True, "ending": "replayed", "older_stopped": True, "processes": 0})

    def test_the_old_result_is_dropped_while_the_new_game_runs(self):
        self.assertEqual(self.record("meanwhile"), [True, True, True, 1])

    def test_an_old_game_that_ends_late_does_not_replace_the_newer_result(self):
        self.assertEqual(self.record("overtaken"), {"ending": "replayed", "hits": True})
        self.assertEqual(self.record("error_overtaken"), [False, "没有开始试玩，1 处错误"])


# --- entrances, maps with errors and the panel without a game --------------------------

EDITING = r"""
var m, intro, b, c;
const from = () => { try { return p.entrance(m); } catch (e) { return "error: " + e.message; } };
then("entrance", () => {
    m = demo();
    intro = z.rooms(m)[0];
    add(m, intro, "player_start", "s2", 400, 144);
    b = a.addRoom(m, newRoom("b"));
    add(m, b, "player_start", "b1", 40, 144);
    add(m, b, "player_start", "b2", 200, 16);
    add(m, b, "guard", "g", 150, 150);  // nearer to b2 across, but nearer to b1 in all
    c = a.addRoom(m, newRoom("c"));
    const out = { starts: p.starts(m).map(s => s.id) };
    // Clicking an object on the canvas also makes its layer the current one.
    const chosen = (name, ...selected) => { select(m, ...selected); m.currentLayer = obj(m, selected[0]).layer; out[name] = from(); };
    chosen("spawn", "b.b2");
    chosen("near_first", "intro.guard-a");
    chosen("near_second", "intro.guard-b");
    chosen("in_both_directions", "b.g");
    // Tiled keeps the selection in the order of the layer, so guard A comes first here.
    chosen("spawn_among_others", "intro.guard-a", "intro.s2");
    m.macro("start", () => m.setProperty("start", "intro.s2"));
    m.selectedObjects = [];
    m.currentLayer = z.layer(intro, "terrain"); out.room_with_start = from();
    m.currentLayer = b; out.room_without_start = from();
    // b2 stays selected while the other room or one of its layers is picked. The placing
    // tool makes the terrain under the mouse the current layer, which picks nothing.
    select(m, "b.b2"); m.currentLayer = intro; out.other_room_picked = from();
    m.currentLayer = z.layer(intro, "objects"); out.other_layer_picked = from();
    m.currentLayer = z.layer(b, "objects");
    a.hover(m, intro.offset.x + 40, intro.offset.y + 40, 0);
    out.other_room_hovered = [m.currentLayer === z.layer(intro, "terrain"), from()];
    m.selectedObjects = [];
    m.currentLayer = c; out.room_without_spawn = from();
    const note = new ObjectGroup("note");
    m.macro("note", () => m.addLayer(note));
    m.currentLayer = note; out.no_room = from();
    select(m, "b.g"); out.no_room_but_selection = from();
    p.choose("b.b2"); select(m, "intro.start"); out.fixed = from();
    m.macro("remove", () => z.layer(b, "objects").removeObject(obj(m, "b.b2")));
    out.fixed_gone = from();
    p.choose("");
    return out;
});
then("no_spawn", () => {
    m.selectedObjects = []; m.currentLayer = c;
    const was = content(m);
    tiled.trigger("Zero5Play");
    return { told: told, running: p.running(), sessions: sessions().length, same: content(m) === was };
});
then("", () => {
    tiled.close(m);
    m = demo();
    move(m, "intro.guard-a", 9999);
    add(m, z.rooms(m)[0], "guard", "guard-b", 250, 144);  // a second one with this id
    m.macro("start", () => m.setProperty("start", "intro.nothing"));
    select(m, "intro.start");
});
var before;
then("", () => { before = state(m); p.start(m); m.selectedObjects = []; m.selectedObjects = [obj(m, "intro.start")]; });
idle();
then("errors", () => {
    const last = p.last(), found = last.moments;
    return { ok: last.result.ok, same: state(m) === before, texts: found.map(f => f.text), status: p.status(),
        shown: dialogs.length === 1 && dialogs[0].visible, list: combos[1].count,
        sessions: sessions().length };
});
const entry = match => { combos[1].currentIndex = p.last().moments.findIndex(match); };
then("", () => entry(f => f.code === "outside-room"));
then("", () => press("在地图上定位"));
then("error_located", () => [ids(m), m.currentLayer.name, widgets["在地图上定位"].enabled]);
// Both are reported; the later one is that of the second object.
then("", () => { combos[1].currentIndex = p.last().moments.map(f => f.code).lastIndexOf("duplicate-id"); });
then("", () => press("在地图上定位"));
then("second_of_two", () => m.selectedObjects.map(o => [z.fullId(o), o.x]));
then("", () => entry(f => !f.object));
then("error_without_place", () => [widgets["在地图上定位"].enabled, widgets[""].text === p.last().moments[0].text]);

var opened = [];
then("", () => { tiled.close(m); m = demo(); });
then("", () => { dialogs[0].geometry = Qt.rect(33, 44, 420, 300); dialogs[0].close(); });
then("", () => { tiled.trigger("Zero5PlayPanel"); });
then("reopened", () => ({ dialogs: dialogs.length, shown: dialogs[1].visible,
    at: [dialogs[1].geometry.x, dialogs[1].geometry.width], count: combos[0].count, moments: combos.length }));
then("", () => { dialogs[1].close(); });
then("", () => { p.show(); });
then("opened_again", () => ({ dialogs: dialogs.length, shown: dialogs[2].visible }));
// The list after a spawn is placed and selected, as the tool of author.js does it.
then("", () => { const o = add(m, z.rooms(m)[0], "player_start", "s2", 300, 144); m.selectedObjects = [o]; });
then("added", () => [combos[0].count, combos[0].currentIndex]);
then("", () => { combos[0].currentIndex = 1; });
then("", () => { select(m, "intro.s2"); });
then("picked", () => [p.entrance(m), combos[0].currentIndex]);
then("", () => { combos[0].currentIndex = 0; });
then("follows_again", () => [p.entrance(m)]);
then("", () => m.macro("remove", () => z.layer(z.rooms(m)[0], "objects").removeObject(obj(m, "intro.s2"))));
then("removed", () => [combos[0].count]);
// Tiled does not say that an undo has changed the map, unless it is as saved again:
// else the list catches up with the next change of the selection.
then("", () => { select(m); });
then("", () => { m.undo(); });
then("", () => { select(m, "intro.start"); });
then("", () => {});
then("undone", () => [p.starts(m).length, combos[0].count]);
then("", () => { tiled.trigger("Save"); select(m, "intro.s2"); });
then("", () => { tiled.trigger("Delete"); });
then("", () => {});
then("deleted_by_key", () => [p.starts(m).length, combos[0].count, m.modified]);
then("", () => { m.undo(); });
then("", () => {});
then("undone_to_saved", () => [p.starts(m).length, combos[0].count, m.modified]);
then("", () => { for (const asset of tiled.openAssets) tiled.close(asset); });
then("", () => press("从这里试玩"));
then("no_map", () => [p.status(), combos[0].count, p.running()]);
"""


class Editing(Playing, unittest.TestCase):
    script = EDITING
    game = False

    def test_entrance(self):
        record = self.record("entrance")
        room_without_spawn = record.pop("room_without_spawn")
        self.assertIn("没有出生点", room_without_spawn)
        self.assertIn("「c」", room_without_spawn)
        self.assertEqual(record, {
            "starts": ["intro.start", "intro.s2", "b.b1", "b.b2"], "spawn": "b.b2", "near_first": "intro.start",
            "near_second": "intro.s2", "in_both_directions": "b.b1", "spawn_among_others": "intro.s2",
            "other_room_picked": "intro.s2",
            "other_layer_picked": "intro.s2", "other_room_hovered": [True, "b.b2"], "no_room_but_selection": "b.b1",
            "room_with_start": "intro.s2", "room_without_start": "b.b1", "no_room": "intro.s2",
            "fixed": "b.b2", "fixed_gone": "intro.start"})

    def test_room_without_spawn_says_so(self):
        record = self.record("no_spawn")
        self.assertEqual(len(record["told"]), 1)
        self.assertIn("没有出生点", record["told"][0])
        self.assertEqual((record["running"], record["sessions"], record["same"]), (0, 0, True))

    def test_map_with_errors_does_not_start_the_game(self):
        record = self.record("errors")
        texts = record.pop("texts")
        self.assertEqual(len(texts), 4)
        self.assertIn("intro.nothing", texts[0])
        self.assertRegex(texts[1], "^intro.guard-a，画布 [0-9]+, [0-9]+：对象超出房间范围")
        for text in texts[2:]:
            self.assertRegex(text, "^intro.guard-b，画布 [0-9]+, [0-9]+：")
        self.assertNotEqual(*texts[2:])  # told apart by their positions
        self.assertEqual(record, {"ok": False, "same": True, "status": "没有开始试玩，4 处错误", "shown": True,
                                  "list": 4, "sessions": 0})  # nothing was played, so no folder stays
        self.assertEqual(self.record("error_located"), [["intro.guard-a"], "对象", True])
        self.assertEqual(self.record("second_of_two"), [["intro.guard-b", 250]])
        self.assertEqual(self.record("error_without_place"), [False, True])

    def test_panel_opens_again_where_it_was(self):
        self.assertEqual(self.record("reopened"), {
            "dialogs": 2, "shown": True, "at": [33, 420], "count": 2, "moments": 2})
        self.assertEqual(self.record("opened_again"), {"dialogs": 3, "shown": True})

    def test_panel_chooses_the_entrance(self):
        self.assertEqual(self.record("added"), [3, 0])
        self.assertEqual(self.record("picked"), ["intro.start", 1])
        self.assertEqual(self.record("follows_again"), ["intro.s2"])

    def test_list_follows_a_removed_spawn(self):
        self.assertEqual(self.record("removed"), [2])
        self.assertEqual(self.record("deleted_by_key"), [1, 2, True])  # one spawn and "follow"

    def test_list_follows_an_undo(self):
        self.assertEqual(self.record("undone"), [2, 3])  # with the next selection
        self.assertEqual(self.record("undone_to_saved"), [2, 3, False])  # at once

    def test_panel_without_a_map(self):
        self.assertEqual(self.record("no_map"), ["先打开一张地图", 1, 0])


# --- when something does not work ------------------------------------------------------

FAILURES = r"""
var m, before, program;
then("no_python", () => {
    m = tiled.activeAsset;
    move(m, "intro.guard-a", 200);
    select(m, "intro.guard-b");
    before = state(m);
    tiled.trigger("Zero5Play");
    return { told: told.splice(0), running: p.running(), same: state(m) === before };
});
then("", () => p.show());
then("", () => press("从这里试玩"));
then("no_python_panel", () => ({ status: p.status(), running: p.running(), same: state(m) === before }));
const failed = () => ({ status: p.status(), errors: p.last().result.errors.map(e => e.text), ok: p.last().result.ok,
    listed: combos.length === 2 && combos[1].currentText.endsWith(p.last().moments[0].text),
    running: p.running(), processes: running(), same: state(m) === before });
then("", () => { File.copy(FOLDER + "/py.off", FOLDER + "/py"); mode("exit"); p.start(m); });
idle();
then("engine", failed);
then("", () => {
    program = read(z.path("tools/level/play.py"));
    write(z.path("tools/level/play.py"), "import sys\nraise RuntimeError('broken on purpose')\n");
    p.start(m);
});
idle();
then("traceback", failed);
then("", () => { write(z.path("tools/level/play.py"), program); keys("walk"); p.start(m); });
idle();
then("recovers", () => {
    const out = { ending: p.last().result.ending, same: state(m) === before };
    m.undo();
    out.one = [obj(m, "intro.guard-a").x, m.modified];
    return out;
});
"""


class Failures(Playing, unittest.TestCase):
    script = FAILURES
    python = "py"  # not there until the scenario copies it

    @classmethod
    def prepare_python(cls):
        cls.make_program("py.off", 'exec %s "$@"\n' % shlex.quote(sys.executable))
        return {"ZERO5_PYTHON": str(cls.folder / "py")}

    def test_no_python(self):
        record = self.record("no_python")
        self.assertEqual(len(record["told"]), 1)
        self.assertIn("没有找到 Python 3", record["told"][0])
        self.assertEqual((record["running"], record["same"]), (0, True))
        record = self.record("no_python_panel")
        self.assertIn("没有找到 Python 3", record["status"])
        self.assertEqual((record["running"], record["same"]), (0, True))

    def check(self, name, status, error):
        record = self.record(name)
        errors = record.pop("errors")
        self.assertEqual(record, {"status": status, "ok": False, "listed": True, "running": 0, "processes": 0,
                                  "same": True})
        self.assertEqual(len(errors), 1)
        self.assertIn(error, errors[0])

    def test_engine_that_exits_with_an_error(self):
        self.check("engine", "意外退出，共 0.0 秒，重来 0 次，受击 0 次，阵亡 0 次", "游戏意外退出，代码 3")

    def test_program_that_dies(self):
        self.check("traceback", "试玩程序没有正常运行", "RuntimeError: broken on purpose")

    def test_the_next_start_works_and_the_undo_stack_is_as_before(self):
        self.assertEqual(self.record("recovers"), {"ending": "replayed", "same": True, "one": [168, False]})


# --- a Tiled without QML timers --------------------------------------------------------

# Qt itself cannot be changed, so the copy of play.js gets its own name for it, which refuses timers.
NO_TIMERS = """const Qt = (function (real) {
    return { createQmlObject: () => { zeroRefused = true; throw new Error("no timers"); },
             callLater: f => real.callLater(f), rect: (x, y, w, h) => real.rect(x, y, w, h) };
})(this.Qt);
"""

FALLBACK = r"""
var m;
then("", () => { m = tiled.activeAsset; keys("walk"); p.start(m); });
idle();
then("finished", () => ({ refused: typeof zeroRefused === "boolean" && zeroRefused, ending: p.last().result.ending,
    hits: p.last().result.hits.length > 0 }));
then("", () => { keys("long"); p.start(m); });
until("game running", () => record(newest()).length > 30);
then("", () => p.stop());
idle();
then("stopped", () => ({ ending: p.last().result.ending, processes: running() }));
"""


class WithoutTimers(Playing, unittest.TestCase):
    script = FALLBACK

    @classmethod
    def replaced(cls):
        return {"tools/tiled/play.js": NO_TIMERS + (ROOT / "tools/tiled/play.js").read_text(encoding="utf-8")}

    def test_a_playtest_still_ends(self):
        self.assertEqual(self.record("finished"), {"refused": True, "ending": "replayed", "hits": True})
        self.assertEqual(self.record("stopped"), {"ending": "stopped", "processes": 0})


# --- a program that is not Python ------------------------------------------------------

SILENT = r"""
var m, before;
then("", () => { m = tiled.activeAsset; select(m, "intro.start"); before = state(m); p.show(); });
then("", () => press("从这里试玩"));
until("play.py given up", () => p.running() === 0, 500);  // 15 s of patience
then("silent", () => ({ status: p.status(), errors: p.last().result.errors.map(e => e.text), same: state(m) === before }));
"""


class SilentProgram(Playing, unittest.TestCase):
    script = SILENT
    game = False
    python = shutil.which("true")

    def test_a_program_that_says_nothing_is_given_up(self):
        self.assertEqual(self.record("silent"), {
            "status": "试玩程序没有正常运行", "errors": ["没有回应，检查 ZERO5_PYTHON"], "same": True})


# --- Tiled goes away in the middle -----------------------------------------------------

def gone(folder, seconds=10):
    """Waits for the processes of the playtest to end; what is left is returned and ended."""
    end = time.monotonic() + seconds
    while left_over(folder) and time.monotonic() < end:
        time.sleep(0.1)
    left = left_over(folder)
    for pid, _ in left:
        try:
            os.kill(pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    return [line for _, line in left]


QUIT = r"""
then("", () => { mode("real"); p.start(tiled.activeAsset); });
until("game running", () => sessions().length === 1 && record(newest()).length > 30);
then("", () => { OUT("playing", [running() > 1]); realOUT("done", 1); tiled.trigger("Quit"); });
"""


class Quitting(Playing, unittest.TestCase):
    """play.py and the game each have a process group of their own here, so the end of
    drive() does not reach them: they have to notice by themselves that Tiled is gone."""
    script = QUIT
    python = "setsid"

    @classmethod
    def prepare_python(cls):
        cls.make_program("py", 'exec %s %s "$@"\n' % (shlex.quote(shutil.which("setsid")), shlex.quote(sys.executable)))
        return {"ZERO5_PYTHON": str(cls.folder / "py")}

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.left = gone(cls.folder)

    def test_no_game_is_left(self):
        self.assertEqual(self.record("playing"), [True])
        self.assertEqual(self.left, [])
        session, = (self.repo / "build/play").iterdir()
        end = json.loads((session / "record.jsonl").read_text(encoding="utf-8").splitlines()[-1])
        self.assertEqual((end["type"], end["why"]), ("end", "stopped"))  # it was not killed


# Loaded anew with the other scripts: waits for the game of the old ones to end.
AFTER_RELOAD = r"""(function () {
    if (!File.exists(%(folder)s + "/reload")) return;
    let turns = 0;
    const timer = Qt.createQmlObject("import QtQml 2.0; Timer { interval: 100; repeat: true }", tiled.mapEditor);
    timer.triggered.connect(function () {
        const ps = new Process();
        ps.exec(%(ps)s, ["-eo", "args"]);
        const left = ps.readStdOut().split("\n").filter(line => line.indexOf(%(folder)s) >= 0 && /play\.py|play_stage/.test(line));
        if (left.length && ++turns < 100) return;
        timer.stop();
        const out = new TextFile(%(folder)s + "/out.jsonl", TextFile.Append);
        out.write(JSON.stringify(["reloaded", { left: left.length }]) + "\n" + JSON.stringify(["done", 1]) + "\n");
        out.commit();
    });
    timer.start();
})();
"""

RELOAD = r"""
then("", () => { mode("real"); p.start(tiled.activeAsset); });
until("game running", () => sessions().length === 1 && record(newest()).length > 30);
then("", () => {
    OUT("playing", [running() > 1]);
    write(FOLDER + "/reload", "");
    write(z.path("tools/tiled/play.js"), read(z.path("tools/tiled/play.js")) + "\n");
    ticker.stop();  // the new scripts say when it is over
});
"""


class Reloading(Playing, unittest.TestCase):
    script = RELOAD

    @classmethod
    def replaced(cls):
        return {"tools/tiled/zz_after_reload.js":
                AFTER_RELOAD % {"folder": json.dumps(str(cls.folder)), "ps": json.dumps(shutil.which("ps"))}}

    def test_no_game_is_left_when_the_scripts_are_loaded_again(self):
        self.assertEqual(self.record("playing"), [True])
        self.assertEqual(self.record("reloaded"), {"left": 0})


if __name__ == "__main__":
    unittest.main()
