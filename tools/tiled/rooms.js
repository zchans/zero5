// The connections between rooms: a picture of them over the map, a tool that draws new ones
// and a panel that lists them. A connection is the property `target` of an exit, which holds
// the id of a spawn. So it does not depend on the order or the place of the rooms. The game
// reads the same table in prototype/scripts/runtime/level_passages.gd.
var zero5 = zero5 || [];

zero5.push(function (z5) {
    const CELL = 16;
    const PAGE = 4;           // rooms that are listed at once
    const WRONG = 5;          // findings that are
    const EVERY = 800;        // ms between two looks at whether the map has changed
    const MARGIN = 48;        // around the rooms, in the picture
    const MOST = [2560, 1600], PART = 512;  // of a larger map only the part around the mouse
    const ESCAPE = 16777216;
    const DOORS = ["shutter", "lock", "boss"];  // they hang in the right edge, and lead in at the left one
    // As in factory_passage.gd and level_passages.gd; test_tiled_rooms.py compares them.
    const REACH = 16, DOOR_WIDTH = 24.5, DOOR_ROOM = [24, 120], LADDER_TOP = 52;
    const CHEST = 16;         // where lines end, above the feet
    const STATES = {
        open: { color: 0x4dffb8, text: "" },
        wait: { color: 0xffd23f, text: "清掉守卫才开" },
        shut: { color: 0xff4a4a, text: "封闭", gap: 10 },
        end: { color: 0xffffff, text: "" },
        broken: { color: 0xff4a4a, text: "目标不存在", gap: 10 }
    };
    // Numbers in the picture: five rows of three px, each digit here holds the bits of one.
    const GLYPHS = ["75557", "26227", "71747", "71717", "55711", "74717", "74757", "71111", "75757", "75717"];

    let drag = null;          // { exit, x, y, to, map }, positions on the canvas; `map` is the content
    let status = "", page = 0;
    let seen = "", shown = "", base = null, baseKey = "";

    const clamp = (value, low, high) => Math.max(low, Math.min(high, value));
    const openMap = () => tiled.activeAsset && tiled.activeAsset.isTileMap ? tiled.activeAsset : null;
    const named = object => object.name || object.property("id");
    const placed = object => z5.roomOf(object.layer).name + " · " + named(object);
    const size = room => [room.property("width"), room.property("height")];

    // --- the table ------------------------------------------------------------------

    // The feet of a player who leaves are in this rectangle of the room.
    function mouth(exit) {
        const [width] = size(z5.roomOf(exit.layer)), style = z5.value(exit, "style");
        if (DOORS.includes(style)) return [width - DOOR_WIDTH, exit.y - 48, DOOR_WIDTH, 54];
        if (style === "ladder") return [exit.x - REACH, 0, 2 * REACH, LADDER_TOP];
        const tall = style === "drop" ? 24 : 6;
        return [exit.x - REACH, exit.y - tall, 2 * REACH, 2 * tall];
    }

    // Rooms and ways as the game numbers them: found from the start, exits by their id.
    // Returns { rooms: [{ room, id, number, ways, spawns, entered }], faults: [{ text, ids, room }] };
    // a room without a number is not found, one that is not `entered` lies behind closed exits.
    function read(map) {
        const rooms = z5.rooms(map).map(room => ({ room, id: room.property("id"), number: 0, ways: [], spawns: [], entered: false }));
        const spawns = {};
        for (const here of rooms)
            for (const object of z5.objects(here.room)) {
                if (object.className === "player_start") {
                    here.spawns.push(object);
                    spawns[z5.fullId(object)] = { here, object };
                } else if (object.className === "exit") here.ways.push({ exit: object, id: z5.fullId(object), here });
            }
        for (const here of rooms) {
            here.ways.sort((a, b) => a.id < b.id ? -1 : 1);
            for (const way of here.ways) {
                const gate = z5.value(way.exit, "gate"), target = z5.value(way.exit, "target");
                way.style = z5.value(way.exit, "style");
                way.target = target;
                way.to = spawns[target] || null;
                way.shut = gate === "shut";
                way.state = !target ? way.shut ? "shut" : "end" : !way.to ? "broken" : way.shut ? "shut"
                    : gate === "style" && way.style === "lock" ? "wait" : "open";
            }
        }
        const start = spawns[map.property("start")], order = start ? [start.here] : [];
        for (const here of order) {
            here.number = order.indexOf(here) + 1;
            for (const { to } of here.ways) if (to && !order.includes(to.here)) order.push(to.here);
        }
        rooms.sort((a, b) => (a.number || Infinity) - (b.number || Infinity) || (a.id < b.id ? -1 : 1));
        return { rooms, faults: look(rooms, order, map.property("start")) };
    }

    // The rooms that one gets to from these; `next` gives those behind one.
    function reach(from, next) {
        const found = [], waiting = from.slice();
        while (waiting.length) {
            const here = waiting.pop();
            if (found.includes(here)) continue;
            found.push(here);
            waiting.push(...next(here));
        }
        return found;
    }

    function lacksLadder(way) {
        const layer = z5.layer(way.here.room, "terrain");
        for (let y = 0; layer && y * CELL < LADDER_TOP; y++)
            for (let x = Math.floor((way.exit.x - REACH) / CELL); x * CELL < way.exit.x + REACH; x++) {
                const tile = Math.abs((x + 0.5) * CELL - way.exit.x) < REACH && layer.tileAt(x, y);
                if (tile && tile.className === "ladder") return false;
            }
        return true;
    }

    // What does not fit together, the same as `faults` in level_passages.gd. Only the game
    // cannot open a map with a broken one.
    function look(rooms, order, start) {
        const faults = [];
        const fault = (why, text, here, ways = [], object = null) =>
            faults.push({ why, text, room: here ? here.id : "", ids: object ? [z5.fullId(object)] : ways.map(way => way.id) });
        const ways = [].concat(...rooms.map(here => here.ways)), played = [].concat(...order.map(here => here.ways));
        for (const way of ways) if (way.state === "broken") fault("broken", placed(way.exit) + " 通往的 " + way.target + " 不存在", way.here, [way]);
        if (!order.length) {
            fault("start", "还没有关卡起点，在关卡面板（F8）里选一个，才看得出房间的先后", null);
            return faults;
        }
        for (const way of played) if (way.style === "ladder" && lacksLadder(way)) fault("ladder", placed(way.exit) + " 没有梯子可以爬", way.here, [way]);
        for (const here of order) for (const spawn of here.spawns) {
            if (!played.some(way => way.to && way.to.object === spawn && DOORS.includes(way.style))) continue;
            const far = spawn.x > DOOR_ROOM[1];
            if (far || spawn.x < DOOR_ROOM[0]) fault(far ? "far" : "near", placed(spawn) + " 离门太" + (far ? "远" : "近") + "，横坐标要在 " + DOOR_ROOM.join("～") + " 之间", here, [], spawn);
        }
        for (const here of rooms) if (!here.number) fault("unreachable", "没有出口通到" + here.room.name, here);
        const out = here => here.ways.filter(way => way.to && !way.shut).map(way => way.to.here);
        const entered = reach([order[0]], out);
        for (const here of order) {
            here.entered = entered.includes(here);
            if (!here.entered) fault("shut", here.room.name + "现在进不来，前面的出口封闭着", here);
        }
        for (const here of order)
            here.ways.forEach((way, i) => {
                for (const other of here.ways.slice(i + 1)) {
                    const [x, y, w, h] = mouth(way.exit), [u, v, s, t] = mouth(other.exit);
                    if (x < u + s && u < x + w && y < v + t && v < y + h) fault("overlap", placed(way.exit) + " 和 " + named(other.exit) + " 叠在一起", here, [way, other]);
                }
            });
        const ends = played.filter(way => way.state === "end" && way.here.entered);
        if (ends.length > 1) for (const way of ends) fault("end", "从 " + placed(way.exit) + " 出去就通关，共有 " + ends.length + " 处", way.here, [way]);
        if (!ends.length) fault("endless", "走得到的房间里没有能通关的出口", null);
        else {
            const home = reach(ends.map(way => way.here), here => entered.filter(from => out(from).includes(here)));
            for (const here of entered) if (!home.includes(here)) fault("stuck", "进了" + here.room.name + "就到不了终点", here);
        }
        const used = played.map(way => way.target).concat(start);
        for (const here of order) for (const spawn of here.spawns)
            if (!used.includes(z5.fullId(spawn))) fault("unused", "没有出口通到出生点 " + placed(spawn), here, [], spawn);
        return faults;
    }

    // What table and picture are made of, to notice when it changes.
    const content = map => JSON.stringify([map.fileName, map.property("start"), z5.rooms(map).map(room =>
        [room.id, room.name, room.property("id"), room.offset.x, room.offset.y, size(room), z5.locked(room),
            z5.objects(room).filter(object => ["exit", "player_start"].includes(object.className))
                .map(object => [object.id, object.name, object.className, object.x, object.y, object.properties()])])]);

    // --- the picture ------------------------------------------------------------------

    // Positions in the picture are px from the room whose tile layer is the current one.
    let origin = null;

    // That layer; Tiled shows the picture only while there is one.
    function anchor(map) {
        const room = z5.roomOf(map.currentLayer), terrain = room && z5.layer(room, "terrain");
        const other = terrain ? null : z5.rooms(map).find(r => z5.layer(r, "terrain"));
        const layer = terrain || other && z5.layer(other, "terrain");
        if (layer && map.currentLayer !== layer) map.currentLayer = layer;
        return layer ? z5.roomOf(layer) : null;
    }

    const onCanvas = (room, x, y) => [room.offset.x - origin.offset.x + x, room.offset.y - origin.offset.y + y];
    const head = spawn => onCanvas(z5.roomOf(spawn.layer), spawn.x, spawn.y - CHEST);
    const middle = exit => {
        const [x, y, w, h] = mouth(exit);
        return onCanvas(z5.roomOf(exit.layer), x + w / 2, y + h / 2);
    };

    // Points are pairs here: the engine of Tiled mixes up two parameters that are taken apart.
    function arrow(picture, from, to, color, thick, gap) {
        const long = Math.hypot(to[0] - from[0], to[1] - from[1]) || 1;
        const dx = (to[0] - from[0]) / long, dy = (to[1] - from[1]) / long;
        picture.line(from[0], from[1], to[0], to[1], color, thick, gap);
        for (const side of [-1, 1]) picture.line(to[0], to[1], to[0] - 14 * dx + side * 8 * dy, to[1] - 14 * dy - side * 8 * dx, color, thick);
    }

    // Frames that lie around each other, the first one at x, y.
    function frames(picture, x, y, w, h, color, count) {
        for (let wide = 0; wide < count; wide++) picture.frame(x - wide, y - wide, w + 2 * wide, h + 2 * wide, color);
    }

    // The body of a player who stands there.
    const player = (picture, feet, color, count) => frames(picture, feet[0] - 7, feet[1] - 30, 15, 30, color, count);

    function digits(picture, number, x, y, scale, color) {
        for (const digit of String(number).padStart(2, "0")) {
            [...GLYPHS[digit]].forEach((bits, row) => [4, 2, 1].forEach((bit, column) => {
                if (bits & bit) picture.fill(x + column * scale, y + row * scale, scale, scale, color);
            }));
            x += 4 * scale;
        }
    }

    // Which way a player goes on who has arrived, as [x, y].
    function heading(way) {
        if (way.style === "ladder") return [0, -1];
        if (way.style === "drop") return [0, 1];
        const inHall = ["hall", "bend"].includes(way.style), spawn = way.to.object;
        return inHall && spawn.x * 2 > way.to.here.room.property("width") ? [-1, 0] : [1, 0];
    }

    // Everything but what is being dragged.
    function paint(map, table, mouse) {
        const chosen = map.selectedObjects.map(object => object.id);
        const edges = [Infinity, Infinity, -Infinity, -Infinity];
        for (const { room } of table.rooms) {
            const [x, y] = onCanvas(room, 0, 0), [w, h] = size(room);
            [x, y].forEach((low, i) => { edges[i] = Math.min(edges[i], low - MARGIN); });
            [x + w, y + h].forEach((high, i) => { edges[i + 2] = Math.max(edges[i + 2], high + MARGIN); });
        }
        const part = [0, 1].map(i => {
            const low = Math.floor(edges[i] / CELL) * CELL, all = Math.ceil((edges[i + 2] - low) / CELL) * CELL;
            const from = Math.round((mouse[i] - low - MOST[i] / 2) / PART) * PART;
            return all <= MOST[i] ? [low, all] : [low + clamp(from, 0, all - MOST[i]), MOST[i]];
        });
        const key = JSON.stringify([part, origin.id, chosen, seen]);
        if (key === baseKey) return base;
        baseKey = key;
        const picture = z5.picture(part[0][0], part[1][0], part[0][1], part[1][1]);
        const strong = color => (0xff000000 + color) >>> 0, light = (color, alpha) => (alpha * 0x1000000 + color) >>> 0;
        for (const here of table.rooms) {
            const from = onCanvas(here.room, 0, 0), all = size(here.room);
            const color = !here.number ? STATES.broken.color : here.entered ? 0xffffff : STATES.wait.color;
            frames(picture, from[0], from[1], all[0], all[1], light(color, here.entered ? 176 : 255), here.entered ? 1 : 3);
            if (here.number) digits(picture, here.number, from[0] + 8, from[1] + 8, 4, light(color, 200));
            else for (let at = 32; at < all[0] + all[1]; at += 32)
                picture.line(from[0] + Math.min(at, all[0]), from[1] + Math.max(0, at - all[0]),
                    from[0] + Math.max(0, at - all[1]), from[1] + Math.min(at, all[1]), light(color, 90));
            for (const spawn of here.spawns)
                player(picture, onCanvas(here.room, spawn.x, spawn.y), strong(chosen.includes(spawn.id) ? 0xffffff : 0x38b6ff), 2);
        }
        for (const here of table.rooms) for (const way of here.ways) {
            const { color, gap } = STATES[way.state], area = mouth(way.exit), corner = onCanvas(here.room, area[0], area[1]);
            const own = chosen.includes(way.exit.id) || !!way.to && chosen.includes(way.to.object.id);
            picture.fill(corner[0], corner[1], area[2], area[3], light(color, own ? 150 : 80));
            frames(picture, corner[0], corner[1], area[2], area[3], strong(color), own ? 3 : 2);
            const from = middle(way.exit);
            if (way.to) {
                const to = head(way.to.object), go = heading(way), side = go[0] || 1;
                arrow(picture, from, to, strong(color), own ? 5 : 3, gap);
                const start = [to[0] + 14 * side, to[1] + 6 - 8 * go[1]];
                arrow(picture, start, [start[0] + 16 * go[0], start[1] + 16 * go[1]], strong(color), 2);
            } else if (way.state === "broken") for (const side of [-1, 1])
                picture.line(from[0] - 12, from[1] - side * 12, from[0] + 12, from[1] + side * 12, strong(color), 3);
        }
        return base = picture;
    }

    function draw(map, mouse) {
        origin = anchor(map);
        if (!origin) return z5.overlay(tool, []);
        seen = content(map);
        const table = read(map);
        const pictures = [paint(map, table, mouse || [0, 0])];
        const key = baseKey + JSON.stringify(drag && [drag.exit.id, drag.x, drag.y, drag.to && drag.to.id, drag.at]);
        if (key === shown) return;
        shown = key;
        if (drag && drag.moved) {
            const from = middle(drag.exit);
            const to = drag.to ? head(drag.to) : drag.at ? onCanvas(drag.room, drag.at.x, drag.at.y - CHEST) : [drag.x - origin.offset.x, drag.y - origin.offset.y];
            const low = [0, 1].map(i => Math.floor((Math.min(from[i], to[i]) - 40) / CELL) * CELL);
            const high = [0, 1].map(i => Math.ceil((Math.max(from[i], to[i]) + 40) / CELL) * CELL);
            const picture = z5.picture(low[0], low[1], high[0] - low[0], high[1] - low[1]);
            const color = drag.to || drag.at ? 0xffffffff : 0xffb0b0b0;
            arrow(picture, from, to, color, 5);
            if (drag.at || drag.to) player(picture, [to[0], to[1] + CHEST], color, 3);
            pictures.push(picture);
        }
        z5.overlay(tool, pictures);
    }

    // --- changes ------------------------------------------------------------------------

    function say(text) {
        status = text;
        if (tool) tool.statusInfo = text;
        renew();
        return false;
    }

    // The panel of the levels shows exits as well.
    function renew() {
        refresh();
        z5.author.refresh();
    }

    const free = layer => !z5.locked(layer) || say("「" + layer.name + "」已锁定，先在关卡面板或图层栏解锁");

    // One undo step each.
    function connect(map, exit, spawn) {
        if (!free(exit.layer)) return false;
        const id = spawn ? z5.fullId(spawn) : "";
        if (z5.value(exit, "target") !== id) map.macro((spawn ? "连接" : "断开") + named(exit), () => z5.setValue(exit, "target", id));
        return say(z5.fullId(exit) + (spawn ? " → " + id : " 断开了，从这里出去就通关")) || true;
    }

    // With a new spawn at that place of the room.
    function connectNew(map, exit, room, at) {
        if (!free(exit.layer) || !free(z5.layer(room, "objects") || room)) return false;
        map.macro("连接" + named(exit) + "并新建出生点", () => {
            const spawn = z5.author.place(map, room, "player_start", at.x, at.y, true);
            z5.setValue(exit, "target", z5.fullId(spawn));
        });
        return say(z5.fullId(exit) + " → 新的出生点 " + z5.value(exit, "target")) || true;
    }

    // --- the tool -------------------------------------------------------------------------

    // The exit or spawn at a place of the canvas: its marker or, for an exit, where one leaves.
    function portAt(map, x, y) {
        const room = z5.author.roomAt(map, x, y);
        if (!room) return null;
        x -= room.offset.x;
        y -= room.offset.y;
        const object = z5.author.objectAt(room, x, y);
        if (object && ["exit", "player_start"].includes(object.className)) return object;
        return z5.objects(room).find(other => {
            if (other.className !== "exit") return false;
            const [left, top, w, h] = mouth(other);
            return x >= left && x <= left + w && y >= top && y <= top + h;
        }) || null;
    }

    // Where the connection would lead if the button were released here.
    function aim(map, x, y) {
        const port = portAt(map, x, y), room = z5.author.roomAt(map, x, y);
        Object.assign(drag, { x, y, room, to: null, at: null, no: "" });
        if (port && port.className === "player_start") drag.to = port;
        else if (port) drag.no = port.id === drag.exit.id ? "" : "这是出口。松开在出生点上，或在空处新建一个";
        else if (!room) drag.no = "这里在房间外面，松开不会连接";
        else if (room && room === z5.roomOf(drag.exit.layer)) drag.no = "松开在出生点上，或在另一个房间里。挪动出口用关卡面板";
        else if (room) {
            const kind = z5.registry().kinds.player_start;
            const left = DOORS.includes(z5.value(drag.exit, "style")) ? clamp(x - room.offset.x, ...DOOR_ROOM) : x - room.offset.x;
            drag.at = z5.author.snap(room, kind, left, y - room.offset.y, 0, null, false);
        }
        status = drag.no || z5.fullId(drag.exit) + " → " + (drag.to ? z5.fullId(drag.to) : drag.at ? room.name + "里新建出生点" : "……");
        tool.statusInfo = status;
    }

    // The keys for undo work while the button is held, and can take away the exit itself.
    // Returns whether the drag has ended with that.
    function dropLost(map) {
        if (!drag || content(map) === drag.map) return false;
        drag = null;
        say("地图变了，这次拖动已取消");
        return true;
    }

    function hover(map, x, y) {
        const lost = dropLost(map);
        if (drag) {
            // The first pixels of a drag do nothing, so a click only selects.
            drag.moved = drag.moved || Math.hypot(x - drag.from[0], y - drag.from[1]) >= 4;
            if (drag.moved) aim(map, x, y);
        }
        const before = seen, room = anchor(map);
        draw(map, room && [x - room.offset.x, y - room.offset.y]);
        if (seen === before) return;
        if (!drag && !lost) status = "";  // that was about something else
        renew();
    }

    function press(map, button, x, y) {
        if (button !== 1) {
            if (!drag) return z5.author.setMode("");
            drag = null;
            say("没有改动");
            return draw(map);
        }
        const port = portAt(map, x, y), room = z5.author.roomAt(map, x, y);
        if (room) z5.author.select(map, room, port ? [port] : []);
        else map.selectedObjects = [];
        if (port && port.className === "exit" && free(port.layer)) {
            drag = { exit: port, from: [x, y], x, y, moved: false, map: content(map) };
            say(z5.fullId(port) + "　按住拖到出生点上，或拖到另一个房间的空处");
        } else if (!port) say("从一个出口拖起");
        else if (port.className === "player_start") say(z5.fullId(port) + "　要连到这里，从出口拖过来");
        draw(map);
    }

    function release(map) {
        dropLost(map);
        const done = drag;
        drag = null;
        if (done && done.moved) {
            if (done.to) connect(map, done.exit, done.to);
            else if (done.at) connectNew(map, done.exit, done.room, done.at);
            else say(done.no || "没有改动");
            if (done.to || done.at) z5.author.select(map, z5.roomOf(done.exit.layer), [done.exit]);
        }
        draw(map);
        refresh();
    }

    const tool = tiled.registerTool("Zero5Rooms", {
        name: "连接房间",
        activated() {
            shown = "";
            if (this.map) draw(this.map);
            refresh();
        },
        deactivated() {
            drag = null;
            refresh();
        },
        mouseMoved(x, y) { if (this.map) hover(this.map, x, y); },
        mousePressed(button, x, y) { if (this.map) press(this.map, button, x, y); },
        mouseReleased() { if (this.map) release(this.map); },
        keyPressed(key) {
            if (!this.map || key !== ESCAPE) return;
            press(this.map, 2, 0, 0);
        },
        updateStatusInfo() { this.statusInfo = status; },
        updateEnabledState() { this.enabled = !!this.map && z5.rooms(this.map).length > 0; }
    });

    function start(map) {
        panel.show();
        if (map && z5.rooms(map).length) z5.take("Zero5Rooms", tool);
        say("从出口拖到出生点上；拖到另一个房间的空处，就在那里新建出生点");
    }

    // --- the panel --------------------------------------------------------------------------

    const WIDTH = 420;
    const panel = z5.panel({ title: "Zero5 房间连接", at: [24, 130], width: WIDTH, build, failed: say });  // over the docks on the left
    const { refresh } = panel;

    // Tiled does not tell about undo or about a room that was moved.
    let timer = null;
    function watch(on) {
        try {
            timer = timer || z5.repeat(EVERY, () => {
                const map = openMap();
                if (!panel.visible()) return watch(false);
                if (!map || drag || content(map) === seen) return;
                status = "";  // that was about something else
                renew();
                if (z5.inHand(tool)) draw(map);
            });
            if (on) timer.start(); else timer.stop();
        } catch (error) { /* without timers it is seen when the mouse moves */ }
    }

    function show(map, target) {
        z5.reveal(map, Object.assign({ layer: room => z5.layer(room, "terrain") || room }, target));
        z5.take("Zero5Rooms", tool);
        draw(map);
        refresh();
    }

    // "上行口（梯井出口）→ 02 梯井 · 井底"
    function words(way) {
        const { text } = STATES[way.state], kind = z5.kind(way.exit);
        const style = kind.properties.style.labels[way.style];
        const to = way.to ? (way.to.here.number ? String(way.to.here.number).padStart(2, "0") + " " : "") + way.to.here.room.name + " · " + named(way.to.object)
            : way.state === "broken" ? way.target : "通关";
        return named(way.exit) + "（" + style + (text ? "，" + text : "") + "）→ " + to;
    }

    // In half widths, as Chinese characters are twice as wide.
    function short(text, most = 54) {
        let wide = 0;
        for (let i = 0; i < text.length; i++) {
            wide += text.charCodeAt(i) > 0x2000 ? 2 : 1;
            if (wide > most) return text.slice(0, i - 1) + "…";
        }
        return text;
    }

    function build({ dialog, button, label, row }) {
        const map = openMap();
        watch(true);
        button(z5.inHand(tool) ? "● 连接房间" : "连接房间", () => start(map), !!map);
        button("看全部房间", () => {
            const rooms = z5.rooms(map), low = axis => Math.min(...rooms.map(room => room.offset[axis]));
            const high = (axis, i) => Math.max(...rooms.map(room => room.offset[axis] + size(room)[i]));
            const [x, y] = [low("x"), low("y")];
            z5.overview(x - MARGIN, y - MARGIN, high("x", 0) - x + 2 * MARGIN, high("y", 1) - y + 2 * MARGIN);
            z5.take("Zero5Rooms", tool);  // the picture belongs to it
        }, !!map && z5.rooms(map).length > 0);
        // The keys for these do nothing while the panel has the focus.
        button("撤销", () => { map.undo(); renew(); }, !!map);
        button("重做", () => { map.redo(); renew(); }, !!map);
        row();
        if (map) fill(map, dialog, button, label, row);
        else label("没有打开地图");
        // At the end, so that nothing moves away under the mouse.
        dialog.addSeparator();
        row();
        label(status || "从出口拖到出生点上");
    }

    function fill(map, dialog, button, label, row) {
        seen = content(map);
        const { rooms, faults } = read(map);
        for (const text of z5.stray(map)) label(text);
        if (!rooms.length) return label("这张地图里还没有房间");
        chosenExit(map, dialog, button, row);
        dialog.addSeparator(faults.length ? "看一下这 " + faults.length + " 处" : "连接都对得上");
        row();
        for (const { text, ids, room } of faults.slice(0, WRONG)) {
            button(short(text), () => {
                status = text;
                show(map, ids.length ? { ids } : { room });
            }, ids.length > 0 || !!room);
            row();
        }
        if (faults.length > WRONG) label("另有 " + (faults.length - WRONG) + " 处");
        dialog.addSeparator("房间和出口");
        row();
        const pages = Math.ceil(rooms.length / PAGE);
        page = clamp(page, 0, pages - 1);
        for (const here of rooms.slice(page * PAGE, (page + 1) * PAGE)) {
            button((here.number ? String(here.number).padStart(2, "0") : "——") + "　" + short(here.room.name) + (here.ways.length ? "" : "　没有出口"),
                () => show(map, { room: here.id }));
            row();
            for (const way of here.ways) {
                button("　" + short(words(way)), () => show(map, { ids: [way.id] }));
                if (way.to) {
                    const other = button("看对面", () => show(map, { ids: [way.target] }));
                    other.minimumWidth = other.maximumWidth = 80;
                }
                row();
            }
        }
        if (pages > 1) {
            const turn = by => () => { page += by; refresh(); };
            button("上一页", turn(-1), page > 0);
            button("下一页", turn(1), page < pages - 1);
            dialog.addLabel((page + 1) + " / " + pages);
            row();
        }
    }

    // The exit that is selected, with what its connection depends on. Without one its place
    // stays, so that the list below does not move.
    function chosenExit(map, dialog, button, row) {
        const one = map.selectedObjects.length === 1 && map.selectedObjects[0];
        const exit = one && one.className === "exit" && z5.roomOf(one.layer) ? one : null;
        dialog.addSeparator(exit ? "选中 " + placed(exit) : "没有选中出口");
        row();
        for (const key of ["style", "gate"]) {
            const spec = z5.registry().kinds.exit.properties[key];
            if (!exit) {
                dialog.addComboBox(spec.label, ["—"]).enabled = false;
                continue;
            }
            const widget = dialog.addComboBox(spec.label, spec.values.map(value => spec.labels[value]));
            widget.currentIndex = spec.values.indexOf(z5.value(exit, key));
            widget.enabled = !z5.locked(exit.layer);
            widget.currentIndexChanged.connect(() => {
                const value = spec.values[widget.currentIndex];
                if (value === undefined || value === z5.value(exit, key)) return;
                map.macro("修改" + named(exit) + "的" + spec.label, () => z5.setValue(exit, key, value));
                if (z5.inHand(tool)) draw(map);
                renew();
            });
        }
        button("断开", () => { connect(map, exit, null); draw(map); }, !!exit && z5.value(exit, "target") !== "" && !z5.locked(exit.layer));
        row();
    }

    let watched = null;
    tiled.activeAssetChanged.connect(() => {
        try {
            if (watched) watched.selectedObjectsChanged.disconnect(refresh);
        } catch (error) { /* the map was closed */ }
        watched = openMap();
        if (watched) watched.selectedObjectsChanged.connect(refresh);
        drag = null;
        shown = "";
        refresh();
    });

    z5.action({ id: "Zero5Connections", text: "房间连接…", shortcut: "F6", anywhere: true, run: start });

    // For the tests.
    z5.connections = { read, mouth, heading, tool, press, hover, release, connect, connectNew, start, show: panel.show, status: () => status };
});
