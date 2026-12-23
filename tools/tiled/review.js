// Compares one or two plans of an AI with the open map and puts the one that is accepted
// into it. The plans are tried by tools/level/compare.py on copies; until something is
// accepted, the map is only read. What a plan would change is drawn over the canvas.
var zero5 = zero5 || [];

zero5.push(function (z5) {
    const PAGE = 4;          // groups that are listed at once
    const LINES = 6;         // lines that are listed for a group or a plan
    const LONGEST = 300;     // letters of one of them
    const EVERY = 800;       // ms between two looks at whether the map is as it was compared
    const COLORS = [0x4dd2ff, 0xd77bff];  // of the plans
    const OLD = 0xc0c0c0, REMOVED = 0xff4a4a, STALE = 0xf0f0a0;
    const FOUND = { fail: 0xff4a4a, risk: 0xffa928, note: 0x7fb8ff };
    const LEVELS = { fail: "不合规则", risk: "风险", note: "提示" };

    let run = null;
    let review = null;       // { map, selection, plans: [{ label, about, proposal, wanted }] }
    let last = null;         // { content, result } of the newest comparison
    let shown = -1;          // the plan on the canvas, or -1 for the map as it is
    let page = 0;
    let status = "";
    let adopted = null;      // { content, text } right after a plan was put into the map
    let state = "", looked = 0;  // of the map: "same" as it was compared, "adopted" or "changed"

    // --- comparing --------------------------------------------------------------------

    // `selection` and the proposals are those of tools/level/PROPOSALS.md. `about` tells a
    // person which plan it is. `wanted` are the groups that are ticked, null until it is known
    // which ones there are.
    function open(map, selection, plans) {
        cancel();
        review = { map, selection, plans: plans.map(({ label, about, proposal }) => ({ label, about, proposal, wanted: null })) };
        last = null;
        shown = -1;
        page = 0;
        adopted = null;
        show();
        compare();
    }

    const listOf = plan => plan.wanted ? { groups: plan.wanted } : {};

    // What a comparison is about. A locked layer refuses changes.
    const contentOf = map => z5.content(map) + JSON.stringify(z5.rooms(map).map(room => room.layers.map(z5.locked)));

    // done(result, run) is called if nothing newer was started and the map is still open.
    function start(plans, text, done) {
        cancel();
        const { map, selection } = review;
        const content = contentOf(map);
        const mine = run = z5.run({
            program: "compare.py", name: "比较程序", folder: "review", map,
            args: folder => {
                const file = new TextFile(folder + "/request.json", TextFile.WriteOnly);
                file.write(JSON.stringify({ schema_version: 1, selection, plans: plans.map(plan =>
                    Object.assign({ label: plan.label, proposal: plan.proposal }, listOf(plan))) }));
                file.commit();
                return ["--request", folder + "/request.json", "-o", folder];
            },
            done: result => {
                if (run !== mine) return;  // a newer one took its place
                run = null;
                if (!tiled.openAssets.includes(map)) return forget(map);
                done(result, content, mine.folder);
            }
        });
        say(text);
    }

    function compare() {
        if (!review) throw new Error("先载入方案");
        start(review.plans, "正在比较……", (result, content) => {
            last = { content, result };
            say("");
            if (!result.ok) return;
            review.plans.forEach((plan, i) => {
                const groups = result.plans[i].proposal.groups || [];
                if (!plan.wanted && groups.length) plan.wanted = groups.map(group => group.id);
            });
            watch(true);
            if (!review.seen) {
                review.seen = true;
                shown = 0;
                if (tiled.activeAsset === review.map) {
                    reveal();
                    view(0);
                }
            }
            redraw();
        });
    }

    function cancel() {
        if (run) run.stop();
        run = null;
    }

    // Groups that belong together are ticked together.
    function tick(index, id, on) {
        const plan = review.plans[index], groups = last.result.plans[index].proposal.groups;
        const needs = name => groups.find(group => group.id === name).needs;
        const wanted = new Set(plan.wanted);
        for (const group of groups) {
            if (on && (group.id === id || needs(id).includes(group.id))) wanted.add(group.id);
            if (!on && (group.id === id || group.needs.includes(id))) wanted.delete(group.id);
        }
        plan.wanted = groups.map(group => group.id).filter(name => wanted.has(name));
        compare();
    }

    // --- accepting --------------------------------------------------------------------

    // Checked again on the map as it is now, because it, its locks or the groups may have changed.
    function adopt(index) {
        const plan = review.plans[index];
        start([plan], "正在复查方案 " + plan.label + "……", (result, content, folder) => {
            const { map } = review;
            const found = result.ok ? result.plans[0] : { proposal: result };
            if (!found.ok) {
                if (result.ok && last.content === content) last.result.plans[index] = found;
                redraw();
                const why = (result.ok ? [] : [result.text]).concat(found.proposal.errors.map(error => error.text))
                    .concat((found.new || []).filter(finding => finding.level === "fail").map(finding => "多出 " + finding.title));
                return say("没有采纳，地图没有改动。" + (why.join("；") || found.text));
            }
            if (contentOf(map) !== content) return say("复查时地图又改过了，没有采纳，请重新比较");
            const changes = found.proposal.changes, groups = plan.wanted || found.proposal.groups.map(group => group.id);
            try {
                z5.apply(map, changes, found.map, "采纳方案 " + plan.label);
            } catch (error) {
                return say("没有采纳，地图没有改动。" + error.message);
            }
            adopted = { content: contentOf(map), text: "已采纳方案 " + plan.label + " 的 " + groups.length + " 组，共 " + changes.length
                + " 处改动。撤销一步就回到采纳前" };
            shown = -1;
            say("");
            redraw();
            try {
                note(folder, { label: plan.label, groups, digest: found.proposal.digest, changes });
            } catch (error) {
                say("采纳记录没有写下：" + error.message);
            }
        });
        run.adopting = true;
    }

    // For later: which proposal and which of its groups went into the map.
    function note(folder, taken) {
        const { map, selection } = review;
        const file = new TextFile(folder + "/adopted.json", TextFile.WriteOnly);
        file.write(JSON.stringify(Object.assign({ time: new Date().toISOString(), map: FileInfo.fileName(map.fileName),
            selection_id: selection.selection_id, base_revision: review.plans.find(plan => plan.label === taken.label).proposal.base_revision }, taken)) + "\n");
        file.commit();
    }

    function discard() {
        cancel();
        review = last = null;
        shown = -1;
        adopted = null;
        watch(false);
        say("方案已放弃，地图没有改动");
        redraw();
    }

    // The plans go with the map.
    function forget(asset) {
        if (!review || asset !== review.map) return;
        discard();
        say("方案所在的地图已经关闭");
    }

    // --- whether the map is as it was compared ------------------------------------------

    let timer = null;
    function watch(on) {
        try {
            timer = timer || z5.repeat(EVERY, look);
            if (on) timer.start(); else timer.stop();
        } catch (error) { /* without timers it is seen when the mouse moves */ }
    }

    function updateState() {
        const was = state, content = last && contentOf(review.map);
        state = !last ? "" : content === last.content ? "same" : adopted && content === adopted.content ? "adopted" : "changed";
        looked = Date.now();
        return state !== was;
    }

    // Tiled never tells about undo.
    function look() {
        if (!last || Date.now() - looked < EVERY || !updateState()) return;
        refresh();
        redraw();
    }

    // --- on the canvas ------------------------------------------------------------------

    const others = z5.marks;
    z5.marks = function (map, room) {
        if (!review || review.map !== map || shown < 0 || !last || !last.result.ok) return others(map, room);
        look();
        return drawing(last.result.plans[shown], room);
    };

    // [x, y, width, height, color, how strong it is filled] for the feet and the patrol
    // of everything that changes, before in grey and after in the color of the plan. What
    // breaks a rule because of the plan has a red frame.
    function drawing(plan, room) {
        const id = room.property("id"), stale = state !== "same", color = stale ? STALE : COLORS[shown], found = [];
        const figure = (kindName, at, properties, tint, strength) => {
            const kind = z5.registry().kinds[kindName], [w, h] = kind.preview.box, reach = properties[kind.preview.range] || 0;
            if (reach) {
                found.push([at[0] - reach, at[1] - 2, 2 * reach, 2, tint, strength]);
                for (const side of [-1, 1]) found.push([at[0] + side * reach - 1, at[1] - 8, 2, 8, tint, strength]);
            }
            found.push([at[0] - w / 2, at[1] - h, w, h, tint, strength]);
        };
        for (const finding of plan.new || [])
            for (const [role, x, y, w, h] of finding.room === id ? finding.marks || [] : [])
                if (role === "bad") found.push([x - 3, y - 3, w + 6, h + 6, stale ? STALE : FOUND[finding.level], 40]);  // around it
        const objects = {};
        for (const change of plan.proposal.changes || []) (objects[change.id] = objects[change.id] || []).push(change);
        for (const name in objects) {
            if (name.split(".")[0] !== id) continue;
            const [{ op, kind, before, after }] = objects[name];
            if (op === "add") figure(kind, after.at, after.properties, color, 110);
            else if (op === "remove") figure(kind, before.at, before.properties, stale ? STALE : REMOVED, 110);
            else {
                const object = z5.find(review.map, name);
                if (!object) continue;  // removed by hand since
                const old = { at: [object.x, object.y] };
                for (const key in z5.kind(object).properties) old[key] = z5.value(object, key);
                const now = Object.assign({}, old);
                for (const change of objects[name]) {
                    old[change.field] = change.before;
                    now[change.field] = change.after;
                }
                figure(kind, old.at, old, OLD, 50);
                const [x, y] = old.at, [toX, toY] = now.at;  // the way from there, through the feet
                if (x !== toX) found.push([Math.min(x, toX), y - 1, Math.abs(toX - x), 1, OLD, 110]);
                if (y !== toY) found.push([toX, Math.min(y, toY), 1, Math.abs(toY - y), OLD, 110]);
                figure(kind, now.at, now, color, 110);
            }
        }
        return found;
    }

    const redraw = () => { if (z5.author) z5.author.redraw(); };

    // Shows a plan, or the map as it is for -1. The view stays where the person put it.
    function view(index) {
        shown = index;
        page = 0;
        tiled.activeAsset = review.map;
        if (z5.author) z5.author.setMode("");
        if (!run) status = "";
        refresh();
        redraw();
    }

    // Goes to where all the plans change something.
    function reveal() {
        const points = [], { map, selection } = review;
        for (const plan of last.result.plans)
            for (const { field, before, after } of plan.proposal.changes || [])
                if (field === "at") points.push(before, after); else if (!field) points.push((before || after).at);
        if (!points.length) return;
        const terrain = room => z5.layer(room, "terrain") || room;
        const selected = map.selectedObjects;
        const middle = axis => points.reduce((sum, point) => sum + point[axis], 0) / points.length;
        z5.reveal(map, { room: selection.room, at: [middle(0), middle(1)], layer: terrain });
        map.selectedObjects = selected;
        map.currentLayer = terrain(z5.rooms(map).find(room => room.property("id") === selection.room));
    }

    // --- files ----------------------------------------------------------------------------

    // A selection and one or two proposals, told apart by what is in them. Without a
    // selection it is the one from before. The plan whose file comes first by name is A.
    function load(map, paths) {
        let selection = review && review.map === map ? review.selection : null;
        const plans = [];
        for (const path of paths.slice().sort()) {
            const name = FileInfo.fileName(path);
            let data;
            try { data = JSON.parse(z5.read(path)); } catch (error) { throw new Error(name + " 不是 JSON 文件"); }
            if (data && data.groups) plans.push({ label: "AB"[plans.length], about: name, proposal: data });
            else if (data && data.room) selection = data;
            else throw new Error(name + " 既不是选区也不是提案");
        }
        if (!selection) throw new Error("还缺选区文件，和提案一起选");
        if (plans.length < 1 || plans.length > 2) throw new Error("要选一份或两份提案");
        open(map, selection, plans);
    }

    function choose() {
        const map = tiled.activeAsset;
        if (!map || !map.isTileMap) throw new Error("先打开一张地图");
        const paths = tiled.promptOpenFiles(z5.path("build"), "JSON (*.json)", "选区和一到两份提案");
        if (paths.length) load(map, paths);
    }

    // --- panel ------------------------------------------------------------------------------

    let panel = null, waiting = false;
    const LOWEST = 40;  // it is as high as what is in it
    let corner = Qt.rect(16, 60, 420, LOWEST);  // over the docks on the left, so that the canvas stays free

    function say(text) {
        status = text;
        refresh();
    }

    // Not at once: building removes the widget whose signal is being handled.
    function refresh() {
        if (waiting || !panel) return;
        waiting = true;
        Qt.callLater(() => {
            waiting = false;
            build();
        });
    }

    const short = text => text.length > LONGEST ? text.slice(0, LONGEST - 1) + "…" : text;
    const list = (lines, most = LINES) => (lines.length <= most ? lines
        : lines.slice(0, most - 1).concat("还有 " + (lines.length - most + 1) + " 条")).map(short).join("\n");

    const message = () => status || (last ? last.result.text : "选一份选区和一到两份提案，先比较再决定，不改地图");

    function build() {
        if (!panel) return;
        updateState();
        panel.clear();
        panel.newRowMode = Dialog.ManualRows;
        const attempt = act => () => { try { act(); } catch (error) { say(error.message); } };
        const button = (text, act, enabled = true) => {
            const made = panel.addButton(text);
            made.autoDefault = false;  // else Enter in any field presses it
            made.enabled = enabled;
            made.clicked.connect(attempt(act));
            return made;
        };
        const label = text => {
            panel.addLabel(z5.plain(text)).wordWrap = true;
            panel.addNewRow();
        };
        button("载入方案…", choose);
        button("重新比较", compare, !!review && !(run && run.adopting));
        button("放弃方案", () => { if (z5.ask("放弃这些方案？地图不受影响")) discard(); }, !!review);
        panel.addNewRow();
        const { result } = last || {};
        const here = !!review && tiled.activeAsset === review.map;
        if (result && result.ok) {  // above all text, so that they stay in place
            button((shown < 0 ? "▶ " : "") + "原稿", () => view(-1));
            result.plans.forEach((plan, i) => button((i === shown ? "▶ " : "") + "方案 " + plan.label, () => view(i)));
            panel.addNewRow();
        }
        if (state === "adopted") label(adopted.text + (review.map.modified ? "，地图还没有保存" : ""));
        if (status || state !== "adopted") label(message());
        if (!result) return fit();
        if (!here) label("以下是 " + (FileInfo.fileName(review.map.fileName) || "未保存的地图") + " 的方案，点上面的按钮回到那张地图");
        if (!result.ok) {
            label(list(result.errors.map(error => error.text)));
            return fit();
        }
        if (state === "changed" && !run) label("地图在比较之后改过，重新比较或撤销后才能采纳");
        if (shown >= 0) describe(result.plans[shown], here && !(run && run.adopting), button, label);
        else {
            const about = i => review.plans[i].about ? "（" + review.plans[i].about + "）" : "";
            result.plans.forEach((plan, i) => label("方案 " + plan.label + about(i) + "　" + conclusion(plan)));
            if (result.findings.length) label("原稿的提醒\n" + list(result.findings.map(finding => LEVELS[finding.level] + "　" + finding.title)));
        }
        fit();
    }

    const conclusion = plan => ({ adopted: "采纳之前：", changed: "地图改过之前：" }[state] || "") + plan.text;

    // `free` unless nothing can be ticked or accepted now.
    function describe(plan, free, button, label) {
        const { proposal } = plan, { wanted: ticked, about } = review.plans[shown], wanted = ticked || [];
        const groups = (proposal.groups || []).filter(group => !group.ok).concat((proposal.groups || []).filter(group => group.ok));
        if (about) label(about);
        label(conclusion(plan));
        const inGroups = [].concat(...groups.map(group => group.errors.map(error => error.text)));
        const general = proposal.errors.map(error => error.text).filter(text => !inGroups.includes(text));
        if (general.length) label(list(general));
        for (const group of groups.slice(page * PAGE, (page + 1) * PAGE)) {
            const box = panel.addCheckBox(group.id, wanted.includes(group.id));
            const index = shown;
            box.enabled = (group.ok || box.checked) && free;
            box.toggled.connect(on => { try { tick(index, group.id, on); } catch (error) { say(error.message); } });
            panel.addNewRow();
            label("理由：" + group.reason);  // the words of the AI, apart from what was measured
            const facts = (group.ok ? group.changes : group.errors).map(line => "· " + line.text);
            label(list((group.needs.length ? ["要和 " + group.needs.join("、") + " 一起用"] : []).concat(facts)));
        }
        const pages = Math.ceil(groups.length / PAGE);
        if (pages > 1) {
            const turn = by => () => { page += by; refresh(); };
            button("上一页", turn(-1), page > 0);
            button("下一页", turn(1), page < pages - 1);
            panel.addLabel((page + 1) + " / " + pages);
            panel.addNewRow();
        }
        const lines = [];
        for (const [found, word] of [[plan.new, "多出"], [plan.eased, "减轻"], [plan.gone, "消除"]])
            for (const finding of found || [])
                lines.push(word + "　" + LEVELS[finding.level] + "　" + (word === "多出" && finding.level === "fail" ? finding.text : finding.title));
        if (lines.length) label(list(lines));
        const index = shown;
        button("采纳方案 " + plan.label, () => adopt(index), plan.ok && free && !run && state === "same");
        panel.addNewRow();
    }

    // A dialog only grows by itself. Later, when the widgets from before are gone.
    function fit() {
        Qt.callLater(() => {
            if (!panel) return;
            const { x, y, width } = panel.geometry;
            panel.geometry = Qt.rect(x, y, width, LOWEST);
        });
    }

    function show() {
        if (!panel) {
            panel = new Dialog("Zero5 方案");
            panel.minimumWidth = 420;
            panel.geometry = corner;
            panel.finished.connect(() => {  // Tiled deletes a dialog that is closed
                const { x, y, width, height } = panel.geometry;
                corner = Qt.rect(x, y, width, height);
                panel = null;
            });
        }
        panel.show();
        panel.raise();
        build();
    }

    tiled.activeAssetChanged.connect(() => {
        updateState();
        refresh();
    });
    tiled.assetAboutToBeClosed.connect(forget);

    z5.action({ id: "Zero5Review", text: "比较 AI 方案…", anywhere: true, run: show });

    z5.review = { open, load, compare, view, tick, adopt, discard, show, running: () => !!run, last: () => last, status: message,
        state: () => state, shown: () => shown, wanted: index => review && review.plans[index].wanted };
});
