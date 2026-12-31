"""Tests of the Tiled extension that places rooms and objects (tools/tiled).

The tests that drive Tiled need 1.12.x (TILED_BIN, else `tiled` on PATH) and no screen. They work in a
temporary copy with a temporary HOME: a script runs inside the editor and records what happened."""
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = Path(os.environ.get("ZERO5_ROOT") or Path(__file__).resolve().parents[2])


def registry(root=ROOT):
    code = "import json, sys; sys.path.insert(0, sys.argv[1]); import catalog; print(json.dumps(catalog.load()))"
    return json.loads(subprocess.check_output([sys.executable, "-B", "-c", code, str(root / "tools/level")], timeout=30))


class ProjectFile(unittest.TestCase):
    def test_classes_and_folders(self):
        project = json.loads((ROOT / "zero5.tiled-project").read_text(encoding="utf-8"))
        classes = {t["name"]: t for t in project["propertyTypes"] if t["type"] == "class"}
        for name, kind in registry()["kinds"].items():
            found = classes.get(name, {})  # defaults on a class would mislead, see EXPORT.md
            colour = "#ff" + kind["preview"]["color"][1:]
            self.assertEqual((found.get("color", "").lower(), found.get("members")), (colour.lower(), []), name)
        for folder in [project["extensionsPath"], *project["folders"]]:
            self.assertTrue((ROOT / folder).is_dir(), folder)

    @unittest.skipUnless(shutil.which("node"), "needs node")
    def test_every_file_of_the_extension_parses(self):
        # Tiled leaves out a whole file for one mistake, and only the scenarios that miss it tell
        for path in sorted((ROOT / "tools/tiled").glob("*.js")):
            done = subprocess.run([shutil.which("node"), "--check", str(path)], capture_output=True, timeout=30)
            self.assertEqual(done.returncode, 0, done.stderr.decode(errors="replace"))


def environment(home):
    return dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(home / ".config"), XDG_CACHE_HOME=str(home / ".cache"),
                XDG_DATA_HOME=str(home / ".local/share"), XDG_RUNTIME_DIR=str(home), QT_QPA_PLATFORM="offscreen")


DRIVER = """var started = false;
function OUT(name, value) {
    var f = new TextFile(%(out)s, TextFile.Append); f.write(JSON.stringify([name, value]) + "\\n"); f.commit();
}
tiled.activeAssetChanged.connect(function () {
    if (started || !tiled.activeAsset) return;
    started = true;
    try { var f = new TextFile(%(script)s, TextFile.ReadOnly); var s = f.readAll(); f.close(); (0, eval)(s); }
    catch (e) { OUT("driver", e + " " + e.stack); }
    var turns = 50;  // for what the script left for later
    (function next() { if (turns--) Qt.callLater(next); else OUT("done", 1); })();
});
"""


def drive(tiled, folder, script, extra):
    """Runs the script in Tiled on a copy of the project; returns ({name: record}, the copy)."""
    repo, config = folder / "repo", folder / ".config"
    for part in ("tools/level", "tools/tiled", "levels"):
        shutil.copytree(ROOT / part, repo / part, ignore=shutil.ignore_patterns("modules", "__pycache__"))
    shutil.copy(ROOT / "zero5.tiled-project", repo)
    out, log = folder / "out.jsonl", folder / "tiled.log"
    driver = DRIVER % {"script": json.dumps(str(folder / "test.js")), "out": json.dumps(str(out))}
    files = {"test.js": script, ".config/tiled/extensions/driver.js": driver,
             ".config/mapeditor.org/tiled.conf": "[Install]\nCheckForUpdates=false\nDisplayNews=false\n"
             "DonationDialogTime=2100-01-01\n[Interface]\nOpenGL=false\n",
             **{"repo/" + path: text for path, text in extra.items()}}
    for path, text in files.items():
        (folder / path).parent.mkdir(parents=True, exist_ok=True)
        (folder / path).write_text(text, encoding="utf-8")
    (config / "tiled/extensions/zero5").symlink_to(repo / "tools/tiled")
    with open(log, "wb") as sink:
        process = subprocess.Popen([tiled, "--new-instance", "--disable-opengl", str(repo / "levels/demo.tmj")],
                                   env=environment(folder), stdout=sink, stderr=sink, start_new_session=True)
        try:
            end = time.monotonic() + 30
            while time.monotonic() < end and process.poll() is None:
                if out.exists() and '["done",1]\n' in out.read_text(encoding="utf-8"):
                    break
                time.sleep(0.05)
        finally:  # quitting would ask about unsaved maps
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.wait()
    text = out.read_text(encoding="utf-8") if out.exists() else ""
    records = dict(json.loads(line) for line in text.split("\n")[:-1])
    if "done" not in records or "driver" in records:
        raise AssertionError("Tiled did not finish: %s\n%s" % (records.get("driver"), log.read_text(errors="replace")))
    return records, repo


PRELUDE = r"""
var z = zero5.api, a = z.author, asks = [], answer = true, count = 0;
z.tell = () => {}; z.ask = t => { asks.push(t); return answer; };
const SHIFT = 33554432, CTRL = 67108864, LEFT = 16777234, UP = 16777235, RIGHT = 16777236, DOWN = 16777237;
const read = p => { const f = new TextFile(p, TextFile.ReadOnly); const s = f.readAll(); f.close(); return s; };
const write = (p, s) => { const f = new TextFile(p, TextFile.WriteOnly); f.write(s); f.commit(); };
const save = (m, name) => { tiled.mapFormat("json").write(m, z.path("levels/" + name)); return read(z.path("levels/" + name)); };
const open = text => { const p = z.path("levels/case-" + ++count + ".tmj"); write(p, text); return tiled.open(p); };
const demo = () => open(read(z.path("levels/demo.tmj")));
const obj = (m, id) => z.find(m, id), at = o => [o.x, o.y];
const list = room => z.objects(room).map(o => o.property("id")).sort();
const select = (m, ...ids) => { m.selectedObjects = ids.map(id => obj(m, id)); };
const newRoom = id => ({ id: id, name: id, width: 240, height: 160 });
function add(m, room, kind, id, x, y, index) {
    const o = new MapObject(kind === "pad" ? MapObject.Rectangle : MapObject.Point, "");
    o.className = kind; o.pos = Qt.point(x, y); o.setProperty("id", id);
    if (kind === "pad") o.size = Qt.size(48, 6);
    const layer = z.layer(room, "objects");
    m.macro("add", () => index === undefined ? layer.addObject(o) : layer.insertObjectAt(index, o));
    return o;
}
// Undo does not take back the id counters that Tiled keeps in the map, so they are left out.
const content = m => save(m, "snap.tmp.tmj").replace(/"next(layer|object)id":\d+,/g, "");
// fn made a change that exactly one undo takes back.
function step(m, fn) {
    const was = m.modified, before = content(m);
    fn();
    const changed = content(m) !== before;
    m.undo();
    const one = content(m) === before && m.modified === was;
    m.redo();
    return changed && one;
}
function still(m, fn) {
    const was = m.modified, before = content(m);
    fn();
    return content(m) === before && m.modified === was;
}
function run(name, fn) {
    try { const value = fn(); if (name) OUT(name, value); } catch (e) { OUT(name || "driver", { error: e + " " + e.stack }); }
}
// The dialogs are real ones, so that their signals and lifetimes are too; this only
// remembers the widgets by label. The editor builds the panel again after the script.
var widgets = {}, dialogs = [];
const RealDialog = Dialog;
Dialog = function (title) {
    const dialog = new RealDialog(title);
    dialogs.push(dialog);
    widgets = {};
    return new Proxy(dialog, {
        set(target, key, value) { target[key] = value; return true; },
        get(target, key) {
            const value = target[key];
            if (typeof value !== "function" || key === "finished") return value;
            return (...args) => {
                if (key === "clear") widgets = {};
                const widget = value.apply(target, args);
                if (key.startsWith("add") && widget) widgets[args[0]] = widget;
                return widget;
            };
        }
    });
};
for (const mode of ["ManualRows", "SameWidgetRows"]) Dialog[mode] = RealDialog[mode];
const type = (label, text) => { widgets[label].text = text; widgets[label].editingFinished(); };
const pick = (label, index) => { widgets[label].currentIndex = index; };
// The panel is built again, and a closed dialog deleted, only when no script is running.
// So each of these is a turn of its own; one without a name only prepares the next.
const waiting = [];
function later(name, fn) {
    if (waiting.push([name, fn]) === 1) Qt.callLater(turn);
}
function turn() {
    run(...waiting[0]);
    waiting.shift();
    if (waiting.length) Qt.callLater(turn);
}
"""

# The lab: 480 x 160 at canvas 96, 64. Floor on row 9 except columns 20-24; a floor one cell thick at
# y 80 over columns 10-14; a block from y 96 over columns 26-29; a pad at y 112 over x 32-80.
SCENARIOS = r"""
a.show(tiled.activeAsset);
var LAB, firstView;
const lab = () => { const m = open(LAB); return [m, z.rooms(m)[0]]; };
// Drags from the middle of one cell to that of another.
const drag = (m, mode, from, to) => {
    const { x, y } = z.rooms(m)[0].offset, t = a.tool, middle = cell => cell * 16 + 8;
    a.setMode(mode);
    t.mouseMoved(x + middle(from[0]), y + middle(from[1]), 0); t.mousePressed(1, x + middle(from[0]), y + middle(from[1]), 0);
    t.mouseMoved(x + middle(to[0]), y + middle(to[1]), 0); t.mouseReleased();
};
const SOLID = "paint:solid", CLEAR = "paint:";
// The tile of each cell, "." for none.
const cells = (room, columns, rows) => {
    const layer = z.layer(room, "terrain"), out = [];
    for (let r = rows[0]; r <= rows[1]; r++) {
        let text = "";
        for (let c = columns[0]; c <= columns[1]; c++) { const tile = layer.tileAt(c, r); text += tile ? tile.id : "."; }
        out.push(text);
    }
    return out;
};
run("new_level", () => {
    const spec = level => ({ level: level, title: "", id: "room-1", name: "L", width: 480, height: 160 });
    const m = a.newLevel(spec("lab")), room = z.rooms(m)[0];
    firstView = tiled.mapEditor.currentMapView;
    const out = { active: tiled.activeAsset.fileName === z.path("levels/lab.tmj"), clean: !m.modified,
        layers: room.layers.map(l => l.className), size: [room.property("width"), room.property("height")] };
    drag(m, SOLID, [0, 9], [19, 9]); drag(m, SOLID, [29, 9], [25, 9]);
    drag(m, SOLID, [10, 5], [14, 5]); drag(m, SOLID, [26, 9], [40, 6]);
    a.setMode("");
    room.offset = Qt.point(96, 64);
    add(m, room, "pad", "pad-1", 32, 112);
    tiled.trigger("Save");
    LAB = read(z.path("levels/lab.tmj"));
    const demoText = read(z.path("levels/demo.tmj"));
    out.shared = m.tilesets[0] === z.rooms(demo())[0].map.tilesets[0];
    out.refused = ["demo", "lab", "../up", "Bad"].filter(level => {
        try { a.newLevel(spec(level)); return false; } catch (e) { return true; } }).length;
    out.kept = read(z.path("levels/demo.tmj")) === demoText && read(z.path("levels/lab.tmj")) === LAB
        && !File.exists(z.path("up.tmj")) && !File.exists(z.path("levels/Bad.tmj"));
    return out;
});
run("terrain", () => {
    const [m, room] = lab(), out = {};
    out.block = [step(m, () => drag(m, SOLID, [2, 1], [5, 3])), cells(room, [1, 6], [0, 4])];
    out.told = a.message();
    out.hole = [step(m, () => drag(m, CLEAR, [3, 1], [3, 2])), cells(room, [1, 6], [0, 4])];
    out.same = still(m, () => drag(m, CLEAR, [16, 1], [18, 3]));
    const edit = z.layer(room, "terrain").edit();
    edit.setTile(6, 9, m.tilesets[0].tile(5)); edit.apply();  // chosen by hand, and not to be changed
    drag(m, SOLID, [5, 8], [5, 8]);
    out.beside = cells(room, [4, 6], [8, 9]);
    out.edge = [step(m, () => drag(m, SOLID, [0, 0], [-4, -4])), cells(room, [0, 1], [0, 1])];
    a.setMode(SOLID);
    a.tool.mousePressed(2, 96 + 8, 64 + 8, 0);
    out.ended = [a.mode()];
    a.setMode(SOLID);
    demo();
    out.ended.push(a.mode());
    tiled.activeAsset = m;
    z.layer(room, "terrain").locked = true;
    out.locked = still(m, () => drag(m, SOLID, [16, 1], [18, 3])) && a.message().includes("「地形」已锁定");
    a.setMode("");
    return out;
});
run("landing", () => {
    const [m, room] = lab(), out = {};
    const put = (key, kind, x, y, fine) => { out[key] = at(a.place(m, room, kind, x, y, fine)); };
    put("thin", "guard", 200, 40); put("within8", "guard", 200, 88); put("beyond8", "guard", 200, 89);
    put("under_all", "guard", 200, 155); put("block", "guard", 432, 130); put("pad", "guard", 64, 100);
    put("below_pad", "guard", 64, 121); put("none", "exit", 357, 67); put("fine", "guard", 203, 41, true);
    put("low_edge", "guard", -50, -20); put("high_edge", "guard", 9999, 9999);
    put("none_high", "guard", 352, 999); put("none_low", "guard", 352, -20);
    put("rect", "pad", 200, 50); put("rect_high", "pad", 9999, 9999); put("rect_low", "pad", -10, -10);
    a.settings.step = 16; put("step16", "guard", 357, 70);
    a.settings.step = 1; put("step1", "guard", 357, 67); put("step1_high", "guard", 9999, 999);
    a.settings.step = 8;
    return out;
});
run("canvas", () => {
    const [m, room] = lab(), out = {}, t = a.tool;
    const down = (x, y, mods) => t.mousePressed(1, 96 + x, 64 + y, mods || 0);
    const move = (x, y, mods) => t.mouseMoved(96 + x, 64 + y, mods || 0);
    a.setMode("guard");
    out.place = step(m, () => { move(64, 140); down(64, 140); t.mouseReleased(); });
    const guard = obj(m, "room-1.guard-1");
    out.placed = at(guard);
    tiled.trigger("Save");
    add(m, room, "guard", "off", 99, 144);  // off the grid, so that any move would show
    out.click = still(m, () => { down(99, 134); move(100, 135); t.mouseReleased(); });
    out.drag = step(m, () => { down(64, 134); move(120, 90); move(180, 50); move(200, 30); t.mouseReleased(); });
    out.dragged = at(guard);
    out.fine = step(m, () => { down(200, 70); move(201, 31, SHIFT); move(203, 33, SHIFT); t.mouseReleased(); });
    out.fined = at(guard);
    m.selectedObjects = [guard];
    out.keys = [[RIGHT, 0], [RIGHT, SHIFT], [UP, 0], [DOWN, SHIFT], [LEFT, 0]].map(
        ([key, mods]) => [step(m, () => t.keyPressed(key, mods)), at(guard)]);
    return out;
});
run("ctrl_select", () => {
    const [m, room] = lab(), t = a.tool;
    const g = add(m, room, "guard", "g", 100, 144), h = add(m, room, "guard", "h", 200, 144);
    const down = (x, y, mods) => t.mousePressed(1, 96 + x, 64 + y, mods || 0);
    const chosen = () => m.selectedObjects.map(o => o.property("id")).sort();
    // A click with Ctrl at the body of a guard, or at (x, y).
    const click = (x, y) => { down(x, y, CTRL); t.mouseReleased(); return chosen(); };
    a.setMode("");
    const out = {};
    out.one = click(100, 134);
    out.two = click(200, 134);
    out.less = click(100, 134);
    out.again = click(100, 134);
    out.empty = click(300, 40);
    out.no_drag = still(m, () => { down(100, 134, CTRL); t.mouseMoved(96 + 150, 64 + 60, CTRL); t.mouseReleased(); });
    click(100, 134);  // the line above took it out
    out.both = chosen();
    out.keys = step(m, () => t.keyPressed(RIGHT, 0));
    out.at = [at(g), at(h)];
    down(100 + 1, 134); t.mouseReleased();
    out.plain = chosen();
    down(300, 40); t.mouseReleased();
    out.cleared = chosen();
    return out;
});
run("nudge", () => {
    const [m, room] = lab(), g = add(m, room, "guard", "g", 3, 3), p = add(m, room, "pad", "p", 430, 150);
    m.selectedObjects = [g];
    a.nudge(m, -16, -16);
    const low = at(g);
    m.selectedObjects = [g, p];
    return { low: low, one: step(m, () => a.nudge(m, 999, 999)), high: [at(g), at(p)] };
});
run("ground", () => {
    const [m, room] = lab(), pad = obj(m, "room-1.pad-1");
    const g = add(m, room, "guard", "g", 200, 20), h = add(m, room, "guard", "h", 64, 100);
    const n = add(m, room, "guard", "n", 352, 50);
    m.selectedObjects = [g, h, n, pad];
    const one = step(m, () => a.toGround(m)), told = a.message().includes("没有地面");
    tiled.trigger("Save");
    const again = still(m, () => a.toGround(m));
    m.selectedObjects = [];
    return { one: one, again: again && still(m, () => a.toGround(m)), at: [g, h, n, pad].map(at), told: told };
});
run("ids", () => {
    const [m, room] = lab(), found = o => [o.property("id"), o.name];
    const starts = [40, 100].map(x => found(a.place(m, room, "player_start", x, 140)));
    const other = a.addRoom(m, newRoom("b"));
    return { starts: starts, start: m.property("start"), offset: [other.offset.x, other.offset.y],
        other: found(a.place(m, other, "guard", 40, 40))[0], place: step(m, () => a.place(m, room, "guard", 200, 40)),
        room: step(m, () => a.addRoom(m, newRoom("c"))) };
});
run("copy", () => {
    const m = demo(), room = z.rooms(m)[0], out = {};
    select(m, "intro.guard-a", "intro.pad-1", "intro.exit");
    out.one = step(m, () => a.duplicate(m));
    out.copies = ["guard-a-2", "pad-2", "exit-2"].map(id => {
        const o = obj(m, "intro." + id);
        const inside = o.x === Math.round(o.x) && o.x >= 0 && o.x + o.width < 480 && o.y >= 0 && o.y < 160;
        return [o.name, o.layer.className, inside]; });
    out.feet = obj(m, "intro.guard-a-2").y;
    add(m, room, "guard", "guard-3", 100, 144).name = "守卫 3";
    out.names = ["guard-a", "guard-3", "guard-3"].map(
        id => { select(m, "intro." + id); const c = a.duplicate(m)[0]; return [c.property("id"), c.name]; });
    const original = obj(m, "intro.guard-b");
    select(m, "intro.guard-b");
    const twin = a.duplicate(m)[0];
    a.move(m, twin, 300, 80);
    m.macro("set", () => z.setValue(twin, "cooldown", 100));
    out.kept = [at(original), z.value(original, "cooldown"), z.value(twin, "cooldown"), z.value(twin, "patrol")];
    return out;
});
run("paste", () => {
    const m = demo(), room = z.rooms(m)[0], out = {};
    add(m, room, "guard", "guard-a", 300, 80, 0);  // first in the layer, but newer
    out.found = a.faults(m).objects.map(at);
    let n;
    out.one = step(m, () => { n = a.repair(m); });
    out.after = [n, at(obj(m, "intro.guard-a")), at(obj(m, "intro.guard-a-2"))];
    out.again = still(m, () => a.repair(m));
    const copy = new GroupLayer(room.name), layer = new ObjectGroup("o"), o = new MapObject(MapObject.Point, "G");
    copy.className = "room"; copy.setProperties(room.properties()); copy.offset = room.offset;
    layer.className = "objects"; o.className = "guard"; o.setProperty("id", "guard-a");
    layer.addObject(o); copy.addLayer(layer);
    m.macro("paste", () => m.insertLayerAt(0, copy));
    out.room = step(m, () => { n = a.repair(m); });
    out.rooms = [n, ...z.rooms(m).map(r => [r.property("id"), r.offset.x, r.offset.y, list(r).includes("guard-a")])];
    return out;
});
run("locks", () => {
    const out = {};
    for (const lock of ["objects", "room", "links"]) {
        const m = demo(), room = z.rooms(m)[0], t = a.tool, ox = room.offset.x, oy = room.offset.y;
        add(m, room, "guard", "guard-a", 300, 80);
        const g = obj(m, "intro.guard-b"), links = lock === "links";
        m.macro("lift", () => { g.pos = Qt.point(432, 40); });
        (lock === "room" ? room : z.layer(room, lock)).locked = true;
        const ops = {
            duplicate: () => a.duplicate(m), remove: () => a.remove(m), toGround: () => a.toGround(m),
            nudge: () => a.nudge(m, 1, 0), keys: () => t.keyPressed(RIGHT, 0),
            place: () => a.place(m, room, links ? "exit" : "guard", 100, 40, false) };
        // With only the exits locked, a selection over two layers must stay whole.
        if (!links) Object.assign(ops, {
            move: () => a.move(m, g, 100, 40), renumber: () => a.repair(m),
            drag: () => { t.mousePressed(1, ox + 432, oy + 30, 0); t.mouseMoved(ox + 200, oy + 60, 0); t.mouseReleased(); } });
        for (const key in ops) {
            select(m, "intro.guard-b", ...(links ? ["intro.exit"] : []));
            a.setMode("");
            out[lock + " " + key] = still(m, ops[key]) && a.message().includes("锁定");
        }
    }
    return out;
});
run("panel", () => {
    const m = demo(), room = z.rooms(m)[0], g = obj(m, "intro.guard-a"), out = {};
    const change = (label, value) => step(m, () => { widgets[label].value = value; });
    m.selectedObjects = [g];
    a.show(m);
    out.patrol = [change("巡逻半径", 20), g.property("patrol")];
    out.back = [change("巡逻半径", 12), g.property("patrol") === undefined];
    change("首次开火冷却", 90); change("首次开火冷却", 75); change("巡逻半径", 8);
    out.properties = g.properties();
    out.moved = [change("横坐标", 100), change("脚底高度", 80), at(g)];
    out.name = [step(m, () => type("显示名", "N")), g.name];
    tiled.trigger("Save");
    out.types = /"name":"(patrol|cooldown)",\s*"type":"(int|float)",\s*"value":8[,\s}]/.test(read(m.fileName));
    select(m, "intro.exit");
    a.show(m);
    out.style = [step(m, () => pick("出口样式", 1)), obj(m, "intro.exit").property("style")];
    pick("出口样式", 0);
    out.exit = obj(m, "intro.exit").properties();
    z.layer(room, "objects").locked = true;
    m.selectedObjects = [g];
    a.show(m);
    out.locked = ["巡逻半径", "横坐标"].map(
        label => still(m, () => { widgets[label].value = 33; }) && a.message().includes("锁定"));
    return out;
});
run("delete", () => {
    const m = demo(), out = {};
    m.macro("target", () => obj(m, "intro.exit").setProperty("target", "intro.start"));
    select(m, "intro.start");
    answer = false; asks = [];
    out.no = [still(m, () => a.remove(m)), asks.length, asks[0].includes("关卡起点"), asks[0].includes("intro.exit")];
    answer = true;
    out.yes = [step(m, () => a.remove(m)), obj(m, "intro.start") === null];
    m.undo(); asks = []; answer = false;
    select(m, "intro.start", "intro.exit");  // the exit goes too, so it is not listed
    a.remove(m);
    out.together = [asks[0].includes("关卡起点"), asks[0].includes("intro.exit")];
    select(m, "intro.guard-a", "intro.pad-1"); asks = [];
    out.plain = [step(m, () => a.remove(m)), asks.length, list(z.rooms(m)[0])];
    return out;
});
run("undo_all", () => {
    const [m, room] = lab(), before = content(m);
    a.place(m, room, "player_start", 40, 140); a.place(m, room, "exit", 440, 40);
    const g = a.place(m, room, "guard", 200, 40);
    a.move(m, g, 100, 140); m.selectedObjects = [g]; a.duplicate(m); a.nudge(m, 1, 0); a.toGround(m); a.remove(m);
    a.addRoom(m, newRoom("b"));
    for (let n = 0; m.modified && n < 40; n++) m.undo();
    return { clean: !m.modified, before: before, after: content(m) };
});
run("limits", () => {
    const m = demo(), pad = obj(m, "intro.pad-1"), out = {};  // 40 px wide
    m.selectedObjects = [pad]; a.show(m);
    widgets["横坐标"].value = 9999; out.x = pad.x;
    out.most = widgets["宽"].maximum;
    out.stay = still(m, () => { widgets["宽"].value = 260; }); out.width = pad.width;
    widgets["横坐标"].value = 400; widgets["宽"].value = 80; out.wide = pad.width;
    out.left = widgets["横坐标"].maximum;
    type("显示名", "N"); m.undo(); type("显示名", "N");
    out.again = pad.name;
    return out;
});
run("between_pixels", () => {
    const m = demo(), room = z.rooms(m)[0], g = add(m, room, "guard", "g", 361.33, 71.67);
    add(m, room, "guard", "out", 480, 40);
    const told = a.problems(m).map(text => [text.includes("不是整数"), text.includes("在房间外")]);
    z.layer(room, "objects").locked = true;
    const locked = still(m, () => a.repair(m)) && a.message().includes("锁定");
    z.layer(room, "objects").locked = false;
    return { told: told, locked: locked, one: step(m, () => a.repair(m)), at: at(g), left: a.problems(m).length };
});
run("copied_layer", () => {
    const m = demo(), room = z.rooms(m)[0], out = {};
    m.currentLayer = z.layer(room, "objects");
    tiled.trigger("DuplicateLayers");
    out.told = a.problems(m).filter(text => text.includes("多个对象图层")).length;
    tiled.trigger("RemoveLayers");  // the copy is the current layer
    out.left = [a.problems(m), room.layers.map(l => l.className), list(room)];
    return out;
});
run("undo_while_dragging", () => {
    const [m, room] = lab(), t = a.tool, objects = z.objects(room).length, out = {};
    const g = a.place(m, room, "guard", 200, 40);
    a.setMode("");
    t.mousePressed(1, 96 + 200, 64 + 70, 0); t.mouseMoved(96 + 240, 64 + 70, 0);
    m.undo();
    t.mouseReleased();
    out.clean = !m.modified;
    m.redo();
    out.back = at(obj(m, "room-1.guard-1"));
    m.undo();
    const other = a.addRoom(m, newRoom("b"));
    a.place(m, other, "guard", 100, 100);
    t.mousePressed(1, 608 + 100, 64 + 90, 0); t.mouseMoved(608 + 150, 64 + 90, 0);
    m.undo(); m.undo();
    t.mouseMoved(608 + 160, 64 + 90, 0); t.mouseReleased();
    return Object.assign(out, { rooms: z.rooms(m).length, objects: z.objects(room).length === objects, end: !m.modified });
});
run("room_form", () => {
    const first = demo();
    tiled.trigger("Zero5NewRoom");
    const create = widgets["创建"];
    widgets["房间编号"].text = "b"; widgets["房间名"].text = "";
    const second = demo();
    create.click();
    const out = { other: [z.rooms(first).length, z.rooms(second).length] };
    tiled.activeAsset = first;
    create.click();
    out.back = z.rooms(first).map(room => room.property("id"));
    return out;
});
run("room_without_size", () => {
    const [m, room] = lab(), raw = new GroupLayer("raw");
    raw.className = "room"; raw.setProperty("width", "480"); raw.setProperty("height", "160");  // text
    m.macro("raw", () => m.addLayer(raw));
    m.currentLayer = raw;
    a.tool.activated.call({ map: m });
    a.addRoom(m, newRoom("b"));
    return { rooms: z.rooms(m).map(r => r.offset.x), told: a.problems(m).filter(text => text.includes("raw")).length };
});
run("room_without_terrain", () => {
    const [m, room] = lab();
    m.macro("cut", () => room.removeLayer(z.layer(room, "terrain")));
    a.setMode("guard");
    a.tool.mouseMoved(96 + 100, 64 + 100, 0); a.tool.mousePressed(1, 96 + 100, 64 + 100, 0); a.tool.mouseReleased();
    const guard = at(obj(m, "room-1.guard-1"));
    a.setMode(SOLID);
    return { guard: guard, paint: still(m, () => drag(m, SOLID, [1, 1], [2, 2])) };
});
// Tiled also takes the tool last used on a type of layer when the user chooses such a layer.
run("pick_layer", () => {
    const m = demo();
    m.currentLayer = z.layer(z.rooms(m)[0], "objects");
    a.tool.activated.call({ map: m });
    return { layer: m.currentLayer.className };
});
run("wall", () => {
    const [m, room] = lab(), g = add(m, room, "guard", "g", 0, 144);
    tiled.trigger("Save");
    m.selectedObjects = [g];
    return { still: still(m, () => a.tool.keyPressed(LEFT, 0)) };
});
// The layout of levels/demo.tmj from nothing.
run("rebuild", () => {
    let m = a.newLevel({ level: "rebuilt", title: "两屏示例", id: "intro", name: "起步场", width: 480, height: 160 });
    const room = z.rooms(m)[0];
    drag(m, SOLID, [0, 9], [29, 9]); drag(m, SOLID, [18, 5], [29, 9]);
    a.setMode("");
    const drawn = room => JSON.stringify(cells(room, [0, 29], [0, 9])), same = drawn(room) === drawn(z.rooms(demo())[0]);
    tiled.activeAsset = m;
    const put = (kind, x, y, id, name) => {
        const o = a.place(m, room, kind, x, y, false);
        m.macro("name", () => { o.setProperty("id", id); o.name = name; });
        return o;
    };
    put("player_start", 40, 150, "start", "出生点");
    const pad = put("pad", 240, 112, "pad-1", "踏板 1");
    put("guard", 168, 140, "guard-a", "守卫 A");
    const b = put("guard", 432, 60, "guard-b", "守卫 B");
    put("exit", 464, 50, "exit", "出口");
    a.move(m, pad, 220, 112);
    m.selectedObjects = [pad]; a.show(m); widgets["宽"].value = 40;
    m.selectedObjects = [b]; a.show(m); widgets["首次开火冷却"].value = 90; widgets["巡逻半径"].value = 8;
    m.macro("level", () => { m.setProperty("level_id", "demo"); m.setProperty("start", "intro.start"); });
    tiled.activeAsset = m;
    tiled.trigger("Save");
    const path = m.fileName, clean = !m.modified;
    write(z.path("levels/first.tmp.tmj"), read(path));
    tiled.close(m);
    m = tiled.open(path);
    save(m, "second.tmp.tmj");
    return { clean: clean, reopened: !m.modified, tiles: same };
});
run("registry", () => z.registry());
run("installed", () => ["apply", "assistant", "author", "diagnostics", "play", "review"].filter(name => !z[name]));
run("foreign_map", () => {
    const m = new TileMap();
    m.setTileSize(32, 32);
    tiled.mapFormat("json").write(m, z.path("levels/plain.tmj"));
    const plain = tiled.open(z.path("levels/plain.tmj"));
    let refused = false;
    try { a.addRoom(plain, newRoom("b")); } catch (e) { refused = true; }
    return { refused: refused, still: still(plain, () => a.show(plain)) };
});
var last;
later("panel_lock", () => {
    last = demo();
    a.show(last);
    widgets["对象"].checked = true;  // rebuilds the panel this box is in
    return { locked: z.layer(z.rooms(last)[0], "objects").locked };
});
later("panel_buttons", () => {
    const m = last, room = z.rooms(m)[0], out = { shown: widgets["对象"].checked };
    widgets["对象"].checked = false;
    out.open = !z.layer(room, "objects").locked;
    select(m, "intro.guard-a"); a.show(m);
    out.enter = ["守卫", "画实心地面", "复制", "新建房间…"].filter(label => widgets[label].autoDefault || widgets[label].default);
    widgets["复制"].click();
    out.copied = obj(m, "intro.guard-a-2") !== null;
    widgets["撤销"].click(); out.undone = obj(m, "intro.guard-a-2") === null;
    widgets["重做"].click(); out.redone = obj(m, "intro.guard-a-2") !== null;
    type("关卡名", "新名"); type("房间名", "新房间");
    out.names = [m.property("name"), room.name];
    pick("吸附", 1); out.step = a.settings.step; pick("吸附", 0);
    widgets["脚点自动落地"].checked = false; out.ground = a.settings.ground; widgets["脚点自动落地"].checked = true;
    widgets["保存"].click(); out.saved = !m.modified;
    widgets["守卫"].click(); out.mode = a.mode(); a.setMode("");
    out.view = Math.round(firstView.scale * 10);
    room.locked = true; tiled.trigger("Save");
    out.rename = still(m, () => type("房间名", "X"));
    room.locked = false;
    m.macro("lost", () => obj(m, "intro.exit").setProperty("target", "intro.gone"));
    select(m, "intro.exit"); a.show(m);
    return out;
});
const problem = "intro.exit 通往的 intro.gone 不存在";
later("", () => { last.shown = [problem in widgets]; pick("通往", 0); });
later("", () => { last.shown.push(problem in widgets); tiled.trigger("Save"); widgets["横坐标"].value = 100; last.undo(); });
later("panel_problems", () => ({ shown: last.shown, undone: widgets["横坐标"].value }));
const opened = [];
const again = open => {
    later("", () => { for (const dialog of dialogs.splice(0)) if (dialog.close) dialog.close(); });
    later("", open);
};
again(() => { select(last, "intro.guard-b"); a.show(last); opened.push(widgets["显示名"].text); });
for (const action of ["Zero5NewLevel", "Zero5NewRoom", "Zero5NewLevel"])
    again(() => { tiled.trigger(action); opened.push("关卡编号" in widgets); });
again(() => { a.show(last); opened.push(widgets["显示名"].text); });
later("reopened", () => opened);
// The line of the status bar tells where the object is now, not where it was when clicked.
later("status", () => {
    const m = demo(), room = z.rooms(m)[0], t = a.tool, out = {};
    a.show(m);
    const { x, y } = room.offset, g = obj(m, "intro.guard-a");
    a.setMode("");
    t.mousePressed(1, x + 168, y + 140, 0); t.mouseReleased();
    out.clicked = [a.message(), t.statusInfo];
    a.nudge(m, 1, 0);
    out.nudged = [a.message(), t.statusInfo];
    m.undo();
    out.undone = a.message();
    a.move(m, g, 100, 144);
    out.moved = a.message();
    m.macro("gone", () => z.layer(room, "objects").removeObject(g));
    out.gone = a.message();
    return out;
});
later("outside", () => {
    const m = demo(), room = z.rooms(m)[0], out = {};
    a.show(m);
    a.setMode("");
    const press = modifiers => a.press(m, 1, room.offset.x - 40, room.offset.y - 40, modifiers);
    const chosen = () => m.selectedObjects.map(o => z.fullId(o));
    select(m, "intro.guard-a", "intro.guard-b");
    press(CTRL); out.ctrl = chosen();
    press(0); out.plain = [chosen(), a.message().indexOf("点在房间里面")];
    select(m, "intro.guard-a");
    a.setMode("guard");
    press(0); out.placing = [chosen(), a.message(), a.mode()];
    a.setMode("");
    return out;
});
later("spawns", () => {
    const m = demo(), room = z.rooms(m)[0], about = () => a.problems(m).filter(t => t.indexOf("起点") >= 0), out = {};
    out.fine = about();
    m.macro("unset", () => m.removeProperty("start")); out.unchosen = about();
    m.macro("wrong", () => m.setProperty("start", "intro.gone")); out.wrong = about();
    m.macro("none", () => z.layer(room, "objects").removeObject(obj(m, "intro.start"))); out.none = about();
    m.macro("unset", () => m.removeProperty("start")); out.neither = about();
    return out;
});
// The panel is as low as what it shows, after much and after little.
const turns = () => { for (let i = 0; i < 8; i++) later("", () => {}); };
const size = () => { const d = dialogs[dialogs.length - 1]; return [d.geometry.height, d.minimumSizeHint.height]; };
later("", () => { last = demo(); select(last, "intro.guard-b"); a.show(last); });
turns();
later("full", size);
later("", () => { last.selectedObjects = []; a.show(last); });
turns();
later("empty", size);
later("words", () => {
    m = last;
    m.macro("lost", () => obj(m, "intro.exit").setProperty("target", "intro.gone"));
    a.show(m);
    return [widgets["intro.exit 通往的 intro.gone 不存在"].minimumWidth];
});
var m;
// A dialog that is laid out only after it was first asked to be low, and until then cannot be
// lower than what was in it before. The real one does so on some screens, not without one.
var slow, asked = 0;
later("", () => {
    let least = 500, rect = Qt.rect(0, 0, 360, 900);
    slow = { get geometry() { return rect; }, set geometry(next) {
        rect = Qt.rect(next.x, next.y, next.width, Math.max(next.height, least));
        least = 120; asked++;
    } };
    z.shrink(() => slow);
});
turns();
later("slow_layout", () => [slow.geometry.height, asked]);
"""


class InTiled:
    """One Tiled start for a class of tests."""
    extra = {}

    @classmethod
    def setUpClass(cls):
        tiled = os.environ.get("TILED_BIN") or shutil.which("tiled")
        if not tiled:
            raise unittest.SkipTest("needs Tiled 1.12.x: set TILED_BIN or put tiled on PATH")
        temporary = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temporary.cleanup)
        folder = Path(temporary.name).resolve()
        version = subprocess.run([tiled, "--version"], env=environment(folder), capture_output=True, timeout=20).stdout
        if b" 1.12." not in version:
            raise unittest.SkipTest("needs Tiled 1.12.x, found %r" % version.decode().strip())
        cls.records, cls.repo = drive(tiled, folder, PRELUDE + cls.script, cls.extra)

    def record(self, name):
        record = self.records[name]
        self.assertNotIn("error", record)
        return record

    def assert_registry(self):
        """The extension also labels a choice of templates; catalog.py does not."""
        found, expected = self.record("registry"), registry(self.repo)
        del expected["modules"]
        for name, kind in found["kinds"].items():
            for key, spec in kind["properties"].items():
                other = expected["kinds"][name]["properties"][key]
                if "labels" in spec and "labels" not in other:
                    labels = {t: expected["templates"][t]["label"] for t in other["values"]}
                    self.assertEqual(spec.pop("labels"), labels)
        self.assertEqual(found, expected)


class Authoring(InTiled, unittest.TestCase):
    script = SCENARIOS

    def test_terrain(self):
        """0 1 2 are the tiles of an upper edge, 4 and 6 those of the sides, 3 and 7 inner corners, 5 plain."""
        self.assertEqual(self.record("terrain"), {
            "block": [True, ["......", ".0112.", ".4556.", ".4556.", "......"]],
            "hole": [True, ["......", ".0.02.", ".4.46.", ".4136.", "......"]],
            "told": "画地形　4 × 3 格", "same": True, "beside": [".0.", "135"],
            "edge": [True, ["6.", ".."]], "ended": ["", ""], "locked": True})

    def test_positions_between_pixels(self):
        self.assertEqual(self.record("between_pixels"), {
            "told": [[True, False], [False, True]], "locked": True, "one": True, "at": [361, 71], "left": 1})

    def test_map_of_another_project(self):
        self.assertEqual(self.record("foreign_map"), {"refused": True, "still": True})

    def test_panel_is_rebuilt_after_its_own_signals(self):
        self.assertEqual(self.record("panel_lock"), {"locked": True})
        self.assertEqual(self.record("panel_buttons"), {
            "shown": True, "open": True, "enter": [], "copied": True, "undone": True, "redone": True,
            "names": ["新名", "新房间"], "step": 16, "ground": False, "saved": True, "mode": "guard",
            "view": 15, "rename": True})  # 480 px of room across 720 of canvas
        self.assertEqual(self.record("panel_problems"), {"shown": [True, False], "undone": 464})

    def test_closed_dialogs_open_again(self):
        self.assertEqual(self.record("reopened"), ["守卫 B", True, False, True, "守卫 B"])

    def test_landing_steps_and_edges(self):
        self.assertEqual(self.record("landing"), {
            "thin": [200, 80], "within8": [200, 80], "beyond8": [200, 144], "under_all": [200, 144],
            "block": [432, 96], "pad": [64, 112], "below_pad": [64, 144], "none": [360, 64], "fine": [203, 41],
            # x 0 and 472 are the last half cells inside; column 29 has its top at 96
            "low_edge": [0, 144], "high_edge": [472, 96], "none_high": [352, 152], "none_low": [352, 0],
            # a pad of 48 x 6 centred on the mouse and kept inside
            "rect": [176, 48], "rect_high": [432, 152], "rect_low": [0, 0],
            # the last pad above reaches under x 479
            "step16": [352, 64], "step1": [357, 67], "step1_high": [479, 152]})

    def test_canvas_place_drag_and_keys(self):
        self.assertEqual(self.record("canvas"), {
            "place": True, "placed": [64, 144], "click": True,
            "drag": True, "dragged": [200, 80],  # feet wanted at 200, 40
            "fine": True, "fined": [203, 43],    # moved by 3 and 33 - 70
            "keys": [[True, [204, 43]], [True, [220, 43]], [True, [220, 42]], [True, [220, 58]], [True, [219, 58]]]})

    def test_ctrl_selects_several(self):
        self.assertEqual(self.record("ctrl_select"), {
            "one": ["g"], "two": ["g", "h"], "less": ["h"], "again": ["g", "h"], "empty": ["g", "h"], "no_drag": True,
            "both": ["g", "h"], "keys": True, "at": [[101, 144], [201, 144]], "plain": ["g"], "cleared": []})

    def test_nudge_stays_inside(self):
        self.assertEqual(self.record("nudge"), {"low": [0, 0], "one": True, "high": [[479, 159], [432, 154]]})

    def test_to_ground(self):
        self.assertEqual(self.record("ground"), {
            "one": True, "again": True, "at": [[200, 80], [64, 112], [352, 50], [32, 112]], "told": True})

    def test_ids_start_and_rooms(self):
        self.assertEqual(self.record("ids"), {
            "starts": [["player-start-1", "出生点 1"], ["player-start-2", "出生点 2"]], "other": "guard-1",
            "start": "room-1.player-start-1", "offset": [608, 64], "place": True, "room": True})

    def test_copy(self):
        self.assertEqual(self.record("copy"), {
            "one": True, "feet": 144,
            "copies": [["守卫 A 2", "objects", True], ["踏板 2", "objects", True], ["出口 2", "links", True]],
            "names": [["guard-a-3", "守卫 A 3"], ["guard-4", "守卫 4"], ["guard-5", "守卫 5"]],
            "kept": [[432, 80], 90, 100, 8]})

    def test_renumber_pasted(self):
        self.assertEqual(self.record("paste"), {
            "found": [[300, 80]], "one": True, "after": [1, [168, 144], [300, 80]], "again": True, "room": True,
            "rooms": [1, ["intro-2", 608, 64, True], ["intro", 96, 64, True]]})  # 96 + 480 + 32

    def test_locks(self):
        record = self.record("locks")
        self.assertEqual(len(record), 9 + 9 + 6)
        self.assertEqual([what for what, kept_and_told in record.items() if not kept_and_told], [])

    def test_panel(self):
        self.assertEqual(self.record("panel"), {
            "patrol": [True, 20], "back": [True, True], "properties": {"id": "guard-a", "patrol": 8},
            "moved": [True, True, [100, 80]], "name": [True, "N"], "types": True, "style": [True, "shutter"], "exit": {"id": "exit"},
            "locked": [True, True]})

    def test_status_follows_the_object(self):
        record = self.record("status")
        at = lambda x: "守卫 A　%d, 144" % x
        self.assertEqual(record["clicked"], [at(168)] * 2)
        self.assertEqual(record["nudged"], [at(169)] * 2)
        self.assertEqual((record["undone"], record["moved"], record["gone"]), (at(168), at(100), ""))

    def test_click_beside_the_rooms_drops_the_selection(self):
        self.assertEqual(self.record("outside"), {
            "ctrl": ["intro.guard-a", "intro.guard-b"], "plain": [[], -1],
            "placing": [["intro.guard-a"], "点在房间里面", "guard"]})

    def test_missing_spawn_or_start(self):
        none = "还没有出生点，摆一个就会成为关卡起点"
        self.assertEqual(self.record("spawns"), {
            "fine": [], "unchosen": ["还没有选关卡起点"], "wrong": ["关卡起点 intro.gone 不存在"],
            "none": [none], "neither": [none]})

    def test_panel_shrinks_with_what_it_shows(self):
        (full, needs_full), (empty, needs_empty) = self.record("full"), self.record("empty")
        self.assertEqual((full, empty), (needs_full, needs_empty))
        self.assertLess(empty, full)
        self.assertGreaterEqual(self.record("words")[0], 360 - 24)  # else as high as a narrower label

    def test_every_file_of_the_extension_is_installed(self):
        self.assertEqual(self.record("installed"), [])

    def test_shrinking_goes_on_until_the_dialog_is_laid_out(self):
        self.assertEqual(self.record("slow_layout"), [120, 5])

    def test_delete_asks_first(self):
        self.assertEqual(self.record("delete"), {
            "no": [True, 1, True, True], "yes": [True, True], "together": [True, False],
            "plain": [True, 0, ["exit", "guard-b", "start"]]})

    def test_new_level(self):
        self.assertEqual(self.record("new_level"), {
            "active": True, "clean": True, "shared": True, "layers": ["terrain", "objects", "links"], "size": [480, 160],
            "refused": 4, "kept": True})

    def test_undo_all_restores_the_map(self):
        record = self.record("undo_all")
        self.assertTrue(record["clean"])
        self.assertEqual(record["after"].splitlines(), record["before"].splitlines())

    def test_limits_follow_the_other_fields(self):
        self.assertEqual(self.record("limits"), {
            "x": 440, "most": 40, "stay": True, "width": 40, "wide": 80, "left": 400, "again": "N"})

    def test_copied_layer_is_reported_and_repaired(self):
        self.assertEqual(self.record("copied_layer"), {"told": 1, "left": [
            [], ["terrain", "objects", "links"], ["exit", "guard-a", "guard-b", "pad-1", "start"]]})

    def test_undo_while_dragging(self):
        self.assertEqual(self.record("undo_while_dragging"), {
            "clean": True, "back": [200, 80], "rooms": 1, "objects": True, "end": True})

    def test_room_form_keeps_to_its_map(self):
        self.assertEqual(self.record("room_form"), {"other": [1, 1], "back": ["intro", "b"]})

    def test_room_without_size(self):
        self.assertEqual(self.record("room_without_size"), {"rooms": [96, 608], "told": 1})

    def test_tool_leaves_the_chosen_layer(self):
        self.assertEqual(self.record("pick_layer"), {"layer": "objects"})

    def test_room_without_terrain(self):
        self.assertEqual(self.record("room_without_terrain"), {"guard": [104, 104], "paint": True})

    def test_arrow_against_the_edge_leaves_no_step(self):
        self.assertEqual(self.record("wall"), {"still": True})

    def test_demo_from_nothing_exports_the_same(self):
        self.assertEqual(self.record("rebuild"), {"clean": True, "reopened": True, "tiles": True})
        texts = []
        for name in ("first", "second"):
            out = self.repo / ("build/%s.json" % name)
            run = subprocess.run([sys.executable, "-B", str(self.repo / "tools/level/export.py"),
                                  str(self.repo / ("levels/%s.tmp.tmj" % name)), "-o", str(out)],
                                 capture_output=True, timeout=30)
            self.assertEqual(run.returncode, 0, run.stderr.decode())
            texts.append(out.read_bytes())
        golden = (ROOT / "tools/tests/fixtures/level_demo.json").read_bytes()
        self.assertEqual(json.loads(texts[0]), json.loads(golden))
        self.assertEqual(texts[0], texts[1])

    def test_registry_of_the_core(self):
        self.assert_registry()


def rectangle(label, layer, **more):
    return dict({"label": label, "layer": layer, "shape": "rectangle", "anchor": "top-left", "edit": "any",
                 "preview": {"color": "#ff00ff"}, "runtime": {"source": "x.gd", "offset": [0, 0]}, "properties": {}},
                **more)


WET = {"label": "湿", "type": "bool", "default": False, "edit": "any"}
FACING = {"label": "朝向", "type": "string", "values": ["left", "right"], "default": "left", "edit": "any"}
# "alpha" extends a kind that only a later file registers.
MODULES = {
    "alpha": {"extend": {"spikes": {"wet": WET}, "guard": {"facing": FACING}},
              "templates": {"aaa_guard": {"label": "A", "kind": "guard", "runtime": "x.gd"}}},
    "hazards": {"layers": {"hazards": {"label": "机关", "type": "objectgroup"}},
                "kinds": {"spikes": rectangle("尖刺", "hazards", height=8, min_width=64)}},
}
EXTRA_JS = """var zero5 = zero5 || [];
zero5.push(function () { throw new Error("broken on purpose"); });
zero5.push(function (z5) { z5.action({ id: "%s", text: "x", run: () => {} }); });
"""
MODULE_SCENARIOS = r"""
run("actions", () => tiled.actions.filter(id => /^(Extra|Zero5(Panel|Copy)$)/.test(id)).sort());
run("module", () => {
    const m = demo(), room = z.rooms(m)[0];
    const one = step(m, () => a.place(m, room, "spikes", 100, 50, false));
    const o = obj(m, "intro.spikes-1");
    const out = { one: one, object: [o.name, o.x, o.y, o.width, o.height, o.layer.className, o.layer.name],
        layers: a.addRoom(m, newRoom("b")).layers.map(l => l.className) };
    a.show(m); m.selectedObjects = [o]; a.show(m);
    widgets["湿"].checked = true; out.wet = o.property("wet");
    widgets["湿"].checked = false; out.dry = o.property("wet") === undefined;
    return out;
});
run("registry", () => z.registry());
run("wrong_modules", () => {
    write(z.path("tools/level/modules/yy.json"), "{");
    write(z.path("tools/level/modules/zz.json"), JSON.stringify({ extend: { ghost: { a: {} }, guard: {} } }));
    const m = demo();
    a.show(m);  // reads the files again
    const out = [a.problems(m).map(text => /[a-z]+\.json/.exec(text)[0]), Object.keys(z.registry().kinds).includes("spikes")];
    for (const name of ["yy", "zz"]) File.remove(z.path("tools/level/modules/" + name + ".json"));
    return out;
});
"""


class Modules(InTiled, unittest.TestCase):
    """Module files, and further script files before and after main.js."""
    script = MODULE_SCENARIOS
    extra = {
        **{"tools/level/modules/%s.json" % name: json.dumps(dict(data, catalog=1, module=name, owner="test"))
           for name, data in MODULES.items()},
        **{"tools/tiled/%s.js" % name: EXTRA_JS % ("Extra_" + name) for name in ("aaa", "zzz")},
        "tools/tiled/bbb.js": 'throw new Error("this file is broken");\n'}

    def test_every_installer_runs(self):
        self.assertEqual(self.record("actions"), ["Extra_aaa", "Extra_zzz", "Zero5Copy", "Zero5Panel"])

    def test_new_kind_without_code(self):
        # 64 wide around x 100 starts at 68, on the half cell grid 72; y 50 becomes 48
        self.assertEqual(self.record("module"), {
            "one": True, "object": ["尖刺 1", 72, 48, 64, 8, "hazards", "机关"],
            "layers": ["terrain", "objects", "links", "hazards"], "wet": True, "dry": True})

    def test_wrong_modules_are_named(self):
        self.assertEqual(self.record("wrong_modules"), [["yy.json", "zz.json"], True])

    def test_registry_with_modules(self):
        self.assertIn("spikes", self.record("registry")["kinds"])
        self.assert_registry()


class GuardDrag(InTiled, unittest.TestCase):
    module = "tools/level/modules/profiles.json"
    extra = {module: (ROOT / module).read_text(encoding="utf-8")}
    script = r"""
run("guard_drag", () => {
    const m = tiled.activeAsset, guard = obj(m, "intro.guard-a"), t = a.tool;
    a.show(m);
    a.setMode("");
    guard.setProperty("template", "armored_guard");
    const picture = z.picture, frames = [];
    z.picture = (...args) => {
        const overlay = picture(...args), draw = overlay.frame;
        overlay.frame = (...rect) => { frames.push(rect.slice(0, 4)); draw(...rect); };
        return overlay;
    };
    try {
        const drag = x => {
            t.mouseMoved(96 + guard.x, 64 + guard.y - 10, 0);
            t.mousePressed(1, 96 + guard.x, 64 + guard.y - 10, 0);
            frames.length = 0;
            t.mouseMoved(96 + x, 64 + guard.y - 10, SHIFT);
            const ghost = frames[frames.length - 1];
            t.mouseReleased();
            return [ghost, at(guard)];
        };
        const heavy = drag(200);
        guard.setProperty("frame", "standard");
        return [heavy, drag(224)];
    } finally { z.picture = picture; }
});
"""

    def test_drag_uses_template_and_local_frame(self):
        self.assertEqual(self.record("guard_drag"), [
            [[188, 108, 24, 36], [200, 144]],
            [[215, 114, 18, 30], [224, 144]],
        ])


if __name__ == "__main__":
    unittest.main()
