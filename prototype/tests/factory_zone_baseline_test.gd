extends "res://tests/repair_lab_test.gd"

# EXT01: pins what the 15 Repair Factory zones build, say and play like, so zone
# data can move out of the scripts without changing behaviour. Only the stage and
# its nodes are read; the old data tables are not. Run with "-- record" to write
# the fixture. Without it any difference from the fixture fails.
const FIXTURE := "res://tests/fixtures/factory_zone_baseline.json"
const STAGE := "res://scenes/repair_lab.tscn"
const ZONE_COUNT := 15
const DROP_ZONE := 12
const DROP_X := [183.0, 184.0, 184.5, 185.0, 186.0]
const MAX_MESSAGES := 20

var stage: Node
var data := {"zones": {}, "words": {}, "route": {}}
var hashes := {}
var ticks := {}
var cleared := false
var cleared_stage := 0
var checks := 0
var failures := 0

func run() -> void:
	var settings := root.get_node("SettingsService")
	settings.config_path = "user://factory_zone_baseline.cfg"
	settings.reset_defaults()
	# A key press selects keyboard prompts, as in input_prompts_test.
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_F5
		event.physical_keycode = KEY_F5
		event.pressed = pressed
		Input.parse_input_event(event)
		for i in 3: await physics_frame
	change_scene_to_file(STAGE)
	for i in 6: await physics_frame
	stage = current_scene
	for zone in ZONE_COUNT:
		stage._enter(zone)
		var entry := _built()
		entry.tips = _tips_sweep(zone)
		data.zones["Z%02d" % (zone + 1)] = entry
	data.zones["Z%02d" % (DROP_ZONE + 1)].drop = await _drop()
	change_scene_to_file("res://scenes/initial_menu.tscn")
	for i in 4: await physics_frame
	physics_frame.connect(_observe)
	await super()
	# super() has asked to quit; nothing below may await, and quit(1) still wins.
	physics_frame.disconnect(_observe)
	for key in hashes:
		data.route[key] = [ticks[key], hashes[key].finish().hex_encode().left(16)]
	_finish()

# --- what a zone builds -------------------------------------------------------

func _built() -> Dictionary:
	var map = stage.map
	var cells: Array = map.grid.keys()
	cells.sort()
	var passage = stage.passage
	var camera: Camera2D = stage.camera
	var loop = stage.backdrop
	return {
		"zone": [stage.zone, stage.layer],
		"size": _v(map.size),
		"grid": str(cells.map(func(c): return [c, map.grid[c]])).sha256_text(),
		"image": _sha(map.image.get_data()),
		"hazards": _digest(map.hazards.map(_v)),
		"belts": _digest(map.belts.map(func(b): return [_v(b.rect), _v(b.body.constant_linear_velocity)])),
		"terrain": _digest(stage.world.get_children().filter(_is_terrain).map(_node)),
		"world": stage.world.get_children().filter(func(n): return not _is_terrain(n)).map(_node),
		"passage": {"incoming": passage.incoming, "outgoing": passage.outgoing, "spawn": _v(passage.spawn),
			"goal": _v(passage.goal), "width": passage.width, "locked": passage.locked, "near_exit": passage.near_exit},
		"camera": {"limits": [camera.limit_left, camera.limit_top, camera.limit_right, camera.limit_bottom],
			"offset": _v(camera.offset), "position": _v(camera.position)},
		"backdrop": {"kind": loop.kind, "ticks": loop.ticks, "period": loop.period, "areas": loop.areas.map(_v)},
		"music": stage.music.stream.resource_path,
	}

# What follows from the private maps is kept only as a count and a hash.
func _digest(list: Array) -> Array:
	return [list.size(), str(list).sha256_text()]

func _is_terrain(n: Node) -> bool:
	return n is ClimbLadder and not n.visible or n is StaticBody2D and not n is OneWayPlatform

# Node names are left out: the engine generates them. A body's shapes are listed
# as [size, offset, one way].
func _node(n: Node) -> Dictionary:
	var script: Script = n.get_script()
	var out := {"type": script.resource_path.get_file() if script else n.get_class()}
	if n is Node2D:
		out.pos = _v(n.position)
		if not n.visible: out.hidden = true
		if n.show_behind_parent: out.behind = true
	if n is Sprite2D: out.sprite = [n.centered, _v(n.texture.get_size())]
	if n is ClimbLadder: out.height = n.height
	if n is OneWayPlatform: out.platform_size = _v(n.platform_size)
	if n == stage.boss: out.start_x = n.start_x
	if n == stage.player: out.fall_limit_y = n.fall_limit_y
	if _is_guard(n): out.guard = [n.patrol_distance, n.cooldown_ticks, n.target == stage.player]
	if n is StaticBody2D:
		out.shapes = n.get_children().map(func(c): return [_v(c.shape.size), _v(c.position), c.one_way_collision])
		if n.is_in_group("one_way_platform"): out.one_way_group = true
		if n.constant_linear_velocity: out.velocity = _v(n.constant_linear_velocity)
	# Actors own internal nodes that are not zone data.
	elif not (n is FeelPlayer or _is_guard(n) or n == stage.boss) and n.get_child_count():
		out.children = n.get_children().map(_node)
	return out

func _is_guard(n: Node) -> bool:
	return n.get_script() != null and n.get_script().resource_path.ends_with("/factory_guard.gd")

# --- what the top bar says ----------------------------------------------------

# One entry per exit state, guard state and swept line: a run string per layer,
# or a single one when all three layers agree.
func _tips_sweep(zone: int) -> Dictionary:
	var out := {}
	var size: Vector2i = stage.map.size
	var guards: Array = stage.world.get_children().filter(_is_guard)
	for present in ([true, false] if guards else [true]):
		if not present:
			for g in guards: g.free()
		for near in [false, true]:
			# The last zone has no exit, so it can never be near one.
			if near and stage.passage.outgoing < 0: continue
			stage.passage.near_exit = near
			var lines := {}
			for layer in 3:
				stage.layer = layer
				for f in [0.25, 0.5, 0.9]:
					var y := int(size.y * f)
					_add(lines, "x at y=%d" % y, _line(Vector2(0, y), Vector2.RIGHT, size.x))
				for f in [0.1, 0.5, 0.95]:
					var x := int(size.x * f)
					_add(lines, "y at x=%d" % x, _line(Vector2(x, 0), Vector2.DOWN, size.y))
			for key in lines:
				var runs: Array = lines[key]
				var value: Variant = runs[0] if runs.count(runs[0]) == 3 else runs
				var twin: Variant = out.get("near=%s guards=true %s" % [near, key])
				if not present and str(twin) == str(value): value = "as with guards"
				out["near=%s guards=%s %s" % [near, present, key]] = value
	stage._enter(zone)
	return out

func _add(lines: Dictionary, key: String, runs: String) -> void:
	if not lines.has(key): lines[key] = []
	lines[key].append(runs)

# "start:wording" wherever the wording changes. Thresholds are strict, so each
# start also says what half a pixel either side gives: "<" the previous wording,
# ">" the new one.
func _line(from: Vector2, step: Vector2, length: int) -> String:
	var runs := PackedStringArray()
	var last := ""
	for c in length + 1:
		var word := _word(from + step * c)
		if word == last: continue
		var mark := ""
		for half in ([c - 0.5, c + 0.5] if c else []):
			var there := _word(from + step * half)
			mark += ">" if there == word else "<" if there == last else "[%s]" % there
		last = word
		runs.append("%d%s:%s" % [c, mark, word])
	return "; ".join(runs)

# Runs name a list by its fullest wording; the whole list is kept once in "words".
func _word(at: Vector2) -> String:
	stage.player.position = at
	var list: Array = stage._tips()
	var name: String = list[0]
	if not data.words.has(name): data.words[name] = list.duplicate()
	elif data.words[name] != list:
		name = "|".join(PackedStringArray(list))
		data.words[name] = list.duplicate()
	return name

# --- the internal drop --------------------------------------------------------

func _drop() -> Dictionary:
	var out := {}
	for x in DROP_X:
		stage._enter(DROP_ZONE)
		var p: FeelPlayer = stage.player
		p.position = Vector2(x, 140)
		p.velocity = Vector2.ZERO
		var seen := {"teleport": []}
		for i in 60:
			var before := p.position
			await physics_frame
			if p.position.distance_to(before) > 50 and seen.teleport.is_empty():
				seen.teleport = [i, _v(before), _v(p.position)]
		seen.landed = [_v(p.position), p.is_on_floor()]
		out["x=%s" % x] = seen
	return out

# --- the route ----------------------------------------------------------------

func _observe() -> void:
	var s := current_scene
	if not s or s.scene_file_path != STAGE: return
	if s.clear:
		cleared = true
		cleared_stage = s.get_instance_id()
	# The pit case after the clear reloads the stage and gets its own digest.
	var key: String = "restart" if cleared and s.get_instance_id() != cleared_stage else "Z%02d" % (s.zone + 1)
	if not hashes.has(key):
		hashes[key] = _sha256()
		ticks[key] = 0
	var p: FeelPlayer = s.player
	var state := [s.zone, s.layer, s.gate_ticks, s.belt_ticks, s.door_phase,
		_q(p.position), _q(p.velocity), p.hp, _q(s.camera.position), _q(s.camera.offset),
		get_nodes_in_group("enemy").map(func(e): return _q(e.global_position))]
	for group in ["enemy_projectile", "scrap_projectile", "player_buster"]:
		state.append(get_nodes_in_group(group).map(func(e): return _q(e.global_position)))
	if is_instance_valid(s.boss):
		state.append([_q(s.boss.global_position), s.boss.hp, s.boss.tick])
	hashes[key].update((str(state) + "\n").to_utf8_buffer())
	ticks[key] += 1

# --- record or compare --------------------------------------------------------

func _finish() -> void:
	var got = JSON.parse_string(JSON.stringify(data))
	var record := "record" in OS.get_cmdline_user_args()
	if not cleared: _fail("route never cleared the factory")
	if record and not failures:
		DirAccess.make_dir_recursive_absolute(FIXTURE.get_base_dir())
		var file := FileAccess.open(FIXTURE, FileAccess.WRITE)
		if file: file.store_string(JSON.stringify(data).replace("},", "},\n") + "\n")
	# Recording reads the new file back, so a bad write fails at once.
	var want = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	if want is Dictionary:
		_compare("", want, got)
	else:
		_fail("fixture missing or unreadable; run with -- record")
	print("ZONE BASELINE zones=%d mode=%s route_ticks=%d checks=%d failures=%d digest=%d" % [
		got.zones.size(), "record" if record else "compare", ticks.values().reduce(func(a, b): return a + b, 0),
		checks, failures, hash(JSON.stringify(got))])
	if failures: quit(1)

func _compare(path: String, want: Variant, got: Variant) -> void:
	if want is Dictionary and got is Dictionary:
		var keys: Dictionary = want.merged(got)
		for key in keys:
			_compare("%s.%s" % [path, key], want.get(key, "<absent>"), got.get(key, "<absent>"))
	elif want is Array and got is Array and want.size() == got.size():
		for i in want.size(): _compare("%s[%d]" % [path, i], want[i], got[i])
	else:
		checks += 1
		if typeof(want) == typeof(got) and want == got: return
		# Long run strings are cut to the part that differs.
		var a := str(want)
		var b := str(got)
		var at := 0
		while at < mini(a.length(), b.length()) and a[at] == b[at]: at += 1
		var from := maxi(0, at - 30) if maxi(a.length(), b.length()) > 120 else 0
		var field := path.trim_prefix(".zones.").trim_prefix(".")
		_fail("%s: expected %s actual %s" % [field, a.substr(from, 100), b.substr(from, 100)])

func _fail(message: String) -> void:
	failures += 1
	if failures <= MAX_MESSAGES: push_error("ZONE BASELINE " + message)

# --- helpers ------------------------------------------------------------------

func _v(v: Variant) -> Variant:
	if v is Rect2 or v is Rect2i: return [_v(v.position), _v(v.size)]
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001)]

# Thousandths of a pixel, as integers.
func _q(v: Vector2) -> Vector2i:
	return Vector2i(roundi(v.x * 1000), roundi(v.y * 1000))

func _sha(bytes: PackedByteArray) -> String:
	var context := _sha256()
	context.update(bytes)
	return context.finish().hex_encode()

func _sha256() -> HashingContext:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	return context
