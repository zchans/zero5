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
    // Places in the map that name this object, for people to read.
    z5.references = function (map, id) {
        const found = map.property("start") === id ? ["关卡起点"] : [];
        for (const room of z5.rooms(map))
            for (const object of z5.objects(room)) {
                const kind = z5.kind(object);
                for (const key in kind ? kind.properties : {})
                    if (kind.properties[key].ref && z5.value(object, key) === id)
                        found.push(z5.fullId(object) + " 的" + kind.properties[key].label);
            }
        return found;
    };

    zero5 = { push: install, api: z5 };
    for (const installer of waiting) install(installer);
})();
