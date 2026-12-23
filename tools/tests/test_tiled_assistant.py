"""Tests of asking an AI from the map editor (tools/tiled/assistant.js), inside Tiled.

The harness is that of test_tiled_play.py: each scenario runs step by step while the real
tools/level/assistant.py and the engine work. The AI is a small program with fixed replies,
chosen by words in the goal; nothing goes over the network. A goal that starts with 门X makes
it wait until the scenario opens gate X, so no test depends on how long something takes. The
expected values come from ASSISTANT.md and task ED09."""
import json
import os
import shlex
import sys
from pathlib import Path
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from test_tiled_diagnostics import Checking  # noqa: E402
from test_tiled_play import Playing  # noqa: E402

AI = r'''import json, os, re, sys, time
FOLDER = %r
prompt = sys.stdin.read()
number = re.search(r'"request_id": "([^"]*)"', prompt)[1]
goal = (re.findall(r'"goal": "([^"]*)"', prompt) + [""])[0]
with open(FOLDER + "/starts", "a") as starts:
    starts.write(number + "\n")
gate = re.match("门(.)", goal)
if gate:
    with open(FOLDER + "/at-" + gate[1], "w") as mark:
        mark.write(number)
    end = time.monotonic() + 60
    while not os.path.exists(FOLDER + "/go-" + gate[1]) and time.monotonic() < end:
        time.sleep(0.05)
if "出错" in goal:
    sys.exit("no <b>network</b> & down")
if "闲聊" in goal:
    print("我觉得守卫挺好的")
    sys.exit()
def move(to):
    return {"id": "delay", "reason": "往右一点", "ops": [{"op": "move", "id": "intro.guard-a", "before": [168, 144], "after": [to, 144]}]}
calm = {"id": "extra", "reason": "走得少一点", "ops": [{"op": "set", "id": "intro.guard-a", "field": "patrol", "before": 12, "after": 8}]}
def plan(title, *groups):
    return {"title": title, "expected": "晚一点碰到", "untested": "手感", "groups": list(groups)}
far = -12 if "另" in goal else 0
plans = [] if "plans 写空列表" in prompt else [plan("退一步 <b>&", move(184 + far), calm), plan("退两步", move(176 + far))]
reply = {"schema_version": 1, "request_id": "20200101-000000-000" if "旧编号" in goal else number,
         "explanation": "结论：<b>守卫</b> & 太近", "plans": plans}
print("好的：\n" + json.dumps(reply, ensure_ascii=False))
'''

# ZERO5_PYTHON. Files in FOLDER shorten the time limit or name another AI for one request.
PYTHON = """case "$1" in *assistant.py)
  if [ -f {0}/agent-cmd ]; then ZERO5_AGENT=$(cat {0}/agent-cmd); export ZERO5_AGENT; fi
  if [ -f {0}/limit ]; then exec {1} "$@" --limit "$(cat {0}/limit)"; fi ;;
esac
exec {1} "$@"
"""

COMMON = r"""
const h = z.assistant, v = z.review;
const ASK = "Zero5 AI 助手", PLANS = "Zero5 方案";
// The widgets of each dialog of its own: `widgets` is emptied by whichever panel is built.
var panels = [];
const Recording = Dialog;
Dialog = function (title) {
    const dialog = Recording(title), entry = { title: title, dialog: dialog, made: [] };
    panels.push(entry);
    dialog.finished.connect(() => { entry.closed = true; });
    return new Proxy(dialog, {
        set(target, key, value) { target[key] = value; return true; },
        get(target, key) {
            const value = target[key];
            if (key === "clear") return () => { entry.made = []; value(); };
            if (typeof key !== "string" || !key.startsWith("add") || typeof value !== "function") return value;
            return (...args) => {
                const widget = value(...args);
                if (widget) entry.made.push({ kind: key, name: args[0], widget: widget });
                return widget;
            };
        }
    });
};
Dialog.ManualRows = Recording.ManualRows;
const opened = title => panels.filter(entry => entry.title === title && !entry.closed);
const made = (title, name) => {
    // the box of a group is named after those it changes, then the id
    for (const entry of opened(title)) for (const one of entry.made)
        if (one.name === name || one.kind === "addCheckBox" && one.name.endsWith("　" + name)) return one.widget;
    return null;
};
const words = title => [].concat(...opened(title).map(entry => entry.made.map(one =>
    one.kind === "addLabel" ? one.widget.text : one.kind === "addTextEdit" ? one.widget.plainText : one.name)));
const click = (name, title) => made(title || ASK, name).click();
const enabled = name => !!made(ASK, name) && made(ASK, name).enabled;
const wish = () => opened(ASK)[0].made.find(one => one.kind === "addTextEdit").widget;
const buttons = () => ["解释问题", "提出两案", "按失败帧再调", "载入回复…"].map(enabled);
const agents = () => {
    const ps = new Process();
    ps.exec(PS, ["-eo", "args"]);
    return ps.readStdOut().split("\n").filter(line => line.indexOf(FOLDER + "/agent.py") >= 0
        || line.indexOf(z.root) >= 0 && line.indexOf("assistant.py") >= 0).length;
};
const starts = () => File.exists(FOLDER + "/starts") ? read(FOLDER + "/starts").split("\n").length - 1 : 0;
const answered = () => until("answer", () => !h.running(), 250);
const reviewed = () => until("comparison", () => !v.running(), 250);
const gone = () => until("processes of the request gone", () => agents() === 0);
const arrived = gate => until("the AI at gate " + gate, () => File.exists(FOLDER + "/at-" + gate));
const go = gate => write(FOLDER + "/go-" + gate, "1");
const pause = ms => { let since; then("", () => { since = Date.now(); }); until("some time", () => Date.now() - since >= ms); };
// Without the engine the request only lacks the check, and is there much sooner.
const quick = () => then("", () => mode("exit"));
const engine = () => then("", () => keys("walk"));
// Asks with a goal that stops at this gate, and waits until the AI has the request.
const askAt = (gate, more) => {
    quick();
    then("", () => { h.show(); h.want("门" + gate + (more || "")); click("提出两案"); });
    arrived(gate);
    engine();
};
const room = m => z.rooms(m)[0];
// The buttons and boxes of the assistant, in the order in which they stand.
const controls = () => [].concat(...opened(ASK).map(entry => entry.made.filter(one => one.kind !== "addLabel")
    .map(one => one.kind === "addTextEdit" ? "text" : one.name)));
const marked_old = () => words(ASK).some(t => t.indexOf("上一次") >= 0);
const unchanged = m => JSON.stringify([read(m.fileName), m.modified, ids(m), content(m)]);
// The proposals that the review has, and which of their groups are ticked.
const opening = () => JSON.stringify(v.opened() || null);
const proposals = () => JSON.stringify((v.opened() || []).map(plan => plan[0]));
"""

DESCRIBE = r"""
var m, b;
const attempt = fn => { try { return fn(); } catch (e) { return "thrown: " + e.message; } };
const about = () => ({ text: h.describe(), found: h.selection(m) });
const mark = (x, y, w, h_) => m.selectedArea.set(Qt.rect(x, y, w, h_));
then("", () => { m = demo(); m.currentLayer = z.layer(room(m), "objects"); h.show(); });
then("", () => {});
then("nothing", () => Object.assign(about(), { panel: words(ASK)[0], tool: a.tool && z.author.mode() }));
// The label follows the selection without the panel being built again.
then("", () => { select(m, "intro.guard-a"); });
until("the label follows", () => words(ASK)[0].indexOf("守卫 A") >= 0);
then("guard", () => Object.assign(about(), { panel: words(ASK)[0], dialogs: opened(ASK).length }));
then("two", () => { select(m, "intro.guard-a", "intro.guard-b"); return about(); });
then("others", () => { select(m, "intro.pad-1", "intro.start", "intro.exit"); return about(); });
then("mixed", () => { select(m, "intro.pad-1", "intro.guard-b"); return about(); });
then("area", () => {
    select(m, "intro.guard-a");
    m.currentLayer = z.layer(room(m), "objects");
    const out = { offset: [room(m).offset.x, room(m).offset.y] };
    mark(2, 3, 5, 4); out.inside = about();
    mark(-3, -2, 6, 5); out.over_left = h.selection(m).area;
    mark(28, 8, 9, 9); out.over_right = h.selection(m).area;
    mark(40, 0, 2, 2); out.outside = attempt(() => h.selection(m));
    mark(-4, 0, 4, 2); out.beside = attempt(() => h.selection(m));
    mark(0, 0, 0, 0); out.cleared = h.selection(m).area || null;
    // guard A stands at (168, 144), guard B at (432, 80)
    select(m, "intro.guard-a", "intro.guard-b");
    m.currentLayer = z.layer(room(m), "objects");
    mark(8, 6, 5, 4); out.one_out = about();
    mark(0, 0, 3, 3); out.all_out = about();
    // With a current layer outside the room, its own offset counts instead.
    select(m, "intro.guard-a");
    const loose = new ObjectGroup("notes");
    loose.offset = Qt.point(32, 16);
    m.addLayer(loose);
    m.currentLayer = loose;
    mark(6, 6, 5, 4); out.loose = h.selection(m).area;
    mark(0, 0, 0, 0);
    m.removeLayer(loose);
    return out;
});
then("second_room", () => {
    b = a.addRoom(m, newRoom("b"));
    add(m, b, "guard", "g", 100, 144).name = "<b>怪 & 一";
    select(m, "intro.guard-a", "b.g");
    const out = { both: attempt(() => h.selection(m)) };
    select(m, "intro.guard-a");
    m.currentLayer = z.layer(b, "objects");  // of another room than the guard that is asked about
    mark(2 - (b.offset.x - room(m).offset.x) / 16, 3, 5, 4);
    out.from_other = h.selection(m).area;
    select(m, "b.g");
    m.currentLayer = z.layer(b, "objects");
    mark(1, 2, 3, 4);
    out.one = h.selection(m);
    out.text = h.describe();
    mark(-4, 2, 6, 3);  // starts in the gap between the rooms
    out.cut = h.selection(m).area;
    mark(0, 0, 0, 0);
    select(m);
    m.currentLayer = z.layer(b, "objects");
    out.layer = h.selection(m);
    return out;
});
then("", () => { b.name = "<i>场&"; select(m, "b.g"); });
until("the label follows", () => words(ASK)[0].indexOf("场＆") >= 0);
then("names", () => [words(ASK)[0]]);
then("no_room", () => {
    select(m);
    const other = new ObjectGroup("notes");
    m.addLayer(other);
    m.currentLayer = other;
    const out = attempt(() => h.selection(m));
    m.removeLayer(other);
    return out;
});
// The boxes of what may be done, and the words of the person.
then("", () => { select(m, "intro.guard-a"); click("删除"); click("新增"); wish().plainText = "  别马上挨打 \n"; });
then("chosen", () => h.selection(m));
then("", () => { wish().plainText = "   "; click("删除"); click("新增"); });
then("all_again", () => h.selection(m));
then("", () => { for (const name of ["移动", "改属性", "新增", "删除"]) click(name); click("提出两案"); });
then("", () => {});
then("nothing_allowed", () => [h.status(), h.running()]);
then("", () => { for (const name of ["移动", "改属性", "新增", "删除"]) click(name); });
// Without ZERO5_AGENT the request is only written.
var before;
then("unset", () => { before = state(m); return [h.sharing(), words(ASK)]; });
then("", () => click("提出两案"));
answered();
then("written", () => {
    const shown = words(ASK).indexOf(h.last().result.prompt) >= 0;
    const folder = File.directoryEntries(z.path("build/ai"), File.Dirs | File.NoDotAndDotDot, File.Name).sort().slice(-1)[0];
    return { status: h.status(), shown: shown, same: state(m) === before, compare: enabled("比较方案"), reviews: opened(PLANS).length,
        files: File.directoryEntries(z.path("build/ai/" + folder), File.Files, File.Name).sort(), started: starts() };
});
// The program that is named before the button is pressed.
const named = values => {
    const real = Process;
    return values.map(value => {
        Process = function () { return { getEnv: () => value }; };
        try { return h.sharing(); } finally { Process = real; }
    });
};
then("programs", () => named(["my-ai -p --tools \"\"", "\"my tools/ai\" -p", "[\"a & b/<b>ai\", \"--json\"]", "  "]));
then("scripts", () => named(["python3 /opt/my/agent.py --fast", "bash -e \"/x y/ai.sh\"", "claude -p hello",
    "env SOME_KEY=secret claude -p", "KEY=\"a b\" claude", "[\"/usr/bin/env\", \"TOKEN=secret\", \"/opt/claude\"]"]));
then("", () => { for (const map of tiled.openAssets.slice()) tiled.close(map); });
then("", () => {});
then("", () => click("提出两案"));
then("", () => {});
then("no_map", () => ({ text: attempt(h.describe), status: h.status(), panel: words(ASK)[0], running: h.running() }));
"""

ASKING = r"""
var m, before, shownPlans;
then("", () => {
    m = demo();
    m.macro("prior", () => { obj(m, "intro.guard-b").pos = Qt.point(430, 80); });  // something to undo
    select(m, "intro.guard-a");
    tiled.trigger("Zero5CheckPanel");
    tiled.trigger("Zero5PlayPanel");
    h.show();
});
then("", () => { click("删除"); wish().plainText = "别马上挨打"; before = unchanged(m); });
then("no_playtest", () => {
    click("按失败帧再调");
    return { sharing: words(ASK).filter(t => t.startsWith("点按钮就会发给 ")), running: h.running() };
});
then("", () => {});
then("no_playtest_told", () => ({ status: h.status(), label: words(ASK).indexOf(h.status()) >= 0, started: starts(),
    same: unchanged(m) === before }));
// One click: it returns at once and the plans open by themselves.
var places;
then("empty", () => {
    places = controls();
    return { cancel: enabled("取消"), compare: enabled("比较方案"), old: marked_old(),
        text: opened(ASK)[0].made.filter(one => one.kind === "addTextEdit").map(one => one.widget.plainText) };
});
// The person has just marked tiles: a tool of Tiled in hand, on the terrain.
const tool = () => tiled.mapEditor.selectedTool.name;
then("", () => { m.currentLayer = z.layer(room(m), "terrain"); tiled.trigger("TileSelectionTool"); });
then("", () => {});
then("marking", () => [tool(), m.currentLayer.name, m.selectedObjects.length]);
then("sent", () => {
    click("提出两案");
    return { running: h.running(), review: opened(PLANS).length, same: unchanged(m) === before };
});
then("", () => {});
then("waiting", () => ({ buttons: buttons(), cancel: enabled("取消"),
    clock: words(ASK).filter(t => /^正在等 AI 提出两案，\d+ 秒$/.test(t)).length }));
answered();
reviewed();
pause(200);  // Tiled goes back to the tool of the layer a few moments later
then("in_hand", () => [tool()]);
then("answered", () => ({ status: h.status(), same: unchanged(m) === before, texts: words(PLANS), shown: v.shown(),
    ask: JSON.parse(read(h.last().result.folder + "/ask.json")), prompt: read(h.last().result.folder + "/prompt.md"),
    assistant: opened(ASK).length, review: opened(PLANS).length, check: opened("Zero5 检查").length, play: opened("Zero5 试玩").length,
    results: v.last().result.plans.map(p => p.ok), why: v.last().result.plans.map(p => p.text) }));
then("history", () => {
    m.undo();
    const one = [obj(m, "intro.guard-b").x, m.modified];
    m.redo();
    return { undone: one, redone: unchanged(m) === before };
});
// The two panels take the same place in turn.
then("", () => { opened(PLANS)[0].dialog.geometry = Qt.rect(57, 71, 420, 500); });
then("", () => click("extra", PLANS));
reviewed();
then("unticked_words", () => [partly(), words(PLANS).some(t => t.indexOf("预计　") >= 0)]);
then("", () => click("AI 助手…", PLANS));
then("", () => {});
const partly = () => words(PLANS).some(t => t.indexOf("下面是按全部改动说的，你没有全选") >= 0);
then("swapped", () => ({ assistant: opened(ASK).length, review: opened(PLANS).length, check: opened("Zero5 检查").length,
    play: opened("Zero5 试玩").length, at: [opened(ASK)[0].dialog.geometry.x, opened(ASK)[0].dialog.geometry.y],
    goal: wish().plainText, boxes: ["移动", "改属性", "新增", "删除"].map(n => made(ASK, n).checked),
    explanation: words(ASK).indexOf("结论：<b>守卫</b> & 太近") >= 0, places: JSON.stringify(controls()) === JSON.stringify(places),
    shares: words(ASK).some(t => t.indexOf("这次发给 ") >= 0 && t.indexOf("守卫 A") >= 0), cancel: enabled("取消"), old: marked_old() }));
then("", () => tiled.trigger("Zero5Review"));
then("", () => {});
then("menu_back", () => ({ assistant: opened(ASK).length, wanted: v.wanted(0), box: made(PLANS, "extra").checked }));
then("", () => h.show());
then("", () => click("比较方案"));
reviewed();
then("button_back", () => ({ assistant: opened(ASK).length, wanted: v.wanted(0), box: made(PLANS, "extra").checked }));
then("", () => h.show());
then("", () => mode("exit"));
then("", () => { shownPlans = opening(); click("解释问题"); });
answered();
pause(100);
then("explained", () => ({ status: h.status(), explanation: words(ASK).indexOf("结论：<b>守卫</b> & 太近") >= 0,
    notes: words(ASK).some(t => t.indexOf("没有附上检查结果") >= 0), places: JSON.stringify(controls()) === JSON.stringify(places),
    compare: enabled("比较方案"), plans: opening() === shownPlans, comparing: v.running(), same: unchanged(m) === before }));

"""

LATE = r"""
// An answer that comes while the person is busy: nothing opens by itself.
const late = (name, gate, busy, undo, look, working, chosen) => {
    then("", () => {
        tiled.activeAsset = m;
        h.show();
        select(m, ...chosen || ["intro.guard-a"]);
        if (chosen) m.currentLayer = z.layer(room(m), "objects");
    });
    askAt(gate);
    then("", () => { busy(); });
    if (!working) reviewed();
    then("", () => { kept = { plans: opening(), content: content(m), active: tiled.activeAsset }; go(gate); });
    answered();
    pause(150);
    then(name, () => ({ kept: opening() === kept.plans, content: content(m) === kept.content,
        active: tiled.activeAsset === kept.active, status: h.status(), newest: h.last().result.request_id === read(FOLDER + "/at-" + gate),
        comparing: v.running(), line: words(PLANS).some(t => t.indexOf("AI 助手　") === 0), assistant: opened(ASK).length }));
    if (look) {
        then("", () => h.show());
        then("", () => click("比较方案"));
        reviewed();
        then(name + "_compared", () => ({ plans: v.last().result.plans.map(p => p.label), ok: v.last().result.plans.map(p => p.ok),
            of_newest: proposals() === JSON.stringify(h.last().result.plans.map(p => p.proposal)), content: content(m) === kept.content }));
    }
    then("", () => { if (undo) undo(); });
};
"""

WAITING = r"""
var m, m2, m3, before, kept, shownPlans;
// What a dropped request has to leave alone.
const failed = () => ({ status: h.status(), same: unchanged(m) === before, running: h.running(), buttons: buttons(),
    label: words(ASK).indexOf(z.plain(h.status())) >= 0, plans: opening() === shownPlans });

then("", () => { m = demo(); select(m, "intro.guard-a"); h.show(); });
then("", () => { before = unchanged(m); h.ask("plans"); });
answered();
reviewed();

// --- while waiting ---
askAt("W");
then("editing", () => {
    move(m, "intro.guard-b", 420);
    const moved = obj(m, "intro.guard-b").x;
    m.undo();
    wish().plainText = "门W 改了要求";
    return { moved: moved, back: unchanged(m) === before, running: h.running(), goal: h.selection(m).goal };
});
then("", () => go("W"));
answered();
reviewed();
late("edited", "A", () => move(m, "intro.guard-b", 420), () => m.undo(), true);
late("selected", "B", () => select(m, "intro.guard-b"));
late("other_plans", "C", () => v.open(m, h.last().result.selection,
    [{ label: "A", proposal: h.last().result.plans[1].proposal }]), null, true);
late("other_map", "D", () => { m2 = demo(); });
"""

BUSY = r"""
var m, before, kept, shownPlans;
then("", () => { m = demo(); select(m, "intro.guard-a"); h.show(); });
then("", () => h.ask("plans"));
answered();
reviewed();
late("other_goal", "I", () => { wish().plainText = "换一个要求"; });
late("other_boxes", "J", () => click("删除"));
then("", () => click("删除"));
late("other_area", "K", () => m.selectedArea.set(Qt.rect(2, 3, 10, 6)), () => m.selectedArea.set(Qt.rect(0, 0, 0, 0)));
then("", () => { h.show(); });
then("", () => click("比较方案"));
reviewed();
late("other_ticks", "L", () => v.tick(0, "extra", false));
// A comparison, or the check before a plan is accepted, is still running when the answer comes.
then("", () => { v.show(); h.show(); });
late("comparing", "N", () => click("比较方案"));
then("", () => { tiled.activeAsset = m; h.show(); });
late("busy_comparing", "O", () => { mode("slow"); v.compare(); }, () => keys("walk"), false, true);
reviewed();
then("", () => h.show());
then("", () => click("比较方案"));
reviewed();
then("", () => h.show());
late("adopting", "P", () => { mode("slow"); v.adopt(0); }, () => keys("walk"), false, true);
reviewed();
// Another room is picked while nothing is selected.
var second;
then("", () => {
    tiled.activeAsset = m;
    second = a.addRoom(m, newRoom("b"));
    h.show();
    m.selectedObjects = [];
    m.currentLayer = z.layer(room(m), "objects");
});
late("other_room", "Q", () => { m.currentLayer = z.layer(second, "objects"); }, null, false, false, []);
"""

STOPPING = r"""
var m, m2, m3, before, kept, shownPlans;
const failed = () => ({ status: h.status(), same: unchanged(m) === before, running: h.running(), buttons: buttons(),
    label: words(ASK).indexOf(z.plain(h.status())) >= 0, plans: opening() === shownPlans });
then("", () => { m = demo(); select(m, "intro.guard-a"); h.show(); });
then("", () => h.ask("plans"));
answered();
reviewed();

// --- only the newest request counts ---
then("", () => { tiled.activeAsset = m; h.show(); select(m, "intro.guard-a"); });
askAt("E");
quick();
then("", () => { h.want("门F 另"); h.ask("plans"); });
arrived("F");
engine();
until("the older AI gone", () => agents() <= 3);  // the newer one: its program, the leash and the AI
then("", () => go("F"));
answered();
reviewed();
then("", () => go("E"));
pause(600);
then("twice", () => ({ newest: h.last().result.request_id === read(FOLDER + "/at-F"), status: h.status(),
    running: h.running() }));
gone();
then("", () => h.show());
then("", () => { shownPlans = opening(); before = unchanged(m); });
askAt("G");
then("new_request", () => ({ old: marked_old(), cancel: enabled("取消") }));
then("", () => click("取消"));
then("", () => {});
then("cancelled", () => Object.assign(failed(), { old: marked_old() }));
gone();
then("", () => go("G"));
pause(500);
then("cancelled_later", () => Object.assign(failed(), { cancel: enabled("取消"), processes: agents() }));
then("", () => { m3 = demo(); });
askAt("H");
then("", () => tiled.close(m3));
then("closed_running", () => ({ running: h.running() }));
gone();
pause(500);
then("closed_later", () => ({ running: h.running(), plans: opening() === shownPlans, buttons: buttons(), processes: agents() }));
// The map of the answer is closed, while something is told about it.
quick();
then("", () => { h.show(); h.want(""); h.ask("explain"); });
answered();
then("told", () => [h.status().split("\n")[0]]);
then("", () => tiled.close(m));
then("", () => {});
then("answer_gone", () => ({ last: h.last(), compare: enabled("比较方案"), status: h.status(),
    text: words(ASK).filter(t => t.indexOf("结论") >= 0 || t.indexOf("收到") >= 0) }));


// The panel was closed while waiting: what came back is still told.
then("", () => { tiled.activeAsset = m = demo(); h.show(); select(m, "intro.guard-a"); });
quick();
then("", () => { for (const entry of opened(PLANS)) entry.dialog.close(); h.want("门M"); click("解释问题"); });
arrived("M");
then("", () => { for (const entry of opened(ASK)) entry.dialog.close(); });
then("", () => go("M"));
answered();
pause(100);
then("reshown", () => ({ assistant: opened(ASK).length, explanation: words(ASK).indexOf("结论：<b>守卫</b> & 太近") >= 0 }));
// With the panel of the plans open, a line there tells it.
quick();
then("", () => { h.want("门R"); click("解释问题"); });
arrived("R");
then("", () => v.show());
then("", () => go("R"));
answered();
pause(100);
then("line", () => ({ assistant: opened(ASK).length, review: opened(PLANS).length,
    line: words(PLANS).filter(t => t.indexOf("AI 助手　") === 0 && t.indexOf("收到说明") >= 0).length }));
engine();

"""

FAILING = r"""
var m, before, program, kept, shownPlans = "null";
// What a failed request has to leave alone.
const failed = () => ({ status: h.status(), same: state(m) === before, running: h.running(), buttons: buttons(),
    label: words(ASK).indexOf(z.plain(h.status())) >= 0, plans: opening() === shownPlans });
const failure = (name, goal) => {
    then("", () => { h.want(goal); click("提出两案"); });
    answered();
    then(name, failed);
};
quick();
then("", () => { m = demo(); select(m, "intro.guard-a"); h.show(); });
then("", () => h.ask("explain"));
answered();
then("", () => { before = state(m); shownPlans = opening(); });
failure("offline", "出错");
then("after_failure", () => [marked_old(), words(ASK).indexOf("结论：<b>守卫</b> & 太近") >= 0]);
then("by_hand", () => {
    move(m, "intro.guard-b", 420);
    const moved = obj(m, "intro.guard-b").x;
    m.undo();
    return [moved, state(m) === before];
});
then("", () => write(FOLDER + "/limit", "1"));
failure("timeout", "门T");
then("", () => File.remove(FOLDER + "/limit"));
then("", () => { kept = starts(); });
failure("chat", "闲聊");
then("chat_turns", () => [starts() - kept]);
failure("other_number", "旧编号");
then("", () => write(FOLDER + "/agent-cmd", "no-such-program -p"));
failure("no_program", "");
then("", () => { File.remove(FOLDER + "/agent-cmd"); program = read(z.path("tools/level/assistant.py")); });
then("", () => write(z.path("tools/level/assistant.py"), "not a Python file !\n"));
failure("broken", "");
then("", () => write(z.path("tools/level/assistant.py"), program));

// --- files ---
then("", () => { click("只写成文件，不启动 AI"); kept = starts(); });
then("", () => {});
then("files_sharing", () => words(ASK).filter(t => t.startsWith("请求只写成文件") || t.startsWith("点按钮")));
then("", () => click("提出两案"));
answered();
var number;
const reply = id => {
    const answer = { schema_version: 1, request_id: id, explanation: "从文件来", plans: [{ title: "文件方案", expected: "e",
        untested: "", groups: [{ id: "g", reason: "r", ops: [{ op: "move", id: "intro.guard-a", before: [168, 144], after: [176, 144] }] }] }] };
    write(FOLDER + "/reply.txt", JSON.stringify(answer));
    return FOLDER + "/reply.txt";
};
const load = (name, id) => {
    then("", () => h.load(reply(id)));
    answered();
    then(name, failed);
};
then("written", () => {
    const prompt = h.last().result.prompt;
    number = h.last().result.request_id;
    return Object.assign(failed(), { started: starts() - kept, prompt: File.exists(prompt), shown: words(ASK).indexOf(prompt) >= 0 });
});
load("unknown_number", "20200101-000000-000");
load("not_a_number", "abc");
engine();
then("", () => h.load(reply(number)));
then("loading", () => ({ load: enabled("载入回复…"), running: h.running() }));
answered();
reviewed();
then("loaded", () => ({ status: h.status(), titles: h.last().result.plans.map(p => p.title), shown: opening() !== shownPlans,
    same: content(m) === JSON.parse(before)[5] && !m.modified, started: starts() - kept }));
// A reply to an earlier request is only opened if the person says so.
then("", () => { h.show(); click("提出两案"); });
answered();
then("", () => { asks.splice(0); answer = false; h.load(reply(number)); });
answered();
then("older_refused", () => ({ asked: asks.length, status: h.status(), newest: h.last().result.request_id === number }));
then("", () => { answer = true; h.load(reply(number)); });
answered();
reviewed();
then("older_opened", () => ({ asked: asks.length, newest: h.last().result.request_id === number }));
gone();
"""

RETRYING = r"""
var m, before, first, second, played;
const idleGame = () => idle();
const request = () => JSON.parse(read(h.last().result.folder + "/ask.json"));
const retry = name => {
    quick();
    then("", () => h.show());
    then("", () => { before = unchanged(m); click("按失败帧再调"); });
    answered();
    reviewed();
    then(name, () => ({ status: h.status(), ask: request(), prompt: read(h.last().result.folder + "/prompt.md"),
        record: p.last().result.record, digest: p.last().result.digest, same: unchanged(m) === before, first: first, second: second }));
    engine();
};
then("", () => { m = demo(); select(m, "intro.guard-a"); h.show(); });
then("", () => click("提出两案"));
answered();
reviewed();
then("", () => { first = h.last().result.request_id; keys("walk"); p.start(m); });
idleGame();
retry("after_original");
engine();
then("", () => v.compare());  // the one by itself had no engine
reviewed();
// Another map was not played.
then("", () => { tiled.activeAsset = demo(); h.show(); click("按失败帧再调"); });
then("", () => {});
then("not_played_here", () => [h.status(), h.running()]);
then("", () => { tiled.close(tiled.activeAsset); tiled.activeAsset = m; });
// The map is no longer the one that was played.
then("", () => { h.show(); move(m, "intro.guard-b", 420); });
then("", () => { before = unchanged(m); click("按失败帧再调"); });
answered();
then("other_level", () => ({ status: h.status(), same: unchanged(m) === before }));
then("", () => m.undo());
// Plan A of the newest answer, with one group of two.
then("", () => { second = h.last().result.request_id; tiled.trigger("Zero5Review"); });
then("", () => {});
then("", () => click("extra", PLANS));
reviewed();
then("", () => { tiled.activeAsset = m; click("试玩方案 A", PLANS); });
idleGame();
// A newer answer with other plans does not change what was tried.
quick();
then("", () => h.show());
then("", () => { h.want("另"); click("提出两案"); });
answered();
reviewed();
engine();
then("newer", () => ({ third: h.last().result.request_id }));
retry("after_plan");
// In another room neither the plans nor the playtest of one have a say.
then("", () => {
    const b = a.addRoom(m, newRoom("b"));
    h.show();
    m.selectedObjects = [];
    m.currentLayer = z.layer(b, "objects");
});
quick();
then("", () => click("按失败帧再调"));
answered();
then("other_room", () => {
    const folder = File.directoryEntries(z.path("build/ai"), File.Dirs | File.NoDotAndDotDot, File.Name).sort().slice(-1)[0];
    return JSON.parse(read(z.path("build/ai/" + folder + "/ask.json")));
});
gone();
"""


class Fixed:
    """ZERO5_AGENT is the fixed program above."""

    def not_opened(self, *names):
        for name in names:
            record = dict(self.record(name))
            self.assertIn("没有自动打开，点「比较方案」查看", record.pop("status"), name)
            line, assistant = record.pop("line"), record.pop("assistant")
            if name not in ("busy_comparing", "adopting"):
                self.assertTrue(line or assistant, "%s: the answer is not told anywhere" % name)
            else:
                record["comparing"] = not record["comparing"]
            self.assertEqual(record, {"kept": True, "content": True, "active": True, "newest": True, "comparing": False}, name)

    def left_alone(self, name, *parts):
        record = self.record(name)
        self.assertEqual((record["same"], record["running"], record["buttons"], record["label"], record["plans"]),
                         (True, False, [True] * 4, True, True), name)
        for part in parts:
            self.assertIn(part, record["status"], name)
        return record

    @classmethod
    def replaced(cls):
        super().replaced()
        (cls.folder / "agent.py").write_text(AI % str(cls.folder), encoding="utf-8")
        cls.make_program("python", PYTHON.format(shlex.quote(str(cls.folder)), shlex.quote(sys.executable)))
        os.environ["ZERO5_AGENT"] = json.dumps([sys.executable, str(cls.folder / "agent.py")])
        os.environ["ZERO5_PYTHON"] = str(cls.folder / "python")
        return {}


class Describe(Playing, unittest.TestCase):
    """What is sent, and what is told before that. There is no ZERO5_AGENT."""
    script = COMMON + DESCRIBE
    game = False

    @classmethod
    def replaced(cls):
        os.environ.pop("ZERO5_AGENT", None)
        return {}

    def test_selected_guards(self):
        record = self.record("nothing")
        self.assertEqual(record["found"], {"schema_version": 1, "selection_id": "intro", "room": "intro", "objects": [],
                                           "operations": ["move", "set", "add", "remove"]})
        for part in ("房间「起步场」", "没有选中守卫，只能新增", "范围是整个房间"):
            self.assertIn(part, record["text"])
        self.assertEqual((record["panel"], record["tool"]), (record["text"], ""))
        record = self.record("guard")
        self.assertEqual((record["found"]["objects"], record["panel"], record["dialogs"]), (["intro.guard-a"], record["text"], 1))
        self.assertIn("可以改动 守卫 A。", record["text"])
        record = self.record("two")
        self.assertEqual(record["found"]["objects"], ["intro.guard-a", "intro.guard-b"])
        self.assertIn("守卫 A、守卫 B", record["text"])

    def test_pads_spawns_and_exits_are_not_sent_as_changeable(self):
        record = self.record("others")
        self.assertEqual(record["found"]["objects"], [])
        self.assertIn("没有选中守卫", record["text"])
        self.assertEqual(self.record("mixed")["found"]["objects"], ["intro.guard-b"])

    def test_marked_area_in_room_coordinates(self):
        record = self.record("area")
        self.assertNotIn(0, record["offset"], "the room has to be away from the origin")
        self.assertEqual(record["inside"]["found"]["area"], [32, 48, 80, 64])
        self.assertIn("框选的 80 × 64 px，左上角在 (32, 48)", record["inside"]["text"])
        self.assertEqual((record["over_left"], record["over_right"], record["cleared"]), ([0, 0, 48, 48], [448, 128, 32, 32], None))
        for name in ("outside", "beside"):
            self.assertIn("框选的区域不在这个房间里", record[name], name)
        # 32, 16 of the layer against 96, 64 of the room: cell (6, 6) is (32, 48) in the room
        self.assertEqual(record["loose"], [32, 48, 80, 64])

    def test_guards_outside_the_area_are_named_as_fixed(self):
        record = self.record("area")
        text = record["one_out"]["text"]
        self.assertIn("可以改动 守卫 A，守卫 B 在框外，不能改动", text)
        text = record["all_out"]["text"]
        self.assertIn("只能新增，守卫 A、守卫 B 在框外，不能改动", text)
        self.assertNotIn("可以改动", text)

    def test_second_room(self):
        record = self.record("second_room")
        self.assertIn("一次只能问一个房间", record["both"])
        self.assertEqual((record["one"]["room"], record["one"]["selection_id"], record["one"]["objects"][0][:2], record["one"]["area"]),
                         ("b", "b", "b.", [16, 32, 48, 64]))
        self.assertEqual(record["from_other"], [32, 48, 80, 64])
        self.assertEqual(record["cut"], [0, 32, 32, 48])
        self.assertEqual((record["layer"]["room"], record["layer"]["objects"]), ("b", []))
        self.assertIn("先选中守卫", self.record("no_room"))

    def test_names_are_told_as_they_are(self):
        label, = self.record("names")
        for part in ("房间「＜i>场＆」", "＜b>怪 ＆ 一"):
            self.assertIn(part, label)
        self.assertNotIn("<", label)

    def test_boxes_and_goal(self):
        record = self.record("chosen")
        self.assertEqual((record["operations"], record["goal"]), (["move", "set"], "别马上挨打"))
        record = self.record("all_again")
        self.assertEqual((record["operations"], "goal" in record), (["move", "set", "add", "remove"], False))
        self.assertEqual(self.record("nothing_allowed"), ["至少允许一种改动", False])

    def test_without_an_agent_the_request_is_only_written(self):
        sharing, texts = self.record("unset")
        self.assertTrue(sharing.startswith("请求只写成文件，由你交给 AI"), sharing)
        self.assertIn(sharing, texts)
        for part in ("选中的守卫", "周边一屏内的对象和地形", "检查结果", "前 1 秒的按键", "没有文件位置、素材、截图、存档和其他房间的内容"):
            self.assertIn(part, sharing)
        record = self.record("written")
        for part in ("请求写好了", "载入回复"):
            self.assertIn(part, record["status"])
        self.assertEqual((record["shown"], record["same"], record["compare"], record["reviews"], record["started"]),
                         (True, True, False, 0, 0))
        self.assertNotIn("reply.txt", record["files"])
        self.assertIn("prompt.md", record["files"])

    def test_the_program_that_gets_the_request_is_named(self):
        plain, quoted, listed, blank = self.record("programs")
        self.assertTrue(plain.startswith("点按钮就会发给 my-ai："), plain)
        self.assertTrue(quoted.startswith("点按钮就会发给 ai："), quoted)
        self.assertTrue(listed.startswith("点按钮就会发给 <b>ai："), listed)
        self.assertTrue(blank.startswith("请求只写成文件"), blank)

    def test_the_script_of_a_shell_is_named_and_no_variable(self):
        wanted = ["python3 agent.py", "bash ai.sh", "claude", "env claude", "claude", "env claude"]
        for text, name in zip(self.record("scripts"), wanted, strict=True):
            self.assertTrue(text.startswith("点按钮就会发给 %s：" % name), text)
            for hidden in ("secret", "KEY", "TOKEN", "a b"):
                self.assertNotIn(hidden, text)

    def test_no_map(self):
        self.assertEqual(self.record("no_map"), {"text": "thrown: 先打开一张地图", "status": "先打开一张地图",
                                                 "panel": "先打开一张地图", "running": False})


class Ask(Fixed, Checking, unittest.TestCase):
    """One click, and the two panels."""
    script = COMMON + ASKING

    def test_retry_needs_a_playtest(self):
        self.assertFalse(self.record("no_playtest")["running"])
        sharing, = self.record("no_playtest")["sharing"]
        self.assertTrue(sharing.startswith("点按钮就会发给 %s agent.py：" % Path(sys.executable).name), sharing)
        record = self.record("no_playtest_told")
        self.assertEqual((record["label"], record["started"], record["same"]), (True, 0, True))
        self.assertIn("先试玩一次", record["status"])

    def test_one_click_sends_and_the_plans_open_by_themselves(self):
        self.assertEqual(self.record("sent"), {"running": True, "review": 0, "same": True})
        self.assertEqual(self.record("waiting"), {"buttons": [False] * 4, "cancel": True, "clock": 1})
        record = self.record("answered")
        self.assertEqual((record["status"].split("\n")[0], record["same"], record["shown"], record["results"]),
                         ("收到 2 个方案", True, 0, [True, True]), record["why"])
        self.assertEqual(record["ask"]["ask"], "plans")
        self.assertEqual(sorted(record["ask"]), ["ask", "schema_version", "selection"])
        self.assertEqual((record["ask"]["selection"]["operations"], record["ask"]["selection"]["goal"]),
                         (["move", "set", "add"], "别马上挨打"))
        words = "\n".join(record["texts"])
        self.assertNotIn("下面是按全部改动说的", words)  # all are ticked
        self.assertEqual(self.record("unticked_words"), [True, True])
        for part in ("退一步 ＜b>＆", "预计　晚一点碰到", "待试玩　手感", "理由：往右一点"):
            self.assertIn(part, words)
        self.assertEqual(self.record("history"), {"undone": [432, False], "redone": True}, "the undo stack was touched")

    def test_the_tool_that_draws_the_marks_is_in_hand(self):
        marking, layer, chosen = self.record("marking")
        self.assertNotEqual(marking, "摆放和移动对象")
        self.assertEqual(chosen, 1)
        self.assertEqual(self.record("in_hand"), ["摆放和移动对象"])

    def test_panels_take_turns(self):
        record = self.record("answered")
        self.assertEqual([record[key] for key in ("assistant", "review", "check", "play")], [0, 1, 1, 1])
        record = self.record("swapped")
        self.assertEqual([record[key] for key in ("assistant", "review", "check", "play")], [1, 0, 1, 1])
        self.assertEqual((record["at"], record["goal"], record["explanation"]), ([57, 71], "别马上挨打", True))
        self.assertEqual(record["boxes"], [True, True, True, False])
        self.assertEqual([record[key] for key in ("places", "shares", "cancel", "old")], [True, True, False, False])

    def test_the_controls_are_there_before_any_answer(self):
        self.assertEqual(self.record("empty"), {"cancel": False, "compare": False, "text": ["别马上挨打", ""], "old": False})
        self.assertEqual(self.record("menu_back"), {"assistant": 0, "wanted": ["delay"], "box": False})

    def test_ticks_stay_when_the_plans_are_looked_at_again(self):
        self.assertEqual(self.record("button_back"), {"assistant": 0, "wanted": ["delay"], "box": False})

    def test_explanation_only(self):
        record = self.record("explained")
        self.assertEqual(record.pop("status").split("\n")[0], "收到说明")
        self.assertEqual(record, {"explanation": True, "notes": True, "places": True, "compare": False,
                                                    "plans": True, "comparing": False, "same": True})



class Wait(Fixed, Checking, unittest.TestCase):
    """Late answers."""
    script = COMMON + LATE + WAITING

    def test_editing_while_waiting(self):
        self.assertEqual(self.record("editing"), {"moved": 420, "back": True, "running": True, "goal": "门W 改了要求"})

    def test_a_late_answer_does_not_open_over_other_work(self):
        self.not_opened("edited", "selected", "other_plans", "other_map")
        self.assertTrue(self.record("other_plans")["line"])
        for name in ("edited", "other_plans"):
            record = self.record(name + "_compared")
            self.assertEqual((record["plans"], record["of_newest"], record["content"]), (["A", "B"], True, True), name)
        # the plans were made for the map before the change, which the person still has
        self.assertEqual(self.record("edited_compared")["ok"], [False, False])


class Busy(Fixed, Checking, unittest.TestCase):
    """Late answers after what is asked was changed, or while a plan is being tried."""
    script = COMMON + LATE + BUSY

    def test_a_late_answer_does_not_open_over_other_work(self):
        self.not_opened("other_goal", "other_boxes", "other_area", "other_ticks", "comparing", "busy_comparing",
                        "adopting", "other_room")


class Stop(Fixed, Checking, unittest.TestCase):
    """What stops a request, and what tells that an answer came."""
    script = COMMON + STOPPING

    def test_a_panel_closed_while_waiting_opens_with_the_answer(self):
        self.assertEqual(self.record("reshown"), {"assistant": 1, "explanation": True})
        self.assertEqual(self.record("line"), {"assistant": 0, "review": 1, "line": 1})

    def test_only_the_newest_request_counts(self):
        record = self.record("twice")
        self.assertEqual((record["newest"], record["running"], record["status"].split("\n")[0]), (True, False, "收到 2 个方案"))

    def test_the_answer_from_before_is_marked(self):
        self.assertEqual(self.record("new_request"), {"old": True, "cancel": True})
        self.assertTrue(self.record("cancelled")["old"])

    def test_cancel(self):
        self.left_alone("cancelled", "已取消，地图没有改动")
        record = self.left_alone("cancelled_later", "已取消，地图没有改动")
        self.assertEqual((record["cancel"], record["processes"]), (False, 0))

    def test_closing_the_map_stops_the_request(self):
        self.assertEqual(self.record("closed_running"), {"running": False})
        self.assertEqual(self.record("closed_later"), {"running": False, "plans": True, "buttons": [True] * 4, "processes": 0})
        self.assertEqual(self.record("told"), ["收到说明"])
        self.assertEqual(self.record("answer_gone"), {"last": None, "compare": False, "status": "", "text": []})


class Fail(Fixed, Checking, unittest.TestCase):
    """What goes wrong, and requests and replies as files."""
    script = COMMON + FAILING

    def test_failures_leave_the_map(self):
        self.left_alone("offline", "没有得到回答。AI 命令出错，代码 1：\"no <b>network</b> & down\"")
        self.assertEqual(self.record("by_hand"), [420, True])
        self.assertEqual(self.record("after_failure"), [True, True])
        self.left_alone("timeout", "AI 超过 1 秒没有回复，已停止")
        self.left_alone("chat", "回复里没有约定的 JSON")
        self.assertEqual(self.record("chat_turns"), [2])
        self.left_alone("other_number", "这是对另一次请求 \"20200101-000000-000\" 的回复")
        self.left_alone("no_program", "没有找到 ZERO5_AGENT 指明的 no-such-program")
        self.left_alone("broken", "AI 助手程序没有正常运行", "SyntaxError")

    def test_files(self):
        sharing, = self.record("files_sharing")
        self.assertTrue(sharing.startswith("请求只写成文件"), sharing)
        record = self.left_alone("written", "请求写好了", "载入回复")
        self.assertEqual((record["started"], record["prompt"], record["shown"]), (0, True, True))
        self.left_alone("unknown_number", "没有找到这份回复对应的请求")
        self.left_alone("not_a_number", "不是请求编号")
        self.assertEqual(self.record("loading"), {"load": False, "running": True})
        record = self.record("loaded")
        self.assertEqual(record.pop("status").split("\n")[0], "收到 1 个方案")
        self.assertEqual(record, {"titles": ["文件方案"], "shown": True, "same": True, "started": 0})

    def test_a_reply_to_an_earlier_request_needs_a_yes(self):
        record = self.record("older_refused")
        self.assertEqual((record["asked"], record["status"], record["newest"]), (1, "没有打开，地图没有改动", False))
        self.assertEqual(self.record("older_opened"), {"asked": 2, "newest": True})


class Retry(Fixed, Checking, unittest.TestCase):
    """Asking again after playtests of the map and of a plan."""
    script = COMMON + RETRYING

    def test_after_playing_the_original(self):
        record = self.record("after_original")
        ask = record["ask"]
        self.assertEqual((ask["ask"], ask["record"], ask["previous"], "tried" in ask),
                         ("retry", record["record"], record["first"], False))
        self.assertIn('"playtest"', record["prompt"])
        self.assertIn('"previous"', record["prompt"])
        self.assertEqual((record["status"].split("\n")[0], record["same"]), ("收到 2 个方案", True))

    def test_a_playtest_of_another_map_does_not_count(self):
        self.assertEqual(self.record("not_played_here"), ["先试玩一次，再按失败的地方调整", False])

    def test_after_playing_a_plan(self):
        record = self.record("after_plan")
        ask = record["ask"]
        self.assertNotEqual(self.record("newer")["third"], record["second"])
        self.assertEqual(ask["tried"], {"plan": "A", "groups": ["delay"], "digest": record["digest"]})
        self.assertEqual((ask["record"], ask["previous"]), (record["record"], record["second"]))
        self.assertIn("上次方案 A 的 delay 改过的地图", record["prompt"])
        self.assertEqual((record["status"].split("\n")[0], record["same"]), ("收到 2 个方案", True))
        self.assertIn("试的是上次方案 A 的 delay", record["status"])

    def test_another_room_gets_nothing_of_the_old_plans(self):
        ask = self.record("other_room")
        self.assertEqual((ask["selection"]["room"], "previous" in ask, "tried" in ask), ("b", False, False))

    def test_playtest_of_another_map(self):
        record = self.record("other_level")
        self.assertIn("这次试玩的不是现在的地图", record["status"])
        self.assertTrue(record["same"])


if __name__ == "__main__":
    unittest.main()
