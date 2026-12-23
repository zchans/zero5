extends SceneTree

# ED11: the rooms of a level and the connections between them, played in the real
# scene. The sample levels/junction.tmj and small levels built here. Real input
# actions move the player; a case says where it sets something else up. All
# waits count physics ticks, so the trace does not depend on the frame rate.
const Map := preload("res://scripts/runtime/factory_map.gd")
const Builder := preload("res://scripts/runtime/level_builder.gd")
const T := preload("res://scripts/feel_tuning.gd")
const SCENE := "res://scenes/level.tscn"
const STYLES := ["hall", "shutter", "lock", "drop", "bend", "ladder", "boss"]
const DOORS := ["shutter", "lock", "boss"]
enum Door2D { NONE, OPEN, SCROLL, CLOSE }  # as in repair_lab.gd

# Acts once, on the first tick on which `when` holds. Before the input is read
# (priority below INPUT) the press counts for this very tick; a kill at CONTACT
# comes after the stage and the player have stepped, as a hit does.
class Trigger extends Node:
	var when: Callable
	var act: Callable
	var done := [false]
	func _physics_process(_delta: float) -> void:
		if not done[0] and when.call():
			done[0] = true
			act.call()

var stage: Node
var settings: Node
var checks := 0
var failures := 0
var trace := 0
var ticks := 0
var clears := 0
var was_clear := false
var seen_world := 0
var log_rooms := []  # [room, exit that led in, spawn] of every world built
var log_phases := {}
var repo := ""
var temp := ""
var sample := ""

func _init() -> void:
	# A script error stops _run silently; this still ends with a result line.
	physics_frame.connect(func():
		ticks += 1
		if ticks == 40000:
			_check(false, "stuck")
			_finish())
	_run.call_deferred()

func _check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error("PASSAGES " + label)
	return ok

func _finish() -> void:
	for file in DirAccess.get_files_at(temp): DirAccess.remove_absolute(temp.path_join(file))
	DirAccess.remove_absolute(temp)
	print("PASSAGES RESULT checks=%d failures=%d trace=%d" % [checks, failures, trace])
	quit(1 if failures else 0)

func _run() -> void:
	root.get_node("SessionService").save_path = "user://level_passages_test.json"
	# Default keys and no chips, whatever the player of this machine has set.
	settings = root.get_node("SettingsService")
	settings.config_path = "user://level_passages_test.cfg"
	settings.reset_defaults()
	repo = ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
	temp = ProjectSettings.globalize_path("user://level_passages_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(temp)
	if _check(Map.available() and ResourceLoader.exists(SCENE), "needs the local factory assets and " + SCENE):
		sample = temp.path_join("junction.json")
		var output := []
		var code := OS.execute("python3", ["-B", repo.path_join("tools/level/export.py"), repo.path_join("levels/junction.tmj"),
				"-o", sample, "--json"], output, true)
		if _check(code == 0, "export of the sample: %d %s" % [code, output]):
			_faults()
			for part: Callable in [_sample_walk, _order, _entries, _races, _door_phases, _armed, _two_exits, _far_door, _gates,
					_doors_within, _ladders_within, _within_races, _jumps, _lamps, _drop_mouth, _ladder_tops, _tips_and_faults]:
				await part.call()
	_finish()

# --- levels -------------------------------------------------------------------

func _write(name: String, level: Dictionary) -> String:
	var file := FileAccess.open(temp.path_join(name + ".json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(level))
	return temp.path_join(name + ".json")

func _spawn(room: String, name: String, x: int, y := 144) -> Dictionary:
	return {"id": room + "." + name, "kind": "player_start", "name": name, "at": [x, y], "properties": {}}

func _exit(room: String, name: String, style: String, x: int, target := "", gate := "style", y := 144) -> Dictionary:
	return {"id": room + "." + name, "kind": "exit", "name": name, "at": [x, 0 if style == "ladder" else y],
			"properties": {"style": style, "target": target, "gate": gate}}

func _guard(room: String, x: int) -> Dictionary:
	return {"id": room + ".guard", "kind": "guard", "name": "guard", "at": [x, 144],
			"properties": {"template": "factory_guard", "patrol": 12, "cooldown": 75}}

func _room(id: String, objects: Array, width := 240, ladder_x := -1) -> Dictionary:
	var terrain := [{"kind": "solid", "rect": [0, 144, width, 16]}]
	if ladder_x >= 0: terrain.append({"kind": "ladder", "rect": [ladder_x, 16, 16, 128]})
	return {"id": id, "name": id.to_upper(), "size": [width, 160], "properties": {}, "terrain": terrain, "objects": objects}

func _level(rooms: Array, name: String, start := "a.start") -> Dictionary:
	return {"format": "zero5-level", "schema_version": 1, "id": name, "name": name, "start": start, "properties": {}, "rooms": rooms}

func _sample_data() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(sample))

# The sample with the hub's door open.
func _open_sample() -> String:
	var data := _sample_data()
	for room: Dictionary in data.rooms:
		for item: Dictionary in room.objects:
			if item.id == "hub.east": item.properties.gate = "open"
	return _write("junction-open", data)

# --- driving ------------------------------------------------------------------

func _open(path: String) -> bool:
	_release()
	await physics_frame
	if current_scene: current_scene.free()
	stage = load(SCENE).instantiate()
	stage.level_path = path
	root.add_child(stage)
	current_scene = stage
	clears = 0
	was_clear = false
	seen_world = 0
	log_rooms = []
	log_phases = {}
	if not _check(stage.problems.is_empty() and stage.player != null, "level did not load: %s" % [stage.problems]): return false
	await _ticks(6)
	return true

func _release() -> void:
	for action in ["move_left", "move_right", "move_up", "jump", "reset_lab"]: Input.action_release(action)

func _tick() -> void:
	await physics_frame
	var p: FeelPlayer = stage.player
	if stage.clear and not was_clear: clears += 1
	was_clear = stage.clear
	if stage.world.get_instance_id() != seen_world:
		seen_world = stage.world.get_instance_id()
		log_rooms.append([_here(), stage.came.get("id", ""), stage.came.arrives])
	log_phases[stage.door_phase] = true
	for value: int in [stage.zone, roundi(p.position.x * 4), roundi(p.position.y * 4), p.hp, stage.retries,
			stage.door_phase, int(stage.clear), get_nodes_in_group("enemy").size()]:
		trace = posmod(trace * 131 + value, 1000000007)

func _ticks(count: int) -> void:
	for i in count: await _tick()

func _wait(done: Callable, label: String, limit := 300) -> bool:
	for i in limit:
		if done.call(): return true
		await _tick()
	return _check(false, "%s: timed out in %s at %s" % [label, _here(), stage.player.position])

func _hold(action: String, done: Callable, label: String) -> bool:
	Input.action_press(action)
	var ok := await _wait(done, label)
	Input.action_release(action)
	return ok

func _walk(x: float) -> void:
	var right: bool = x > stage.player.position.x
	await _hold("move_right" if right else "move_left", func(): return (stage.player.position.x >= x) == right, "walk to %d" % x)

func _here() -> String:
	return stage.route.zone(stage.zone).id

func _feet() -> Vector2:
	return stage.player.position + Vector2(0, 15)

func _in(room: String) -> Callable:
	return func(): return _here() == room

func _control() -> bool:
	return stage.door_phase == Door2D.NONE and not stage.player.door_2d and stage.player.death_ticks == 0

func _settle(label: String) -> void:
	await _wait(func(): return _control() and stage.player.is_on_floor(), label + ": no control")
	await _ticks(20)

func _trigger(when: Callable, act: Callable, priority: int) -> Trigger:
	var node := Trigger.new()
	node.when = when
	node.act = act
	node.process_physics_priority = priority
	root.add_child(node)
	return node

func _retry(label: String) -> void:
	var old: int = stage.world.get_instance_id()
	Input.action_press("reset_lab")
	await _wait(func(): return stage.world.get_instance_id() != old, label + ": retry rebuilt nothing", 10)
	Input.action_release("reset_lab")
	await _settle(label)

func _die(label: String) -> void:
	var old: int = stage.world.get_instance_id()
	stage.player.kill()
	await _wait(func(): return stage.world.get_instance_id() != old, label + ": death rebuilt nothing", 80)
	await _settle(label)

# What must hold after any way into a room has come to rest.
func _consistent(label: String) -> void:
	var size: Vector2i = stage.map.size
	var view: Vector2 = stage.camera.get_screen_center_position()
	var worlds: Array = stage.get_children().filter(func(n): return n.get_class() == "Node2D" and n.get_script() == null)
	_check(stage.door_phase == Door2D.NONE and stage.old_world == null and worlds == [stage.world],
			"%s: phase %d, %d worlds" % [label, stage.door_phase, worlds.size()])
	_check(stage.passages.size() == maxi(1, stage.route.ways(stage.zone).size())
			and stage.world.get_children().filter(func(n): return n is Builder.Passages.Passage).size() == stage.passages.size(),
			"%s: %d passages for %d exits" % [label, stage.passages.size(), stage.route.ways(stage.zone).size()])
	_check(get_nodes_in_group("player").size() == 1 and not stage.player.interaction_locked
			and stage.player.process_mode == Node.PROCESS_MODE_INHERIT and stage.world.process_mode != Node.PROCESS_MODE_DISABLED,
			"%s: the player is not controllable" % label)
	_check(view.x >= 120 and view.x <= size.x - 120 and view.y >= 80 and view.y <= size.y - 80
			and stage.camera.limit_left == 0 and stage.camera.limit_top == 0 and stage.camera.limit_right == size.x
			and stage.camera.limit_bottom == size.y, "%s: camera at %s in a room of %s" % [label, view, size])

# The room as it was entered. The guards' timers are compared apart.
func _state() -> Array:
	var p: FeelPlayer = stage.player
	return [_here(), stage.came.id, p.position.round(), p.hp, p.facing, stage.passage.incoming, stage.passages.size(),
			stage.passages.map(func(o): return [o.locked, o.armed]), get_nodes_in_group("ladder").size(),
			get_nodes_in_group("one_way_platform").size(),
			get_nodes_in_group("enemy").map(func(g): return [g.origin, g.hp, g.patrol_distance])]

# --- faults -------------------------------------------------------------------

func _fault_list(level: Dictionary) -> Array:
	var built := Builder.open(_write("fault", level))
	if not _check(built.route != null, "%s did not build: %s" % [level.name, built.problems]): return []
	var out: Array = built.route.faults.map(func(f): return [f.why, f.level, f.room, f.objects])
	out.sort_custom(func(a, b): return str(a) < str(b))
	return out

func _faults() -> void:
	var a := _spawn("a", "start", 40)
	var b := _spawn("b", "start", 40)
	var finish := _exit("a", "exit", "hall", 200)
	var onward := _exit("a", "on", "hall", 110, "b.start")
	var cases := {
		"ladder": [[_room("a", [a, _exit("a", "exit", "ladder", 120)])], [["ladder", "fail", "a", ["a.exit"]]]],
		"near": [[_room("a", [a, _exit("a", "on", "shutter", 200, "b.start")]), _room("b", [_spawn("b", "start", 23), _exit("b", "exit", "hall", 200)])],
				[["near", "note", "b", ["b.start"]]]],
		"far": [[_room("a", [a, _exit("a", "on", "shutter", 200, "b.start")]), _room("b", [_spawn("b", "start", 121), _exit("b", "exit", "hall", 200)])],
				[["far", "note", "b", ["b.start"]]]],
		"door limits": [[_room("a", [a, _exit("a", "on", "shutter", 200, "b.start"), _exit("a", "two", "boss", 200, "c.start", "style", 80)]),
				_room("b", [_spawn("b", "start", 24), _exit("b", "exit", "hall", 200)]),
				_room("c", [_spawn("c", "start", 120), _exit("c", "back", "hall", 200, "a.start")])], []],
		"overlap": [[_room("a", [a, finish, _exit("a", "other", "hall", 210, "b.start")]), _room("b", [b, _exit("b", "back", "hall", 200, "a.start")])],
				[["overlap", "risk", "a", ["a.exit", "a.other"]]]],
		"unreachable": [[_room("a", [a, finish]), _room("b", [b])], [["unreachable", "risk", "b", []]]],
		"shut": [[_room("a", [a, finish, _exit("a", "on", "hall", 110, "b.start", "shut")]), _room("b", [b, _exit("b", "exit", "hall", 200)])],
				[["shut", "risk", "b", []]]],
		"end": [[_room("a", [a, finish, _exit("a", "other", "hall", 110)])],
				[["end", "note", "a", ["a.exit"]], ["end", "note", "a", ["a.other"]]]],
		"endless": [[_room("a", [a, onward]), _room("b", [b, _exit("b", "back", "hall", 200, "a.start")])], [["endless", "note", "", []]]],
		"stuck": [[_room("a", [a, finish, onward]), _room("b", [b])], [["stuck", "risk", "b", []]]],
		"unused": [[_room("a", [a, _spawn("a", "extra", 80), finish])], [["unused", "note", "a", ["a.extra"]]]],
	}
	for name: String in cases:
		var got := _fault_list(_level(cases[name][0], name))
		_check(got == cases[name][1], "fault %s: %s" % [name, got])
	var built := Builder.open(sample)
	_check(built.route != null and built.route.faults.is_empty() and built.notes.is_empty(), "sample: %s %s" % [built.problems, built.notes])

# --- 1. the sample ------------------------------------------------------------

# From the hub over the shaft to the vault's ledge.
func _detour() -> void:
	await _walk(232)
	await _hold("move_up", _in("shaft"), "up the hub's ladder")
	await _settle("shaft")
	await _walk(136)
	await _hold("move_up", func(): return stage.player.position.y <= 146 and stage.player.ladder == null, "inner ladder")
	await _hold("move_right", _in("vault"), "across the shaft")
	await _settle("vault ledge")

func _leave_vault(label: String) -> void:
	for guard in get_nodes_in_group("enemy"): guard.force_defeat()  # not what is tested here
	await _walk(300)
	await _hold("move_right", func(): return stage.clear, label)
	await _ticks(30)
	_check(stage.clear and clears == 1 and _here() == "vault" and stage.retries == 0, "%s: cleared %d times in %s" % [label, clears, _here()])

func _walk_sample(path: String) -> Array:
	if not await _open(path): return []
	_check(_here() == "hub" and stage.route.size() == 3, "starts in %s" % _here())
	await _walk(420)
	log_phases = {}
	Input.action_press("move_right")
	await _ticks(120)
	Input.action_release("move_right")
	var near: Array = stage._tips()
	_check(_here() == "hub" and log_phases.keys() == [Door2D.NONE] and stage.player.position.x < 460 and not stage.clear,
			"the shut door let pass: %s at %s, phases %s" % [_here(), stage.player.position, log_phases.keys()])
	_check(near == ["这个出口封闭着", "封闭"], "tip at the shut door: %s" % [near])
	await _walk(232)
	await _hold("move_up", _in("shaft"), "up the hub's ladder")
	await _settle("shaft")
	_check(stage.came.id == "hub.up" and _feet().distance_to(Vector2(104, 304)) < 1, "shaft entry %s %s" % [stage.came.id, _feet()])
	_consistent("shaft")
	await _walk(56)
	await _hold("move_left", _in("hub"), "drop exit")
	await _settle("back in the hub")
	_check(stage.came.id == "shaft.down" and _feet().distance_to(Vector2(320, 144)) < 1, "hub entry %s %s" % [stage.came.id, _feet()])
	_consistent("hub landing")
	await _detour()
	_check(stage.came.id == "shaft.across" and _feet().distance_to(Vector2(40, 80)) < 1, "vault entry %s %s" % [stage.came.id, _feet()])
	_consistent("vault ledge")
	await _leave_vault("detour")
	return log_rooms

func _sample_walk() -> void:
	var rooms := await _walk_sample(sample)
	_check(rooms.map(func(r): return r.slice(0, 2)) == [["hub", ""], ["shaft", "hub.up"], ["hub", "shaft.down"], ["shaft", "hub.up"], ["vault", "shaft.across"]],
			"rooms of the walk: %s" % [rooms])
	if not await _open(_open_sample()): return
	await _walk(400)
	await _hold("move_right", func(): return stage.door_phase != Door2D.NONE, "open door")
	await _settle("through the door")
	_check(_here() == "vault" and stage.came.id == "hub.east" and _feet().distance_to(Vector2(40, 192)) < 1, "door leads to %s %s" % [_here(), _feet()])
	_check(log_rooms.size() == 2, "through the door: %s" % [log_rooms])
	_consistent("vault by the door")
	await _leave_vault("door")

# --- 2. order -----------------------------------------------------------------

func _table() -> Array:
	var route = stage.route
	return range(route.size()).map(func(i): return [route.zone(i).id, route.way_in(i), route.ways(i), route.arrivals(i)])

func _order() -> void:
	var turned := _sample_data()
	turned.rooms.reverse()
	for room: Dictionary in turned.rooms: room.objects.reverse()
	var seen := []
	for path: String in [sample, _write("junction-turned", turned)]:
		if not await _open(path): return
		var table := str(_table())
		var before := trace
		trace = 0
		var rooms := await _walk_sample(path)
		seen.append([table, str(rooms), trace])
		trace = posmod(before * 131 + trace, 1000000007)
	_check(seen[0][0] == seen[1][0], "tables differ:\n%s\n%s" % [seen[0][0], seen[1][0]])
	_check(seen[0][1] == seen[1][1] and seen[0][2] == seen[1][2], "walks differ: %s / %s" % [seen[0], seen[1]])
	if not await _open(sample): return
	var route = stage.route
	_check(range(3).map(func(i): return route.zone(i).id) == ["hub", "vault", "shaft"], "numbers %s" % [_table()])
	_check(range(3).map(func(i): return route.ways(i).map(func(w): return [w.id, w.target, w.to, w.arrives])) == [
			[["hub.east", "vault.west", 1, Vector2(40, 192)], ["hub.up", "shaft.foot", 2, Vector2(104, 304)]],
			[["vault.finish", "", -1, Vector2.ZERO]],
			[["shaft.across", "vault.ledge", 1, Vector2(40, 80)], ["shaft.down", "hub.landing", 0, Vector2(320, 144)]]], "table %s" % [_table()])

# --- 3. retry and death after two entries of the vault ------------------------

func _entries() -> void:
	for entry: String in ["shaft.across", "hub.east"]:
		if not await _open(_open_sample()): return
		if entry == "hub.east":
			await _walk(400)
			await _hold("move_right", func(): return stage.door_phase != Door2D.NONE, "open door")
			await _settle("vault")
		else: await _detour()
		var fresh := _state()
		var home: Vector2 = stage.player.position
		for what: String in ["retry", "death"]:
			# Changes the room: the guard falls and the player moves away.
			for guard in get_nodes_in_group("enemy"): guard.force_defeat()
			await _walk(home.x + 60)
			var count: int = stage.retries
			if what == "retry": await _retry(entry + " retry")
			else: await _die(entry + " death")
			_check(stage.retries == count + 1 and stage.came.id == entry and str(_state()) == str(fresh),
					"%s after %s:\n%s\n%s" % [what, entry, fresh, _state()])
			_consistent(what + " " + entry)

# --- 3. retry or death on the tick of an exit ---------------------------------

# A retry or a death on the tick that would cross cancels the crossing: _cross
# runs deferred, after both, and finds the count reset or the player dying. A
# retry press read one tick later, the first in the new room, is dropped there
# as a key carried over, like one held through a menu.
func _races() -> void:
	var plain := _level([_room("a", [_spawn("a", "start", 40), _exit("a", "on", "hall", 120, "b.start")]),
			_room("b", [_spawn("b", "start", 40), _exit("b", "exit", "hall", 200)])], "race")
	var climb := _level([_room("a", [_spawn("a", "start", 40), _exit("a", "on", "ladder", 120, "b.start")], 240, 112),
			_room("b", [_spawn("b", "start", 40), _exit("b", "exit", "hall", 200)])], "race-ladder")
	var inside := _level([_room("a", [_spawn("a", "start", 40), _spawn("a", "far", 200), _exit("a", "exit", "hall", 30),
			_exit("a", "on", "hall", 120, "a.far")])], "race-inside")
	var end := _level([_room("a", [_spawn("a", "start", 40), _exit("a", "exit", "hall", 120)])], "race-end")
	for case: Array in [["hall", plain, "move_right"], ["ladder", climb, "move_up"], ["same room", inside, "move_right"], ["last", end, "move_right"]]:
		var path := _write("race", case[1])
		# The count: 1 is the first tick at the exit, 8 the crossing tick. A hit lands
		# on the tick it is made. A retry press is read one tick after the count it
		# was made at: at count 6 it is read on the crossing tick itself.
		for kind: Array in [["retry", 0], ["retry", 4], ["retry", 6], ["death", 1], ["death", 8]]:
			var label := "%s at count %d of a %s exit" % [kind[0], kind[1], case[0]]
			if not await _open(path): return
			if case[0] == "ladder": await _walk(120)
			var counted := [-1]
			var trigger: Trigger
			if kind[0] == "retry":
				trigger = _trigger(func(): return stage.gate_ticks == kind[1] and (kind[1] > 0 or _at_exit()),
						func():
							counted[0] = stage.gate_ticks
							Input.action_release(case[2])
							Input.action_press("reset_lab"), FrameSnapshot.Phase.INPUT - 10)
			else:
				trigger = _trigger(func(): return stage.gate_ticks == kind[1],
						func():
							counted[0] = stage.gate_ticks
							Input.action_release(case[2])
							stage.player.kill(), FrameSnapshot.Phase.CONTACT)
			var old: int = stage.world.get_instance_id()
			await _hold(case[2], func(): return trigger.done[0], label)
			trigger.queue_free()
			_check(counted[0] == kind[1], label + ": wrong tick")
			await _wait(func(): return stage.world.get_instance_id() != old, label + ": no rebuild", 80)
			Input.action_release("reset_lab")
			await _settle(label)
			_check(_here() == "a" and stage.came.id == "" and stage.retries == 1 and not stage.clear and clears == 0
					and log_rooms.size() == 2 and _feet().distance_to(Vector2(40, 144)) < 1,
					"%s: %s at %s, retries %d, rooms %s" % [label, _here(), _feet(), stage.retries, log_rooms])
			_consistent(label)
		if case[0] == "last": continue  # after it the stage is clear
		# One tick too late: the player is across. In a new room the press does
		# nothing; a jump within the room keeps the player, who retries.
		if not await _open(path): return
		if case[0] == "ladder": await _walk(120)
		var late := _trigger(func(): return stage.gate_ticks == 7, func(): Input.action_press("reset_lab"), FrameSnapshot.Phase.INPUT - 10)
		await _hold(case[2], func(): return late.done[0], "late retry")
		late.queue_free()
		await _ticks(10)
		Input.action_release("reset_lab")
		var stays: bool = case[0] == "same room"
		_check(_here() == ("a" if stays else "b") and stage.retries == int(stays) and _feet().distance_to(Vector2(40, 144)) < 1,
				"retry after the crossing of a %s exit: %s, retries %d" % [case[0], _here(), stage.retries])

	# A door is taken on the tick it is touched, and the room is held from then
	# on: a hit on that very tick is refused, and the crossing goes on.
	var door := _level([_room("a", [_spawn("a", "start", 40), _exit("a", "on", "shutter", 202, "b.start")]),
			_room("b", [_spawn("b", "start", 40), _exit("b", "exit", "hall", 200)])], "race-door")
	if not await _open(_write("race", door)): return
	var hit := _trigger(func(): return stage.door_phase == Door2D.OPEN and stage.passage.opening == 1,
			func(): stage.player.take_damage(99, stage.player.position + Vector2(20, 0)), FrameSnapshot.Phase.CONTACT)
	await _hold("move_right", func(): return hit.done[0], "hit at a door")
	hit.queue_free()
	await _settle("hit at a door")
	_check(_here() == "b" and stage.player.hp == T.MAX_HP and stage.retries == 0, "hit at a door: %s hp %d" % [_here(), stage.player.hp])

	# The last door: a retry on the tick it finishes opening does not end the level.
	if not await _open(_write("race", _level([_room("a", [_spawn("a", "start", 40), _exit("a", "exit", "shutter", 202)])], "race-last-door"))): return
	var key := _trigger(func(): return stage.door_phase == Door2D.OPEN and stage.passage.opening == stage.passage.open_ticks() - 1,
			func():
				Input.action_release("move_right")
				Input.action_press("reset_lab"), FrameSnapshot.Phase.INPUT - 10)
	await _hold("move_right", func(): return key.done[0], "retry at the last door")
	key.queue_free()
	await _ticks(3)
	Input.action_release("reset_lab")
	await _ticks(20)
	_check(not stage.clear and clears == 0 and stage.retries == 1 and _feet().distance_to(Vector2(40, 144)) < 1,
			"retry at the last door: clear %s, retries %d at %s" % [stage.clear, stage.retries, _feet()])
	_consistent("retry at the last door")

# Whether this tick's stage step will find the player at the exit, for the first time.
func _at_exit() -> bool:
	return stage.passages.any(func(o): return o.reached(stage.player))

# --- 3. retry during a door ---------------------------------------------------

# The retry key works through a door, on the tick it is made. During OPEN it goes back to the room being
# left, from the first SCROLL tick on to the entry of the room being entered.
# On the last CLOSE tick control returns, and the stage drops keys that are held
# at that moment (as after a menu): a press made just then does nothing.
func _door_phases() -> void:
	var path := _write("phases", _level([
			_room("a", [_spawn("a", "start", 40), _exit("a", "east", "shutter", 462, "b.west"), _exit("a", "low", "drop", 16)], 480),
			_room("b", [_spawn("b", "west", 40), _exit("b", "exit", "hall", 400), _exit("b", "other", "drop", 200, "a.start"), _guard("b", 300)], 480)], "phases"))
	var moments := {
		"open first": func(): return stage.door_phase == Door2D.NONE and stage.player.position.x >= stage.passage.touch_x(),
		"open middle": func(): return stage.door_phase == Door2D.OPEN and stage.passage.opening == stage.passage.open_ticks() / 2,
		"open last": func(): return stage.door_phase == Door2D.OPEN and stage.passage.opening == stage.passage.open_ticks() - 1,
		"scroll first": func(): return stage.door_phase == Door2D.SCROLL and stage.door_tick == 0,
		"scroll middle": func(): return stage.door_phase == Door2D.SCROLL and stage.door_tick == stage.scroll_ticks / 2,
		"scroll last": func(): return stage.door_phase == Door2D.SCROLL and stage.door_tick == stage.scroll_ticks - 1,
		"close first": func(): return stage.door_phase == Door2D.CLOSE and stage.passage.closing == stage.passage.art.tracks[stage.passage.Door.CLOSE].size(),
		"close middle": func(): return stage.door_phase == Door2D.CLOSE and stage.passage.closing == 20,
		"close last": func(): return stage.door_phase == Door2D.CLOSE and stage.passage.closing == 1,
	}
	for name: String in moments:
		if not await _open(path): return
		await _walk(430)
		var trigger := _trigger(moments[name], func():
			Input.action_release("move_right")
			Input.action_press("reset_lab"), FrameSnapshot.Phase.INPUT - 10)
		await _hold("move_right", func(): return trigger.done[0], name)
		trigger.queue_free()
		await _ticks(3)
		Input.action_release("reset_lab")
		await _ticks(250)
		var want: Array = ["a", "", Vector2(40, 144)] if name.begins_with("open") else ["b", "a.east", Vector2(40, 144)]
		var count := 0 if name == "close last" else 1
		_check(_here() == want[0] and stage.came.id == want[1] and _feet().distance_to(want[2]) < 1 and stage.retries == count,
				"retry on %s: %s by %s at %s, retries %d" % [name, _here(), stage.came.id, _feet(), stage.retries])
		_consistent("retry on " + name)
		_check(get_nodes_in_group("enemy").size() == (0 if want[0] == "a" else 1), "retry on %s: guards" % name)
		# The keys work again.
		var x: float = stage.player.position.x
		await _hold("move_right", func(): return stage.player.position.x > x + 8, name + ": walk on")
		await _retry(name + ": second retry")
		_check(stage.retries == count + 1 and _here() == want[0], "%s: second retry" % name)

# --- 4. arriving in front of an exit; exits within one room -------------------

func _armed() -> void:
	# Each room's spawn lies in front of its way back.
	if not await _open(_write("armed", _level([_room("a", [_spawn("a", "start", 40), _exit("a", "on", "hall", 140, "b.start")]),
			_room("b", [_spawn("b", "start", 100), _exit("b", "back", "hall", 100, "a.start")])], "armed"))): return
	await _hold("move_right", _in("b"), "to b")
	await _ticks(90)
	_check(_here() == "b" and not stage.passage.armed, "taken at once by the exit one arrives at: %s" % _here())
	await _walk(130)
	_check(stage.passage.armed, "not armed after leaving")
	await _hold("move_left", _in("a"), "back to a")
	await _ticks(20)
	_check(stage.came.id == "b.back" and _feet().distance_to(Vector2(40, 144)) < 1, "back in a at %s" % _feet())
	# To another place of the same room, onto another exit.
	if not await _open(_write("same", _level([_room("a", [_spawn("a", "start", 40), _spawn("a", "far", 180), _exit("a", "exit", "hall", 180),
			_exit("a", "on", "hall", 100, "a.far"), _guard("a", 16)])], "same"))): return
	for guard in get_nodes_in_group("enemy"): guard.force_defeat()
	var old: int = stage.world.get_instance_id()
	await _hold("move_right", func(): return stage.player.position.x > 150, "jumped within the room")
	await _ticks(60)
	_check(stage.world.get_instance_id() == old and log_rooms.size() == 1 and get_nodes_in_group("enemy").is_empty()
			and _feet().distance_to(Vector2(180, 144)) < 1 and not stage.clear and stage.retries == 0,
			"same room: rooms %s at %s, clear %s" % [log_rooms, _feet(), stage.clear])
	await _retry("after a jump within the room")
	_check(_feet().distance_to(Vector2(40, 144)) < 1 and stage.came.id == "" and get_nodes_in_group("enemy").size() == 1,
			"retry after a jump within the room: %s" % _feet())
	for guard in get_nodes_in_group("enemy"): guard.force_defeat()
	await _hold("move_right", func(): return stage.player.position.x > 150, "again")
	await _walk(215)
	await _hold("move_left", func(): return stage.clear, "the exit at the far spawn, once left")

# --- two exits in one place ---------------------------------------------------

func _two_exits() -> void:
	var others := _room("b", [_spawn("b", "start", 40), _exit("b", "exit", "hall", 200)])
	var more := _room("c", [_spawn("c", "start", 40), _exit("c", "exit", "hall", 200)])
	# The shut one comes first by id and does not hold back the other.
	if await _open(_write("shared", _level([_room("a", [_spawn("a", "start", 40), _exit("a", "first", "hall", 120, "b.start", "shut"),
			_exit("a", "second", "hall", 120, "c.start")]), others, more], "shared"))):
		await _hold("move_right", func(): return _here() != "a", "past the shut exit")
		_check(_here() == "c" and stage.came.id == "a.second", "two exits, one shut: %s" % _here())
	# Both open: by id, whatever the order in the file.
	if await _open(_write("both", _level([_room("a", [_spawn("a", "start", 40), _exit("a", "second", "hall", 120, "c.start"),
			_exit("a", "first", "hall", 120, "b.start")]), more, others], "both"))):
		await _hold("move_right", func(): return _here() != "a", "two open exits")
		_check(_here() == "b" and stage.came.id == "a.first", "two open exits: %s" % _here())
	# Arrives in front of one, which lies beside another: only the other takes.
	if await _open(_write("beside", _level([_room("a", [_spawn("a", "start", 100), _exit("a", "first", "hall", 100, "b.start"),
			_exit("a", "second", "hall", 140, "c.start")]), others, more], "beside"))):
		await _ticks(30)
		await _hold("move_right", func(): return _here() != "a", "the exit beside")
		_check(_here() == "c", "beside a disarmed exit: %s" % _here())

# --- a door back, to a spawn far right ----------------------------------------

func _far_door() -> void:
	if not await _open(_write("far", _level([
			_room("a", [_spawn("a", "start", 420), _spawn("a", "right", 462), _exit("a", "east", "shutter", 462, "b.west")], 480),
			_room("b", [_spawn("b", "west", 40), _exit("b", "back", "shutter", 462, "a.right")], 480)], "far"))): return
	await _hold("move_right", func(): return stage.door_phase != Door2D.NONE, "door to b")
	await _settle("b")
	_consistent("b")
	await _walk(430)
	await _hold("move_right", func(): return stage.door_phase != Door2D.NONE, "door back")
	await _settle("back in a")
	await _ticks(60)
	_check(_here() == "a" and stage.came.id == "b.back" and _feet().x > 440 and log_rooms.size() == 3, "back at %s in %s: %s" % [_feet(), _here(), log_rooms])
	_consistent("far right")
	Input.action_press("move_right")
	await _ticks(30)
	Input.action_release("move_right")
	_check(_here() == "a" and stage.door_phase == Door2D.NONE, "the door took the player who arrived at it")
	await _retry("far right")
	_check(_here() == "a" and stage.came.id == "b.back" and _feet().x > 440, "retry far right: %s %s" % [_here(), _feet()])
	_consistent("retry far right")
	await _walk(430)
	await _hold("move_right", func(): return stage.door_phase != Door2D.NONE, "door again")
	await _settle("b again")
	_check(_here() == "b", "far door again: %s" % _here())

# --- 6. gates -----------------------------------------------------------------

# One room with one exit of the style to a second room. `guard` stands behind the start.
func _gated(style: String, gate: String, guard: bool) -> String:
	var x := 40 if style == "bend" else 120 if style == "ladder" else 200
	var objects := [_spawn("a", "start", 110 if style != "bend" else 130), _exit("a", "on", style, 202 if style in DOORS else x, "b.start", gate)]
	if guard: objects.append(_guard("a", 222 if style == "bend" else 24))
	return _write("gate", _level([_room("a", objects, 240, 112 if style == "ladder" else -1),
			_room("b", [_spawn("b", "start", 40), _exit("b", "exit", "hall", 200)])], "gate"))

# Goes for the exit for a while; true if it took the player.
func _try(style: String) -> bool:
	log_phases = {}
	if style == "ladder": await _walk(120)
	var action := "move_up" if style == "ladder" else "move_left" if style == "bend" else "move_right"
	Input.action_press(action)
	for i in 220:
		if _here() != "a": break
		await _tick()
	Input.action_release(action)
	return _here() != "a"

func _gates() -> void:
	for style: String in STYLES:
		for gate: String in ["shut", "open", "style"]:
			var guard := style == "lock" or (style == "hall" and gate == "style")
			if not await _open(_gated(style, gate, guard)): return
			var label := "%s exit, gate %s%s" % [style, gate, ", guard" if guard else ""]
			var passes: bool = gate == "open" or (gate == "style" and style != "lock")
			var left: bool = await _try(style)
			_check(left == passes, "%s: left %s" % [label, left])
			if left:
				await _settle(label)
				_check(_here() == "b" and stage.came.id == "a.on", "%s leads to %s" % [label, _here()])
				continue
			_check(log_phases.keys() == [Door2D.NONE] and log_rooms.size() == 1 and stage.passage.locked, "%s: phases %s" % [label, log_phases.keys()])
			if style == "ladder" or gate != "style": continue
			# The lock opens once its guard is beaten.
			await _walk(100)
			for node in get_nodes_in_group("enemy"): node.force_defeat()
			await _ticks(40)
			_check(_here() == "a" and not stage.passage.locked, label + ": after the guard")
			_check(await _try(style), label + ": still locked without a guard")
	# Whatever opens an exit during play changes the gate of its way.
	for style: String in ["hall", "shutter"]:
		if not await _open(_gated(style, "shut", false)): return
		var shut: bool = await _try(style)
		stage.route.ways(0)[0].gate = "open"
		await _walk(130)
		_check(not shut and await _try(style), style + ": opened during play")

# --- a door to a spawn of its own room ----------------------------------------

# Such a door does not open: after the count the player is moved, the room stays.
func _within(style: String, far: int, gate: String, guard := true) -> String:
	var objects := [_spawn("a", "start", 110), _spawn("a", "far", far), _exit("a", "on", style, 202, "a.far", gate)]
	if guard: objects.append(_guard("a", 16))
	return _write("within", _level([_room("a", objects)], "within"))

# Holds right until the player has been moved to the left of where it stood.
func _warp(label: String) -> void:
	var last := [stage.player.position.x]
	await _hold("move_right", func():
		var moved: bool = stage.player.position.x < last[0] - 20
		last[0] = stage.player.position.x
		return moved, label)

func _doors_within() -> void:
	for style: String in DOORS:
		if not await _open(_within(style, 70, "open" if style == "lock" else "style")): return
		var world: int = stage.world.get_instance_id()
		var guard: int = get_nodes_in_group("enemy")[0].get_instance_id()
		log_phases = {}
		await _warp(style + " door within the room")
		_check(stage.world.get_instance_id() == world and get_nodes_in_group("enemy").map(func(g): return g.get_instance_id()) == [guard]
				and log_phases.keys() == [Door2D.NONE] and _feet().distance_to(Vector2(70, 144)) < 3 and stage.retries == 0,
				"%s door within the room: at %s, phases %s" % [style, _feet(), log_phases.keys()])
		_consistent(style + " within")
		await _retry(style + " within")
		_check(stage.came.id == "" and _feet().distance_to(Vector2(110, 144)) < 1 and get_nodes_in_group("enemy").size() == 1
				and stage.retries == 1, "%s door within, retry: %s" % [style, _feet()])
	# A lock that a guard holds does not move anyone.
	if not await _open(_within("lock", 70, "style")): return
	Input.action_press("move_right")
	await _ticks(100)
	Input.action_release("move_right")
	_check(stage.player.position.x > 200 and stage.passage.locked, "locked door within the room: %s" % _feet())
	for node in get_nodes_in_group("enemy"): node.force_defeat()
	await _warp("unlocked door within the room")
	# The spawn lies in front of the door itself: moved once, not again and again.
	if not await _open(_within("shutter", 220, "style", false)): return
	# A move sets the count back within its step, so it shows as going from 7 to 0.
	var counts := [0]
	var before := 0
	Input.action_press("move_right")
	for i in 120:
		await _tick()
		if before == 7 and stage.gate_ticks == 0: counts[0] += 1
		before = stage.gate_ticks
	Input.action_release("move_right")
	_check(counts[0] == 1 and not stage.passage.armed and _feet().x > 215, "spawn in the door's mouth: %d times, %s" % [counts[0], _feet()])
	await _walk(170)
	await _hold("move_right", func(): return stage.gate_ticks == 7, "the door again, once left")
	# Two doors, one above the other, each to a spawn in front of the other.
	var room := _room("a", [_spawn("a", "start", 160), _spawn("a", "low", 220), _spawn("a", "high", 220, 80),
			_exit("a", "down", "shutter", 202, "a.high"), _exit("a", "up", "boss", 202, "a.low", "style", 80)])
	room.terrain.append({"kind": "solid", "rect": [128, 80, 112, 16]})
	if not await _open(_write("pair", _level([room], "pair"))): return
	for want: int in [80, 144, 80]:
		await _hold("move_right", func(): return (absf(_feet().y - want) < 1 and stage.gate_ticks == 0 and stage.player.position.x > 214
				and stage.player.is_on_floor()), "door to %d" % want)
		var at := _feet()
		Input.action_press("move_right")
		await _ticks(40)
		Input.action_release("move_right")
		_check(absf(at.y - want) < 1 and _feet().distance_to(at) < 4, "two doors: holding right after %d moved %s to %s" % [want, at, _feet()])
		await _walk(175)
	_check(log_rooms.size() == 1, "two doors rebuilt the room: %s" % [log_rooms])
	# Hurt at the door: no move while hurt, then as usual.
	if not await _open(_within("shutter", 70, "style", false)): return
	var hit := _trigger(func(): return stage.gate_ticks == 4,
			func(): stage.player.take_damage(1, stage.player.position + Vector2(-20, 0)), FrameSnapshot.Phase.CONTACT)
	Input.action_press("move_right")
	await _wait(func(): return hit.done[0], "hit at the door")
	hit.queue_free()
	var early := false
	for i in 200:
		await _tick()
		if stage.player.position.x < 100: break
		early = early or (stage.player.hurt_ticks > 0 and stage.gate_ticks > 0)
	Input.action_release("move_right")
	_check(not early and stage.player.position.x < 100 and stage.player.hp == T.MAX_HP - 1, "hurt at the door: %s hp %d" % [_feet(), stage.player.hp])
	# Jumping into it.
	if not await _open(_within("shutter", 70, "style", false)): return
	await _walk(190)
	for action in ["move_right", "jump"]: Input.action_press(action)
	var airborne := [false]
	await _wait(func():
		if stage.gate_ticks == 7: airborne[0] = not stage.player.is_on_floor()
		return stage.player.position.x < 100, "jump into the door")
	for action in ["move_right", "jump"]: Input.action_release(action)
	await _settle("after a move in mid-air")
	_check(airborne[0] and absf(_feet().y - 144) < 1 and log_rooms.size() == 1, "moved in mid-air %s: %s" % [airborne[0], _feet()])
	_consistent("moved in mid-air")

# From a ladder to a pad of the same room: the player lets go and stands on it.
func _ladders_within() -> void:
	for style: String in ["ladder", "drop"]:
		var room := _room("a", [_spawn("a", "start", 40), _spawn("a", "far", 200, 96), _exit("a", "on", style, 120, "a.far", "style", 96),
				{"id": "a.pad", "kind": "pad", "name": "pad", "at": [176, 96], "size": [48, Builder.PAD_HEIGHT], "properties": {}}], 240, 112)
		if not await _open(_write("ladder-within", _level([room], "ladder-within"))): return
		await _walk(120)
		await _hold("move_up", func(): return stage.player.position.x > 190, style + " within the room")
		var lost: bool = stage.player.ladder == null
		await _ticks(30)
		_check(lost and _feet().distance_to(Vector2(200, 96)) < 1 and stage.player.is_on_floor() and log_rooms.size() == 1,
				"%s within the room: at %s, let go %s" % [style, _feet(), lost])
		await _walk(185)
		_check(absf(_feet().y - 96) < 1, "%s within the room: cannot walk on, at %s" % [style, _feet()])
		await _retry(style + " within the room")
		_check(_feet().distance_to(Vector2(40, 144)) < 1, "%s within the room, retry: %s" % [style, _feet()])

# Retry and death around the tick on which a door within the room moves.
func _within_races() -> void:
	for style: String in DOORS:
		for kind: Array in [["retry", 6], ["retry", 7], ["death", 8]]:
			var label := "%s at count %d of a %s door within the room" % [kind[0], kind[1], style]
			if not await _open(_within(style, 70, "open", false)): return
			var trigger: Trigger
			if kind[0] == "retry":
				trigger = _trigger(func(): return stage.gate_ticks == kind[1], func():
					Input.action_release("move_right")
					Input.action_press("reset_lab"), FrameSnapshot.Phase.INPUT - 10)
			else:
				trigger = _trigger(func(): return stage.gate_ticks == kind[1], func():
					Input.action_release("move_right")
					stage.player.kill(), FrameSnapshot.Phase.CONTACT)
			var old: int = stage.world.get_instance_id()
			await _hold("move_right", func(): return trigger.done[0], label)
			trigger.queue_free()
			await _wait(func(): return stage.world.get_instance_id() != old, label + ": no rebuild", 80)
			Input.action_release("reset_lab")
			await _settle(label)
			_check(_feet().distance_to(Vector2(110, 144)) < 1 and stage.retries == 1 and log_rooms.size() == 2, "%s: %s" % [label, _feet()])
			_consistent(label)

# --- jumps in front of the way back -------------------------------------------

func _jumps() -> void:
	for case: Array in [["hall", false], ["hall", true], ["drop", false], ["shutter", false]]:
		var style: String = case[0]
		var x := 220 if style == "shutter" else 100
		if not await _open(_write("jumps", _level([_room("a", [_spawn("a", "start", 40), _exit("a", "on", "hall", 140, "b.start")]),
				_room("b", [_spawn("b", "start", x), _exit("b", "back", style, 202 if style == "shutter" else x, "a.start")])], "jumps"))): return
		await _hold("move_right", _in("b"), "to b")
		await _settle("b")
		settings.armor_chips.foot = "double_jump" if case[1] else "none"
		var highest := 144.0
		for i in 3:
			Input.action_press("jump")
			await _wait(func(): return not stage.player.is_on_floor(), "take off", 10)
			for j in 120:
				highest = minf(highest, _feet().y)
				if stage.player.is_on_floor() or _here() != "b": break
				if case[1] and j == 20: Input.action_release("jump")
				if case[1] and j == 22: Input.action_press("jump")
				await _tick()
			Input.action_release("jump")
			await _ticks(20)
		settings.armor_chips.foot = "none"
		# At a door the spawn touches the leaf, and a jump there kicks off it as off a
		# wall, 14 px away: the player is still not taken, whether armed or not.
		_check(highest < (50 if case[1] else 100) and _here() == "b" and (style == "shutter" or not stage.passage.armed),
				"%s: three jumps %d high, now in %s, armed %s" % [style, 144 - highest, _here(), stage.passage.armed])
		await _walk(x - 40)
		await _ticks(12)
		_check(stage.passage.armed, style + ": not armed 40 px away")
		await _hold("move_right", _in("a"), style + ": taken on coming back")

# --- lamps while the view moves on --------------------------------------------

func _lamps() -> void:
	for case: Array in [["lock", "open", false, false], ["lock", "style", true, true], ["shutter", "shut", false, true],
			["boss", "shut", false, true], ["hall", "shut", false, true], ["shutter", "style", false, false]]:
		var objects := [_spawn("b", "start", 40), _exit("b", "next", case[0], 202, "", case[1])]
		if case[2]: objects.append(_guard("b", 130))
		if not await _open(_write("lamps", _level([_room("a", [_spawn("a", "start", 150), _exit("a", "on", "shutter", 202, "b.start")]),
				_room("b", objects)], "lamps"))): return
		await _hold("move_right", func(): return stage.door_phase == Door2D.SCROLL, "lamps")
		var seen := []
		var scrolled := 0
		while stage.door_phase != Door2D.NONE and seen.size() < 300:
			if stage.door_phase == Door2D.SCROLL: scrolled += 1
			seen.append(stage.passage.locked)
			await _tick()
		await _ticks(3)
		_check(scrolled > 10 and seen.all(func(v): return v == case[3]) and stage.passage.locked == case[3],
				"%s, gate %s: lamp %s during %d ticks of scroll, then %s" % [case[0], case[1], seen.slice(0, 3), scrolled, stage.passage.locked])

# --- how far a drop exit reaches ----------------------------------------------

func _drop_mouth() -> void:
	# The start lies above the exit: within 24 px it is in front of it, beyond not.
	for height: int in [16, 32]:
		if not await _open(_write("drop", _level([_room("a", [_spawn("a", "start", 120, 144 - height), _exit("a", "on", "drop", 120, "b.start")]),
				_room("b", [_spawn("b", "start", 40), _exit("b", "exit", "hall", 200)])], "drop"))): return
		await _ticks(60)
		_check(_here() == ("a" if height == 16 else "b"), "start %d px above a drop exit: in %s" % [height, _here()])
		if height != 16: continue
		await _walk(80)
		await _hold("move_right", _in("b"), "the drop exit, once left")

# --- how low a ladder may end -------------------------------------------------

func _ladder_tops() -> void:
	for top: int in [48, 64]:
		var room := _room("a", [_spawn("a", "start", 40), _exit("a", "on", "ladder", 120, "b.start")])
		room.terrain.append({"kind": "ladder", "rect": [112, top, 16, 144 - top]})
		if not await _open(_write("top", _level([room, _room("b", [_spawn("b", "start", 40), _exit("b", "exit", "hall", 200)])], "top"))): return
		var whys: Array = stage.route.faults.map(func(f): return f.why)
		_check(whys.has("ladder") == (top == 64), "ladder top %d: faults %s" % [top, whys])
		await _walk(120)
		Input.action_press("move_up")
		for i in 120:
			if _here() != "a": break
			await _tick()
		Input.action_release("move_up")
		_check(_here() == ("b" if top == 48 else "a"), "ladder top %d: in %s at %s" % [top, _here(), _feet()])

# --- a file without gates, the lock tip, door notes ---------------------------

func _tips_and_faults() -> void:
	var old := _level([_room("a", [_spawn("a", "start", 110), _exit("a", "on", "lock", 202, "b.start"), _guard("a", 16)]),
			_room("b", [_spawn("b", "start", 40), _exit("b", "exit", "hall", 200)])], "old")
	for room: Dictionary in old.rooms:
		for item: Dictionary in room.objects: item.properties.erase("gate")
	if not await _open(_write("old", old)): return
	_check(stage.route.ways(0)[0].gate == "style" and stage.passage.locked and stage._tips() == ["击破守卫解锁"],
			"file without gates: %s %s" % [stage.route.ways(0), stage._tips()])
	for node in get_nodes_in_group("enemy"): node.force_defeat()
	await _hold("move_right", _in("b"), "file without gates")
	for case: Array in [["lock", "style", true], ["lock", "shut", false], ["lock", "open", false], ["hall", "shut", false], ["shutter", "shut", false]]:
		if not await _open(_gated(case[0], case[1], true)): return
		var tips: Array = stage._tips()
		_check(not stage.passage.near_exit and (tips == ["击破守卫解锁"]) == case[2], "tip of %s, gate %s: %s" % [case[0], case[1], tips])
	if not await _open(_write("climb", _level([_room("a", [_spawn("a", "start", 40), _exit("a", "up", "ladder", 200)], 240, 192)], "climb"))): return
	_check(stage._tips() == ["爬梯子离开"], "tip where only a ladder leads on: %s" % [stage._tips()])
	for case: Array in [[23, "near"], [121, "far"]]:
		var got := _fault_list(_level([_room("a", [_spawn("a", "start", 40), _exit("a", "on", "shutter", 202, "b.start"),
				_exit("a", "two", "boss", 202, "b.start", "style", 80)]), _room("b", [_spawn("b", "start", case[0]), _exit("b", "exit", "hall", 200)])], case[1]))
		_check(got == [[case[1], "note", "b", ["b.start"]]], "two doors to one spawn: %s" % [got])
