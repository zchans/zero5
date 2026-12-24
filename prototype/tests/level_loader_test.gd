extends SceneTree

# ED03: the game plays an exported level. Black-box test of level_loader.gd,
# level_builder.gd and scenes/level.tscn against the level format.
const Loader := preload("res://scripts/runtime/level_loader.gd")
const Builder := preload("res://scripts/runtime/level_builder.gd")
const Zone := preload("res://scripts/runtime/stage_zone.gd")
const Factory := preload("res://scripts/runtime/factory_zones.gd")
const Guard := preload("res://scripts/factory_guard.gd")
const MENU := "res://scenes/initial_menu.tscn"
const SEED := 30317
const MUTATIONS := 400

# Counts engine and script errors, and keeps what went to stderr.
class Trap extends Logger:
	var errors := 0
	var stderr := ""
	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String,
			_notify: bool, type: int, _traces: Array[ScriptBacktrace]) -> void:
		if type != ERROR_TYPE_WARNING: errors += 1
	func _log_message(message: String, error: bool) -> void:
		if error: stderr += message

var checks := 0
var failures := 0
var trap := Trap.new()
var repo := ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
var fixtures := repo.path_join("tools/tests/fixtures")
var temp := OS.get_cache_dir().path_join("zero5-level-test-%d" % OS.get_process_id())
var demo: Dictionary
var two: Dictionary

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("LEVEL LOADER " + label)

func _run() -> void:
	OS.add_logger(trap)
	demo = _ints(JSON.parse_string(FileAccess.get_file_as_string(fixtures.path_join("level_demo.json"))))
	two = _ints(JSON.parse_string(FileAccess.get_file_as_string(fixtures.path_join("level_two_rooms.json"))))
	_demo_data()
	var nodes := await _demo_scene()
	_two_rooms()
	_styles()
	_registry(nodes)
	_errors()
	_hostile_text()
	_mutations()
	await _refusal()
	print("LEVEL LOADER RESULT checks=%d failures=%d" % [checks, failures])
	OS.remove_logger(trap)
	quit(1 if failures else 0)

# --- helpers ------------------------------------------------------------------

# JSON numbers come back as floats; write them as the exporter would.
func _ints(value: Variant) -> Variant:
	if value is float and value == floorf(value) and absf(value) < 1e15: return int(value)
	if value is Array: return value.map(_ints)
	if value is Dictionary: for key in value: value[key] = _ints(value[key])
	return value

func _usable(built: Builder, label: String) -> bool:
	var ok := built != null and built.problems.is_empty() and built.route != null and built.route.problems.is_empty() and built.route.size() > 0
	_check(ok, "%s: no usable route %s" % [label, "" if built == null else str(built.problems)])
	return ok

# Loader then builder, as Builder.open does for a file.
func _load(text: String, source := "levels/case.json") -> Dictionary:
	var before := trap.errors
	var read := Loader.parse(text, source)
	var built: Builder = null
	if read != null and read.problems.is_empty(): built = Builder.build(read.level, source)
	var problems := PackedStringArray(["(the loader or builder returned nothing)"])
	if built != null: problems = built.problems
	elif read != null and not read.problems.is_empty(): problems = read.problems
	return {"read": read, "built": built, "problems": problems, "errors": trap.errors - before}

# --- 1. the demo level --------------------------------------------------------

# Typed by hand from level_demo_expected.md.
func _demo_cells() -> Array:
	var out := []
	for row in 5: out.append(".".repeat(30))
	for row in 4: out.append(".".repeat(18) + "#".repeat(12))
	out.append("#".repeat(30))
	return out

func _guard_at(zone: Zone, at: Vector2, patrol: float, cooldown: int, label: String) -> void:
	var found := zone.guards.filter(func(g): return g is Dictionary and g.get("at") == at)
	_check(found.size() == 1 and found[0].get("patrol") == patrol and found[0].get("cooldown") is int
			and found[0].get("cooldown") == cooldown, "%s guard at %s: %s" % [label, at, zone.guards])

func _demo_data() -> void:
	var read := Loader.read(fixtures.path_join("level_demo.json"))
	_check(read != null and read.problems.is_empty(), "demo refused by the loader: %s" % [read.problems if read else null])
	if read and read.level:
		var level: Dictionary = read.level
		var object: Dictionary = level.rooms[0].objects[3]
		_check(level.schema_version is int and level.rooms[0].size is Vector2i and level.rooms[0].size == Vector2i(480, 160)
				and level.rooms[0].terrain[0].rect is Rect2i and level.rooms[0].terrain[0].rect == Rect2i(288, 80, 192, 64)
				and object.at is Vector2i and object.at == Vector2i(220, 112) and object.size is Vector2i
				and object.size == Vector2i(40, 6),
				"loader types: %s" % [level.rooms[0]])
		var properties: Dictionary = level.rooms[0].objects[2].properties
		_check(properties.cooldown is int and properties.patrol is int, "loader left whole numbers as %s" % [properties])
		_check(level.keys().size() == demo.keys().size() and level.has_all(demo.keys()), "loader fields %s" % [level.keys()])
	var built := Builder.open(fixtures.path_join("level_demo.json"))
	if not _usable(built, "demo"): return
	_check(built.notes.is_empty(), "demo notes %s" % [built.notes])
	_check(built.route.size() == 1, "demo has %d zones" % built.route.size())
	_check(built.route.get("title") == "两屏示例", "demo title %s" % [built.route.get("title")])
	var zone: Zone = built.route.zone(0)
	_check(zone.id == "intro" and zone.name == "起步场", "demo zone %s %s" % [zone.id, zone.name])
	_check(zone.cells == _demo_cells(), "demo cells %s" % [zone.cells])
	_check(zone.size == Vector2i(480, 160), "demo size %s" % zone.size)
	_check(zone.spawn == Vector2(40, 144), "demo spawn %s" % zone.spawn)
	var ways: Array = built.route.ways(0)
	_check(ways.size() == 1 and ways[0].id == "intro.exit" and ways[0].at == Vector2(464, 80) and ways[0].kind == Zone.Exit.HALL and ways[0].to < 0
			and ways[0].gate == "style",
			"demo exit %s" % [ways])
	_check(zone.pads.size() == 1 and Vector3(zone.pads[0][0], zone.pads[0][1], zone.pads[0][2]) == Vector3(240, 112, 40),
			"demo pads %s" % [zone.pads])
	_check(zone.guards.size() == 2, "demo guard count %d" % zone.guards.size())
	_guard_at(zone, Vector2(168, 144), 12, 75, "demo")
	_guard_at(zone, Vector2(432, 80), 8, 90, "demo")
	_check("向左前进" in zone.hint(Vector2(472, 65), 2), "demo hint right of the exit")
	_check(zone.hint(Vector2(100, 129), 2).is_empty(), "demo hint left of the exit %s" % [zone.hint(Vector2(100, 129), 2)])

func _open_stage(path: String) -> Node:
	var stage: Node = load("res://scenes/level.tscn").instantiate()
	stage.level_path = path
	root.add_child(stage)
	current_scene = stage
	return stage

# Returns node positions relative to the map point each was made from.
func _demo_scene() -> Dictionary:
	var offsets := {}
	# A relative path counts from the repository root.
	var stage := _open_stage("tools/tests/fixtures/level_demo.json")
	_check(stage.problems.is_empty(), "demo scene problems %s" % [stage.problems])
	if not stage.problems.is_empty() or stage.player == null:
		_check(false, "demo scene has no player")
		stage.free()
		return offsets
	_check(stage.player.position == Vector2(40, 129), "player node %s" % stage.player.position)
	offsets.player_start = stage.player.position - Vector2(40, 144)
	var pads := []
	var guards := []
	var cells := {}
	for node in stage.world.get_children():
		if node is OneWayPlatform: pads.append(node)
		elif node.get_script() == Guard: guards.append(node)
		elif node is StaticBody2D and not node.is_in_group("one_way_platform"):
			var shape: Vector2 = node.get_child(0).shape.size
			var rect := Rect2i(Rect2(node.position - shape / 2, shape))
			for y in range(maxi(rect.position.y, 0), mini(rect.end.y, 160), 16):
				for x in range(maxi(rect.position.x, 0), mini(rect.end.x, 480), 16): cells[Vector2i(x / 16, y / 16)] = true
	var expected := {}
	for y in 10:
		for x in 30: if _demo_cells()[y][x] == "#": expected[Vector2i(x, y)] = true
	_check(cells.size() == 78 and cells.has_all(expected.keys()), "solid cells %d of 78" % cells.size())
	_check(pads.size() == 1 and pads[0].position == Vector2(240, 115) and pads[0].platform_size == Vector2(40, 6),
			"pad node %s" % [pads.map(func(p): return [p.position, p.platform_size])])
	if pads.size() == 1: offsets.pad = pads[0].position - Vector2(220 + 40 / 2.0, 112)
	var made := guards.map(func(g): return [g.position, g.patrol_distance, g.cooldown_ticks])
	made.sort()
	_check(str(made) == str([[Vector2(168, 144), 12.0, 75], [Vector2(432, 80), 8.0, 90]]), "guard nodes %s" % [made])
	if guards.size() == 2: offsets.guard = made[0][0] - Vector2(168, 144)
	var camera: Camera2D = stage.camera
	var limits := [camera.limit_left, camera.limit_top, camera.limit_right, camera.limit_bottom]
	_check(limits == [0, 0, 480, 160], "camera limits %s" % [limits])
	for i in 5: await physics_frame
	_check(current_scene == stage and stage.player != null and stage.player.position.distance_to(Vector2(40, 129)) < 2
			and not stage.clear, "demo scene after 5 frames")
	stage.free()
	return offsets

# --- 2. two rooms -------------------------------------------------------------

func _two_rooms() -> void:
	var built := Builder.open(fixtures.path_join("level_two_rooms.json"))
	if not _usable(built, "two rooms"): return
	# There is no ladder to this exit, and the second room has none.
	_check(built.notes.size() == 2 and built.notes[0].begins_with("level_two_rooms.json：yard.exit：出口没有梯子")
			and built.notes[1].begins_with("level_two_rooms.json：关卡："), "two rooms notes %s" % [built.notes])
	_check(built.route.size() == 2 and built.route.zone(0).id == "yard" and built.route.zone(1).id == "cellar", "play order")
	if built.route.size() != 2: return
	var yard: Zone = built.route.zone(0)
	var cellar: Zone = built.route.zone(1)
	_check(built.route.get("title") == "双室样例" and yard.name == "庭院" and cellar.name == "地窖", "two rooms names")
	_check(yard.size == Vector2i(528, 320) and yard.spawn == Vector2(24, 288), "yard %s %s" % [yard.size, yard.spawn])
	var way: Dictionary = built.route.ways(0)[0]
	_check(way.at == Vector2(520, 288) and way.kind == Zone.Exit.LADDER and way.to == 1 and way.arrives == Vector2(16, 144), "yard exit %s" % way)
	_check(yard.pads.size() == 1 and yard.pads[0][0] == 321.5 and yard.pads[0][1] == 224 and yard.pads[0][2] == 41, "yard pad %s" % [yard.pads])
	_check(yard.guards.size() == 3, "yard guards %d" % yard.guards.size())
	_guard_at(yard, Vector2(72, 64), 12, 0, "yard")
	_guard_at(yard, Vector2(208, 128), 240, 75, "yard")
	_guard_at(yard, Vector2(400, 288), 7.5, 75, "yard")
	# Row 4 holds one 96 px rectangle from x 48, row 5 one of 32 px below it.
	_check(yard.cells.size() == 20 and yard.cells[4] == "...######" + ".".repeat(24)
			and yard.cells[5] == "...##" + ".".repeat(28) and yard.cells[9] == ".".repeat(10) + "##..##" + ".".repeat(17)
			and yard.cells[16] == ".".repeat(32) + "#" and yard.cells[19] == "#".repeat(33), "yard cells %s" % [yard.cells])
	_check(cellar.spawn == Vector2(16, 144) and built.route.ways(1).is_empty() and cellar.size == Vector2i(240, 160),
			"cellar %s %s" % [cellar.spawn, built.route.ways(1)])
	_check(cellar.pads.size() == 1 and cellar.pads[0][0] == 232 and cellar.pads[0][2] == 16, "cellar pad %s" % [cellar.pads])
	_guard_at(cellar, Vector2(239, 159), 12, 75, "cellar")
	_check("这里没有出口" in cellar.hint(Vector2(120, 129), 2), "cellar hint")
	var level: Dictionary = two.duplicate(true)
	level.rooms.append(_room("attic"))
	var loaded := _load(JSON.stringify(level))
	if not _usable(loaded.built, "unreached room"): return
	var notes: PackedStringArray = loaded.built.notes
	_check(notes.size() == 3 and notes[1].begins_with("case.json：房间 attic："), "unreached room notes %s" % [notes])
	_check(loaded.built.route.size() == 2, "unreached room is in the route")

func _room(id: String) -> Dictionary:
	return {"id": id, "name": "阁楼", "size": [240, 160], "properties": {}, "terrain": [],
			"objects": [{"id": id + ".start", "kind": "player_start", "name": "", "at": [16, 144], "properties": {}}]}

# --- 3. everything in the registry --------------------------------------------

func _merge(into: Dictionary, from: Dictionary) -> void:
	for key in from:
		if into.has(key) and into[key] is Dictionary and from[key] is Dictionary: _merge(into[key], from[key])
		else: into[key] = from[key]

func _defaults(properties: Dictionary) -> Dictionary:
	var out := {}
	for key in properties: if properties[key].has("default"): out[key] = _ints(properties[key].default)
	return out

func _styles() -> void:
	for style: String in ["hall", "shutter", "lock", "drop", "bend", "ladder", "boss"]:
		var level: Dictionary = demo.duplicate(true)
		level.rooms[0].objects[0].properties = {"style": style, "target": "b.start", "gate": "style"}
		level.rooms[0].objects[0].at = [100, 80]
		level.rooms.append(_room("b"))
		level.rooms[1].objects[0].at = [23, 144]
		level.rooms[1].objects.append({"id": "b.exit", "kind": "exit", "name": "", "at": [200, 144],
				"properties": {"style": "hall", "target": "", "gate": "style"}})
		var built: Builder = _load(JSON.stringify(level)).built
		if not _usable(built, "style " + style): continue
		var zone := built.route.zone(0)
		var door := style in ["shutter", "lock", "boss"]
		var way: Dictionary = built.route.ways(0)[0]
		_check(way.kind == Zone.Exit[style.to_upper()], "style %s is exit %d" % [style, way.kind])
		# A door hangs in the right edge, so its x in the map means nothing.
		_check(way.at == Vector2(442 if door else 100, 80) and zone.hint(Vector2(300, 65), 0) == ([] if door else ["爬梯子离开" if style == "ladder" else "向左前进"]),
				"style %s at %s, tip %s" % [style, way.at, zone.hint(Vector2(300, 65), 0)])
		_check(built.notes.size() == int(door or style == "ladder"), "style %s notes %s" % [style, built.notes])

func _registry(offsets: Dictionary) -> void:
	var tools := repo.path_join("tools/level")
	var reg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(tools.path_join("catalog.json")))
	var modules := tools.path_join("modules")
	for file in DirAccess.get_files_at(modules) if DirAccess.dir_exists_absolute(modules) else PackedStringArray():
		if not file.ends_with(".json"): continue
		var module: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(tools.path_join("modules/" + file)))
		for part in ["terrain", "templates", "kinds"]: _merge(reg[part], module.get(part, {}))
		for target: String in module.get("extend", {}):
			var at: Dictionary = reg[target] if target in ["level", "room"] else reg.kinds[target]
			_merge(at.properties, module.extend[target])
	var base := {"format": "zero5-level", "schema_version": 1, "id": "reg", "name": "登记", "start": "a.start",
			"properties": _defaults(reg.level.properties), "rooms": [_room("a")]}
	base.rooms[0].properties = _defaults(reg.room.properties)
	base.rooms[0].objects[0].properties = _defaults(reg.kinds.player_start.properties)
	var other := _room("b")
	other.properties = base.rooms[0].properties.duplicate()
	other.objects[0].properties = base.rooms[0].objects[0].properties.duplicate()
	for terrain: String in reg.terrain:
		var level: Dictionary = base.duplicate(true)
		level.rooms[0].terrain.append({"kind": terrain, "rect": [32, 144, 16, 16]})
		var built: Builder = _load(JSON.stringify(level)).built
		if _usable(built, "terrain " + terrain): _check(built.route.zone(0).cells[9][2] == reg.terrain[terrain].cell, "terrain %s cell" % terrain)
	# What an object can name in its own room: one of each kind.
	var others := []
	for kind: String in reg.kinds:
		var other_spec: Dictionary = reg.kinds[kind]
		others.append({"id": "a.other-" + kind.replace("_", "-"), "kind": kind, "name": "物", "at": [160, 144], "properties": _defaults(other_spec.properties)})
		if other_spec.shape == "rectangle": others[-1].size = _ints([other_spec.get("min_width", 16), other_spec.get("height", 16)])
	for kind: String in reg.kinds:
		var spec: Dictionary = reg.kinds[kind]
		var object := {"id": "a.thing", "kind": kind, "name": "物", "at": [96, 144], "properties": _defaults(spec.properties)}
		if spec.shape == "rectangle": object.size = _ints([spec.get("min_width", 16), spec.get("height", 16)])
		var variants := {"defaults": object.properties}
		for key: String in spec.properties:
			var property: Dictionary = spec.properties[key]
			var values: Variant = property.get("values", [])
			if values is String: values = reg.templates.keys().filter(func(t): return reg.templates[t].kind == kind)
			if property.has("min"): values = [property.min, property.max]
			if property.type == "bool": values = [false, true]
			if property.has("ref"):
				values = ["", "b.start"]
				if property.get("scope") == "room":
					values = [""] + others.filter(func(other: Dictionary) -> bool: return other.kind in ([property.ref] if property.ref is String else property.ref)).map(func(other: Dictionary) -> String: return other.id)
			for value in values: variants["%s=%s" % [key, value]] = object.properties.merged({key: _ints(value)}, true)
		for label: String in variants:
			var level: Dictionary = base.duplicate(true)
			level.rooms.append(other.duplicate(true))
			object.properties = variants[label]
			level.rooms[0].objects.append(object.duplicate(true))
			for other_object: Dictionary in others:
				if other_object.id in object.properties.values(): level.rooms[0].objects.append(other_object.duplicate(true))
			_usable(_load(JSON.stringify(level)).built, "%s %s" % [kind, label])
	for kind: String in offsets:
		var offset: Array = reg.kinds[kind].runtime.offset
		_check(offsets[kind] == Vector2(offset[0], offset[1]), "%s offset %s, registry %s" % [kind, offsets[kind], offset])

# --- 4. errors ----------------------------------------------------------------

# Sets the value at a path of keys and indices; NAN here means "erase".
func _set_at(level: Dictionary, path: String, value: Variant) -> void:
	var keys := path.split("/")
	var node: Variant = level
	for i in keys.size() - 1: node = node[int(keys[i])] if node is Array else node[keys[i]]
	var last: Variant = int(keys[-1]) if node is Array else keys[-1]
	if value is float and is_nan(value): node.erase(last)
	elif node is Array and last == node.size(): node.append(value)
	else: node[last] = value

# One case: the changes, the places that may be named and words of which one
# must appear in what is wrong.
func _case(label: String, changes: Dictionary, places: Array, words: Array) -> void:
	var level: Dictionary = demo.duplicate(true)
	for path: String in changes: _set_at(level, path, changes[path])
	_refused(label, JSON.stringify(level), places, words)

func _refused(label: String, text: String, places: Array, words: Array) -> void:
	var loaded := _load(text)
	var problems: PackedStringArray = loaded.problems
	_check(loaded.errors == 0, "%s: engine error" % label)
	_check(problems.size() == 1, "%s: expected one problem, got %s" % [label, problems])
	if problems.is_empty(): return
	var parts := problems[0].split("：", true, 2)
	var ok := parts.size() == 3 and parts[0].get_file() == "case.json" and (places.is_empty() or parts[1] in places)
	_check(ok and (words.is_empty() or words.any(func(w): return parts[2].contains(w))), "%s: wrong place or words: %s" % [label, problems[0]])
	if loaded.built: _check(loaded.built.route == null, label + ": route made despite problems")
	else: _check(loaded.read != null and loaded.read.level.is_empty(), label + ": level kept despite problems")

func _errors() -> void:
	# The builder, like the loader, must leave the folders out of the file name.
	var named: Builder = Builder.build(Loader.parse(JSON.stringify(demo.merged({"start": "intro.nope"}, true)), "a/b/x.json").level, "a/b/x.json")
	_check(named.problems.size() == 1 and named.problems[0].begins_with("x.json："), "builder file name %s" % [named.problems])
	var gone := NAN
	var top := ["关卡"]
	var room := ["房间 intro"]
	var ground := ["房间 intro", "intro 的第 1 块地形"]
	var floor_rect := ["房间 intro", "intro 的第 2 块地形"]
	var exit := ["intro.exit"]
	var a := ["intro.guard-a"]
	var pad := ["intro.pad-1"]
	var ra := "rooms/0/objects/1/"
	var rp := "rooms/0/objects/3/"
	var re := "rooms/0/objects/0/"
	# Format and version come alone, whatever else is wrong.
	var broken := {"rooms": 5, "extra": 1, "name": gone}
	_case("format", broken.merged({"format": "zero5-map"}), top, ["zero5-map"])
	for version in [2, 1.5, "1", 0]: _case("version %s" % [version], broken.merged({"schema_version": version}), top, [str(version)])
	_case("no version", {"schema_version": gone, "extra": 1}, top, ["schema_version", "版本"])
	for field in ["id", "name", "start", "properties", "rooms"]: _case("no " + field, {field: gone}, top, [field])
	_case("name type", {"name": 5}, top, ["name", "5"])
	_case("properties type", {"properties": []}, top, ["properties"])
	_case("rooms type", {"rooms": {}}, top, ["rooms"])
	_case("no rooms", {"rooms": []}, top, ["rooms", "房间"])
	_case("unknown field", {"extra": 1}, top, ["extra"])
	_case("room field", {"rooms/0/music": 1}, room, ["music"])
	_case("object field", {ra + "speed": 1}, a, ["speed"])
	_case("terrain field", {"rooms/0/terrain/0/look": 1}, ground, ["look"])
	for field in ["name", "size", "properties", "terrain", "objects"]: _case("room no " + field, {"rooms/0/" + field: gone}, room, [field])
	for field in ["kind", "name", "at", "properties"]: _case("object no " + field, {ra + field: gone}, a, [field])
	_case("object without id", {ra + "id": gone}, ["intro 的第 2 个对象"], ["id", "编号"])
	_case("terrain no rect", {"rooms/0/terrain/0/rect": gone}, ground, ["rect"])
	_case("terrain no kind", {"rooms/0/terrain/0/kind": gone}, ground, ["kind"])
	_case("at type", {ra + "at": "168,144"}, a, ["at", "168"])
	_case("at short", {ra + "at": [168]}, a, ["at", "168"])
	_case("at NaN string", {ra + "at": ["NaN", 144]}, a, ["at", "NaN"])
	# A room nothing leads to, so that one wrong size is the only mistake.
	var lone := func(change: Dictionary) -> Dictionary:
		return {"rooms/1": _room("attic").merged(change, true)}
	for size in [[224, 160], [248, 160], [16400, 160], [240, 144], [240, 168], [240, 16400], [240.5, 160], [-240, 160], [1e308, 160]]:
		_case("room size %s" % [size], lone.call({"size": size}), ["房间 attic"], ["size", "宽", "高", "尺寸", "大小"])
	var nameless := _room("attic")
	nameless.erase("id")
	nameless.objects = []
	_case("room without id", {"rooms/1": nameless}, ["第 2 个房间"], ["id", "编号"])
	_case("room id twice", lone.call({"id": "intro", "objects": []}), ["房间 intro", "第 2 个房间"], ["intro", "重复"])
	for rect in [[8, 144, 16, 16], [0, 144, 480, 15], [0, 144, 0, 16], [0, 144, 16, -16], [-16, 144, 32, 16],
			[0, 144, 496, 16], [0, 160, 16, 16], [0.5, 144, 16, 16]]:
		_case("rect %s" % [rect], {"rooms/0/terrain/1/rect": rect}, floor_rect, ["rect", str(rect[0]), str(rect[2]), str(rect[3]), "地形"])
	for at in [[480, 80], [464, 160], [-1, 80], [464, -1], [464.5, 80], [1e308, 80]]:
		_case("point %s" % [at], {re + "at": at}, exit, ["at", str(at[0]), str(at[1]), "坐标"])
	for change in [["at", [448, 112]], ["size", [-40, 6]], ["size", [0, 6]], ["size", [40.5, 6]], ["at", [220, 156]]]:
		_case("pad %s" % [change], {rp + change[0]: change[1]}, pad, ["at", "size", "尺寸", "房间", str(change[1][0]), str(change[1][1])])
	_case("object id twice", {"rooms/0/objects/2/id": "intro.guard-a"}, a, ["intro.guard-a", "重复"])
	for id in ["yard.guard-a", "guard-a", "intro."]: _case("object id " + id, {ra + "id": id}, [id, "intro 的第 2 个对象"], [id, "id", "编号"])
	# The builder's rules.
	_case("start unknown", {"start": "intro.nope"}, top, ["intro.nope", "start"])
	_case("start is a guard", {"start": "intro.guard-a"}, top, ["intro.guard-a", "start"])
	_case("target unknown", {re + "properties/target": "intro.nope"}, exit, ["intro.nope"])
	_case("target is a guard", {re + "properties/target": "intro.guard-a"}, exit, ["intro.guard-a"])
	_case("gate", {re + "properties/gate": "maybe"}, exit, ["gate", "maybe", "open", "shut"])
	_case("terrain kind", {"rooms/0/terrain/0/kind": "lava"}, room, ["lava"])
	_case("object kind", {ra + "kind": "bat"}, a, ["bat"])
	_case("level property", {"properties/gravity": 1}, top, ["gravity"])
	_case("room property", {"rooms/0/properties/dark": true}, room, ["dark"])
	_case("object property", {ra + "properties/speed": 1}, a, ["speed"])
	_case("template", {ra + "properties/template": "ghost"}, a, ["ghost"])
	_case("style", {re + "properties/style": "portal"}, exit, ["portal"])
	for wrong in [["patrol", "12"], ["patrol", true], ["cooldown", 7.5], ["cooldown", null], ["template", 3], ["patrol", 0], ["cooldown", -1]]:
		_case("property %s" % [wrong], {ra + "properties/" + wrong[0]: wrong[1]}, a,
				[wrong[0], "巡逻" if wrong[0] == "patrol" else "冷却" if wrong[0] == "cooldown" else "模板"])
	_case("target type", {re + "properties/target": 5}, exit, ["target", "通往"])
	for key in ["patrol", "cooldown", "template"]: _case("missing " + key, {ra + "properties/" + key: gone}, a, [key, "巡逻", "冷却", "模板"])
	_case("missing style", {re + "properties/style": gone}, exit, ["style", "样式"])
	_case("missing target", {re + "properties/target": gone}, exit, ["target", "通往"])
	_case("pad height", {rp + "size": [40, 8]}, pad, ["高", "8"])
	_case("pad without size", {rp + "size": gone}, pad, ["size", "尺寸"])
	# Independent mistakes are all reported, by the loader and by the builder.
	for group in [[{"rooms/0/terrain/1/rect": [0, 144, 480, 15], ra + "at": [999, 144], "rooms/0/objects/2/extra": 1, "name": 5},
				["intro 的第 2 块地形", "intro.guard-a", "intro.guard-b", "关卡"]],
			[{"rooms/0/terrain/0/kind": "lava", ra + "properties/template": "ghost", re + "properties/style": "portal",
				"rooms/0/objects/2/kind": "bat"}, ["房间 intro", "intro.guard-a", "intro.exit", "intro.guard-b"]]]:
		var level: Dictionary = demo.duplicate(true)
		for path: String in group[0]: _set_at(level, path, group[0][path])
		var problems: PackedStringArray = _load(JSON.stringify(level)).problems
		var places := Array(problems).map(func(p): return p.get_slice("：", 1))
		places.sort()
		group[1].sort()
		_check(places == group[1], "several mistakes: %s" % [problems])

func _hostile_text() -> void:
	var text := FileAccess.get_file_as_string(fixtures.path_join("level_demo.json"))
	var lines := Array(text.split("\n"))
	lines.insert(11, "@")
	_refused("syntax on line 12", "\n".join(lines), ["第 12 行"], [])
	var cut := "\n".join(Array(text.split("\n")).slice(0, 14))
	_refused("cut JSON", cut, ["第 14 行", "第 15 行"], [])
	_refused("empty text", "", ["第 1 行", "第 0 行", "关卡"], [])
	_refused("top array", "[]", ["关卡"], [])
	_refused("top string", "\"level\"", ["关卡"], [])
	_refused("NaN", text.replace("[464, 80]", "[NaN, 80]"), [], [])
	_refused("1e999", text.replace("[464, 80]", "[1e999, 80]"), [], [])
	_refused("huge version", text.replace("\"schema_version\": 1", "\"schema_version\": 1e308"), ["关卡"], [])
	_refused("very deep", "[".repeat(100000), [], [])
	_refused("deep value", text.replace("[464, 80]", "[".repeat(600) + "]".repeat(600)), ["intro.exit"], [])
	_refused("very long", "x".repeat(2000000), [], [])
	var level: Dictionary = demo.duplicate(true)
	var name := "「\"双\"室」：'\\' %s" + "长".repeat(100000)
	level.name = name
	level.rooms[0].name = name
	var loaded := _load(JSON.stringify(level))
	if _usable(loaded.built, "odd names"):
		_check(loaded.built.route.zone(0).name == name and loaded.built.route.get("title") == name, "names changed")
	var missing := Loader.read(temp.path_join("no-such.json"))
	_check(missing != null and missing.problems.size() == 1 and missing.problems[0].begins_with("no-such.json："),
			"missing file %s" % [missing.problems if missing else null])
	var opened := Builder.open(temp.path_join("no-such.json"))
	_check(opened != null and opened.route == null and opened.problems.size() == 1, "open of a missing file")

# --- 5. random mutations ------------------------------------------------------

func _containers(value: Variant, out: Array) -> void:
	if not (value is Array or value is Dictionary): return
	out.append(value)
	for child in (value.values() if value is Dictionary else value): _containers(child, out)

func _mutations() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var junk := [null, true, -1, 0, 1, 7.5, 16, 250, 1e308, -1e308, 9007199254740993, "", "x", "intro.start",
			"intro.exit", "yard.start", "cellar.start", "中\"'：", [], {}, [1], [0, 0], [16, 16, 16, 16], {"a": 1}]
	var bad := []
	var usable := 0
	for i in MUTATIONS:
		var level: Dictionary = (demo if i % 2 else two).duplicate(true)
		for change in rng.randi_range(1, 3):
			var all := []
			_containers(level, all)
			var node: Variant = all[rng.randi() % all.size()]
			var value: Variant = junk[rng.randi() % junk.size()]
			if value is Array or value is Dictionary: value = value.duplicate(true)
			var keys: Array = node.keys() if node is Dictionary else range(node.size())
			var op := rng.randi() % 4 if keys else 3
			var key: Variant = keys[rng.randi() % keys.size()] if keys else null
			if op == 0:
				if node is Dictionary: node.erase(key)
				else: node.remove_at(key)
			elif op < 3: node[key] = value
			elif node is Dictionary: node["k%d" % change] = value
			else:
				var item: Variant = node[key] if keys else value
				node.append(item.duplicate(true) if item is Array or item is Dictionary else item)
		var text := JSON.stringify(level, "\t" if i % 3 else "")
		if i % 5 == 0:
			var at := rng.randi() % text.length()
			var marks := "{}[]\",:0e-\\@"
			match rng.randi() % 3:
				0: text = text.left(at)
				1: text = text.erase(at)
				_: text = text.insert(at, marks[rng.randi() % marks.length()])
		var loaded := _load(text, "a/b/m.json")
		var built: Builder = loaded.built
		var ok: bool = loaded.errors == 0 and loaded.read != null
		if ok and loaded.problems.is_empty():
			ok = built.route != null and built.route.problems.is_empty() and built.route.size() > 0
			usable += int(ok)
		elif ok:
			ok = (built == null and loaded.read.level.is_empty()) or (built != null and built.route == null)
			ok = ok and Array(loaded.problems).all(func(p): return p.get_slice("：", 0).get_file() == "m.json" and p.split("：").size() >= 3)
		if not ok: bad.append([i, loaded.errors, str(loaded.problems).left(200), text.left(300)])
	_check(bad.is_empty(), "%d bad mutations, seed %d, first %s" % [bad.size(), SEED, bad.slice(0, 3)])
	_check(usable > 0 and usable < MUTATIONS, "mutations gave %d usable levels" % usable)

# --- 6. refusal in the scene --------------------------------------------------

func _refusal() -> void:
	DirAccess.make_dir_recursive_absolute(temp)
	var path := temp.path_join("newer.json")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(demo.merged({"schema_version": 2}, true)))
	file.close()
	for target in [temp.path_join("absent.json"), path]:
		var before := trap.errors
		trap.stderr = ""
		var stage := _open_stage(target)
		for i in 10: await physics_frame
		var label: String = "refusal of " + target.get_file()
		_check(is_instance_valid(stage) and current_scene == stage, label + ": scene left")
		if not is_instance_valid(stage): continue
		_check(not stage.problems.is_empty() and stage.problems[0].begins_with(target.get_file() + "："), "%s: problems %s" % [label, stage.problems])
		_check(stage.player == null and (stage.world == null or stage.world.get_child_count() == 0), label + ": world built")
		_check(get_nodes_in_group("player").is_empty() and get_nodes_in_group("enemy").is_empty()
				and get_nodes_in_group("one_way_platform").is_empty(), label + ": level actors")
		_check(stage.route == null or stage.route.size() == 0 or stage.route.zone(0).id != Factory.SPECS[0].id, label + ": factory route")
		_check(trap.errors == before, label + ": engine error")
		_check(not stage.problems.is_empty() and trap.stderr.contains(stage.problems[0]), label + ": not on stderr")
		if target == path:
			var press := InputEventAction.new()
			press.action = &"pause"
			press.pressed = true
			Input.parse_input_event(press)
			for i in 10: await process_frame
			_check(current_scene != null and current_scene.scene_file_path == MENU, label + ": pause did not leave")
			if current_scene: current_scene.free()
		else: stage.free()
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(temp)
