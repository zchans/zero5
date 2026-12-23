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
    let review = null;       // { map, selection, plans: [{ label, about, details, proposal, wanted }], request, explanation }
    let last = null;         // { content, result } of the newest comparison
    let shown = -1;          // the plan on the canvas, or -1 for the map as it is
    let page = 0;
    let status = "";
    let adopted = null;      // { content, text } right after a plan was put into the map
    let tried = {};          // digest of a compared level -> { request, room, label, groups }
    let state = "", looked = 0;  // of the map: "same" as it was compared, "adopted" or "changed"

    // --- comparing --------------------------------------------------------------------

    // `selection` and the proposals are those of tools/level/PROPOSALS.md. `about` tells a
    // person which plan it is, `details` what to know about it. If they answer a request, it has
    // a number and there is an explanation. `wanted` are the groups that are ticked, null until
    // it is known which ones there are.
    function open(map, selection, plans, { request = "", explanation = "" } = {}) {
        cancel();
        review = { map, selection, request, explanation, plans: plans.map(plan => Object.assign({ about: "", details: "" }, plan, { wanted: null })) };
        last = null;
        shown = -1;
        page = 0;
        adopted = null;
        panel.show();
        compare();
    }

    const listOf = plan => plan.wanted ? { groups: plan.wanted } : {};

    // What a comparison is about. A locked layer refuses changes.
    const contentOf = map => z5.content(map) + JSON.stringify(z5.rooms(map).map(room => room.layers.map(z5.locked)));

    // done(result, run) is called if nothing newer was started and the map is still open.
    function start(plans, text, done, more = []) {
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
                return ["--request", folder + "/request.json", "-o", folder].concat(more);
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

    // With the record of a playtest, its keys are also played on the map and on every plan.
    function compare(record = "") {
        if (!review) throw new Error("先载入方案");
        start(review.plans, record ? "正在用上次试玩的按键跑一遍……" : "正在比较……", (result, content) => {
            last = { content, result };
            say("");
            if (!result.ok) return;
            review.plans.forEach((plan, i) => {
                const groups = result.plans[i].proposal.groups || [];
                if (!plan.wanted && groups.length) plan.wanted = groups.map(group => group.id);
                const { digest, changes } = result.plans[i].proposal;
                if (digest && changes.length) tried[digest] = { request: review.request, room: review.selection.room, label: plan.label, groups: plan.wanted };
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
        }, record ? ["--replay", record] : []);
    }

    // The latest playtest of this map or of one of its plans.
    function played() {
        const latest = z5.play.last();
        return latest && review && latest.map === review.map && latest.result.record || "";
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

    const panel = z5.panel({ title: "Zero5 方案", at: [16, 100], width: 420, build, failed: say });  // over the docks, so that the canvas stays free
    const { refresh } = panel;

    function say(text) {
        status = text;
        refresh();
    }

    const short = text => text.length > LONGEST ? text.slice(0, LONGEST - 1) + "…" : text;
    const list = (lines, most = LINES) => (lines.length <= most ? lines
        : lines.slice(0, most - 1).concat("还有 " + (lines.length - most + 1) + " 条")).map(short).join("\n");

    const message = () => status || (last ? last.result.text : "选一份选区和一到两份提案，先比较再决定，不改地图");

    function build(ui) {
        const { dialog, button, label, row } = ui;
        updateState();
        button("载入方案…", choose);
        button("重新比较", () => compare(), !!review && !(run && run.adopting));
        button("放弃方案", () => { if (z5.ask("放弃这些方案？地图不受影响")) discard(); }, !!review);
        button("AI 助手…", z5.assistant.show);
        row();
        const news = z5.assistant.news();
        const { result } = last || {};
        const here = !!review && tiled.activeAsset === review.map;
        if (result && result.ok) {  // above all text, so that they stay in place
            button((shown < 0 ? "▶ " : "") + "原稿", () => view(-1));
            result.plans.forEach((plan, i) => button((i === shown ? "▶ " : "") + "方案 " + plan.label, () => view(i)));
            row();
        }
        if (news) label("AI 助手　" + news);
        if (state === "adopted") label(adopted.text + (review.map.modified ? "，地图还没有保存" : ""));
        if (status || state !== "adopted") label(message() + (!status && here && shown >= 0 && result && result.ok ? "。鼠标移到画布上，会画出改动前后的位置" : ""));
        if (!result) return;
        if (!here) label("以下是 " + (FileInfo.fileName(review.map.fileName) || "未保存的地图") + " 的方案，点上面的按钮回到那张地图");
        if (!result.ok) {
            label(list(result.errors.map(error => error.text)));
            return;
        }
        if (state === "changed" && !run) label("地图在比较之后改过，重新比较或撤销后才能采纳");
        if (shown >= 0) describe(result.plans[shown], here && !(run && run.adopting), ui);
        else {
            if (review.explanation) {
                const words = dialog.addTextEdit("");
                words.readOnly = true;
                words.plainText = review.explanation;
                row();
            }
            const about = i => review.plans[i].about ? "（" + review.plans[i].about + "）" : "";
            result.plans.forEach((plan, i) => label("方案 " + plan.label + about(i) + "　" + conclusion(plan)));
            if (result.played) label(["同样的按键各跑一遍。按键不随走位调整，只供参考", "原稿　" + result.played.text].concat(
                result.plans.filter(plan => plan.played).map(plan => "方案 " + plan.label + "　" + plan.played.text)).join("\n"));
            else label("用同一组按键对照：先按 F9 试玩原稿，或试玩一个方案，再点下面的按钮");
            button("用上次试玩的按键对照", () => compare(played()), here && !run && !!played());
            row();
            if (result.findings.length) label("原稿的提醒\n" + list(result.findings.map(finding => LEVELS[finding.level] + "　" + finding.title)));
        }
    }

    const conclusion = plan => ({ adopted: "采纳之前：", changed: "地图改过之前：" }[state] || "") + plan.text;

    const short = text => [...text].length > 24 ? [...text].slice(0, 23).join("") + "…" : text;  // a checkbox does not wrap

    // `free` unless nothing can be ticked or accepted now.
    function describe(plan, free, { dialog, button, label, row }) {
        const { proposal } = plan, { wanted: ticked, about, details } = review.plans[shown], wanted = ticked || [];
        const groups = (proposal.groups || []).filter(group => !group.ok).concat((proposal.groups || []).filter(group => group.ok));
        const part = !!details && groups.some(group => !wanted.includes(group.id));
        if (about) label([about].concat(part ? "下面是按全部改动说的，你没有全选" : [], details || []).join("\n"));
        label(conclusion(plan));
        const lines = [];
        for (const [found, word] of [[plan.new, "多出"], [plan.eased, "减轻"], [plan.gone, "消除"]])
            for (const finding of found || [])
                lines.push(word + "　" + LEVELS[finding.level] + "　" + (word === "多出" && finding.level === "fail" ? finding.text : finding.title));
        if (lines.length) label(list(lines));
        // Above the groups, because with many of them the panel is higher than the screen.
        const index = shown;
        button("试玩方案 " + plan.label, () => z5.play.start(review.map, plan.map, "方案 " + plan.label), !!plan.map && free && !run && state === "same");
        button("采纳方案 " + plan.label, () => adopt(index), plan.ok && free && !run && state === "same");
        row();
        if (plan.played) label("同样的按键跑一遍　" + plan.played.text);
        const inGroups = [].concat(...groups.map(group => group.errors.map(error => error.text)));
        const general = proposal.errors.map(error => error.text).filter(text => !inGroups.includes(text));
        if (general.length) label(list(general));
        const changesOf = group => group.ok ? group.changes : [];
        const names = new Map([].concat(...groups.map(changesOf)).map(change => [change.id, change.name]));
        const alike = name => [...names.values()].filter(other => other === name).length > 1;
        for (const group of groups.slice(page * PAGE, (page + 1) * PAGE)) {
            const who = [...new Set(changesOf(group).map(change => change.id))]
                .map(id => names.get(id) + (alike(names.get(id)) ? " " + id.split(".").pop() : "")).join("、");
            const box = dialog.addCheckBox(z5.plain((who ? short(who) + "　" : "") + group.id), wanted.includes(group.id));
            box.enabled = (group.ok || box.checked) && free;
            box.toggled.connect(on => { try { tick(index, group.id, on); } catch (error) { say(error.message); } });
            row();
            label("理由：" + group.reason);  // the words of the AI, apart from what was measured
            const facts = (group.ok ? group.changes : group.errors).map(line => "· " + line.text);
            label(list((group.needs.length ? ["要和 " + group.needs.join("、") + " 一起用"] : []).concat(facts)));
        }
        const pages = Math.ceil(groups.length / PAGE);
        if (pages > 1) {
            const turn = by => () => { page += by; refresh(); };
            button("上一页", turn(-1), page > 0);
            button("下一页", turn(1), page < pages - 1);
            dialog.addLabel((page + 1) + " / " + pages);
            row();
        }
    }

    tiled.activeAssetChanged.connect(() => {
        updateState();
        refresh();
    });
    tiled.assetAboutToBeClosed.connect(forget);

    z5.action({ id: "Zero5Review", text: "比较 AI 方案…", anywhere: true, run: panel.show });

    z5.review = { open, load, compare, view, tick, adopt, discard, show: panel.show, running: () => !!run, last: () => last, status: message,
        state: () => state, shown: () => shown, tried: (digest, room) => tried[digest] && tried[digest].room === room ? tried[digest] : null, visible: panel.visible, refresh, holds: (map, request) => !!review && review.map === map && review.request === request, opened: () => review && review.plans.map(plan => [plan.proposal, plan.wanted]), wanted: index => review && review.plans[index].wanted };
});
