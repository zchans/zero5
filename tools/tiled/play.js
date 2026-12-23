// Plays the map as it is in the editor, saved or not, and shows what happened.
//
// The map is only read: a copy goes to a folder in build/play, tools/level/play.py
// starts the game with it, and the editor stays usable meanwhile. So the file, the
// selection and the undo steps are the same afterwards.
var zero5 = zero5 || [];

zero5.push(function (z5) {
    const EVERY = 250;       // ms between two looks at the running game
    const FOLLOW = "";       // entrance: where the selection is
    let runs = [];           // also those that were told to stop and have not ended yet
    let last = null;         // the latest result, with its map
    let chosen = FOLLOW;
    let status = "";

    // --- entrance -------------------------------------------------------------------

    const isStart = object => object.className === "player_start";

    function starts(map) {
        const found = [];
        for (const room of z5.rooms(map))
            for (const object of z5.objects(room).filter(isStart))
                found.push({ id: z5.fullId(object), text: room.name + " · " + (object.name || object.property("id")) });
        return found;
    }

    // The selected spawn, else the one in the current room that is closest to the
    // selection, else the start of the level.
    function entrance(map) {
        if (chosen !== FOLLOW && starts(map).some(start => start.id === chosen)) return chosen;
        const object = map.selectedObjects.find(isStart) || map.selectedObjects[0];
        const room = z5.roomOf(object ? object.layer : map.currentLayer);
        if (!room) return map.property("start") || "";
        const near = z5.objects(room).filter(isStart);
        if (!near.length) throw new Error("房间「" + room.name + "」里没有出生点，先放一个，或在试玩面板里选入口");
        if (!object) return z5.fullId(near.find(start => z5.fullId(start) === map.property("start")) || near[0]);
        const distance = start => Math.hypot(start.x - object.x, start.y - object.y);
        return z5.fullId(near.reduce((best, start) => distance(start) < distance(best) ? start : best));
    }

    // --- the game -------------------------------------------------------------------

    // The same names as in play.py, which removes the oldest.
    function newFolder() {
        for (let time = new Date(); ; time = new Date(time.getTime() + 1)) {
            const digits = (value, count) => String(value).padStart(count, "0");
            const path = z5.path("build/play/" + time.getFullYear() + digits(time.getMonth() + 1, 2) + digits(time.getDate(), 2)
                + "-" + digits(time.getHours(), 2) + digits(time.getMinutes(), 2) + digits(time.getSeconds(), 2)
                + "-" + digits(time.getMilliseconds(), 3));
            if (File.exists(path)) continue;
            File.makePath(path);
            return path;
        }
    }

    function start(map) {
        const from = entrance(map);
        const folder = newFolder(), draft = folder + "/draft.tmj";
        const failed = tiled.mapFormat("json").write(map, draft);
        if (failed) throw new Error("写不了草稿的副本：" + failed);
        const name = map.fileName || "未保存的地图";
        const process = new Process();
        process.workingDirectory = z5.root;
        process.codec = "UTF-8";
        const own = process.getEnv("ZERO5_PYTHON");
        const pythons = own ? [[own]] : tiled.platform === "windows" ? [["py", "-3"], ["python"]] : [["python3"], ["python"]];
        const args = ["tools/level/play.py", draft, "--name", name, "--session", folder, "--tied", "--json"].concat(from ? ["--from", from] : []);
        if (!pythons.some(([program, ...first]) => process.start(program, first.concat(args))))
            throw new Error("没有找到 Python 3，用环境变量 ZERO5_PYTHON 指明位置后重开 Tiled");
        stop();
        runs.push({ map, from, process, out: "", err: "", stopped: false });
        say("正在试玩，从 " + (from || "关卡起点") + " 出发");
        watch();
    }

    // The game ends when the input of play.py closes. It still has to end by itself,
    // because a process that nothing refers to any more is killed.
    function stop() {
        for (const run of runs) {
            if (!run.stopped) run.process.closeWriteChannel();
            run.stopped = true;
        }
    }

    let timer = null;
    function watch() {
        if (!timer) {
            try {
                timer = Qt.createQmlObject("import QtQml 2.0; Timer { interval: " + EVERY + "; repeat: true }", tiled.mapEditor);
                timer.triggered.connect(look);
            } catch (error) {  // this Tiled comes without timers
                timer = { start: () => Qt.callLater(function next() {
                    if (runs.length) runs[0].process.waitForFinished(20);
                    look();
                    if (runs.length) Qt.callLater(next);
                }), stop: () => {} };
            }
        }
        timer.start();
    }

    function look() {
        for (const run of runs.slice()) {
            run.out += run.process.readStdOut();
            run.err += run.process.readStdErr();
            let result = null;
            if (run.out.endsWith("\n")) result = JSON.parse(run.out);
            else if (run.process.exitCode)
                result = { ok: false, text: "试玩程序没有运行", errors: [{ text: run.err.trim().split("\n").pop() || "代码 " + run.process.exitCode }] };
            if (!result) continue;
            runs.splice(runs.indexOf(run), 1);
            finish(run, result);
        }
        if (!runs.length) timer.stop();
    }

    function finish(run, result) {
        tiled.log("Zero5 " + result.text + (result.digest ? "，" + result.digest : "") + (result.session ? "，" + result.session : ""));
        if (runs.some(other => !other.stopped)) return;  // a newer one took its place
        const moments = (result.errors || []).concat(result.hits || [], result.deaths || [], (result.notes || []).map(text => ({ text })));
        last = { map: run.map, result, moments, index: 0 };
        if (tiled.openAssets.includes(run.map) && tiled.activeAsset !== run.map) tiled.activeAsset = run.map;
        say(result.text);
        if (moments.length && !panel) show();
    }

    // --- showing where something happened ------------------------------------------------

    function locate(moment) {
        const map = last.map;
        if (!tiled.openAssets.includes(map)) throw new Error("试玩的地图已经关闭");
        tiled.activeAsset = map;
        const id = moment.by || moment.object;
        const object = id ? z5.find(map, id) : null;
        const room = object ? z5.roomOf(object.layer)
            : z5.rooms(map).find(r => r.property("id") === moment.room) || null;
        if (!object && !room) throw new Error(id ? id + " 已经不在地图里" : "这一条没有对应的位置");
        map.currentLayer = object ? object.layer : room;
        map.selectedObjects = object ? [object] : [];
        // Between the player and what hit it; the two are never far apart.
        const points = moment.player ? [{ x: moment.player[0], y: moment.player[1] }] : [];
        if (object) points.push({ x: object.x, y: object.y });
        if (!points.length) points.push({ x: room.property("width") / 2, y: room.property("height") / 2 });
        const middle = key => points.reduce((sum, point) => sum + point[key], 0) / points.length;
        const canvas = tiled.mapEditor.currentMapView;
        if (canvas.scale < 1) canvas.scale = 1;
        canvas.centerOn(room.offset.x + middle("x"), room.offset.y + middle("y"));
    }

    // --- panel --------------------------------------------------------------------------

    let panel = null, corner = Qt.rect(80, 120, 380, 240), waiting = false, shown = "";
    const active = () => tiled.activeAsset && tiled.activeAsset.isTileMap ? tiled.activeAsset : null;
    const choices = map => [{ id: FOLLOW, text: "跟随选区" }].concat(map ? starts(map) : []);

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

    // Shows a mistake in the panel instead of in a box that has to be closed.
    const attempt = run => () => {
        try { run(); } catch (error) { say(error.message); }
    };

    function build() {
        if (!panel) return;
        const map = active(), entries = choices(map);
        shown = JSON.stringify(entries);
        panel.clear();
        panel.newRowMode = Dialog.ManualRows;
        const button = (text, run) => {
            const made = panel.addButton(text);
            made.autoDefault = false;  // else Enter in any field presses it
            made.clicked.connect(attempt(run));
        };
        const combo = (label, texts, index, pick) => {
            panel.addLabel(label);
            const made = panel.addComboBox("", texts);
            made.currentIndex = Math.max(0, index);
            made.currentIndexChanged.connect(() => pick(made.currentIndex));
            panel.addNewRow();
        };
        combo("入口", entries.map(entry => entry.text), entries.findIndex(entry => entry.id === chosen), index => { chosen = entries[index].id; });
        button("从这里试玩", () => {
            if (!active()) throw new Error("先打开一张地图");
            start(active());
        });
        if (runs.some(run => !run.stopped)) button("结束试玩", stop);
        panel.addNewRow();
        panel.addLabel(status || "在游戏里按 F5 从入口重来，F10 返回编辑器").wordWrap = true;
        panel.addNewRow();
        if (last && last.moments.length) {
            combo("经过", last.moments.map(moment => moment.text), last.index, index => { last.index = index; });
            button("在地图上定位", () => locate(last.moments[last.index]));
        }
    }

    function show() {
        if (!panel) {
            panel = new Dialog("Zero5 试玩");
            panel.minimumWidth = 380;
            panel.geometry = corner;
            panel.finished.connect(() => {  // Tiled deletes a dialog that is closed
                const { x, y, width, height } = panel.geometry;
                corner = Qt.rect(x, y, width, height);
                panel = null;
            });
        }
        panel.show();
        build();
    }

    let watched = null;
    const changed = () => { if (panel && JSON.stringify(choices(active())) !== shown) refresh(); };
    function follow() {
        try { if (watched) watched.selectedObjectsChanged.disconnect(changed); } catch (error) { /* closed */ }
        watched = active();
        if (watched) watched.selectedObjectsChanged.connect(changed);
        changed();
    }
    tiled.activeAssetChanged.connect(follow);
    follow();

    z5.action({ id: "Zero5Play", text: "从这里试玩", shortcut: "F9", menus: ["Map", "MapView.Objects"], run: start });
    z5.action({ id: "Zero5PlayPanel", text: "试玩面板…", anywhere: true, run: show });

    z5.play = { starts, entrance, start, stop, locate, show, choose: id => { chosen = id; refresh(); },
        running: () => runs.length, last: () => last, status: () => status };
});
