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

    function start(map) {
        const from = entrance(map);
        const run = z5.run({
            program: "play.py", name: "试玩程序", folder: "play", map: map,
            args: folder => ["--session", folder].concat(from ? ["--from", from] : []),
            done: result => {
                runs.splice(runs.indexOf(run), 1);
                finish(run, result);
            }
        });
        stop();
        runs.push(newest = run);
        say("正在试玩，从 " + (from || "关卡起点") + " 出发");
    }

    const stop = () => runs.forEach(run => run.stop());

    function finish(run, result) {
        tiled.log("Zero5 " + result.text + (result.digest ? "，" + result.digest : "") + (result.session ? "，" + result.session : ""));
        if (run !== newest) return;  // a newer one took its place
        const found = (result.errors || []).concat(result.hits || [], result.deaths || []);
        const moments = found.concat((result.notes || []).map(text => ({ text })));
        last = { map: run.map, result, moments, index: 0 };
        if (tiled.openAssets.includes(run.map) && tiled.activeAsset !== run.map) tiled.activeAsset = run.map;
        say(result.text);
        if (found.length && !panel) show();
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

    let panel = null, waiting = false, shown = "";
    let corner = Qt.rect(376, 440, 380, 240);  // right of the level panel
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
            return made;
        };
        const combo = (label, texts, index, pick) => {
            if (label) panel.addLabel(label);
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
        const playing = runs.some(run => !run.stopped);
        if (playing) button("结束试玩", stop);
        panel.addNewRow();
        panel.addLabel(status || "在游戏里按 F5 从入口重来，F10 返回编辑器").wordWrap = true;
        panel.addNewRow();
        if (last && last.moments.length && !playing) {
            // The box cuts long texts, so the chosen one is repeated below it.
            combo("", last.moments.map((moment, i) => (i + 1) + "/" + last.moments.length + "  " + moment.text), last.index, index => {
                last.index = index;
                choose();
            });
            const whole = panel.addLabel("");
            whole.wordWrap = true;
            panel.addNewRow();
            const find = button("在地图上定位", () => locate(last.moments[last.index]));
            const choose = () => {
                const moment = last.moments[last.index];
                whole.text = moment.text;
                find.enabled = !!(moment.by || moment.object || moment.room);
            };
            choose();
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
        panel.raise();
        build();
    }

    let watched = null;
    // Later, because Tiled takes a deleted object out of the selection before it goes. An
    // undo is only noticed when the map is as saved again, or with the next selection.
    const changed = () => Qt.callLater(() => { if (panel && JSON.stringify(choices(active())) !== shown) refresh(); });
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
    z5.action({ id: "Zero5PlayPanel", text: "试玩面板…", anywhere: true, run: show });

    z5.play = { starts, entrance, start, stop, locate, show, choose: id => { chosen = id; refresh(); },
        running: () => runs.length, last: () => last, status: () => status };
});
