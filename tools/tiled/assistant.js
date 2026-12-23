// Asks an AI about what is selected in the open map: to explain it, to propose two plans, or
// to try again after a playtest. tools/level/assistant.py writes the request and runs the
// AI. The map is only read; plans go to the panel of review.js, where the person decides.
var zero5 = zero5 || [];

zero5.push(function (z5) {
    const NAMES = { explain: "解释问题", plans: "提出两案", retry: "按失败帧再调" };
    const OPERATIONS = { move: "移动", set: "改属性", add: "新增", remove: "删除" };
    const EVERY = 500;       // ms between two looks at the selection and the clock

    let run = null;          // { now, text } next to what z5.run gives
    let last = null;         // { map, result } of the newest answer
    let newest = "";         // number of the newest request
    let status = "", news = "";  // the news are for the panel of the plans, until this one is opened
    let goal = "", files = false;
    const allowed = { move: true, set: true, add: true, remove: true };

    // --- what is asked ----------------------------------------------------------------

    function active() {
        const map = tiled.activeAsset;
        if (!map || !map.isTileMap) throw new Error("先打开一张地图");
        return map;
    }

    const changeable = object => {
        const kind = z5.kind(object);
        return !!kind && kind.edit === "any" && kind.shape === "point";
    };

    // The room and the objects are what is selected, the area is what is marked with a
    // selection tool for tiles, else the whole room.
    function selection(map) {
        const objects = map.selectedObjects.filter(changeable);
        const rooms = objects.map(object => z5.roomOf(object.layer)).filter((room, i, all) => all.indexOf(room) === i);
        if (rooms.length > 1) throw new Error("一次只能问一个房间，选中的守卫在不同的房间里");
        const room = rooms[0] || z5.roomOf(map.currentLayer);
        if (!room) throw new Error("先选中守卫，或在图层栏里点一下房间");
        const found = { schema_version: 1, selection_id: room.property("id"), room: room.property("id"), objects: objects.map(z5.fullId),
            operations: Object.keys(OPERATIONS).filter(name => allowed[name]) };
        const marked = map.selectedArea.boundingRect;
        if (marked.width > 0) {
            // Tiled counts and draws it from the corner of the current layer.
            let left = marked.x * map.tileWidth - room.offset.x, top = marked.y * map.tileHeight - room.offset.y;
            for (let layer = map.currentLayer; layer; layer = layer.parentLayer) {
                left += layer.offset.x;
                top += layer.offset.y;
            }
            const x = Math.max(0, left), y = Math.max(0, top);
            const width = Math.min(room.property("width"), left + marked.width * map.tileWidth) - x;
            const height = Math.min(room.property("height"), top + marked.height * map.tileHeight) - y;
            if (width <= 0 || height <= 0) throw new Error("框选的区域不在这个房间里，取消框选或重新框");
            found.area = [x, y, width, height];
        }
        if (goal.trim()) found.goal = goal.trim();
        return found;
    }

    function describe(map) {
        const { room, objects, area } = selection(map), name = z5.rooms(map).find(r => r.property("id") === room).name;
        const inside = ({ x, y }) => !area || x >= area[0] && x <= area[0] + area[2] && y >= area[1] && y <= area[1] + area[3];
        const chosen = objects.map(id => z5.find(map, id)), names = some => some.map(object => object.name || z5.fullId(object)).join("、");
        const free = chosen.filter(inside), out = chosen.filter(object => !inside(object));
        return "房间「" + name + "」，" + (free.length ? "可以改动 " + names(free) : objects.length ? "只能新增"
            : "没有选中守卫，只能新增。点守卫可以选中，按住 Ctrl 选多个") + (out.length ? "，" + names(out) + " 在框外，不能改动" : "") + "。范围是" + (area ? "框选的 " + area[2] + " × " + area[3] + " px，左上角在 (" + area[0] + ", " + area[1] + ")" : "整个房间，用框选工具可以缩小");
    }

    // The command of the person's AI, or "" if there is none.
    const command = () => files ? "" : new Process().getEnv("ZERO5_AGENT").trim();

    // Its name, and that of the script if it is a shell or the like. Never a variable that is
    // set for it, which can be a key.
    function programOf(command) {
        const parts = (command.match(/("[^"]*"|'[^']*'|[^\s,\[\]"'])+/g) || []).map(part => part.replace(/["']/g, ""))
            .filter(part => !/^\w+=/.test(part)).map(part => FileInfo.fileName(part));
        const script = /^(bash|sh|zsh|cmd(\.exe)?|powershell(\.exe)?|pwsh|python[\d.]*(\.exe)?|py|node|npx|env)$/i.test(parts[0]) && parts.slice(1).find(part => !/^[-\/]/.test(part));
        return parts[0] ? parts[0] + (script ? " " + script : "") : "";
    }

    function sharing() {
        const program = programOf(command());
        return (program ? "点按钮就会发给 " + program + "：" : "请求只写成文件，由你交给 AI。里面有：")
            + "房间大小和允许改动的范围，选中的守卫，周边一屏内的对象和地形，房间里用过的编号，你写的要求，检查结果。"
            + "再调时另有上次的回复，试的是哪个方案，和前 3 次受击的原因、前 1 秒的按键与各方位置。"
            + "没有文件位置、素材、截图、存档和其他房间的内容";
    }

    // What the answer is about. If any of it is different when the answer comes, the person
    // is busy with something else.
    function now(map) {
        let wanted;
        try { wanted = selection(map); } catch (error) { wanted = error.message; }
        return JSON.stringify([z5.content(map), map.selectedObjects.map(object => object.id), wanted, z5.review.opened()]);
    }

    // --- asking -------------------------------------------------------------------------

    function ask(kind) {
        const map = active(), request = { schema_version: 1, ask: kind, selection: selection(map) };
        if (!request.selection.operations.length) throw new Error("至少允许一种改动");
        if (kind === "retry") {
            const played = z5.play.last();
            if (!played || played.map !== map || !played.result.record) throw new Error("先试玩一次，再按失败的地方调整");
            request.record = played.result.record;
            const { room } = request.selection;
            const tried = z5.review.tried(played.result.digest, room);
            if (tried) request.tried = { plan: tried.label, groups: tried.groups, digest: played.result.digest };
            const previous = tried ? tried.request : last && last.map === map && last.result.plans && last.result.selection.room === room ? last.result.request_id : "";
            if (previous) request.previous = previous;
        }
        begin(map, "正在等 AI " + NAMES[kind], folder => {
            const file = new TextFile(folder + "/ask.json", TextFile.WriteOnly);
            file.write(JSON.stringify(request));
            file.commit();
            return ["--request", folder + "/ask.json", "-o", folder].concat(files ? ["--files"] : []);
        });
    }

    function load(path) {
        begin(active(), "正在读取回复", () => ["--reply", path]);
    }

    // Only the answer to the newest request counts.
    function begin(map, text, args) {
        cancel();
        if (last) last.old = true;
        const mine = run = z5.run({ program: "assistant.py", name: "AI 助手程序", folder: "ai", map, args, done: result => {
            if (run !== mine) return;
            run = null;
            if (!tiled.openAssets.includes(map)) return say("");
            const open = panel.visible();
            if (finish(map, mine.now, result) || open) return;
            news = status;  // the person looks at the plans, or at none of the two panels
            if (z5.review.visible()) z5.review.refresh();
            else panel.show();
        } });
        mine.now = now(map);
        mine.text = text;
        say("");
    }

    // Whether it went on to the panel of the plans.
    function finish(map, before, result) {
        const notes = (result.notes || []).map(note => "\n" + note).join("");
        const sent = "shares" in result;  // else it is a reply from a file
        if (sent) newest = result.request_id;
        if (!result.ok) return say(result.text + "。" + result.errors.map(error => error.text).join("；") + notes
            + (result.agent ? "\n地图没有改动，可以再点一次。AI 的原话在 " + result.folder : ""));
        if (!sent && newest && result.request_id !== newest && !z5.ask("这份回复不是对最近一次请求的。仍然打开吗？")) return say("没有打开，地图没有改动");
        if (result.status === "files") {
            last = { map, result, words: result.prompt };
            return say("请求写好了，位置在下面。把它的内容交给 AI，回复存成文件后点「载入回复…」" + notes);
        }
        last = { map, result, words: result.explanation };
        const plans = result.plans.length > 0, same = tiled.activeAsset === map && now(map) === before && !z5.review.running();
        say(result.text + (plans && !same ? "。这期间你改了地图、选区或要求，或在看别的方案，所以没有自动打开，点「比较方案」查看" : "") + notes
            + (sent ? "\n这次发给 " + result.agent + "　" + result.shares.join("；") : ""));
        if (plans && same) compare();
        return plans && same;
    }

    function compare() {
        if (!last || !last.result.plans) throw new Error("还没有收到方案");
        const { map, result } = last;
        if (z5.review.holds(map, result.request_id)) return z5.review.show();  // with what is ticked there
        z5.review.open(map, result.selection, result.plans.map(plan => ({ label: plan.label, about: plan.title, proposal: plan.proposal,
            details: "预计　" + plan.expected + (plan.untested ? "\n待试玩　" + plan.untested : "") })), { request: result.request_id, explanation: result.explanation });
    }

    function cancel() {
        if (run) run.stop();
        run = null;
    }

    // --- panel ----------------------------------------------------------------------------

    const panel = z5.panel({ title: "Zero5 AI 助手", at: [16, 100], width: 420, build, failed: say });  // where the plans are shown, too
    let watched = [], timer = null;

    function say(text) {
        status = text;
        panel.refresh();
    }

    // Typing goes on while this changes, so the panel is not built again.
    function look() {
        if (panel.visible()) for (const update of watched) update();
        else if (timer) timer.stop();
    }

    function build({ dialog, button, label, row }) {
        watched = [];
        news = "";
        const live = tell => {
            const made = label("");
            const update = () => {
                let text;
                try { text = tell(); } catch (error) { text = error.message; }
                if (text !== made.wanted) made.text = z5.plain(made.wanted = text);
            };
            watched.push(update);
            update();
        };
        live(() => describe(active()));
        for (const name in OPERATIONS) dialog.addCheckBox(OPERATIONS[name], allowed[name]).toggled.connect(on => { allowed[name] = on; });
        row();
        const wish = dialog.addTextEdit("");
        wish.placeholderText = "想要什么效果，例如：刚落地别马上挨打，让我站着能打到";
        wish.acceptRichText = false;
        wish.maximumHeight = 70;
        wish.plainText = goal;
        wish.textChanged.connect(() => { goal = wish.plainText; });
        row();
        for (const kind in NAMES) button(NAMES[kind], () => ask(kind), !run);
        row();
        dialog.addCheckBox("只写成文件，不启动 AI", files).toggled.connect(on => {
            files = on;
            look();
        });
        button("载入回复…", () => {
            const path = tiled.promptOpenFile(z5.path("build"), "回复 (*.txt *.json *.md)", "AI 的回复");
            if (path) load(path);
        }, !run);
        button("取消", () => { cancel(); say("已取消，地图没有改动"); }, !!run);
        row();
        live(sharing);
        if (run) live(() => run ? run.text + "，" + Math.floor((Date.now() - run.since) / 1000) + " 秒" : "");
        if (status) label(status);
        if (last && last.old) label("下面是上一次的");
        // Always there, because it takes up the height that is left over and keeps the buttons in place.
        const answer = dialog.addTextEdit("");
        answer.readOnly = true;
        answer.minimumHeight = 160;
        answer.placeholderText = "AI 的说明会写在这里";
        answer.plainText = last ? last.words : "";
        row();
        button("比较方案", compare, !!last && !!last.result.plans && last.result.plans.length > 0);
        row();
    }

    function show() {
        panel.show();
        const map = tiled.activeAsset;
        if (map && map.isTileMap && z5.rooms(map).length) z5.author.setMode("");  // so that guards can be clicked
        try {
            timer = timer || z5.repeat(EVERY, look);
            timer.start();
        } catch (error) { /* without timers the selection is told when the panel is built */ }
    }

    tiled.activeAssetChanged.connect(look);
    tiled.assetAboutToBeClosed.connect(asset => {
        if (run && run.map === asset) cancel();
        if (last && last.map === asset) {
            last = null;
            newest = status = "";
        }
        panel.refresh();
    });

    z5.action({ id: "Zero5Assistant", text: "AI 助手…", anywhere: true, run: show });

    z5.assistant = { show, selection, describe: () => describe(active()), sharing, ask, load, compare, cancel, allowed, want: text => { goal = text; panel.refresh(); },
        toFiles: on => { files = on; panel.refresh(); }, news: () => news, running: () => !!run, last: () => last, status: () => status };
});
