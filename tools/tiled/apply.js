// Puts the changes of an accepted plan into the open map, as one undo step. Either all of
// them are made or none, and the file of the map is left alone.
var zero5 = zero5 || [];

zero5.push(function (z5) {
    const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

    function layerFor(map, change) {
        const room = z5.rooms(map).find(room => room.property("id") === change.id.split(".")[0]);
        return room && z5.layer(room, z5.registry().kinds[change.kind].layer);
    }

    // Why a change cannot be made, or "". `changes` are those of proposal.py, which has
    // checked them on a copy; this is about what happened to the open map since.
    function refusal(map, change) {
        const object = z5.find(map, change.id);
        if (change.op === "add") {
            const layer = layerFor(map, change);
            return object ? "编号已经用过" : !layer ? "没有放它的图层" : z5.locked(layer) ? "图层或房间已锁定" : "";
        }
        if (!object || object.className !== change.kind) return "已经不在地图里";
        if (z5.locked(object.layer)) return "图层或房间已锁定";
        if (change.op === "remove") return z5.references(map, change.id).length ? "还有别处在用" : "";
        const now = change.field === "at" ? [object.x, object.y] : z5.value(object, change.field);
        return same(now, change.before) ? "" : "已经改过";
    }

    const make = {
        move: (map, change) => { z5.find(map, change.id).pos = Qt.point(...change.after); },
        set: (map, change) => z5.setValue(z5.find(map, change.id), change.field, change.after),
        remove: (map, change) => map.removeObjects([z5.find(map, change.id)]),
        add: (map, change) => {
            const object = new MapObject(MapObject.Point, change.after.name);
            object.className = change.kind;
            object.pos = Qt.point(...change.after.at);
            object.setProperty("id", change.id.split(".")[1]);
            for (const key in change.after.properties) z5.setValue(object, key, change.after.properties[key]);
            layerFor(map, change).addObject(object);
        }
    };

    // `candidate` is the file of the checked copy. Unless the map comes out just like it,
    // everything is taken back and an error is thrown.
    z5.apply = function (map, changes, candidate, text) {
        for (const change of changes) {
            const why = refusal(map, change);
            if (why) throw new Error(change.id + " " + why);
        }
        const wanted = z5.content(tiled.mapFormat("json").read(candidate));
        let failed = null;  // Tiled does not pass on what is thrown in a macro
        map.macro(text, () => {
            try {
                for (const change of changes) make[change.op](map, change);
                if (z5.content(map) !== wanted) throw new Error("改完的地图和检查过的不一样");
            } catch (error) {
                failed = error;
            }
        });
        if (!failed) return;
        map.undo();
        map.macro(text, () => {});  // else redo would bring back half of it
        map.undo();
        throw failed;
    };
});
