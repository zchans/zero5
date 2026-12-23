"""Unit and integration tests for ED13 props module, export, validation, and tools/tiled/props.js."""
import copy
import json
from pathlib import Path
import shutil
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/level"))
import catalog  # noqa: E402
import export  # noqa: E402
import validate  # noqa: E402


def load_props_lab():
    return json.loads((ROOT / "levels/props_lab.tmj").read_text(encoding="utf-8"))


def find_obj(data, room_id, obj_id):
    for group in data["layers"]:
        gid = next((p["value"] for p in group.get("properties", []) if p["name"] == "id"), None)
        if gid != room_id:
            continue
        for layer in group["layers"]:
            for obj in layer.get("objects", []):
                oid = next((p["value"] for p in obj.get("properties", []) if p["name"] == "id"), None)
                if oid == obj_id:
                    return obj
    raise KeyError((room_id, obj_id))


def set_prop(node, name, value, ptype="string"):
    entries = node.setdefault("properties", [])
    entries[:] = [p for p in entries if p["name"] != name] + [{"name": name, "type": ptype, "value": value}]


class PropsCatalogAndExportTest(unittest.TestCase):
    def test_module_registers_all_ed13_terrain_and_kinds(self):
        reg = catalog.load()
        self.assertIn("props", reg["modules"])
        self.assertLessEqual({"px_s", "hp"}, set(reg["units"]))
        self.assertLessEqual({"ladder", "belt_left", "belt_right", "spikes", "pit"}, set(reg["terrain"]))
        expected_kinds = {
            "ladder", "conveyor", "moving_platform", "hazard_area",
            "pickup", "breakable", "polarity_switch", "polarity_anchor",
            "terminal", "checkpoint",
        }
        self.assertLessEqual(expected_kinds, set(reg["kinds"]))
        self.assertEqual(reg["terrain"]["belt_left"]["cell"], "<")
        self.assertEqual(reg["terrain"]["belt_right"]["cell"], ">")
        self.assertEqual(reg["terrain"]["spikes"]["cell"], "^")
        self.assertEqual(reg["terrain"]["pit"]["cell"], "x")
        self.assertEqual(reg["terrain"]["ladder"]["cell"], "H")

    def test_props_lab_export_is_deterministic_and_offset_invariant(self):
        data = load_props_lab()
        level_a, index_a = export.export(data, ROOT / "levels", "levels/props_lab.tmj")
        level_b, index_b = export.export(copy.deepcopy(data), ROOT / "levels", "levels/props_lab.tmj")
        self.assertEqual(level_a, level_b)
        self.assertEqual(index_a, index_b)

        moved = copy.deepcopy(data)
        moved["layers"][1]["offsetx"] += 160
        moved["layers"][1]["offsety"] += 64
        level_moved, _ = export.export(moved, ROOT / "levels", "levels/props_lab.tmj")
        self.assertEqual(level_a, level_moved)

        parsed = json.loads(level_a)
        self.assertEqual(parsed["id"], "props-lab")
        self.assertEqual([r["id"] for r in parsed["rooms"]], ["vault", "workshop"])
        workshop = parsed["rooms"][1]
        terrain_kinds = {t["kind"] for t in workshop["terrain"]}
        self.assertEqual(terrain_kinds, {"solid", "ladder", "belt_left", "belt_right", "spikes", "pit"})
        object_kinds = {o["kind"] for o in workshop["objects"]}
        self.assertEqual(object_kinds, {
            "player_start", "pad", "exit", "ladder", "conveyor", "moving_platform",
            "hazard_area", "pickup", "breakable", "polarity_switch", "polarity_anchor",
            "terminal", "checkpoint",
        })

    def test_counterexamples_rejected_with_codes(self):
        cases = [
            ("conveyor speed 0", lambda d: set_prop(find_obj(d, "workshop", "conv-right"), "speed", 0, "float"), "property-value"),
            ("conveyor bad dir", lambda d: set_prop(find_obj(d, "workshop", "conv-right"), "direction", "up", "string"), "property-value"),
            ("conveyor wrong height", lambda d: find_obj(d, "workshop", "conv-right").update(height=12), "wrong-size"),
            ("moving_platform wrong height", lambda d: find_obj(d, "workshop", "plat-1").update(height=16), "wrong-size"),
            ("moving_platform speed > 300", lambda d: set_prop(find_obj(d, "workshop", "plat-1"), "speed", 999, "float"), "property-value"),
            ("hazard_area unknown effect", lambda d: set_prop(find_obj(d, "workshop", "water-1"), "effect", "acid", "string"), "property-value"),
            ("hazard_area damage 0", lambda d: set_prop(find_obj(d, "workshop", "damage-1"), "damage", 0, "int"), "property-value"),
            ("pickup bad item", lambda d: set_prop(find_obj(d, "workshop", "crystal-temp"), "item", "coin", "string"), "property-value"),
            ("breakable hp 0", lambda d: set_prop(find_obj(d, "workshop", "crate-1"), "hp", 0, "int"), "property-value"),
            ("switch bad ref missing", lambda d: set_prop(find_obj(d, "workshop", "switch-1"), "target", "workshop.nope", "string"), "bad-reference"),
            ("switch bad ref wrong kind", lambda d: set_prop(find_obj(d, "workshop", "switch-1"), "target", "workshop.start", "string"), "bad-reference"),
            ("anchor wrong height", lambda d: find_obj(d, "workshop", "anchor-1").update(height=8), "wrong-size"),
            ("terminal multiline message", lambda d: set_prop(find_obj(d, "workshop", "term-1"), "message", "a\nb", "string"), "property-value"),
            ("checkpoint offset out of range", lambda d: set_prop(find_obj(d, "workshop", "cp-1"), "spawn_dx", 999, "int"), "property-value"),
            ("ladder width < 16", lambda d: find_obj(d, "workshop", "ladder-1").update(width=8), "wrong-size"),
        ]
        base = load_props_lab()
        for label, mutate, expected_code in cases:
            with self.subTest(label):
                sample = copy.deepcopy(base)
                mutate(sample)
                level, errors = validate.check(sample, ROOT / "levels")
                self.assertIsNone(level, label)
                self.assertIn(expected_code, [e["code"] for e in errors], (label, errors))


@unittest.skipUnless(shutil.which("node"), "needs node")
class TiledPropsJsTest(unittest.TestCase):
    def test_props_js_marks_inspect_tileset_and_pairing(self):
        script = r"""
const fs = require("fs");
const vm = require("vm");
const path = require("path");

const root = process.argv[1];
const reg = JSON.parse(process.argv[2]);
const mapData = JSON.parse(fs.readFileSync(path.join(root, "levels/props_lab.tmj"), "utf8"));

function wrapProps(list) {
    const map = {};
    for (const entry of list || []) map[entry.name] = entry.value;
    return map;
}

function makeRoom(group) {
    const gp = wrapProps(group.properties);
    const room = {
        id: group.id, name: group.name, isGroupLayer: true, className: group.class, locked: false,
        offset: { x: group.offsetx || 0, y: group.offsety || 0 },
        layers: [],
        property(k) { return gp[k]; }
    };
    for (const l of group.layers) {
        const layer = {
            id: l.id, name: l.name, className: l.class, isObjectLayer: l.type === "objectgroup",
            parentLayer: room, locked: false, objects: []
        };
        for (const o of l.objects || []) {
            const op = wrapProps(o.properties);
            layer.objects.push({
                id: o.id, name: o.name, className: o.type, x: o.x, y: o.y,
                width: o.width || 0, height: o.height || 0, layer,
                property(k) { return op[k]; },
                setProperty(k, v) { op[k] = v; },
                removeProperty(k) { delete op[k]; }
            });
        }
        room.layers.push(layer);
    }
    return room;
}

const rooms = mapData.layers.map(makeRoom);
const actions = [];
const addedTilesets = [];
const map = {
    isTileMap: true, layers: rooms, selectedObjects: [], currentLayer: rooms[0].layers[1],
    tilesets: [{ name: "greybox", fileName: root + "/levels/greybox.tsj" }],
    macro(_title, fn) { fn(); },
    addTileset(ts) { this.tilesets.push(ts); addedTilesets.push(ts); }
};

const z5 = {
    root,
    path: rel => root + "/" + rel,
    registry: () => reg,
    rooms: m => m.layers,
    objects: r => [].concat(...r.layers.filter(l => l.isObjectLayer).map(l => l.objects)),
    roomOf: l => l && l.parentLayer ? l.parentLayer : l,
    fullId: o => o.layer.parentLayer.property("id") + "." + o.property("id"),
    find: (m, id) => {
        for (const r of z5.rooms(m)) for (const o of z5.objects(r)) if (z5.fullId(o) === id) return o;
        return null;
    },
    kind: o => reg.kinds[o.className] || null,
    value: (o, k) => { const v = o.property(k); return v === undefined ? reg.kinds[o.className].properties[k].default : v; },
    setValue: (o, k, v) => { if (v === reg.kinds[o.className].properties[k].default) o.removeProperty(k); else o.setProperty(k, v); },
    locked: l => !!(l && (l.locked || (l.parentLayer && l.parentLayer.locked))),
    marks: () => [[1, 2, 3, 4, 0xffffff, 100]],
    panel: spec => ({ show() {}, refresh() {}, spec }),
    action: spec => actions.push(spec.id),
    tell: () => {},
    plain: s => String(s),
    reveal: () => {}
};

const sandbox = {
    zero5: { push(fn) { fn(z5); } },
    tiled: {
        activeAsset: map,
        openAssets: [map],
        tilesetFormat: () => ({ read: src => ({ name: "props", fileName: src }) })
    }
};
vm.runInNewContext(fs.readFileSync(path.join(root, "tools/tiled/props.js"), "utf8"), sandbox);

const marks = z5.marks(map, rooms[0]);
if (marks.length <= 10) throw new Error("expected wrapped marks + prop marks, got " + marks.length);
if (marks[0][0] !== 1 || marks[0][4] !== 0xffffff) throw new Error("previous z5.marks entry lost");

const cleanFindings = z5.props.inspect(map, null);
if (cleanFindings.length !== 0) throw new Error("expected 0 findings on clean props_lab, got " + JSON.stringify(cleanFindings));

// Inject defects and check inspect() catches every one.
const plat = z5.find(map, "workshop.plat-1");
plat.setProperty("travel_x", 600);
const anchor = z5.find(map, "workshop.anchor-1");
anchor.setProperty("blue_x", 500);
const sw = z5.find(map, "workshop.switch-1");
sw.setProperty("target", "workshop.ghost");
const term = z5.find(map, "workshop.term-1");
term.setProperty("dest_x", 9999);
const cp = z5.find(map, "workshop.cp-1");
cp.setProperty("spawn_dx", 200);
const badFindings = z5.props.inspect(map, rooms[0]);
if (badFindings.length < 5) throw new Error("expected >=5 findings on broken props, got " + JSON.stringify(badFindings));

// ensurePropsTileset attaches once, then no-ops on repeat.
const r1 = z5.props.ensurePropsTileset(map);
const r2 = z5.props.ensurePropsTileset(map);
if (!r1.added || r2.added || addedTilesets.length !== 1) throw new Error("tileset attach mismatch");

// linkSelectedSwitch pairs switch + anchor, refuses locked layer and wrong selection.
map.selectedObjects = [sw, anchor];
const linked = z5.props.linkSelectedSwitch(map);
if (linked !== "workshop.anchor-1" || z5.value(sw, "target") !== "workshop.anchor-1") throw new Error("pairing failed");

sw.layer.locked = true;
let lockRejected = false;
try { z5.props.linkSelectedSwitch(map); } catch (e) { lockRejected = e.message.includes("锁定"); }
if (!lockRejected) throw new Error("locked layer was not rejected");
sw.layer.locked = false;

map.selectedObjects = [sw];
let countRejected = false;
try { z5.props.linkSelectedSwitch(map); } catch (e) { countRejected = e.message.includes("同时选中"); }
if (!countRejected) throw new Error("wrong selection count not rejected");

console.log(JSON.stringify({ ok: true, actions, marksCount: marks.length, badCount: badFindings.length }));
"""
        done = subprocess.run(
            [shutil.which("node"), "-e", script, str(ROOT), json.dumps(catalog.load())],
            capture_output=True, text=True, timeout=30,
        )
        self.assertEqual(done.returncode, 0, done.stderr + done.stdout)
        out = json.loads(done.stdout)
        self.assertTrue(out["ok"])
        self.assertEqual(out["actions"], ["Zero5PropsPanel", "Zero5PropsTileset", "Zero5LinkSwitch"])
        self.assertGreaterEqual(out["badCount"], 5)


if __name__ == "__main__":
    unittest.main()
