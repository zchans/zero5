"""Tests of comparing and accepting the plans of an AI in the map editor (tools/tiled/review.js
and apply.js), inside Tiled.

The harness is that of test_tiled_play.py and test_tiled_diagnostics.py: each scenario runs
step by step while the real tools/level/compare.py and the engine work. The demo is 480 x 160 px,
guard A stands at (168, 144) with a patrol of 12 px, guard B at (432, 80) with 8 px; a guard is
drawn 18 x 30 px. The expected values come from that, REVIEW.md and task ED08."""
import json
import shlex
import shutil
import sys
from pathlib import Path
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from test_tiled_diagnostics import Checking  # noqa: E402

PLAN_A, PLAN_B, OLD, RED, STALE = 0x4dd2ff, 0xd77bff, 0xc0c0c0, 0xff4a4a, 0xf0f0a0

REVIEW = r"""
const v = z.review, d = z.diagnostics;
const A = "intro.guard-a", B = "intro.guard-b", C = "intro.guard-c", DD = "intro.guard-d";
const selection = (...objects) => ({ schema_version: 1, selection_id: "arena", room: "intro", objects: objects.length ? objects : [A, B] });
const movement = (id, before, after) => ({ op: "move", id: id, before: before, after: after });
const setting = (id, field, before, after) => ({ op: "set", id: id, field: field, before: before, after: after });
const adding = (id, at, properties) => ({ op: "add", id: id, kind: "guard", at: at, properties: properties || {} });
const removal = (id, before) => ({ op: "remove", id: id, before: before });
const group = (id, ops, extra) => Object.assign({ id: id, reason: "理由 " + id, ops: ops }, extra);
const command = (program, args) => {
    const ps = new Process();
    ps.workingDirectory = z.root;
    ps.exec(PYTHON, ["-B", "tools/level/" + program].concat(args));
    return JSON.parse(ps.readStdOut());
};
const revision = (m, chosen) => {
    write(FOLDER + "/selection.json", JSON.stringify(chosen));
    save(m, "rev.tmp.tmj");
    return command("context.py", ["levels/rev.tmp.tmj", "--selection", FOLDER + "/selection.json", "--json"]).context.base_revision;
};
const proposal = (base, groups) => ({ schema_version: 1, base_revision: base, selection_id: "arena", groups: groups });
// Opens one or two plans, each a list of groups.
const compare = (m, plans, chosen) => {
    chosen = chosen || selection();
    const base = revision(m, chosen);
    v.open(m, chosen, plans.map((groups, i) => ({ label: "AB"[i], proposal: proposal(base, groups) })));
};
const comparers = () => {
    const ps = new Process();
    ps.exec(PS, ["-eo", "args"]);
    return ps.readStdOut().split("\n").filter(line => line.indexOf(FOLDER) >= 0 && /compare\.py|check_stage/.test(line)).length;
};
const compared = () => { until("compared", () => !v.running()); then("", () => {}); };
const snap = m => JSON.stringify([read(m.fileName), m.fileName, m.modified, ids(m), content(m)]);
const room = m => z.rooms(m)[0];
const marks = m => z.marks(m, room(m));
// The top left pixel of each mark, as it is drawn over the canvas.
const drawn = list => {
    const layer = a.tool.preview.layerAt(0), cell = layer.region().boundingRect, tile = layer.tileAt(cell.x, cell.y);
    return list.map(([x, y]) => tile.image.pixel(Math.round(x), Math.round(y)) >>> 0);
};
const texts = () => Object.keys(widgets);
// The box of a group is named after those it changes, then the id.
const box = id => texts().find(k => k === id || k.endsWith("　" + id)) || id;
const on = name => name in widgets && widgets[name].enabled;
const said = part => texts().some(k => k.indexOf(part) >= 0);
// The top left pixels of the bodies that are marked.
const bodies = list => list.filter(mark => mark[3] === 30);
const lookAt = (m, x, y) => tiled.mapEditor.currentMapView.centerOn(room(m).offset.x + x, room(m).offset.y + y);
const digest = m => {
    save(m, "digest.tmp.tmj");
    return command("export.py", ["levels/digest.tmp.tmj", "--json", "-o", FOLDER + "/level.json"]).digest;
};
const x = (m, id) => obj(m, id).x;
const reviews = () => File.directoryEntries(z.path("build/review"), File.Dirs | File.NoDotAndDotDot, File.Name);
const centre = () => { const view = tiled.mapEditor.currentMapView; return [Math.round(view.center.x), Math.round(view.center.y)]; };
const thrown = fn => { try { fn(); } catch (e) { return e.message; } return null; };

// The panel as high as what is in it, a moment after it was filled: [has, needs].
var heights = [];
const settled = (name, dialog) => {
    let since;
    then("", () => { since = Date.now(); });
    until("some time", () => Date.now() - since > 500);
    then(name, () => [dialog().geometry.height, dialog().minimumSizeHint.height]);
};

// A: two changes of guard A, and a third guard well left of both. B: guard B goes.
const delay = group("delay", [movement(A, [168, 144], [184, 144]), setting(A, "patrol", 12, 8)],
    { reason: "往右 <b>16</b> px" });
const extra = group("extra", [adding(C, [120, 144], { cooldown: 30 })]);
const fewer = at => group("fewer", [removal(B, at)]);
"""

LOOK = r"""
var m, before, placed;
const see = () => ({ shown: v.shown(), state: v.state(), marks: marks(m), same: snap(m) === before, texts: texts(),
    centre: centre(), active: tiled.activeAsset === m });
then("start", () => {
    m = demo();
    m.macro("prior", () => { obj(m, B).pos = Qt.point(430, 80); });  // something to undo
    select(m, "intro.guard-b");
    before = snap(m);
    compare(m, [[delay, extra], [fewer([430, 80]), group("left", [movement(A, [168, 144], [130, 144])])]]);
    return { running: v.running(), status: v.status(), same: snap(m) === before, last: v.last() };
});
compared();
then("first", () => Object.assign(see(), { drawn: drawn(bodies(marks(m))), wanted: v.wanted(0), dialogs: dialogs.length,
    checked: [widgets[box("delay")].checked, widgets[box("extra")].checked], accept: on("采纳方案 A"), offset: [room(m).offset.x, room(m).offset.y],
    ok: v.last().result.plans.map(p => [p.ok, p.new.length, p.gone.length]),
    widths: texts().filter(k => k.startsWith("理由：")).map(k => widgets[k].minimumWidth) }));
then("", () => { lookAt(m, 420, 40); placed = centre(); press("方案 B"); });
then("", () => {});
then("second", () => Object.assign(see(), { drawn: drawn(bodies(marks(m))), placed: placed }));
then("", () => press("原稿"));
then("", () => {});
then("original", see);
then("", () => press("方案 A"));
then("", () => {});
then("back", see);
then("", () => press(box("extra")));
then("ticking", () => [v.running(), snap(m) === before]);
compared();
then("unticked", () => Object.assign(see(), { wanted: v.wanted(0), other: v.wanted(1),
    ops: v.last().result.plans[0].proposal.changes.map(c => c.id), checked: widgets[box("extra")].checked }));
then("history", () => {
    m.undo();
    const one = [x(m, B), m.modified];
    m.redo();
    return { undone: one, redone: snap(m) === before };
});
then("", () => { asks.splice(0); answer = false; press("放弃方案"); });
then("", () => {});
then("not_discarded", () => ({ asked: asks.length, plans: v.last().result.plans.length, shown: v.shown() }));
then("", () => { answer = true; press("放弃方案"); });
then("", () => {});
then("discarded", () => Object.assign(see(), { status: v.status(), last: v.last(), label: v.status() in widgets,
    again: on("重新比较"), discard: on("放弃方案"), wanted: v.wanted(0) || null }));
settled("height_discarded", () => dialogs[0]);
then("", () => { asks.splice(0); compare(m, [[delay]]); v.discard(); });
until("its processes gone", () => comparers() === 0);
then("", () => {});
then("dropped", () => ({ last: v.last(), running: v.running(), status: v.status(), marks: marks(m), same: snap(m) === before,
    accept: "采纳方案 A" in widgets, asked: asks.length }));
// A group with a problem comes first.
const wrong = group("wrong", [movement(B, [400, 80], [384, 80])]);
then("", () => compare(m, [[delay, wrong]]));
compared();
const problem = () => ({ boxes: texts().filter(k => k === box("delay") || k === box("wrong")), box: on(box("wrong")),
    accept: on("采纳方案 A"),
    same: snap(m) === before });
then("with_problem", problem);
then("", () => press(box("wrong")));
compared();
then("without_problem", problem);
"""

PAGES = r"""
var m, before;
const groups = [
    group("g1", [setting(A, "cooldown", 75, 60)]), group("g2", [setting(B, "cooldown", 90, 80)], { needs: ["g1"] }),
    group("g3", [setting(A, "patrol", 12, 14)], { needs: ["g2"] }), group("g4", [movement(A, [168, 144], [176, 144])]),
    group("g5", [setting(B, "patrol", 8, 10)], { needs: ["g4"] }), group("g6", [movement(B, [432, 80], [428, 80])])];
const boxes = () => texts().filter(k => /(^|　)g\d$/.test(k)).map(k => [k.split("　").pop(), widgets[k].checked]);
const look = () => ({ wanted: v.wanted(0), boxes: boxes(), page: texts().filter(k => / \/ /.test(k)),
    turns: "上一页" in widgets ? [on("上一页"), on("下一页")] : null,
    taken: [...new Set((v.last().result.plans[0].proposal.changes || []).map(c => c.group))].sort(),
    same: snap(m) === before, accept: on("采纳方案 A"), text: v.last().result.plans[0].text });
const click = (name, id) => { then("", () => press(box(id))); compared(); then(name, look); };
then("", () => { m = demo(); before = snap(m); compare(m, [groups]); });
compared();
then("first", look);
settled("height_first", () => dialogs[0]);
then("", () => press("下一页"));
then("", () => {});
then("second", look);
settled("height_second", () => dialogs[0]);
click("off5", "g5");
then("", () => press("上一页"));
then("", () => {});
click("off1", "g1");
click("on3", "g3");
click("off4", "g4");
then("", () => press("下一页"));
then("", () => {});
click("off6", "g6");
then("", () => press("上一页"));
then("", () => {});
click("none", "g1");
"""

ACCEPT = r"""
var m, before, after, promised, kept;
const now = () => content(m);
const look = () => ({ before: now() === before, after: now() === after, modified: m.modified, state: v.state(),
    status: v.status(), disk: read(m.fileName) === kept });
then("", () => {
    m = demo();
    kept = read(m.fileName);
    before = now();
    compare(m, [[delay, extra, fewer([432, 80])], [group("slow", [setting(A, "cooldown", 75, 105)])]]);
});
compared();
then("", () => { promised = v.last().result.plans.map(p => p.proposal.digest); press("采纳方案 A"); });
compared();
then("adopted", () => {
    after = now();
    const c = obj(m, C), folder = reviews().filter(name => File.exists(z.path("build/review/" + name + "/adopted.json")));
    return Object.assign(look(), {
        a: [at(obj(m, A)), z.value(obj(m, A), "patrol"), z.value(obj(m, A), "cooldown")],
        c: [c.className, at(c), z.value(c, "cooldown"), z.value(c, "patrol"), c.layer.className], list: list(room(m)),
        digest: digest(m) === promised[0], shown: v.shown(), marks: marks(m), label: texts().filter(k => k.startsWith("已采纳方案 A")),
        accept: "采纳方案 A" in widgets, records: folder.length,
        note: JSON.parse(read(z.path("build/review/" + folder[0] + "/adopted.json"))), promised: promised[0],
        before_it: texts().filter(k => k.indexOf("　采纳之前：") >= 0).length,
        name: FileInfo.fileName(m.fileName), base: v.last().result.plans[0].proposal.base_revision,
        unsaved: read(m.fileName) === kept });
});
then("", () => m.undo());
then("undone", look);
until("noticed", () => !texts().some(k => k.startsWith("已采纳")));
then("panel_after_undo", () => [texts().includes("▶ 原稿"), v.state()]);
then("", () => m.redo());
then("redone", () => ({ after: now() === after }));
// The second plan was made for the map before the first one.
then("", () => v.adopt(1));
compared();
then("second", look);
then("", () => m.undo());
then("second_left_no_step", () => ({ before: now() === before, modified: m.modified }));
then("", () => v.adopt(1));
compared();
then("after_undo", () => ({ cooldown: z.value(obj(m, A), "cooldown"), digest: digest(m) === promised[1], a: at(obj(m, A)),
    status: v.status() }));
then("", () => m.undo());
// Changed by hand after comparing: noticed without the mouse.
then("", () => { select(m, "intro.guard-a"); move(m, A, 200); after = now(); });
until("noticed", () => texts().some(k => k.startsWith("地图在比较之后改过")));
then("", () => press("方案 A"));
then("", () => {});
then("changed", () => ({ state: v.state(), accept: on("采纳方案 A"), marks: marks(m), drawn: drawn(bodies(marks(m))),
    before_it: texts().filter(k => k.startsWith("地图改过之前：")).length }));
then("", () => v.adopt(0));
compared();
then("conflict", () => Object.assign(look(), { x: x(m, A), list: list(room(m)) }));
then("", () => m.undo());
then("put_back", () => ({ before: now() === before, modified: m.modified }));
// Changed while it is checked again, in a place that the plan does not touch.
then("", () => { v.adopt(0); });
then("rechecking", () => ({ running: v.running(), box: on(box("delay")), again: on("重新比较"), accept: on("采纳方案 A") }));
then("", () => { move(m, B, 420); after = now(); });
compared();
then("during_recheck", look);
then("", () => m.undo());
then("still_one_step", () => ({ before: now() === before, modified: m.modified }));
// Once it is saved, nothing is said about saving.
then("", () => v.adopt(0));
compared();
then("unsaved_words", () => [said("地图还没有保存")]);
then("", () => { tiled.activeAsset = m; tiled.trigger("Save"); tiled.activeAsset = m; v.view(-1); });
then("", () => {});
then("saved_words", () => ({ modified: m.modified, unsaved: said("地图还没有保存"), adopted: said("已采纳方案 A") }));
"""

GUARDS = r"""
var m, before, later_one, candidate, changes;
const layer = () => z.layer(room(m), "objects");
const unlocked = () => content(m).replace(/\s*"locked":true,/g, "");
const look = () => ({ before: unlocked() === before, status: v.status() });
// A failing apply, with a step that can be redone: neither history may change.
const failing = (name, list, file) => then(name, () => {
    const was = m.modified, message = thrown(() => z.apply(m, list(), file(), "测试"));
    const out = { message: message, same: content(m) === before, modified: m.modified === was };
    m.redo(); out.redo = content(m) === later_one; m.undo();
    m.undo(); out.undo = x(m, B); m.redo();
    out.back = content(m) === before;
    return out;
});
then("", () => {
    m = demo();
    m.macro("prior", () => { obj(m, B).pos = Qt.point(430, 80); });
    before = content(m);
    m.macro("later", () => { obj(m, B).pos = Qt.point(428, 80); });
    later_one = content(m);
    m.undo();
    compare(m, [[delay, extra, fewer([430, 80])]]);
});
compared();
then("", () => { const plan = v.last().result.plans[0]; candidate = plan.map; changes = plan.proposal.changes; });
failing("other_candidate", () => changes, () => m.fileName);
failing("third_change_throws", () => {
    const broken = { op: "add", id: "intro.guard-z", kind: "guard", after: { name: "z", at: null, properties: {} } };
    return [changes[0], changes[1], broken, changes[3]];
}, () => candidate);
then("moved_since", () => {
    move(m, A, 200);
    const hand = content(m), message = thrown(() => z.apply(m, changes, candidate, "测试"));
    const same = content(m) === hand;
    m.undo();
    return { message: message, same: same, before: content(m) === before };
});
then("", () => { layer().locked = true; });
until("noticed", () => said("地图在比较之后改过"));
then("lock_noticed", () => ({ state: v.state(), accept: on("采纳方案 A"),
        // a change of an object that is there, and one that adds
    apply: [changes[0], changes[2]].map(one => thrown(() => z.apply(m, [one], candidate, "测试"))), before: unlocked() === before }));
then("", () => { layer().locked = false; });
until("noticed", () => !said("地图在比较之后改过"));
then("lock_gone", () => ({ state: v.state(), accept: on("采纳方案 A") }));
then("", () => { layer().locked = true; v.adopt(0); });
compared();
then("locked_layer", look);
then("", () => { layer().locked = false; room(m).locked = true; v.adopt(0); });
compared();
then("locked_room", look);
then("", () => { room(m).locked = false; v.adopt(0); layer().locked = true; });
compared();
then("locked_during_recheck", look);
then("", () => { layer().locked = false; v.adopt(0); });
compared();
then("unlocked", () => Object.assign(look(), { x: x(m, A), list: list(room(m)) }));
"""

FINDINGS = r"""
var m, before, found, panel;
const reds = () => marks(m).filter(mark => mark[4] === 0xff4a4a);
then("", () => {
    m = demo();
    m.macro("low", () => { obj(m, B).pos = Qt.point(432, 96); });  // below its floor
    tiled.trigger("Zero5Check");
});
until("checked", () => !d.running());
then("", () => {
    found = marks(m);
    before = snap(m);
    compare(m, [[group("fix", [movement(B, [432, 96], [432, 80])])]]);
});
compared();
then("gone", () => ({ marks: marks(m), gone: texts().filter(k => k.startsWith("消除　不合规则")).length, check: found }));
then("", () => press("原稿"));
then("", () => {});
then("original", () => ({ marks: marks(m), same: snap(m) === before,
    listed: texts().filter(k => k.startsWith("原稿的提醒\n不合规则　守卫 B")).length }));
// A proposal for another map, with words that look like a tag.
then("", () => v.open(m, selection(), [{ label: "A", proposal: proposal("sha256:0", [delay]) }]));
compared();
then("stale_proposal", () => ({ accept: on("采纳方案 A"), boxes: box("delay") in widgets, said: said("提案之后改过"),
    same: snap(m) === before }));
then("", () => {
    m = demo();
    m.macro("one less", () => z.layer(room(m), "objects").removeObject(obj(m, B)));
    before = snap(m);
    compare(m, [[group("c", [adding(C, [84, 144])]), group("d", [adding(DD, [126, 144])])]], selection(A));
});
compared();
then("crowd", () => ({ ok: v.last().result.plans[0].ok, accept: on("采纳方案 A"), reds: reds(), drawn: drawn(reds()),
    told: said("多出　不合规则"), same: snap(m) === before, texts: texts() }));
then("", () => v.adopt(0));
compared();
then("adopt_refused", () => ({ status: v.status(), same: snap(m) === before }));
then("", () => press(box("d")));
compared();
then("one_less", () => ({ accept: on("采纳方案 A"), reds: reds().length, same: snap(m) === before }));
then("", () => {
    panel = dialogs[dialogs.length - 1];
    panel.geometry = Qt.rect(33, 44, 420, 500);
    panel.close();
});
then("", () => v.tick(0, "d", true));  // without a panel
compared();
then("", () => tiled.trigger("Zero5Review"));
then("", () => {});
then("reopened", () => ({ x: dialogs[dialogs.length - 1].geometry.x, visible: dialogs[dialogs.length - 1].visible,
    boxes: [widgets[box("c")].checked, widgets[box("d")].checked], accept: on("采纳方案 A") }));
// Many lines, and words that a label would take for HTML or that have no place to break.
then("", () => {
    m = demo();
    const many = group("many", [
        movement(A, [168, 144], [184, 144]), setting(A, "patrol", 12, 8), setting(A, "cooldown", 75, 90),
        movement(B, [432, 80], [428, 80]), setting(B, "patrol", 8, 10), setting(B, "cooldown", 90, 80),
        adding(C, [120, 144])], { reason: "&lt;i> " + "w".repeat(80) });
    const base = revision(m, selection());
    v.open(m, selection(), [{ label: "A", about: "改很多处 <u>", proposal: proposal(base, [many]) }]);
});
compared();
then("many", () => ({ reason: texts().filter(k => k.startsWith("理由：")),
    changes: texts().filter(k => k.startsWith("· ")).map(k => k.split("\n")), about: texts().filter(k => k.startsWith("改很多处")) }));
// Two guards of one name in two groups, and a group that changes many.
then("", () => {
    m = demo();
    m.macro("name", () => { obj(m, B).name = "守卫 A"; });
    const named = (id, x, name) => Object.assign(adding(id, [x, 144]), { name: name });
    compare(m, [[group("one", [setting(A, "cooldown", 75, 90)]), group("two", [setting(B, "cooldown", 90, 80)]),
        group("long", [named(C, 84, "很长很长很长的守卫名字甲"), named(DD, 126, "很长很长很长的守卫名字乙")])]]);
});
compared();
then("boxes", () => texts().filter(k => /　(one|two|long)$/.test(k)));
"""

MAPS = r"""
var m, other, before, theirs;
const file = (name, value) => { write(FOLDER + "/" + name, typeof value === "string" ? value : JSON.stringify(value)); return FOLDER + "/" + name; };
var files;
then("", () => { m = demo(); before = snap(m); compare(m, [[delay]]); other = demo(); theirs = snap(other); });
compared();
then("arrived", () => ({ stayed: tiled.activeAsset === other, shown: v.shown(), other: snap(other) === theirs,
    same: snap(m) === before }));
then("elsewhere", () => ({ said: texts().filter(k => k.startsWith("以下是 " + FileInfo.fileName(m.fileName) + " 的方案")).length,
    marks: z.marks(other, room(other)), box: on(box("delay")), accept: on("采纳方案 A") }));
then("", () => press("▶ 方案 A"));
then("", () => {});
then("back", () => ({ active: tiled.activeAsset === m, box: on(box("delay")), accept: on("采纳方案 A") }));
then("", () => { v.adopt(0); tiled.activeAsset = other; });
compared();
then("adopted_elsewhere", () => [x(m, A), snap(other) === theirs, tiled.activeAsset === other]);
then("", () => tiled.close(m));
then("", () => {});
then("closed", () => ({ last: v.last(), status: v.status(), accept: "采纳方案 A" in widgets,
    again: widgets["重新比较"].enabled, other: snap(other) === theirs }));
then("", () => { compare(other, [[delay]]); tiled.close(other); });
until("its processes gone", () => comparers() === 0);
then("", () => {});
then("closed_running", () => ({ last: v.last(), status: v.status(), running: v.running(), accept: "采纳方案 A" in widgets }));
// Loading files.
then("loading", () => {
    m = demo();
    const base = revision(m, selection());
    files = {
        sel: file("sel.json", selection()), a: file("a.json", proposal(base, [delay])),
        b: file("b.json", proposal(base, [extra])), broken: file("broken.json", "{"), neither: file("neither.json", "{}"),
    };
    const bad = names => thrown(() => v.load(m, names.map(name => files[name])));
    return { broken: bad(["sel", "broken"]), neither: bad(["neither"]), no_selection: bad(["a"]), no_proposal: bad(["sel"]),
        three: bad(["sel", "a", "b", "a"]), last: v.last(), running: v.running() };
});
then("", () => v.load(m, [files.b, files.sel, files.a]));
compared();
const labelled = () => v.last().result.plans.map(p => [p.label, p.proposal.groups[0].id, p.ok]);
then("loaded", labelled);
then("", () => v.view(-1));
then("", () => {});
then("file_names", () => ["a.json", "b.json"].map(name => said("（" + name + "）")));
then("kept", () => ({ message: thrown(() => v.load(m, [files.broken])), plans: v.last().result.plans.length }));
then("", () => v.load(m, [files.b]));
compared();
then("selection_reused", labelled);
then("another_map", () => thrown(() => v.load(demo(), [files.a])));
"""

FAILURES = r"""
var m, before;
const use = name => { File.remove(FOLDER + "/py"); if (name) File.copy(FOLDER + "/" + name, FOLDER + "/py"); };
const failed = () => ({ status: v.status(), running: v.running(), same: snap(m) === before, label: v.status() in widgets,
    why: texts().join("\n"), accept: on("采纳方案 A") });
const again = () => then("", () => press("重新比较"));
then("no_program", () => {
    m = demo(); before = snap(m);
    return { message: thrown(() => compare(m, [[delay]])), running: v.running(), same: snap(m) === before,
        folders: reviews().length };
});
then("", () => v.show());
again();
then("", () => {});
then("no_program_panel", failed);
then("", () => use("py.bad"));
again();
compared();
then("not_python", () => Object.assign(failed(), { folders: reviews().length }));
then("", () => { use("py.off"); mode("exit"); });
again();
compared();
then("engine", failed);
then("", () => mode(FOLDER + "/walk.jsonl"));
again();
compared();
then("", () => {});
then("recovers", () => Object.assign(failed(), { shown: v.shown() }));
// The program breaks between comparing and accepting.
then("", () => { use("py.bad"); press("采纳方案 A"); });
compared();
then("adopt_fails", failed);
"""


PLAYS = r"""
var m, other, before, mine;
const REPLAY = "用上次试玩的按键对照";
// The widgets of the panel of the plans alone: the panel of the playtest empties `widgets`.
var plans = {};
const Shared = Dialog;
Dialog = function (title) {
    const dialog = Shared(title);
    if (title !== "Zero5 方案") return dialog;
    return new Proxy(dialog, {
        set(target, key, value) { target[key] = value; return true; },
        get(target, key) {
            const value = target[key];
            if (key === "clear") return () => { plans = {}; value(); };
            if (typeof key !== "string" || !key.startsWith("add")) return value;
            return (...args) => { const widget = value(...args); if (widget) plans[args[0]] = widget; return widget; };
        }
    });
};
Dialog.ManualRows = Shared.ManualRows;
// And the labels of the panel of the playtest.
var playing = [];
const Planning = Dialog;
Dialog = function (title) {
    const dialog = Planning(title);
    if (title !== "Zero5 试玩") return dialog;
    return new Proxy(dialog, {
        set(target, key, value) { target[key] = value; return true; },
        get(target, key) {
            const value = target[key];
            if (key === "clear") return () => { playing = []; value(); };
            if (key !== "addLabel") return value;
            return (...args) => { const widget = value(...args); playing.push(widget); return widget; };
        }
    });
};
Dialog.ManualRows = Planning.ManualRows;
const tried = () => playing.map(widget => widget.text).filter(text => text.indexOf("试的是") === 0);
const choose = name => plans[name].click();
const button = () => REPLAY in plans ? plans[REPLAY].enabled : null;
const wait = () => { let since; then("", () => { since = Date.now(); }); until("some time", () => Date.now() - since > 500); };
then("", () => { m = demo(); compare(m, [[delay], [group("slow", [setting(A, "cooldown", 75, 105)])]]); });
compared();
then("", () => choose("原稿"));
then("", () => {});
then("never_played", () => ({ button: button(), hint: Object.keys(plans).some(k => k.indexOf("用同一组按键对照") >= 0) }));
// F9 while the comparison is open.
then("", () => { keys("walk"); p.start(m); });
idle();
wait();
then("after_playing", () => [button()]);
then("tried_original", () => [playing.length > 0, tried()]);
then("", () => choose("方案 A"));
then("", () => {});
then("", () => { before = snap(m); choose("试玩方案 A"); });
then("started", () => ({ status: p.status(), same: snap(m) === before }));
idle();
then("played", () => {
    const result = p.last().result, tick = record(result.session).find(line => line.type === "tick");
    mine = result.hits.map(hit => hit.tick);
    return { digest: result.digest === v.last().result.plans[0].proposal.digest, guard: Math.round(tick.guards[A][0]),
        same: snap(m) === before, map: p.last().map === m, active: tiled.activeAsset === m, hits: mine.length };
});
then("tried_plan", () => tried());
then("", () => choose("原稿"));
then("", () => {});
then("", () => { before = snap(m); choose(REPLAY); });
then("replaying", () => ({ button: button(), status: v.status() }));
compared();
then("replayed", () => {
    const result = v.last().result, hits = found => found.hits.map(hit => hit.tick);
    const lines = Object.keys(plans).filter(k => k.indexOf("同样的按键") === 0).join("\n").split("\n");
    return { original: hits(result.played), plans: result.plans.map(plan => hits(plan.played)), mine: mine,
        lines: lines, told: [result.played.text].concat(result.plans.map(plan => plan.played.text)), same: snap(m) === before };
});
// The latest playtest is now one of another map.
then("", () => { other = demo(); keys("idle"); p.start(other); });
idle();
then("", () => { tiled.activeAsset = m; v.view(-1); });
then("", () => {});
then("other_map", () => [button()]);
"""


class Reviewing(Checking):
    @classmethod
    def setUpClass(cls):
        cls.script = "const PYTHON = %s;\n" % json.dumps(sys.executable) + REVIEW + cls.scenario
        super().setUpClass()


def box(at, color, width=18, height=30):
    return [at[0] - width / 2, at[1] - height, width, height, color]


def bar(at, reach, color):
    return [at[0] - reach, at[1] - 2, 2 * reach, 2, color]


def bodies(marks):
    return sorted(mark[:5] for mark in marks if mark[3] == 30)


def patrols(marks):
    return sorted(mark[:5] for mark in marks if mark[3] == 2)


class Look(Reviewing, unittest.TestCase):
    scenario = LOOK
    # boxes are named after those they change, then the id of the group
    DELAY, EXTRA, FEWER = "守卫 A　delay", "守卫　extra", "守卫 B　fewer"
    # plan A: guard A before and after, and the new guard C
    BODIES = sorted([box((168, 144), OLD), box((184, 144), PLAN_A), box((120, 144), PLAN_A)])
    PATROLS = sorted([bar((168, 144), 12, OLD), bar((184, 144), 8, PLAN_A), bar((120, 144), 12, PLAN_A)])

    def test_comparing_changes_nothing(self):
        self.assertEqual(self.record("start"), {"running": True, "status": "正在比较……", "same": True, "last": None})
        for name in ("first", "second", "original", "back", "unticked", "discarded", "dropped", "with_problem", "without_problem"):
            self.assertTrue(self.record(name)["same"], name)
        self.assertEqual(self.record("ticking"), [True, True])
        self.assertEqual(self.record("history"), {"undone": [432, False], "redone": True}, "the undo stack was touched")

    def test_words_take_the_whole_row(self):
        # else a label is as high as it would be in a narrower window
        widths = self.record("first")["widths"]
        self.assertTrue(widths and min(widths) >= 420 - 24, widths)

    def test_panel_shrinks_when_the_plans_are_gone(self):
        height, needed = self.record("height_discarded")
        self.assertEqual(height, needed)

    def test_first_plan_is_shown(self):
        record = self.record("first")
        self.assertEqual((record["shown"], record["state"], record["active"], record["dialogs"]), (0, "same", True, 1))
        self.assertEqual(record["ok"], [[True, 0, 0], [True, 0, 0]])
        self.assertEqual((record["wanted"], record["checked"], record["accept"]), (["delay", "extra"], [True, True], True))
        for part in (self.DELAY, self.EXTRA, "采纳方案 A"):
            self.assertIn(part, record["texts"])
        self.assertNotIn(self.FEWER, record["texts"])

    def test_buttons_stay_above_the_words(self):
        for name, marked in ("first", "方案 A"), ("second", "方案 B"), ("original", "原稿"):
            buttons = ["载入方案…", "重新比较", "放弃方案", "AI 助手…"] + [("▶ " if t == marked else "") + t for t in ("原稿", "方案 A", "方案 B")]
            self.assertEqual(self.record(name)["texts"][:7], buttons, name)

    def test_labels(self):
        words = "\n".join(self.record("first")["texts"])
        self.assertNotIn("<b>", words, "words of the AI must not become a tag")
        self.assertIn("理由：往右 ＜b>16", words)
        for part in ("理由：理由 extra", "(168, 144) → (184, 144)", "intro.guard-c"):
            self.assertIn(part, words)

    def test_marks_of_the_plans(self):
        record = self.record("first")
        self.assertEqual(bodies(record["marks"]), self.BODIES)
        self.assertEqual(patrols(record["marks"]), self.PATROLS)
        self.assertIn([168, 143, 16, 1, OLD], [mark[:5] for mark in record["marks"]], "the way that guard A goes")
        self.assertEqual({mark[4] for mark in record["marks"]}, {OLD, PLAN_A})
        self.assertEqual(record["drawn"], [0xff000000 + mark[4] for mark in record["marks"] if mark[3] == 30])
        record = self.record("second")  # guard B is removed: a red square where it is; A moves, in purple
        self.assertEqual(bodies(record["marks"]), sorted([box((430, 80), RED), box((168, 144), OLD), box((130, 144), PLAN_B)]))
        self.assertEqual({mark[4] for mark in record["marks"]}, {RED, OLD, PLAN_B})
        self.assertEqual(record["drawn"], [0xff000000 + mark[4] for mark in record["marks"] if mark[3] == 30])

    def test_view_goes_to_the_changes_once(self):
        record = self.record("first")
        (x, y), (left, top) = record["centre"], record["offset"]
        self.assertTrue(left + 120 <= x <= left + 430 and top + 80 <= y <= top + 144, record["centre"])
        placed = self.record("second")["placed"]
        self.assertNotEqual(placed, record["centre"])
        for name in ("second", "original", "back", "unticked"):
            self.assertEqual(self.record(name)["centre"], placed, name)

    def test_switching(self):
        first, second, original, back = (self.record(name) for name in ("first", "second", "original", "back"))
        self.assertEqual((second["shown"], original["shown"], back["shown"]), (1, -1, 0))
        self.assertIn(self.FEWER, second["texts"])
        self.assertNotIn(self.DELAY, second["texts"])
        self.assertEqual(original["marks"], [])
        self.assertFalse({self.DELAY, self.FEWER, "采纳方案 A", "采纳方案 B"} & set(original["texts"]))
        for label in ("A", "B"):
            self.assertTrue(any(text.startswith("方案 %s　" % label) for text in original["texts"]))
        self.assertEqual(back["marks"], first["marks"])

    def test_unticking_compares_again(self):
        record = self.record("unticked")
        self.assertEqual((record["wanted"], record["other"], record["checked"]), (["delay"], ["fewer", "left"], False))
        self.assertEqual(record["ops"], ["intro.guard-a", "intro.guard-a"])
        self.assertEqual(bodies(record["marks"]), sorted([box((168, 144), OLD), box((184, 144), PLAN_A)]))
        self.assertEqual(record["shown"], 0)

    def test_discard(self):
        self.assertEqual(self.record("not_discarded"), {"asked": 1, "plans": 2, "shown": 0})
        record = self.record("discarded")
        self.assertEqual((record["status"], record["last"], record["label"], record["marks"], record["wanted"]),
                         ("方案已放弃，地图没有改动", None, True, [], None))
        self.assertEqual((record["again"], record["discard"]), (False, False))
        self.assertEqual(self.record("dropped"), {"last": None, "running": False, "status": "方案已放弃，地图没有改动",
                                                  "marks": [], "same": True, "accept": False, "asked": 0})

    def test_group_with_a_problem_comes_first_and_cannot_be_ticked_again(self):
        record = self.record("with_problem")
        self.assertEqual((record["boxes"], record["box"], record["accept"]), (["wrong", self.DELAY], True, False))
        record = self.record("without_problem")
        self.assertEqual((record["box"], record["accept"]), (False, True))


class Plays(Reviewing, unittest.TestCase):
    """Guard A is walked into; plan A moves it 16 px further away, plan B only changes its first shot."""
    scenario = PLAYS

    def test_a_plan_is_played_and_the_map_stays(self):
        record = self.record("started")
        self.assertIn("正在试玩方案 A", record["status"])
        self.assertTrue(record["same"])
        record = self.record("played")
        self.assertGreater(record.pop("hits"), 0)
        self.assertEqual(record, {"digest": True, "guard": 184, "same": True, "map": True, "active": True})

    def test_the_panel_of_the_playtest_says_that_a_plan_was_tried(self):
        self.assertEqual(self.record("tried_original"), [True, []])
        self.assertEqual(self.record("tried_plan"), ["试的是方案 A，定位到的是它现在在地图里的位置"])

    def test_the_keys_of_the_last_playtest_are_played_on_all(self):
        self.assertEqual(self.record("replaying"), {"button": False, "status": "正在用上次试玩的按键跑一遍……"})
        record = self.record("replayed")
        # the same keys on the same map hit at the same ticks, those of plan A
        self.assertEqual(record["plans"][0], record["mine"])
        self.assertLess(record["original"][0], record["plans"][0][0])
        self.assertEqual(record["lines"][1:], ["%s　%s" % pair for pair in zip(("原稿", "方案 A", "方案 B"), record["told"])])
        self.assertTrue(record["same"])

    def test_nothing_to_play_without_a_playtest_of_this_map(self):
        self.assertEqual(self.record("never_played"), {"button": False, "hint": True})
        self.assertEqual(self.record("other_map"), [False])

    def test_the_button_is_there_as_soon_as_the_map_was_played(self):
        self.assertEqual(self.record("after_playing"), [True])


class Pages(Reviewing, unittest.TestCase):
    """g2 needs g1, g3 needs g2, g5 needs g4."""
    scenario = PAGES

    def ticked(self, name, *numbers):
        record = self.record(name)
        wanted = ["g%d" % n for n in numbers]
        self.assertEqual((record["wanted"], record["taken"], record["same"]), (wanted, wanted, True), name)
        for group, checked in record["boxes"]:
            self.assertEqual(checked, group in wanted, (name, group))
        return record

    def test_panel_is_as_high_as_each_page(self):
        (first, needs_first), (second, needs_second) = self.record("height_first"), self.record("height_second")
        self.assertEqual((first, second), (needs_first, needs_second))
        self.assertLess(second, first, "the sample is not what it should be")

    def test_four_groups_to_a_page(self):
        record = self.ticked("first", 1, 2, 3, 4, 5, 6)
        self.assertEqual(([b[0] for b in record["boxes"]], record["page"], record["turns"]),
                         (["g1", "g2", "g3", "g4"], ["1 / 2"], [False, True]))
        record = self.ticked("second", 1, 2, 3, 4, 5, 6)
        self.assertEqual(([b[0] for b in record["boxes"]], record["page"], record["turns"]),
                         (["g5", "g6"], ["2 / 2"], [True, False]))

    def test_groups_that_belong_together_are_ticked_together(self):
        self.assertEqual(self.ticked("off5", 1, 2, 3, 4, 6)["page"], ["2 / 2"])  # what it needs stays
        self.ticked("off1", 4, 6)  # with what depends on it, on either page
        self.ticked("on3", 1, 2, 3, 4, 6)  # with what it needs in turn
        self.ticked("off4", 1, 2, 3, 6)
        self.ticked("off6", 1, 2, 3)

    def test_no_group_cannot_be_accepted(self):
        record = self.record("none")
        self.assertEqual((record["wanted"], record["accept"], record["text"]), ([], False, "没有选中任何一组"))
        self.assertEqual([checked for _, checked in record["boxes"]], [False] * 4)


class Accept(Reviewing, unittest.TestCase):
    """Plan A moves, sets, adds and removes; plan B was made for the same map."""
    scenario = ACCEPT

    def test_accepted_plan_is_in_the_map_and_not_in_the_file(self):
        record = self.record("adopted")
        self.assertEqual((record["before"], record["modified"], record["unsaved"], record["digest"]), (False, True, True, True))
        self.assertEqual(record["a"], [[184, 144], 8, 75])
        self.assertEqual(record["c"], ["guard", [120, 144], 30, 12, "objects"])
        self.assertEqual(record["list"], ["exit", "guard-a", "guard-c", "pad-1", "start"])
        self.assertEqual((record["state"], record["shown"], record["marks"], record["accept"]), ("adopted", -1, [], False))
        label, = record["label"]
        for part in ("3 组", "4 处改动", "撤销一步", "没有保存"):
            self.assertIn(part, label)

    def test_what_was_accepted_is_noted(self):
        record = self.record("adopted")
        note = record["note"]
        self.assertEqual(record["records"], 1)
        self.assertEqual((note["selection_id"], note["label"], note["groups"], note["map"]),
                         ("arena", "A", ["delay", "extra", "fewer"], record["name"]))
        self.assertEqual((note["base_revision"], note["digest"]), (record["base"], record["promised"]))
        self.assertEqual([(c["op"], c["id"]) for c in note["changes"]],
                         [("move", "intro.guard-a"), ("set", "intro.guard-a"), ("add", "intro.guard-c"), ("remove", "intro.guard-b")])
        self.assertRegex(note["time"], r"^\d{4}-\d\d-\d\dT")

    def test_one_undo_takes_all_back(self):
        record = self.record("undone")
        self.assertEqual((record["before"], record["modified"], record["disk"]), (True, False, True))
        self.assertEqual(self.record("panel_after_undo"), [True, "same"])
        self.assertEqual(self.record("redone"), {"after": True})

    def test_later_plan_for_the_same_map_does_not_overwrite(self):
        record = self.record("second")
        self.assertEqual((record["after"], record["disk"]), (True, True))
        self.assertIn("没有采纳", record["status"])
        self.assertEqual(self.record("second_left_no_step"), {"before": True, "modified": False})
        record = self.record("after_undo")
        self.assertEqual((record["cooldown"], record["digest"], record["a"]), (105, True, [168, 144]), record["status"])

    def test_map_changed_after_comparing(self):
        record = self.record("changed")
        self.assertEqual((record["state"], record["accept"], record["before_it"] > 0), ("changed", False, True))
        # what was grey stays grey, and the color of the plan is gone
        self.assertEqual({mark[4] for mark in record["marks"]}, {OLD, STALE})
        self.assertEqual(record["drawn"], [0xff000000 + mark[4] for mark in record["marks"] if mark[3] == 30])
        record = self.record("conflict")
        self.assertEqual((record["after"], record["x"], record["list"]),
                         (True, 200, ["exit", "guard-a", "guard-b", "pad-1", "start"]))
        for part in ("没有采纳", "改过", "intro.guard-a"):
            self.assertIn(part, record["status"])
        self.assertEqual(self.record("put_back"), {"before": True, "modified": False})

    def test_saving_is_mentioned_only_while_it_is_not_done(self):
        self.assertEqual(self.record("unsaved_words"), [True])
        self.assertEqual(self.record("saved_words"), {"modified": False, "unsaved": False, "adopted": True})

    def test_nothing_can_be_pressed_while_it_is_checked_again(self):
        self.assertEqual(self.record("rechecking"), {"running": True, "box": False, "again": False, "accept": False})

    def test_map_changed_while_it_is_checked_again(self):
        record = self.record("during_recheck")
        self.assertTrue(record["after"], "something was accepted")
        self.assertIn("没有采纳", record["status"])
        self.assertEqual(self.record("still_one_step"), {"before": True, "modified": False})


class Guards(Reviewing, unittest.TestCase):
    """What stops half a plan, and locks."""
    scenario = GUARDS

    def check_nothing_happened(self, name, message):
        record = self.record(name)
        self.assertIn(message, record.pop("message") or "")
        self.assertEqual(record, {"same": True, "modified": True, "redo": True, "undo": 432, "back": True})

    def test_map_that_differs_from_the_candidate_is_not_touched(self):
        self.check_nothing_happened("other_candidate", "不一样")

    def test_change_that_throws_leaves_map_and_history(self):
        self.check_nothing_happened("third_change_throws", "")

    def test_apply_refuses_what_was_changed_since(self):
        record = self.record("moved_since")
        self.assertIn("intro.guard-a", record["message"])
        self.assertEqual((record["same"], record["before"]), (True, True))

    def test_locking_counts_as_a_change(self):
        record = self.record("lock_noticed")
        self.assertEqual((record["state"], record["accept"], record["before"]), ("changed", False, True))
        for message in record["apply"]:
            self.assertIn("锁", message or "")
        self.assertEqual(self.record("lock_gone"), {"state": "same", "accept": True})

    def test_locks_set_after_comparing(self):
        for name, part in ("locked_layer", "锁"), ("locked_room", "锁"), ("locked_during_recheck", "改过"):
            record = self.record(name)
            self.assertTrue(record["before"], name)
            self.assertIn("没有采纳", record["status"], name)
            self.assertIn(part, record["status"], name)
        record = self.record("unlocked")
        self.assertEqual((record["before"], record["x"], record["list"]),
                         (False, 184, ["exit", "guard-a", "guard-c", "pad-1", "start"]), record["status"])


class Findings(Reviewing, unittest.TestCase):
    scenario = FINDINGS

    def test_finding_that_goes_away_and_the_marks_of_the_check(self):
        record = self.record("gone")
        self.assertEqual(record["gone"], 1)
        self.assertTrue(record["check"], "the check found nothing to mark")
        self.assertEqual({mark[4] for mark in record["marks"]}, {OLD, PLAN_A})
        self.assertIn([432, 80, 1, 16, OLD], [mark[:5] for mark in record["marks"]], "the way that guard B goes")
        self.assertEqual(self.record("original"), {"marks": record["check"], "same": True, "listed": 1})

    def test_long_lists_and_words(self):
        record = self.record("many")
        reason, = record["reason"]
        self.assertIn("＆lt;i>", reason)
        self.assertNotIn("&", reason)
        self.assertNotIn("w" * 31, reason, "a word that cannot break makes the panel wide")
        self.assertEqual(reason.count("w"), 80)
        lines, = record["changes"]
        self.assertEqual(len(lines), 6)
        self.assertRegex(lines[-1], "^还有 2 条")
        about, = record["about"]
        self.assertNotIn("<", about)

    def test_proposal_for_another_map(self):
        self.assertEqual(self.record("stale_proposal"), {"accept": False, "boxes": False, "said": True, "same": True})

    def test_new_finding_is_framed_and_blocks(self):
        record = self.record("crowd")
        self.assertEqual((record["ok"], record["accept"], record["told"], record["same"]), (False, False, True, True))
        # a red frame around each of the three, wherever on their patrols they met
        self.assertEqual(len(record["reds"]), 3, record["reds"])
        for (x, y, w, h, *_), middle in zip(sorted(record["reds"]), (84, 126, 168)):
            self.assertTrue(18 < w <= 26 and 30 < h <= 38, (w, h))
            self.assertAlmostEqual(x + w / 2, middle, delta=12.5)
            self.assertAlmostEqual(y + h / 2, 129, delta=1)
        self.assertEqual(record["drawn"], [0xff000000 + RED] * 3)
        record = self.record("adopt_refused")
        self.assertTrue(record["same"])
        for part in ("没有采纳", "多出", "3 名守卫"):
            self.assertIn(part, record["status"])
        self.assertEqual(self.record("one_less"), {"accept": True, "reds": 0, "same": True})

    def test_what_a_plan_adds_stands_above_the_buttons_and_the_groups(self):
        texts = self.record("crowd")["texts"]
        order = [next(i for i, text in enumerate(texts) if found(text)) for found in (
            lambda t: t.startswith("多出　不合规则"), lambda t: t == "试玩方案 A", lambda t: t == "采纳方案 A",
            lambda t: t.startswith("理由："))]
        self.assertEqual(order, sorted(order), texts)

    def test_boxes_name_whom_they_change(self):
        one, two, long = self.record("boxes")
        self.assertEqual((one, two), ("守卫 A guard-a　one", "守卫 A guard-b　two"))
        who = "很长很长很长的守卫名字甲、很长很长很长的守卫名字乙"
        self.assertEqual(long, who[:23] + "…　long")

    def test_panel_opens_again(self):
        self.assertEqual(self.record("reopened"), {"x": 33, "visible": True, "boxes": [True, True], "accept": False})


class Maps(Reviewing, unittest.TestCase):
    scenario = MAPS

    def test_two_maps(self):
        self.assertEqual(self.record("arrived"), {"stayed": True, "shown": 0, "other": True, "same": True})
        self.assertEqual(self.record("elsewhere"), {"said": 1, "marks": [], "box": False, "accept": False})
        self.assertEqual(self.record("back"), {"active": True, "box": True, "accept": True})
        self.assertEqual(self.record("adopted_elsewhere"), [184, True, True])

    def test_closed_map(self):
        self.assertEqual(self.record("closed"), {
            "last": None, "status": "方案所在的地图已经关闭", "accept": False, "again": False, "other": True})
        self.assertEqual(self.record("closed_running"), {
            "last": None, "status": "方案所在的地图已经关闭", "running": False, "accept": False})

    def test_files_that_cannot_be_used(self):
        record = self.record("loading")
        for key, part in {"broken": "broken.json 不是 JSON 文件", "neither": "neither.json 既不是选区也不是提案",
                          "no_selection": "还缺选区文件", "no_proposal": "一份或两份提案", "three": "一份或两份提案"}.items():
            self.assertIn(part, record[key] or "", key)
        self.assertEqual((record["last"], record["running"]), (None, False))
        record = self.record("kept")
        self.assertIn("broken.json", record["message"])
        self.assertEqual(record["plans"], 2)

    def test_first_file_name_is_plan_a(self):
        self.assertEqual(self.record("loaded"), [["A", "delay", True], ["B", "extra", True]])
        self.assertEqual(self.record("file_names"), [True, True])

    def test_selection_is_kept_for_the_same_map(self):
        self.assertEqual(self.record("selection_reused"), [["A", "extra", True]])
        self.assertIn("还缺选区文件", self.record("another_map") or "")


class Failures(Reviewing, unittest.TestCase):
    scenario = FAILURES
    python = "py"  # not there until the scenario copies one

    @classmethod
    def prepare_python(cls):
        cls.make_program("py.off", 'exec %s "$@"\n' % shlex.quote(sys.executable))
        cls.make_program("py.bad", "echo this is not Python >&2\nexit 3\n")
        return {"ZERO5_PYTHON": str(cls.folder / "py")}

    def check(self, name, *parts):
        record = self.record(name)
        self.assertEqual((record["running"], record["same"], record["accept"]), (False, True, False), name)
        for part in parts:
            self.assertIn(part, record["why"], name)

    def test_program_that_does_not_exist(self):
        record = self.record("no_program")
        self.assertIn("没有找到 Python 3", record["message"])
        self.assertEqual((record["running"], record["same"], record["folders"]), (False, True, 0))
        self.check("no_program_panel", "没有找到 Python 3")

    def test_program_that_is_not_python(self):
        self.check("not_python", "比较程序没有正常运行", "this is not Python")
        self.assertEqual(self.record("not_python")["folders"], 0, "failed starts leave no copy")

    def test_engine_that_exits_with_an_error(self):
        self.check("engine", "代码 3")

    def test_the_next_comparison_works(self):
        record = self.record("recovers")
        self.assertEqual((record["same"], record["accept"], record["shown"]), (True, True, 0), record["why"])

    def test_program_that_fails_while_accepting(self):
        record = self.record("adopt_fails")
        self.assertTrue(record["same"])
        for part in ("没有采纳", "this is not Python"):
            self.assertIn(part, record["status"])


if __name__ == "__main__":
    unittest.main()
