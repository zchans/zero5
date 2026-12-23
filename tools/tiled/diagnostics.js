// Checks the layout of the map as it is in the editor, saved or not. The findings of
// tools/level/check.py are listed in a panel; one that is clicked is shown on the canvas.
// The map is only read, so problems never keep anyone from saving a draft.
var zero5 = zero5 || [];

zero5.push(function (z5) {
    const PAGE = 5;       // findings that are listed at once
    const LONGEST = 30;   // letters on a button; the whole text stands below the list
    const EVERY = 800;    // ms between two looks at whether the map is as it was checked
    const STALE = 0xb0b0b0;
    const LEVELS = { error: "错误", fail: "不合规则", risk: "风险", note: "提示" };
    const COLORS = { fail: 0xff4a4a, risk: 0xffa928, note: 0x7fb8ff };
    const ROLES = { view: 0xffffff, patrol: 0xffa928, player: 0x4de0ff, shot: 0xfff04d };  // "bad" has that of the level

    let run = null;
    let last = null;      // { map, content, result, entries }
    let chosen = -1, page = 0;
    let status = "";
    let stale = false, looked = 0;

    // --- the check ------------------------------------------------------------------

    function start(map) {
        stop();
        const content = z5.content(map);
        const mine = run = z5.run({ program: "check.py", name: "检查程序", folder: "check", map, done: result => {
            if (run !== mine) return;  // a newer one took its place
            run = null;
            finish(map, content, result);
        } });
        say("正在检查……");
        show();
    }

    function stop() {
        if (run) run.stop();
        run = null;
    }

    function finish(map, content, result) {
        tiled.log("Zero5 " + result.text + (result.digest ? "，" + result.digest : ""));
        if (!tiled.openAssets.includes(map)) return say("检查的地图已经关闭");
        const errors = (result.errors || []).map(error => {
            const who = [error.name, error.object && error.object.split(".")[1]].filter(part => part).join(" ") || error.room;
            return Object.assign({ level: "error", title: (who ? who + "：" : "") + (error.message || error.text) }, error);
        });
        last = { map, content, result, entries: errors.concat(result.findings || []) };
        chosen = -1;
        page = 0;
        compare();
        watch(true);
        say(result.text);
        redraw();
    }

    let timer = null;
    function watch(on) {
        try {
            timer = timer || z5.repeat(EVERY, look);
            if (on) timer.start(); else timer.stop();
        } catch (error) { /* without timers it is seen when the mouse moves */ }
    }

    // Whether the map was changed since. Undoing the change makes the findings fit again.
    function compare() {
        const was = stale;
        stale = !!last && z5.content(last.map) !== last.content;
        looked = Date.now();
        return stale !== was;
    }

    // Tiled does not tell about every change, and never about undo.
    function look() {
        if (!last || Date.now() - looked < EVERY || !compare()) return;
        refresh();
        redraw();
    }

    // The results go with the map.
    function forget(asset) {
        if (!last || asset !== last.map) return;
        last = null;
        chosen = -1;
        compare();
        watch(false);
        say("");
    }

    // --- on the canvas ----------------------------------------------------------------

    // [x, y, width, height, color, how strong it is filled], drawn by the tool of author.js.
    z5.marks = function (map, room) {
        if (!last || last.map !== map) return [];
        look();
        const found = [];
        last.entries.forEach((entry, index) => {
            if (entry.room !== room.property("id")) return;
            for (const [role, x, y, w, h] of entry.marks || []) {
                if (role !== "bad" && index !== chosen) continue;
                found.push([x, y, w, h, stale ? STALE : ROLES[role] || COLORS[entry.level], role === "view" ? 0 : index === chosen ? 90 : 40]);
            }
        });
        return found;
    };

    const redraw = () => { if (z5.author) z5.author.redraw(); };

    function pick(index) {
        const entry = last.entries[index];
        chosen = index;
        page = Math.floor(index / PAGE);
        refresh();
        const ids = entry.objects || (entry.object ? [entry.object] : []);
        if (!ids.length && !entry.room && !entry.tiled_id) return;  // about the whole map
        tiled.activeAsset = last.map;
        // The marks only show with the tool, and while a tile layer is current.
        const terrain = room => z5.layer(room, "terrain") || room;
        z5.reveal(last.map, { ids, tiled_id: entry.tiled_id, room: entry.room, at: entry.at, layer: terrain });
        if (z5.author) z5.author.setMode("");
        redraw();
    }

    // --- panel --------------------------------------------------------------------------

    let panel = null, waiting = false;
    const LOWEST = 200;  // it grows with what is in it
    let corner = Qt.rect(396, 420, 400, LOWEST);  // next to the level panel; the edges of the playtest panel stay visible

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

    function build() {
        if (!panel) return;
        panel.clear();
        panel.newRowMode = Dialog.ManualRows;
        const button = (text, act) => {
            const made = panel.addButton(text);
            made.autoDefault = false;  // else Enter in any field presses it
            made.clicked.connect(() => {
                try { act(); } catch (error) { say(error.message); }
            });
            return made;
        };
        const label = text => {
            panel.addLabel(text).wordWrap = true;
            panel.addNewRow();
        };
        button("检查关卡", () => {
            const map = tiled.activeAsset;
            if (!map || !map.isTileMap) throw new Error("先打开一张地图");
            start(map);
        });
        panel.addNewRow();
        const listed = last && !run;
        label((listed && stale ? "地图改过了，按 F7 重新检查。上次的结果：" : "") + (status || "检查守卫的位置、同屏人数和落点，不改地图"));
        if (!listed) return fit();
        if (tiled.activeAsset !== last.map) label("以下是 " + (FileInfo.fileName(last.map.fileName) || "未保存的地图") + " 的结果");
        const pages = Math.ceil(last.entries.length / PAGE);
        for (let i = page * PAGE; i < Math.min(last.entries.length, (page + 1) * PAGE); i++) {
            const { level, title } = last.entries[i];
            button((i === chosen ? "▶ " : "") + LEVELS[level] + "　" + (title.length > LONGEST ? title.slice(0, LONGEST - 1) + "…" : title), () => pick(i));
            panel.addNewRow();
        }
        if (pages > 1) {
            const turn = by => () => { page += by; refresh(); };
            button("上一页", turn(-1)).enabled = page > 0;
            button("下一页", turn(1)).enabled = page < pages - 1;
            panel.addLabel((page + 1) + " / " + pages);
            panel.addNewRow();
        }
        if (chosen >= 0) label(last.entries[chosen].text);
        fit();
    }

    // A dialog only grows by itself.
    function fit() {
        const { x, y, width } = panel.geometry;
        panel.geometry = Qt.rect(x, y, width, LOWEST);
    }

    function show() {
        if (!panel) {
            panel = new Dialog("Zero5 检查");
            panel.minimumWidth = 400;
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
        compare();
        refresh();
    });
    tiled.assetAboutToBeClosed.connect(forget);

    z5.action({ id: "Zero5Check", text: "检查关卡", shortcut: "F7", run: start });
    z5.action({ id: "Zero5CheckPanel", text: "检查面板…", anywhere: true, run: show });

    const cancel = () => {
        if (!run) return;
        stop();
        say("检查已停止");
    };
    z5.diagnostics = { start, stop: cancel, show, pick, running: () => !!run, last: () => last, status: () => status,
        stale: () => stale, chosen: () => chosen };
});
