"""Tests of encounters and events in the map editor (tools/tiled/events.js, and what changed
with it in author.js, rooms.js and main.js), inside Tiled. One start of Tiled serves the whole
file; the harness is that of test_tiled_author.py. What they have to do is in
tools/level/ENCOUNTERS.md. The findings are compared with what the game says about the same
maps (level_events.gd and level_passages.gd), which needs the engine."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import test_tiled_author  # noqa: E402
from test_tiled_author import PRELUDE, ROOT, drive  # noqa: E402
import test_level_play as game  # noqa: E402

TILED = os.environ.get("TILED_BIN") or shutil.which("tiled")
PANEL = "Zero5 遭遇组和事件"

SCENARIOS = r"""
const e = z.events, c = z.connections, ESC = 16777216;
// The dialogs of each title apart, with what their lists offer and the titles of their parts.
const boards = {};
const Remembering = Dialog;
Dialog = function (title) {
    const dialog = Remembering(title), board = boards[title] = { w: {}, items: {}, parts: [] };
    return new Proxy(dialog, {
        set(target, key, value) { target[key] = value; return true; },
        get(target, key) {
            const value = target[key];
            if (typeof value !== "function" || key === "finished") return value;
            return (...args) => {
                if (key === "clear") { board.w = {}; board.items = {}; board.parts = []; }
                const widget = value.apply(target, args);
                if (key === "addSeparator") board.parts.push(args[0] || "");
                else if (key.startsWith("add") && widget) board.w[args[0]] = widget;
                if (key === "addComboBox") board.items[args[0]] = args[1].slice();
                return widget;
            };
        }
    });
};
for (const mode of ["ManualRows", "SameWidgetRows"]) Dialog[mode] = Remembering[mode];

const ambush = () => open(read(z.path("levels/ambush.tmj")));
const room = (m, id) => z.rooms(m).find(r => r.property("id") === id);
const P = (m, id, x, y) => [room(m, id).offset.x + x, room(m, id).offset.y + y];
// The middle of an object on the canvas.
function C(m, id) {
    const o = obj(m, id), r = z.roomOf(o.layer);
    let x = o.x, y = o.y;
    if (o.className === "exit") { const [l, t, w, h] = c.mouth(o); x = l + w / 2; y = t + h / 2; }
    else if (o.className === "encounter") { x += o.width / 2; y += o.height / 2; }
    else if (o.className === "guard") y -= 15;
    else if (o.className === "boss") y -= 28;
    return [r.offset.x + x, r.offset.y + y];
}
function put(m, roomId, layerKey, kind, id, x, y, props, size) {
    const r = room(m, roomId), o = new MapObject(kind === "encounter" ? MapObject.Rectangle : MapObject.Point, "");
    o.className = kind; o.pos = Qt.point(x, y); o.setProperty("id", id);
    if (size) o.size = Qt.size(size[0], size[1]);
    for (const key in props || {}) o.setProperty(key, props[key]);
    let layer = z.layer(r, layerKey);
    m.macro("put", () => {
        if (!layer) { layer = new ObjectGroup(layerKey); layer.className = layerKey; r.addLayer(layer); }
        layer.addObject(o);
    });
    return o;
}
const set = (m, id, key, value) => m.macro("set", () => z.setValue(obj(m, id), key, value));
const event = (m, roomId, id, x, when, source, what, target, more) => put(m, roomId, "events", "event", id, x, 16,
    Object.assign({ when: when, source: source, do: what, target: target || "" }, more || {}));
const value = (m, id, key) => z.value(obj(m, id), key);
const half = (m, from, to) => {
    e.hover(m, from[0], from[1]); e.press(m, 1, from[0], from[1]);
    e.hover(m, (from[0] + to[0]) / 2, (from[1] + to[1]) / 2); e.hover(m, to[0], to[1]);
};
const go = (m, from, to) => { half(m, from, to); e.release(m); return e.status(); };
const events = (m, id) => {
    const found = {};
    for (const x of e.read(m).rooms[id].events) found[x.object.property("id")] = [x.when, x.source, x.when === "hp" ? x.hp : null, x.do, x.target];
    return found;
};

// --- 1. the table ------------------------------------------------------------------------
run("table", () => {
    const m = ambush(), t = e.read(m), out = {};
    for (const id in t.rooms) {
        const here = t.rooms[id];
        out[id] = {
            groups: here.groups.map(g => [g.id, g.numbers, g.numbers.map(n => g.members.filter(x => x.wave === n).map(x => x.id)), g.begins]),
            events: here.events.map(x => [x.id, x.fits, x.can]),
            sentences: here.events.map(x => e.sentence(m, x)), about: here.groups.map(e.about)
        };
    }
    out.openers = t.openers("yard.gate").map(x => x.id);
    out.finishers = [t.finishers("yard").map(x => x.id), t.finishers("nest").map(x => x.id)];
    out.states = [].concat(...c.read(m).rooms.map(r => r.ways.map(w => [w.id, w.state])));
    set(m, "yard.gate-opens", "delay", 30); set(m, "yard.gate-opens", "times", 3); set(m, "yard.ambush", "trigger", "room");
    set(m, "nest.fight", "trigger", "event");
    event(m, "nest", "a", 40, "start", "nest.fight", "shut", "");
    event(m, "nest", "b", 72, "clear", "", "start", "nest.fight");
    const after = e.read(m);
    out.more = [e.sentence(m, after.rooms.yard.events[0]), e.about(after.rooms.yard.groups[0]), e.about(after.rooms.nest.groups[0]),
        e.sentence(m, after.rooms.nest.events[0]), e.sentence(m, after.rooms.nest.events[1])];
    put(m, "yard", "events", "encounter", "hollow", 100, 48, {}, [32, 96]);
    out.hollow = e.read(m).rooms.yard.groups.map(g => e.about(g)).filter(text => text.includes("还没有敌人"));
    return out;
});

// --- 2. findings -------------------------------------------------------------------------
const second = (m, trigger) => {
    put(m, "yard", "events", "encounter", "second", 440, 48, trigger ? { trigger: trigger } : {}, [32, 96]);
    put(m, "yard", "objects", "guard", "extra", 480, 144, { group: "yard.second" });
};
// Two groups that start each other when cleared.
const circle = (m, there, back) => {
    second(m, "event");
    event(m, "yard", "to-second", 100, "clear", "yard.ambush", "start", "yard.second", { times: there });
    event(m, "yard", "to-first", 130, "clear", "yard.second", "start", "yard.ambush", { times: back });
};
const variants = {
    sample: m => {},
    no_source: m => set(m, "yard.gate-opens", "source", ""),
    wrong_source: m => set(m, "nest.rage", "when", "clear"),
    no_target: m => set(m, "yard.gate-opens", "target", ""),
    wrong_target: m => set(m, "nest.rage", "target", "nest.fight"),
    idle: m => set(m, "yard.ambush", "trigger", "event"),
    empty: m => put(m, "yard", "events", "encounter", "hollow", 100, 48, {}, [32, 96]),
    closed: m => set(m, "yard.gate-opens", "do", "shut"),
    closed_passable: m => { set(m, "yard.gate", "gate", "style"); set(m, "yard.gate-opens", "do", "shut"); set(m, "yard.gate-opens", "when", "start"); },
    loop_self: m => event(m, "yard", "again", 100, "clear", "yard.ambush", "start", "yard.ambush", { times: 3 }),
    loop_two: m => circle(m, 1, 99),
    loop_both: m => circle(m, 99, 2),
    loop_boss: m => event(m, "nest", "call", 60, "hp", "nest.bat", "start", "nest.fight"),
    wave_gap: m => { set(m, "yard.left", "wave", 3); set(m, "yard.right", "wave", 3); },
    // gate-opens comes before z-later by its id, but can only happen after it
    chain: m => { second(m, "event"); set(m, "yard.gate-opens", "source", "yard.second");
                  event(m, "yard", "z-later", 100, "clear", "yard.ambush", "start", "yard.second"); },
    never: m => { second(m, "event"); set(m, "yard.gate-opens", "source", "yard.second"); },
    two_finish: m => event(m, "yard", "done", 100, "clear", "yard.ambush", "finish"),
    finish_on_clear: m => { set(m, "nest.end", "when", "clear"); set(m, "nest.end", "source", "nest.fight"); },
    finish_never: m => set(m, "nest.fight", "trigger", "event")
};
const faults = t => t.faults.map(f => [f.why, f.room, f.ids.slice().sort()]);
for (const name in variants)
    run("variant_" + name, () => {
        const m = ambush();
        variants[name](m);
        save(m, "variant_" + name + ".tmj");
        const t = e.read(m);
        return { events: faults(t), route: faults(c.read(m)),
            loops: t.faults.filter(f => f.why === "loop").map(f => [f.ids[0], Number(/最多再来 (\d+) 次$/.exec(f.text)[1])]),
            can: [].concat(...Object.values(t.rooms).map(r => r.events.filter(x => x.can).map(x => x.id))).sort() };
    });

// --- 3. dragging ---------------------------------------------------------------------------
// The sample with a guard that has no group, a second group, and a way back out of the nest.
function extended() {
    const m = ambush();
    put(m, "yard", "objects", "guard", "loose", 96, 144);
    second(m);
    put(m, "nest", "links", "exit", "back", 240, 144, { style: "hall", target: "yard.start" });
    return m;
}
// The same without events, so that nothing is there yet.
function bare() {
    const m = extended();
    m.macro("none", () => m.removeObjects(["yard.gate-opens", "nest.rage", "nest.end"].map(id => obj(m, id))));
    set(m, "yard.gate", "gate", "style");
    return m;
}
const dragTo = (from, to, look) => () => {
    const m = bare();
    let status;
    const one = step(m, () => { status = go(m, C(m, from), C(m, to)); });
    const out = { one: one, status: status, made: look(m) };
    out.again = [still(m, () => { status = go(m, C(m, from), C(m, to)); }), status];
    return out;
};
const yard = m => ({ events: events(m, "yard"), gate: value(m, "yard.gate", "gate"), trigger: value(m, "yard.second", "trigger") });
run("drag_guard", dragTo("yard.loose", "yard.ambush", m => value(m, "yard.loose", "group")));
run("drag_frame_to_guard", dragTo("yard.ambush", "yard.loose", m => value(m, "yard.loose", "group")));
run("drag_frame_to_exit", dragTo("yard.ambush", "yard.gate", yard));
run("drag_frame_to_frame", dragTo("yard.ambush", "yard.second", yard));
run("drag_boss_to_exit", dragTo("nest.bat", "nest.back", m => ({ events: events(m, "nest"), gate: value(m, "nest.back", "gate") })));
run("drag_nothing", () => {
    const out = {};
    const tried = (name, fn) => { const m = bare(); out[name] = [still(m, () => fn(m)), e.status()]; };
    const empty = m => P(m, "yard", 150, 20);
    tried("onto_nothing", m => go(m, C(m, "yard.ambush"), empty(m)));
    tried("onto_nothing_guard", m => go(m, C(m, "yard.loose"), empty(m)));
    tried("other_room", m => go(m, C(m, "yard.ambush"), C(m, "nest.back")));
    tried("other_room_frame", m => go(m, C(m, "yard.loose"), C(m, "nest.fight")));
    tried("guard_to_exit", m => go(m, C(m, "yard.loose"), C(m, "yard.gate")));
    tried("exit_to_frame", m => go(m, C(m, "yard.gate"), C(m, "yard.ambush")));
    tried("exit_to_guard", m => go(m, C(m, "yard.gate"), C(m, "yard.loose")));
    tried("exit_to_nothing", m => go(m, C(m, "yard.gate"), empty(m)));
    tried("from_nothing", m => go(m, empty(m), C(m, "yard.ambush")));
    tried("right_click", m => { half(m, C(m, "yard.ambush"), C(m, "yard.gate")); e.press(m, 2, 0, 0); e.release(m); });
    return out;
});
run("undo_while_held", () => ["hover", "release"].map(first => {
    const m = bare();
    go(m, C(m, "yard.loose"), C(m, "yard.ambush"));
    half(m, C(m, "yard.ambush"), C(m, "yard.gate"));
    m.undo();
    if (first === "hover") e.hover(m, ...C(m, "yard.gate"));
    e.release(m);
    const out = { status: e.status(), group: value(m, "yard.loose", "group"), events: Object.keys(events(m, "yard")),
        gate: value(m, "yard.gate", "gate") };
    m.redo();
    out.redone = value(m, "yard.loose", "group");
    return out;
}));
run("drag_locked", () => {
    const out = {};
    const tried = (name, lock, from, to) => {
        const m = bare();
        lock(m);
        out[name] = [still(m, () => go(m, C(m, from), C(m, to))), e.status()];
    };
    const layer = (r, key) => m => { z.layer(room(m, r), key).locked = true; };
    tried("guard_layer", layer("yard", "objects"), "yard.loose", "yard.ambush");
    tried("frame_to_guard", layer("yard", "objects"), "yard.ambush", "yard.loose");
    tried("exit_layer", layer("yard", "links"), "yard.ambush", "yard.gate");
    tried("events_layer", layer("yard", "events"), "yard.ambush", "yard.gate");
    tried("frame_to_frame", layer("yard", "events"), "yard.ambush", "yard.second");
    tried("room", m => { room(m, "nest").locked = true; }, "nest.bat", "nest.back");
    return out;
});

// --- 4. resizing -----------------------------------------------------------------------------
const frame = (m, id) => { const o = obj(m, id); return [o.x, o.y, o.width, o.height]; };
function resize(roomId, id, from, to, fine) {
    const m = ambush(), a0 = P(m, roomId, from[0], from[1]), a1 = P(m, roomId, to[0], to[1]);
    const one = step(m, () => { e.hover(m, a0[0], a0[1]); e.press(m, 1, a0[0], a0[1]); e.hover(m, a1[0], a1[1], fine); e.release(m); });
    return [one, frame(m, id)];
}
const EDGES = { left: [[192, 96], [163, 96]], right: [[224, 96], [259, 96]], top: [[208, 48], [208, 21]],
    bottom: [[208, 144], [208, 123]], corner: [[192, 48], [163, 21]] };
run("resize", () => {
    const out = {};
    for (const name in EDGES) out[name] = [false, true].map(fine => resize("yard", "yard.ambush", EDGES[name][0], EDGES[name][1], fine));
    return out;
});
run("resize_limits", () => ({
    narrow_right: resize("yard", "yard.ambush", [224, 96], [100, 96]),
    narrow_left: resize("yard", "yard.ambush", [192, 96], [400, 96]),
    narrow_fine: resize("yard", "yard.ambush", [224, 96], [100, 96], true),
    out_left: resize("yard", "yard.ambush", [192, 96], [-80, 96]),
    out_right: resize("yard", "yard.ambush", [224, 96], [900, 96]),
    out_top: resize("yard", "yard.ambush", [208, 48], [208, -60]),
    out_bottom: resize("yard", "yard.ambush", [208, 144], [208, 400]),
    nest: resize("nest", "nest.fight", [120, 96], [150, 96])
}));
run("resize_click", () => [0, 3].map(by => {
    const m = ambush();
    return still(m, () => { e.press(m, 1, 224, 96); e.hover(m, 224 + by, 96); e.release(m); });
}));
run("resize_cancel", () => {
    const m = ambush();
    return still(m, () => { e.press(m, 1, 224, 96); e.hover(m, 280, 96); e.press(m, 2, 0, 0); e.release(m); });
});

// --- 5. placing ------------------------------------------------------------------------------
const ids = (m, r) => z.objects(room(m, r)).map(o => o.property("id"));
function placeAt(m, roomId, x, y, fine) {
    const before = ids(m, roomId), at = P(m, roomId, x, y);
    e.place(true);
    let chosen;
    const one = step(m, () => { e.press(m, 1, at[0], at[1], fine); chosen = m.selectedObjects.map(o => o.id); });
    const made = ids(m, roomId).filter(id => !before.includes(id));
    if (made.length !== 1) return { one: one, made: made };
    const o = obj(m, roomId + "." + made[0]);
    return { one: one, id: made[0], name: o.name, layer: o.layer.className, box: [o.x, o.y, o.width, o.height],
        chosen: chosen.length === 1 && chosen[0] === o.id };
}
run("place", () => {
    const m = ambush();
    const out = { first: placeAt(m, "yard", 81.4, 99.7), next: placeAt(m, "yard", 120, 99), corner: placeAt(m, "yard", 3, 5),
        far: placeAt(m, "yard", 558, 158), fine: placeAt(m, "yard", 300.6, 80.3, true), nest: placeAt(m, "nest", 160, 100) };
    out.names = z.objects(room(m, "yard")).map(o => o.name);
    e.place(true);
    out.outside = [still(m, () => e.press(m, 1, 2000, 2000)), e.status()];
    // still waiting for a click in a room, and only for one
    out.then = step(m, () => e.press(m, 1, 400, 100));
    out.once = still(m, () => { e.press(m, 1, 150, 20); e.release(m); });
    e.place(true);
    e.press(m, 2, 0, 0);
    out.cancelled = still(m, () => { e.press(m, 1, 150, 20); e.release(m); });
    m.macro("none", () => room(m, "yard").removeLayer(z.layer(room(m, "yard"), "events")));
    out.no_layer = placeAt(m, "yard", 100, 100);
    z.layer(room(m, "yard"), "events").locked = true;
    e.place(true);
    out.locked = [still(m, () => e.press(m, 1, 200, 100)), e.status()];
    e.press(m, 2, 0, 0);
    return out;
});

// --- 6. recipes ------------------------------------------------------------------------------
const RECIPES = [
    ["group", "opens", "yard.ambush", "yard.gate"], ["group", "shuts", "yard.ambush", "yard.gate"],
    ["group", "next", "yard.ambush", "yard.second"], ["group", "ends", "yard.ambush", ""],
    ["boss", "opens", "nest.bat", "nest.back"], ["boss", "rage", "nest.bat", ""],
    ["boss", "next", "nest.bat", "nest.extra"], ["boss", "ends", "nest.bat", ""]];
function prepared() {
    const m = bare();
    put(m, "nest", "events", "encounter", "extra", 40, 48, {}, [32, 96]);
    put(m, "nest", "objects", "guard", "helper", 128, 144, { group: "nest.extra" });
    return m;
}
const cook = (m, kind, id, other) => e.recipes[kind](m, obj(m, id), other ? obj(m, other) : undefined);
function markers(m, r) {
    const all = z.objects(room(m, r)).filter(o => o.className === "event");
    const inside = all.every(o => o.x >= 0 && o.y >= 0 && o.x < room(m, r).property("width") && o.y < room(m, r).property("height")
        && o.x === Math.round(o.x) && o.y === Math.round(o.y));
    let apart = 1e9;
    for (const a1 of all) for (const b1 of all) if (a1.id < b1.id) apart = Math.min(apart, Math.hypot(a1.x - b1.x, a1.y - b1.y));
    return { inside: inside, apart: apart, names: all.map(o => o.name), ids: all.map(o => o.property("id")) };
}
const after = (m, roomId, other) => ({ events: events(m, roomId),
    gate: other && obj(m, other).className === "exit" ? value(m, other, "gate") : null,
    trigger: other && obj(m, other).className === "encounter" ? value(m, other, "trigger") : null });
for (const [who, kind, id, other] of RECIPES)
    run("recipe_" + who + "_" + kind, () => {
        const m = prepared(), r = id.split(".")[0];
        let chosen;
        const one = step(m, () => { cook(m, kind, id, other); chosen = m.selectedObjects.length; });
        const out = Object.assign({ one: one, chosen: chosen }, after(m, r, other));
        out.again = [still(m, () => cook(m, kind, id, other)), e.status()];
        out.markers = markers(m, r);
        save(m, "recipe_" + who + "_" + kind + ".tmj");
        return out;
    });
// Every recipe of a kind one after the other, as a person would.
for (const wanted of ["group", "boss"])
    run("all_" + wanted, () => {
        const m = prepared();
        const steps = RECIPES.filter(x => x[0] === wanted).map(([, kind, id, other]) => step(m, () => cook(m, kind, id, other)));
        const r = wanted === "group" ? "yard" : "nest";
        save(m, "all_" + wanted + ".tmj");
        return { steps: steps, markers: markers(m, r), events: events(m, r) };
    });
run("recipe_twice_over", () => {
    // the same recipe for two groups with the same exit: names stay apart
    const m = prepared();
    cook(m, "opens", "yard.ambush", "yard.gate");
    cook(m, "opens", "yard.second", "yard.gate");
    const out = markers(m, "yard");
    const n = bare();
    n.macro("none", () => room(n, "yard").removeLayer(z.layer(room(n, "yard"), "events")));
    put(n, "yard", "objects", "encounter", "stray", 200, 48, {}, [32, 96]);
    out.no_layer = step(n, () => cook(n, "ends", "yard.stray"));
    return out;
});

// --- 7. author.js -----------------------------------------------------------------------------
run("area_place_move_copy", () => {
    const m = ambush(), r = room(m, "yard"), out = {};
    out.one = step(m, () => a.place(m, r, "encounter", 100, 90));
    out.placed = frame(m, "yard.encounter-1");
    a.setMode("");
    const t = a.tool;
    out.moved = step(m, () => { t.mouseMoved(100, 70, 0); t.mousePressed(1, 100, 70, 0); t.mouseMoved(139, 42, 0); t.mouseReleased(); });
    out.landed = frame(m, "yard.encounter-1");
    select(m, "yard.encounter-1");
    out.copied = step(m, () => a.duplicate(m));
    out.copy = frame(m, "yard.encounter-2");
    return out;
});
run("click_inside", () => {
    const m = ambush(), r = room(m, "yard"), t = a.tool;
    put(m, "yard", "objects", "guard", "in", 208, 144);
    a.setMode("");
    const picked = (x, y) => { t.mouseMoved(x, y, 0); t.mousePressed(1, x, y, 0); t.mouseReleased(); return m.selectedObjects.map(z.fullId); };
    return [a.objectAt(r, 208, 130).property("id"), picked(208, 130), picked(195, 60)];
});
run("copy_group", () => {
    const m = ambush(), out = {};
    select(m, "yard.ambush", "yard.first", "yard.left", "yard.gate-opens");
    out.one = step(m, () => a.duplicate(m));
    out.copies = [value(m, "yard.first-2", "group"), value(m, "yard.left-2", "group"), value(m, "yard.gate-opens-2", "source"),
        value(m, "yard.gate-opens-2", "target")];
    out.originals = [value(m, "yard.first", "group"), value(m, "yard.left", "group"), value(m, "yard.gate-opens", "source")];
    return out;
});
run("copied_room", () => {
    const m = ambush(), out = {};
    m.currentLayer = room(m, "yard");
    tiled.trigger("DuplicateLayers");
    out.rooms = z.rooms(m).map(r => r.property("id"));
    out.one = step(m, () => a.repair(m));
    const copy = z.rooms(m).map(r => r.property("id")).find(id => id !== "yard" && id !== "nest");
    out.copy = copy;
    out.refs = [value(m, copy + ".first", "group"), value(m, copy + ".left", "group"), value(m, copy + ".gate-opens", "source"),
        value(m, copy + ".gate-opens", "target"), value(m, copy + ".gate", "target")];
    out.original = [value(m, "yard.first", "group"), value(m, "yard.gate-opens", "source")];
    out.problems = a.problems(m);
    save(m, "copied_room.tmj");
    return out;
});
run("reference_texts", () => {
    const m = ambush(), out = {};
    for (const [name, id] of [["missing", "yard.gone"], ["kind", "yard.gate"], ["room", "nest.fight"]]) {
        set(m, "yard.first", "group", id);
        out[name] = a.problems(m);
        save(m, "ref_" + name + ".tmj");
    }
    return out;
});
run("delete_group", () => {
    const m = ambush(), out = {};
    select(m, "yard.ambush");
    answer = false; asks = [];
    out.kept = [still(m, () => a.remove(m)), asks.slice()];
    answer = true;
    out.one = step(m, () => a.remove(m));
    out.gone = !obj(m, "yard.ambush");
    return out;
});

// What the exporter refuses can still be on the screen.
run("copied_room_before_repair", () => {
    const m = ambush(), out = {};
    m.currentLayer = room(m, "yard");
    tiled.trigger("DuplicateLayers");
    const twins = z.rooms(m).filter(r => r.property("id") === "yard"), t = e.read(m);
    out.own = twins.map(r => t.of(r).room.id === r.id);
    out.doubled = t.faults.filter(f => f.why === "double").map(f => f.text);
    // The recipe works on the room of the object, though the other one has such an event.
    const group = z.objects(twins[1]).find(o => o.className === "encounter"), exit = z.objects(twins[1]).find(o => o.className === "exit");
    const opening = z.objects(twins[1]).find(o => o.className === "event");
    m.removeObjects([opening]);
    out.added = step(m, () => e.recipes.opens(m, group, exit));
    out.events = twins.map(r => z.objects(r).filter(o => o.className === "event").length);
    return out;
});
run("group_gone", () => {
    const m = ambush();
    m.removeObjects([obj(m, "yard.ambush")]);
    return e.read(m).faults.map(f => [f.why, f.ids, f.text]);
});
run("odd_waves", () => {
    const m = ambush(), out = [];
    for (const wave of ["二", -1, 1.5, 0, 100]) {
        obj(m, "yard.first").setProperty("wave", wave);
        go(m, C(m, "yard.first"), P(m, "yard", 300, 20));
        out.push(e.status());
    }
    return out;
});
run("leftover_target", () => {
    const m = ambush(), out = {};
    set(m, "yard.gate-opens", "do", "finish");
    out.same = still(m, () => e.recipes.ends(m, obj(m, "yard.ambush")));
    out.status = e.status();
    return out;
});
run("middle_button", () => {
    const m = ambush(), from = C(m, "yard.first"), out = {};
    e.hover(m, from[0], from[1]); e.press(m, 1, from[0], from[1]);
    e.hover(m, from[0] - 60, from[1]); e.press(m, 4, from[0] - 60, from[1]);
    const to = C(m, "yard.gate");
    e.release(m);
    out.after = e.status();
    set(m, "yard.first", "group", "");
    half(m, from, C(m, "yard.ambush")); e.press(m, 4, to[0], to[1]); e.release(m);
    out.joined = value(m, "yard.first", "group");
    return out;
});
run("two_open_one_exit", () => {
    const m = ambush(), out = {};
    put(m, "yard", "events", "encounter", "second", 300, 48, {}, [32, 96]);
    e.recipes.opens(m, obj(m, "yard.second"), obj(m, "yard.gate"));
    out.status = e.status();
    return out;
});

// --- 8. the panel of the events, and the lists of the panel of the levels ---------------------
const board = () => boards["%(panel)s"];
const turns = () => { for (let i = 0; i < 4; i++) later("", () => {}); };
const look = () => ({ parts: board().parts.slice(), widgets: Object.keys(board().w), items: Object.assign({}, board().items) });
var pm;
const choose = (name, ...wanted) => { later("", () => select(pm, ...wanted)); turns(); later(name, look); };
later("", () => { pm = extended(); e.start(pm); });
turns();
later("panel_nothing", look);
choose("panel_guard", "yard.first");
choose("panel_guards", "yard.first", "yard.left");
choose("panel_boss", "nest.bat");
choose("panel_encounter", "yard.ambush");
choose("panel_event", "yard.gate-opens");
choose("panel_hp_event", "nest.rage");
choose("panel_exit", "yard.gate");
choose("panel_mixed", "yard.ambush", "yard.first");
// Changes through the widgets.
var wm, before;
const act = (name, wanted, change, result) => {
    later("", () => { wm = bare(); e.start(wm); select(wm, ...[].concat(wanted)); });
    turns();
    later("", () => { before = content(wm); change(); });
    turns();
    later(name, () => {
        const changed = content(wm) !== before, found = result(), status = e.status();
        wm.undo();
        const one = content(wm) === before;
        wm.redo();
        return { one: changed && one, value: found, status: status };
    });
};
act("set_wave", "yard.first", () => { board().w["第几波"].value = 3; }, () => value(wm, "yard.first", "wave"));
act("set_trigger", "yard.ambush", () => { board().w["何时开始"].currentIndex = 1; }, () => value(wm, "yard.ambush", "trigger"));
act("set_group", "yard.loose", () => { board().w["归哪个遭遇组"].currentIndex = 1; }, () => value(wm, "yard.loose", "group"));
// Two that differ: the value of the first one can be meant for both.
act("set_waves", ["yard.first", "yard.left"], () => { board().w["第几波"].value = 1; }, () => ["yard.first", "yard.left"].map(id => value(wm, id, "wave")));
act("set_groups", ["yard.first", "yard.loose"], () => { board().w["归哪个遭遇组"].currentIndex = 2; }, () => ["yard.first", "yard.loose"].map(id => value(wm, id, "group")));
act("press_opens", "yard.ambush", () => board().w["清空开门"].click(), () => after(wm, "yard", "yard.gate"));
act("press_shuts", "yard.ambush", () => board().w["开始时关门"].click(), () => after(wm, "yard", "yard.gate"));
act("press_next", "yard.ambush", () => board().w["清空后再来一组"].click(), () => after(wm, "yard", "yard.second"));
act("press_ends", "yard.ambush", () => board().w["清空就通关"].click(), () => after(wm, "yard"));
act("press_boss_opens", "nest.bat", () => board().w["打倒开门"].click(), () => after(wm, "nest", "nest.back"));
act("press_rage", "nest.bat", () => board().w["半血换阶段"].click(), () => after(wm, "nest"));
act("press_boss_ends", "nest.bat", () => board().w["打倒就通关"].click(), () => after(wm, "nest"));
later("", () => { wm = extended(); e.start(wm); });
turns();
later("", () => board().w[Object.keys(board().w).find(k => k.startsWith("当 伏兵 清空"))].click());
turns();
later("list_row", () => wm.selectedObjects.map(z.fullId));
later("", () => { wm = extended(); e.start(wm); select(wm, "yard.gate-opens"); });
turns();
later("", () => board().w["删除这条"].click());
turns();
later("delete_event", () => Object.keys(events(wm, "yard")));
later("", () => { wm = ambush(); set(wm, "yard.gate-opens", "source", ""); e.start(wm); });
turns();
later("panel_fault", look);
// Escape through the tool while a line is drawn.
var tm;
later("", () => { tm = bare(); e.start(tm); });
later("", () => {});
later("escape", () => {
    const tool = e.tool, from = C(tm, "yard.ambush"), to = C(tm, "yard.gate");
    const drag = between => {
        tool.mouseMoved(from[0], from[1], 0); tool.mousePressed(1, from[0], from[1], 0);
        tool.mouseMoved(to[0], to[1], 0); between(); tool.mouseReleased();
    };
    const out = { map: !!tool.map, inHand: tiled.mapEditor.selectedTool.name, preview: tool.preview.layerCount };
    out.cancelled = [still(tm, () => drag(() => tool.keyPressed(ESC, 0))), e.status()];
    drag(() => tool.keyPressed(65, 0));
    out.other_key = Object.keys(events(tm, "yard")).length;
    return out;
});
// The panel of the levels.
var lm;
const levels = () => boards[Object.keys(boards).find(k => k !== "%(panel)s" && "落地" in boards[k].w)];
const chosen = (name, wanted) => {
    later("", () => { select(lm, wanted); a.show(lm); });
    turns();
    later(name, () => ({ items: Object.assign({}, levels().items),
        suffix: levels().w["首领生命"] ? levels().w["首领生命"].suffix : null }));
};
later("", () => { lm = extended(); });
chosen("lists_guard", "yard.first");
chosen("lists_boss", "nest.bat");
chosen("lists_event", "yard.gate-opens");
chosen("lists_hp", "nest.rage");
later("", () => { select(lm, "yard.ambush"); a.show(lm); });
turns();
later("", () => { before = content(lm); levels().w["高"].value = 80; });
turns();
later("height", () => {
    const now = frame(lm, "yard.ambush");
    lm.undo();
    const one = content(lm) === before;
    lm.redo();
    return [one, now];
});
""" % {"panel": PANEL}

# Says what the game makes of exported levels.
GAME = r"""
extends SceneTree
const Builder := preload("res://scripts/runtime/level_builder.gd")

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var found := {}
	for path in args.slice(1):
		var built := Builder.open(path)
		var one := {"problems": built.problems}
		if built.problems.is_empty():
			for pair in [["events", built.events], ["route", built.route]]:
				one[pair[0]] = pair[1].faults.map(func(f: Dictionary) -> Array:
					var ids: Array = f.objects.duplicate()
					ids.sort()
					return [f.why, f.room, ids])
			one.loops = built.events.faults.filter(func(f: Dictionary) -> bool: return f.why == "loop").map(
				func(f: Dictionary) -> Array: return [f.objects[0], f.more.get_slice("最多再来 ", 1).to_int()])
		found[path.get_file().get_basename()] = one
	FileAccess.open(args[0], FileAccess.WRITE).store_string(JSON.stringify(found))
	quit()
"""


def one(why, room, *ids):
    return [why, room, [room + "." + name for name in ids]]


# (why, room, ids) of level_events and of level_passages, written from the maps.
SHUT_NEST = [["shut", "nest", []], ["endless", "", []]]
FAULTS = {
    "sample": ([], []),
    "no_source": ([one("unfit", "yard", "gate-opens")], SHUT_NEST),
    "wrong_source": ([one("unfit", "nest", "rage")], []),
    "no_target": ([one("unfit", "yard", "gate-opens")], SHUT_NEST),
    "wrong_target": ([one("unfit", "nest", "rage")], []),
    "idle": ([one("idle", "yard", "ambush")], SHUT_NEST),
    "empty": ([one("empty", "yard", "hollow")], []),
    "closed": ([one("closed", "yard", "gate-opens")], SHUT_NEST),
    "closed_passable": ([one("closed", "yard", "gate-opens")], []),
    "loop_self": ([one("loop", "yard", "ambush")], []),
    "loop_two": ([one("loop", "yard", "ambush")], []),
    "loop_both": ([one("loop", "yard", "ambush"), one("loop", "yard", "second")], []),
    "loop_boss": ([one("loop", "nest", "fight")], []),
    "wave_gap": ([one("wave", "yard", "ambush")], []),
    "chain": ([], []),
    "never": ([one("idle", "yard", "second")], SHUT_NEST),
    "two_finish": ([], [one("end", "yard", "done"), one("end", "nest", "end")]),
    "finish_on_clear": ([], []),
    "finish_never": ([one("idle", "nest", "fight")], [["endless", "", []]]),
}

# How often the groups of the loops can begin again in one visit.
LOOPS = {"loop_self": [["yard.ambush", 3]], "loop_two": [["yard.ambush", 1]],
         "loop_both": [["yard.ambush", 2], ["yard.second", 2]], "loop_boss": [["nest.fight", 1]]}

# What each recipe makes: [when, source, hp, do, target] of every event.
RECIPES = {
    ("group", "opens"): [["clear", "yard.ambush", None, "open", "yard.gate"]],
    ("group", "shuts"): [["start", "yard.ambush", None, "shut", "yard.gate"], ["clear", "yard.ambush", None, "open", "yard.gate"]],
    ("group", "next"): [["clear", "yard.ambush", None, "start", "yard.second"]],
    ("group", "ends"): [["clear", "yard.ambush", None, "finish", ""]],
    ("boss", "opens"): [["hp", "nest.bat", 0, "open", "nest.back"]],
    ("boss", "rage"): [["hp", "nest.bat", 50, "phase", "nest.bat"]],
    ("boss", "next"): [["hp", "nest.bat", 0, "start", "nest.extra"]],
    ("boss", "ends"): [["hp", "nest.bat", 0, "finish", ""]],
}

FOLDER = REPO = RECORDS = LOG = None


def setUpModule():
    global FOLDER, REPO, RECORDS, LOG
    if not TILED:
        raise unittest.SkipTest("needs Tiled 1.12 (TILED_BIN)")
    FOLDER = tempfile.TemporaryDirectory(prefix="z5events-")
    modules = {"tools/level/modules/" + path.name: path.read_text(encoding="utf-8")
               for path in (ROOT / "tools/level/modules").glob("*.json")}
    # The panels take a turn of the editor for each thing done, more than the harness waits for.
    patient = test_tiled_author.DRIVER.replace("var turns = 50;", "var turns = 400;")
    with mock.patch.object(test_tiled_author, "DRIVER", patient):
        RECORDS, REPO = drive(TILED, Path(FOLDER.name), PRELUDE + SCENARIOS, modules)
    LOG = Path(FOLDER.name, "tiled.log").read_text(encoding="utf-8", errors="replace")


def tearDownModule():
    if FOLDER:
        FOLDER.cleanup()


def python(*args):
    return subprocess.run([sys.executable, "-B", *map(str, args)], capture_output=True, text=True, timeout=60)


def validated(name):
    done = python(ROOT / "tools/level/validate.py", REPO / "levels" / name)
    return done.returncode, done.stdout + done.stderr


def exported(name):
    out = Path(FOLDER.name, "out", name + ".json")
    done = python(ROOT / "tools/level/export.py", REPO / "levels" / (name + ".tmj"), "-o", out)
    assert done.returncode == 0, done.stdout + done.stderr
    return out


def by_text(rows):
    return sorted(rows, key=json.dumps)


class Base(unittest.TestCase):
    maxDiff = 3000

    def record(self, name):
        self.assertIn(name, RECORDS)
        value = RECORDS[name]
        if isinstance(value, dict):
            self.assertNotIn("error", value)
        return value


class Table(Base):
    def test_kinds_are_those_of_the_game(self):
        script = (ROOT / "prototype/scripts/runtime/level_events.gd").read_text(encoding="utf-8")
        editor = (ROOT / "tools/tiled/events.js").read_text(encoding="utf-8")

        def table(source, name):
            body = re.search(r"\bconst %s\b[^{\[]*([{\[][^}\]]*[}\]])" % name, source).group(1)
            return json.loads(re.sub(r"(\w+):", r'"\1":', body))
        for name in ("WHEN", "DO", "ENEMIES"):
            self.assertEqual(table(editor, name), table(script, name), name)

    def test_groups_waves_and_events_of_the_sample(self):
        record = self.record("table")
        self.assertEqual(record["yard"]["groups"],
                         [["yard.ambush", [1, 2], [["yard.first"], ["yard.left", "yard.right"]], True]])
        self.assertEqual(record["nest"]["groups"], [["nest.fight", [1], [["nest.bat"]], True]])
        self.assertEqual(record["yard"]["events"], [["yard.gate-opens", True, True]])
        self.assertEqual(record["nest"]["events"], [["nest.end", True, True], ["nest.rage", True, True]])
        self.assertEqual(record["openers"], ["yard.gate-opens"])
        self.assertEqual(record["finishers"], [[], ["nest.end"]])
        self.assertEqual(record["states"], [["yard.gate", "event"]])

    def test_sentences(self):
        record = self.record("table")
        self.assertEqual(record["yard"]["sentences"], ["当 伏兵 清空 → 打开 东门"])
        self.assertEqual(record["nest"]["sentences"], ["当 地狱蝙蝠 被打倒 → 通关", "当 地狱蝙蝠 剩 50% 生命 → 地狱蝙蝠 进第二阶段"])
        self.assertEqual(record["yard"]["about"], ["伏兵　走进框里，2 波，共 3 个，同时最多 2 个"])
        self.assertEqual(record["nest"]["about"], ["首领战　走进框里，1 波，共 1 个，同时最多 2 个"])
        self.assertEqual(record["more"], [
            "当 伏兵 清空 → 过 30 帧打开 东门，最多 3 次", "伏兵　进房间，2 波，共 3 个，同时最多 2 个",
            "首领战　等事件，1 波，共 1 个，同时最多 2 个", "当 首领战 开始 → 关上 ？", "当 ？ 清空 → 开始 首领战"])
        self.assertEqual(len(record["hollow"]), 1)


class Findings(Base):
    def test_each_kind(self):
        for name, (events, route) in FAULTS.items():
            with self.subTest(name):
                found = self.record("variant_" + name)
                self.assertEqual(by_text(found["events"]), by_text(events), "events")
                self.assertEqual(by_text(found["route"]), by_text(route), "route")
                self.assertEqual(by_text(found["loops"]), by_text(LOOPS.get(name, [])), "loops")

    def test_which_events_can_happen(self):
        self.assertIn("yard.gate-opens", self.record("variant_chain")["can"])
        self.assertEqual(self.record("variant_never")["can"], ["nest.end", "nest.rage"])
        self.assertEqual(self.record("variant_idle")["can"], ["nest.end", "nest.rage"])

    @unittest.skipUnless(game.HAS_GAME, "needs Linux, Godot 4.7 and the imported project")
    def test_the_game_says_the_same(self):
        names = ["variant_" + name for name in FAULTS]
        paths = [exported(name) for name in names]
        script, out, home = Path(FOLDER.name, "faults.gd"), Path(FOLDER.name, "game.json"), Path(FOLDER.name, "godot-home")
        home.mkdir(exist_ok=True)
        script.write_text(GAME, encoding="utf-8")
        done = game.finish([str(game.ENGINE), "--headless", "--path", str(ROOT / "prototype"), "-s", str(script),
                            "--", str(out), *map(str, paths)], game.environment(home), limit=40)
        self.assertTrue(out.is_file(), done.stdout + done.stderr)
        answers = json.loads(out.read_text(encoding="utf-8"))
        for name in names:
            with self.subTest(name):
                answer, editor = answers[name], self.record(name)
                self.assertEqual(answer["problems"], [])
                for part in ("events", "route", "loops"):
                    self.assertEqual(by_text(answer[part]), by_text(editor[part]), part)


class Dragging(Base):
    def made(self, name):
        """What one drag made; it is one step, and the same drag again adds nothing."""
        record = self.record(name)
        self.assertTrue(record["one"], record)
        self.assertTrue(record["again"][0], record)
        return record

    def test_enemy_and_frame_join_in_both_directions(self):
        for name in ("drag_guard", "drag_frame_to_guard"):
            with self.subTest(name):
                record = self.made(name)
                self.assertEqual(record["made"], "yard.ambush")
                self.assertIn("归", record["status"])

    def test_onto_an_exit_opens_and_shuts_it_in_one_step(self):
        for name, key in (("drag_frame_to_exit", ("group", "opens")), ("drag_boss_to_exit", ("boss", "opens"))):
            with self.subTest(name):
                record = self.made(name)
                self.assertEqual(record["made"]["gate"], "shut")
                self.assertEqual(list(record["made"]["events"].values()), RECIPES[key])
                self.assertIn("已经有了", record["again"][1])

    def test_frame_onto_frame(self):
        record = self.made("drag_frame_to_frame")
        self.assertEqual(record["made"]["trigger"], "event")
        self.assertEqual(list(record["made"]["events"].values()), RECIPES["group", "next"])
        self.assertIn("已经有了", record["again"][1])

    def test_the_same_join_again_says_whose_the_guard_is(self):
        for name in ("drag_guard", "drag_frame_to_guard"):
            with self.subTest(name):
                self.assertIn("归", self.record(name)["again"][1])

    def test_drags_that_do_nothing(self):
        record = self.record("drag_nothing")
        self.assertEqual(len(record), 10)
        for name, (same, status) in record.items():
            with self.subTest(name):
                self.assertTrue(same)
                self.assertTrue(status)

    def test_escape_through_the_tool(self):
        record = self.record("escape")
        self.assertEqual((record["map"], record["inHand"], record["preview"]), (True, "遭遇组和事件", 1))
        self.assertEqual(record["cancelled"], [True, "没有改动"])
        self.assertEqual(record["other_key"], 1)

    def test_undo_while_the_button_is_held(self):
        for record in self.record("undo_while_held"):
            self.assertIn("已取消", record.pop("status"))
            self.assertEqual(record, {"group": "", "events": [], "gate": "style", "redone": "yard.ambush"})

    def test_locked(self):
        record = self.record("drag_locked")
        self.assertEqual(len(record), 6)
        for name, (same, status) in record.items():
            with self.subTest(name):
                self.assertTrue(same)
                self.assertIn("已锁定", status)


class Resizing(Base):
    def test_each_edge_and_a_corner_in_steps_of_8_and_1(self):
        wanted = {"left": ([160, 48, 64, 96], [163, 48, 61, 96]), "right": ([192, 48, 64, 96], [192, 48, 67, 96]),
                  "top": ([192, 24, 32, 120], [192, 21, 32, 123]), "bottom": ([192, 48, 32, 72], [192, 48, 32, 75]),
                  "corner": ([160, 24, 64, 120], [163, 21, 61, 123])}
        record = self.record("resize")
        for name, (coarse, fine) in wanted.items():
            with self.subTest(name):
                self.assertEqual(record[name], [[True, coarse], [True, fine]])

    def test_never_narrower_than_the_least_and_never_out_of_the_room(self):
        self.assertEqual(self.record("resize_limits"), {
            "narrow_right": [True, [192, 48, 16, 96]], "narrow_left": [True, [208, 48, 16, 96]],
            "narrow_fine": [True, [192, 48, 16, 96]], "out_left": [True, [0, 48, 224, 96]],
            "out_right": [True, [192, 48, 368, 96]], "out_top": [True, [192, 0, 32, 144]],
            "out_bottom": [True, [192, 48, 32, 112]], "nest": [True, [88, 48, 64, 96]]})

    def test_click_and_right_click_change_nothing(self):
        self.assertEqual(self.record("resize_click"), [True, True])
        self.assertTrue(self.record("resize_cancel"))


class Placing(Base):
    def test_lands_whole_inside_with_its_own_id(self):
        record = self.record("place")
        found = [record[name] for name in ("first", "next", "corner", "far", "fine", "nest", "no_layer")]
        for item in found:
            self.assertTrue(item["one"] and item["chosen"], item)
            self.assertEqual(item["layer"], "events")
            x, y, w, h = item["box"]
            self.assertTrue(all(isinstance(value, int) for value in item["box"]), item)
            width = 256 if item is record["nest"] else 560
            self.assertTrue(0 <= x and 0 <= y and x + w <= width and y + h <= 160, item)
        self.assertEqual(record["first"]["box"], [56, 48, 48, 96])  # on the floor at 144
        self.assertEqual(record["fine"]["box"], [277, 32, 48, 96])  # where it was clicked
        self.assertEqual(len({item["id"] for item in found[:5]}), 5)
        self.assertEqual(len(record["names"]), len(set(record["names"])))

    def test_outside_cancelled_and_locked(self):
        record = self.record("place")
        self.assertTrue(record["outside"][0])
        self.assertIn("房间里", record["outside"][1])
        self.assertEqual((record["then"], record["once"], record["cancelled"]), (True, True, True))
        self.assertTrue(record["locked"][0])
        self.assertIn("已锁定", record["locked"][1])


class Recipes(Base):
    def markers(self, found, count):
        self.assertEqual(len(found["ids"]), count)
        self.assertTrue(found["inside"], found)
        self.assertGreaterEqual(found["apart"], 14, found)  # as wide as a marker
        for key in ("names", "ids"):
            self.assertEqual(len(found[key]), len(set(found[key])), found)

    def test_each_one(self):
        for (who, kind), rows in RECIPES.items():
            with self.subTest(who=who, kind=kind):
                record = self.record("recipe_%s_%s" % (who, kind))
                self.assertTrue(record["one"], record)
                self.assertEqual(record["chosen"], 1)
                self.assertEqual(by_text(record["events"].values()), by_text(rows))
                if kind in ("opens", "shuts"):
                    self.assertEqual(record["gate"], "shut" if kind == "opens" else "style")
                if kind == "next":
                    self.assertEqual(record["trigger"], "event")
                same, status = record["again"]
                self.assertTrue(same, record)
                self.assertIn("已经有了", status)
                self.markers(record["markers"], len(rows))

    def test_one_after_the_other(self):
        for who in ("group", "boss"):
            with self.subTest(who):
                record = self.record("all_" + who)
                self.assertEqual(record["steps"], [True] * 4)
                # "shuts" does not make the event that opens a second time
                wanted = {json.dumps(row) for key, rows in RECIPES.items() if key[0] == who for row in rows}
                self.assertEqual(by_text(record["events"].values()), by_text(json.loads(row) for row in wanted))
                self.markers(record["markers"], len(wanted))

    def test_names_stay_apart_and_a_missing_layer_is_part_of_the_step(self):
        record = self.record("recipe_twice_over")
        self.markers(record, 2)
        self.assertTrue(record["no_layer"])

    def test_maps_are_valid(self):
        for name in ["recipe_%s_%s" % key for key in RECIPES] + ["all_group", "all_boss"]:
            with self.subTest(name):
                code, output = validated(name + ".tmj")
                self.assertEqual(code, 0, output)

    @unittest.skipUnless(game.HAS_GAME, "needs Linux, Godot 4.7 and the imported project")
    def test_the_level_check_has_no_fail(self):
        running = {name: subprocess.Popen(
            [sys.executable, "-B", str(ROOT / "tools/level/check.py"), str(REPO / "levels" / (name + ".tmj")), "--json"],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) for name in ("all_group", "all_boss")}
        for name, process in running.items():
            with self.subTest(name):
                output, errors = process.communicate(timeout=60)
                result = json.loads(output or "null")
                self.assertTrue(result, errors)
                self.assertEqual(result.get("errors", []), [])
                self.assertEqual([f for f in result["findings"] if f["level"] == "fail"], [])


class NotYetExported(Base):
    """Maps in the middle of the work, that the game never sees."""

    def test_two_rooms_with_one_id(self):
        record = self.record("copied_room_before_repair")
        self.assertEqual(record["own"], [True, True])
        self.assertEqual(len(record["doubled"]), 1)
        self.assertIn("修复编号和坐标", record["doubled"][0])
        self.assertTrue(record["added"])
        self.assertEqual(record["events"], [1, 1])

    def test_enemies_and_events_of_a_group_that_was_deleted(self):
        found = self.record("group_gone")
        self.assertEqual(sorted((why, *ids) for why, ids, _text in found),
                         [("gone", "yard.first"), ("gone", "yard.left"), ("gone", "yard.right"), ("unfit", "yard.gate-opens")])
        for _why, _ids, text in found:
            self.assertIn("yard.ambush 不在这个房间里", text)

    def test_waves_that_are_no_numbers(self):
        self.assertEqual(len(self.record("odd_waves")), 5)

    def test_event_with_a_target_that_it_does_not_need(self):
        record = self.record("leftover_target")
        self.assertTrue(record["same"], record)
        self.assertIn("已经有了", record["status"])

    def test_middle_button_only_moves_the_view(self):
        self.assertEqual(self.record("middle_button")["joined"], "yard.ambush")

    def test_two_events_for_one_exit(self):
        self.assertIn("先发生的就会打开它", self.record("two_open_one_exit")["status"])


class Author(Base):
    def test_area_is_placed_moved_and_copied(self):
        record = self.record("area_place_move_copy")
        self.assertEqual((record["one"], record["moved"], record["copied"]), (True, True, True))
        self.assertEqual(record["placed"], [80, 48, 48, 96])
        x, y, w, h = record["landed"]
        self.assertEqual((w, h, y + h), (48, 96, 144))
        self.assertNotEqual(x, 80)
        self.assertEqual(record["copy"], [x + 32, y, w, h])

    def test_what_stands_in_an_area_is_still_selected(self):
        self.assertEqual(self.record("click_inside"), ["in", ["yard.in"], ["yard.ambush"]])

    def test_height_in_the_panel(self):
        self.assertEqual(self.record("height"), [True, [192, 48, 32, 80]])

    def test_copies_of_a_group_and_its_guards_stay_together(self):
        self.assertEqual(self.record("copy_group"), {
            "one": True, "copies": ["yard.ambush-2", "yard.ambush-2", "yard.ambush-2", "yard.gate"],
            "originals": ["yard.ambush", "yard.ambush", "yard.ambush"]})

    def test_repair_of_a_copied_room(self):
        record = self.record("copied_room")
        copy = record["copy"]
        self.assertEqual(record["rooms"].count("yard"), 2)
        self.assertTrue(record["one"])
        self.assertEqual(record["refs"], [copy + ".ambush", copy + ".ambush", copy + ".ambush", copy + ".gate", "nest.west"])
        self.assertEqual(record["original"], ["yard.ambush", "yard.ambush"])
        self.assertEqual(record["problems"], [])
        code, output = validated("copied_room.tmj")
        self.assertEqual(code, 0, output)

    def test_texts_for_wrong_references(self):
        record = self.record("reference_texts")
        start = "yard.first 的“归哪个遭遇组” "
        self.assertEqual(record["missing"], [start + "yard.gone 不存在"])
        self.assertEqual(record["kind"], [start + "yard.gate 不是遭遇组"])
        self.assertEqual(record["room"], [start + "nest.fight 在别的房间里"])

    def test_missing_or_other_room_cannot_be_exported(self):
        self.record("reference_texts")
        for name in ("ref_missing", "ref_room"):
            code, output = validated(name + ".tmj")
            self.assertEqual(code, 1, output)

    def test_deleting_a_group_asks_first(self):
        record = self.record("delete_group")
        same, asked = record["kept"]
        self.assertEqual((same, len(asked), record["one"], record["gone"]), (True, 1, True, True))
        for name in ("yard.first", "yard.left", "yard.right", "yard.gate-opens"):
            self.assertIn(name, asked[0])

    def test_lists_offer_only_the_own_room(self):
        # "nothing" and what the own room has of the right kinds
        for name, label, count, foreign in (
                ("lists_guard", "归哪个遭遇组", 3, "首领战"), ("lists_boss", "归哪个遭遇组", 2, "伏兵"),
                ("lists_event", "哪一个", 3, "蝙蝠"), ("lists_event", "对象", 4, "蝙蝠"),
                ("lists_hp", "哪一个", 3, "伏兵"), ("lists_hp", "对象", 4, "东门")):
            with self.subTest(name=name, label=label):
                options = self.record(name)["items"][label]
                self.assertEqual(len(options), count, options)
                self.assertFalse([text for text in options if foreign in text], options)

    def test_unit_of_hp(self):
        self.assertEqual(self.record("lists_hp")["suffix"], " %")


class Panel(Base):
    def test_what_each_selection_shows(self):
        usual = {"panel_nothing": ("没有选中", []),
                 "panel_guard": ("选中 守卫", ["归哪个遭遇组", "第几波"]),
                 "panel_guards": ("选中 2 个对象", ["归哪个遭遇组", "第几波"]),
                 "panel_boss": ("选中 首领", ["归哪个遭遇组", "第几波", "冲刺距离", "打倒开门", "半血换阶段", "打倒后来一组", "打倒就通关"]),
                 "panel_encounter": ("选中 遭遇组", ["何时开始", "重来时", "同时在场上限", "波次间隔", "清空开门", "开始时关门",
                                                   "清空后再来一组", "清空就通关"]),
                 "panel_event": ("选中 事件", ["当", "哪一个", "就", "对象", "延迟", "最多几次", "删除这条"]),
                 "panel_hp_event": ("选中 事件", ["当", "哪一个", "首领生命", "就", "对象", "延迟", "最多几次"]),
                 "panel_exit": ("选中 出口", []),
                 "panel_mixed": ("选中 2 个对象", ["只能一起改敌人的组和波次"])}
        for name, (title, widgets) in usual.items():
            with self.subTest(name):
                record = self.record(name)
                self.assertTrue(record["parts"][1].startswith(title), record["parts"])  # after the list, which stays in its place
                for widget in widgets:
                    self.assertIn(widget, record["widgets"])
                self.assertIn("画关系", " ".join(record["widgets"]))
                self.assertIn("都对得上", record["parts"])
        self.assertNotIn("第几波", self.record("panel_nothing")["widgets"])
        items = self.record("panel_event")["items"]
        self.assertEqual((len(items["哪一个"]), items["对象"]), (3, ["（没有选）", "东门"]))
        self.assertEqual(self.record("panel_hp_event")["items"]["哪一个"], ["（没有选）", "地狱蝙蝠"])

    def test_changes_through_the_widgets_are_one_step(self):
        for name, value in (("set_wave", 3), ("set_trigger", "room"), ("set_group", "yard.ambush"),
                            ("set_waves", [1, 1]), ("set_groups", ["yard.ambush"] * 2)):
            with self.subTest(name):
                record = self.record(name)
                self.assertEqual((record["one"], record["value"]), (True, value), record)

    def test_buttons_for_recipes(self):
        for name, key in (("press_opens", ("group", "opens")), ("press_shuts", ("group", "shuts")),
                          ("press_next", ("group", "next")), ("press_ends", ("group", "ends")),
                          ("press_boss_opens", ("boss", "opens")), ("press_rage", ("boss", "rage")),
                          ("press_boss_ends", ("boss", "ends"))):
            with self.subTest(name):
                record = self.record(name)
                self.assertTrue(record["one"], record)
                self.assertEqual(by_text(record["value"]["events"].values()), by_text(RECIPES[key]))
                self.assertIn("已加上", record["status"])

    def test_list_delete_and_findings(self):
        self.assertEqual(self.record("list_row"), ["yard.gate-opens"])
        self.assertEqual(self.record("delete_event"), [])
        record = self.record("panel_fault")
        self.assertIn("看一下这 1 处", record["parts"])  # the panel of the connections has the others
        self.assertTrue([text for text in record["widgets"] if "清空开门 不会发生" in text], record["widgets"])

    def test_nothing_went_wrong_in_the_console(self):
        self.assertEqual([line for line in LOG.splitlines() if re.search(r"Error\b|Zero5|qml:|\.js:\d", line)], [])


if __name__ == "__main__":
    unittest.main()
