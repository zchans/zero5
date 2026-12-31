// Registered presets stay immutable. Group edits affect only this map.
var zero5 = zero5 || [];
zero5.push(function (z5) {
    z5.guardBox = function (object, fallback) {
        if (object.className !== "guard" || !z5.kind(object).properties.frame) return fallback;
        const frame = z5.value(object, "frame");
        return frame === "heavy" || (frame === "inherit" && z5.value(object, "template") === "armored_guard")
            ? [24, 36] : fallback;
    };

    z5.action({ id: "Zero5GuardProfiles", text: "切换同模板守卫…", run(map) {
        const selected = map.selectedObjects;
        if (selected.length !== 1 || selected[0].className !== "guard")
            return z5.tell("请先选中一名守卫。只改它时直接用属性面板。");
        const current = z5.value(selected[0], "template");
        if (!["factory_guard", "armored_guard"].includes(current)) return z5.tell("未登记的模板。");
        const next = current === "factory_guard" ? "armored_guard" : "factory_guard";
        const group = [];
        for (const room of z5.rooms(map))
            for (const object of z5.objects(room))
                if (object.className === "guard" && z5.value(object, "template") === current) group.push(object);
        if (!group.includes(selected[0])) return z5.tell("所选守卫不在房间内。");
        if (group.some(o => z5.locked(o.layer))) return z5.tell("有守卫在锁定的图层里，未修改。");
        if (!z5.ask("把本图以下守卫切到 " + next + "？保留各自的体型和射击覆盖。\n" +
                    group.map(z5.fullId).join("\n"))) return;
        map.macro("切换同模板守卫", () => group.forEach(o => z5.setValue(o, "template", next)));
    }});
});
