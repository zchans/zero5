extends SceneTree

# ED12: encounters, waves and events of a level, as tools/level/ENCOUNTERS.md
# promises them, played in the real scene: levels/ambush.tmj and small levels
# built here. Real input actions move and shoot; a case says where it sets
# something else up, mostly force_defeat() for a guard. All waits count physics
# ticks and all times are those of stage.run.tick, so the trace does not depend
# on the frame rate.
const Map := preload("res://scripts/runtime/factory_map.gd")
const Builder := preload("res://scripts/runtime/level_builder.gd")
const Hellbat := preload("res://scripts/factory_hellbat.gd")
const Route := preload("res://scripts/runtime/stage_route.gd")
const Factory := preload("res://scripts/runtime/factory_zones.gd")
const T := preload("res://scripts/feel_tuning.gd")
const SCENE := "res://scenes/level.tscn"
const BODY := Vector2(15, 30)  # of the player, feet 15 below its position
const WARNING := 30
const NEVER := 100000  # a first shot that does not come during a case
const FIGHTS := Builder.Events.Run.FIGHTS
const CLEARED := Builder.Events.Run.CLEARED
const WAITS := Builder.Events.Run.WAITS
enum Door2D { NONE, OPEN, SCROLL, CLOSE }  # as in repair_lab.gd

var stage: Node
var settings: Node
var checks := 0
var failures := 0
var trace := 0
var ticks := 0
var repo := ""
var temp := ""
var sample := ""

func _init() -> void:
	# A script error stops _run silently; this still ends with a result line.
	physics_frame.connect(func():
		ticks += 1
		if ticks == 30000:
			_check(false, "stuck")
			_finish())
	_run.call_deferred()

func _check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error("EVENTS " + label)
	return ok

func _finish() -> void:
	for file in DirAccess.get_files_at(temp): DirAccess.remove_absolute(temp.path_join(file))
	DirAccess.remove_absolute(temp)
	print("EVENTS RESULT checks=%d failures=%d trace=%d" % [checks, failures, trace])
	quit(1 if failures else 0)

func _run() -> void:
	root.get_node("SessionService").save_path = "user://level_events_test.json"
	# Default keys and no chips, whatever the player of this machine has set.
	settings = root.get_node("SettingsService")
	settings.config_path = "user://level_events_test.cfg"
	settings.reset_defaults()
	repo = ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
	temp = ProjectSettings.globalize_path("user://level_events_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(temp)
	if _check(Map.available() and ResourceLoader.exists(SCENE), "needs the local factory assets and " + SCENE):
		sample = temp.path_join("ambush.json")
		var output := []
		var code := OS.execute("python3", ["-B", repo.path_join("tools/level/export.py"), repo.path_join("levels/ambush.tmj"),
				"-o", sample], output, true)
		if _check(code == 0, "export of the sample: %d %s" % [code, output]):
			for part: Callable in [_faults, _most, _sample_play, _sample_deaths, _area, _room_trigger, _waves, _limit,
					_cooldown, _only_this_group, _shut_and_open, _lock, _lock_with_keep, _catch_up, _keep_same_visit, _delays_and_times, _order_by_id,
					_next_tick, _ring, _loop_note, _empty_ring, _boss_health, _volleys, _factory_boss, _retry_and_again,
					_keep_boss_door, _old_room, _standing_still]:
				await part.call()
	_finish()

# --- levels -------------------------------------------------------------------

func _write(name: String, level: Dictionary) -> String:
	var file := FileAccess.open(temp.path_join(name + ".json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(level))
	return temp.path_join(name + ".json")

func _object(room: String, name: String, kind: String, at: Array, properties: Dictionary) -> Dictionary:
	return {"id": room + "." + name, "kind": kind, "name": name, "at": at, "properties": properties}

func _spawn(room: String, name: String, x: int) -> Dictionary:
	return _object(room, name, "player_start", [x, 144], {})

func _exit(room: String, name: String, style: String, x: int, target := "", gate := "style") -> Dictionary:
	return _object(room, name, "exit", [x, 144], {"style": style, "target": target, "gate": gate})

func _group(room: String, name: String, x: int, trigger := "area", gap := 45, limit := 2, again := "reset") -> Dictionary:
	var item := _object(room, name, "encounter", [x, 48], {"trigger": trigger, "gap": gap, "limit": limit, "again": again})
	item.size = [32, 96]
	return item

# `group` is a name in the same room, or empty.
func _foe(room: String, name: String, x: int, group := "", wave := 1, cooldown := NEVER) -> Dictionary:
	return _object(room, name, "guard", [x, 144], {"template": "factory_guard", "patrol": 12, "cooldown": cooldown,
			"group": room + "." + group if group else "", "wave": wave})

func _bat(room: String, name: String, x: int, group := "") -> Dictionary:
	return _object(room, name, "boss", [x, 144], {"template": "factory_hellbat", "dash": 48,
			"group": room + "." + group if group else "", "wave": 1})

# `source` and `target` are names in the same room.
func _event(room: String, name: String, when: String, source: String, does: String, target := "",
		hp := 50, delay := 0, times := 1) -> Dictionary:
	return _object(room, name, "event", [16, 24], {"when": when, "source": room + "." + source if source else "", "hp": hp,
			"do": does, "target": room + "." + target if target else "", "delay": delay, "times": times})

func _room(id: String, objects: Array, width := 240) -> Dictionary:
	return {"id": id, "name": id.to_upper(), "size": [width, 160], "properties": {},
			"terrain": [{"kind": "solid", "rect": [0, 144, width, 16]}], "objects": objects}

func _level(rooms: Array, name: String) -> Dictionary:
	return {"format": "zero5-level", "schema_version": 1, "id": name, "name": name, "start": "a.start", "properties": {}, "rooms": rooms}

# One room "a" with the player at x=40.
func _one(name: String, objects: Array, width := 240) -> String:
	return _write(name, _level([_room("a", [_spawn("a", "start", 40)] + objects, width)], name))

# --- driving ------------------------------------------------------------------

# No tick has run yet when this returns: the room is as it was entered.
func _open(path: String) -> bool:
	_release()
	await physics_frame
	if current_scene: current_scene.free()
	stage = load(SCENE).instantiate()
	stage.level_path = path
	root.add_child(stage)
	current_scene = stage
	return _check(stage.problems.is_empty() and stage.player != null and stage.run != null,
			"level did not load: %s" % [stage.problems])

func _release() -> void:
	for action in ["move_left", "move_right", "move_up", "jump", "sub_attack", "reset_lab"]: Input.action_release(action)

func _tick() -> void:
	await physics_frame
	var p: FeelPlayer = stage.player
	var boss: Variant = stage.boss
	for value: int in [stage.zone, roundi(p.position.x * 4), roundi(p.position.y * 4), p.hp, stage.retries,
			stage.door_phase, int(stage.clear), int(stage.passage.locked), stage.run.tick, stage.run.log.size(),
			get_nodes_in_group("enemy").size(), boss.hp * 1000 + boss.phase if is_instance_valid(boss) else -1]:
		trace = posmod(trace * 131 + value, 1000000007)

func _ticks(count: int) -> void:
	for i in count: await _tick()

func _wait(done: Callable, label: String, limit := 300) -> bool:
	for i in limit:
		if done.call(): return true
		await _tick()
	return _check(false, "%s: timed out in %s at %s, tick %d" % [label, _here(), stage.player.position, stage.run.tick])

func _hold(action: String, done: Callable, label: String) -> bool:
	Input.action_press(action)
	var ok := await _wait(done, label)
	Input.action_release(action)
	return ok

func _walk(x: float) -> void:
	var right: bool = x > stage.player.position.x
	await _hold("move_right" if right else "move_left", func(): return (stage.player.position.x >= x) == right, "walk to %d" % x)

# Presses the buster key every 12 ticks until `done`.
func _shoot(done: Callable, label: String, limit := 600) -> bool:
	for i in limit:
		if done.call():
			Input.action_release("sub_attack")
			return true
		if i % 12 == 0: Input.action_press("sub_attack")
		elif i % 12 == 1: Input.action_release("sub_attack")
		await _tick()
	Input.action_release("sub_attack")
	return _check(false, "%s: still not done after shooting, tick %d" % [label, stage.run.tick])

# Nothing can hurt the player, where a case is not about that.
func _shield() -> void:
	stage.player.invulnerable_ticks = NEVER

func _here() -> String:
	return stage.route.zone(stage.zone).id

func _living() -> Array:
	return get_nodes_in_group("enemy").filter(func(node): return not node.dead and not node.is_queued_for_deletion())

func _ids(nodes: Array) -> Array:
	var found := nodes.map(func(node): return String(node.get_meta(&"id")))
	found.sort()
	return found

# Stands in for bullets. The room learns of it on the next tick.
func _down(ids := []) -> void:
	for node in _living():
		if ids.is_empty() or String(node.get_meta(&"id")) in ids: node.force_defeat()

# Ticks of the entries of the log. `does` is for groups.
func _when(id: String, does := "") -> Array:
	return stage.run.log.filter(func(entry): return entry.id == id and (not does or entry.get("does") == does)).map(
			func(entry): return entry.in_room)

func _arrivals() -> Array:
	return stage.run.log.filter(func(entry): return entry.type == "arrive").map(func(entry): return [entry.id, entry.in_room])

# What the events did: [id, tick, whether it changed nothing].
func _done() -> Array:
	return stage.run.log.filter(func(entry): return entry.type == "event").map(
			func(entry): return [entry.id.get_slice(".", 1), entry.in_room, entry.get("idle", false)])

func _now(group: String) -> int:
	return stage.run.states[group].now

func _die(label: String) -> void:
	var old: int = stage.world.get_instance_id()
	stage.player.kill()
	await _wait(func(): return stage.world.get_instance_id() != old, label + ": death rebuilt nothing", 80)

func _retry(label: String) -> void:
	var old: int = stage.world.get_instance_id()
	Input.action_press("reset_lab")
	await _wait(func(): return stage.world.get_instance_id() != old, label + ": retry rebuilt nothing", 10)
	Input.action_release("reset_lab")

# Holds right until the room is another one, then waits for control.
func _leave_to(room: String, label: String) -> bool:
	var ok := await _hold("move_right", func(): return _here() == room, label)
	await _wait(func(): return stage.door_phase == Door2D.NONE and stage.player.is_on_floor(), label + ": no control")
	return ok

# Holds right against the only exit of the room. True if it took the player.
func _try_exit(room := "a") -> bool:
	Input.action_press("move_right")
	for i in 220:
		if _here() != room or stage.clear: break
		await _tick()
	Input.action_release("move_right")
	return _here() != room or stage.clear

# --- faults and the check of guards on screen ---------------------------------

func _fault_list(level: Dictionary) -> Array:
	var built := Builder.open(_write("fault", level))
	if not _check(built.events != null, "%s did not build: %s" % [level.name, built.problems]): return []
	var out: Array = Builder.Events.new(built.level).faults.map(func(f): return [f.why, f.level, f.objects])
	out.sort_custom(func(a, b): return str(a) < str(b))
	return out

func _faults() -> void:
	var built := Builder.open(sample)
	_check(built.route != null and Builder.Events.new(built.level).faults.is_empty() and built.notes.is_empty(),
			"sample: %s %s" % [built.problems, built.notes])
	var a := _spawn("a", "start", 40)
	var all := _level([_room("a", [a,
			_group("a", "g", 80), _foe("a", "one", 200, "g"),
			_group("a", "idle", 90, "event"), _foe("a", "two", 210, "idle"),
			_group("a", "empty", 100),
			_group("a", "gappy", 110), _foe("a", "three", 220, "gappy", 2),
			_group("a", "again", 120), _foe("a", "four", 230, "again"),
			_exit("a", "exit", "hall", 200),
			_event("a", "unfit", "clear", "", "open", "exit"),
			_event("a", "shut", "start", "g", "shut", "exit"),
			_event("a", "loop", "clear", "again", "start", "again", 50, 0, 3)])], "faults")
	var want := [["closed", "risk", ["a.shut"]], ["empty", "risk", ["a.empty"]], ["idle", "risk", ["a.idle"]],
			["loop", "note", ["a.again"]], ["unfit", "fail", ["a.unfit"]], ["wave", "note", ["a.gappy"]]]
	var got := _fault_list(all)
	_check(got == want, "each fault once: %s" % [got])
	# Every way of a condition or an action that does not fit.
	var unfit := {"no source": _event("a", "e", "clear", "", "finish"),
			"no target": _event("a", "e", "clear", "g", "open"),
			"clear of a boss": _event("a", "e", "clear", "bat", "finish"),
			"start a boss": _event("a", "e", "clear", "g", "start", "bat"),
			"hp of a group": _event("a", "e", "hp", "g", "finish"),
			"open a group": _event("a", "e", "clear", "g", "open", "g"),
			"start an exit": _event("a", "e", "clear", "g", "start", "exit"),
			"phase of a group": _event("a", "e", "clear", "g", "phase", "g")}
	for name: String in unfit:
		got = _fault_list(_level([_room("a", [a, _group("a", "g", 80), _foe("a", "one", 200, "g"),
				_exit("a", "exit", "hall", 200), _bat("a", "bat", 180), unfit[name]], 320)], "unfit"))
		_check(got == [["unfit", "fail", ["a.e"]]], "%s: %s" % [name, got])
	var elsewhere := _level([_room("a", [a, _group("a", "g", 80), _foe("a", "one", 200, "g"),
			_object("a", "e", "event", [16, 24], {"when": "clear", "source": "a.g", "hp": 0, "do": "open", "target": "b.exit",
			"delay": 0, "times": 1}), _exit("a", "exit", "hall", 200)]), _room("b", [_spawn("b", "start", 40), _exit("b", "exit", "hall", 200)])], "elsewhere")
	var refused := Builder.open(_write("fault", elsewhere))
	_check(refused.route == null and not refused.problems.is_empty(), "an event about another room: %s" % [refused.problems])

func _most() -> void:
	var objects := [_spawn("a", "start", 40), _foe("a", "x", 30), _foe("a", "y", 60),
			_group("a", "A", 80, "area", 45, 2), _foe("a", "a1", 80, "A"), _foe("a", "a2", 90, "A"), _foe("a", "a3", 100, "A"),
			_group("a", "B", 100, "area", 45, 3), _foe("a", "b1", 110, "B"), _foe("a", "b2", 120, "B", 2), _foe("a", "b3", 130, "B", 2),
			_group("a", "C", 120, "event", 45, 3), _foe("a", "c1", 140, "C"), _foe("a", "c2", 150, "C"), _foe("a", "c3", 160, "C"),
			_group("a", "D", 130, "event"), _foe("a", "d1", 170, "D"),
			_group("a", "E", 140, "event"), _foe("a", "e1", 180, "E"),
			_event("a", "1", "clear", "A", "start", "C"), _event("a", "2", "clear", "C", "start", "D"),
			_event("a", "3", "start", "A", "start", "E")]
	var built := Builder.open(_write("most", _level([_room("a", objects)], "most")))
	if not _check(built.events != null, "most: %s" % [built.problems]): return
	var cases := {"": 0, "x y": 2, "a1 a2 a3": 2, "b1 b2": 1, "b1 b2 b3": 2, "c1 c2 c3": 3, "a1 a2 a3 b1 b2 b3": 4,
			"a1 a2 a3 c1 c2 c3": 3, "c1 c2 c3 d1": 3, "a1 a2 a3 d1": 2, "a1 a2 a3 e1": 3,
			"x y a1 a2 a3 b1 b2 b3 c1 c2 c3 e1": 8}
	for names: String in cases:
		var ids: Array = Array(names.split(" ", false)).map(func(name): return "a." + name)
		var got: int = built.events.most("a", ids)
		_check(got == cases[names], "most of [%s]: %d, not %d" % [names, got, cases[names]])
	# Two groups in a ring are never there together; one that can come back while the other is there is.
	for again: Array in [["clear", "C", 3], ["start", "C", 5]]:
		var ring := [_spawn("a", "start", 40), _group("a", "A", 80), _foe("a", "a1", 80, "A"), _foe("a", "a2", 90, "A"),
				_group("a", "C", 120, "event", 45, 3), _foe("a", "c1", 140, "C"), _foe("a", "c2", 150, "C"), _foe("a", "c3", 160, "C"),
				_event("a", "1", "clear", "A", "start", "C"), _event("a", "2", again[0], again[1], "start", "A")]
		built = Builder.open(_write("most-ring", _level([_room("a", ring)], "most-ring")))
		if not _check(built.events != null, "most ring: %s" % [built.problems]): return
		var got: int = built.events.most("a", ["a.a1", "a.a2", "a.c1", "a.c2", "a.c3"])
		_check(got == again[2], "most with A again on %s of C: %d, not %d" % [again[0], got, again[2]])

# --- 1. the sample ------------------------------------------------------------

# Walks into the ambush and shoots the first wave, then, if `whole`, the second.
func _ambush(whole: bool, label: String) -> void:
	var born: bool = stage.run.tick == 0
	await _hold("move_right", func(): return not _when("yard.ambush", "start").is_empty(), label + ": the ambush")
	var start: int = stage.run.tick
	# The table of the document: from the entrance with the key held, tick 74 of the room.
	if born: _check(start == 74 and roundi(stage.player.position.x) == 188, "%s: starts at %d, x %s" % [label, start, stage.player.position.x])
	await _walk(210)
	await _wait(func(): return not _living().is_empty(), label + ": first guard")
	_check(_arrivals() == [["yard.first", start + WARNING]], "%s: arrival %s, start %d" % [label, _arrivals(), start])
	var guard: Node = _living()[0]
	var hits := [0]
	guard.damaged.connect(func(_hp, _max, kind): hits[0] += 1 if kind == "buster" else 0)
	var shot_frame := [0]
	guard.defeated.connect(func(_enemy): shot_frame[0] = Engine.get_physics_frames())
	await _shoot(func(): return guard.dead, label + ": first guard")
	var down: int = stage.run.tick
	_check(hits[0] == 3, "%s: %d bullets for a guard" % [label, hits[0]])
	await _wait(func(): return _when("yard.ambush", "wave").size() == 2, label + ": second wave")
	_check(stage.run.tick == down + 1 + 45 and stage.passage.locked, "%s: second wave at %d, down at %d" % [label, stage.run.tick, down])
	# The room knows on the frame of the hit: the gap counts from there.
	var gap_frames: int = Engine.get_physics_frames() - 1 - shot_frame[0]
	_check(gap_frames == 45, "%s: second wave %d frames after the hit" % [label, gap_frames])
	if not whole: return
	var last := [0]
	var opened := [-1]
	await _shoot(func():
		if opened[0] < 0 and not stage.passage.locked: opened[0] = stage.run.tick
		if last[0] == 0 and _arrivals().size() == 3 and _living().is_empty(): last[0] = stage.run.tick
		return not _when("yard.ambush", "clear").is_empty(), label + ": second wave")
	if opened[0] < 0 and not stage.passage.locked: opened[0] = stage.run.tick
	_check(_arrivals().slice(1) == [["yard.left", down + 46 + WARNING], ["yard.right", down + 46 + WARNING]],
			"%s: arrivals %s" % [label, _arrivals()])
	_check(_when("yard.ambush", "clear") == [last[0] + 1], "%s: cleared %s, last down %d" % [label, _when("yard.ambush", "clear"), last[0]])
	_check(opened[0] == last[0] + 1 and _when("yard.gate-opens") == [last[0] + 1],
			"%s: open at %d, event %s, last down %d" % [label, opened[0], _when("yard.gate-opens"), last[0]])

# From the west door of the nest to the boss and its second half. With `whole` to the end.
func _nest(whole: bool, label: String) -> void:
	await _wait(func(): return stage.door_phase == Door2D.NONE and stage.player.is_on_floor(), label + ": no control")
	_check(_here() == "nest" and stage.run.tick <= 1 and stage.run.boss_up() == null and _arrivals().is_empty(),
			"%s: nest %s %d %s" % [label, _here(), stage.run.tick, _arrivals()])
	_check(stage._tips() == ["打倒首领就通关"], "%s: hint %s" % [label, stage._tips()])
	await _hold("move_right", func(): return not _when("nest.fight", "start").is_empty(), label + ": the nest")
	var start: int = stage.run.tick
	await _wait(func(): return stage.boss != null, label + ": no boss")
	_check(_arrivals() == [["nest.bat", start + WARNING]] and stage.boss.hp == Hellbat.MAX_HP and stage.boss.phase == 1,
			"%s: boss %s, start %d" % [label, _arrivals(), start])
	_shield()
	await _ticks(10)
	var boss: Node = stage.boss
	boss.take_damage(Hellbat.MAX_HP / 2, stage.player.position, "test")
	var hit: int = stage.run.tick
	await _tick()
	_check(boss.phase == 2 and _when("nest.rage") == [hit + 1] and not stage.clear,
			"%s: phase %d, rage %s after %d" % [label, boss.phase, _when("nest.rage"), hit])
	if not whole: return
	await _ticks(20)
	boss.take_damage(Hellbat.MAX_HP, stage.player.position, "test")
	hit = stage.run.tick
	_check(not stage.clear, label + ": clear before the room knows")
	await _tick()
	_check(stage.clear and stage.ended_by == "nest.end" and _when("nest.end") == [hit + 1] and _when("nest.fight", "clear") == [hit + 1],
			"%s: clear %s by '%s', %s after %d" % [label, stage.clear, stage.ended_by, _when("nest.end"), hit])

func _sample_play() -> void:
	if not await _open(sample): return
	_check(_here() == "yard" and stage.passage.locked and get_nodes_in_group("enemy").is_empty(), "sample: entry in %s" % _here())
	await _ambush(true, "sample")
	await _leave_to("nest", "sample: the gate")
	await _nest(true, "sample")

# As it was entered: nothing began, nobody there.
func _fresh(groups: Array, label: String) -> void:
	_check(stage.run.tick <= 2 and stage.run.log.is_empty() and get_nodes_in_group("enemy").is_empty() and stage.run.boss_up() == null
			and stage.boss == null and groups.all(func(id): return _now(id) == WAITS),
			"%s: tick %d, log %s, %d enemies" % [label, stage.run.tick, stage.run.log, get_nodes_in_group("enemy").size()])

func _sample_deaths() -> void:
	if not await _open(sample): return
	await _ambush(false, "before the death")
	await _die("in the yard")
	_fresh(["yard.ambush"], "after the death in the yard")
	_check(stage.retries == 1 and stage.passage.locked and stage.route.ways(stage.zone)[0].gate == "shut", "the gate after a death")
	await _ambush(true, "after the death")
	await _leave_to("nest", "after the death: the gate")
	await _nest(false, "before the second death")
	await _die("in the nest")
	_fresh(["nest.fight"], "after the death in the nest")
	_check(_here() == "nest" and stage.retries == 2 and not stage.clear, "death in the nest: %s %d" % [_here(), stage.retries])
	await _nest(true, "after the second death")

# --- 2. area trigger ------------------------------------------------------------

func _overlaps(area: Rect2) -> bool:
	return area.intersects(Rect2(stage.player.position - BODY / 2, BODY))

func _area() -> void:
	var path := _one("area", [_group("a", "g", 120), _foe("a", "one", 220, "g")])
	var area := Rect2(120, 48, 32, 96)
	if not await _open(path): return
	await _ticks(10)
	Input.action_press("move_right")
	var first := -1
	for i in 100:
		if first < 0 and _overlaps(area): first = stage.run.tick
		if first >= 0: break
		_check(_when("a.g", "start").is_empty(), "began before the body was in the area, tick %d" % stage.run.tick)
		await _tick()
	_check(first > 0 and _when("a.g", "start").is_empty(), "no overlap yet seen by the room: %d" % first)
	await _tick()
	_check(_when("a.g", "start") == [first + 1], "body in at %d, began %s" % [first, _when("a.g", "start")])
	# Out on the other side, back and through again.
	await _walk(180)
	await _walk(60)
	await _walk(180)
	_check(_when("a.g", "start").size() == 1 and _when("a.g", "wave").size() == 1 and _arrivals().size() == 1,
			"walked through again: %s %s" % [_when("a.g", "start"), _arrivals()])
	_shield()
	_down()
	await _ticks(2)
	await _walk(60)
	await _walk(160)
	_check(_when("a.g", "start").size() == 1 and _now("a.g") == CLEARED, "again after clearing: %s" % [_when("a.g", "start")])
	# The edge of the body on the edge of the area, from either side.
	for side: int in [-1, 1]:
		if not await _open(path): return
		await _ticks(10)
		var at := area.position.x - BODY.x / 2 if side < 0 else area.end.x + BODY.x / 2
		stage.player.position.x = at
		await _ticks(5)
		_check(stage.player.position.x == at and _when("a.g", "start").is_empty(), "touching at %s: %s, %s" %
				[at, stage.player.position.x, _when("a.g", "start")])
		stage.player.position.x = at - side * 0.5
		var before: int = stage.run.tick
		await _tick()
		_check(_when("a.g", "start") == [before + 1], "half a pixel in at %s: %s after %d" % [at, _when("a.g", "start"), before])

# --- 3. trigger room ------------------------------------------------------------

func _room_trigger() -> void:
	var path := _write("room", _level([_room("a", [_spawn("a", "start", 40), _exit("a", "on", "hall", 120, "b.start")]),
			_room("b", [_spawn("b", "start", 40), _group("b", "g", 200, "room"), _foe("b", "1", 120, "g"), _foe("b", "2", 160, "g"),
			_foe("b", "3", 190, "g"), _foe("b", "4", 220, "g", 2)])], "room"))
	if not await _open(path): return
	await _leave_to("b", "into the room group")
	_shield()
	var tick: int = stage.run.tick
	_check(tick == 0 or tick <= 2, "tick after the door: %d" % tick)
	_check(_arrivals() == [["b.1", 0], ["b.2", 0]] and _living().size() == 2,
			"there on entry: %s, %d living" % [_arrivals(), _living().size()])
	# The third of the wave waits for a place and comes with a mark, as the second wave.
	await _ticks(5)
	_down(["b.1"])
	var down: int = stage.run.tick
	await _tick()
	_check(stage.run.coming().map(func(i): return [i[0].id, i[1]]) == [["b.3", WARNING]], "third: %s" % [stage.run.coming()])
	await _ticks(WARNING)
	_check(_arrivals().slice(2) == [["b.3", down + 1 + WARNING]], "third arrives %s, down %d" % [_arrivals(), down])
	_down()
	down = stage.run.tick
	await _wait(func(): return _arrivals().size() == 4, "second wave")
	_check(_arrivals()[3] == ["b.4", down + 1 + 45 + WARNING], "second wave arrives %s, down %d" % [_arrivals()[3], down])
	# A retry: the first wave is there again at once.
	await _retry("room group")
	_check(_arrivals() == [["b.1", 0], ["b.2", 0]], "after the retry: %s" % [_arrivals()])

# --- 4. waves, gap and limit ----------------------------------------------------

func _waves() -> void:
	for gap: int in [0, 45]:
		# Waves 2, 5 and 9, in the file in another order.
		var path := _one("waves", [_group("a", "g", 80, "area", gap), _foe("a", "nine", 230, "g", 9), _foe("a", "d", 200, "g", 5),
				_foe("a", "c", 180, "g", 2), _foe("a", "b", 150, "g", 2)])
		if not await _open(path): return
		_shield()
		await _walk(90)
		var start: int = _when("a.g", "start")[0]
		var waves := [["a.b", "a.c"], ["a.d"], ["a.nine"]]
		var called := start
		var want := []
		for i in waves.size():
			await _wait(func(): return _living().size() == waves[i].size(), "gap %d, wave %d" % [gap, i])
			for id: String in waves[i]: want.append([id, called + WARNING])
			_check(_arrivals() == want and _ids(_living()) == waves[i], "gap %d: arrivals %s, not %s" % [gap, _arrivals(), want])
			_check(stage.run.fight() == {"wave": i + 1, "of": 3}, "gap %d: %s" % [gap, stage.run.fight()])
			await _ticks(5)
			_check(_when("a.g", "wave").size() == i + 1 and _now("a.g") == FIGHTS, "gap %d: next wave early" % gap)
			_down()
			var down: int = stage.run.tick
			await _tick()
			called = down + 1 + gap
			if i + 1 == waves.size():
				_check(_when("a.g", "clear") == [down + 1], "gap %d: cleared %s, down %d" % [gap, _when("a.g", "clear"), down])
				break
			if gap: await _ticks(gap - 1)
			_check(_when("a.g", "wave").size() == i + 1 + int(gap == 0), "gap %d: before its time %s" % [gap, _when("a.g", "wave")])
			if gap: await _tick()
			_check(_when("a.g", "wave").size() == i + 2 and _when("a.g", "wave")[-1] == called,
					"gap %d: waves %s, down %d" % [gap, _when("a.g", "wave"), down])
		var numbers: Array = stage.run.log.filter(func(e): return e.get("does") == "wave").map(func(e): return e.wave)
		_check(numbers == [2, 5, 9], "numbers %s" % [numbers])

func _limit() -> void:
	if not await _open(_one("limit", [_group("a", "g", 80, "area", 45, 1), _foe("a", "c", 220, "g"), _foe("a", "a", 180, "g"),
			_foe("a", "b", 200, "g")])): return
	_shield()
	await _walk(90)
	var called: int = _when("a.g", "start")[0]
	var want := []
	var most := 0
	for id: String in ["a.a", "a.b", "a.c"]:
		for i in 60:
			most = maxi(most, _living().size() + stage.run.coming().size())
			if not _living().is_empty(): break
			await _tick()
		want.append([id, called + WARNING])
		_check(_arrivals() == want, "limit 1: %s, not %s" % [_arrivals(), want])
		await _ticks(10)
		_check(_living().size() == 1 and stage.run.coming().is_empty(), "limit 1: %d there" % _living().size())
		_down()
		called = stage.run.tick + 1
		await _tick()
		_check(stage.run.coming().size() == int(id != "a.c"), "limit 1: next not called at once after %s" % id)
	_check(most == 1 and _when("a.g", "clear") == [called], "limit 1: most %d, cleared %s" % [most, _when("a.g", "clear")])

# The first shot counts from the arrival, for one that comes and one there on entry.
func _cooldown() -> void:
	for trigger: String in ["area", "room"]:
		var foe := _foe("a", "one", 150, "g", 1, 50)
		foe.properties.patrol = 60
		if not await _open(_one("cooldown", [_group("a", "g", 60, trigger), foe])): return
		_shield()
		await _walk(70)
		var arrived := 0
		if trigger == "area":
			await _wait(func(): return not _living().is_empty(), "cooldown: arrival")
			arrived = stage.run.tick
		var guard: Node = _living()[0]
		await _wait(func(): return guard.state == &"fire", "cooldown: no shot")
		_check(stage.run.tick == arrived + 50, "%s group: fires at %d, arrived at %d, cooldown 50" % [trigger, stage.run.tick, arrived])

# --- 5. only this group opens the door ------------------------------------------

func _only_this_group() -> void:
	if not await _open(_one("only", [_group("a", "g", 80), _foe("a", "one", 120, "g"), _group("a", "other", 80), _foe("a", "two", 150, "other"),
			_foe("a", "loose", 16), _exit("a", "exit", "shutter", 202, "", "shut"), _event("a", "open", "clear", "g", "open", "exit")])): return
	_shield()
	await _walk(90)
	await _ticks(WARNING + 2)
	_down(["a.loose", "a.two"])
	await _ticks(60)
	_check(_now("a.other") == CLEARED and _now("a.g") == FIGHTS and stage.passage.locked and _done().is_empty(),
			"others beaten: %s, locked %s" % [_done(), stage.passage.locked])
	_check(not await _try_exit(), "left with the group alive")
	_down(["a.one"])
	await _tick()
	_check(not stage.passage.locked and _done() == [["open", stage.run.tick, false]], "open: %s at %d" % [_done(), stage.run.tick])
	_check(await _try_exit(), "the door did not take the player")

func _shut_and_open() -> void:
	for style: String in ["hall", "shutter"]:
		var x := 202 if style == "shutter" else 200
		var path := _write("shut", _level([_room("a", [_spawn("a", "start", 90), _group("a", "g", 16), _foe("a", "one", 120, "g"),
				_exit("a", "on", style, x, "b.start"), _event("a", "1", "start", "g", "shut", "on"), _event("a", "2", "clear", "g", "open", "on")]),
				_room("b", [_spawn("b", "start", 40), _exit("b", "exit", "hall", 200)])], "shut"))
		if not await _open(path): return
		_check(not stage.passage.locked and await _try_exit(), style + ": shut before the fight")
		if not await _open(path): return
		_shield()
		await _walk(40)
		await _tick()
		var start: int = _when("a.g", "start")[0]
		_check(stage.passage.locked and _when("a.1") == [start], "%s: not shut on the tick of the start" % style)
		await _ticks(WARNING)
		_check(not await _try_exit() and stage.passage.locked and stage.door_phase == Door2D.NONE,
				"%s: walked through during the fight" % style)
		_down()
		await _tick()
		_check(not stage.passage.locked, "%s: not open after the fight" % style)
		await _walk(150)
		_check(await _try_exit(), "%s: the exit does not take the player after the fight" % style)

# --- 6. the lock that waits for all guards --------------------------------------

func _lock() -> void:
	# Two waves, then a group that the first one starts, one by area not touched, one that nothing starts.
	var path := _one("lock", [_group("a", "g", 60, "area", 60), _foe("a", "one", 130, "g"), _foe("a", "two", 140, "g", 2),
			_group("a", "h", 60, "event"), _foe("a", "three", 150, "h"), _group("a", "k", 150), _foe("a", "four", 16, "k"),
			_group("a", "never", 60, "event"), _foe("a", "five", 170, "never"), _exit("a", "exit", "lock", 202),
			_event("a", "1", "clear", "g", "start", "h", 50, 50)])
	if not await _open(path): return
	_shield()
	_check(stage.passage.locked and _living().is_empty(), "lock: open before anything began")
	await _walk(70)
	var open := []
	for step: Array in [["a.one"], ["a.two"], ["a.three"]]:
		for i in 200:
			if not stage.passage.locked: open.append(stage.run.tick)
			if not _living().is_empty(): break
			await _tick()
		_down(step)
		await _tick()
	_check(open.is_empty() and stage.passage.locked, "lock: open in a pause or a warning: %s" % [open.slice(0, 3)])
	await _ticks(100)
	_check(stage.passage.locked and _living().is_empty() and _now("a.k") == WAITS, "lock: open while a group can still begin")
	await _walk(160)
	await _wait(func(): return not _living().is_empty(), "lock: the last group")
	_check(stage.passage.locked, "lock: open with the last guard there")
	_down()
	await _tick()
	var clear: int = stage.run.tick
	_check(_when("a.k", "clear") == [clear] and _now("a.never") == WAITS, "lock: last clear %s" % [_when("a.k", "clear")])
	# A lock waits until the last one has burst, as in the factory.
	var opened: int = stage.run.tick if not stage.passage.locked else -1
	for i in 60:
		if opened >= 0: break
		await _tick()
		if not stage.passage.locked: opened = stage.run.tick
	_check(opened == clear + 18, "lock: cleared at tick %d, open at tick %d" % [clear, opened])
	_check(await _try_exit(), "lock: the door does not take the player")
	# A delayed start of a cleared group keeps it shut as well.
	if not await _open(_one("lock-delay", [_group("a", "g", 60), _foe("a", "one", 130, "g"), _exit("a", "exit", "lock", 202),
			_event("a", "1", "clear", "g", "start", "g", 50, 90)])): return
	_shield()
	await _walk(70)
	await _ticks(WARNING)
	_down()
	await _ticks(80)
	_check(stage.passage.locked and _living().is_empty() and _now("a.g") == CLEARED, "lock: open before a delayed start")
	await _ticks(50)
	_check(stage.passage.locked and _living().size() == 1, "lock: the group did not come again")
	_down()
	await _ticks(40)
	_check(not stage.passage.locked, "lock: shut after the second time")
	# An open event ends the waiting, a loose boss is waited for.
	if not await _open(_one("lock-open", [_foe("a", "loose", 16), _group("a", "g", 60), _foe("a", "one", 130, "g"),
			_exit("a", "exit", "lock", 202), _event("a", "1", "start", "g", "open", "exit")])): return
	_shield()
	_check(stage.passage.locked, "lock with a loose guard")
	await _walk(70)
	await _tick()
	_check(not stage.passage.locked and _living().size() == 1 and await _try_exit(), "lock: opened by an event with guards there")
	if not await _open(_one("lock-boss", [_bat("a", "bat", 180), _exit("a", "exit", "lock", 202)])): return
	_shield()
	_check(stage.boss != null and _arrivals() == [["a.bat", 0]] and stage.passage.locked, "loose boss: %s" % [_arrivals()])
	stage.boss.take_damage(Hellbat.MAX_HP, Vector2.ZERO, "test")
	await _tick()
	_check(not stage.passage.locked and not stage.clear, "boss beaten: locked %s, clear %s" % [stage.passage.locked, stage.clear])

# A group of `keep` of an earlier visit: what it led to is made up for, so a group
# that its start begins comes on the first tick and the lock can open.
func _lock_with_keep() -> void:
	if not await _open(_one("lock-keep", [_group("a", "g", 60, "area", 45, 2, "keep"), _foe("a", "one", 130, "g"),
			_group("a", "h", 60, "event"), _foe("a", "two", 150, "h"), _exit("a", "exit", "lock", 202),
			_event("a", "1", "start", "g", "start", "h")])): return
	_shield()
	await _walk(70)
	await _ticks(WARNING + 2)
	_down(["a.one"])
	await _ticks(2)
	_check(_now("a.g") == CLEARED and stage.kept.has("a.g") and stage.passage.locked, "keep: first group kept")
	# The player dies with the second group still there.
	await _die("lock with keep")
	_shield()
	await _ticks(2)
	_check(_now("a.h") == FIGHTS and _when("a.h", "start") == [1] and stage.passage.locked,
			"after the death: h is %d, began %s" % [_now("a.h"), _when("a.h", "start")])
	await _ticks(WARNING + 2)
	_check(_ids(_living()) == ["a.two"], "after the death: %s" % [_ids(_living())])
	_down()
	await _ticks(40)
	_check(not stage.passage.locked, "lock shut after the last group: %d %d" % [_now("a.g"), _now("a.h")])

# All that kept groups led to happens with the first tick: in the order in which they
# were cleared, of each the start, the boss and the clear, without delay.
func _catch_up() -> void:
	if not await _open(_one("catch-up", [_group("a", "z", 60, "area", 45, 2, "keep"), _bat("a", "bat", 180, "z"),
			_group("a", "b", 100, "area", 45, 2, "keep"), _foe("a", "one", 130, "b"), _group("a", "r", 60, "event"),
			_foe("a", "two", 150, "r"), _exit("a", "exit", "hall", 214, "", "shut"),
			_event("a", "1", "clear", "b", "open", "exit", 50, 30), _event("a", "2", "start", "b", "shut", "exit", 50, 30),
			_event("a", "3", "clear", "z", "shut", "exit", 50, 30), _event("a", "4", "hp", "bat", "open", "exit", 0, 30),
			_event("a", "5", "hp", "bat", "phase", "bat", 50, 30), _event("a", "6", "start", "z", "open", "exit", 50, 30),
			_event("a", "7", "clear", "z", "start", "r", 50, 200), _event("a", "8", "clear", "r", "start", "b")], 320)): return
	var boss := await _meet_boss()
	await _hit_boss(boss, Hellbat.MAX_HP)
	_check(stage.kept.keys() == ["a.z"], "kept on the tick of the clear: %s" % [stage.kept.keys()])
	await _walk(110)
	await _ticks(WARNING + 2)
	_down(["a.one"])
	await _tick()
	_check(stage.kept.keys() == ["a.z", "a.b"], "order of the clears: %s" % [stage.kept.keys()])
	await _retry("catch up")
	_check(stage.run.log.all(func(e): return e.type == "group") and stage.run.boss_up() == null, "before the first tick: %s" % [stage.run.log])
	await _tick()
	_check(_done() == ["6", "5", "4", "3", "7", "2", "1"].map(func(id): return [id, 1, id == "5"]),
			"made up for: %s" % [_done()])
	_check(not stage.passage.locked and stage.boss == null and _now("a.r") == FIGHTS, "after: locked %s, r %d" % [stage.passage.locked, _now("a.r")])
	await _ticks(60)
	_check(_done().size() == 7, "made up for only once: %s" % [_done()])
	_down()
	await _ticks(2)
	var last: Array = _done()[-1]
	_check(_done().size() == 8 and last[0] == "8" and last[2] and _living().is_empty() and _now("a.b") == CLEARED,
			"a kept group of an earlier visit is not started again: %s" % [_done().slice(7)])

# In the same visit an event may start a kept group again, also a while after it was cleared.
func _keep_same_visit() -> void:
	for delay: int in [0, 30]:
		if not await _open(_one("keep-again", [_group("a", "k", 60, "area", 45, 2, "keep"), _foe("a", "one", 130, "k"),
				_event("a", "1", "clear", "k", "start", "k", 50, delay)])): return
		_shield()
		await _walk(70)
		await _ticks(WARNING + 2)
		_down()
		await _ticks(delay + WARNING + 5)
		_check(_when("a.k", "start").size() == 2 and _ids(_living()) == ["a.one"] and _done().map(func(e): return e[2]) == [false],
				"keep again after %d: %s %s" % [delay, _when("a.k", "start"), _done()])

# --- 7. events ------------------------------------------------------------------

func _delays_and_times() -> void:
	if not await _open(_one("delay", [_group("a", "g", 60), _foe("a", "one", 130, "g"), _exit("a", "exit", "hall", 200, "", "shut"),
			_event("a", "late", "start", "g", "open", "exit", 50, 37), _event("a", "now", "start", "g", "shut", "exit"),
			_event("a", "once", "clear", "g", "shut", "exit", 50, 5),
			_event("a", "twice", "clear", "g", "shut", "exit", 50, 0, 2),
			_event("a", "zz", "clear", "g", "start", "g", 50, 0, 2)])): return
	_shield()
	await _walk(70)
	var start: int = _when("a.g", "start")[0]
	_check(_when("a.now") == [start], "delay 0: %s, start %d" % [_when("a.now"), start])
	await _wait(func(): return stage.run.tick == start + 36, "delay")
	_check(_when("a.late").is_empty() and stage.passage.locked, "delay 37: early %s" % [_when("a.late")])
	await _tick()
	_check(_when("a.late") == [start + 37] and not stage.passage.locked, "delay 37: %s, start %d" % [_when("a.late"), start])
	var clears := []
	for i in 3:
		await _wait(func(): return not _living().is_empty(), "times: round %d" % i)
		_down()
		clears.append(stage.run.tick + 1)
		await _ticks(8)
	_check(_when("a.g", "clear") == clears and _when("a.zz") == clears.slice(0, 2), "times 2: %s %s" % [_when("a.g", "clear"), _when("a.zz")])
	_check(_when("a.once") == [clears[0] + 5] and _when("a.twice") == clears.slice(0, 2),
			"times: once %s, twice %s, clears %s" % [_when("a.once"), _when("a.twice"), clears])
	_check(_when("a.late").size() == 1 and _when("a.now").size() == 1, "times 1: %s" % [_done()])

func _order_by_id() -> void:
	# Two pairs due on one tick, in the file the other way round. The later id wins.
	if not await _open(_one("order", [_group("a", "g", 60), _foe("a", "one", 130, "g"),
			_exit("a", "one-exit", "hall", 110, "", "shut"), _exit("a", "two-exit", "hall", 200),
			_event("a", "d", "start", "g", "shut", "one-exit", 50, 10), _event("a", "c", "start", "g", "open", "one-exit", 50, 10),
			_event("a", "b", "start", "g", "open", "two-exit", 50, 10), _event("a", "a", "start", "g", "shut", "two-exit", 50, 10)])): return
	_shield()
	await _walk(70)
	await _ticks(20)
	var due: int = _when("a.g", "start")[0] + 10
	_check(_done() == [["a", due, false], ["b", due, false], ["c", due, false], ["d", due, false]], "order: %s" % [_done()])
	_check(stage.route.ways(0).map(func(w): return w.gate) == ["shut", "open"], "gates %s" % [stage.route.ways(0).map(func(w): return w.gate)])
	# The one with the later id was queued a tick earlier: still by id.
	if not await _open(_one("order-queued", [_group("a", "g", 60), _foe("a", "one", 130, "g"), _group("a", "h", 60, "event"),
			_exit("a", "exit", "hall", 200), _event("a", "z", "start", "g", "shut", "exit", 50, 9),
			_event("a", "s", "start", "g", "start", "h"), _event("a", "b", "start", "h", "open", "exit", 50, 8)])): return
	_shield()
	await _walk(70)
	await _ticks(20)
	due = _when("a.g", "start")[0] + 9
	_check(_done().slice(1) == [["b", due, false], ["z", due, false]] and stage.passage.locked, "order of the queued: %s" % [_done()])

func _next_tick() -> void:
	if not await _open(_one("next", [_group("a", "g", 60), _foe("a", "one", 130, "g"), _group("a", "h", 60, "event"),
			_foe("a", "two", 150, "h"), _group("a", "empty", 60, "event"), _exit("a", "exit", "hall", 200, "", "shut"),
			_event("a", "1", "start", "h", "open", "exit"), _event("a", "2", "start", "g", "start", "h"),
			_event("a", "3", "start", "g", "start", "empty"), _event("a", "4", "clear", "empty", "shut", "exit")])): return
	_shield()
	await _walk(70)
	await _ticks(3)
	var start: int = _when("a.g", "start")[0]
	_check(_when("a.h", "start") == [start] and _when("a.1") == [start + 1], "what an action causes: %s %s, start %d" %
			[_when("a.h", "start"), _when("a.1"), start])
	_check(_when("a.empty", "clear") == [start + 1] and _when("a.4") == [start + 1], "empty group started: %s %s" %
			[_when("a.empty", "clear"), _when("a.4")])

# --- 8. rings -------------------------------------------------------------------

func _ring_level(name: String, back: int) -> String:
	return _one(name, [_group("a", "g", 60, "area", 0), _foe("a", "one", 130, "g"), _group("a", "h", 60, "event", 0),
			_foe("a", "two", 150, "h"), _exit("a", "exit", "lock", 202),
			_event("a", "1", "clear", "g", "start", "h", 50, 0, back), _event("a", "2", "clear", "h", "start", "g", 50, 0, 2)])

# Beats whoever comes until nobody does any more.
func _rounds(label: String) -> Array:
	_shield()
	await _walk(70)
	var order := []
	var idle := 0
	for i in 1200:
		if not _living().is_empty():
			order.append(String(_living()[0].get_meta(&"id")))
			_check(_living().size() == 1 and stage.passage.locked, "%s: %d living, locked %s" % [label, _living().size(), stage.passage.locked])
			_down()
		idle = idle + 1 if stage.run.coming().is_empty() and _living().is_empty() else 0
		if idle > 60: break
		await _tick()
	return order

func _ring() -> void:
	if not await _open(_ring_level("ring", 2)): return
	var order := await _rounds("ring")
	_check(order == ["a.one", "a.two", "a.one", "a.two", "a.one"], "ring of times 2: %s" % [order])
	_check(_when("a.g", "start").size() == 3 and _when("a.h", "start").size() == 2 and _when("a.g", "clear").size() == 3
			and _when("a.1").size() == 2 and _when("a.2").size() == 2 and not stage.passage.locked,
			"ring: %s, locked %s" % [_done(), stage.passage.locked])
	await _ticks(120)
	_check(_when("a.g", "start").size() == 3 and _living().is_empty(), "ring went on")

# The note of a ring says how often a group can come again.
func _loop_note() -> void:
	var path := _ring_level("ring-note", 1)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	for item: Dictionary in data.rooms[0].objects:
		if item.id == "a.2": item.properties.times = 99
	path = _write("ring-note", data)
	var built := Builder.open(path)
	if not _check(built.events != null, "ring note: %s" % [built.problems]): return
	var notes: Array = built.events.faults.filter(func(f): return f.why == "loop").map(func(f): return [f.objects[0], f.more])
	notes.sort()
	if not await _open(path): return
	var order := await _rounds("ring of 1 and 99")
	_check(order == ["a.one", "a.two", "a.one"], "ring of 1 and 99: %s" % [order])
	_check(notes == [["a.g", "由 a.2 再次开始，最多再来 1 次"]], "only g comes again, once, the notes say %s" % [notes])

func _empty_ring() -> void:
	if not await _open(_one("empty-ring", [_group("a", "e", 200, "room"), _exit("a", "exit", "lock", 202),
			_event("a", "1", "clear", "e", "start", "e", 50, 0, 99)])): return
	for i in 130:
		var before: int = _when("a.e", "start").size()
		await _tick()
		if _when("a.e", "start").size() - before > 1: _check(false, "empty ring: two rounds in tick %d" % stage.run.tick)
		if stage.run.tick == 50: _check(stage.passage.locked, "empty ring: lock open while it goes round")
	_check(_when("a.e", "start") == [0] + range(1, 100), "empty ring: starts %s" % [_when("a.e", "start").slice(-5)])
	_check(_when("a.e", "clear") == range(1, 101) and _when("a.1").size() == 99 and not stage.passage.locked,
			"empty ring: %d clears, %d events" % [_when("a.e", "clear").size(), _when("a.1").size()])

# --- 9. health of the boss ------------------------------------------------------

func _boss_level() -> String:
	return _one("boss", [_group("a", "g", 60), _bat("a", "bat", 180, "g"), _exit("a", "exit", "hall", 214, "", "shut"),
			_event("a", "1", "start", "g", "phase", "bat"), _event("a", "2", "hp", "bat", "phase", "bat", 50, 0, 5),
			_event("a", "3", "hp", "bat", "phase", "bat", 50, 0, 5), _event("a", "4", "hp", "bat", "open", "exit", 0, 0, 5),
			_event("a", "5", "hp", "bat", "phase", "bat", 0, 0, 5), _event("a", "6", "clear", "g", "start", "g")], 320)

func _meet_boss() -> Node:
	_shield()
	await _walk(70)
	await _wait(func(): return stage.boss != null, "no boss")
	return stage.boss

func _hit_boss(boss: Node, amount: int) -> int:
	await _ticks(10)  # past the flash of the last hit
	boss.take_damage(amount, Vector2.ZERO, "test")
	await _tick()
	return stage.run.tick

func _boss_health() -> void:
	if not await _open(_boss_level()): return
	var boss := await _meet_boss()
	var start: int = _when("a.g", "start")[0]
	_check(_done() == [["1", start, true]] and boss.phase == 1 and not boss.own_phases, "phase before the boss is there: %s" % [_done()])
	await _hit_boss(boss, Hellbat.MAX_HP / 2 - 1)
	_check(_done().size() == 1 and boss.phase == 1, "above half: %s" % [_done()])
	var at := await _hit_boss(boss, 1)
	_check(_done().slice(1) == [["2", at, false], ["3", at, true]] and boss.phase == 2, "at half: %s" % [_done()])
	await _hit_boss(boss, 2)
	_check(_done().size() == 3, "once per appearance: %s" % [_done()])
	at = await _hit_boss(boss, Hellbat.MAX_HP)
	_check(_done().slice(3) == [["4", at, false], ["5", at, true], ["6", at, false]] and not stage.passage.locked and not stage.clear,
			"beaten: %s" % [_done()])
	await _wait(func(): return stage.boss != null, "no second boss")
	var second: Node = stage.boss
	_check(second.hp == Hellbat.MAX_HP and second.phase == 1 and _done().size() == 6, "second appearance: %d %d %s" % [second.hp, second.phase, _done()])
	at = await _hit_boss(second, Hellbat.MAX_HP / 2)
	_check(_done().slice(6) == [["2", at, false], ["3", at, true]] and second.phase == 2, "half of the second: %s" % [_done().slice(6)])
	# One hit passes both limits.
	if not await _open(_boss_level()): return
	boss = await _meet_boss()
	at = await _hit_boss(boss, Hellbat.MAX_HP)
	_check(_done().slice(1) == [["2", at, true], ["3", at, true], ["4", at, false], ["5", at, true], ["6", at, false]],
			"one big hit: %s" % [_done()])

# Tick of the boss on which shots appear, in its first round.
func _shot_ticks(boss: Node) -> Array:
	var seen := {}
	var found := []
	for i in 160:
		if boss.tick >= Hellbat.DASH_WARNING: break
		await _tick()
		for shot in get_nodes_in_group("scrap_projectile"):
			if seen.has(shot.get_instance_id()): continue
			seen[shot.get_instance_id()] = true
			if not boss.tick in found: found.append(boss.tick)
	return found

func _volleys() -> void:
	_check(Hellbat.SECOND_SHOT - Hellbat.SECOND_LOCK == 18, "second volley 18 ticks after its lock")
	for case: Array in [[false, 26, [Hellbat.FIRST_SHOT]], [true, 0, [Hellbat.FIRST_SHOT, Hellbat.SECOND_LOCK + 18]]]:
		var objects := [_bat("a", "bat", 180), _group("a", "g", 60, "room")]
		if case[0]: objects.append(_event("a", "1", "start", "g", "phase", "bat"))
		if not await _open(_one("volley", objects, 320)): return
		_shield()
		var boss: Node = stage.boss
		boss.take_damage(case[1], Vector2.ZERO, "test")
		var shots := await _shot_ticks(boss)
		_check(shots == case[2] and boss.phase == (2 if case[0] else 1), "phase %d, hp %d: volleys at %s" % [boss.phase, boss.hp, shots])

func _factory_boss() -> void:
	for case: Array in [[0, [Hellbat.FIRST_SHOT]], [Hellbat.MAX_HP / 2, [Hellbat.FIRST_SHOT, Hellbat.SECOND_SHOT]]]:
		_release()
		await physics_frame
		if current_scene: current_scene.free()
		var lab: Node = load("res://scenes/repair_lab.tscn").instantiate()
		lab.route = Route.new(Factory.SPECS.filter(func(spec): return spec.has("boss")))
		root.add_child(lab)
		current_scene = lab
		lab.player.invulnerable_ticks = NEVER
		var boss: Node = lab.boss
		if not _check(boss != null and boss.own_phases, "factory boss"): return
		boss.take_damage(case[0], Vector2.ZERO, "test")
		var seen := {}
		var found := []
		for i in 160:
			if boss.tick >= Hellbat.DASH_WARNING: break
			await physics_frame
			for shot in get_nodes_in_group("scrap_projectile"):
				if seen.has(shot.get_instance_id()): continue
				seen[shot.get_instance_id()] = true
				if not boss.tick in found: found.append(boss.tick)
		trace = posmod(trace * 131 + hash(found), 1000000007)
		_check(found == case[1], "factory boss at hp %d: volleys at %s" % [boss.hp, found])

# --- 10. retry, leaving and keep ------------------------------------------------

func _again_level() -> String:
	return _write("again", _level([_room("a", [_spawn("a", "start", 40), _spawn("a", "back", 40),
			_group("a", "k", 60, "area", 45, 2, "keep"), _foe("a", "one", 150, "k"),
			_group("a", "r", 80), _foe("a", "two", 170, "r"),
			_group("a", "u", 100, "area", 45, 2, "keep"), _foe("a", "three", 190, "u"), _foe("a", "four", 200, "u", 2),
			_exit("a", "on", "hall", 214, "b.start", "shut"), _event("a", "open", "clear", "k", "open", "on")]),
			_room("b", [_spawn("b", "start", 40), _exit("b", "back", "hall", 200, "a.back")])], "again"))

# Touches the three groups and waits for their first guards.
func _touch_all(expected: Array, label: String) -> void:
	_shield()
	await _walk(110)
	await _ticks(WARNING + 2)
	_check(_ids(_living()) == expected, "%s: there are %s, not %s" % [label, _ids(_living()), expected])

# A kept and cleared group: over at once, its door open again.
func _kept_entry(label: String) -> void:
	await _tick()
	_check(_now("a.k") == CLEARED and not stage.passage.locked and _done().map(func(e): return e[0]) == ["open"],
			"%s: k is %d, door locked %s, %s" % [label, _now("a.k"), stage.passage.locked, _done()])
	_check(_living().is_empty() and _now("a.r") == WAITS and _now("a.u") == WAITS, "%s: %s" % [label, _ids(_living())])

func _retry_and_again() -> void:
	var path := _again_level()
	if not await _open(path): return
	var all := ["a.one", "a.three", "a.two"]
	await _touch_all(all, "first visit")
	# Beaten and then a death before the group counts: nothing is left of it.
	_down(["a.two"])
	await _ticks(2)
	for what: String in ["retry", "death"]:
		if what == "retry": await _retry(what)
		else: await _die(what)
		_fresh(["a.k", "a.r", "a.u"], what)
		_check(stage.passage.locked and stage.kept.is_empty(), "%s: door or memory %s" % [what, stage.kept])
		await _touch_all(all, "after " + what)
	# k is cleared, u is left between its waves.
	_down(["a.one", "a.two", "a.three"])
	await _ticks(3)
	_check(stage.kept.keys() == ["a.k"] and not stage.passage.locked, "kept: %s" % [stage.kept.keys()])
	await _leave_to("b", "out of a")
	await _leave_to("a", "back to a")
	await _retry("in a again")
	await _kept_entry("back and retried")
	await _touch_all(["a.three", "a.two"], "second visit")
	await _die("second visit")
	await _kept_entry("death after k")
	await _touch_all(["a.three", "a.two"], "after the second death")
	_down()
	await _wait(func(): return not _living().is_empty(), "wave of u")
	_down()
	await _ticks(3)
	await _leave_to("b", "out of a again")
	await _leave_to("a", "back once more")
	await _tick()
	_shield()
	await _walk(110)
	await _ticks(WARNING + 2)
	_check(_ids(_living()) == ["a.two"] and _now("a.k") == CLEARED and _now("a.u") == CLEARED and not stage.passage.locked,
			"third visit: %s" % [_ids(_living())])
	# A new start of the stage forgets all of it.
	stage.finish("test")
	var old: int = stage.get_instance_id()
	var key := InputEventAction.new()
	key.action = "reset_lab"
	key.pressed = true
	Input.parse_input_event(key)
	for i in 10:
		await physics_frame
		if current_scene and current_scene.get_instance_id() != old and current_scene.is_node_ready(): break
	key = key.duplicate()
	key.pressed = false
	Input.parse_input_event(key)
	if not _check(current_scene != null and current_scene.get_instance_id() != old, "no new start"): return
	stage = current_scene
	_check(_here() == "a" and stage.kept.is_empty() and stage.passage.locked, "new start: kept %s" % [stage.kept.keys()])
	await _touch_all(all, "new start")

# The door that a kept boss opened when it was beaten is open again.
func _keep_boss_door() -> void:
	if not await _open(_one("keep-boss", [_group("a", "g", 60, "area", 45, 2, "keep"), _bat("a", "bat", 180, "g"),
			_exit("a", "exit", "hall", 214, "", "shut"), _event("a", "1", "hp", "bat", "open", "exit", 0)], 320)): return
	var boss := await _meet_boss()
	await _hit_boss(boss, Hellbat.MAX_HP)
	_check(not stage.passage.locked and stage.kept.has("a.g"), "keep boss: not beaten")
	await _retry("keep boss")
	await _ticks(3)
	_check(_now("a.g") == CLEARED and not stage.passage.locked,
			"keep boss: the door opened at hp 0 is shut after a retry, state %d, locked %s" % [_now("a.g"), stage.passage.locked])

# --- 11. the old room ---------------------------------------------------------

func _old_room() -> void:
	for style: String in ["hall", "shutter"]:
		var x := 214 if style == "hall" else 202
		var path := _write("old", _level([_room("a", [_spawn("a", "start", 40), _spawn("a", "back", 40),
				_group("a", "g", 60, "area", 45, 2), _foe("a", "1", 130, "g"), _foe("a", "2", 140, "g"), _foe("a", "3", 150, "g"),
				_exit("a", "on", style, x, "b.start"), _exit("a", "other", "hall", 120, "", "shut"),
				_event("a", "late", "start", "g", "open", "other", 50, 200), _event("a", "won", "clear", "g", "finish", "")]),
				_room("b", [_spawn("b", "start", 40), _group("b", "g", 60), _foe("b", "1", 150, "g"),
				_exit("b", "back", "shutter" if style == "shutter" else "hall", 202, "a.back", "shut"),
				_event("b", "open", "clear", "g", "open", "back")])], "old"))
		if not await _open(path): return
		_shield()
		await _walk(70)
		await _ticks(WARNING + 2)
		_down(["a.1"])
		await _tick()
		_check(stage.run.coming().size() == 1 and _living().size() == 1, style + ": one there and one coming")
		# Leaves while the third is on its way.
		var old: Variant = stage.run
		await _leave_to("b", style + ": mid fight")
		_shield()
		_check(stage.run != old and get_nodes_in_group("enemy").is_empty() and stage.run.log.is_empty(),
				"%s: %d enemies of the old room in the new one" % [style, get_nodes_in_group("enemy").size()])
		await _walk(70)
		await _ticks(WARNING + 2)
		_check(_ids(get_nodes_in_group("enemy")) == ["b.1"], "%s: in b %s" % [style, _ids(get_nodes_in_group("enemy"))])
		_down()
		await _tick()
		_check(not stage.passage.locked and _done() == [["open", stage.run.tick, false]], "%s: b opens by its own group %s" % [style, _done()])
		await _ticks(200)
		_check(_done().size() == 1 and not stage.clear, "%s: events of the old room %s" % [style, _done()])
		await _leave_to("a", style + ": back")
		_shield()
		_check(get_nodes_in_group("enemy").is_empty() and stage.run.log.is_empty() and stage.route.ways(0)[1].gate == "shut",
				"%s: a again with %d enemies" % [style, get_nodes_in_group("enemy").size()])
		await _walk(70)
		await _ticks(WARNING + 2)
		_check(_ids(get_nodes_in_group("enemy")) == ["a.1", "a.2"] and stage.run.coming().is_empty(),
				"%s: a again: %s" % [style, _ids(get_nodes_in_group("enemy"))])

# --- 12. doors and deaths stop the room ------------------------------------------

func _standing_still() -> void:
	if not await _open(_write("still", _level([_room("a", [_spawn("a", "start", 40), _exit("a", "on", "shutter", 202, "b.start"),
			_group("a", "g", 60), _foe("a", "one", 130, "g"), _event("a", "late", "start", "g", "finish", "", 50, 500)]),
			_room("b", [_spawn("b", "start", 40), _group("b", "g", 16, "room"), _foe("b", "one", 180, "g", 1, 40),
			_exit("b", "exit", "hall", 214)])], "still"))): return
	_shield()
	var old: Variant = stage.run
	await _hold("move_right", func(): return stage.door_phase != Door2D.NONE, "to the door")
	var stopped: int = old.tick
	var seen := []
	var phases := {}
	var count := 0
	while stage.door_phase != Door2D.NONE and count < 600:
		phases[stage.door_phase] = true
		seen.append([old.tick, stage.run.tick if stage.run != old else 0])
		await _tick()
		count += 1
	_check(phases.has(Door2D.SCROLL) and phases.has(Door2D.CLOSE) and seen.all(func(s): return s == [stopped, 0]),
			"ticks while the door is crossed: %s of %d, %s" % [seen.slice(-3), stopped, phases.keys()])
	_check(stage.run != old and stage.run.tick == 0, "tick of the new room: %d" % stage.run.tick)
	await _tick()
	_check(stage.run.tick == 1, "the new room does not run: %d" % stage.run.tick)
	# Death during the delay of an event and a warning.
	if not await _open(_one("still-death", [_group("a", "g", 60), _foe("a", "one", 130, "g"), _exit("a", "exit", "hall", 200, "", "shut"),
			_event("a", "late", "start", "g", "open", "exit", 50, 20)])): return
	await _walk(70)
	await _ticks(5)
	stopped = stage.run.tick
	var coming: Array = stage.run.coming().map(func(i): return i[1])
	var world: int = stage.world.get_instance_id()
	stage.player.kill()
	var moved := []
	for i in 80:
		await _tick()
		if stage.world.get_instance_id() != world: break
		if stage.run.tick != stopped or stage.run.coming().map(func(c): return c[1]) != coming or not _living().is_empty() \
				or not _done().is_empty(): moved.append(stage.run.tick)
	_check(stage.world.get_instance_id() != world and moved.is_empty(), "ticks while dying: %s, stopped at %d" % [moved.slice(0, 3), stopped])
	_check(stage.run.tick <= 1 and _done().is_empty(), "after the death: %d %s" % [stage.run.tick, _done()])
