extends SceneTree

# EXT01: a new zone is data only. The stage flow takes it unchanged and the
# original zones behave the same wherever they stand in the route.
const Route := preload("res://scripts/runtime/stage_route.gd")
const Zone := preload("res://scripts/runtime/stage_zone.gd")
const Factory := preload("res://scripts/runtime/factory_zones.gd")
const Map := preload("res://scripts/runtime/factory_map.gd")
const Backdrop := preload("res://scripts/runtime/factory_backdrop.gd")
const Passage := preload("res://scripts/runtime/factory_passage.gd")
const Hellbat := preload("res://scripts/factory_hellbat.gd")
const T := preload("res://scripts/feel_tuning.gd")
const Exit := Zone.Exit

var stage: Node
var checks := 0
var failures := 0
var trace := 0
var visits: Array[int] = []
var exit_tips := {}

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("NEW ZONE " + label)

func _run() -> void:
	if not Map.available():
		push_error("Restore the project snapshot before running factory_new_zone_test")
		quit(1)
		return
	await _minimal()
	await _all_fields()
	_position_independent()
	_definition_errors()
	_read_only()
	print("NEW ZONE RESULT checks=%d failures=%d trace=%d" % [checks, failures, trace])
	quit(1 if failures else 0)

# --- driving ------------------------------------------------------------------

func _start(specs: Array) -> void:
	if stage: stage.free()
	stage = load("res://scenes/repair_lab.tscn").instantiate()
	stage.route = Route.new(specs)
	_check(stage.route.problems.is_empty(), "route refused: %s" % [stage.route.problems])
	root.add_child(stage)
	current_scene = stage
	visits = [0]
	exit_tips = {}

func _tick() -> void:
	await physics_frame
	var p: FeelPlayer = stage.player
	if stage.zone != visits.back(): visits.append(stage.zone)
	if stage.passage.near_exit: exit_tips[[stage.zone, stage._tips()[0]]] = true
	for value: int in [stage.zone, roundi(p.position.x), roundi(p.position.y), p.hp, stage.retries,
			stage.door_phase, get_nodes_in_group("enemy").size()]:
		trace = posmod(trace * 131 + value, 1000000007)

func _ticks(count: int) -> void:
	for i in count: await _tick()

func _wait(done: Callable, label: String, limit := 400) -> void:
	for i in limit:
		if done.call(): return
		await _tick()
	_check(false, "%s: timed out in zone %d at %s" % [label, stage.zone, stage.player.position])

func _hold(action: String, done: Callable, label: String) -> void:
	Input.action_press(action)
	await _wait(done, label)
	Input.action_release(action)

func _standing() -> bool:
	return stage.player.is_on_floor() and stage.door_phase == 0 and not stage.player.door_2d

func _dead() -> bool:
	return stage.player.death_ticks > 0

func _feet() -> float:
	return stage.player.position.y + 15

func _place(x: float, feet: float) -> void:
	stage.player.position = Vector2(x, feet - 15)
	stage.player.velocity = Vector2.ZERO
	await _ticks(6)

func _arrive(index: int, label: String) -> void:
	await _wait(func(): return stage.zone == index and _standing(), label)
	await _ticks(30)

# A full jump to the right, both keys held until the player lands or dies.
func _jump(label: String) -> void:
	Input.action_press("move_right")
	Input.action_press("jump")
	await _wait(func(): return not stage.player.is_on_floor(), label + ": take off", 10)
	await _wait(func(): return _standing() or _dead(), label)
	Input.action_release("move_right")
	Input.action_release("jump")

func _shoot_guards(label: String) -> void:
	var fire: StringName = stage.player.action_for_weapon("buster")
	for i in 400:
		if get_nodes_in_group("enemy").is_empty(): break
		if i % 12 == 0: Input.action_press(fire)
		else: Input.action_release(fire)
		await _tick()
	Input.action_release(fire)
	_check(get_nodes_in_group("enemy").is_empty(), label + ": guard survived the shots")

# --- 1. a minimal zone between factory zones 01 and 02 ------------------------

func _new_zone() -> Dictionary:
	var rows := _rows(30, 10, [])
	# 112 px of spikes: too wide for one jump, so the pad is needed.
	rows[9] = "#".repeat(8) + "^".repeat(7) + "#".repeat(15)
	return {"id": "test-new", "name": "试验段", "cells": rows,
		"spawn": Vector2(40, 144), "exit": Vector2(442, 144), "exit_kind": Exit.SHUTTER,
		"pads": [[184, 112, 56]], "guards": [Vector2(360, 144)],
		"hints": [{"text": ["跳上中台"], "x": Vector2(-INF, 230)}]}

func _limits() -> Array:
	var camera: Camera2D = stage.camera
	return [camera.limit_left, camera.limit_top, camera.limit_right, camera.limit_bottom]

# What the current zone consists of, to find anything the last one left behind.
func _contents() -> Array:
	var out: Array = ["player", "enemy", "ladder", "one_way_platform"].map(func(g): return get_nodes_in_group(g).size())
	var kinds: Array = stage.world.get_children().map(func(n): return n.get_script().resource_path if n.get_script() else n.get_class())
	kinds.sort()
	return out + kinds + [stage.map.hazards.size(), stage.map.belts.size(), stage.old_world == null]

func _minimal() -> void:
	_start(Factory.SPECS.slice(0, 1) + [_new_zone()] + Factory.SPECS.slice(1))
	_check(stage.route.size() == 16, "16 zones expected")
	await _place(660, 144)
	await _hold("move_right", func(): return stage.zone == 1, "leave zone 01")
	_check(exit_tips.has([0, "通往试验段"]), "zone 01 exit tip: %s" % [exit_tips.keys()])
	await _arrive(1, "arrive in the new zone")
	_check([stage.passage.incoming, stage.passage.outgoing] == [Exit.HALL, Exit.SHUTTER], "new zone passages")
	_check(_limits() == [0, 0, 480, 160], "new zone camera limits %s" % [_limits()])
	_check(get_nodes_in_group("enemy").size() == 1, "the new zone should hold one guard")
	_check(stage._tips() == ["跳上中台"], "new zone tip %s" % [stage._tips()])
	_check(stage._title() == "02/16 试验段", "top bar title %s" % stage._title())

	var old_world: int = stage.world.get_instance_id()
	var retries: int = stage.retries
	await _hold("move_right", _dead, "walk into the spikes")
	_check(absf(stage.player.position.x - 128) < 12, "died away from the spikes %s" % stage.player.position)
	await _wait(func(): return stage.world.get_instance_id() != old_world, "rebuild after death")
	await _wait(_standing, "stand at the spawn")
	_check(stage.zone == 1 and stage.retries == retries + 1, "death: zone %d retries %d" % [stage.zone, stage.retries])
	_check(stage.player.hp == T.MAX_HP and stage.player.position.distance_to(Vector2(40, 129)) < 1,
			"death: hp %d at %s" % [stage.player.hp, stage.player.position])

	await _hold("move_right", func(): return stage.player.position.x >= 119, "run to the edge")
	await _jump("jump to the pad")
	await _ticks(4)
	_check(not _dead() and absf(_feet() - 112) < 1 and absf(stage.player.position.x - 184) < 36,
			"not standing on the pad: %s" % stage.player.position)
	await _jump("jump off the pad")
	_check(not _dead() and stage.player.position.x > 240, "did not cross: %s" % stage.player.position)
	await _shoot_guards("new zone")
	await _ticks(30)
	_check(stage.zone == 1, "left the new zone before touching the door")
	await _hold("move_right", func(): return stage.door_phase != 0, "touch the door")
	_check(exit_tips.has([1, "通往冲压段"]), "new zone exit tip: %s" % [exit_tips.keys()])
	await _arrive(2, "arrive in zone 02")
	_check(visits == [0, 1, 2] and stage.retries == retries + 1, "zone order %s" % [visits])
	_check([stage.passage.incoming, stage.passage.outgoing] == [Exit.SHUTTER, Exit.HALL], "zone 02 passages")
	_check(stage._tips() == ["向右前进"], "zone 02 tip %s" % [stage._tips()])
	_check(_limits() == [0, 0, 720, 320], "zone 02 camera limits %s" % [_limits()])
	_check(stage._title() == "03/16 冲压段", "top bar title %s" % stage._title())
	var arrived := _contents()
	stage._enter(2)
	await _tick()
	_check(arrived == _contents(), "left over from the new zone: %s, fresh %s" % [arrived, _contents()])

# --- 2. every field, new zones only -------------------------------------------

func _rows(width: int, height: int, floors: Array) -> Array:
	return range(height).map(func(y): return ("#" if y in floors else ".").repeat(width))

func _field_specs() -> Array:
	var ladder_rows := _rows(15, 10, [9])
	for y in range(5, 9): ladder_rows[y][4] = "H"
	var belts := _rows(15, 10, [])
	belts[9] = "<<<<<#####>>>>>"
	return [
		{"id": "new-ladder", "name": "甲段", "cells": ladder_rows, "ladders": [[168, 16, 128]],
			"spawn": Vector2(32, 144), "exit": Vector2(168, 0), "exit_kind": Exit.LADDER},
		{"id": "new-belts", "name": "乙段", "cells": belts,
			"props": [{"id": "new-belts.cp-1", "kind": "checkpoint", "at": Vector2(120, 144), "spawn_offset": Vector2.ZERO, "one_shot": true}],
			"spawn": Vector2(96, 144), "exit": Vector2(144, 144), "exit_kind": Exit.DROP},
		{"id": "new-floors", "name": "丙段", "cells": _rows(30, 20, [9, 19]), "floors": [0, 240],
			"spawn": Vector2(32, 144), "exit": Vector2(440, 304), "exit_kind": Exit.HALL,
			"warp": [Vector2(200, 144), Vector2(280, 304)],
			"hints": [{"text": ["左上"], "floor": 0, "x": Vector2(-INF, 100)},
				{"text": ["中上"], "x": Vector2(100, 180), "y": Vector2(-INF, 160)},
				{"text": ["右下"], "x": Vector2(300, INF), "y": Vector2(160, INF)},
				{"text": ["下层"], "floor": 1}]},
		{"id": "new-view", "name": "丁段", "cells": _rows(30, 20, [19]), "view_right": 336, "loop": Backdrop.Kind.WHEELS,
			"spawn": Vector2(296, 304), "exit": Vector2(40, 304), "exit_kind": Exit.BEND},
		{"id": "new-lock", "name": "戊段", "cells": _rows(15, 10, [9]), "loop": Backdrop.Kind.VENT,
			"spawn": Vector2(40, 144), "exit": Vector2(202, 144), "exit_kind": Exit.LOCK,
			"guards": [Vector2(184, 144)]},
		{"id": "new-boss", "name": "己段", "cells": _rows(30, 10, [9]), "view_right": 336,
			"spawn": Vector2(38, 144), "boss": {"at": Vector2(216, 141)}},
	]

func _loop_redraws() -> int:
	var count := [0]
	var seen := func(): count[0] += 1
	var canvas: CanvasItem = stage.backdrop.canvas
	if not canvas: return 0
	canvas.draw.connect(seen)
	await _ticks(90)
	canvas.draw.disconnect(seen)
	return count[0]

func _all_fields() -> void:
	var used := {}
	for spec: Dictionary in _field_specs(): used.merge(spec)
	# `screens` is what every original zone uses, `pads` and `guards` part 1.
	for field in Zone.FIELDS:
		_check(field in ["screens", "pads"] or used.has(field), "field %s is not covered" % field)
	_start(_field_specs())
	await _wait(_standing, "first new zone")
	await _place(72, 144)
	await _hold("move_up", func(): return stage.player.ladder == null and absf(_feet() - 80) < 2, "climb the H ladder")
	await _ticks(10)
	_check(_standing() and absf(_feet() - 80) < 2, "no step on top of the H ladder %s" % stage.player.position)
	await _place(168, 144)
	await _hold("move_up", func(): return stage.zone == 1, "climb out of the zone")

	await _arrive(1, "after the ladder")
	for side in [[200, 1], [40, -1]]:
		await _place(side[0], 144)
		var x: float = stage.player.position.x
		await _ticks(20)
		_check(signf(stage.player.position.x - x) == side[1], "belt at %d does not carry the player" % side[0])
	await _place(120, 144)
	await _hold("move_right", func(): return stage.player.position.x >= 142, "walk to the drop")

	var camera: Camera2D = stage.camera
	await _wait(func(): return stage.zone == 2, "drop")
	_check(stage.layer == 0 and camera.position.y == 80, "view opens on floor %d at %s" % [stage.layer, camera.position])
	await _arrive(2, "after the drop")
	for spot in [[40, "左上"], [140, "中上"], [240, "向右前进"]]:
		await _place(spot[0], 144)
		_check(stage._tips() == [spot[1]], "hint at x %d: %s" % [spot[0], stage._tips()])
	_check(camera.position.y == 80, "top floor view %s" % camera.position)
	stage.player.position = Vector2(200, 129)
	await _ticks(30)
	_check(stage.player.position.distance_to(Vector2(280, 289)) < 2, "no warp: %s" % stage.player.position)
	_check(camera.position == Vector2(360, 240), "bottom floor view %s" % camera.position)
	_check(stage._tips() == ["下层"], "hint with floor: %s" % [stage._tips()])
	await _place(320, 304)
	_check(stage._tips() == ["右下"], "hint with x and y: %s" % [stage._tips()])
	await _place(410, 304)
	await _hold("move_right", func(): return stage.player.position.x >= 438, "walk to the hall")

	await _arrive(3, "after the hall")
	await _place(316, 304)
	_check(camera.limit_right == 336 and camera.get_screen_center_position().x <= 216, "view_right %s" % camera.position)
	await _place(120, 304)
	var redraws := await _loop_redraws()
	_check(stage.backdrop.kind == Backdrop.Kind.WHEELS and redraws >= 3, "wheels do not turn (%d)" % redraws)
	await _place(70, 304)
	await _hold("move_left", func(): return stage.player.position.x <= 42, "walk to the bend")

	await _arrive(4, "after the bend")
	redraws = await _loop_redraws()
	_check(stage.backdrop.canvas == stage.machinery and redraws >= 3, "vent does not move (%d)" % redraws)
	await _place(216, 144)
	await _ticks(30)
	_check(stage.zone == 4 and stage.door_phase == 0, "locked door opened with the guard alive")
	_check(exit_tips.has([4, "击破守卫开门"]), "locked tip: %s" % [exit_tips.keys()])
	await _place(100, 144)
	await _hold("move_right", func(): return stage.player.position.x >= 106, "face the guard")
	await _shoot_guards("locked room")
	await _ticks(40)
	await _hold("move_right", func(): return stage.door_phase != 0, "touch the unlocked door")

	await _arrive(5, "after the lock")
	for tip in [[0, "上行至乙段"], [1, "下行至丙段"], [2, "通往丁段"], [3, "向左进戊段"], [4, "通往己段"]]:
		_check(exit_tips.has(tip), "exit tip %s missing: %s" % [tip, exit_tips.keys()])
	_check(is_instance_valid(stage.boss) and not stage.clear, "no boss in the last zone")
	if is_instance_valid(stage.boss): stage.boss.take_damage(Hellbat.MAX_HP, Vector2.ZERO, "buster")
	for i in 5: await physics_frame
	_check(stage.clear and visits == [0, 1, 2, 3, 4, 5], "boss fall should clear the stage, visits %s" % [visits])

# --- 3. position in the route -------------------------------------------------

func _describe(node: Node) -> Array:
	var out := [node.get_script().resource_path if node.get_script() else node.get_class()]
	for key in ["position", "visible", "process_mode", "show_behind_parent", "constant_linear_velocity",
			"platform_size", "height", "width", "one_way_collision", "disabled", "collision_layer",
			"collision_mask", "patrol_distance", "cooldown_ticks", "direction", "hp", "start_x", "facing"]:
		if key in node: out.append([key, node.get(key)])
	if node is CollisionShape2D: out.append(node.shape.size)
	var groups := node.get_groups().filter(func(g): return not String(g).begins_with("_"))
	groups.sort()
	return out + [groups, node.get_children().map(_describe)]

func _snapshot(index: int) -> Dictionary:
	stage._enter(index)
	var zone = stage.route.zone(index)
	var passage = stage.passage
	var s := {
		"world": stage.world.get_children().map(_describe),
		"incoming": passage.incoming,
		"passage": [passage.outgoing, passage.spawn, passage.goal, passage.width, passage.locked],
		"camera": _limits() + [stage.camera.offset, stage.camera.position],
		"map": [stage.map.size, hash(stage.map.image.get_data()), stage.map.hazards.duplicate()],
		"belts": stage.map.belts.map(func(b): return [b.rect, b.body.constant_linear_velocity]),
		"loop": stage.backdrop.kind,
		"music": stage.music.stream.resource_path,
		"tips": [],
	}
	for near in ([false, true] if zone.exit_kind != Zone.NO_EXIT else [false]):
		passage.near_exit = near
		for floor_index in maxi(1, zone.floors.size()):
			stage.layer = floor_index
			for y in range(8, stage.map.size.y, 24):
				for x in range(8, stage.map.size.x, 24):
					stage.player.position = Vector2(x, y)
					s.tips.append(stage._tips()[0])
	return s

func _position_independent() -> void:
	var first := _new_zone()
	first.exit_kind = Exit.HALL
	_start(Factory.SPECS)
	var normal := range(Factory.SPECS.size()).map(_snapshot)
	_start([first] + Factory.SPECS)
	for i in Factory.SPECS.size():
		var moved := _snapshot(i + 1)
		# Zone 01 gains the entrance from the zone now before it.
		if i == 0:
			_check(moved.incoming == Exit.HALL and normal[0].incoming == Zone.NO_EXIT, "zone 01 entrance")
			moved.incoming = normal[0].incoming
		var differs: Array = normal[i].keys().filter(func(key): return str(normal[i][key]) != str(moved[key]))
		_check(differs.is_empty(), "factory zone %02d moved by one differs in %s" % [i + 1, differs])
	stage.free()

# --- 4. definition errors -----------------------------------------------------

func _definition_errors() -> void:
	_check(Route.new(Factory.SPECS).problems.is_empty(), "factory route has problems")
	_check(Route.new(_field_specs()).problems.is_empty(), "new route has problems")
	var good := _new_zone()
	var last := {"id": "end", "name": "终", "cells": _rows(15, 10, [9]), "spawn": Vector2(40, 144)}
	_check(Route.new([good, last]).problems.is_empty(), "base route has problems")
	var short_rows: Array = good.cells.duplicate()
	short_rows[3] = short_rows[3].substr(1)
	var odd_rows: Array = good.cells.duplicate()
	odd_rows[3][0] = "?"
	for case: Array in [
			["unknown field gravity", {"gravity": 1}],
			["spawn must be a Vector2", {"spawn": [40, 144]}],
			["needs either screens or cells", {"cells": []}],
			["needs either screens or cells", {"screens": [[26, 27]]}],
			["terrain rows differ in length", {"cells": short_rows}],
			["terrain character ?", {"cells": odd_rows}],
			["outside the zone", {"spawn": Vector2(500, 144)}],
			["outside the zone", {"guards": [Vector2(360, 200)]}],
			["id used twice", {"id": "end"}],
			["only the last zone can do without an exit", {"exit_kind": Zone.NO_EXIT}],
			["warp needs two points", {"warp": [Vector2(40, 144)]}],
			["one floor per 160 px", {"floors": [0, 0]}],
			["exit_kind 99", {"exit_kind": 99}],
			["a boss zone has no exit", {"boss": {"at": Vector2(216, 141)}}],
			["floor view from 9000", {"floors": [9000]}],
			["screen numbers", {"cells": [], "screens": [["26"]]}],
			["needs either screens or cells", {"screens": [[26]], "cells": [1]}],
			["part [9000", {"pads": [[9000, 112, 40]]}],
			["loop 9", {"loop": 9}],
			["view_right 100", {"view_right": 100}],
			["view_right 481", {"view_right": 481}],
			["part [", {"pads": [["a", "b", 1]]}],
			["part [", {"ladders": [[40, 16]]}],
			["hint {", {"hints": [{"text": "abc"}]}],
			["hint {", {"hints": [{"text": ["a"], "x": 5}]}],
			["hint {", {"hints": [{"text": ["a"], "z": Vector2.ZERO}]}]]:
		var spec := good.duplicate()
		spec.merge(case[1], true)
		var found: PackedStringArray = Route.new([spec, last]).problems
		_check(found.size() == 1 and found[0].contains(case[0]), "expected only '%s', got %s" % [case[0], found])
	var found: PackedStringArray = Route.new([good, last.merged({"boss": {"at": Vector2(120, 141), "hp": 9}})]).problems
	_check(found.size() == 1 and found[0].contains("outside the zone"), "unknown boss field: %s" % [found])
	var tail := last.merged({"exit_kind": Exit.HALL}, true)
	found = Route.new([good, tail]).problems
	_check(found.is_empty(), "the last zone may end the stage with an exit: %s" % [found])
	for guard: Variant in [{"at": Vector2(500, 144)}, {"patrol": 0}, {"cooldown": 1.5}, {"cooldown": -1}, {"range": 5}, [360, 144]]:
		found = Route.new([good.merged({"guards": [guard]}, true), last]).problems
		_check(found.size() == 1 and found[0].contains(str(500 if guard is Dictionary and guard.has("at") else "guard")), "guard %s: %s" % [guard, found])
	var guards: Array = Zone.new(good.merged({"guards": [Vector2(360, 144), {"at": Vector2(300, 144), "patrol": 7.5, "cooldown": 0}]}, true)).guards
	_check(guards == [{"at": Vector2(360, 144), "patrol": 12, "cooldown": 75, "id": ""}, {"at": Vector2(300, 144), "patrol": 7.5, "cooldown": 0, "id": ""}],
			"guards %s" % [guards])

# --- 5. read-only -------------------------------------------------------------

func _all_read_only(value: Variant) -> bool:
	if value is Dictionary: return value.is_read_only() and value.values().all(_all_read_only)
	if value is Array: return value.is_read_only() and value.all(_all_read_only)
	return true

func _read_only() -> void:
	var seen := {}
	for spec: Dictionary in _field_specs() + [_new_zone(), Factory.SPECS[0].duplicate(true)]:
		var zone := Zone.new(spec)
		var before := {}
		for field: String in Zone.FIELDS:
			var value: Variant = zone.get(field)
			if value is Array or value is Dictionary:
				if value: seen[field] = true
				_check(_all_read_only(value), "%s.%s can be written" % [zone.id, field])
			before[field] = str(value)
		# Change everything the caller still holds, one level deep and then whole.
		for key: String in spec.keys():
			var value: Variant = spec[key]
			if value is Array or value is Dictionary:
				_check(not value.is_read_only(), "%s: the zone froze the caller's %s" % [zone.id, key])
				if not value.is_read_only():
					for item in (value.values() if value is Dictionary else value):
						if (item is Array or item is Dictionary) and not item.is_read_only(): item.clear()
					value.clear()
			spec[key] = null
		for field: String in Zone.FIELDS:
			_check(str(zone.get(field)) == before[field], "%s.%s changed with the caller's data" % [zone.id, field])
	for field in ["screens", "cells", "pads", "ladders", "props", "guards", "warp", "boss", "floors", "hints"]:
		_check(seen.has(field), "read-only check never saw a filled %s" % field)
