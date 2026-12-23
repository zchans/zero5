// ED13: Tiled helpers for interactive props, hazards, pickups, switches,
// terminals and checkpoints. Adds canvas preview overlays (moving platform
// travel, polarity red/blue targets and switch links, conveyor direction cues,
// hazard colors, teleport destinations, checkpoint respawn offsets), one-click
// loading of levels/props.tsj, switch-to-anchor pairing, and an overview panel.
var zero5 = zero5 || [];
zero5.push(function (z5) {
    const PROP_KINDS = [
        "ladder", "conveyor", "moving_platform", "hazard_area",
        "pickup", "breakable", "polarity_switch", "polarity_anchor",
        "terminal", "checkpoint"
    ];
    const HAZARD_COLORS = {
        water: 0x38b6ff,
        damage: 0xff8c42,
        spikes: 0xff5a4f,
        void: 0x9b59b6
    };
    const RED = 0xf53d33;
    const BLUE = 0x2694f5;
    const GOLD = 0xf4ca7a;
    const CYAN = 0x58c4dd;
    const MINT = 0x40f5b3;
    const LIGHT = 0x86efd5;

    function isProp(object) {
        return !!object && PROP_KINDS.indexOf(object.className) >= 0;
    }

    function roomSize(room) {
        return [room.property("width") || 0, room.property("height") || 0];
    }

    function insideRoom(room, x, y, w, h) {
        const [rw, rh] = roomSize(room);
        return x >= 0 && y >= 0 && x + w <= rw && y + h <= rh;
    }

    // Samples a line between two centers into small 2x2 mark rectangles so
    // author.js's z5.marks rectangle overlay can draw tracks and links cleanly.
    function lineMarks(x0, y0, x1, y1, color, strength) {
        const out = [];
        const dist = Math.hypot(x1 - x0, y1 - y0);
        const steps = Math.min(48, Math.max(2, Math.round(dist / 6)));
        for (let i = 0; i <= steps; i++) {
            const t = i / steps;
            const x = Math.round(x0 + (x1 - x0) * t);
            const y = Math.round(y0 + (y1 - y0) * t);
            out.push([x - 1, y - 1, 2, 2, color, strength]);
        }
        return out;
    }

    function anchorsIn(room) {
        const out = {};
        for (const object of z5.objects(room)) {
            if (object.className === "polarity_anchor") out[z5.fullId(object)] = object;
        }
        return out;
    }

    // Computes canvas marks for ED13 props in one room.
    function propMarks(map, room) {
        const out = [];
        const anchors = anchorsIn(room);
        for (const object of z5.objects(room)) {
            const kind = object.className;
            if (kind === "moving_platform") {
                const tx = z5.value(object, "travel_x");
                const ty = z5.value(object, "travel_y");
                const ex = object.x + tx;
                const ey = object.y + ty;
                const cx0 = object.x + object.width / 2;
                const cy0 = object.y + object.height / 2;
                const cx1 = ex + object.width / 2;
                const cy1 = ey + object.height / 2;
                out.push(...lineMarks(cx0, cy0, cx1, cy1, GOLD, 160));
                out.push([ex, ey, object.width, object.height, GOLD, 60]);
            } else if (kind === "polarity_anchor") {
                const rx = object.x + z5.value(object, "red_x");
                const ry = object.y + z5.value(object, "red_y");
                const bx = object.x + z5.value(object, "blue_x");
                const by = object.y + z5.value(object, "blue_y");
                const hw = object.width / 2;
                const hh = object.height / 2;
                out.push(...lineMarks(rx + hw, ry + hh, bx + hw, by + hh, 0x9ab0c8, 120));
                out.push([rx, ry, object.width, object.height, RED, 55]);
                out.push([bx, by, object.width, object.height, BLUE, 55]);
            } else if (kind === "polarity_switch") {
                const pol = z5.value(object, "polarity");
                const color = pol === "blue" ? BLUE : RED;
                const target = z5.value(object, "target");
                const targets = target ? (anchors[target] ? [anchors[target]] : []) : Object.values(anchors);
                for (const anchor of targets) {
                    out.push(...lineMarks(object.x, object.y - 14, anchor.x + anchor.width / 2, anchor.y + anchor.height / 2, color, 150));
                }
            } else if (kind === "conveyor") {
                const dir = z5.value(object, "direction") === "left" ? -1 : 1;
                const span = Math.max(8, object.width - 8);
                const count = Math.max(1, Math.floor(span / 24));
                for (let i = 0; i < count; i++) {
                    const cx = Math.round(object.x + 8 + (i + 0.5) * (span / count));
                    const cy = Math.round(object.y + object.height / 2);
                    out.push([cx + dir * 2, cy - 1, 2, 2, LIGHT, 220]);
                    out.push([cx - dir * 1, cy - 3, 2, 2, LIGHT, 180]);
                    out.push([cx - dir * 1, cy + 1, 2, 2, LIGHT, 180]);
                }
            } else if (kind === "hazard_area") {
                const effect = z5.value(object, "effect");
                const color = HAZARD_COLORS[effect] || 0xe66452;
                out.push([object.x, object.y, object.width, object.height, color, 70]);
            } else if (kind === "terminal" && z5.value(object, "teleport")) {
                const dx = z5.value(object, "dest_x");
                const dy = z5.value(object, "dest_y");
                out.push(...lineMarks(object.x, object.y - 15, dx, dy - 15, CYAN, 150));
                out.push([dx - 7, dy - 30, 15, 30, CYAN, 75]);
            } else if (kind === "checkpoint") {
                const dx = z5.value(object, "spawn_dx");
                const dy = z5.value(object, "spawn_dy");
                if (dx || dy) {
                    const rx = object.x + dx;
                    const ry = object.y + dy;
                    out.push(...lineMarks(object.x, object.y - 15, rx, ry - 15, MINT, 150));
                    out.push([rx - 7, ry - 30, 15, 30, MINT, 65]);
                }
            }
        }
        return out;
    }

    // Wrap z5.marks cleanly so diagnostics.js / review.js marks stay intact.
    const previousMarks = z5.marks;
    z5.marks = function (map, room) {
        return previousMarks(map, room).concat(propMarks(map, room));
    };

    // Static checks for ED13 props in one room (or all rooms when room is null).
    function inspect(map, onlyRoom) {
        const findings = [];
        const rooms = onlyRoom ? [onlyRoom] : z5.rooms(map);
        for (const room of rooms) {
            const roomId = room.property("id");
            const anchors = anchorsIn(room);
            for (const object of z5.objects(room)) {
                const kind = object.className;
                const fullId = z5.fullId(object);
                if (kind === "moving_platform") {
                    const tx = z5.value(object, "travel_x");
                    const ty = z5.value(object, "travel_y");
                    if (!insideRoom(room, object.x + tx, object.y + ty, object.width, object.height)) {
                        findings.push({
                            level: "risk", room: roomId, id: fullId, kind: kind,
                            at: [object.x + tx, object.y + ty],
                            text: fullId + " 的移动终点超出房间范围"
                        });
                    }
                } else if (kind === "polarity_anchor") {
                    const checks = [
                        ["红极", z5.value(object, "red_x"), z5.value(object, "red_y")],
                        ["蓝极", z5.value(object, "blue_x"), z5.value(object, "blue_y")]
                    ];
                    for (const [label, ox, oy] of checks) {
                        if (!insideRoom(room, object.x + ox, object.y + oy, object.width, object.height)) {
                            findings.push({
                                level: "risk", room: roomId, id: fullId, kind: kind,
                                at: [object.x + ox, object.y + oy],
                                text: fullId + " 的" + label + "落点超出房间范围"
                            });
                        }
                    }
                } else if (kind === "polarity_switch") {
                    const target = z5.value(object, "target");
                    if (target) {
                        const found = z5.find(map, target);
                        if (!found || found.className !== "polarity_anchor") {
                            findings.push({
                                level: "fail", room: roomId, id: fullId, kind: kind,
                                at: [object.x, object.y],
                                text: fullId + " 指向的磁极轨道 " + target + " 不存在"
                            });
                        } else if (!anchors[target]) {
                            findings.push({
                                level: "risk", room: roomId, id: fullId, kind: kind,
                                at: [object.x, object.y],
                                text: fullId + " 指向的轨道 " + target + " 在另一个房间，本房不会触发"
                            });
                        }
                    } else if (!Object.keys(anchors).length) {
                        findings.push({
                            level: "risk", room: roomId, id: fullId, kind: kind,
                            at: [object.x, object.y],
                            text: fullId + " 所在房间没有磁极轨道平台"
                        });
                    }
                } else if (kind === "terminal" && z5.value(object, "teleport")) {
                    const dx = z5.value(object, "dest_x");
                    const dy = z5.value(object, "dest_y");
                    if (!insideRoom(room, dx, dy, 1, 1) || (dx === 0 && dy === 0)) {
                        findings.push({
                            level: "risk", room: roomId, id: fullId, kind: kind,
                            at: [object.x, object.y],
                            text: fullId + " 开启传送但落点 (" + dx + ", " + dy + ") 无效或超出房间"
                        });
                    }
                } else if (kind === "checkpoint") {
                    const rx = object.x + z5.value(object, "spawn_dx");
                    const ry = object.y + z5.value(object, "spawn_dy");
                    if (!insideRoom(room, rx, ry, 1, 1)) {
                        findings.push({
                            level: "risk", room: roomId, id: fullId, kind: kind,
                            at: [object.x, object.y],
                            text: fullId + " 重生点 (" + rx + ", " + ry + ") 超出房间范围"
                        });
                    }
                }
            }
        }
        return findings;
    }

    function summarize(object) {
        const kind = object.className;
        const id = z5.fullId(object);
        if (kind === "ladder") {
            return id + "  梯子 " + object.width + "×" + object.height + (z5.value(object, "top_step") ? "（顶面可站）" : "");
        }
        if (kind === "conveyor") {
            const dir = z5.value(object, "direction") === "left" ? "←" : "→";
            return id + "  传送带 " + dir + " " + z5.value(object, "speed") + " px/s" + (z5.value(object, "one_way") ? " 单向" : " 实心");
        }
        if (kind === "moving_platform") {
            return id + "  移动台 (" + z5.value(object, "travel_x") + ", " + z5.value(object, "travel_y") + ") " + z5.value(object, "speed") + " px/s";
        }
        if (kind === "hazard_area") {
            const effect = z5.value(object, "effect");
            return id + "  " + effect + " " + object.width + "×" + object.height + (effect === "damage" ? " 伤害 " + z5.value(object, "damage") : "");
        }
        if (kind === "pickup") {
            return id + "  " + (z5.value(object, "item") === "crystal" ? "水晶" : "回血") + " +" + z5.value(object, "amount") + (z5.value(object, "persist") ? "（持久）" : "");
        }
        if (kind === "breakable") {
            return id + "  可破坏箱 HP " + z5.value(object, "hp") + " 掉血 " + z5.value(object, "drop_health");
        }
        if (kind === "polarity_switch") {
            const target = z5.value(object, "target");
            return id + "  磁极开关(" + z5.value(object, "polarity") + ") → " + (target || "本房全部轨道");
        }
        if (kind === "polarity_anchor") {
            return id + "  磁极轨道(" + z5.value(object, "polarity") + ") 红(" + z5.value(object, "red_x") + "," + z5.value(object, "red_y") + ") 蓝(" + z5.value(object, "blue_x") + "," + z5.value(object, "blue_y") + ")";
        }
        if (kind === "terminal") {
            return id + "  终端「" + z5.value(object, "title") + "」" + (z5.value(object, "teleport") ? " 传送→(" + z5.value(object, "dest_x") + "," + z5.value(object, "dest_y") + ")" : "");
        }
        if (kind === "checkpoint") {
            return id + "  检查点" + (z5.value(object, "one_shot") ? "（一次）" : "（可重复）");
        }
        return id;
    }

    // Adds levels/props.tsj to the open map if not already attached.
    function ensurePropsTileset(map) {
        const source = z5.path("levels/props.tsj");
        if (map.tilesets.some(ts => ts.fileName === source || ts.name === "props")) {
            return { added: false, message: "这张地图已经载入机关图块集 props.tsj" };
        }
        const shared = [].concat(...tiled.openAssets.filter(asset => asset.isTileMap).map(asset => asset.tilesets));
        const tileset = shared.find(ts => ts.fileName === source) || tiled.tilesetFormat("json").read(source);
        if (!tileset) throw new Error("读不到图块集 " + source);
        map.macro("加入机关图块集", () => map.addTileset(tileset));
        return { added: true, message: "已加入 levels/props.tsj，现在可以画梯子、传送带、尖刺和深坑" };
    }

    // Pairs one selected polarity_switch with one selected polarity_anchor.
    function linkSelectedSwitch(map) {
        const selected = map.selectedObjects || [];
        const sw = selected.find(o => o.className === "polarity_switch");
        const anchor = selected.find(o => o.className === "polarity_anchor");
        if (!sw || !anchor || selected.length !== 2) {
            throw new Error("请同时选中 1 个磁极开关和 1 个磁极轨道平台");
        }
        if (z5.locked(sw.layer)) {
            throw new Error("磁极开关所在图层已锁定，先解锁再配对");
        }
        const targetId = z5.fullId(anchor);
        map.macro("配对磁极开关与轨道", () => z5.setValue(sw, "target", targetId));
        if (z5.author && z5.author.redraw) z5.author.redraw();
        return targetId;
    }

    let statusText = "";
    const panel = z5.panel({
        title: "Zero5 机关与道具",
        at: [380, 100],
        width: 380,
        failed: text => {
            statusText = text;
            panel.refresh();
        },
        build: function (ui) {
            const asset = tiled.activeAsset;
            const map = asset && asset.isTileMap ? asset : null;
            if (!map) {
                ui.label("请先打开一张 Zero5 地图。");
                return;
            }
            const room = z5.roomOf(map.currentLayer)
                || (map.selectedObjects.length ? z5.roomOf(map.selectedObjects[0].layer) : null)
                || z5.rooms(map)[0] || null;
            if (!room) {
                ui.label("当前地图还没有房间。");
                return;
            }
            ui.label("房间：" + room.name + "（" + room.property("id") + "）");
            ui.button("加入机关图块集", () => {
                statusText = ensurePropsTileset(map).message;
                panel.refresh();
            });
            ui.button("配对选中开关与轨道", () => {
                const targetId = linkSelectedSwitch(map);
                statusText = "已将开关连到 " + targetId;
                panel.refresh();
            });
            ui.button("刷新", () => panel.refresh());
            ui.row();

            const props = z5.objects(room).filter(isProp);
            ui.dialog.addSeparator("本房机关与道具（" + props.length + "）");
            if (!props.length) {
                ui.label("暂无机关或道具。可在主面板（F8）直接摆放。");
            } else {
                for (const object of props) {
                    const id = z5.fullId(object);
                    ui.button("定位", () => z5.reveal(map, { ids: [id] }));
                    ui.dialog.addLabel(z5.plain(summarize(object)));
                    ui.row();
                }
            }

            const findings = inspect(map, room);
            if (findings.length) {
                ui.dialog.addSeparator("检查提示（" + findings.length + "）");
                for (const item of findings) {
                    ui.button(item.level === "fail" ? "错误" : "提示", () => z5.reveal(map, { ids: [item.id], at: item.at }));
                    ui.dialog.addLabel(z5.plain(item.text));
                    ui.row();
                }
            }
            if (statusText) {
                ui.dialog.addSeparator();
                ui.label(statusText);
            }
        }
    });

    z5.action({
        id: "Zero5PropsPanel",
        text: "机关与道具总览…",
        shortcut: "F6",
        menus: ["Map", "MapView.Objects"],
        run: () => {
            statusText = "";
            panel.show();
        }
    });
    z5.action({
        id: "Zero5PropsTileset",
        text: "加入机关图块集（梯子/传送带/尖刺/深坑）",
        menus: ["Map"],
        run: map => z5.tell(ensurePropsTileset(map).message)
    });
    z5.action({
        id: "Zero5LinkSwitch",
        text: "配对磁极开关与轨道",
        menus: ["Map", "MapView.Objects"],
        run: map => {
            const targetId = linkSelectedSwitch(map);
            z5.tell("已将选中的磁极开关联动到 " + targetId);
        }
    });

    // Export helpers for automated tests.
    z5.props = {
        PROP_KINDS,
        propMarks,
        inspect,
        summarize,
        ensurePropsTileset,
        linkSelectedSwitch,
        panel
    };
});
