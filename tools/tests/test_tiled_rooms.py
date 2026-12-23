"""Tests of the connections between rooms in the map editor (tools/tiled/rooms.js) and of
painting ladders, inside Tiled. One start of Tiled serves the whole file; the harness is that
of test_tiled_author.py. The findings and the numbers are compared with what the game says
about the same maps (prototype/scripts/runtime/level_passages.gd), which needs the engine."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from test_tiled_author import PRELUDE, ROOT, drive  # noqa: E402
import test_level_play as game  # noqa: E402

TILED = os.environ.get("TILED_BIN") or shutil.which("tiled")
STYLES = ["hall", "shutter", "lock", "drop", "bend", "ladder", "boss"]

SCENARIOS = r"""
const c = z.connections, ESC = 16777216;
const junction = () => open(read(z.path("levels/junction.tmj")));
const P = (room, x, y) => [room.offset.x + x, room.offset.y + y];
const room = (m, id) => z.rooms(m).find(r => r.property("id") === id);
const target = (m, id) => z.value(obj(m, id), "target");
const targets = m => {
    const found = {};
    for (const r of z.rooms(m)) for (const o of z.objects(r)) if (o.className === "exit") found[z.fullId(o)] = z.value(o, "target");
    return found;
};
const half = (m, from, to) => {
    c.hover(m, from[0], from[1]); c.press(m, 1, from[0], from[1]);
    c.hover(m, (from[0] + to[0]) / 2, (from[1] + to[1]) / 2); c.hover(m, to[0], to[1]);
};
const go = (m, from, to) => { half(m, from, to); c.release(m); return c.status(); };
const table = m => {
    const t = c.read(m);
    return {
        rooms: t.rooms.map(r => [r.id, r.number, r.entered]),
        faults: t.faults.map(f => [f.why, f.room, f.ids.slice().sort()]),
        states: [].concat(...t.rooms.map(r => r.ways.map(w => [w.id, w.state])))
    };
};
const spawns = m => [].concat(...z.rooms(m).map(r => z.objects(r).filter(o => o.className === "player_start").map(z.fullId))).sort();
function addExit(m, r, id, style, x, y, to, gate) {
    const o = new MapObject(MapObject.Point, "");
    o.className = "exit"; o.pos = Qt.point(x, y); o.setProperty("id", id); o.setProperty("style", style);
    o.setProperty("target", to || "");
    if (gate) o.setProperty("gate", gate);
    m.macro("add", () => z.layer(r, "links").addObject(o));
    return o;
}
const set = (m, id, key, value) => m.macro("set", () => z.setValue(obj(m, id), key, value));
// The points where the drags start and end.
const HUB_UP = m => P(room(m, "hub"), 232, 30), HUB_EAST = m => P(room(m, "hub"), 456, 130);
const LEDGE = m => P(room(m, "vault"), 40, 65);

// --- 6. ladders ----------------------------------------------------------------------
const tilesets = m => m.tilesets.map(t => t.name);
// So that no open map or tab has the ladder tileset, and it has to be opened.
const closeOthers = keep => { for (const asset of tiled.openAssets.slice()) if (asset !== keep) tiled.close(asset); };
run("ladder", () => {
    const m = demo(), r = z.rooms(m)[0], before = tilesets(m);
    closeOthers(m);
    const open_before = tiled.openAssets.length;
    const one = step(m, () => a.paint(m, r, "ladder", 4, 4, 1, 5));
    const first = tilesets(m), count = () => m.tilesets.length;
    a.paint(m, r, "ladder", 6, 4, 1, 5);
    const out = { before, one, first, second: count(), tabs: tiled.openAssets.length - open_before,
        front: tiled.activeAsset === m };
    out.ground = [0, 60, 70, 76, 100, 130].map(y => a.ground(r, 72, y));
    out.text = save(m, "ladder.tmj");
    m.undo(); m.undo();
    out.undone = tilesets(m);
    return out;
});
run("ladder_over_ground", () => {
    // a ladder that stands on ground, and one that hangs from a block of ground
    const m = demo(), r = z.rooms(m)[0];
    a.paint(m, r, "ladder", 2, 7, 1, 2);
    a.paint(m, r, "solid", 8, 2, 1, 1);
    a.paint(m, r, "ladder", 8, 3, 1, 3);
    return [a.ground(r, 40, 0), a.ground(r, 136, 0), a.ground(r, 136, 48), a.ground(r, 136, 90)];
});

// --- 1. dragging -------------------------------------------------------------------
run("to_spawn", () => {
    const m = junction(), before = m.modified;
    let status;
    const one = step(m, () => { status = go(m, HUB_UP(m), LEDGE(m)); });
    const after = target(m, "hub.up");
    m.undo();
    const back = [target(m, "hub.up"), m.modified];
    m.redo();
    return { before, one, after, back, redone: target(m, "hub.up"), status, selected: m.selectedObjects.map(z.fullId) };
});
run("new_spawn", () => [["hub.east", 5], ["hub.east", 80], ["hub.east", 300], ["shaft.down", 5], ["shaft.down", 300]].map(row => {
    const m = junction(), old = spawns(m), was = target(m, row[0]);
    const from = row[0] === "hub.east" ? HUB_EAST(m) : P(room(m, "shaft"), 40, 295);
    const one = step(m, () => go(m, from, P(room(m, "vault"), row[1], 120)));
    const made = spawns(m).filter(id => !old.includes(id));
    const spot = made.length === 1 ? at(obj(m, made[0])) : null;
    const out = { one, made, spot, leads: target(m, row[0]) === made[0] };
    m.undo();
    out.undone = [spawns(m).length === old.length, target(m, row[0]) === was, m.modified];
    return out;
}));
run("same_room_spawn", () => {
    const m = junction();
    go(m, HUB_UP(m), P(room(m, "hub"), 320, 130));
    return target(m, "hub.up");
});
run("nothing", () => {
    const out = {};
    const tried = (name, fn) => { const m = junction(); out[name] = [still(m, () => fn(m)), m.modified, c.status()]; };
    tried("own_room", m => go(m, HUB_UP(m), P(room(m, "hub"), 100, 100)));
    tried("onto_exit", m => go(m, HUB_UP(m), P(room(m, "shaft"), 40, 295)));
    tried("outside", m => go(m, HUB_UP(m), [2000, 2000]));
    tried("right_click", m => { half(m, HUB_UP(m), LEDGE(m)); c.press(m, 2, 0, 0); c.release(m); });
    tried("from_spawn", m => go(m, P(room(m, "hub"), 40, 130), LEDGE(m)));
    tried("from_nothing", m => go(m, P(room(m, "hub"), 100, 50), LEDGE(m)));
    return out;
});
// Undo by its key while the button is held: what was undone stays so, and nothing is connected.
run("undo_while_held", () => ["hover", "release"].map(first => {
    const m = junction();
    go(m, HUB_UP(m), LEDGE(m));
    half(m, HUB_EAST(m), LEDGE(m));
    m.undo();
    if (first === "hover") c.hover(m, ...LEDGE(m));
    const status = c.status();
    c.release(m);
    const after = [target(m, "hub.up"), target(m, "hub.east")];
    m.redo();
    return { status, after, end: c.status(), redone: target(m, "hub.up") };
}));
run("stray", () => {
    const m = junction(), texts = [z.stray(m).length];
    const shaft = room(m, "shaft"), vault = room(m, "vault");
    m.macro("nest", () => { m.removeLayer(shaft); vault.addLayer(shaft); });
    texts.push(z.stray(m), a.problems(m).filter(text => text.includes("掉进")).length);
    m.undo();
    const ground = z.layer(room(m, "shaft"), "terrain");
    m.macro("out", () => { room(m, "shaft").removeLayer(ground); m.addLayer(ground); });
    texts.push(z.stray(m));
    return texts;
});
run("short_drag", () => [3, 5].map(by => {
    const m = junction(), shaft = room(m, "shaft");
    add(m, shaft, "player_start", "near", 62, 304);
    const before = target(m, "shaft.down");
    c.press(m, 1, shaft.offset.x + 49, shaft.offset.y + 300);
    c.hover(m, shaft.offset.x + 49 + by, shaft.offset.y + 300);
    c.release(m);
    return [before, target(m, "shaft.down")];
}));
run("locked", () => {
    const out = {};
    const tried = (name, lock, to) => {
        const m = junction();
        lock(m);
        const spot = to(m);
        out[name] = [still(m, () => go(m, HUB_UP(m), spot)), c.status()];
    };
    const empty = m => P(room(m, "vault"), 300, 100);
    tried("exit_layer", m => { z.layer(room(m, "hub"), "links").locked = true; }, LEDGE);
    tried("exit_room", m => { room(m, "hub").locked = true; }, LEDGE);
    tried("target_room", m => { room(m, "vault").locked = true; }, empty);
    tried("target_objects", m => { z.layer(room(m, "vault"), "objects").locked = true; }, empty);
    const m = junction();
    half(m, HUB_UP(m), LEDGE(m));
    z.layer(room(m, "hub"), "links").locked = true;
    out.while_held = [still(m, () => c.release(m)), c.status()];
    return out;
});

// --- 2. the order and the place of rooms --------------------------------------------
run("reorder", () => {
    const m = junction();
    const first = { targets: targets(m), table: table(m), file: "order_before.tmj" };
    save(m, first.file);
    const hub = room(m, "hub");
    m.removeLayerAt(0);
    m.addLayer(hub);
    const shaft = room(m, "shaft"), vault = room(m, "vault");
    hub.offset = Qt.point(1600, 640);
    shaft.offset = Qt.point(-800, 32);
    vault.offset = Qt.point(0, -960);
    save(m, "order_after.tmj");
    return { first, after: { targets: targets(m), table: table(m) }, layers: m.layers.map(l => l.property("id")) };
});

// --- 3. deleting a spawn that an exit names -----------------------------------------
run("delete", () => {
    const m = junction();
    select(m, "vault.west");
    answer = false; asks = [];
    const kept = [still(m, () => a.remove(m)), !!obj(m, "vault.west"), asks.length, asks[0] || ""];
    answer = true; asks = [];
    select(m, "vault.west");
    a.remove(m);
    const gone = { asked: asks.length, spawn: !!obj(m, "vault.west"), faults: table(m).faults };
    save(m, "deleted.tmj");
    go(m, HUB_EAST(m), LEDGE(m));
    gone.repaired = [target(m, "hub.east"), table(m).faults];
    save(m, "repaired.tmj");
    const own = junction();
    own.removeObjects([obj(own, "vault.west")]);
    return { kept, gone, own: table(own).faults };
});

// --- 4. findings, numbers and mouths, also saved for the game -------------------------
const variants = {
    sample: m => {},
    broken: m => set(m, "hub.east", "target", "vault.none"),
    unreachable: m => set(m, "hub.up", "target", ""),
    shut: m => set(m, "shaft.across", "gate", "shut"),
    allshut: m => set(m, "hub.up", "gate", "shut"),
    overlap: m => addExit(m, room(m, "vault"), "gate-b", "boss", 100, 192, "vault.west"),
    overlap_doors: m => { addExit(m, room(m, "shaft"), "door-a", "shutter", 80, 304, "hub.start");
                          addExit(m, room(m, "shaft"), "door-b", "lock", 130, 300, "hub.start"); },
    end: m => addExit(m, room(m, "shaft"), "out", "hall", 216, 304, ""),
    endless: m => set(m, "vault.finish", "target", "hub.start"),
    stuck: m => { m.macro("r", () => z.layer(room(m, "vault"), "links").removeObject(obj(m, "vault.finish")));
                  addExit(m, room(m, "shaft"), "out", "hall", 216, 304, ""); },
    unused: m => add(m, room(m, "hub"), "player_start", "extra", 100, 144),
    // drop mouths reach 24 px up and down, so this one overlaps and the next does not
    overlap_drop: m => addExit(m, room(m, "shaft"), "above", "hall", 40, 280, "hub.start"),
    apart_drop: m => addExit(m, room(m, "shaft"), "above", "hall", 40, 273, "hub.start"),
    ladder_48: m => a.paint(m, room(m, "hub"), "", 14, 0, 1, 3),
    ladder_64: m => a.paint(m, room(m, "hub"), "", 14, 0, 1, 4),
    // nobody gets into the shaft, so its ladder is not looked at
    ladder_unreached: m => { set(m, "hub.up", "target", ""); addExit(m, room(m, "shaft"), "bare", "ladder", 200, 40, ""); },
    near: m => { obj(m, "vault.west").pos = Qt.point(23, 192); },
    door_24: m => { obj(m, "vault.west").pos = Qt.point(24, 192); },
    door_120: m => { obj(m, "vault.west").pos = Qt.point(120, 192); },
    far: m => { obj(m, "vault.west").pos = Qt.point(121, 192); },
    far_twice: m => { addExit(m, room(m, "shaft"), "door-a", "shutter", 80, 304, "hub.landing");
                      addExit(m, room(m, "shaft"), "door-b", "lock", 80, 230, "hub.landing"); },
};
for (const name in variants)
    run("variant_" + name, () => {
        const m = junction();
        variants[name](m);
        save(m, "variant_" + name + ".tmj");
        return table(m);
    });
run("mouths", () => {
    const m = junction(), vault = room(m, "vault");
    set(m, "shaft.across", "target", "vault.ledge");
    const made = %(styles)s.map((style, i) => addExit(m, vault, "m-" + style, style, 60 + 50 * i, 100 + 8 * i, ""));
    save(m, "mouths.tmj");
    return made.map(o => [z.fullId(o), c.mouth(o)]);
});

// --- 5. the picture ------------------------------------------------------------------
// The colour at a place of a room, or of the canvas, in picture `layer` of the preview.
function pixels(m, layer) {
    const drawn = c.tool.preview.layerAt(layer || 0), cell = drawn.region().boundingRect, image = drawn.tileAt(cell.x, cell.y).image;
    const left = cell.x * 16, top = (cell.y + 1) * 16 - image.height;
    const origin = z.roomOf(m.currentLayer).offset;
    const at = (x, y) => image.pixel(Math.round(x - origin.x - left), Math.round(y - origin.y - top)) >>> 0;
    at.size = [image.width, image.height];
    at.from = [left + origin.x, top + origin.y];
    return at;
}
const along = (at, from, to) => {
    const found = [];
    for (let i = 0; i <= 40; i++) {
        const t = 0.15 + 0.7 * i / 40;
        found.push(at(from[0] + (to[0] - from[0]) * t, from[1] + (to[1] - from[1]) * t));
    }
    return found;
};
const show = (m, id) => { const r = room(m, id || "hub"); c.hover(m, r.offset.x + 8, r.offset.y + 8); };
run("lines", () => {
    const out = {};
    const tried = (name, change) => {
        const m = junction();
        change(m);
        show(m);
        const area = c.mouth(obj(m, "shaft.across"));
        const from = P(room(m, "shaft"), area[0] + area[2] / 2, area[1] + area[3] / 2), to = P(room(m, "vault"), 40, 64);
        const at = pixels(m);
        out[name] = { line: along(at, from, to), cross: [at(from[0] + 10, from[1] + 10), at(from[0] - 10, from[1] + 10)] };
    };
    tried("open", m => {});
    tried("wait", m => set(m, "shaft.across", "style", "lock"));
    tried("shut", m => set(m, "shaft.across", "gate", "shut"));
    tried("broken", m => set(m, "shaft.across", "target", "vault.nothing"));
    return out;
});
run("room_marks", () => {
    const m = junction();
    set(m, "hub.up", "target", "");
    show(m);
    const at = pixels(m);
    const out = {};
    for (const r of z.rooms(m)) {
        const x = r.offset.x, y = r.offset.y + 100;
        out[r.property("id")] = [at(x - 2, y), at(x, y)];
    }
    return out;
});
run("drag_picture", () => {
    const m = junction(), out = {};
    show(m);
    const from = P(room(m, "hub"), 232, 26), middle = (to) => {
        const at = pixels(m, 1);
        return at((from[0] + to[0]) / 2, (from[1] + to[1]) / 2);
    };
    half(m, HUB_UP(m), LEDGE(m));
    out.valid = [c.tool.preview.layerCount, middle(P(room(m, "vault"), 40, 64))];
    c.hover(m, 2000, 700);
    out.invalid = [c.tool.preview.layerCount, middle([2000, 700])];
    c.release(m);
    out.after = c.tool.preview.layerCount;
    return out;
});

// --- 7. edges -------------------------------------------------------------------------
run("no_start", () => {
    const m = junction();
    m.macro("s", () => m.setProperty("start", ""));
    show(m);
    return Object.assign(table(m), { drawn: c.tool.preview.layerCount,
        dragged: (go(m, HUB_UP(m), LEDGE(m)), target(m, "hub.up")) });
});
run("no_rooms", () => {
    const m = new TileMap();
    m.setTileSize(16, 16);
    const found = c.read(m);
    c.hover(m, 5, 5); c.press(m, 1, 5, 5); c.hover(m, 50, 50); c.release(m);
    return [found.rooms.length, found.faults.map(f => f.why), c.tool.preview.layerCount];
});
run("no_terrain", () => {
    const m = junction(), vault = room(m, "vault");
    vault.removeLayerAt(0);
    go(m, HUB_EAST(m), P(vault, 300, 100));
    const made = obj(m, target(m, "hub.east"));
    const out = { made: made ? [z.fullId(made), at(made)] : null, current: z.roomOf(m.currentLayer).property("id"),
        drawn: c.tool.preview.layerCount };
    const bare = junction();
    for (const r of z.rooms(bare)) r.removeLayerAt(0);
    show(bare);
    out.bare = [c.tool.preview.layerCount, go(bare, HUB_UP(bare), LEDGE(bare)).length > 0, target(bare, "hub.up")];
    return out;
});
run("large", () => {
    const m = junction(), vault = room(m, "vault");
    vault.setProperty("width", 4096);
    vault.setProperty("height", 2048);
    const out = [];
    for (const x of [16, 4000]) {
        c.hover(m, vault.offset.x + x, vault.offset.y + 16);
        const at = pixels(m);
        out.push({ size: at.size, from: at.from, holds: at.from[0] <= vault.offset.x + x && vault.offset.x + x < at.from[0] + at.size[0] });
    }
    return out;
});
run("odd_places", () => {
    const m = junction(), hub = room(m, "hub"), shaft = room(m, "shaft"), vault = room(m, "vault");
    hub.offset = Qt.point(-1001, -707);
    shaft.offset = Qt.point(-1333, -1203);
    vault.offset = Qt.point(-447, -555);
    show(m);
    const line = along(pixels(m), P(shaft, 216, 160), P(vault, 40, 64));
    go(m, HUB_UP(m), LEDGE(m));
    return { line, target: target(m, "hub.up") };
});
run("thirty", () => {
    const m = junction();
    for (const r of z.rooms(m)) m.removeLayer(r);
    const made = [];
    for (let i = 1; i <= 30; i++) made.push(a.addRoom(m, newRoom("r" + String(i).padStart(2, "0"))));
    made.forEach((r, i) => {
        add(m, r, "player_start", "in", 40, 144);
        addExit(m, r, "on", "hall", 200, 144, i < 29 ? "r" + String(i + 2).padStart(2, "0") + ".in" : "");
    });
    m.macro("start", () => m.setProperty("start", "r01.in"));
    show(m, "r01");
    c.show();
    return { numbers: c.read(m).rooms.map(r => [r.id, r.number]), faults: table(m).faults,
        rows: Object.keys(widgets).filter(k => /^\d\d　/.test(k)), pages: Object.keys(widgets).filter(k => / \/ /.test(k)) };
});

// --- the tool in Tiled, and painting with it --------------------------------------------
var tm, pm;
later(null, () => { tm = junction(); c.start(tm); });
later(null, () => {});
later("escape", () => {
    const tool = c.tool, from = HUB_UP(tm), to = LEDGE(tm);
    const out = { map: !!tool.map, inHand: tiled.mapEditor.selectedTool.name };
    const drag = between => {
        tool.mouseMoved(from[0], from[1], 0); tool.mousePressed(1, from[0], from[1], 0);
        tool.mouseMoved(to[0], to[1], 0); between(); tool.mouseReleased();
    };
    out.cancelled = [still(tm, () => drag(() => tool.keyPressed(ESC, 0))), c.status()];
    drag(() => tool.keyPressed(65, 0));
    out.other_key = target(tm, "hub.up");
    return out;
});
later(null, () => { pm = demo(); });
later(null, () => {});
later(null, () => { closeOthers(pm); a.setMode("paint:ladder"); });
later(null, () => {});
later(null, () => {});
const stroke = column => {
    const r = z.rooms(pm)[0], t = a.tool, x = r.offset.x + 16 * column + 8;
    t.mouseMoved(x, r.offset.y + 72, 0); t.mousePressed(1, x, r.offset.y + 72, 0);
    t.mouseMoved(x, r.offset.y + 136, 0); t.mouseReleased();
};
later(null, () => stroke(4));
later(null, () => {});
later(null, () => {});
later(null, () => stroke(6));  // the tool still paints
later(null, () => {});
later("keeps_tool", () => {
    const layer = z.layer(z.rooms(pm)[0], "terrain");
    const cell = (column, row) => { const t = layer.tileAt(column, row); return t ? t.className : ""; };
    return { tool: tiled.mapEditor.selectedTool.name, front: tiled.activeAsset === pm, tilesets: tilesets(pm),
        cells: [cell(4, 3), cell(4, 4), cell(4, 8), cell(4, 9), cell(6, 4)] };
});
""" % {"styles": json.dumps(STYLES)}

# Says what the game makes of exported levels: rooms in its order, faults and mouths.
GAME = r"""
extends SceneTree
const Builder := preload("res://scripts/runtime/level_builder.gd")
const Passage := preload("res://scripts/runtime/factory_passage.gd")

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var found := {}
	for path in args.slice(1):
		var built := Builder.open(path)
		var one := {"problems": built.problems}
		if built.problems.is_empty():
			var route: RefCounted = built.route
			one.rooms = range(route.size()).map(func(i: int) -> String: return route.zone(i).id)
			one.faults = route.faults.map(func(f: Dictionary) -> Array:
				var ids: Array = f.objects.duplicate()
				ids.sort()
				return [f.why, f.room, ids])
			var mouths := {}
			for i in route.size():
				for way: Dictionary in route.ways(i):
					var rect := Passage.mouth(way, route.zone(i).size.x)
					mouths[way.id] = [rect.position.x, rect.position.y, rect.size.x, rect.size.y]
			one.mouths = mouths
		found[path.get_file().get_basename()] = one
	FileAccess.open(args[0], FileAccess.WRITE).store_string(JSON.stringify(found))
	quit()
"""

# (why, room, ids) that the panel and the picture have to tell about, written from the maps.
FAULTS = {
    "sample": [],
    "broken": [["broken", "hub", ["hub.east"]], ["unused", "vault", ["vault.west"]]],
    "unreachable": [["unreachable", "shaft", []], ["shut", "vault", []],
                    ["unused", "hub", ["hub.landing"]], ["unused", "vault", ["vault.ledge"]]],
    "ladder_unreached": [["unreachable", "shaft", []], ["shut", "vault", []],
                         ["unused", "hub", ["hub.landing"]], ["unused", "vault", ["vault.ledge"]]],
    "shut": [["shut", "vault", []], ["endless", "", []]],
    "overlap_drop": [["overlap", "shaft", ["shaft.above", "shaft.down"]]],
    "apart_drop": [],
    "ladder_48": [],
    "ladder_64": [["ladder", "hub", ["hub.up"]]],
    "near": [["near", "vault", ["vault.west"]]],
    "door_24": [],
    "door_120": [],
    "far": [["far", "vault", ["vault.west"]]],
    "far_twice": [["far", "hub", ["hub.landing"]]],
    "allshut": [["shut", "shaft", []], ["shut", "vault", []], ["endless", "", []]],
    "overlap": [],
    "overlap_doors": [["overlap", "shaft", ["shaft.door-a", "shaft.door-b"]]],
    "end": [["end", "shaft", ["shaft.out"]], ["end", "vault", ["vault.finish"]]],
    "endless": [["endless", "", []]],
    "stuck": [["stuck", "vault", []]],
    "unused": [["unused", "hub", ["hub.extra"]]],
}

CASE = FOLDER = REPO = RECORDS = None


def setUpModule():
    global FOLDER, REPO, RECORDS
    if not TILED:
        raise unittest.SkipTest("needs Tiled 1.12 (TILED_BIN)")
    FOLDER = tempfile.TemporaryDirectory(prefix="z5rooms-")
    modules = {"tools/level/modules/" + path.name: path.read_text(encoding="utf-8")
               for path in (ROOT / "tools/level/modules").glob("*.json")}
    RECORDS, REPO = drive(TILED, Path(FOLDER.name), PRELUDE + SCENARIOS, modules)


def tearDownModule():
    if FOLDER:
        FOLDER.cleanup()


def python(*args):
    return subprocess.run([sys.executable, "-B", *map(str, args)], capture_output=True, text=True, timeout=30)


def validated(name):
    done = python(ROOT / "tools/level/validate.py", REPO / "levels" / name)
    return done.returncode, done.stdout + done.stderr


def exported(name):
    """The level file of a map that Tiled saved, as a dict, and where it is."""
    out = Path(FOLDER.name, "out", name + ".json")
    done = python(ROOT / "tools/level/export.py", REPO / "levels" / (name + ".tmj"), "-o", out)
    assert done.returncode == 0, done.stdout + done.stderr
    return json.loads(out.read_text(encoding="utf-8")), out


def exits(level):
    return {item["id"]: item["properties"]["target"] for room in level["rooms"] for item in room["objects"]
            if item["kind"] == "exit"}


def sorted_faults(faults):
    return sorted(faults, key=json.dumps)


class Base(unittest.TestCase):
    def record(self, name):
        self.assertIn(name, RECORDS)
        value = RECORDS[name]
        if isinstance(value, dict):
            self.assertNotIn("error", value)
        return value


class Dragging(Base):
    def test_exit_to_spawn_is_one_undo_step(self):
        record = self.record("to_spawn")
        self.assertIn("hub.up", record.pop("status"))
        self.assertEqual(record, {"before": False, "one": True, "after": "vault.ledge", "back": ["shaft.foot", False],
                                  "redone": "vault.ledge", "selected": ["hub.up"]})

    def test_empty_place_of_another_room_makes_a_spawn(self):
        # a door leads in at x 24..120, other styles where the mouse is; all land on the floor
        for found, x in zip(self.record("new_spawn"), (24, 80, 120, 8, 304)):
            with self.subTest(x):
                self.assertEqual(found, {"one": True, "made": ["vault.player-start-1"], "spot": [x, 192],
                                         "leads": True, "undone": [True, True, False]})

    def test_spawn_of_the_own_room(self):
        self.assertEqual(self.record("same_room_spawn"), "hub.landing")

    def test_what_changes_nothing(self):
        record = self.record("nothing")
        self.assertEqual(sorted(record), ["from_nothing", "from_spawn", "onto_exit", "outside", "own_room", "right_click"])
        for name, (same, modified, status) in record.items():
            self.assertEqual((same, modified), (True, False), name)
            self.assertTrue(status, name)

    def test_undo_while_the_button_is_held(self):
        for record in self.record("undo_while_held"):
            self.assertEqual((record["after"], record["redone"]), (["shaft.foot", "vault.west"], "vault.ledge"), record)
            self.assertIn("已取消", record["end"])
        self.assertIn("已取消", self.record("undo_while_held")[0]["status"])

    def test_less_than_4_px_is_a_click(self):
        short, long = self.record("short_drag")
        self.assertEqual(short, ["hub.landing", "hub.landing"])
        self.assertEqual(long, ["hub.landing", "shaft.near"])

    def test_locked(self):
        record = self.record("locked")
        self.assertEqual(sorted(record), ["exit_layer", "exit_room", "target_objects", "target_room", "while_held"])
        for name, (same, status) in record.items():
            self.assertTrue(same, name)
            self.assertIn("已锁定", status, name)

    def test_escape_through_the_tool(self):
        record = self.record("escape")
        self.assertEqual((record["map"], record["inHand"]), (True, "连接房间"))
        self.assertTrue(record["cancelled"][0], record)
        self.assertEqual(record["other_key"], "vault.ledge")


class Order(Base):
    def test_targets_and_numbers_do_not_depend_on_order_or_place(self):
        record = self.record("reorder")
        self.assertEqual(record["layers"], ["shaft", "vault", "hub"])
        first, after = record["first"], record["after"]
        self.assertEqual(after["targets"], first["targets"])
        self.assertEqual(after["table"], first["table"])
        self.assertEqual([row[:2] for row in first["table"]["rooms"]], [["hub", 1], ["vault", 2], ["shaft", 3]])
        before, later = exported("order_before")[0], exported("order_after")[0]
        self.assertEqual(exits(later), exits(before))
        self.assertEqual(exits(before), first["targets"])
        self.assertEqual(later["start"], before["start"])


class Layers(Base):
    def test_layers_that_slipped_out_of_their_room(self):
        before, nested, listed, out = self.record("stray")
        self.assertEqual((before, len(nested), listed, len(out)), (0, 1, 1, 1))
        self.assertIn("「梯井」掉进了房间「仓库」", nested[0])
        self.assertIn("「地形」不在任何房间里", out[0])


class Deleting(Base):
    def test_asks_and_names_the_exit(self):
        same, there, asked, text = self.record("delete")["kept"]
        self.assertEqual((same, there, asked), (True, True, 1))
        self.assertIn("vault.west", text)
        self.assertIn("hub.east", text)

    def test_broken_until_connected_anew(self):
        record = self.record("delete")
        gone = record["gone"]
        self.assertEqual((gone["asked"], gone["spawn"]), (1, False))
        self.assertIn(["broken", "hub", ["hub.east"]], gone["faults"])
        self.assertIn(["broken", "hub", ["hub.east"]], record["own"])
        self.assertEqual(gone["repaired"], ["vault.ledge", []])

    def test_export_refuses_the_broken_map(self):
        self.record("delete")
        code, output = validated("deleted.tmj")
        self.assertEqual(code, 1, output)
        self.assertIn("vault.west", output)
        self.assertEqual(validated("repaired.tmj")[0], 0)


class Findings(Base):
    def test_each_kind(self):
        for name, wanted in FAULTS.items():
            with self.subTest(name):
                found = self.record("variant_" + name)["faults"]
                if name == "overlap":
                    wanted = [["overlap", "vault", ["vault.finish", "vault.gate-b"]]]
                self.assertEqual(sorted_faults(found), sorted_faults(wanted))

    def test_states(self):
        states = dict(self.record("variant_sample")["states"])
        self.assertEqual(states, {"hub.east": "shut", "hub.up": "open", "shaft.across": "open", "shaft.down": "open",
                                  "vault.finish": "end"})
        self.assertEqual(dict(self.record("variant_broken")["states"])["hub.east"], "broken")

    @unittest.skipUnless(game.HAS_GAME, "needs Linux, Godot 4.7 and the imported project")
    def test_the_game_says_the_same(self):
        names = ["variant_" + name for name in FAULTS if name != "broken"] + ["mouths", "order_after"]
        paths = [exported(name)[1] for name in names]
        script, out, home = Path(FOLDER.name, "faults.gd"), Path(FOLDER.name, "game.json"), Path(FOLDER.name, "godot-home")
        home.mkdir(exist_ok=True)
        script.write_text(GAME, encoding="utf-8")
        # a file from before exits had a gate: all of them count as "style", so nothing is shut
        old = json.loads(paths[names.index("variant_shut")].read_text(encoding="utf-8"))
        for room in old["rooms"]:
            for item in room["objects"]:
                if item["kind"] == "exit":
                    del item["properties"]["gate"]
        paths.append(Path(FOLDER.name, "out", "no_gates.json"))
        paths[-1].write_text(json.dumps(old), encoding="utf-8")
        done = game.finish([str(game.ENGINE), "--headless", "--path", str(ROOT / "prototype"), "-s", str(script),
                            "--", str(out), *map(str, paths)], game.environment(home), limit=40)
        self.assertTrue(out.is_file(), done.stdout + done.stderr)
        answers = json.loads(out.read_text(encoding="utf-8"))
        self.assertEqual((answers["no_gates"]["problems"], answers["no_gates"]["faults"]), ([], []))
        for name in names:
            with self.subTest(name):
                answer = answers[name]
                self.assertEqual(answer["problems"], [])
                if name == "mouths":
                    for full, mouth in self.record("mouths"):
                        self.assertEqual(answer["mouths"][full], mouth, full)
                    self.assertEqual(len(self.record("mouths")), len(STYLES))
                    continue
                editor = self.record(name) if name.startswith("variant_") else self.record("reorder")["after"]["table"]
                self.assertEqual(answer["rooms"], [row[0] for row in editor["rooms"] if row[1]])
                self.assertEqual(sorted_faults(answer["faults"]), sorted_faults(editor["faults"]))


class Picture(Base):
    def test_lines_have_the_colour_of_their_state(self):
        record = self.record("lines")
        share = lambda name, color: record[name]["line"].count(color) / len(record[name]["line"])
        self.assertGreater(share("open", 0xff4dffb8), 0.9)
        self.assertGreater(share("wait", 0xffffd23f), 0.9)
        self.assertTrue(0.3 < share("shut", 0xffff4a4a) < 0.7, share("shut", 0xffff4a4a))
        self.assertEqual(share("broken", 0xffff4a4a), 0)

    def test_broken_exit_has_a_cross(self):
        record = self.record("lines")
        self.assertEqual(record["broken"]["cross"], [0xffff4a4a] * 2)
        self.assertNotIn(0xffff4a4a, record["open"]["cross"])

    def test_rooms_are_marked(self):
        record = self.record("room_marks")
        self.assertEqual(record["shaft"], [0xffff4a4a, 0xffff4a4a])  # no exit leads there
        self.assertEqual(record["vault"], [0xffffd23f, 0xffffd23f])  # behind a shut exit
        outside, edge = record["hub"]
        self.assertEqual((outside, edge), (0, 0xb0b0b0b0))  # white at 176 of 255, read back premultiplied

    def test_line_being_dragged(self):
        self.assertEqual(self.record("drag_picture"), {
            "valid": [2, 0xffffffff], "invalid": [2, 0xffb0b0b0], "after": 1})


class Ladder(Base):
    def test_tileset_is_added_by_reference_in_the_same_step(self):
        record = self.record("ladder")
        self.assertEqual((record["before"], record["one"], record["first"], record["second"], record["undone"]),
                         (["greybox"], True, ["greybox", "ladder"], 2, ["greybox"]))
        self.assertEqual((record["tabs"], record["front"]), (0, True))
        sources = [entry.get("source", "") for entry in json.loads(record["text"])["tilesets"]]
        self.assertEqual([Path(source).name for source in sources], ["greybox.tsj", "ladder.tsj"])

    def test_saved_map_passes(self):
        self.record("ladder")
        code, output = validated("ladder.tmj")
        self.assertEqual(code, 0, output)

    def test_only_the_top_of_a_ladder_is_ground(self):
        # ladder over rows 4..8 of the column, floor at 144
        self.assertEqual(self.record("ladder")["ground"], [64, 64, 64, 144, 144, 144])
        # standing on the floor; a block at y 32 with a ladder hanging below it
        self.assertEqual(self.record("ladder_over_ground"), [112, 32, 144, 144])

    def test_the_tool_stays_in_hand(self):
        record = self.record("keeps_tool")
        self.assertEqual(record, {"tool": "摆放和移动对象", "front": True, "tilesets": ["greybox", "ladder"],
                                  "cells": ["", "ladder", "ladder", "solid", "ladder"]})


class Edges(Base):
    def test_map_without_start(self):
        record = self.record("no_start")
        self.assertEqual([row[1] for row in record["rooms"]], [0, 0, 0])
        self.assertEqual((record["faults"], record["drawn"], record["dragged"]),
                         ([["start", "", []]], 1, "vault.ledge"))

    def test_map_without_rooms(self):
        self.assertEqual(self.record("no_rooms"), [0, ["start"], 0])

    def test_rooms_without_terrain(self):
        record = self.record("no_terrain")
        self.assertEqual(record["made"][0], "vault.player-start-1")
        self.assertEqual((record["current"] != "vault", record["drawn"]), (True, 1))
        self.assertEqual(record["bare"], [0, True, "vault.ledge"])

    def test_only_a_part_of_a_large_map_is_drawn(self):
        for found in self.record("large"):
            self.assertEqual((found["size"][0], found["size"][1] <= 1600, found["holds"]), (2560, True, True), found)

    def test_rooms_at_negative_and_odd_positions(self):
        record = self.record("odd_places")
        self.assertEqual(record["target"], "vault.ledge")
        self.assertGreater(record["line"].count(0xff4dffb8) / len(record["line"]), 0.9)

    def test_thirty_rooms(self):
        record = self.record("thirty")
        self.assertEqual(record["numbers"], [["r%02d" % i, i] for i in range(1, 31)])
        self.assertEqual(record["faults"], [])
        self.assertEqual([row[:2] for row in record["rows"]], ["01", "02", "03", "04"])
        self.assertEqual(record["pages"], ["1 / 8"])


if __name__ == "__main__":
    unittest.main()
