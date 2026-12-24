// Entry of the Zero5 extension for Tiled 1.12.
//
// Tiled runs the files of this folder in the order of their names. Only `var`
// globals are shared between them, so every feature file starts like this and may
// run before or after this one:
//
//   var zero5 = zero5 || [];
//   zero5.push(function (z5) {
//       z5.action({ id: "Zero5Count", text: "数一数房间", run: map => { ... } });
//   });
//
// An installer that throws is reported in the console and does not stop the others.
var zero5 = zero5 || [];

(function () {
    const waiting = zero5;
    const z5 = {};
    let added = [];

    // --- files ------------------------------------------------------------------

    z5.root = FileInfo.cleanPath(FileInfo.path(FileInfo.canonicalPath(__filename)) + "/../..");
    z5.path = relative => z5.root + "/" + relative;
    z5.read = function (path) {
        const file = new TextFile(path, TextFile.ReadOnly);
        try { return file.readAll(); } finally { file.close(); }
    };

    // --- talking to the person; tests replace these ------------------------------

    z5.tell = text => tiled.alert(text, "Zero5");
    z5.ask = text => tiled.confirm(text, "Zero5");
    // For a label with words that somebody else wrote. It would take <b> or &lt; for HTML and
    // make the panel as wide as the longest word.
    z5.plain = text => String(text).replace(/</g, "＜").replace(/&/g, "＆").replace(/[!-~]{30}/g, "$&\u200b");

    // Makes a dialog that was just filled as low as it can be. By itself it only grows, and
    // spreads what is left over its rows, so that buttons move away from the mouse. A few
    // times, because it still has the height of what was in it before until it is laid out.
    z5.shrink = (dialogNow, times = 5) => Qt.callLater(() => {
        const dialog = dialogNow();
        if (!dialog) return;
        dialog.geometry = Qt.rect(dialog.geometry.x, dialog.geometry.y, dialog.geometry.width, 40);
        if (times > 1) z5.shrink(dialogNow, times - 1);
    });
    // Text over a whole row. Without a width of its own its height is that of a narrower one.
    z5.wrap = (label, width) => {
        label.wordWrap = true;
        label.minimumWidth = width - 24;
        return label;
    };

    // A window that is built again whenever what it tells has changed, and that is only as
    // high as its content. Fields: title, at, width, failed(error text of a button), and
    // build(ui), where ui has the dialog and short ways to fill it row by row. Of panels with
    // the same `at` only the last one shown is open.
    const places = {};
    z5.panel = function ({ title, at: [x, y], width, build, failed }) {
        const place = x + "," + y;
        let dialog = null, waiting = false, corner = Qt.rect(x, y, width, 40);
        const ui = {
            row: () => dialog.addNewRow(),
            label: text => {
                const made = z5.wrap(dialog.addLabel(z5.plain(text)), width);
                dialog.addNewRow();
                return made;
            },
            button: (text, act, enabled = true) => {
                const made = dialog.addButton(z5.plain(text));
                made.autoDefault = false;  // else Enter in any field presses it
                made.enabled = enabled;
                made.clicked.connect(() => { try { act(); } catch (error) { failed(error.message); } });
                return made;
            },
            // A list of [value, text], and a whole number. What their signals pass on is text.
            choice: (label, options, value, save, enabled = true) => {
                const made = dialog.addComboBox(label, options.map(option => option[1]));
                made.currentIndex = options.findIndex(option => option[0] === value);
                made.enabled = enabled;
                made.currentIndexChanged.connect(() => {
                    const chosen = options[made.currentIndex];
                    if (chosen && chosen[0] !== value) try { save(chosen[0]); } catch (error) { failed(error.message); }
                });
                return made;
            },
            number: (label, { min, max, suffix }, value, save, enabled = true) => {
                const made = dialog.addNumberInput(label);
                made.decimals = 0;
                made.minimum = min;
                made.maximum = max;
                made.suffix = suffix;
                made.keyboardTracking = false;  // one change per value, not per digit
                made.value = value;
                made.enabled = enabled;
                made.valueChanged.connect(() => { try { save(made.value); } catch (error) { failed(error.message); } });
                return made;
            }
        };
        function fill() {
            if (!dialog) return;
            dialog.clear();
            dialog.newRowMode = Dialog.ManualRows;
            ui.dialog = dialog;
            build(ui);
            z5.shrink(() => dialog);
        }
        const panel = {
            visible: () => !!dialog,
            // Later, because this can come from a button of the panel itself.
            close: () => Qt.callLater(() => { if (dialog && places[place] !== panel) dialog.close(); }),
            corner: () => dialog ? dialog.geometry : corner,
            // Not at once: building removes the widget whose signal is being handled.
            refresh: () => {
                if (waiting || !dialog) return;
                waiting = true;
                Qt.callLater(() => {
                    waiting = false;
                    fill();
                });
            },
            show: () => {
                const other = places[place];
                places[place] = panel;
                if (other && other !== panel) {
                    if (!dialog) corner = other.corner();
                    other.close();
                }
                if (!dialog) {
                    dialog = new Dialog(title);
                    dialog.minimumWidth = width;
                    dialog.geometry = corner;
                    dialog.finished.connect(() => {  // Tiled deletes a dialog that is closed
                        const { x, y, width, height } = dialog.geometry;
                        corner = Qt.rect(x, y, width, height);
                        dialog = null;
                    });
                }
                dialog.show();
                dialog.raise();
                fill();
            }
        };
        return panel;
    };

    // --- menu -------------------------------------------------------------------

    // Fields: id, text, run(map); optional shortcut, menus (default ["Map"]) and
    // anywhere (true: also without an open map).
    z5.action = function (spec) {
        const action = tiled.registerAction(spec.id, function () {
            const asset = tiled.activeAsset;
            const map = asset && asset.isTileMap ? asset : null;
            if (!map && !spec.anywhere) return;
            try {
                spec.run(map);
            } catch (error) {
                tiled.error("Zero5 " + spec.id + ": " + error + "\n" + error.stack);
                z5.tell("「" + spec.text + "」没有完成：" + (error.message || error));
            }
        });
        action.text = spec.text;
        if (spec.shortcut) action.shortcut = spec.shortcut;
        added.push(spec);
        return action;
    };

    function install(installer) {
        added = [];
        try {
            installer(z5);
        } catch (error) {
            tiled.error("Zero5: " + error + "\n" + error.stack);
        }
        // The actions of one file stand together, below a line.
        const menus = {};
        for (const spec of added)
            for (const menu of spec.menus || ["Map"])
                (menus[menu] = menus[menu] || [{ separator: true }]).push({ action: spec.id });
        for (const menu in menus) tiled.extendMenu(menu, menus[menu]);
    }

    // --- type registry -----------------------------------------------------------

    // catalog.json merged with its modules, as tools/level/catalog.py does it. That
    // program also checks the files; here only what cannot be merged is left out.
    let registry = null;
    z5.broken = [];  // about files that were left out, for people to read
    z5.reload = () => { registry = null; };
    z5.registry = function () {
        if (registry) return registry;
        z5.broken = [];
        const leave = (name, why) => z5.broken.push("类型模块 " + name + " 没有完全载入，用 catalog.py 检查：" + why);
        const folder = z5.path("tools/level");
        const data = JSON.parse(z5.read(folder + "/catalog.json"));
        const modules = {};
        for (const name of File.exists(folder + "/modules") ? File.directoryEntries(folder + "/modules", File.Files, File.Name).sort() : []) {
            if (!name.endsWith(".json")) continue;
            try {
                modules[name] = JSON.parse(z5.read(folder + "/modules/" + name)) || {};
            } catch (error) {
                leave(name, error.message);
            }
        }
        for (const name in modules)
            for (const table of ["units", "layers", "terrain", "templates", "kinds"])
                data[table] = Object.assign(data[table] || {}, modules[name][table]);
        for (const name in modules)
            for (const target in modules[name].extend || {}) {
                const extended = target === "room" || target === "level" ? data[target] : data.kinds[target];
                if (extended) Object.assign(extended.properties, modules[name].extend[target]);
                else leave(name, "没有类型 " + target);
            }
        for (const name in data.kinds)
            for (const key in data.kinds[name].properties) {
                const spec = data.kinds[name].properties[key];
                if (spec.values !== "templates") continue;
                spec.values = Object.keys(data.templates).filter(t => data.templates[t].kind === name).sort();
                spec.labels = {};
                for (const t of spec.values) spec.labels[t] = data.templates[t].label;
            }
        return registry = data;
    };

    // --- reading and changing a map ----------------------------------------------

    // Positions are those of the format: whole px from the top left of the room.
    // A room group without a size is no room yet; `unsized` finds those.
    const roomGroup = layer => !!layer && layer.isGroupLayer && layer.className === "room";
    const sized = layer => ["width", "height"].every(key => typeof layer.property(key) === "number" && layer.property(key) > 0);
    z5.rooms = map => map.layers.filter(layer => roomGroup(layer) && sized(layer));
    z5.unsized = map => map.layers.filter(layer => roomGroup(layer) && !sized(layer));
    // Layers that slipped out of their room, or rooms into another, when moved in Tiled's list.
    z5.stray = map => {
        const found = map.layers.filter(layer => !roomGroup(layer))
            .map(layer => "「" + layer.name + "」不在任何房间里，用撤销退回，或在 Layers 里拖回房间");
        for (const room of map.layers.filter(roomGroup)) for (const layer of room.layers)
            if (roomGroup(layer)) found.push("房间「" + layer.name + "」掉进了房间「" + room.name + "」，用撤销退回，或在 Layers 里拖出来");
        return found;
    };
    z5.layer = (room, name) => room.layers.find(layer => layer.className === name) || null;
    z5.roomOf = function (layer) {
        while (layer && layer.parentLayer) layer = layer.parentLayer;
        return roomGroup(layer) && sized(layer) ? layer : null;
    };
    z5.kind = object => z5.registry().kinds[object.className] || null;
    z5.objects = function (room) {
        const found = [];
        for (const layer of room.layers) if (layer.isObjectLayer) found.push(...layer.objects);
        return found;
    };
    z5.fullId = object => z5.roomOf(object.layer).property("id") + "." + object.property("id");
    z5.find = (map, id) => {
        for (const room of z5.rooms(map)) for (const object of z5.objects(room)) if (z5.fullId(object) === id) return object;
        return null;
    };
    // Tiled lets a script change a locked layer, so whoever changes a map asks first.
    z5.locked = function (layer) {
        for (; layer; layer = layer.parentLayer) if (layer.locked) return true;
        return false;
    };
    z5.value = function (object, key) {
        const value = object.property(key);
        return value === undefined ? z5.kind(object).properties[key].default : value;
    };
    // A value that equals the default is not kept in the map.
    z5.setValue = function (object, key, value) {
        if (value === z5.kind(object).properties[key].default) object.removeProperty(key);
        else object.setProperty(key, value);
    };
    // The kinds that a property can name, and what follows a number for people to read.
    z5.refs = spec => [].concat(spec.ref || []);
    z5.unit = spec => ({ px: " px", tick: " 帧", percent: " %", px_s: " px/s", hp: " 点" })[spec.unit] || "";
    // Places in the map that name this object, for people to read.
    z5.references = function (map, id) {
        const found = map.property("start") === id ? [{ object: null, text: "关卡起点" }] : [];
        for (const room of z5.rooms(map))
            for (const object of z5.objects(room)) {
                const kind = z5.kind(object);
                for (const key in kind ? kind.properties : {})
                    if (kind.properties[key].ref && z5.value(object, key) === id)
                        found.push({ object, text: (object.name ? object.name + "（" + z5.fullId(object) + "）" : z5.fullId(object)) + "的“" + kind.properties[key].label + "”" });
            }
        return found;
    };

    // Everything that the export reads, to see whether a map is as it was. Where a room is
    // on the canvas does not matter.
    z5.content = function (map) {
        const cells = (room, layer) => {
            const width = Math.ceil(room.property("width") / map.tileWidth), height = Math.ceil(room.property("height") / map.tileHeight);
            let hash = 0;
            for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
                const cell = layer.cellAt(x, y);
                const turned = cell.empty ? 0 : cell.flippedHorizontally + 2 * cell.flippedVertically + 4 * cell.flippedAntiDiagonally;
                hash = (hash * 31 + 8 * (cell.tileId + 2) + turned) | 0;
            }
            return hash;
        };
        return JSON.stringify([map.properties(), z5.rooms(map).map(room => [room.name, room.properties(),
            room.layers.map(layer => [layer.className, layer.offset.x, layer.offset.y, layer.isTileLayer ? cells(room, layer) : 0]),
            z5.objects(room).map(o => [o.name, o.className, o.x, o.y, o.width, o.height, o.rotation, o.shape, o.properties()])])]);
    };

    // Shows something in the open map: selects objects, by `ids` or Tiled's own number
    // because copies share an id, else goes to the `room`. The middle of the view is `at`, a
    // point of the room, else between the objects and what is `near`. `layer(room)` tells
    // which layer is the current one afterwards.
    z5.reveal = function (map, { ids = [], tiled_id, room, at, near = [], layer }) {
        const objects = tiled_id ? [].concat(...z5.rooms(map).map(z5.objects)).filter(object => object.id === tiled_id)
            : ids.map(id => z5.find(map, id)).filter(object => object);
        const place = objects.length ? z5.roomOf(objects[0].layer)
            : z5.rooms(map).concat(z5.unsized(map)).find(r => r.property("id") === room);
        if (!objects.length && (ids.length || tiled_id || !place)) throw new Error((ids.join("、") || "房间 " + room) + " 已经不在地图里");
        map.selectedObjects = objects;  // first, because it changes the current layer
        map.currentLayer = layer ? layer(place) : objects.length ? objects[0].layer : place;
        const all = at ? [at] : near.concat(objects.map(object => [object.x, object.y]));
        if (!all.length) all.push([(place.property("width") || 0) / 2, (place.property("height") || 0) / 2]);
        const middle = axis => all.reduce((sum, point) => sum + point[axis], 0) / all.length;
        const canvas = tiled.mapEditor.currentMapView;
        if (canvas.scale < 1) canvas.scale = 1;
        canvas.centerOn(place.offset.x + middle(0), place.offset.y + middle(1));
    };

    // Shows a rectangle of the canvas whole. Tiled itself zooms far into a map without tiles.
    z5.overview = function (x, y, width, height) {
        const canvas = tiled.mapEditor.currentMapView;
        if (!canvas) return;
        // The canvas of a map just opened has its size only later.
        Qt.callLater(() => {
            canvas.scale = Math.max(0.25, Math.min(720 / width, 480 / height, 2));
            canvas.centerOn(x + width / 2, y + height / 2);
        });
    };

    // --- tools and what they draw ---------------------------------------------------

    // By name, because Tiled hands out another object for the same tool every time.
    z5.inHand = function (tool) {
        const used = tiled.mapEditor.selectedTool;
        return !!used && used.name === tool.name;
    };
    // Again a few moments later: when the current layer has changed, Tiled goes back to the
    // tool that was used on that kind of layer, but not at once.
    let wanted = "";
    z5.take = function (id, tool, times = 5) {
        wanted = id;
        (function next() {
            if (wanted !== id) return;  // another one was taken since
            if (!z5.inHand(tool)) tiled.trigger(id);
            if (--times > 0) Qt.callLater(next);
        })();
    };

    // Numbers in pictures: five rows of three px, each digit here holds the bits of one.
    const GLYPHS = ["75557", "26227", "71747", "71717", "55711", "74717", "74757", "71111", "75757", "75717"];

    // A picture to draw into, of a part of the canvas. Positions are px from the corner of the
    // room whose tile layer is the current one; those of the part are multiples of the cell.
    // Colors are 0xAARRGGBB.
    z5.picture = function (left, top, width, height) {
        const pixels = new Uint32Array(width * height);
        const inside = (value, high) => Math.max(0, Math.min(high, Math.round(value)));
        const fill = (x, y, w, h, color) => {
            const x0 = inside(x - left, width), x1 = inside(x + w - left, width), y1 = inside(y + h - top, height);
            for (let row = inside(y - top, height); row < y1; row++) pixels.fill(color, row * width + x0, row * width + x1);
        };
        const frame = (x, y, w, h, color) => {
            fill(x, y, w, 1, color);
            fill(x, y + h - 1, w, 1, color);
            fill(x, y, 1, h, color);
            fill(x + w - 1, y, 1, h, color);
        };
        // `gap`: so many px are drawn and then left out, for a dashed line.
        const line = (x0, y0, x1, y1, color, thick = 1, gap = 0) => {
            const steps = Math.max(1, Math.ceil(Math.max(Math.abs(x1 - x0), Math.abs(y1 - y0))));
            const length = Math.hypot(x1 - x0, y1 - y0);
            for (let i = 0; i <= steps; i++) {
                if (gap && Math.floor(length * i / steps / gap) % 2) continue;
                fill(Math.round(x0 + (x1 - x0) * i / steps - thick / 2), Math.round(y0 + (y1 - y0) * i / steps - thick / 2), thick, thick, color);
            }
        };
        // Frames that lie around each other, the first one at x, y.
        const frames = (x, y, w, h, color, count) => {
            for (let wide = 0; wide < count; wide++) frame(x - wide, y - wide, w + 2 * wide, h + 2 * wide, color);
        };
        // Points are pairs here: the engine of Tiled mixes up two parameters that are taken apart.
        const arrow = (from, to, color, thick, gap) => {
            const long = Math.hypot(to[0] - from[0], to[1] - from[1]) || 1;
            const dx = (to[0] - from[0]) / long, dy = (to[1] - from[1]) / long;
            line(from[0], from[1], to[0], to[1], color, thick, gap);
            for (const side of [-1, 1]) line(to[0], to[1], to[0] - 14 * dx + side * 8 * dy, to[1] - 14 * dy - side * 8 * dx, color, thick);
        };
        const digits = (text, x, y, scale, color) => {
            for (const digit of text) {
                [...GLYPHS[digit]].forEach((bits, row) => [4, 2, 1].forEach((bit, column) => {
                    if (bits & bit) fill(x + column * scale, y + row * scale, scale, scale, color);
                }));
                x += 4 * scale;
            }
        };
        let tiles = null;
        const tile = () => {
            if (!tiles) {
                tiles = new Tileset("zero5-overlay");
                tiles.setTileSize(width, height);
                tiles.loadFromImage(new Image(pixels.buffer, width, height, Image.Format_ARGB32), "overlay.png");
            }
            return tiles.tile(0);
        };
        return { left, top, width, height, fill, frame, frames, line, arrow, digits, tile };
    };

    // Shows pictures one above the other as the preview of a tool. A script cannot draw on
    // the canvas, but the preview of a tool can hold a tile of any size, so every picture is
    // the only tile of a tileset. Tiled shows the preview while the tool is active, the mouse
    // is over the map and a tile layer is current.
    let kept = null;
    z5.overlay = function (tool, pictures) {
        const preview = new TileMap();
        if (pictures.length) preview.setTileSize(16, 16);
        preview.infinite = true;  // a part may begin left of the room or above it
        for (const picture of pictures) {
            const layer = new TileLayer();
            const edit = layer.edit();
            edit.setTile(picture.left / 16, (picture.top + picture.height) / 16 - 1, picture.tile());  // tiles stand on their cell
            edit.apply();
            preview.addLayer(layer);
        }
        tool.preview = preview;
        kept = [pictures, preview];
    };

    // Rectangles to draw over a room, see diagnostics.js.
    z5.marks = () => [];

    // --- programs of tools/level ---------------------------------------------------

    const EVERY = 250;       // ms between two looks at the running programs
    const PATIENCE = 15000;  // ms until one has to have said that it runs
    const running = [];

    // A new folder in build/<kind>, named like those of play.py, which removes the oldest.
    function newFolder(kind) {
        for (let time = new Date(); ; time = new Date(time.getTime() + 1)) {
            const digits = (value, count) => String(value).padStart(count, "0");
            const path = z5.path("build/" + kind + "/" + time.getFullYear() + digits(time.getMonth() + 1, 2) + digits(time.getDate(), 2)
                + "-" + digits(time.getHours(), 2) + digits(time.getMinutes(), 2) + digits(time.getSeconds(), 2)
                + "-" + digits(time.getMilliseconds(), 3));
            if (File.exists(path)) continue;
            File.makePath(path);
            return path;
        }
    }

    // Removes the folder of a program that never ran, so it only holds what was put in here.
    function discard(folder) {
        const found = File.directoryEntries(folder, File.AllEntries | File.NoDotAndDotDot);
        if (found.every(name => ["draft.tmj", "request.json", "ask.json"].includes(name))) File.remove(folder);
    }

    // Runs a program with a copy of the map as it is now, saved or not, and calls
    // done(result) with the JSON that it prints. The map stays as it is. Fields: program,
    // name (for people), folder (of build/, for the copy), map, args(path of that folder), and
    // optionally draft, a file in another folder like that to copy instead of the map.
    // The program ends when its input closes, by stop() or because Tiled quits. Until then
    // it stays in the list: a process that nothing refers to is killed at once.
    z5.run = function (spec) {
        const folder = newFolder(spec.folder), draft = folder + "/draft.tmj";
        const failed = spec.draft ? !File.copy(spec.draft, draft) && spec.draft : tiled.mapFormat("json").write(spec.map, draft);
        if (failed) throw new Error("写不了草稿的副本：" + failed);
        const process = new Process();
        process.workingDirectory = z5.root;
        process.codec = "UTF-8";
        const own = process.getEnv("ZERO5_PYTHON");
        const pythons = own ? [[own]] : tiled.platform === "windows" ? [["py", "-3"], ["python"]] : [["python3"], ["python"]];
        const args = ["tools/level/" + spec.program, draft, "--name", spec.map.fileName || "未保存的地图", "--tied", "--json"].concat(spec.args ? spec.args(folder) : []);
        if (!pythons.some(([program, ...first]) => process.start(program, first.concat(args)))) {
            discard(folder);
            throw new Error("没有找到 Python 3，用环境变量 ZERO5_PYTHON 指明位置后重开 Tiled");
        }
        const run = {
            map: spec.map, spec, folder, process, out: "", err: "", stopped: false, since: Date.now(),
            stop: () => {
                if (!run.stopped) process.closeWriteChannel();
                run.stopped = true;
            }
        };
        running.push(run);
        watch();
        return run;
    };

    // Calls something again and again, after start() and until stop().
    z5.repeat = function (interval, call) {
        const timer = Qt.createQmlObject("import QtQml 2.0; Timer { interval: " + interval + "; repeat: true }", tiled.mapEditor);
        timer.triggered.connect(call);
        return timer;
    };

    let timer = null;
    function watch() {
        try {
            timer = timer || z5.repeat(EVERY, look);
        } catch (error) {  // this Tiled comes without timers
            timer = { start: () => Qt.callLater(function next() {
                if (running.length) running[0].process.waitForFinished(20);
                look();
                if (running.length) Qt.callLater(next);
            }), stop: () => {} };
        }
        timer.start();
    }

    // Tiled does not tell when a process has ended. The program says that it has started
    // and, whatever happens, how it ended; else its exit code or its silence gives it away.
    function outcome(run) {
        const said = [];
        for (const line of run.out.split("\n").slice(0, -1))
            try { said.push(JSON.parse(line)); } catch (error) { /* not from the program */ }
        const result = said.find(answer => answer && "ok" in answer);
        if (result) return result;
        const silent = !said.length && Date.now() - run.since > PATIENCE;
        if (!run.process.exitCode && !silent) return null;
        if (silent) run.process.kill();
        discard(run.folder);
        const why = (run.err.trim() || run.out.trim()).split("\n").pop();
        return { ok: false, text: run.spec.name + "没有正常运行", errors: [{ text: why || (silent ? "没有回应，检查 ZERO5_PYTHON" : "代码 " + run.process.exitCode) }] };
    }

    function look() {
        for (const run of running.slice()) {
            run.out += run.process.readStdOut();
            run.err += run.process.readStdErr();
            const result = outcome(run);
            if (!result) continue;
            running.splice(running.indexOf(run), 1);
            run.spec.done(result);
        }
        if (!running.length) timer.stop();
    }

    zero5 = { push: install, api: z5 };
    for (const installer of waiting) install(installer);
})();
