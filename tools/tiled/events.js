// Encounters and events: a picture of them over a room, a tool that draws relations and
// resizes areas, and a panel that lists them and makes the usual events. An encounter is an
// area; guards and bosses name it as their `group`. An event is one condition and one
// action about things in its own room. What they mean is in tools/level/ENCOUNTERS.md. The
// game reads the same table in prototype/scripts/runtime/level_events.gd.
var zero5 = zero5 || [];

zero5.push(function (z5) {
    const CELL = 16;
    const WRONG = 4;          // findings that are listed at once
    const PAGE = 8;           // lines about groups and events
    const EVERY = 800;        // ms between two looks at whether the map has changed
    const MOST = [1280, 960]; // of a larger room only the part around the mouse
    const EDGE = 5;           // px from the edge of an area where it is resized
    const ESCAPE = 16777216;
    // As in level_events.gd; test_tiled_events.py compares them.
    const WHEN = { clear: "encounter", start: "encounter", hp: "boss" };
    const DO = { open: "exit", shut: "exit", start: "encounter", phase: "boss", finish: "" };
    const LABELS = { encounter: "遭遇组", boss: "首领", exit: "出口" };
    const ENEMIES = ["guard", "boss"], KINDS = ["guard", "boss", "encounter", "event", "exit"];
    // Groups in the picture and the actions of events.
    const GROUPS = [0xb78bff, 0x4fd8ff, 0xffa64d, 0x8be65c, 0xff7ac8, 0xf5e663];
    const ACTIONS = { open: 0x4dffb8, shut: 0xff4a4a, start: 0xb78bff, phase: 0xff8a3d, finish: 0xffffff };

    let drag = null;          // { from, x, y, to, no, moved, map } or { area, edges, at, map }
    let placing = false;      // an encounter with the next click
    let status = "", page = 0, chosenRoom = 0;
    let seen = "", shown = "";
    const partner = {};       // what a recipe is about besides what is selected, by its kind

    const clamp = (value, low, high) => Math.max(low, Math.min(high, value));
    const openMap = () => tiled.activeAsset && tiled.activeAsset.isTileMap ? tiled.activeAsset : null;
    const named = object => object.name || object.property("id");
    const placed = object => z5.roomOf(object.layer).name + " · " + named(object);
    const size = room => [room.property("width"), room.property("height")];
    const byId = (a, b) => a.id < b.id ? -1 : 1;

    // --- the table ------------------------------------------------------------------

    // What happens in each room, as the game reads it. Returns { rooms: { id: { room, groups,
    // events, enemies, exits } }, of(room), faults: [{ why, text, ids, room }], openers(exit id),
    // finishers(room id) }. Two rooms can have one id until it is repaired: `rooms` has the first.
    function read(map) {
        const table = {
            rooms: {}, all: [], faults: [],
            of: room => table.all.find(here => here.room.id === room.id),
            openers: exit => [].concat(...table.all.map(here => here.events))
                .filter(event => event.can && event.do === "open" && event.target === exit),
            finishers: room => table.rooms[room] ? table.rooms[room].events.filter(event => event.can && event.do === "finish") : []
        };
        for (const room of z5.rooms(map)) {
            const own = object => Object.assign({ object, id: z5.fullId(object) }, ...Object.keys(z5.kind(object).properties)
                .map(key => ({ [key]: z5.value(object, key) })));
            const of = kinds => z5.objects(room).filter(object => kinds.includes(object.className)).map(own).sort(byId);
            const here = { room, id: room.property("id"), groups: of(["encounter"]), events: of(["event"]), exits: of(["exit"]), enemies: of(ENEMIES) };
            for (const group of here.groups) {
                group.members = here.enemies.filter(enemy => enemy.group === group.id);
                group.numbers = group.members.map(enemy => enemy.wave).filter((wave, i, all) => all.indexOf(wave) === i).sort((a, b) => a - b);
            }
            table.rooms[here.id] = table.rooms[here.id] || here;
            table.all.push(here);
            look(here, (why, text, item) => table.faults.push({ why, text: placed(item.object) + " " + text, ids: [item.id], room: here.id }), table);
        }
        return table;
    }

    // What does not fit together, the same as `faults` in level_events.gd.
    function look(here, fault, table) {
        const things = here.groups.concat(here.enemies, here.exits);
        // These two cannot be exported, so the game never sees them.
        if (table.rooms[here.id] !== here) table.faults.push({ why: "double", ids: [], room: here.id, text: "有两个房间的编号都是 " + here.id + "，先在关卡面板（F8）点「修复编号和坐标」" });
        for (const enemy of here.enemies)
            if (enemy.group && !here.groups.some(group => group.id === enemy.group)) fault("gone", "归的遭遇组 " + enemy.group + " 不在这个房间里，重新选一个", enemy);
        const get = id => things.find(thing => thing.id === id);
        const isA = (id, kind) => !!get(id) && get(id).object.className === kind;
        for (const event of here.events) {
            const wrong = [];
            const check = (id, kind, part) => {
                if (!id) wrong.push("没有选" + part + "的" + LABELS[kind]);
                else if (!get(id)) wrong.push(part + "里的 " + id + " 不在这个房间里");
                else if (!isA(id, kind)) wrong.push(part + "要的是" + LABELS[kind] + "，" + named(get(id).object) + " 不是");
            };
            check(event.source, WHEN[event.when], "条件");
            if (DO[event.do]) check(event.target, DO[event.do], "动作");
            event.fits = !wrong.length;
            event.can = false;
            if (wrong.length) fault("unfit", "不会发生，" + wrong.join("，"), event);
        }
        // Whether it can happen at all: from the groups that begin by themselves on.
        const groupOf = id => here.groups.find(group => group.id === id);
        const home = event => event.when === "hp" ? groupOf(get(event.source).group) : groupOf(event.source);
        for (const group of here.groups) group.begins = group.trigger !== "event";
        for (let more = true; more;) {
            more = false;
            for (const event of here.events) {
                if (event.can || !event.fits || home(event) && !home(event).begins) continue;
                event.can = more = true;
                if (event.do === "start") groupOf(event.target).begins = true;
            }
        }
        for (const group of here.groups) {
            if (!group.members.length) fault("empty", "里没有敌人，一开始就算清空", group);
            if (!group.begins) fault("idle", "不会开始，没有事件开始它", group);
            const missing = group.numbers.findIndex((number, i) => number !== i + 1);
            if (missing >= 0) fault("wave", "没有第 " + (missing + 1) + " 波，按先后接着出现", group);
        }
        for (const event of here.events)
            if (event.can && event.do === "shut" && !table.openers(event.target).length && !here.events.some(other => other.can && other.do === "open" && other.target === event.target))
                fault("closed", "关上 " + named(get(event.target).object) + " 以后，没有事件把它打开", event);
        // How often each group can begin in one visit, at most, like _number() in level_events.gd.
        const starting = here.events.filter(event => event.can && event.do === "start");
        for (const group of here.groups) group.starts = group.trigger === "event" ? 0 : 1;
        for (let more = true; more;) {
            more = false;
            for (const group of here.groups) {
                const count = starting.filter(event => event.target === group.id)
                    .reduce((sum, event) => sum + Math.min(event.times, home(event) ? home(event).starts : 1), group.trigger === "event" ? 0 : 1);
                more = more || count > group.starts;
                group.starts = count;
            }
        }
        for (const group of here.groups.filter(group => group.starts > 1)) {
            const found = [], waiting = [group];
            while (waiting.length) {
                const from = waiting.pop();
                for (const event of starting) {
                    if (home(event) !== from) continue;
                    if (event.target === group.id && !found.includes(group)) fault("loop", "会重复出现，由 " + named(event.object) + " 再次开始，最多再来 " + (group.starts - 1) + " 次", group);
                    if (found.includes(groupOf(event.target))) continue;
                    found.push(groupOf(event.target));
                    waiting.push(groupOf(event.target));
                }
            }
        }
    }

    // What table and picture are made of, to notice when it changes.
    const content = map => JSON.stringify([map.fileName, z5.rooms(map).map(room =>
        [room.id, room.name, room.property("id"), room.offset.x, room.offset.y, size(room), room.layers.map(layer => z5.locked(layer)),
            z5.objects(room).filter(object => KINDS.includes(object.className))
                .map(object => [object.id, object.name, object.className, object.x, object.y, object.width, object.height, object.properties()])])]);

    // --- sentences --------------------------------------------------------------------

    function called(map, id) {
        const object = id && z5.find(map, id);
        return object ? named(object) : id || "？";
    }

    // "当 伏兵 清空 → 打开 东门"
    function sentence(map, event) {
        const from = called(map, event.source), to = called(map, event.target);
        const when = { clear: from + " 清空", start: from + " 开始", hp: event.hp ? from + " 剩 " + event.hp + "% 生命" : from + " 被打倒" }[event.when];
        const what = { open: "打开 " + to, shut: "关上 " + to, start: "开始 " + to, phase: to + " 进第二阶段", finish: "通关" }[event.do];
        return "当 " + when + " → " + (event.delay ? "过 " + event.delay + " 帧" : "") + what + (event.times > 1 ? "，最多 " + event.times + " 次" : "");
    }

    function about(group) {
        const trigger = { area: "走进框里", room: "进房间", event: "等事件" }[group.trigger];
        return named(group.object) + "　" + trigger + "，" + (group.members.length ? group.numbers.length + " 波，共 " + group.members.length + " 个，同时最多 " + group.limit + " 个" : "还没有敌人");
    }

    // --- the picture ------------------------------------------------------------------

    // The room that is worked on: that of the current layer, else the first.
    const current = map => z5.roomOf(map.currentLayer) || z5.rooms(map)[0] || null;

    function outline(object) {
        const kind = z5.kind(object);
        if (object.className === "exit") return z5.connections.mouth(object);
        if (kind.shape !== "point") return [object.x, object.y, object.width, object.height];
        const [w, h] = kind.preview.box;
        return [Math.round(object.x - w / 2), kind.anchor === "center" ? Math.round(object.y - h / 2) : object.y - h, w, h];
    }
    const middle = object => {
        const [x, y, w, h] = outline(object);
        return [x + w / 2, y + h / 2];
    };

    // All that the body of a boss covers: it hovers at both ends of its dash, see _boss() in check_stage.gd.
    function flight(object, width) {
        const end = object.x + z5.value(object, "dash") * (object.x < width / 2 ? 1 : -1);
        return [[object.x - 15, object.y - 87, 30, 82], [end - 15, object.y - 87, 30, 82],
            [Math.min(object.x, end) - 15, object.y - 61, Math.abs(end - object.x) + 30, 56]];
    }

    function draw(map, mouse) {
        const room = current(map), terrain = room && z5.layer(room, "terrain");
        if (!terrain) {
            shown = "";
            return z5.overlay(tool, []);
        }
        if (map.currentLayer !== terrain) map.currentLayer = terrain;  // the picture shows only then
        seen = content(map);
        const all = size(room), at = mouse || [all[0] / 2, all[1] / 2];
        const part = [0, 1].map(i => {
            const long = Math.min(all[i], MOST[i]);
            return [clamp(Math.round((at[i] - long / 2) / CELL) * CELL, 0, all[i] - long), long];
        });
        const chosen = map.selectedObjects.map(object => object.id);
        const key = JSON.stringify([part, room.id, chosen, seen, drag && [drag.x, drag.y, drag.moved, drag.to && drag.to.id, drag.at], placing && mouse]);
        if (key === shown) return;
        shown = key;
        const here = read(map).of(room);
        const picture = z5.picture(part[0][0], part[1][0], part[0][1], part[1][1]);
        const strong = color => (0xff000000 + color) >>> 0, light = (color, alpha) => (alpha * 0x1000000 + color) >>> 0;
        picture.frames(0, 0, all[0], all[1], light(0xffffff, 176), 1);
        const show = (object, color, count, alpha) => {
            const [x, y, w, h] = outline(object);
            picture.fill(x, y, w, h, light(color, alpha));
            picture.frames(x, y, w, h, strong(color), count + chosen.includes(object.id));
        };
        const colors = {};
        here.groups.forEach((group, i) => { colors[group.id] = GROUPS[i % GROUPS.length]; });
        for (const exit of here.exits) show(exit.object, exit.gate === "shut" ? ACTIONS.shut : ACTIONS.open, 1, 50);
        for (const group of here.groups) {
            const color = colors[group.id], area = drag && drag.area && drag.area.id === group.object.id && drag.at || outline(group.object);
            const [x, y, w, h] = area, waits = group.trigger !== "area";  // then its place does not matter
            const strongly = chosen.includes(group.object.id);
            picture.fill(x, y, w, h, light(color, waits ? 15 : strongly ? 70 : 45));
            if (!waits) picture.frames(x, y, w, h, strong(color), strongly ? 3 : 2);
            else [[x, y, x + w, y], [x, y + h, x + w, y + h], [x, y, x, y + h], [x + w, y, x + w, y + h]]
                .forEach(line => picture.line(line[0], line[1], line[2], line[3], strong(color), strongly ? 3 : 2, 6));
            for (const enemy of group.members) {
                const to = middle(enemy.object);
                picture.line(x + w / 2, y + h / 2, to[0], to[1], light(color, 150), 1);
            }
        }
        for (const enemy of here.enemies) {
            const color = colors[enemy.group] || 0xd0d0d0, [x, y, , tall] = outline(enemy.object);
            if (enemy.object.className === "boss")
                for (const [left, top, w, h] of flight(enemy.object, all[0])) picture.fill(left, top, w, h, light(color, chosen.includes(enemy.object.id) ? 80 : 45));
            show(enemy.object, color, 2, 90);
            if (!colors[enemy.group]) continue;
            // Beside the feet: the name that Tiled writes covers the head.
            if (!/^\d+$/.test(enemy.wave)) continue;  // added by hand
            const wide = 8 * String(enemy.wave).length + 2;
            picture.fill(x - wide - 3, y + tall - 15, wide, 14, 0xc0000000);
            picture.digits(String(enemy.wave), x - wide - 1, y + tall - 13, 2, strong(color));
        }
        for (const event of here.events) {
            const from = event.source && z5.find(map, event.source), to = DO[event.do] && event.target && z5.find(map, event.target);
            const color = event.can ? ACTIONS[event.do] : 0x909090, own = chosen.includes(event.object.id), at = [event.object.x, event.object.y];
            if (from) {
                const start = middle(from);
                picture.line(start[0], start[1], at[0], at[1], light(color, 200), own ? 3 : 1, 6);
            }
            if (to) picture.arrow(at, middle(to), strong(color), own ? 4 : 2);
            show(event.object, color, 2, 160);
        }
        if (drag && drag.from && drag.moved)
            picture.arrow(middle(drag.from), drag.to ? middle(drag.to) : [drag.x - room.offset.x, drag.y - room.offset.y], drag.to ? 0xffffffff : 0xffb0b0b0, 4);
        if (placing && mouse) picture.frames(Math.round(mouse[0]) - 24, Math.round(mouse[1]) - 48, 48, 96, 0xffffffff, 2);
        z5.overlay(tool, [picture]);
    }

    // --- changes ------------------------------------------------------------------------

    function say(text) {
        status = text;
        if (tool) tool.statusInfo = text;
        renew();
        return false;
    }

    // The panel of the levels shows the same objects.
    function renew() {
        refresh();
        z5.author.refresh();
    }

    const free = layer => !z5.locked(layer) || say("「" + layer.name + "」已锁定，先在关卡面板或图层栏解锁");

    // One undo step for one property of some objects.
    function change(map, objects, key, value) {
        objects = objects.filter(object => z5.value(object, key) !== value);
        if (!objects.length || !objects.every(object => free(object.layer))) return false;
        const label = z5.kind(objects[0]).properties[key].label;
        map.macro("修改" + (objects.length > 1 ? " " + objects.length + " 个对象" : named(objects[0])) + "的" + label, () => objects.forEach(object => z5.setValue(object, key, value)));
        return true;
    }

    // Puts enemies into a group, or takes them out of theirs for null.
    function join(map, enemies, group) {
        const id = group ? z5.fullId(group) : "", names = enemies.map(named).join("、");
        if (enemies.every(enemy => z5.value(enemy, "group") === id)) return say(group ? "已经是这样：" + names + " 归 " + named(group) : names + " 本来就不归任何组");
        if (!change(map, enemies, "group", id)) return false;
        return say(names + (group ? " 归 " + named(group) : " 不归任何组，进房间时就在")) || true;
    }

    // A place for the marker of an event: above what it is about, and so far from the other
    // markers that the names above them can be read, if there is room for that.
    function spot(room, source) {
        const [x, y, w] = outline(source), taken = z5.objects(room).filter(object => object.className === "event"), most = size(room)[0] - 8;
        const top = clamp(Math.round((y - 32) / 8) * 8, 16, size(room)[1] - 16), start = clamp(Math.round((x + w / 2) / 8) * 8, 8, most);
        for (const gap of [72, 48, 24])
            for (let i = 0; i * gap <= 2 * most; i++) {
                const at = start + (i % 2 ? 1 : -1) * Math.ceil(i / 2) * gap;
                if (at >= 8 && at <= most && !taken.some(other => Math.abs(other.x - at) < gap && Math.abs(other.y - top) < 32)) return [at, top];
            }
        return [start, top];
    }

    // The events of a recipe that are not there yet, with other `changes` as [object, key,
    // value], in one undo step. An event is { name, when, source, hp, do, target }; source and
    // target are objects.
    function add(map, title, events, changes = []) {
        const source = events[0].source, room = z5.roomOf(source.layer);
        const values = event => ({ when: event.when, source: z5.fullId(event.source), hp: event.hp === undefined ? 50 : event.hp, do: event.do, target: event.target ? z5.fullId(event.target) : "" });
        const same = event => read(map).of(room).events.find(other => {
            const own = values(event);
            return Object.keys(own).every(key => own[key] === other[key] || key === "hp" && event.when !== "hp" || key === "target" && !DO[event.do]);
        });
        const missing = events.filter(event => !same(event));
        changes = changes.filter(([object, key, value]) => z5.value(object, key) !== value);
        const layers = changes.map(([object]) => object.layer).concat(missing.length ? [z5.layer(room, "events") || room] : []);
        if (!layers.every(free)) return false;
        if (!missing.length && !changes.length) {
            z5.author.select(map, room, [same(events[0]).object]);
            return say("已经有了：" + sentence(map, same(events[0])));
        }
        const made = [];
        map.macro(title, () => {
            for (const [object, key, value] of changes) z5.setValue(object, key, value);
            for (const event of missing) {
                const at = spot(room, event.source), object = z5.author.place(map, room, "event", at[0], at[1], true), own = values(event);
                const used = z5.objects(room).filter(other => other !== object).map(other => other.name);
                object.name = used.includes(event.name) ? object.name.replace(/^\D*/, event.name + " ") : event.name;
                for (const key in own) z5.setValue(object, key, own[key]);
                made.push(object);
            }
        });
        z5.author.select(map, room, made.length ? made.slice(0, 1) : [source]);
        const table = read(map), told = made.map(object => sentence(map, table.of(room).events.find(event => event.object.id === object.id)));
        // Each of them opens it. Who wants all of them to be beaten has to put them in a row.
        const several = events.some(event => event.do === "open" && table.openers(z5.fullId(event.target)).length > 1);
        return say((made.length ? "已加上：" + told.join("；") : title + "：已改好") + (several ? "。这个出口有几条开门的事件，先发生的就会打开它" : "")) || true;
    }

    // What the buttons do. `other` is the exit or group that is chosen beside them.
    const beaten = object => object.className === "boss" ? { when: "hp", source: object, hp: 0 } : { when: "clear", source: object };
    const recipes = {
        opens: (map, object, exit) => add(map, "打完" + named(object) + "才开门",
            [Object.assign({ name: object.className === "boss" ? "打倒开门" : "清空开门", do: "open", target: exit }, beaten(object))], [[exit, "gate", "shut"]]),
        shuts: (map, group, exit) => add(map, named(group) + "开始时关门", [{ name: "开始时关门", when: "start", source: group, do: "shut", target: exit },
            { name: "清空开门", when: "clear", source: group, do: "open", target: exit }]),
        next: (map, object, group) => add(map, "打完" + named(object) + "再来一组", [Object.assign({ name: "再来一组", do: "start", target: group }, beaten(object))], [[group, "trigger", "event"]]),
        rage: (map, boss) => add(map, named(boss) + "半血换阶段", [{ name: "半血换阶段", when: "hp", source: boss, hp: 50, do: "phase", target: boss }]),
        ends: (map, object) => add(map, "打完" + named(object) + "就通关", [Object.assign({ name: object.className === "boss" ? "打倒就通关" : "清空就通关", do: "finish" }, beaten(object))])
    };

    // What a line drawn from one thing to another means, or a text that says why nothing.
    function relation(from, to) {
        if (!to || to.id === from.id) return "";
        const enemy = ENEMIES.includes(from.className) ? from : ENEMIES.includes(to.className) ? to : null;
        const group = [from, to].find(object => object.className === "encounter");
        if (enemy && group) return { text: named(enemy) + " 归 " + named(group), run: map => join(map, [enemy], group) };
        if (from.className === "guard") return "守卫只能连到遭遇组的框";
        if (from.className === "exit") return "从遭遇组或首领拖到出口";
        if (to.className === "exit") return { text: "打完 " + named(from) + " → 打开 " + named(to), run: map => recipes.opens(map, from, to) };
        if (to.className === "encounter") return { text: "清空 " + named(from) + " → 开始 " + named(to), run: map => recipes.next(map, from, to) };
        return "连不到这里";
    }

    // --- the tool -------------------------------------------------------------------------

    // What is at a place of a room: enemies, events and exits come before areas.
    function hit(room, x, y) {
        const inside = (object, by) => {
            const [left, top, w, h] = outline(object);
            return x >= left - by && x <= left + w + by && y >= top - by && y <= top + h + by;
        };
        const found = z5.objects(room).filter(object => KINDS.includes(object.className) && inside(object, object.className === "encounter" ? EDGE : 2));
        const area = object => { const [, , w, h] = outline(object); return w * h; };
        return found.sort((a, b) => (a.className === "encounter") - (b.className === "encounter") || area(a) - area(b))[0] || null;
    }

    // The edges of an area near a place, as [left, top, right, bottom], or null.
    function edgesAt(object, x, y) {
        const near = [x - object.x, y - object.y, x - object.x - object.width, y - object.y - object.height].map(far => Math.abs(far) <= EDGE);
        if (near[0] && near[2]) near[x < object.x + object.width / 2 ? 2 : 0] = false;
        if (near[1] && near[3]) near[y < object.y + object.height / 2 ? 3 : 1] = false;
        return near.some(edge => edge) ? near : null;
    }

    // The area with these edges at the mouse, in steps like those of the panel of the levels.
    function resized(room, object, edges, x, y, fine) {
        const step = fine ? 1 : z5.author.settings.step, least = z5.kind(object).min_width, low = z5.kind(object).min_height, all = size(room);
        const to = [x, y].map((value, i) => clamp(Math.round(value / step) * step, 0, all[i]));
        const sides = [object.x, object.y, object.x + object.width, object.y + object.height];
        if (edges[0]) sides[0] = Math.min(to[0], sides[2] - least);
        if (edges[1]) sides[1] = Math.min(to[1], sides[3] - low);
        if (edges[2]) sides[2] = Math.max(to[0], sides[0] + least);
        if (edges[3]) sides[3] = Math.max(to[1], sides[1] + low);
        return [sides[0], sides[1], sides[2] - sides[0], sides[3] - sides[1]];
    }

    // The keys for undo work while the button is held, and can take away the object itself.
    function dropLost(map) {
        if (!drag || content(map) === drag.map) return false;
        drag = null;
        say("地图变了，这次拖动已取消");
        return true;
    }

    function hover(map, x, y, fine) {
        const lost = dropLost(map), under = z5.author.roomAt(map, x, y);
        const room = drag ? drag.room : under || current(map);
        if (!room) return;
        const terrain = z5.layer(room, "terrain");
        const other = terrain && current(map) !== room;
        if (terrain && map.currentLayer !== terrain) map.currentLayer = terrain;
        x -= room.offset.x;
        y -= room.offset.y;
        if (drag) {
            // The first pixels of a drag do nothing, so a click only selects.
            drag.moved = drag.moved || Math.hypot(x - drag.start[0], y - drag.start[1]) >= 4;
            if (drag.moved && drag.area) {
                drag.at = resized(room, drag.area, drag.edges, x, y, fine);
                status = named(drag.area) + "　" + drag.at[2] + " × " + drag.at[3];
            } else if (drag.moved) {
                const to = under === room ? hit(room, x, y) : null, found = relation(drag.from, to);
                Object.assign(drag, { x: x + room.offset.x, y: y + room.offset.y, to: found.run ? to : null, run: found.run });
                status = found.text || found || (under && under !== room ? "只能连同一个房间里的" : named(drag.from) + " → ……");
            }
            tool.statusInfo = status;
        }
        const before = seen;
        draw(map, [x, y]);
        if (seen === before && !other) return;
        if (!drag && !lost && !placing) status = "";  // that was about something else
        renew();
    }

    function press(map, button, x, y, fine) {
        if (button === 4) return;  // moves the view
        if (button !== 1) {
            if (!drag && !placing) return z5.author.setMode("");
            drag = null;
            placing = false;
            say("没有改动");
            return draw(map);
        }
        const room = z5.author.roomAt(map, x, y);
        if (!room) {
            if (placing) return say("点在房间里面");
            map.selectedObjects = [];
            return say("从敌人、遭遇组或首领拖起");
        }
        x -= room.offset.x;
        y -= room.offset.y;
        if (placing) {
            const made = z5.author.place(map, room, "encounter", x, y, fine);
            placing = !made;
            say(made ? "已放下 " + named(made) + "。拖边改大小，从敌人拖线到框上" : z5.author.message());
            return draw(map, [x, y]);
        }
        const object = hit(room, x, y), kind = object ? object.className : "";
        z5.author.select(map, room, object ? [object] : []);
        const edges = kind === "encounter" && edgesAt(object, x, y);
        const held = object && kind !== "event";
        if (held && free(object.layer))
            drag = Object.assign({ room, start: [x, y], moved: false, map: content(map) }, edges ? { area: object, edges } : { from: object });
        if (drag || !held) say({ guard: "拖到遭遇组的框上，就归那一组", boss: "拖到遭遇组的框上，或拖到出口上", exit: "从遭遇组或首领拖到这里",
            encounter: edges ? "拖动改大小" : "拖到出口上清空开门，拖到敌人上收进组", event: "在面板里改这条事件" }[kind] || "从敌人、遭遇组或首领拖起");
        draw(map, [x, y]);
    }

    function release(map) {
        dropLost(map);
        const done = drag;
        drag = null;
        if (done && done.moved && done.run) done.run(map);
        else if (done && done.moved && done.at) {
            const [x, y, w, h] = done.at, area = done.area;
            if ([x, y, w, h].join() !== [area.x, area.y, area.width, area.height].join()) map.macro("改大小" + named(area), () => {
                area.pos = Qt.point(x, y);
                area.size = Qt.size(w, h);
            });
            say(named(area) + "　" + w + " × " + h);
        } else if (done && done.moved) say("没有改动。只能拖到同一个房间的框、首领或出口上");
        draw(map);
        refresh();
    }

    const tool = tiled.registerTool("Zero5Events", {
        name: "遭遇组和事件",
        activated() {
            shown = "";
            if (this.map) draw(this.map);
            refresh();
        },
        deactivated() {
            drag = null;
            placing = false;
            refresh();
        },
        mouseMoved(x, y, modifiers) { if (this.map) hover(this.map, x, y, !!(modifiers & 33554432)); },
        mousePressed(button, x, y, modifiers) { if (this.map) press(this.map, button, x, y, !!(modifiers & 33554432)); },
        mouseReleased() { if (this.map) release(this.map); },
        keyPressed(key) { if (this.map && key === ESCAPE) press(this.map, 2, 0, 0); },
        updateStatusInfo() { this.statusInfo = status; },
        updateEnabledState() { this.enabled = !!this.map && z5.rooms(this.map).length > 0; }
    });

    function start(map) {
        panel.show();
        if (map && z5.rooms(map).length) z5.take("Zero5Events", tool);
        say("从敌人拖到框上归组，从框或首领拖到出口上开门");
    }

    // --- the panel --------------------------------------------------------------------------

    const WIDTH = 440;
    const panel = z5.panel({ title: "Zero5 遭遇组和事件", at: [24, 130], width: WIDTH, build, failed: say });  // over the docks on the left
    const { refresh } = panel;

    // Tiled does not tell about undo.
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
        z5.take("Zero5Events", tool);
        draw(map);
        refresh();
    }

    // In half widths, as Chinese characters are twice as wide.
    function short(text, most = 56) {
        let wide = 0;
        for (let i = 0; i < text.length; i++) {
            wide += text.charCodeAt(i) > 0x2000 ? 2 : 1;
            if (wide > most) return text.slice(0, i - 1) + "…";
        }
        return text;
    }

    function build(ui) {
        const { dialog, button, label, row, choice } = ui, map = openMap(), rooms = map ? z5.rooms(map) : [];
        watch(true);
        button(z5.inHand(tool) ? "● 画关系" : "画关系", () => start(map), rooms.length > 0);
        button(placing ? "● 放遭遇组" : "放遭遇组", () => {
            z5.take("Zero5Events", tool);
            placing = true;
            say("在房间里点一下，框会落到地面。按住 Shift 不落地");
        }, rooms.length > 0);
        // The keys for these do nothing while the panel has the focus.
        button("撤销", () => { map.undo(); renew(); }, !!map);
        button("重做", () => { map.redo(); renew(); }, !!map);
        row();
        const room = map && current(map);
        if (room) {
            choice("房间", rooms.map(other => [other.id, other.name]), room.id, id => show(map, { room: rooms.find(other => other.id === id).property("id") }));
            row();
            if (chosenRoom !== room.id) page = 0;
            chosenRoom = room.id;
            seen = content(map);
            const table = read(map), here = table.of(room);
            for (const text of z5.stray(map)) label(text);
            // The list comes first, so that its rows stay where they are when one is chosen.
            list(ui, map, here);
            selection(ui, map, here);
            faults(ui, map, table.faults);
        } else label(map ? "这张地图里还没有房间" : "没有打开地图");
        // At the end, so that nothing moves away under the mouse.
        dialog.addSeparator();
        row();
        label(status || "从敌人拖到框上归组，从框或首领拖到出口上开门");
    }

    function faults({ dialog, button, label, row }, map, found) {
        dialog.addSeparator(found.length ? "看一下这 " + found.length + " 处" : "都对得上");
        row();
        for (const { text, ids } of found.slice(0, WRONG)) {
            button(short(text), () => {
                status = text;
                show(map, { ids });
            });
            row();
        }
        if (found.length > WRONG) label("另有 " + (found.length - WRONG) + " 处");
    }

    function list({ dialog, button, label, row }, map, here) {
        dialog.addSeparator(here.room.name + "里的组和事件");
        row();
        const lines = [];
        for (const group of here.groups) {
            lines.push([about(group), group.id]);
            for (const number of group.numbers)
                lines.push(["　第 " + number + " 波　" + group.members.filter(enemy => enemy.wave === number).map(enemy => named(enemy.object)).join("、"),
                    ...group.members.filter(enemy => enemy.wave === number).map(enemy => enemy.id)]);
        }
        for (const event of here.events) lines.push([sentence(map, event), event.id]);
        if (!lines.length) label("还没有。点「放遭遇组」，再从守卫拖一条线到框上");
        const pages = Math.max(1, Math.ceil(lines.length / PAGE));
        page = clamp(page, 0, pages - 1);
        for (const [text, ...ids] of lines.slice(page * PAGE, (page + 1) * PAGE)) {
            button(short(text), () => show(map, { ids }));
            row();
        }
        if (pages > 1) {
            const turn = by => () => { page += by; refresh(); };
            button("上一页", turn(-1), page > 0);
            button("下一页", turn(1), page < pages - 1);
            dialog.addLabel((page + 1) + " / " + pages);
            row();
        }
    }

    // What can be changed about the selected objects: enemies, one encounter or one event.
    function selection(ui, map, here) {
        const { dialog, label, row } = ui;
        const objects = map.selectedObjects.filter(object => KINDS.includes(object.className) && z5.roomOf(object.layer) === here.room);
        const one = objects.length === 1 ? objects[0] : null;
        const enemies = objects.length && objects.every(object => ENEMIES.includes(object.className)) ? objects : [];
        dialog.addSeparator(one ? "选中 " + z5.kind(one).label + "　" + named(one) : objects.length ? "选中 " + objects.length + " 个对象" : "没有选中");
        row();
        const locked = objects.some(object => z5.locked(object.layer));
        const field = (key, list = objects) => {
            const spec = z5.kind(list[0]).properties[key], value = z5.value(list[0], key), save = next => { change(map, list, key, next); draw(map); renew(); };
            // A number that none of them has, so that each one that can be meant is a change.
            const mixed = list.some(object => z5.value(object, key) !== value);
            if (spec.values) ui.choice(spec.label, spec.values.map(v => [v, spec.labels[v]]), value, save, !locked);
            else if (mixed) ui.number(spec.label, { min: spec.min - 1, max: spec.max, suffix: "（不一样）" }, spec.min - 1, next => { if (next >= spec.min) save(next); }, !locked);
            else ui.number(spec.label, { min: spec.min, max: spec.max, suffix: z5.unit(spec) }, value, save, !locked);
        };
        // Objects of one kind in this room.
        const pick = (key, kind, empty) => {
            const value = z5.value(objects[0], key), fits = here.groups.concat(here.enemies, here.exits).filter(thing => thing.object.className === kind);
            const options = [["", empty]].concat(fits.map(thing => [thing.id, named(thing.object)]));
            const mixed = objects.some(object => z5.value(object, key) !== value);
            if (mixed) options.unshift([null, "（不一样）"]);
            else if (!options.some(option => option[0] === value)) options.push([value, called(map, value) + (z5.find(map, value) ? "（选错了）" : "（不存在）")]);
            ui.choice(z5.kind(objects[0]).properties[key].label, options, mixed ? null : value, next => { if (next !== null) change(map, objects, key, next); draw(map); renew(); }, !locked);
        };
        if (enemies.length) {
            pick("group", "encounter", "（不归组，进房间就在）");
            field("wave");
            row();
            if (one && one.className === "boss") {
                field("dash");
                row();
                cook(ui, map, here, one, locked);
            }
        } else if (one && one.className === "encounter") {
            field("trigger");
            field("again");
            row();
            field("limit");
            field("gap");
            row();
            cook(ui, map, here, one, locked);
        } else if (one && one.className === "event") {
            const when = z5.value(one, "when"), what = z5.value(one, "do");
            field("when");
            pick("source", WHEN[when], "（没有选）");
            if (when === "hp") field("hp");
            row();
            field("do");
            if (DO[what]) pick("target", DO[what], "（没有选）");
            row();
            field("delay");
            field("times");
            ui.button("删除这条", () => { z5.author.remove(map); draw(map); renew(); }, !locked);
            row();
        } else if (one) label("从遭遇组或首领拖一条线到这个出口，打完就开门");
        else label(objects.length ? "只能一起改敌人的组和波次" : "点一个守卫、首领、遭遇组或事件");
    }

    // The usual events about an encounter or a boss.
    function cook(ui, map, here, object, locked) {
        const { button, row } = ui, boss = object.className === "boss";
        const lists = { exit: here.exits, encounter: here.groups.filter(group => group.object.id !== object.id && !(boss && group.id === z5.value(object, "group"))) };
        const other = {};
        for (const kind of ["exit", "encounter"]) {
            const known = lists[kind].find(thing => thing.id === partner[kind]) || lists[kind][0];
            other[kind] = known && known.object;
            ui.choice(kind === "exit" ? "哪个出口" : "哪一组", known ? lists[kind].map(thing => [thing.id, named(thing.object)]) : [["", "（没有）"]], known ? known.id : "",
                id => { partner[kind] = id; }, !!known);
        }
        row();
        const make = (text, recipe, kind) => button(text, () => {
            const chosen = kind && (lists[kind].find(thing => thing.id === partner[kind]) || lists[kind][0]);
            recipe(map, object, chosen && chosen.object);
            draw(map);
        }, !locked && (!kind || !!other[kind]));
        make(boss ? "打倒开门" : "清空开门", recipes.opens, "exit");
        if (boss) make("半血换阶段", recipes.rage);
        else make("开始时关门", recipes.shuts, "exit");
        make(boss ? "打倒后来一组" : "清空后再来一组", recipes.next, "encounter");
        make(boss ? "打倒就通关" : "清空就通关", recipes.ends);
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
        placing = false;
        shown = "";
        refresh();
    });

    z5.action({ id: "Zero5Encounters", text: "遭遇组和事件…", shortcut: "F4", anywhere: true, run: start });

    // Also for rooms.js and the tests.
    z5.events = { read, sentence, about, join, change, recipes, relation, hit, tool, press, hover, release, start, show: panel.show, status: () => status,
        place: on => { placing = on; } };
});
