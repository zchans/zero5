extends SceneTree

# ED03: the game plays a level exported from a Tiled map. Real input actions
# drive the real scene; the player is placed only where a case says so. All
# waits count physics ticks, so the trace does not depend on the frame rate.
const Map := preload("res://scripts/runtime/factory_map.gd")
const Route := preload("res://scripts/runtime/stage_route.gd")
const Zone := preload("res://scripts/runtime/stage_zone.gd")
const T := preload("res://scripts/feel_tuning.gd")
const SCENE := "res://scenes/level.tscn"
const START := Vector2(40, 129)  # player node at the demo start

# Notes the tick on which the exit counter reaches `at`; may kill the player then.
class Probe extends Node:
	var stage: Node
	var at := 8
	var kill := false
	var frame := [-1]  # shared, so it outlives the probe
	func _physics_process(_delta: float) -> void:
		if frame[0] < 0 and stage.gate_ticks == at:
			frame[0] = Engine.get_physics_frames()
			if kill: stage.player.kill()

var stage: Node
var checks := 0
var failures := 0
var trace := 0
var ticks := 0
var clears := 0
var was_clear := false
var shots_seen := {}
var repo := ""
var temp := ""
var demo := ""

func _init() -> void:
	# A script error stops _run silently; this still ends with a result line.
	physics_frame.connect(func():
		ticks += 1
		if ticks == 12000:
			_check(false, "stuck")
			_finish())
	_run.call_deferred()

func _check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error("LEVEL " + label)
	return ok

func _finish() -> void:
	for file in DirAccess.get_files_at(temp): DirAccess.remove_absolute(temp.path_join(file))
	DirAccess.remove_absolute(temp)
	print("LEVEL RESULT checks=%d failures=%d trace=%d" % [checks, failures, trace])
	quit(1 if failures else 0)

func _run() -> void:
	root.get_node("SessionService").save_path = "user://level_play_test.json"
	repo = ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
	temp = ProjectSettings.globalize_path("user://level_play_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(temp)
	if _check(Map.available() and ResourceLoader.exists(SCENE), "needs the local factory assets and " + SCENE):
		demo = _export(FileAccess.get_file_as_string(repo.path_join("levels/demo.tmj")), "demo")
		# The fixture is without what the modules of the registry add, here the gate and the waves.
		_check(FileAccess.get_file_as_string(demo).replace('"gate": "style", ', "").replace('"group": "", ', "").replace(', "wave": 1', "") == FileAccess.get_file_as_string(repo.path_join("tools/tests/fixtures/level_demo.json")), "exported demo differs from the fixture")
		_command_line()
		for part: Callable in [_entry, _shot_and_retry, _play_through, _races, _map_changes, _exit_kinds, _two_rooms]:
			await part.call()
	_finish()

# --- files and driving --------------------------------------------------------

func _write(name: String, text: String) -> String:
	var file := FileAccess.open(temp.path_join(name), FileAccess.WRITE)
	file.store_string(text)
	return temp.path_join(name)

func _export(map_text: String, name: String) -> String:
	var target := temp.path_join(name + ".json")
	var output := []
	var code := OS.execute("python3", ["-B", repo.path_join("tools/level/export.py"), _write(name + ".tmj", map_text),
			"--base", repo.path_join("levels"), "-o", target, "--json"], output, true)
	_check(code == 0, "export of %s: %d %s" % [name, code, output])
	return target

# Puts a stage in the tree during the physics_frame signal: it has not ticked yet.
func _adopt(node: Node) -> bool:
	await physics_frame
	if current_scene: current_scene.free()
	stage = node
	root.add_child(stage)
	current_scene = stage
	clears = 0
	was_clear = false
	shots_seen = {}
	return _loaded_ok()

func _loaded_ok() -> bool:
	return _check("problems" in stage and stage.problems.is_empty() and stage.player != null, "level did not load: %s" % [stage.get("problems")])

func _open(path: String) -> bool:
	var node: Node = load(SCENE).instantiate()
	node.level_path = path
	var ok := await _adopt(node)
	if ok: await _ticks(6)
	return ok

func _tick() -> void:
	await physics_frame
	var p: FeelPlayer = stage.player
	for shot in get_nodes_in_group("enemy_projectile"): shots_seen[shot.get_instance_id()] = [shot.position, shot.velocity]
	if stage.clear and not was_clear: clears += 1
	was_clear = stage.clear
	for value: int in [stage.zone, roundi(p.position.x * 4), roundi(p.position.y * 4), p.hp, stage.retries,
			stage.door_phase, int(stage.clear), get_nodes_in_group("enemy").size(), shots_seen.size()]:
		trace = posmod(trace * 131 + value, 1000000007)

func _ticks(count: int) -> void:
	for i in count: await _tick()

func _wait(done: Callable, label: String, limit := 300) -> bool:
	for i in limit:
		if done.call(): return true
		await _tick()
	return _check(false, "%s: timed out, zone %d at %s" % [label, stage.zone, stage.player.position])

func _hold(action: String, done: Callable, label: String) -> bool:
	Input.action_press(action)
	var ok := await _wait(done, label)
	Input.action_release(action)
	return ok

func _walk(x: float) -> void:
	var right: bool = x > stage.player.position.x
	await _hold("move_right" if right else "move_left", func(): return (stage.player.position.x >= x) == right, "walk to %d" % x)

func _feet() -> float:
	return stage.player.position.y + 15

func _standing() -> bool:
	return stage.player.is_on_floor() and stage.door_phase == 0

# A full jump to the right, both keys held until the player lands.
func _jump(label: String) -> void:
	for action in ["move_right", "jump"]: Input.action_press(action)
	await _wait(func(): return not stage.player.is_on_floor(), label + ": take off", 10)
	await _wait(_standing, label)
	for action in ["move_right", "jump"]: Input.action_release(action)
	await _ticks(2)

func _guards() -> Array:
	var out := get_nodes_in_group("enemy")
	out.sort_custom(func(a, b): return a.origin.x < b.origin.x)
	return out

func _shoot(guard: Node, label: String) -> void:
	var fire: StringName = stage.player.action_for_weapon("buster")
	for i in 240:
		if not is_instance_valid(guard) or guard.dead: break
		if i % 12 == 0: Input.action_press(fire)
		else: Input.action_release(fire)
		await _tick()
	Input.action_release(fire)
	_check(not is_instance_valid(guard) or guard.dead, label + ": guard survived the shots")

func _rebuilt(old_world: int, label: String) -> void:
	await _wait(func(): return stage.world.get_instance_id() != old_world, label)

# A key on the result panel, delivered as the event the stage listens for.
func _key(action: StringName, label: String) -> bool:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	var old := current_scene.get_instance_id()
	root.push_input(event)
	var same := func(): return current_scene != null and current_scene.get_instance_id() == old
	for i in 4:
		if same.call(): await physics_frame
	if not _check(not same.call(), label + ": scene did not change"): return false
	if not current_scene: await scene_changed
	stage = current_scene
	return true

# The file named on the command line is the one that is read.
func _command_line() -> void:
	var newer := _write("newer.json", FileAccess.get_file_as_string(demo).replace("\"schema_version\": 1", "\"schema_version\": 2"))
	for case: Array in [[["--level=" + newer], "newer.json：关卡：schema_version 是 2，"], [[], "没有指定关卡文件"]]:
		var output := []
		OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), SCENE,
				"--quit-after", "5", "--"] + case[0], output, true)
		_check(output[0].contains(case[1]), "command line %s: %s" % [case[0], output])

# --- 1. entry -----------------------------------------------------------------

func _state() -> Array:
	var p: FeelPlayer = stage.player
	return [p.position, p.hp, p.facing] + ["player", "enemy_projectile", "player_buster"].map(func(g): return get_nodes_in_group(g).size()) \
			+ _guards().map(func(g): return [g.origin, g.position, g.hp, g.direction, g.cooldown_ticks, g.patrol_distance])

func _entry() -> void:
	# A relative path counts from the repository root.
	if not await _open("tools/tests/fixtures/level_demo.json"): return
	var p: FeelPlayer = stage.player
	_check(p.position.distance_to(START) < 0.5 and p.is_on_floor() and p.hp == T.MAX_HP, "start %s" % p.position)
	_check(stage.route.size() == 1 and stage.route.title == "两屏示例", "route title %s" % stage.route.title)
	_check(stage._title() == "01/01 起步场" and stage._tips() == ["向右前进"], "top bar %s %s" % [stage._title(), stage._tips()])
	var camera: Camera2D = stage.camera
	_check([camera.limit_left, camera.limit_top, camera.limit_right, camera.limit_bottom] == [0, 0, 480, 160], "camera limits")
	var pads := get_nodes_in_group("one_way_platform").filter(func(n): return n is OneWayPlatform)
	_check(pads.size() == 1 and pads[0].position == Vector2(240, 115) and pads[0].platform_size.x == 40, "pad node")
	var guards := _guards()
	if not _check(guards.size() == 2, "%d guards" % guards.size()): return
	_check([guards[0].origin, guards[1].origin] == [Vector2(168, 144), Vector2(432, 80)], "guard points")
	_check([guards[0].patrol_distance, guards[1].patrol_distance] == [12.0, 8.0], "patrol values")
	_check([guards[0].cooldown_ticks, guards[1].cooldown_ticks] == [69, 84], "cooldowns after 6 ticks: %d %d" % [guards[0].cooldown_ticks, guards[1].cooldown_ticks])
	var reach := [0.0, 0.0]
	for i in 150:
		await _tick()
		for g in 2: reach[g] = maxf(reach[g], absf(guards[g].position.x - guards[g].origin.x))
	for g in 2: _check(absf(reach[g] - guards[g].patrol_distance) <= 0.5, "guard %d strays %.2f, patrol %d" % [g, reach[g], guards[g].patrol_distance])
	_check(shots_seen.is_empty() and p.hp == T.MAX_HP, "a guard fired at the start point")

# --- 2. shots, death, retry ---------------------------------------------------

func _shot_and_retry() -> void:
	if not await _open(demo): return
	var fresh := str(_state())
	await _walk(90)
	var fire: StringName = stage.player.action_for_weapon("buster")
	Input.action_press(fire)
	await _ticks(2)
	Input.action_release(fire)
	await _wait(func(): return stage.player.hp < T.MAX_HP, "guard A never hit a standing player")
	_check(stage.player.hp == T.MAX_HP - 2, "hp after one shot %d" % stage.player.hp)
	_check(shots_seen.values().any(func(s): return s[1] == Vector2(-120, 0) and absf(s[0].y - 123) < 1), "no level shot from guard A")
	_check(_guards()[0].hp < 6, "the player's shot did not reach guard A")
	var old_world: int = stage.world.get_instance_id()
	# Knockback carries the player out of range, so walk back after each hit.
	for i in 2400:
		var p: FeelPlayer = stage.player
		if p.death_ticks: break
		if p.hurt_ticks == 0 and p.position.x < 86: Input.action_press("move_right")
		else: Input.action_release("move_right")
		await _tick()
	Input.action_release("move_right")
	if not _check(stage.player.hp == 0 and stage.player.death_ticks > 0, "not shot dead: hp %d" % stage.player.hp): return
	await _rebuilt(old_world, "rebuild after death")
	await _ticks(6)
	_check(stage.retries == 1 and not stage.clear, "retries %d after death" % stage.retries)
	_check(str(_state()) == fresh, "rebuild differs from entry:\n%s\n%s" % [fresh, _state()])
	# Retry by key while a shot is in the air.
	await _walk(90)
	if not await _wait(func(): return not get_nodes_in_group("enemy_projectile").is_empty(), "second shot"): return
	old_world = stage.world.get_instance_id()
	Input.action_press("reset_lab")
	await _rebuilt(old_world, "rebuild after R")
	Input.action_release("reset_lab")
	await _ticks(6)
	_check(stage.retries == 2 and str(_state()) == fresh, "R with a shot in the air: %s" % [_state()])

# --- 3. the whole level -------------------------------------------------------

func _frozen(label: String) -> void:
	var seen := func(): return [stage.player.position, stage.zone, stage.retries, stage.elapsed, stage.world.get_instance_id(),
			get_nodes_in_group("enemy").map(func(g): return g.position)]
	var before: Array = seen.call()
	for action in ["move_left", "jump"]: Input.action_press(action)
	await _ticks(60)
	for action in ["move_left", "jump"]: Input.action_release(action)
	_check(stage.clear and clears == 1 and before == seen.call(), "%s after clearing: %s -> %s (cleared %d times)" % [label, before, seen.call(), clears])

func _play_through() -> void:
	var text := FileAccess.get_file_as_string(demo)
	if not await _open(_write("play.json", text)): return
	await _walk(75)
	await _shoot(_guards()[0], "guard A")
	await _walk(180)
	await _jump("to the pad")
	await _ticks(10)
	var x: float = stage.player.position.x
	_check(absf(_feet() - 112) < 0.5 and x > 213 and x < 267 and _standing(), "not standing on the pad: %s" % stage.player.position)
	await _jump("to the ledge")
	_check(absf(_feet() - 80) < 0.5 and stage.player.position.x > 281, "not on the high ground: %s" % stage.player.position)
	await _ticks(10)
	await _shoot(_guards().back(), "guard B")
	_check(not stage.clear, "cleared before the exit")
	var tips := []
	await _hold("move_right", func():
		if stage.passage.near_exit and tips.is_empty(): tips.append(stage._tips()[0])
		return stage.clear, "walk to the exit")
	_check(tips.size() == 1 and tips[0] != "", "no tip near the exit")
	_check(absf(stage.player.position.x - 464) < 16 and absf(_feet() - 80) < 1 and stage.retries == 0, "clear at %s" % stage.player.position)
	_check(stage.route.title + "通关" == "两屏示例通关", "clear panel title %s" % stage.route.title)
	await _frozen("demo")
	# Retry reads the file again, so a changed name must show.
	_write("play.json", text.replace("两屏示例", "改过的关卡"))
	if not await _key(&"reset_lab", "retry after clearing"): return
	await physics_frame
	if not _loaded_ok(): return
	await _ticks(6)
	_check(stage.scene_file_path == SCENE and stage.route.title == "改过的关卡", "retry did not read the file again")
	_check(not stage.clear and stage.retries == 0 and stage.elapsed < 10 and stage.player.position.distance_to(START) < 0.5
			and _guards().size() == 2 and _guards().all(func(g): return g.hp == 6), "retry is not a fresh start: %s" % [_state()])

# --- 4. death or retry on the exit's last tick --------------------------------

func _races() -> void:
	for kind in ["R", "death"]:
		if not await _open(demo): return
		stage.player.position = Vector2(464, 65)  # placed on the exit
		var old_world: int = stage.world.get_instance_id()
		var probe := Probe.new()
		probe.stage = stage
		probe.kill = kind == "death"
		# A hit lands after the stage's step; R is read between stage and player.
		probe.process_physics_priority = FrameSnapshot.Phase.CONTACT if probe.kill else FrameSnapshot.Phase.ENEMY
		stage.world.add_child(probe)
		var hit: Array = probe.frame
		var respawned := [-1]
		stage.player.respawned.connect(func(): respawned[0] = Engine.get_physics_frames())
		if probe.kill:
			await _wait(func(): return hit[0] >= 0, "exit never counted 8 ticks", 40)
		else:
			# A press made between ticks is read one tick later.
			await _wait(func(): return stage.gate_ticks == 6, "exit never counted 6 ticks", 40)
			Input.action_press("reset_lab")
			await _ticks(2)
			Input.action_release("reset_lab")
			_check(respawned[0] == hit[0] and hit[0] >= 0, "R missed the exit's tick: %d, exit %d" % [respawned[0], hit[0]])
		_check(not stage.clear, kind + " on the exit tick: level cleared")
		if is_instance_id_valid(old_world) and stage.world.get_instance_id() == old_world: await _rebuilt(old_world, kind + " rebuild")
		await _ticks(20)
		_check(not stage.clear and clears == 0 and stage.retries == 1 and get_nodes_in_group("player").size() == 1
				and stage.player.hp == T.MAX_HP and stage.player.position.distance_to(START) < 0.5,
				"%s on the exit tick: clears %d retries %d at %s" % [kind, clears, stage.retries, stage.player.position])

# --- 5. one change in the map changes one thing -------------------------------

func _describe(node: Node) -> Array:
	var out := [node.get_script().resource_path if node.get_script() else node.get_class()]
	for key in ["position", "visible", "process_mode", "show_behind_parent", "constant_linear_velocity", "platform_size",
			"height", "width", "one_way_collision", "disabled", "collision_layer", "collision_mask", "patrol_distance",
			"cooldown_ticks", "direction", "hp", "start_x", "facing"]:
		if key in node: out.append([key, node.get(key)])
	if node is CollisionShape2D: out.append(node.shape.size)
	var groups := node.get_groups().filter(func(g): return not String(g).begins_with("_"))
	groups.sort()
	return out + [groups, node.get_children().map(_describe)]

func _snapshot() -> Dictionary:
	var zone = stage.route.zone(0)
	var fields := {}
	for field: String in Zone.FIELDS: fields[field] = str(zone.get(field))
	return {"nodes": stage.world.get_children().map(func(n): return str(_describe(n))), "fields": fields, "image": stage.map.image.duplicate()}

func _only_in(a: Array, b: Array) -> Array:
	var rest := b.duplicate()
	return a.filter(func(item):
		var at := rest.find(item)
		if at >= 0: rest.remove_at(at)
		return at < 0)

# What the player meets where the map was changed: a shot, or a floor height.
func _moment(case: String) -> Variant:
	if case == "guard":
		await _walk(60)
		await _ticks(320)
		return not shots_seen.is_empty()
	await _walk(180)
	await _jump("to the pad")
	if case == "terrain":
		await _jump("to the ledge")
		await _walk(294)
	await _ticks(30)
	return roundi(_feet())

func _map_changes() -> void:
	var map := FileAccess.get_file_as_string(repo.path_join("levels/demo.tmj"))
	# name, text in the map, its replacement, zone field, node, moment before, moment after
	for case: Array in [["guard", "\"x\":168,", "\"x\":184,", "guards", "factory_guard.gd", true, false],
			["pad", "\"y\":112", "\"y\":104", "pads", "one_way_platform.gd", 112, 104],
			["terrain", "0, 0, 1, 2, 2", "0, 0, 0, 2, 2", "cells", "StaticBody2D", 80, 96]]:
		var name: String = case[0]
		if not _check(map.count(case[1]) == 1, "%s: the text to change occurs %d times" % [name, map.count(case[1])]): continue
		var changed := _export(map.replace(case[1], case[2]), name)
		if not await _open(demo): return
		var before := _snapshot()
		var was: Variant = await _moment(name)
		_check(was == case[5], "%s original: %s" % [name, was])
		if not await _open(changed): return
		var after := _snapshot()
		var fields: Array = Zone.FIELDS.keys().filter(func(f): return before.fields[f] != after.fields[f])
		_check(fields == [case[3]], "%s changed zone fields %s" % [name, fields])
		var gone := _only_in(before.nodes, after.nodes)
		var come := _only_in(after.nodes, before.nodes)
		_check(gone.size() == 1 and come.size() == 1 and gone[0].contains(case[4]) and come[0].contains(case[4]),
				"%s changed nodes:\n- %s\n+ %s" % [name, "\n- ".join(gone), "\n+ ".join(come)])
		var picture: Image = before.image
		if name == "terrain": picture.fill_rect(Rect2i(288, 80, 16, 16), Color.TRANSPARENT)
		_check(picture.get_data() == after.image.get_data(), name + " changed other pixels")
		var now: Variant = await _moment(name)
		_check(now == case[6], "%s after the change: %s" % [name, now])

# --- 6. every exit kind as the last exit --------------------------------------

func _object(room: String, id: String, kind: String, at: Array, properties := {}) -> Dictionary:
	return {"id": room + "." + id, "kind": kind, "name": id, "at": at, "properties": properties}

# A one-screen room with a flat floor; no style means no exit, -1 no guard.
func _room(id: String, spawn_x: int, exit_x: int, style: String, target := "", guard_x := -1) -> Dictionary:
	var objects := [_object(id, "start", "player_start", [spawn_x, 144])]
	if style: objects.append(_object(id, "exit", "exit", [exit_x, 144], {"style": style, "target": target, "gate": "style"}))
	if guard_x >= 0: objects.append(_object(id, "guard", "guard", [guard_x, 144], {"template": "factory_guard", "patrol": 12, "cooldown": 75}))
	return {"id": id, "name": id.to_upper(), "size": [240, 160], "properties": {},
			"terrain": [{"kind": "solid", "rect": [0, 144, 240, 16]}], "objects": objects}

func _level(rooms: Array, name: String, start := "a.start") -> String:
	return _write(name + ".json", JSON.stringify({"format": "zero5-level", "schema_version": 1, "id": name,
			"name": name, "start": start, "properties": {}, "rooms": rooms}))

func _ended(label: String) -> void:
	await _wait(func(): return stage.clear, label + " never clears", 200)
	await _frozen(label)
	_check(stage.zone == 0 and stage.retries == 0 and stage.old_world == null, label + ": left the room")

func _exit_kinds() -> void:
	for case: Array in [["hall", 40, 200], ["drop", 40, 200], ["bend", 200, 40]]:  # walked
		if not await _open(_level([_room("a", case[1], case[2], case[0])], case[0])): continue
		var back: bool = case[2] < case[1]
		_check(stage._tips() == ["向左前进" if back else "向右前进"] and not stage.clear, "%s at the start: %s" % [case[0], stage._tips()])
		await _hold("move_left" if back else "move_right", func(): return stage.clear, case[0])
		_check(absf(stage.player.position.x - case[2]) < 16, "%s cleared at %s" % [case[0], stage.player.position])
		await _ended(case[0])
	if await _key(&"pause", "pause after clearing"):
		_check(current_scene.scene_file_path == "res://scenes/initial_menu.tscn", "pause leads to %s" % current_scene.scene_file_path)
	for style: String in ["shutter", "boss"]:  # the last door opens and ends the level
		if not await _open(_level([_room("a", 40, 202, style)], style)): continue
		await _hold("move_right", func(): return stage.door_phase != 0, style + " door")
		_check(not stage.clear, style + " cleared before the door opened")
		await _ended(style)
		_check(stage.passage.opening == stage.passage.open_ticks(), "%s door opened %d ticks" % [style, stage.passage.opening])
	# R on the tick the last door finishes opening.
	if await _open(_level([_room("a", 40, 202, "shutter")], "door-race")):
		var full: int = stage.passage.open_ticks()
		await _hold("move_right", func(): return stage.gate_ticks == full - 2, "door race")
		Input.action_press("reset_lab")
		await _ticks(2)
		Input.action_release("reset_lab")
		await _ticks(20)
		_check(not stage.clear and stage.retries == 1 and stage.door_phase == 0 and not stage.player.door_2d
				and stage.player.position.distance_to(START) < 0.5, "R on the door's last tick: clear %s at %s" % [stage.clear, stage.player.position])
	# The locked door: its guard stands behind the start.
	if await _open(_level([_room("a", 110, 202, "lock", "", 32)], "lock")):
		await _walk(215.5)
		Input.action_press("move_right")
		await _ticks(30)
		Input.action_release("move_right")
		_check(not stage.clear and stage.door_phase == 0 and stage._tips() == ["击破守卫开门"], "locked door with the guard alive: %s" % [stage._tips()])
		await _walk(100)
		await _shoot(_guards()[0], "locked room")
		await _ticks(30)
		_check(not stage.clear, "lock cleared away from the door")
		await _hold("move_right", func(): return stage.door_phase != 0, "unlocked door")
		await _ended("lock")
	# A climbed exit of a route in memory. Those of levels are in level_passages_test.gd.
	var rows: Array = range(10).map(func(y): return "#".repeat(15) if y == 9 else "....H.........." if y >= 5 else ".".repeat(15))
	var node: Node = load("res://scenes/repair_lab.tscn").instantiate()
	node.route = Route.new([{"id": "climb", "name": "梯", "cells": rows, "ladders": [[168, 16, 128]],
			"spawn": Vector2(168, 144), "exit": Vector2(168, 0), "exit_kind": Zone.Exit.LADDER}])
	if _check(node.route.problems.is_empty(), "climb route refused: %s" % [node.route.problems]):
		# repair_lab has no `problems`, so it is not adopted through _adopt.
		await physics_frame
		current_scene.free()
		stage = node
		root.add_child(stage)
		current_scene = stage
		clears = 0
		was_clear = false
		await _ticks(6)
		await _hold("move_up", func(): return stage.clear, "climb out")
		await _ended("ladder")
	if await _open(_level([_room("a", 40, 200, "ladder")], "no-ladder")):
		var tips := [stage._tips()]
		await _walk(200)
		await _ticks(20)
		_check(stage.passage.near_exit and not stage.clear and tips + [stage._tips()] == [["出口缺少梯子"], ["出口缺少梯子"]], "exit without a ladder: %s" % [stage._tips()])
	if await _open(_level([_room("a", 40, 0, "")], "no-exit")):
		await _walk(200)
		_check(not stage.clear and stage._tips() == ["这里没有出口"], "room without exit: %s" % [stage._tips()])

# --- 7. two rooms -------------------------------------------------------------

func _two_rooms() -> void:
	# The start and the targets decide the order, not the list.
	if not await _open(_level([_room("b", 40, 200, "hall"), _room("a", 40, 200, "hall", "b.start")], "chain")): return
	_check(stage.route.size() == 2 and stage._title() == "01/02 A" and not stage.passage.last, "chain starts at %s" % stage._title())
	await _hold("move_right", func(): return stage.zone == 1, "leave room a")
	_check(not stage.clear, "cleared between rooms")
	await _wait(_standing, "stand in room b")
	await _ticks(30)
	_check(stage.passage.last, "no flag at the last exit")
	_check(stage._title() == "02/02 B" and stage.player.position.x < 150 and not stage.clear, "room b: %s %s" % [stage._title(), stage.player.position])
	await _hold("move_right", func(): return stage.clear, "exit of room b")
	_check(stage.zone == 1 and clears == 1 and stage.retries == 0, "chain ended in zone %d, cleared %d times" % [stage.zone, clears])
