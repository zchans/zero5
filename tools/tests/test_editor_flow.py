"""The whole first version of the level editor in one go (task ED10), inside Tiled.

A person builds a level from nothing, asks an AI, compares with the same keys, adjusts by
hand, asks again after being hit, takes a part of a plan, reopens, exports and clears it.
A second editor tries what must not get into the map. The harness is that of
test_tiled_assistant.py: the editor, tools/level and the engine are real; the AI is a small
program whose replies are chosen by the goal and computed from what it was sent."""
import json
import os
import shlex
import shutil
import subprocess
import sys
import time
import types
from pathlib import Path
import unittest
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import test_tiled_author  # noqa: E402
from test_tiled_assistant import COMMON, Fixed  # noqa: E402
from test_tiled_play import ENGINE, ROOT, Playing  # noqa: E402

AI = r'''import json, os, re, sys, time
FOLDER = %r
prompt = sys.stdin.read()
number = re.search(r'"request_id": "([^"]*)"', prompt)[1]
told = json.loads(re.search(r"# 说明\n\n```json\n(.*?)\n```", prompt, re.S)[1])
goal = told["goal"]
count = len([name for name in os.listdir(FOLDER) if name.startswith("seen-")])
with open("%%s/seen-%%02d" %% (FOLDER, count), "w") as file:
    json.dump({"prompt": prompt, "cwd": os.listdir("."), "argv": sys.argv[1:], "number": number}, file)
if goal.startswith("等"):
    time.sleep(60)
if "出错" in goal:
    sys.exit("network is down")
if "闲聊" in goal:
    print("我觉得守卫挺好的")
    sys.exit()
known = {item["id"]: item for item in told["objects"] + told["nearby"]["objects"]}
def move(name, x, y=144, **more):
    return dict({"op": "move", "id": name, "before": known[name]["at"], "after": [x, y]}, **more)
def setting(name, field, after):
    return {"op": "set", "id": name, "field": field, "before": known[name]["properties"][field], "after": after}
def group(name, *ops):
    return {"id": name, "reason": "理由 " + name, "ops": list(ops)}
def plan(title, *groups):
    return {"title": title, "expected": "晚一点碰到", "untested": "手感", "groups": list(groups)}
one, two = "hall.guard-1", "hall.guard-2"
x = known[one]["at"][0]
if "界外" in goal:
    plans = [plan("动别人", group("other", move(two, 384))), plan("动出口", group("exit", move("hall.exit-1", 440)))]
elif "出框" in goal:
    plans = [plan("出框", group("far", move(one, 40))), plan("带脚本", group("script", move(one, 208, script="res://evil.gd")))]
elif "超员" in goal:
    third = {"op": "add", "id": "hall.guard-9", "kind": "guard", "at": [264, 144]}
    plans = [plan("加人", group("crowd", third)), plan("上高台", group("high", move(one, 296, 80)))]
elif "重叠" in goal:
    plans = [plan("凑一起", group("stack", move(two, x + 8)))]
elif "锁定" in goal:
    plans = [plan("动锁定", group("held", move(one, 208))), plan("改地形", group("dig", {"op": "paint", "id": "hall.terrain"}))]
else:
    step = 24 if "playtest" in told else 16
    plans = [plan("退一步", group("delay", move(one, x + step)), group("calm", setting(one, "patrol", 8)),
                  group("late", setting(two, "cooldown", 120))), plan("退半步", group("half", move(one, x + step // 2)))]
reply = {"schema_version": 1, "request_id": "20200101-000000-000" if "抄错" in goal else number,
         "explanation": "结论：守卫太近", "plans": plans}
print(json.dumps(reply, ensure_ascii=False, indent=1))
'''

# The engine takes hand-written keys unless it is given a record to replay. Then those keys
# must reach the game untouched, and what was played is kept before compare.py removes it.
ENGINE_SH = """for word in "$@"; do case "$word" in
  --session=*) session=${{word#--session=}} ;;
  --replay=*) {engine} --headless --fixed-fps 60 "$@"; code=$?
    cp "$session/record.jsonl" {kept}/"${{session##*/}}.$$.jsonl"; exit $code ;;
esac; done
read -r keys < {control}
[ "$keys" = exit ] && exit 3
exec {engine} --headless --fixed-fps 60 "$@" --replay="$keys"
"""

# A level of two screens, made with the buttons and the canvas tool of the panel.
BUILD = r"""
var m;
const PANEL = "Zero5 关卡面板";
Dialog.SameWidgetRows = RealDialog.SameWidgetRows;  // the panel of the levels needs it, COMMON does not set it
const G1 = "hall.guard-1", G2 = "hall.guard-2", CTRL_KEY = 67108864;
const disk = () => read(m.fileName);
const full = () => JSON.parse(save(m, "full.tmp.tmj"));
const press1 = (x, y, mods) => { a.tool.mouseMoved(x, y, mods || 0); a.tool.mousePressed(1, x, y, mods || 0); };
const tap = (x, y, mods) => { press1(x, y, mods); a.tool.mouseReleased(); };
const paintRow = (from, to, row) => {
    press1(from * 16 + 8, row * 16 + 8);
    a.tool.mouseMoved(to * 16 + 8, row * 16 + 8, 0);
    a.tool.mouseReleased();
};
// Says which button is missing, which a bare hit() does not.
const hit = (name, title) => {
    if (!made(title || ASK, name)) throw new Error("no button " + name + " among " + words(title || ASK).join(" | "));
    click(name, title);
};
const onPanel = (button, fn) => { then("", () => hit(button, PANEL)); then("", fn); then("", () => {}); };
const build = () => {
    // Tiled only logs a file of the extension that does not load, and goes on without it.
    then("", () => {
        const lost = ["author", "assistant", "review", "play", "diagnostics", "apply"].filter(part => !z[part]);
        if (lost.length) throw new Error("did not load: " + lost.join(", "));
        tiled.trigger("Zero5Panel");
    });
    then("", () => {
        m = a.newLevel({ level: "e2e", title: "端到端试验场", id: "hall", name: "长厅", width: 480, height: 160 });
    });
    then("", () => {});
    then("blank", () => [FileInfo.fileName(m.fileName), ids(m), list(room(m)),
        z.layer(room(m), "terrain").region().boundingRect.width, [room(m).offset.x, room(m).offset.y]]);
    onPanel("画实心地面", () => { paintRow(0, 29, 9); paintRow(17, 19, 5); a.setMode(""); });
    onPanel("单向踏板", () => tap(112, 104));
    onPanel("出生点", () => tap(24, 130));
    onPanel("守卫", () => tap(192, 130));
    onPanel("守卫", () => tap(392, 130));
    onPanel("出口", () => tap(456, 130));
    then("", () => hit("地形", PANEL));
    then("", () => {});
    then("", () => hit("连接", PANEL));
    then("", () => {});
    then("", () => tiled.trigger("Zero5Check"));
    until("checked", () => !z.diagnostics.running(), 400);
    then("", () => hit("保存", PANEL));
    then("built", () => {
        const where = id => at(obj(m, id));
        return { objects: z.objects(room(m)).map(o => z.fullId(o) + " " + at(o).join()).sort(), modified: m.modified,
            locked: room(m).layers.map(l => l.locked), findings: z.diagnostics.last().entries.map(e => e.level),
            saved: disk().indexOf("guard-2") > 0 };
    });
};
// Guards by clicking with Ctrl, and a frame of tiles with the selection tool of Tiled.
const choose = (both) => {
    m.selectedObjects = [];
    a.setMode("");
    tap(obj(m, G1).x, 130, CTRL_KEY);
    if (both) tap(obj(m, G2).x, 130, CTRL_KEY);
    m.currentLayer = z.layer(room(m), "terrain");
    const marked = m.selectedArea.boundingRect;  // setting it is a step of Tiled's own, so only once
    if (marked.width !== 22) m.selectedArea.set(Qt.rect(6, 4, 22, 6));
};
const asking = (goal, button) => {
    then("", () => { h.show(); });
    then("", () => { wish().plainText = goal; });
    then("", () => hit(button || "提出两案"));
    answered();
    reviewed();
    then("", () => {});
};
const view = name => hit(made(PLANS, name) ? name : "▶ " + name, PLANS);
const tells = part => words(PLANS).filter(line => line.indexOf(part) >= 0).join("\n");
const offered = name => !!made(PLANS, name) && made(PLANS, name).enabled;
"""

MAIN = r"""
var first, preAdopt, adopted, savedText;
build();
// --- ask ---------------------------------------------------------------------------
then("", () => { choose(true); h.show(); });
then("chosen", () => [ids(m).sort(), h.selection(m).area, words(ASK)[0]]);
then("", () => { first = { content: content(m), disk: disk(), modified: m.modified }; });
asking("让我落地别马上挨打");
then("asked", () => ({ status: h.status(), review: opened(PLANS).length, ok: v.last().result.plans.map(p => p.ok),
    why: v.last().result.plans.map(p => p.text), same: content(m) === first.content && disk() === first.disk,
    modified: m.modified === first.modified, request: h.last().result.request_id }));
// --- compare: switching shows, and changes nothing ---------------------------------
const seen = [];
for (const name of ["原稿", "方案 A", "方案 B", "原稿"]) {
    then("", () => view(name));
    then("", () => {});
    then("", () => seen.push({ shown: v.shown(), marks: JSON.stringify(z.marks(m, room(m))),
        same: content(m) === first.content && disk() === first.disk && m.modified === first.modified }));
}
then("views", () => seen);
// --- the same keys on all three -----------------------------------------------------
const kept = () => File.directoryEntries(FOLDER + "/kept", File.Files, File.Name);
var human, before;
then("", () => { keys("walk"); select(m, "hall.player-start-1"); p.start(m); });
idle();
then("", () => { human = p.last().result.record; before = []; });
for (const round of ["once", "twice"]) {
    then("", () => tiled.trigger("Zero5Review"));
    then("", () => {});
    then("", () => view("原稿"));
    then("", () => {});
    then("", () => { before = kept(); hit("用上次试玩的按键对照", PLANS); });
    reviewed();
    then(round, () => {
        const played = v.last().result;
        return { human: human, records: kept().filter(n => before.indexOf(n) < 0).map(n => FOLDER + "/kept/" + n),
            text: [played.played.text].concat(played.plans.map(p => p.played.text)), same: content(m) === first.content };
    });
}
// --- a touch by hand: old plans are void, and a new one is asked for with the hits ----
then("", () => { select(m, G1); a.nudge(m, 3, 0); });
then("", () => {});
then("", () => tiled.trigger("Zero5Review"));
then("", () => {});
then("", () => view("方案 A"));
then("", () => {});
var tweaked;
then("", () => { tweaked = content(m); });
then("outdated", () => ({ accept: offered("采纳方案 A"), at: at(obj(m, G1)), state: v.state() }));
then("", () => v.adopt(0));
reviewed();
then("outdated_forced", () => ({ status: v.status(), same: content(m) === tweaked }));
then("", () => { keys("walk"); select(m, "hall.player-start-1"); p.start(m); });
idle();
then("", () => { choose(true); });
asking("还是撞上了，别让我撞上", "按失败帧再调");
then("retried", () => {
    const folder = h.last().result.folder;
    return { status: h.status(), ask: JSON.parse(read(folder + "/ask.json")), record: p.last().result.record,
        hits: p.last().result.hits.map(x => x.by), moment: p.last().moments[0].text,
        names: [...new Set(p.last().result.hits.map(x => x.name))], same: content(m) === tweaked,
        ok: v.last().result.plans.map(p => p.ok), why: v.last().result.plans.map(p => p.text) };
});
// --- take a part of a plan ------------------------------------------------------------
then("", () => view("方案 A"));
then("", () => {});
then("", () => hit("守卫 1　calm", PLANS));  // whom it changes stands before the group
reviewed();
then("ticked", () => ({ wanted: v.wanted(0), same: content(m) === tweaked, accept: offered("采纳方案 A") }));
then("", () => { preAdopt = { json: full(), content: content(m) }; hit("采纳方案 A", PLANS); });
reviewed();
then("adopted", () => {
    adopted = content(m);
    return { status: tells("已采纳"), before: preAdopt.json, after: full(), modified: m.modified };
});
then("undone", () => {
    m.undo();
    const one = { content: content(m) === preAdopt.content, json: JSON.stringify(full()) === JSON.stringify(preAdopt.json) };
    return one;
});
then("", () => {});
then("", () => view("方案 A"));
then("", () => {});
until("noticed", () => offered("采纳方案 A"));
then("", () => hit("采纳方案 A", PLANS));
reviewed();
then("again", () => ({ same: content(m) === adopted, status: tells("已采纳") }));
// --- save, close, open again, save again ----------------------------------------------
var path;
then("", () => { tiled.activeAsset = m; tiled.trigger("Save"); });
then("", () => { path = m.fileName; savedText = disk(); tiled.close(m); });
then("", () => {});
then("", () => { m = tiled.open(path); });
then("", () => {});
then("reopened", () => {
    const same = content(m) === adopted, clean = !m.modified;
    const failed = tiled.mapFormat("json").write(m, path);
    return { same: same, clean: clean, failed: failed || "", bytes: read(path) === savedText,
        undo: (m.undo(), content(m) === adopted) };
});
"""

REFUSALS = r"""
var mark;
build();
// A step by hand that the undo stack must still have on top after every refusal.
then("", () => { select(m, G1); a.nudge(m, 1, 0); });
then("", () => {});
const sealed = () => {
    const found = { content: content(m), modified: m.modified, disk: disk() };
    m.undo();
    found.undone = content(m);
    m.redo();
    return found;
};
const intact = () => {
    const now = sealed();
    return { content: now.content === mark.content, modified: now.modified === mark.modified, disk: now.disk === mark.disk,
        undo: now.undone === mark.undone && now.undone !== now.content };
};
var way = 1;
const seal = () => then("", () => {
    const picked = m.selectedObjects;
    select(m, G2);
    a.nudge(m, way = -way, 0);  // the step that has to stay on top
    m.selectedObjects = picked;
    mark = sealed();
});
// Both plans of one reply: what the panel says, whether it offers them, and a forced try.
const rejected = (name, goal, prepare, restore, both) => {
    then("", () => { if (prepare) prepare(); });
    then("", () => {});
    then("", () => choose(both));
    seal();
    asking(goal);
    for (const [index, label] of [[0, "A"], [1, "B"]]) {
        then("", () => view("方案 " + label));
        then("", () => {});
        then(name + label, () => ({ said: words(PLANS).join("\n"), accept: offered("采纳方案 " + label),
            ok: v.last().result.plans[index].ok }));
        then("", () => v.adopt(index));
        reviewed();
        then(name + label + "_forced", () => ({ status: v.status(), intact: intact() }));
    }
    then("", () => { if (restore) restore(); });
};
rejected("outside", "界外", null, null, false);
rejected("frame", "出框", null, null, true);
rejected("rules", "超员", null, null, true);
const lockObjects = on => { z.layer(room(m), "objects").locked = on; };
rejected("locked", "锁定", () => lockObjects(true), () => lockObjects(false), true);

// --- replies that never become plans --------------------------------------------------
const noPlan = (name, goal) => {
    then("", () => { choose(true); quick(); });
    seal();
    then("", () => { h.show(); });
    then("", () => { wish().plainText = goal; });
    then("", () => hit("提出两案"));
    answered();
    then(name, () => ({ status: h.status(), said: words(ASK).indexOf(z.plain(h.status())) >= 0, intact: intact() }));
};
then("", () => { v.discard(); });
noPlan("chat", "闲聊");
noPlan("number", "抄错");
noPlan("broken", "出错");
then("", () => write(FOLDER + "/limit", "1"));
noPlan("slow", "等超时");
then("", () => File.remove(FOLDER + "/limit"));
const received = () => File.directoryEntries(FOLDER, File.Files, File.Name).filter(n => n.indexOf("seen-") === 0).length;
var begun;
then("", () => { choose(true); begun = received(); });
seal();
then("", () => { h.show(); });
then("", () => { wish().plainText = "等取消"; });
then("", () => hit("提出两案"));
until("the AI runs", () => received() > begun);
then("", () => hit("取消"));
gone();
then("cancelled", () => ({ status: h.status(), running: h.running(), review: v.opened(), intact: intact() }));
then("", () => engine());

// --- a plan that stacks the guards is allowed, but says so before it is taken -----------
then("", () => choose(true));
var plain;
then("", () => { plain = { content: content(m), disk: disk() }; });
asking("两名守卫重叠在一起");
then("", () => view("方案 A"));
then("", () => {});
then("stacked", () => ({ lines: words(PLANS), ok: v.last().result.plans.map(p => p.ok), accept: offered("采纳方案 A"),
    frames: z.marks(m, room(m)).filter(mark => mark[4] === 0xffa928).length,
    same: content(m) === plain.content && disk() === plain.disk }));

// --- good plans, but the map is another by then ----------------------------------------
then("", () => choose(true));
asking("好方案");
var old;
then("good", () => { old = h.last().result.folder; return v.last().result.plans.map(p => p.ok); });
// Changed by hand in the same turn as the button, before the panel has noticed.
then("", () => { view("方案 A"); });
then("", () => {});
then("", () => { select(m, G2); a.nudge(m, -2, 0); mark = sealed(); hit("采纳方案 A", PLANS); });
reviewed();
then("just_before", () => ({ status: v.status(), intact: intact() }));
// Changed while the plan is checked again.
then("", () => { select(m, G2); a.nudge(m, 2, 0); });
then("", () => {});
then("", () => { hit("重新比较", PLANS); });
reviewed();
then("", () => {});
then("", () => { hit("采纳方案 A", PLANS); select(m, G2); a.nudge(m, -4, 0); mark = sealed(); });
reviewed();
then("meanwhile", () => ({ status: v.status(), intact: intact() }));
// The files of an earlier request still carry its base_revision.
then("", () => v.load(m, [old + "/selection.json", old + "/plan-a.json"]));
reviewed();
then("", () => view("方案 A"));
then("", () => {});
then("revision", () => ({ said: words(PLANS).join("\n"), accept: offered("采纳方案 A"), intact: intact() }));

// --- no engine, then no Python: by hand all goes on ------------------------------------
const missing = (name, file) => {
    then("", () => { v.discard(); choose(true); File.move(FOLDER + "/" + file, FOLDER + "/" + file + ".off"); });
    seal();
    var said;
    then("", () => { told = []; tiled.activeAsset = m; select(m, "hall.player-start-1"); tiled.trigger("Zero5Play"); });
    idle();
    then("", () => { said = { play: told.concat(p.status(), ((p.last() || {}).moments || []).map(x => x.text)).join("\n") };
        told = []; tiled.trigger("Zero5Check"); });
    until("check", () => !z.diagnostics.running(), 400);
    then("", () => { said.check = told.concat(z.diagnostics.status(), ((z.diagnostics.last() || {}).entries || []).map(e => e.text)).join("\n"); choose(true); h.show(); });
    then("", () => hit("提出两案"));
    answered();
    reviewed();
    then(name, () => Object.assign(said, { ask: h.status() + (v.opened() ? "\n" + v.status() : ""), intact: intact() }));
    then(name + "_by_hand", () => {
        const before = content(m), was = disk();
        select(m, G2);
        a.nudge(m, 5, 0);  // not back to where the step before it took the guard from
        const moved = content(m);
        tiled.trigger("Save");
        const out = { moved: moved !== before, saved: disk() !== was && !m.modified };
        m.undo();
        out.undone = content(m) === before;
        tiled.trigger("Save");
        return out;
    });
    then("", () => File.move(FOLDER + "/" + file + ".off", FOLDER + "/" + file));
};
missing("no_engine", "engine.sh");
missing("no_python", "python");
"""


class Flow(Fixed, Playing):
    """One editor with the fixed AI above and an engine that keeps what it replays."""

    @classmethod
    def setUpClass(cls):
        # drive() gives an editor 30 s; a whole editing session takes longer.
        slower = types.SimpleNamespace(monotonic=lambda: time.monotonic() / 4, sleep=time.sleep)
        with mock.patch.object(test_tiled_author, "time", slower):
            super().setUpClass()

    @classmethod
    def replaced(cls):
        with mock.patch.dict(os.environ):  # Fixed writes its own; the outer patch gets ours below
            super().replaced()
        (cls.folder / "agent.py").write_text(AI % str(cls.folder), encoding="utf-8")
        (cls.folder / "kept").mkdir()
        cls.make_program("engine.sh", ENGINE_SH.format(engine=shlex.quote(ENGINE), kept=shlex.quote(str(cls.folder / "kept")),
                                                       control=shlex.quote(str(cls.folder / "keys.ctl"))))
        os.environ.update(ZERO5_AGENT=json.dumps([sys.executable, str(cls.folder / "agent.py")]),
                          ZERO5_PYTHON=str(cls.folder / "python"), USER="zzqauser", LOGNAME="zzqauser")
        return {}

    def test_the_level_is_built_from_nothing(self):
        self.assertEqual(self.record("blank"), ["e2e.tmj", [], [], 0, [0, 0]])
        record = self.record("built")
        self.assertEqual(record["objects"], [
            "hall.exit-1 456,144", "hall.guard-1 192,144", "hall.guard-2 392,144", "hall.pad-1 88,104",
            "hall.player-start-1 24,144"])
        self.assertEqual((record["locked"], record["modified"], record["saved"]), ([True, False, True], False, True))
        self.assertNotIn("fail", record["findings"])


def keys_of(path):
    """What was pressed on each tick, and the ticks themselves."""
    lines = [json.loads(line) for line in Path(path).read_text(encoding="utf-8").splitlines()]
    ticks = [line for line in lines if line["type"] == "tick"]
    return [[line.get(name) for name in ("held", "pressed", "released", "direction_edge")] for line in ticks], lines


def differences(before, after, where=""):
    """Every value that differs between two maps, with its path; lists of named things by name."""
    def keyed(node):
        if isinstance(node, list) and node and all(isinstance(item, dict) and "name" in item and "value" in item for item in node):
            return {item["name"]: item["value"] for item in node}
        return node
    before, after = keyed(before), keyed(after)
    if isinstance(before, dict) and isinstance(after, dict):
        return [found for key in sorted(before.keys() | after.keys())
                for found in differences(before.get(key), after.get(key), where + "/" + key)]
    if isinstance(before, list) and isinstance(after, list) and len(before) == len(after):
        return [found for index, pair in enumerate(zip(before, after))
                for found in differences(*pair, "%s/%d" % (where, index))]
    return [] if before == after else [(where, before, after)]


class MainLine(Flow, unittest.TestCase):
    """The five steps of tasks/EDITOR.md, in order."""
    script = COMMON + BUILD + r"""
var other;
const vault = () => {
    then("", () => {
        other = a.addRoom(m, { id: "vault", name: "秘藏室", width: 240, height: 160 });
        add(m, other, "guard", "keeper", 120, 144).name = "别屋看守";
    });
};
""" + MAIN.replace("build();\n", "build();\nvault();\nthen(\"\", () => hit(\"保存\", PANEL));\nthen(\"\", () => {});\n", 1)

    def seen(self):
        return [json.loads(path.read_text(encoding="utf-8")) for path in sorted(self.folder.glob("seen-*"))]

    def test_two_plans_from_what_is_selected(self):
        ids, area, told = self.record("chosen")
        self.assertEqual((ids, area), (["hall.guard-1", "hall.guard-2"], [96, 64, 352, 96]))
        self.assertIn("守卫 1、守卫 2", told)
        record = self.record("asked")
        self.assertEqual((record["ok"], record["review"], record["same"], record["modified"]), ([True, True], 1, True, True),
                         record["why"])
        self.assertTrue(record["status"].startswith("收到 2 个方案"), record["status"])
        first = self.seen()[0]
        self.assertEqual((first["number"], first["cwd"], first["argv"]), (record["request"], [], []))

    def test_only_the_permitted_things_are_sent(self):
        prompts = [entry["prompt"] for entry in self.seen()]
        self.assertEqual(len(prompts), 2)
        forbidden = [str(self.folder), str(self.repo), "/tmp", "/home", "/root", "\\\\", ".tmj", ".tsj", ".png", ".gd", ".tscn",
                     ".jsonl", "res://", "greybox", "build/", "assets", "zzqauser", "e2e", "端到端试验场",
                     "vault", "秘藏室", "keeper", "别屋看守"]
        for prompt in prompts:
            self.assertEqual([word for word in forbidden if word in prompt], [])

    def test_looking_at_the_plans_changes_nothing(self):
        views = self.record("views")
        self.assertEqual([view["shown"] for view in views], [-1, 0, 1, -1])
        self.assertEqual([view["same"] for view in views], [True] * 4)
        marks = [view["marks"] for view in views]
        self.assertEqual(marks[0], marks[3])
        self.assertEqual(len(set(marks[:3])), 3)  # the original and each plan look different

    def test_the_same_keys_are_played_on_all_three(self):
        once, twice = self.record("once"), self.record("twice")
        pressed, human = keys_of(once["human"])
        self.assertGreater(len(pressed), 60)
        self.assertTrue(any(line["type"] == "hit" for line in human))
        runs = {}
        for name, record in (("once", once), ("twice", twice)):
            self.assertTrue(record["same"])
            found = {Path(path).name.split(".")[0]: keys_of(path) for path in record["records"]}
            self.assertEqual(sorted(found), ["play-original", "play-plan-1", "play-plan-2"])
            for held, _lines in found.values():
                self.assertEqual(held, pressed[:len(held)])
                self.assertEqual(len(held), len(pressed))
            runs[name] = {key: [line for line in lines if line["type"] in ("tick", "hit")] for key, (_held, lines) in found.items()}
            for run in runs[name].values():
                for line in run:
                    line.pop("frame", None)
        self.assertEqual(runs["once"]["play-original"], runs["twice"]["play-original"])
        self.assertEqual(once["text"], twice["text"])
        hits = [[line["tick"] for line in runs["once"][key] if line["type"] == "hit"] for key in sorted(runs["once"])]
        self.assertNotEqual(hits[0], hits[1], "plan A was not played on its own map")
        self.assertEqual(hits[0], [line["tick"] for line in human if line["type"] == "hit"])

    def test_a_touch_by_hand_voids_the_old_plans(self):
        self.assertEqual(self.record("outdated"), {"accept": False, "at": [195, 144], "state": "changed"})
        record = self.record("outdated_forced")
        self.assertTrue(record["same"])
        self.assertIn("没有采纳，地图没有改动", record["status"])
        self.assertIn("提案之后改过", record["status"])

    def test_retry_is_based_on_the_adjusted_map_and_the_hits(self):
        record = self.record("retried")
        self.assertEqual((record["ok"], record["same"]), ([True, True], True), record["why"])
        self.assertIn("hall.guard-1", record["hits"])
        self.assertEqual(record["names"], ["守卫 1"])
        self.assertIn("守卫 1", record["moment"])  # people read names, not ids
        ask = record["ask"]
        self.assertEqual((ask["ask"], ask["record"], ask["previous"]), ("retry", record["record"], self.record("asked")["request"]))
        prompt = self.seen()[1]["prompt"]
        told = json.loads(prompt.split("# 说明\n\n```json\n")[1].split("\n```")[0])
        self.assertEqual({item["id"]: item["at"] for item in told["objects"]},
                         {"hall.guard-1": [195, 144], "hall.guard-2": [392, 144]})
        self.assertEqual(told["playtest"]["hits"][0]["by"], "hall.guard-1")
        self.assertTrue(told["playtest"]["hits"][0]["before"])
        self.assertEqual(told["previous"]["explanation"], "结论：守卫太近")
        self.assertEqual([group["id"] for group in told["previous"]["plans"][0]["groups"]], ["delay", "calm", "late"])

    def test_only_the_chosen_groups_are_put_in_as_one_step(self):
        self.assertEqual(self.record("ticked"), {"wanted": ["delay", "late"], "same": True, "accept": True})
        record = self.record("adopted")
        self.assertIn("已采纳方案 A 的 2 组，共 2 处改动", record["status"])
        self.assertTrue(record["modified"])
        before, after = record["before"], record["after"]

        def guard(data, number):
            layers = data["layers"][0]["layers"]
            index = next(i for i, layer in enumerate(layers) if layer["class"] == "objects")
            found = next(i for i, item in enumerate(layers[index]["objects"])
                         if {"name": "id", "type": "string", "value": "guard-%d" % number} in item["properties"])
            return "/layers/0/layers/%d/objects/%d" % (index, found)
        self.assertEqual(differences(before, after), [
            (guard(before, 1) + "/x", 195, 219), (guard(before, 2) + "/properties/cooldown", None, 120)])
        self.assertEqual(self.record("undone"), {"content": True, "json": True})
        self.assertTrue(self.record("again")["same"], self.record("again")["status"])

    def test_it_is_the_same_after_closing_and_opening(self):
        self.assertEqual(self.record("reopened"), {"same": True, "clean": True, "failed": "", "bytes": True, "undo": True})

    def program(self, name, level, *args):
        found = subprocess.run([sys.executable, "-B", str(self.repo / "tools/level" / name), str(level), *args, "--json"],
                               env=dict(os.environ, GODOT_BIN=ENGINE), capture_output=True, timeout=60)
        self.assertEqual(found.returncode, 0, found.stdout.decode() + found.stderr.decode())
        return json.loads(found.stdout)

    def test_the_accepted_sample_is_cleared_with_its_keys(self):
        sample = json.loads((ROOT / "prototype/tests/fixtures/editor_demo.json").read_text(encoding="utf-8"))
        lines = [{"type": "start", "entrance": sample["entrance"], "settings": sample["settings"]}]
        lines += [dict(keys, type="tick") for count, keys in sample["keys"] for _ in range(count)]
        record = self.folder / "outpost.jsonl"
        record.write_text("".join(json.dumps(line) + "\n" for line in lines))
        found = self.program("play.py", self.repo / sample["map"], "--replay", str(record), "--headless")
        self.assertEqual((found["cleared"], found["deaths"]), (True, []), found["text"])
        _held, played = keys_of(found["record"])
        self.assertEqual([[line["tick"], line["id"]] for line in played if line["type"] == "defeat"], sample["defeats"])
        self.assertEqual([[line["tick"], line["by"], line["cause"]] for line in played if line["type"] == "hit"], sample["hits"])

    def test_the_exported_level_is_cleared(self):
        self.record("reopened")
        level = self.repo / "levels/e2e.tmj"

        def run(name, *args):
            return self.program(name, level, *args)
        exports = []
        for name in ("one.json", "two.json"):
            run("export.py", "-o", str(self.folder / name))
            exports.append((self.folder / name).read_bytes())
        self.assertEqual(exports[0], exports[1])
        # Runs to the right and fires all the way, which defeats both guards before they are near.
        keys = self.folder / "clear.jsonl"
        keys.write_text("".join(json.dumps({"type": "tick", "held": {"move_right": 1},
                                            "pressed": ["sub_attack"] if tick % 12 == 0 else []}) + "\n"
                                for tick in range(400)))
        runs = []
        for _ in range(2):
            found = run("play.py", "--replay", str(keys), "--headless")
            self.assertEqual((found["cleared"], found["deaths"]), (True, []), found["text"])
            _held, lines = keys_of(found["record"])
            for line in lines:
                line.pop("frame", None)
            runs.append([line for line in lines if line["type"] != "start"])
        self.assertEqual(runs[0], runs[1])
        self.assertEqual(sorted(line["id"] for line in runs[0] if line["type"] == "defeat"), ["hall.guard-1", "hall.guard-2"])


class Refused(Flow, unittest.TestCase):
    """What must leave the map, its undo stack and its file alone."""
    script = COMMON + BUILD + REFUSALS
    INTACT = {"content": True, "modified": True, "disk": True, "undo": True}

    def refused(self, name, *reasons):
        for label, reason in zip("AB", reasons):
            record = self.record(name + label)
            self.assertEqual((record["ok"], record["accept"]), (False, False), record["said"])
            self.assertIn(reason, record["said"])
            forced = self.record(name + label + "_forced")
            self.assertEqual(forced["intact"], self.INTACT, name + label)
            self.assertIn("没有采纳，地图没有改动", forced["status"])
            self.assertIn(reason, forced["status"])

    def test_things_outside_the_selection(self):
        self.refused("outside", "这个对象不在选区里", "这个对象不在选区里")

    def test_outside_the_frame_and_extra_fields(self):
        self.refused("frame", "不在允许区域", "script")

    def test_too_many_guards_and_guards_out_of_reach(self):
        self.refused("rules", "3 名守卫", "没有射击位置")

    def test_locked_layer_and_terrain(self):
        self.refused("locked", "“对象”已锁定", "不认识的操作")

    def test_replies_that_are_no_answer(self):
        for name, part in (("chat", "回复里没有约定的 JSON"), ("number", "这是对另一次请求"),
                           ("broken", "AI 命令出错，代码 1：\"network is down\""), ("slow", "AI 超过 1 秒没有回复，已停止")):
            record = self.record(name)
            self.assertEqual((record["intact"], record["said"]), (self.INTACT, True), name)
            self.assertIn(part, record["status"])
        record = self.record("cancelled")
        self.assertEqual(record, {"status": "已取消，地图没有改动", "running": False, "review": None, "intact": self.INTACT})

    def test_guards_in_each_other_are_told_before_accepting(self):
        record = self.record("stacked")
        self.assertEqual((record["ok"], record["accept"], record["same"]), ([True], True, True), record["lines"])
        self.assertGreater(record["frames"], 0)  # the orange of a risk on the canvas
        lines = record["lines"]

        def place(part):
            found = [index for index, line in enumerate(lines) if part in line]
            self.assertTrue(found, "%s not in %s" % (part, lines))
            return found[0]
        # Read from the top: the new risk, then the button, then what it would change.
        self.assertLess(place("多出　风险　长厅：守卫 1、守卫 2 会叠在一起"), place("采纳方案 A"))
        self.assertLess(place("采纳方案 A"), place("守卫 2　stack"))

    def test_a_map_that_changed_before_accepting(self):
        self.assertEqual(self.record("good"), [True, True])
        for name, part in (("just_before", "提案之后改过"), ("meanwhile", "复查时地图又改过了")):
            record = self.record(name)
            self.assertEqual(record["intact"], self.INTACT, name)
            self.assertIn(part, record["status"])
        record = self.record("revision")
        self.assertEqual((record["intact"], record["accept"]), (self.INTACT, False))
        self.assertIn("提案之后改过", record["said"])

    def test_without_engine_or_python_hands_still_work(self):
        for name in ("no_engine", "no_python"):
            record = self.record(name)
            self.assertEqual(record["intact"], self.INTACT, name)
            self.assertEqual(self.record(name + "_by_hand"), {"moved": True, "saved": True, "undone": True}, name)
        record = self.record("no_engine")
        self.assertIn("GODOT_BIN", record["play"])
        self.assertIn("engine.sh", record["play"])
        self.assertIn("GODOT_BIN", record["check"])
        self.assertIn("没有附上检查结果", record["ask"])
        record = self.record("no_python")
        for part in ("play", "check", "ask"):
            self.assertIn("没有找到 Python 3", record[part], part)



if __name__ == "__main__":
    unittest.main()
