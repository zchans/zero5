// Placing and changing rooms and objects by hand: the panel, the canvas tool and
// the menu entries. Every change is one undo step. The rules of the format are in
// tools/level/README.md, the way to use this in tools/tiled/README.md.
var zero5 = zero5 || [];
zero5.push(function (z5) {
    const CELL = 16;
    const STEPS = [[8, "半格 8 px"], [16, "整格 16 px"], [1, "像素 1 px"]];
    const REACH = 8;          // feet this far below a surface still land on it
    const ROOM_GAP = 32;      // between rooms on the canvas
    const NEW_SIZE = [48, 96];  // of a rectangle, if its kind says nothing else
    const IN_ROW = 4;         // buttons for what can be placed
    const COPY_BY = 32;
    const LAYER_COLORS = { objects: "#ffd23f", links: "#4dffb8", events: "#b78bff" };
    const SURFACES = ["solid"];  // terrain to stand on; pads and the top of ladders are the other surfaces
    const ID = /^[a-z][a-z0-9]*(-[a-z0-9]+)*$/;
    const KEYS = { left: 16777234, up: 16777235, right: 16777236, down: 16777237, escape: 16777216 };
    const SHIFT = 33554432, CTRL = 67108864, MIDDLE = 4;

    const settings = { step: STEPS[0][0], ground: true };
    let mode = "";            // the kind to place next, or empty to select and move
    let message = "";         // or a function, for what can change while it is shown

    const kinds = () => z5.registry().kinds;
    const name = object => object.name || (z5.kind(object) || { label: "对象" }).label;
    const clamp = (value, low, high) => Math.max(low, Math.min(high, value));

    // The room being worked on: that of the current layer, of the selection, or the first.
    function currentRoom(map) {
        return z5.roomOf(map.currentLayer) || (map.selectedObjects.length ? z5.roomOf(map.selectedObjects[0].layer) : null)
            || z5.rooms(map)[0] || null;
    }

    function say(text) {
        message = text;
        if (tool) tool.statusInfo = words();
        return false;
    }

    const words = () => typeof message === "function" ? message() : message;
    const spot = object => () => object.layer ? name(object) + "　" + object.x + ", " + object.y : "";

    // Whether the layer may be changed; says so if not.
    function open(layer) {
        for (let at = layer; at; at = at.parentLayer)
            if (at.locked) return say("「" + at.name + "」已锁定，先在面板或图层栏解锁");
        return true;
    }

    // One undo step made from the panel. That is built again, and the keyboard focus lost,
    // only if there are other problems to show.
    function record(map, text, change) {
        map.macro(text, change);
        view.seen = signature(map);
        if (problems(map).join() !== view.problems) refresh();
    }

    // --- positions ---------------------------------------------------------------

    // The surface that feet near this point land on, or null.
    function ground(room, x, y, skip) {
        const terrain = z5.layer(room, "terrain");
        const kindAt = (cx, cy) => {
            const tile = terrain.tileAt(cx, cy);
            return !tile ? "" : SURFACES.includes(tile.className) ? "solid" : tile.className;
        };
        const tops = [];
        const column = Math.floor(x / CELL);
        for (let row = 1; terrain && row * CELL < room.property("height"); row++) {
            const here = kindAt(column, row), above = kindAt(column, row - 1);
            if (above !== "solid" && (here === "solid" || here === "ladder" && above !== "ladder")) tops.push(row * CELL);
        }
        for (const object of z5.objects(room))
            if (object.className === "pad" && object !== skip && x >= object.x && x <= object.x + object.width) tops.push(object.y);
        const below = tops.filter(top => top >= y - REACH);
        return below.length ? Math.min(...below) : tops.length ? Math.max(...tops) : null;
    }

    // A rectangle whose height is free marks an area.
    const isArea = kind => kind.shape !== "point" && !kind.height;
    function newSize(kind) {
        if (kind.shape === "point") return [0, 0];
        const [width, height] = kind.preview.box || NEW_SIZE;
        return [Math.max(kind.min_width || 0, width), kind.height || Math.max(kind.min_height || 0, height)];
    }

    // Where an object of this kind goes for a wanted place. `fine` is per pixel, off the ground.
    // Feet go to the ground, and so does the lower edge of an area.
    function snap(room, kind, x, y, width, skip, fine, height = 0) {
        const step = fine ? 1 : settings.step;
        const point = kind.shape === "point", low = isArea(kind) ? height : 0;
        const last = (size, own) => Math.floor((size - (point ? 1 : own)) / step) * step;
        const at = { x: clamp(Math.round(x / step) * step, 0, last(room.property("width"), width)), grounded: false };
        const top = (low || kind.anchor === "feet") && settings.ground && !fine ? ground(room, at.x + width / 2, y + low, skip) : null;
        at.grounded = top !== null && top >= low;
        at.y = at.grounded ? top - low : clamp(Math.round(y / step) * step, 0, last(room.property("height"), kind.height || height));
        return at;
    }

    // Outline of an object at a place, relative to the room.
    function box(kind, at, width, height) {
        if (kind.shape !== "point") return [at.x, at.y, width, kind.height || height];
        const [w, h] = kind.preview.box || [CELL, 2 * CELL];
        return [Math.round(at.x - w / 2), kind.anchor === "center" ? Math.round(at.y - h / 2) : at.y - h, w, h];
    }

    function objectAt(room, x, y) {
        let best = null, nearest = Infinity;
        for (const object of z5.objects(room)) {
            const kind = z5.kind(object);
            if (!kind) continue;
            const [left, top, w, h] = box(kind, object, object.width, object.height);
            // What stands in an area comes before it.
            const far = Math.hypot(x - left - w / 2, y - top - h / 2) + (isArea(kind) ? 1e6 : 0);
            if (x < left - 3 || x > left + w + 3 || y < top - 3 || y > top + h + 3 || far >= nearest) continue;
            best = object;
            nearest = far;
        }
        return best;
    }

    // --- changes -----------------------------------------------------------------

    function freeNumber(used, stem, from) {
        let number = from;
        while (used.has(stem + "-" + number)) number++;
        used.add(stem + "-" + number);
        return number;
    }

    const idsIn = room => new Set(z5.objects(room).map(object => object.property("id")));

    // A copy of guard-a becomes guard-a-2, one of guard-3 becomes guard-4.
    function renumbered(object, used) {
        const id = String(object.property("id") || object.className.replace(/_/g, "-"));
        const own = /^(.*)-(\d+)$/.exec(id);
        const stem = own ? own[1] : id;
        const number = freeNumber(used, stem, own ? Number(own[2]) + 1 : 2);
        return { id: stem + "-" + number, name: object.name ? object.name.replace(/ \d+$/, "") + " " + number : "" };
    }

    // What an object names in its own room becomes what `next(id)` gives, if anything.
    function follow(object, next) {
        const properties = kinds()[object.className].properties;
        for (const key in properties) {
            const id = properties[key].scope === "room" && object.property(key);
            if (id && next(id)) object.setProperty(key, next(id));
        }
    }

    function newLayer(key) {
        const spec = z5.registry().layers[key];
        const layer = spec.type === "tilelayer" ? new TileLayer(spec.label) : new ObjectGroup(spec.label);
        layer.className = key;
        if (LAYER_COLORS[key]) layer.color = LAYER_COLORS[key];
        return layer;
    }

    function place(map, room, kindName, x, y, fine) {
        const kind = kinds()[kindName];
        let layer = z5.layer(room, kind.layer);
        if (!open(layer || room)) return null;
        const [width, height] = newSize(kind);
        const at = snap(room, kind, x - width / 2, isArea(kind) ? y - height / 2 : y, width, null, fine, height);
        const stem = kindName.replace(/_/g, "-");
        const number = freeNumber(idsIn(room), stem, 1);
        const object = new MapObject(kind.shape === "point" ? MapObject.Point : MapObject.Rectangle, kind.label + " " + number);
        object.className = kindName;
        object.pos = Qt.point(at.x, at.y);
        object.size = Qt.size(width, height);
        object.setProperty("id", stem + "-" + number);
        map.macro("摆放" + kind.label, () => {
            if (!layer) room.addLayer(layer = newLayer(kind.layer));
            layer.addObject(object);
            if (kindName === "player_start" && !z5.find(map, map.property("start"))) map.setProperty("start", z5.fullId(object));
        });
        select(map, room, [object]);
        say("已摆放 " + object.name + "，位于 " + at.x + ", " + at.y + (at.grounded ? "，已落地" : ""));
        return object;
    }

    // Selecting makes the layer of the objects current; the tool draws only on a tile layer.
    function select(map, room, objects) {
        map.selectedObjects = objects;
        const terrain = z5.layer(room, "terrain");
        if (terrain) map.currentLayer = terrain;
    }

    // One undo step for all of [[object, x, y]], and none if nothing moves.
    function moveAll(map, text, moves) {
        moves = moves.filter(([object, x, y]) => object.x !== x || object.y !== y);
        if (moves.length) map.macro(text, () => moves.forEach(([object, x, y]) => { object.pos = Qt.point(x, y); }));
    }

    function move(map, object, x, y) {
        if (!open(object.layer)) return false;
        moveAll(map, "移动" + name(object), [[object, x, y]]);
        say(spot(object));
        return true;
    }

    function set(map, object, label, change) {
        if (open(object.layer)) record(map, "修改" + name(object) + "的" + label, change);
    }

    // Known objects of a selection whose layers are open, or an empty list.
    function changeable(map) {
        const objects = map.selectedObjects.filter(object => z5.kind(object) && z5.roomOf(object.layer));
        if (!objects.length) say("先选中要改的对象");
        return objects.every(object => open(object.layer)) ? objects : [];
    }

    function duplicate(map) {
        const objects = changeable(map);
        const used = {};
        const copies = objects.map(object => {
            const room = z5.roomOf(object.layer);
            const kind = z5.kind(object);
            const copy = new MapObject(object.shape, object.name);
            copy.className = object.className;
            copy.size = object.size;
            copy.visible = object.visible;
            copy.opacity = object.opacity;
            copy.setProperties(object.properties());
            const fresh = renumbered(object, used[room.id] = used[room.id] || idsIn(room));
            copy.setProperty("id", fresh.id);
            copy.name = fresh.name;
            const fits = object.x + COPY_BY + object.width < room.property("width");
            const at = snap(room, kind, object.x + (fits ? COPY_BY : -COPY_BY), object.y, object.width, null, false, object.height);
            copy.pos = Qt.point(at.x, at.y);
            return copy;
        });
        if (!copies.length) return [];
        // A group that is copied with its guards gets the copies.
        const fresh = {};
        objects.forEach((object, i) => { fresh[z5.fullId(object)] = z5.roomOf(object.layer).property("id") + "." + copies[i].property("id"); });
        for (const copy of copies) follow(copy, id => fresh[id]);
        map.macro("复制 " + copies.length + " 个对象", () => copies.forEach((copy, i) => objects[i].layer.addObject(copy)));
        select(map, z5.roomOf(objects[0].layer), copies);
        say("已复制为 " + copies.map(z5.fullId).join("、"));
        return copies;
    }

    function remove(map) {
        const objects = changeable(map);
        if (!objects.length) return false;
        const gone = objects.map(z5.fullId);
        const named = [];
        for (const object of objects)
            for (const place of z5.references(map, z5.fullId(object)))
                if (!place.object || !gone.includes(z5.fullId(place.object))) named.push(name(object) + " 用在 " + place.text);
        if (named.length && !z5.ask(named.join("\n") + "\n\n删除后要重新指定，否则不能导出。仍要删除吗？")) return false;
        map.macro("删除 " + objects.length + " 个对象", () => map.removeObjects(objects));
        say("已删除 " + gone.join("、"));
        return true;
    }

    function toGround(map) {
        const objects = changeable(map);
        const missed = [], moves = [];
        for (const object of objects) {
            const x = Math.round(object.x);
            const top = z5.kind(object).anchor === "feet" ? ground(z5.roomOf(object.layer), x, object.y, object) : Math.round(object.y);
            if (top === null) missed.push(name(object));
            else moves.push([object, x, top]);
        }
        moveAll(map, "落地", moves);
        if (objects.length) say(missed.length ? missed.join("、") + " 所在的一列没有地面，没有移动" : "已落地");
    }

    const crooked = object => [object.x, object.y, object.width, object.height].some(value => !Number.isInteger(value));

    // What Tiled's own copying leaves behind: ids of the original, which has the lower
    // Tiled number, and positions between two pixels.
    function faults(map) {
        const rooms = [], objects = [], seen = {};
        for (const room of z5.rooms(map).sort((a, b) => a.id - b.id)) {
            if (seen[room.property("id")]) rooms.push(room);
            seen[room.property("id")] = true;
            const inside = {};
            for (const object of z5.objects(room).filter(z5.kind).sort((a, b) => a.id - b.id)) {
                const id = object.property("id");
                if (!id || inside[id]) objects.push(object);
                inside[id] = true;
            }
        }
        const between = [];
        for (const room of z5.rooms(map)) between.push(...z5.objects(room).filter(object => z5.kind(object) && crooked(object)));
        return { rooms, objects, between, count: rooms.length + objects.length + between.length };
    }

    function repair(map) {
        const found = faults(map);
        if (![...found.rooms, ...[...found.objects, ...found.between].map(object => object.layer)].every(open)) return -1;
        if (found.count) map.macro("修复编号和坐标", () => {
            const used = new Set(z5.rooms(map).map(room => room.property("id")));
            for (const room of found.rooms) {
                const fresh = renumbered(room, used), before = room.property("id") + ".";
                room.setProperty("id", fresh.id);
                for (const object of z5.objects(room).filter(z5.kind))
                    follow(object, id => id.startsWith(before) ? fresh.id + "." + id.slice(before.length) : "");
                room.name = fresh.name;
                room.offset = Qt.point(rightEdge(map), room.offset.y);
            }
            const taken = {};
            for (const object of found.objects) {
                const room = z5.roomOf(object.layer);
                const fresh = renumbered(object, taken[room.id] = taken[room.id] || idsIn(room));
                object.setProperty("id", fresh.id);
                object.name = fresh.name;
            }
            for (const object of found.between) {
                object.pos = Qt.point(Math.floor(object.x), Math.floor(object.y));
                object.size = Qt.size(Math.floor(object.width), Math.floor(object.height));
            }
        });
        say(found.count ? "已换上 " + (found.rooms.length + found.objects.length) + " 个新编号，取整 " + found.between.length + " 个坐标" : "没有要修复的编号和坐标");
        return found.count;
    }

    // --- rooms and levels ----------------------------------------------------------

    function rightEdge(map) {
        const edges = z5.rooms(map).map(room => room.offset.x + room.property("width") + ROOM_GAP);
        return edges.length ? Math.ceil(Math.max(...edges) / CELL) * CELL : 0;
    }

    function badRoom(map, spec) {
        if (map && map.property("schema_version") === undefined) return "这张地图不是用「新建关卡」建的";
        if (!ID.test(spec.id)) return "房间编号要用小写字母、数字和连字符，以字母开头";
        if (map && z5.rooms(map).some(room => room.property("id") === spec.id)) return "已经有编号为 " + spec.id + " 的房间";
        return "";
    }

    function addRoom(map, spec) {
        const problem = badRoom(map, spec);
        if (problem) throw new Error(problem);
        const room = new GroupLayer(spec.name || spec.id);
        room.className = z5.registry().room.class;
        for (const key of ["id", "width", "height"]) room.setProperty(key, spec[key]);
        room.offset = Qt.point(rightEdge(map), z5.rooms(map).length ? z5.rooms(map)[0].offset.y : 0);
        for (const key in z5.registry().layers) room.addLayer(newLayer(key));
        map.macro("新建房间", () => map.addLayer(room));
        select(map, room, []);
        say("已新建房间 " + spec.id);
        return room;
    }

    // Writes levels/<id>.tmj and opens it.
    function newLevel(spec) {
        const problem = ID.test(spec.level) ? badRoom(null, spec) : "关卡编号要用小写字母、数字和连字符，以字母开头";
        if (problem) throw new Error(problem);
        const path = z5.path("levels/" + spec.level + ".tmj");
        if (File.exists(path)) throw new Error("levels/" + spec.level + ".tmj 已经存在");
        const map = new TileMap();
        map.setTileSize(CELL, CELL);
        map.setSize(spec.width / CELL, spec.height / CELL);
        map.infinite = true;
        map.layerDataFormat = TileMap.CSV;
        map.setProperty("schema_version", Math.max(...z5.registry().schema_versions));
        map.setProperty("level_id", spec.level);
        map.setProperty("name", spec.title || spec.level);
        map.setProperty("start", "");
        const failed = withTileset("levels/greybox.tsj", tileset => {
            map.addTileset(tileset);
            addRoom(map, spec);
            return tiled.mapFormat("json").write(map, path);
        });
        if (failed) throw new Error(failed);
        const opened = tiled.open(path);
        const room = z5.rooms(opened)[0];
        select(opened, room, []);
        look(room);
        say("已新建 levels/" + spec.level + ".tmj，先画地形，再摆出生点");
        return opened;
    }

    const look = room => z5.overview(room.offset.x, room.offset.y, room.property("width"), room.property("height"));

    // --- terrain -------------------------------------------------------------------

    // Calls use(tileset) with one that a map can refer to, by its path in the project. That is
    // one of an open map or tab; else it is opened for that long. One that a script reads
    // would be copied into the map, and then no longer fit when its picture has grown.
    function withTileset(path, use) {
        const source = z5.path(path);
        const open = [].concat(...tiled.openAssets.map(asset => asset.isTileMap ? asset.tilesets : [asset]));
        const known = open.find(tileset => tileset.fileName === source);
        if (known) return use(known);
        const before = tiled.activeAsset, was = mode;
        const opened = tiled.open(source);
        if (!opened) throw new Error("打不开 " + path);
        try {
            return use(opened);
        } finally {
            if (before) tiled.activeAsset = before;
            tiled.close(opened);
            if (was) Qt.callLater(() => setMode(was));  // the other tab took the tool away
        }
    }

    const tileOf = (tilesets, terrain) => [].concat(...tilesets.map(tileset => tileset.tiles)).find(tile => tile.className === terrain);

    // The path of the tileset that has to be added before this terrain can be painted.
    const lacking = (map, terrain) => terrain && !tileOf(map.tilesets, terrain) && z5.registry().terrain[terrain].tileset || "";

    // The greybox tiles draw the edges of a block. Which one fits depends on the cells
    // around that are open; beyond the room there are none.
    function edged(solid, x, y) {
        const free = (dx, dy) => !solid(x + dx, y + dy);
        if (free(0, -1)) return free(-1, 0) ? 0 : free(1, 0) ? 2 : 1;
        if (free(-1, 0)) return 4;
        if (free(1, 0)) return 6;
        return free(-1, -1) ? 3 : free(1, -1) ? 7 : 5;
    }

    // Fills cells of a room with one class of terrain, or clears them for "".
    function paint(map, room, terrain, column, row, columns, rows, added) {
        const layer = z5.layer(room, "terrain");
        if (!layer) return say("这个房间没有地形层");
        if (!open(layer)) return false;
        const path = !added && lacking(map, terrain);
        if (path) return withTileset(path, tileset => paint(map, room, terrain, column, row, columns, rows, tileset));
        const chosen = terrain ? tileOf(added ? [added] : map.tilesets, terrain) : null;
        if (!chosen && terrain) return say("图块集里没有" + z5.registry().terrain[terrain].label);
        const inside = (x, y) => x >= column && y >= row && x < column + columns && y < row + rows;
        const last = [room.property("width") / CELL - 1, room.property("height") / CELL - 1];
        const at = (x, y) => inside(x, y) ? chosen : layer.tileAt(x, y);
        const greybox = tile => !!tile && tile.tileset.name === "greybox" && SURFACES.includes(tile.className);
        const solid = tileAt => (x, y) => x < 0 || y < 0 || x > last[0] || y > last[1] || greybox(tileAt(x, y));
        const before = solid((x, y) => layer.tileAt(x, y)), after = solid(at);
        const changes = [];
        for (let y = Math.max(0, row - 1); y <= Math.min(last[1], row + rows); y++)
            for (let x = Math.max(0, column - 1); x <= Math.min(last[0], column + columns); x++) {
                // Around the rectangle only what got another edge changes.
                if (!inside(x, y) && edged(before, x, y) === edged(after, x, y)) continue;
                const tile = greybox(at(x, y)) ? at(x, y).tileset.tile(edged(after, x, y)) : at(x, y);
                if (tile !== layer.tileAt(x, y)) changes.push([x, y, tile]);
            }
        if (changes.length) map.macro(terrain ? "画地形" : "擦地形", () => {
            if (added) map.addTileset(added);
            const edit = layer.edit();
            for (const [x, y, tile] of changes) edit.setTile(x, y, tile);
            edit.apply();
        });
        return true;
    }

    // --- drawing on the canvas -------------------------------------------------------

    const view = { seen: "", problems: "", shown: "" };

    function draw(map, room, ghost) {
        if (!z5.layer(room, "terrain")) {
            z5.overlay(tool, []);
            view.shown = "";
            return;
        }
        const width = room.property("width"), height = room.property("height");
        // Only a part of a very large room, around the mouse.
        const W = Math.min(width, 1280), H = Math.min(height, 960);
        const from = (size, all, at) => clamp(Math.round((at - size / 2) / CELL) * CELL, 0, all - size);
        const left = from(W, width, view.x || 0), top = from(H, height, view.y || 0);
        const marks = z5.marks(map, room);
        const picture = JSON.stringify([room.id, left, top, W, H, ghost, signature(map), marks]);
        if (picture === view.shown) return;
        view.shown = picture;
        const overlay = z5.picture(left, top, W, H), { fill, frame } = overlay;
        const mark = (kind, at, w, tall, range, strong) => {
            const rgb = parseInt(kind.preview.color.slice(1), 16);
            const alpha = a => (a * 0x1000000 + rgb) >>> 0;
            const [x, y, bw, bh] = box(kind, at, w, tall);
            if (range) {
                fill(at.x - range, at.y - 2, 2 * range, 2, alpha(strong ? 255 : 210));
                for (const side of [-1, 1]) fill(at.x + side * range - 1, at.y - 8, 2, 8, alpha(strong ? 255 : 210));
            }
            fill(x, y, bw, bh, alpha(isArea(kind) ? strong ? 50 : 25 : strong ? 120 : 60));
            frame(x, y, bw, bh, alpha(strong ? 255 : 210));
        };
        frame(0, 0, width, height, 0xb0ffffff);
        const chosen = map.selectedObjects.map(object => object.id);
        for (const object of z5.objects(room)) {
            const kind = z5.kind(object);
            if (kind) mark(kind, object, object.width, object.height, kind.preview.range ? z5.value(object, kind.preview.range) : 0, chosen.includes(object.id));
        }
        for (const [x, y, w, h, color, strength] of marks) {
            fill(x, y, w, h, (strength * 0x1000000 + color) >>> 0);
            for (const wide of [0, 1])  // two px, to be seen beside the pins
                frame(Math.round(x) - wide, Math.round(y) - wide, Math.round(w) + 2 * wide, Math.round(h) + 2 * wide, (0xff000000 + color) >>> 0);
        }
        if (ghost && ghost.cells) {
            const area = ghost.cells.map(cell => cell * CELL);
            fill(...area, ghost.erase ? 0x80ff5a4f : 0x80a8c4e8);
            frame(...area, 0xffffffff);
        } else if (ghost) mark(kinds()[ghost.kind], ghost, ghost.width, ghost.height, ghost.range, true);
        z5.overlay(tool, [overlay]);
    }

    // --- the tool ----------------------------------------------------------------------

    // Mouse positions are those of the canvas, objects those of their room.
    const PAINT = "paint:";   // a mode with the class of terrain after it, or nothing to clear
    let drag = null;
    const painting = () => mode.startsWith(PAINT);

    function roomAt(map, x, y) {
        return z5.rooms(map).find(room => x >= room.offset.x && y >= room.offset.y
            && x < room.offset.x + room.property("width") && y < room.offset.y + room.property("height")) || null;
    }

    function setMode(next) {
        mode = next;
        drag = null;
        say(painting() ? "拖出要" + (mode === PAINT ? "擦掉" : "画上") + "的范围，右键结束"
            : mode ? "点一下摆放" + kinds()[mode].label + "，右键取消。按住 Shift 不吸附" : "点选或拖动对象");
        z5.take("Zero5Author", tool);
        refresh();
    }

    // Undo can take away the object or its room while the button is held.
    function dropLost(map) {
        if (drag && (!z5.rooms(map).includes(drag.room) || drag.object && z5.roomOf(drag.object.layer) !== drag.room)) drag = null;
    }

    // The cells between where the button went down and the mouse, as column, row, columns, rows.
    function cellsTo(room, from, x, y) {
        const cell = (at, size) => clamp(Math.floor(at / CELL), 0, size / CELL - 1);
        const to = [cell(x, room.property("width")), cell(y, room.property("height"))];
        from = from || to;
        return [Math.min(from[0], to[0]), Math.min(from[1], to[1]), Math.abs(from[0] - to[0]) + 1, Math.abs(from[1] - to[1]) + 1];
    }

    function hover(map, x, y, modifiers) {
        dropLost(map);
        const room = drag ? drag.room : roomAt(map, x, y) || currentRoom(map);
        if (!room) return;
        const terrain = z5.layer(room, "terrain");
        if (terrain && map.currentLayer !== terrain) map.currentLayer = terrain;
        view.x = x - room.offset.x;
        view.y = y - room.offset.y;
        const fine = !!(modifiers & SHIFT);
        let ghost = null;
        if (painting()) {
            if (drag) drag.cells = cellsTo(room, drag.from, view.x, view.y);
            const cells = drag ? drag.cells : roomAt(map, x, y) && terrain && open(terrain) ? cellsTo(room, null, view.x, view.y) : null;
            if (cells) {
                ghost = { cells, erase: mode === PAINT };
                say((ghost.erase ? "擦地形　" : "画地形　") + cells[2] + " × " + cells[3] + " 格");
            }
        } else if (drag) {
            const kind = z5.kind(drag.object);
            // The first pixels of a drag do nothing, so a click does not move an object.
            if (!drag.moved && Math.hypot(view.x - drag.x, view.y - drag.y) < 3) return;
            drag.moved = true;
            drag.at = snap(room, kind, drag.object.x + view.x - drag.x, drag.object.y + view.y - drag.y, drag.object.width, drag.object, fine, drag.object.height);
            ghost = { kind: drag.object.className, width: drag.object.width, height: drag.object.height, range: kind.preview.range ? z5.value(drag.object, kind.preview.range) : 0 };
            Object.assign(ghost, drag.at);
        } else if (mode && roomAt(map, x, y) && open(z5.layer(room, kinds()[mode].layer) || room)) {
            const kind = kinds()[mode];
            const [width, height] = newSize(kind);
            ghost = { kind: mode, width, height, range: kind.preview.range ? kind.properties[kind.preview.range].default : 0 };
            Object.assign(ghost, snap(room, kind, view.x - width / 2, isArea(kind) ? view.y - height / 2 : view.y, width, null, fine, height));
        }
        if (ghost && ghost.kind) say(kinds()[ghost.kind].label + "　" + ghost.x + ", " + ghost.y + (ghost.grounded ? "　落地" : ""));
        draw(map, room, ghost);
        if (!drag && signature(map) !== view.seen) refresh();
    }

    function press(map, button, x, y, modifiers) {
        const room = roomAt(map, x, y);
        if (button === MIDDLE) return;  // moves the view
        if (button !== 1) return setMode("");
        if (!room) {
            if (mode) return say("点在房间里面");
            if (modifiers & CTRL) return;  // missed one while choosing several
            map.selectedObjects = [];
            return setMode("");
        }
        x -= room.offset.x;
        y -= room.offset.y;
        if (painting()) {
            const terrain = z5.layer(room, "terrain");
            if (!terrain) return say("这个房间没有地形层");
            if (open(terrain)) {
                const [column, row] = cellsTo(room, null, x, y);
                drag = { room, from: [column, row], cells: [column, row, 1, 1] };
            }
            return;
        }
        if (mode) {
            const placed = place(map, room, mode, x, y, !!(modifiers & SHIFT));
            if (placed) mode = "";
            return refresh();
        }
        const object = objectAt(room, x, y);
        if (modifiers & CTRL) {  // one more, or one less
            const others = map.selectedObjects.filter(other => !object || other.id !== object.id);
            if (object) select(map, room, others.length < map.selectedObjects.length ? others : others.concat(object));
            return refresh();
        }
        select(map, room, object ? [object] : []);
        if (object) {
            say(spot(object));
            if (open(object.layer)) drag = { object, room, x, y, moved: false };
        }
    }

    function release(map) {
        dropLost(map);
        const done = drag;
        drag = null;
        if (done && done.cells) {
            const terrain = mode.slice(PAINT.length), draw = () => paint(map, done.room, terrain, ...done.cells);
            // Opens a tab for a moment, which has to wait until the mouse was handled.
            if (lacking(map, terrain)) Qt.callLater(draw);
            else draw();
        } else if (done && done.moved) move(map, done.object, done.at.x, done.at.y);
        refresh();
    }

    function nudge(map, dx, dy) {
        const moves = changeable(map).map(object => {
            const room = z5.roomOf(object.layer);
            return [object, clamp(object.x + dx, 0, room.property("width") - Math.max(1, object.width)),
                clamp(object.y + dy, 0, room.property("height") - Math.max(1, object.height))];
        });
        moveAll(map, "微调", moves);
        if (moves.length === 1) say(spot(moves[0][0]));
    }

    // Shows changed marks without a move of the mouse.
    function redraw() {
        const map = tiled.activeAsset, room = map && map.isTileMap && currentRoom(map);
        if (room && z5.inHand(tool)) draw(map, room, null);
    }

    const tool = tiled.registerTool("Zero5Author", {
        name: "摆放和移动对象",
        activated() {
            view.shown = "";
            // The current layer stays: Tiled also takes this tool when one is chosen in its list.
            const room = this.map && currentRoom(this.map);
            if (room) draw(this.map, room, null);
        },
        deactivated() {
            drag = null;
            mode = "";
        },
        mouseMoved(x, y, modifiers) { if (this.map) hover(this.map, x, y, modifiers); },
        mousePressed(button, x, y, modifiers) { if (this.map) press(this.map, button, x, y, modifiers); },
        mouseReleased() { if (this.map) release(this.map); },
        keyPressed(key, modifiers) {
            if (!this.map) return;
            const by = modifiers & SHIFT ? CELL : 1;
            if (key === KEYS.escape) setMode("");
            else if (key === KEYS.left) nudge(this.map, -by, 0);
            else if (key === KEYS.right) nudge(this.map, by, 0);
            else if (key === KEYS.up) nudge(this.map, 0, -by);
            else if (key === KEYS.down) nudge(this.map, 0, by);
            const room = currentRoom(this.map);
            if (room) draw(this.map, room, null);
            refresh();
        },
        updateStatusInfo() { this.statusInfo = words(); },
        updateEnabledState() { this.enabled = !!this.map && z5.rooms(this.map).length > 0; }
    });

    // --- the panel -----------------------------------------------------------------------

    let panel = null;
    const WIDTH = 360;
    let corner = Qt.rect(8, 100, WIDTH, 300);  // over the docks on the left, not over the map
    let waiting = false;
    let watched = null;

    // What the panel shows, to notice undo and changes made with other tools.
    function signature(map) {
        const room = currentRoom(map);
        const chosen = map.selectedObjects.map(object => object.id);
        return JSON.stringify([map.fileName, map.properties(), chosen, room && [room.id, room.name, room.properties(), room.locked],
            room && room.layers.map(layer => layer.locked),
            room && z5.objects(room).map(o => [o.id, o.name, o.className, o.x, o.y, o.width, o.height, o.properties()])]);
    }

    function problems(map) {
        const found = z5.broken.concat(z5.stray(map));
        for (const group of z5.unsized(map)) found.push("房间 " + (group.name || "（无名）") + " 没有宽和高");
        for (const room of z5.rooms(map))
            for (const key in z5.registry().layers)
                if (room.layers.filter(layer => layer.className === key).length > 1)
                    found.push(room.name + " 有多个" + z5.registry().layers[key].label + "图层，在 Layers 里删掉多余的，复制出来的在上面");
        const wrong = faults(map);
        const count = wrong.rooms.length + wrong.objects.length;
        if (count) found.push(count + " 个房间或对象的编号重复或缺失");
        if (wrong.between.length) found.push(wrong.between.length + " 个对象的坐标不是整数");
        const missing = (id, where, expectedKind) => {
            const target = id && z5.find(map, id);
            if (id && !(target && target.className === "player_start")) found.push(where + " " + id + " 不存在");
        };
        if (!z5.rooms(map).some(room => z5.objects(room).some(object => object.className === "player_start")))
            found.push("还没有出生点，摆一个就会成为关卡起点");
        else if (!map.property("start")) found.push("还没有选关卡起点");
        else missing(map.property("start"), "关卡起点", "player_start");
        for (const room of z5.rooms(map))
            for (const object of z5.objects(room)) {
                const kind = z5.kind(object);
                if (kind && (object.x < 0 || object.y < 0 || object.x > room.property("width") - Math.max(1, object.width)
                    || object.y > room.property("height") - Math.max(1, object.height))) found.push(z5.fullId(object) + " 在房间外");
                if (!kind) found.push(room.name + " 里有没登记的对象 " + (object.name || object.className || "（无名）"));
                for (const key in kind ? kind.properties : {}) {
                    const spec = kind.properties[key], id = spec.ref && z5.value(object, key), target = id && z5.find(map, id);
                    if (!id) continue;
                    const where = z5.fullId(object) + (object.className === "exit" ? " 通往的 " : " 的“" + spec.label + "” ") + id;
                    if (!target) found.push(where + " 不存在");
                    else if (!z5.refs(spec).includes(target.className)) found.push(where + " 不是" + z5.refs(spec).map(kind => kinds()[kind].label).join("或"));
                    else if (spec.scope === "room" && z5.roomOf(target.layer) !== room) found.push(where + " 在别的房间里");
                }
            }
        return found;
    }

    function input(map, object, key, spec) {
        const value = z5.value(object, key);
        const save = next => set(map, object, spec.label, () => z5.setValue(object, key, next));
        let options = spec.values && spec.values.map(v => [v, (spec.labels || {})[v] || String(v)]);
        if (spec.ref) {
            options = [["", "（没有）"]];
            const own = z5.roomOf(object.layer), several = z5.refs(spec).length > 1;
            for (const room of spec.scope === "room" ? [own] : z5.rooms(map))
                for (const other of z5.objects(room))
                    if (z5.refs(spec).includes(other.className))
                        options.push([z5.fullId(other), (several ? z5.kind(other).label : room.name) + " · " + name(other)]);
            if (!options.some(option => option[0] === value)) options.push([value, value + "（不存在）"]);
        }
        let widget;
        if (options) widget = choice(spec.label, options, value, save);
        else if (spec.type === "bool") {
            widget = panel.addCheckBox(spec.label, value);
            widget.toggled.connect(save);
        } else if (spec.type === "string") widget = text(spec.label, () => z5.value(object, key), save);
        else widget = number(spec.label, value, spec.min, spec.max, z5.unit(spec), spec.type === "float" ? 1 : 0, spec.step || 1, save);
        return widget;
    }

    // What these signals pass on is text; the value itself is in the widget.
    function choice(label, options, value, save) {
        const widget = panel.addComboBox(label, options.map(option => option[1]));
        widget.currentIndex = options.findIndex(option => option[0] === value);
        widget.currentIndexChanged.connect(() => { if (options[widget.currentIndex]) save(options[widget.currentIndex][0]); });
        return widget;
    }

    function text(label, get, save) {
        const widget = panel.addTextInput(label, get());
        widget.editingFinished.connect(() => {
            const next = widget.text.trim();
            if (next !== get()) save(next);
        });
        return widget;
    }

    function number(label, value, low, high, suffix, decimals, step, save) {
        const widget = panel.addNumberInput(label);
        widget.decimals = decimals;
        widget.minimum = low === undefined ? -1e9 : low;
        widget.maximum = high === undefined ? 1e9 : high;
        widget.singleStep = step;
        widget.suffix = suffix;
        widget.keyboardTracking = false;  // one change per value, not per digit
        widget.value = value;
        widget.valueChanged.connect(() => save(widget.value));
        return widget;
    }

    function buttons(...list) {
        panel.addNewRow();
        for (const [label, run, off] of list) {
            const button = panel.addButton(label);
            button.autoDefault = false;  // or Enter anywhere in the panel would press it
            button.enabled = !off;
            button.clicked.connect(run);
        }
    }

    function act(run) {
        return () => {
            run(tiled.activeAsset);
            refresh();
        };
    }

    // Building the panel again removes the widget whose signal is being handled, which
    // makes Tiled crash. So this waits until the handler is done.
    function refresh() {
        if (waiting) return;
        waiting = true;
        Qt.callLater(() => {
            waiting = false;
            build();
        });
    }

    function build() {
        const map = tiled.activeAsset && tiled.activeAsset.isTileMap ? tiled.activeAsset : null;
        if (map) {
            view.seen = signature(map);
            const shown = currentRoom(map);
            if (shown && !mode && !drag && tiled.mapEditor.selectedTool === tool) draw(map, shown, null);
        }
        if (tool) tool.statusInfo = words();
        if (!panel) return;
        z5.shrink(() => panel);
        panel.clear();
        panel.newRowMode = Dialog.ManualRows;
        const room = map && currentRoom(map);
        if (!room) {
            panel.addLabel(!map ? "没有打开地图" : z5.unsized(map).length ? "房间没有宽和高，在 Properties 里加上 width 和 height" : "这张地图里还没有房间");
            buttons(["新建关卡…", () => levelDialog(null)], ["新建房间…", () => levelDialog(map), !map]);
            return;
        }
        // The keys for these do nothing while the panel has the focus.
        buttons(["撤销", act(() => map.undo())], ["重做", act(() => map.redo())], ["保存", act(() => tiled.trigger("Save"))]);
        panel.addSeparator("摆放");
        const inRows = all => { for (let i = 0; i < all.length; i += IN_ROW) buttons(...all.slice(i, i + IN_ROW)); };
        inRows(Object.keys(kinds()).map(key => [(mode === key ? "● " : "") + kinds()[key].label, () => setMode(mode === key ? "" : key)]));
        inRows([...Object.keys(z5.registry().terrain), ""].map(key => [(mode === PAINT + key ? "● " : key ? "画" : "")
            + (key ? z5.registry().terrain[key].label : "擦地形"), () => setMode(mode === PAINT + key ? "" : PAINT + key)]));
        panel.newRowMode = Dialog.SameWidgetRows;
        choice("吸附", STEPS, settings.step, step => { settings.step = step; });
        const land = panel.addCheckBox("脚点自动落地", settings.ground);
        land.toggled.connect(on => { settings.ground = on; });
        selection(map);
        panel.newRowMode = Dialog.ManualRows;
        roomSection(map, room);
        const wrong = problems(map);
        view.problems = wrong.join();
        if (wrong.length) {
            panel.addSeparator("还不能导出");
            wrong.slice(0, 4).forEach(line);
            if (wrong.length > 4) line("另有 " + (wrong.length - 4) + " 处");
            if (faults(map).count) buttons(["修复编号和坐标", act(repair)]);
        }
        if (words()) {
            panel.addSeparator();
            line(words());
        }
    }

    function line(text) {
        panel.addNewRow();
        z5.wrap(panel.addLabel(text), WIDTH);
    }

    function selection(map) {
        const objects = map.selectedObjects;
        if (!objects.length) {
            panel.addSeparator("没有选中对象");
            return;
        }
        if (objects.length > 1) panel.addSeparator("选中 " + objects.length + " 个对象");
        else {
            const object = objects[0];
            const kind = z5.kind(object), room = z5.roomOf(object.layer);
            if (!kind || !room) {
                panel.addSeparator("这个对象没有登记，请删除后从面板摆放");
                return;
            }
            panel.addSeparator(kind.label + "　" + z5.fullId(object));
            const widgets = [text("显示名", () => object.name, next => set(map, object, "显示名", () => { object.name = next; }))];
            // The room left for one of these depends on the others.
            const most = {
                x: () => room.property("width") - Math.max(1, object.width),
                y: () => room.property("height") - Math.max(1, object.height),
                width: () => room.property("width") - object.x,
                height: () => room.property("height") - object.y
            };
            const fields = {};
            const field = (label, key, low) => {
                fields[key] = number(label, object[key], low, most[key](), " px", 0, 1, next => {
                    next = clamp(next, low, most[key]());
                    if (next !== object[key]) set(map, object, label, () => { object[key] = next; });
                    for (const other in fields) fields[other].maximum = most[other]();
                });
                widgets.push(fields[key]);
            };
            field("横坐标", "x", 0);
            field(kind.anchor === "feet" ? "脚底高度" : isArea(kind) ? "上边高度" : kind.shape === "point" ? "纵坐标" : "台面高度", "y", 0);
            if (kind.shape !== "point") panel.addNewRow();
            if (kind.shape !== "point") field("宽", "width", kind.min_width || 1);
            if (isArea(kind)) field("高", "height", kind.min_height || 1);
            let lists = 0, numbers = kind.shape === "point" || isArea(kind) ? 2 : 1;  // two in a row, else they are cut
            for (const key in kind.properties) {
                const spec = kind.properties[key];
                if ((spec.values || spec.ref) && lists++ && lists % 2) panel.addNewRow();
                if (!["int", "float"].includes(spec.type)) numbers = 0;
                else if (numbers++ && numbers % 2) panel.addNewRow();  // the third, the fifth
                widgets.push(input(map, object, key, spec));
            }
            for (const widget of widgets) widget.enabled = !z5.locked(object.layer);
        }
        panel.newRowMode = Dialog.ManualRows;
        const off = objects.some(object => z5.locked(object.layer));
        buttons(["落地", act(toGround), off], ["复制", act(duplicate), off], ["删除", act(remove), off]);
    }

    function roomSection(map, room) {
        panel.addSeparator("房间　" + room.property("id") + "　" + room.property("width") + " × " + room.property("height"));
        const lock = (label, layer) => {
            const box = panel.addCheckBox(label, layer.locked);
            box.toggled.connect(on => {
                layer.locked = on;
                refresh();
            });
        };
        panel.addNewRow();
        panel.addLabel("锁定");
        lock("整个房间", room);
        for (const layer of room.layers) lock(layer.name, layer);
        panel.newRowMode = Dialog.SameWidgetRows;
        text("关卡名", () => map.property("name") || "", next => record(map, "修改关卡名", () => map.setProperty("name", next)));
        text("房间名", () => room.name, next => { if (open(room)) record(map, "修改房间名", () => { room.name = next; }); });
        const starts = [];
        for (const other of z5.rooms(map))
            for (const object of z5.objects(other))
                if (object.className === "player_start") starts.push([z5.fullId(object), other.name + " · " + name(object)]);
        if (starts.length) choice("关卡起点", starts, map.property("start"), id => record(map, "修改关卡起点", () => map.setProperty("start", id)));
        panel.newRowMode = Dialog.ManualRows;
        buttons(["新建房间…", () => levelDialog(map)], ["新建关卡…", () => levelDialog(null)]);
    }

    function show(map) {
        if (!panel) {
            panel = new Dialog("Zero5 关卡面板");
            panel.minimumWidth = WIDTH;
            panel.geometry = corner;
            panel.finished.connect(() => {  // Tiled deletes a dialog that is closed
                const { x, y, width, height } = panel.geometry;
                corner = Qt.rect(x, y, width, height);
                panel = null;
            });
        }
        panel.show();
        panel.raise();
        z5.reload();  // a module may have been added
        build();
        if (map && z5.rooms(map).length) tiled.trigger("Zero5Author");
    }

    // One form for a room of this map, or for a new level with its first room.
    let form = null;
    function levelDialog(map) {
        if (form) form.close();
        form = new Dialog(map ? "新建房间" : "新建关卡");
        form.finished.connect(() => { form = null; });
        form.newRowMode = Dialog.SameWidgetRows;
        const level = map ? null : form.addTextInput("关卡编号", "");
        const title = map ? null : form.addTextInput("关卡名", "");
        const id = form.addTextInput("房间编号", map ? "room-" + (z5.rooms(map).length + 1) : "room-1");
        const label = form.addTextInput("房间名", "");
        const size = (text, key, value) => {
            const spec = z5.registry().room.properties[key];
            const widget = form.addNumberInput(text + "（" + spec.min + " 起）");
            Object.assign(widget, { decimals: 0, minimum: spec.min, maximum: spec.max, singleStep: spec.step, suffix: " px", value });
            return widget;
        };
        const width = size("宽", "width", 480), height = size("高", "height", 160);
        form.addSeparator();
        const problem = form.addLabel("宽和高是 16 的倍数。编号用小写字母、数字和连字符，创建后不再改");
        form.addButton("创建").clicked.connect(() => {
            const spec = { id: id.text.trim(), name: label.text.trim(), width: width.value, height: height.value };
            if (spec.width % CELL || spec.height % CELL) {
                problem.text = "宽和高要是 16 的倍数";
                return;
            }
            if (map && tiled.activeAsset !== map) {
                problem.text = "先切回要加房间的地图";
                return;
            }
            try {
                if (map) look(addRoom(map, spec));
                else newLevel(Object.assign(spec, { level: level.text.trim(), title: title.text.trim() }));
            } catch (error) {
                problem.text = error.message;
                return;
            }
            if (form) form.close();
            show(tiled.activeAsset);
        });
        form.show();
    }

    // Tiled does not report undo, only that a map is unmodified again. Other steps
    // back show as soon as the mouse is over the canvas.
    function undone() {
        if (watched && !watched.modified) refresh();
    }

    function watch() {
        const map = tiled.activeAsset && tiled.activeAsset.isTileMap ? tiled.activeAsset : null;
        if (watched) {
            try {
                watched.selectedObjectsChanged.disconnect(refresh);
                watched.currentLayerChanged.disconnect(refresh);
                watched.modifiedChanged.disconnect(undone);
            } catch (error) { /* the map was closed */ }
        }
        watched = map;
        if (map) {
            map.selectedObjectsChanged.connect(refresh);
            map.currentLayerChanged.connect(refresh);
            map.modifiedChanged.connect(undone);
        }
        mode = "";
        message = "";
        refresh();
    }
    tiled.activeAssetChanged.connect(watch);
    watch();

    const objectMenus = ["Map", "MapView.Objects"];
    z5.action({ id: "Zero5Panel", text: "Zero5 关卡面板", shortcut: "F8", anywhere: true, run: show });
    z5.action({ id: "Zero5NewLevel", text: "新建关卡…", anywhere: true, run: () => levelDialog(null) });
    z5.action({ id: "Zero5NewRoom", text: "新建房间…", run: levelDialog });
    z5.action({ id: "Zero5Ground", text: "让选中的对象落地", menus: objectMenus, run: map => { toGround(map); refresh(); } });
    z5.action({ id: "Zero5Copy", text: "复制并换新编号", shortcut: "Ctrl+Alt+D", menus: objectMenus, run: map => { duplicate(map); refresh(); } });
    z5.action({ id: "Zero5Delete", text: "删除并检查引用", menus: objectMenus, run: map => { remove(map); refresh(); } });
    z5.action({ id: "Zero5Repair", text: "修复重复的编号和坐标", run: map => { repair(map); refresh(); } });

    // For later tools and the tests.
    z5.author = { settings, tool, setMode, place, move, duplicate, remove, toGround, repair, faults, problems, addRoom, newLevel,
        paint, ground, snap, box, roomAt, objectAt, select, nudge, show, redraw, refresh, press, hover, release, message: words, mode: () => mode };
});
