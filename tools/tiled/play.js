// Plays the map as it is in the editor, saved or not, and shows what happened.
//
// The map is only read: tools/level/play.py starts the game with a copy, and the
// editor stays usable meanwhile. So the file, the selection and the undo steps are the
// same afterwards.
var zero5 = zero5 || [];

zero5.push(function (z5) {
    const FOLLOW = "";       // entrance: where the selection is
    let runs = [];           // also those that were told to stop and have not ended yet
    let newest = null;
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
    // selection, else the start of the level. Objects stay selected when another room is
    // picked in Layers; then the room counts. A terrain layer is not such a choice, because
    // the placing tool makes the one under the mouse the current layer.
    function entrance(map) {
        if (chosen !== FOLLOW && starts(map).some(start => start.id === chosen)) return chosen;
        const layer = map.currentLayer, here = z5.roomOf(layer);
        const objects = map.selectedObjects.filter(object => !here || layer.isTileLayer || z5.roomOf(object.layer) === here);
        const object = objects.find(isStart) || objects[0];
        const room = object ? z5.roomOf(object.layer) : here;
        if (!room) return map.property("start") || "";
        const near = z5.objects(room).filter(isStart);
        if (!near.length) throw new Error("房间「" + room.name + "」里没有出生点，先放一个，或在试玩面板里选入口");
        if (!object) return z5.fullId(near.find(start => z5.fullId(start) === map.property("start")) || near[0]);
        const distance = start => Math.hypot(start.x - object.x, start.y - object.y);
        return z5.fullId(near.reduce((best, start) => distance(start) < distance(best) ? start : best));
    }

    // --- the game -------------------------------------------------------------------

    // `draft` is a file to play instead of the map, such as a plan for it, and `name` what it is called.
    function start(map, draft = "", name = "") {
        const from = entrance(map);
        const run = z5.run({
            program: "play.py", name: "试玩程序", folder: "play", map, draft,
            args: folder => ["--session", folder].concat(from ? ["--from", from] : []),
            done: result => {
                runs.splice(runs.indexOf(run), 1);
                finish(run, result);
            }
        });
        stop();
        runs.push(newest = run);
        newest.name = name;
        say("正在试玩" + name + "，从 " + (from || "关卡起点") + " 出发");
    }

    const stop = () => runs.forEach(run => run.stop());

    function finish(run, result) {
        tiled.log("Zero5 " + result.text + (result.digest ? "，" + result.digest : "") + (result.session ? "，" + result.session : ""));
        if (run !== newest) return;  // a newer one took its place
        const errors = result.errors || [], hurt = (result.hits || []).concat(result.deaths || []), found = errors.concat(hurt);
        const told = hurt.concat(result.events || []).map((moment, i) => ({ moment, i }))
            .sort((a, b) => a.moment.tick - b.moment.tick || a.i - b.i).map(entry => entry.moment);
        const moments = errors.concat(told, (result.notes || []).map(text => ({ text })));
        last = { map: run.map, name: run.name, result, moments, index: Math.max(0, moments.indexOf(found[0])) };
        if (tiled.openAssets.includes(run.map) && tiled.activeAsset !== run.map) tiled.activeAsset = run.map;
        say((run.name ? run.name + "　" : "") + result.text);
        if (found.length && !panel.visible()) panel.show();
        if (z5.review) z5.review.refresh();  // its plans can be played with these keys now
    }

    // --- showing where something happened ------------------------------------------------

    function locate(moment) {
        const map = last.map;
        if (!tiled.openAssets.includes(map)) throw new Error("试玩的地图已经关闭");
        const id = moment.by || moment.object;
        if (!id && !moment.room) throw new Error("这一条没有对应的位置");
        tiled.activeAsset = map;
        // Between the player and what hit it; the two are never far apart.
        z5.reveal(map, { ids: id ? [id] : [], tiled_id: moment.tiled_id, room: moment.room, near: moment.player ? [moment.player] : [] });
    }

    // --- panel --------------------------------------------------------------------------

    const panel = z5.panel({ title: "Zero5 试玩", at: [444, 440], width: 380, build, failed: say });  // right of the panels for levels and plans
    const { refresh } = panel;
    let shown = "";
    const active = () => tiled.activeAsset && tiled.activeAsset.isTileMap ? tiled.activeAsset : null;
    const choices = map => [{ id: FOLLOW, text: "跟随选区" }].concat(map ? starts(map) : []);

    function say(text) {
        status = text;
        refresh();
    }

    function build({ dialog, button, label, row }) {
        const map = active(), entries = choices(map);
        shown = JSON.stringify(entries);
        const combo = (name, texts, index, pick) => {
            if (name) dialog.addLabel(name);
            const made = dialog.addComboBox("", texts);
            made.currentIndex = Math.max(0, index);
            made.currentIndexChanged.connect(() => pick(made.currentIndex));
            row();
        };
        combo("入口", entries.map(entry => entry.text), entries.findIndex(entry => entry.id === chosen), index => { chosen = entries[index].id; });
        button("从这里试玩", () => {
            if (!active()) throw new Error("先打开一张地图");
            start(active());
        });
        const playing = runs.some(run => !run.stopped);
        if (playing) button("结束试玩", stop);
        row();
        label(status || "在游戏里按 F5 从入口重来，F10 返回编辑器");
        if (last && last.moments.length && !playing) {
            // The box cuts long texts, so the chosen one is repeated below it.
            combo("", last.moments.map((moment, i) => (i + 1) + "/" + last.moments.length + "  " + moment.text), last.index, index => {
                last.index = index;
                choose();
            });
            const whole = label("");
            const find = button("在地图上定位", () => locate(last.moments[last.index]));
            if (last.name) {
                row();
                label("试的是" + last.name + "，定位到的是它现在在地图里的位置");
            }
            const choose = () => {
                const moment = last.moments[last.index];
                whole.text = z5.plain(moment.text);
                find.enabled = !!(moment.by || moment.object || moment.room);
            };
            choose();
        }
    }

    let watched = null;
    // Later, because Tiled takes a deleted object out of the selection before it goes. An
    // undo is only noticed when the map is as saved again, or with the next selection.
    const changed = () => Qt.callLater(() => { if (panel.visible() && JSON.stringify(choices(active())) !== shown) refresh(); });
    function follow() {
        try {
            if (watched) for (const signal of ["selectedObjectsChanged", "modifiedChanged"]) watched[signal].disconnect(changed);
        } catch (error) { /* closed */ }
        watched = active();
        if (watched) for (const signal of ["selectedObjectsChanged", "modifiedChanged"]) watched[signal].connect(changed);
        changed();
    }
    tiled.activeAssetChanged.connect(follow);
    follow();

    z5.action({ id: "Zero5Play", text: "从这里试玩", shortcut: "F9", menus: ["Map", "MapView.Objects"], run: start });
    z5.action({ id: "Zero5PlayPanel", text: "试玩面板…", anywhere: true, run: panel.show });

    z5.play = { starts, entrance, start, stop, locate, show: panel.show, choose: id => { chosen = id; refresh(); },
        running: () => runs.length, last: () => last, status: () => status };
});
