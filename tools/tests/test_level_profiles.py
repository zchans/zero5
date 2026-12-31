"""Exercise the installed profile module through the Tiled exporter."""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/level"))
import export  # noqa: E402
import profiles  # noqa: E402
import validate  # noqa: E402


class Profiles(unittest.TestCase):
    def setUp(self):
        self.data = json.loads((ROOT / "levels/demo.tmj").read_bytes())
        self.objects = [obj for layer in self.data["layers"][0]["layers"] for obj in layer.get("objects", [])]
        self.guard = next(obj for obj in self.objects if obj["type"] == "guard")
        self.spawn = next(obj for obj in self.objects if obj["type"] == "player_start")

    def level(self):
        return export.export(self.data, ROOT / "levels")[0]

    def test_round_trip(self):
        baseline = self.level()
        self.spawn["properties"].append(dict(name="loadout", type="string", value="buster"))
        self.guard["properties"].append(dict(name="frame", type="string", value="heavy"))
        objects = json.loads(self.level())["rooms"][0]["objects"]
        guards = [obj["properties"] for obj in objects if obj["kind"] == "guard"]
        self.assertEqual(guards[0]["frame"], "heavy")
        self.assertNotIn("frame", guards[1])
        self.assertIn('"loadout": "buster"', self.level())
        self.spawn["properties"][-1]["value"] = "settings"
        self.guard["properties"][-1]["value"] = "inherit"
        self.assertEqual(self.level(), baseline)

    def test_impact_excludes_an_override(self):
        self.guard["properties"].append(dict(name="frame", type="string", value="heavy"))
        level = json.loads(self.level())
        self.assertEqual(list(profiles.affected(level, "factory_guard", "frame")), ["intro.guard-b"])
        self.assertEqual(list(profiles.affected(level, "factory_guard", "fire")), ["intro.guard-a", "intro.guard-b"])

    def test_closed_registry(self):
        for obj, key, value in ((self.guard, "frame", "0x0"), (self.guard, "fire", "script.gd"),
                                (self.guard, "template", "unknown"), (self.spawn, "loadout", "unknown")):
            with self.subTest(key=key):
                obj["properties"].append(dict(name=key, type="string", value=value))
                with self.assertRaises(validate.MapError):
                    self.level()
                obj["properties"].pop()

    @unittest.skipUnless(shutil.which("node"), "requires Node")
    def test_batch_edit(self):
        subprocess.run(["node", "-e", """
const assert = require('node:assert/strict');
const fs = require('node:fs');
const scope = {};
require('vm').runInNewContext(fs.readFileSync('tools/tiled/profiles.js', 'utf8'), scope);
const a = {className:'guard', id:'a', template:'factory_guard', frame:'heavy'};
const b = {className:'guard', id:'b', template:'factory_guard', frame:'inherit'};
const c = {className:'guard', id:'c', template:'armored_guard', frame:'standard'};
const map = {selectedObjects:[a], macro(name, fn) { edits++; fn(); }};
let edits = 0, run, accept = false, locked = false;
const api = {action(spec) {run = spec.run;}, rooms:()=>[1], objects:()=>[a,b,c],
    fullId:o=>o.id, value:(o,k)=>o[k], setValue:(o,k,v)=>o[k]=v,
    kind:()=>({properties:{frame:{}}}), locked:()=>locked, tell:()=>{},
    ask(text) {assert.ok(text.endsWith('\\na\\nb')); return accept;}};
scope.zero5[0](api);
run(map);
assert.equal(edits,0);
accept = true; locked = true;
run(map);
assert.equal(edits,0);
locked = false;
run(map);
assert.equal(edits,1);
assert.equal(b.template,'armored_guard');
assert.equal(a.frame,'heavy');
assert.equal(api.guardBox(b,[18,30])[0],24);
assert.equal(api.guardBox(c,[18,30])[0],18);
"""], cwd=ROOT, check=True)
