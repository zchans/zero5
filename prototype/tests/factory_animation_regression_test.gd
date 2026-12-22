extends SceneTree

# AN03: the factory loops (belts of zones 08 to 10, wheels of 08, vent of 13) must
# stay on the zone clock through replays, zone churn, real crossings, pauses and
# deaths, and entering a zone must not leave anything behind.
const Map := preload("res://scripts/runtime/factory_map.gd")
const Passage := preload("res://scripts/runtime/factory_passage.gd")
const Backdrop := preload("res://scripts/runtime/factory_backdrop.gd")
const Phase := preload("res://scripts/repair_lab.gd").Door2D
const ANIMATED := [7, 8, 9, 12]
const FEET := {7: Vector2(120, 320), 8: Vector2(640, 128), 9: Vector2(120, 225), 12: Vector2(150, 160)}
const KINDS := {7: Backdrop.Kind.WHEELS, 12: Backdrop.Kind.VENT}
var checks := 0
var failures := 0
var trace := 0
var stage: Node
var baseline := {}

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, details: String) -> void:
	checks += 1
	if ok: return
	failures += 1
	push_error("Animation " + details)

func _mix(value: int) -> void:
	trace = posmod(trace * 31 + value, 1000000007)

# Pure helpers. They know the formulas, not Belt or Backdrop, and take samples
# as arguments so the counter-examples can feed them bad ones.
static func _expected(zone: int, tick: int, speeds: Array) -> Array:
	var out := []
	for speed: int in speeds:
		out.append(roundi(tick * speed / 60.0))
	out.append((tick / 20) % 4 if zone == 7 else (tick / 4) % 8 if zone == 12 else 0)
	return out

static func _in_step(shown: Array, zone: int, tick: int, speeds: Array) -> bool:
	return shown == _expected(zone, tick, speeds)

static func _restarted(clock: int, waited: int) -> bool:
	return clock == waited

static func _released(refs: Array) -> bool:
	return refs.all(func(r: WeakRef): return r.get_ref() == null)

func _speeds() -> Array:
	var out := []
	for belt in stage.map.belts:
		out.append(36 if stage.map.grid[Vector2i(belt.rect.position / 16)] == Map.EAST else -36)
	return out

func _shown() -> Array:
	var out := []
	for belt in stage.map.belts: out.append(belt.travel)
	out.append(stage.backdrop.offset)
	return out

func _counts() -> Array[int]:
	var out: Array[int] = []
	for monitor in [Performance.OBJECT_NODE_COUNT, Performance.OBJECT_COUNT, Performance.OBJECT_ORPHAN_NODE_COUNT]:
		out.append(int(Performance.get_monitor(monitor)))
	return out

func _refs() -> Array:
	var out := [weakref(stage.world), weakref(stage.machinery), weakref(stage.backdrop)]
	for belt in stage.map.belts: out.append(weakref(belt))
	if stage.backdrop.canvas: out.append(weakref(stage.backdrop.canvas))
	return out

func _wait(frames: int) -> void:
	for i in frames: await physics_frame

func _freeze(player: bool) -> void:
	if player: stage.player.set_physics_process(false)
	for node in stage.world.get_children():
		if node.is_in_group("enemy"): node.set_physics_process(false)

# The zone's loops show exactly what its clock says, with the right backdrop.
func _fresh(zone: int, clock: int, label: String) -> void:
	_check(stage.zone == zone and _restarted(stage.belt_ticks, clock), "%s clock %d" % [label, stage.belt_ticks])
	_check(_in_step(_shown(), zone, stage.belt_ticks, _speeds()), "%s phase %s" % [label, _shown()])
	_check(stage.backdrop.kind == KINDS.get(zone, Backdrop.Kind.NONE), "%s backdrop kind" % label)
	_check(get_nodes_in_group("player").size() == 1, label + " player count")

func _replay() -> void:
	for zone in ANIMATED:
		stage._enter(zone)
		stage.player.position = FEET[zone] - Vector2(0, 15)
		_freeze(true)
		await _wait(2)
		var speeds := _speeds()
		var start: int = stage.belt_ticks
		_check(zone == 12 or stage.map.belts.any(func(b): return b.on_screen), "Z%02d belts out of view" % (zone + 1))
		_check(zone in [8, 9] or stage.backdrop.on_screen, "Z%02d backdrop out of view" % (zone + 1))
		for tick in range(1, 241):
			await physics_frame
			_check(stage.belt_ticks == start + tick, "Z%02d replay clock %d" % [zone + 1, stage.belt_ticks])
			var shown := _shown()
			_check(_in_step(shown, zone, stage.belt_ticks, speeds), "Z%02d replay F%d %s" % [zone + 1, tick, shown])
			for value: int in shown: _mix(value)
		# An idle hour later the loops still match the clock, with no drift.
		stage.belt_ticks = 216000
		for tick in range(1, 81):
			await physics_frame
			var shown := _shown()
			_check(stage.belt_ticks == 216000 + tick and _in_step(shown, zone, stage.belt_ticks, speeds), "Z%02d hour F%d %s" % [zone + 1, tick, shown])
			for value: int in shown: _mix(value)
		print("ANIMATION replay Z%02d belts=%d ticks=240 hour=80" % [zone + 1, speeds.size()])

# One entry into a zone: the old loops are gone, the new ones start from zero
# and the world holds exactly what it held on every earlier visit.
func _visit(zone: int, waits: int, round: int) -> void:
	var gone := _refs()
	stage._enter(zone)
	await _wait(waits)
	var label := "visit %d Z%02d" % [round, zone + 1]
	_check(_released(gone), label + " old loops alive")
	# The weakrefs are objects too, and they differ from zone to zone.
	gone.clear()
	_check(stage.old_world == null, label + " old world")
	_fresh(zone, waits, label)
	var now := _counts()
	if round == 1 and not baseline.has(zone): baseline[zone] = now
	elif round > 1: _check(now == baseline[zone], "%s counts %s expected %s" % [label, now, baseline[zone]])

func _visits() -> void:
	for round in 6:
		for zone in Map.ZONES.size():
			await _visit(zone, 2 + zone % 2, round)
			# Entering the same animated zone twice in a row.
			if zone in ANIMATED: await _visit(zone, 3, round)
		for zone in [7, 12, 8, 7]: await _visit(zone, 2, round)
	print("ANIMATION visits rounds=6 zones=15 baseline=%d" % baseline.size())

func _release_inputs() -> void:
	for action in ["move_right", "move_down", "move_up", "jump"]: Input.action_release(action)

func _crossing(z: int) -> void:
	stage._enter(z)
	await _wait(13)
	var old: Node2D = stage.world
	var gone := _refs()
	var door: Passage = stage.passage
	var goal: Vector2 = Map.ZONES[z][3]
	var label := "cross Z%02d>Z%02d" % [z + 1, z + 2]
	var is_door := Passage.is_door(door.outgoing)
	if is_door:
		stage.player.position = Vector2(door.touch_x() - 12, goal.y - 15)
		Input.action_press("move_right")
	elif z == 11:
		stage.player.position = Vector2(200, 97)
		Input.action_press("jump")
		Input.action_press("move_up")
	else:
		stage.player.position = goal - Vector2(0, 15)
		if z == 8: Input.action_press("move_down")
	var held := []
	var clock: int = stage.belt_ticks
	for i in 120:
		await physics_frame
		if stage.world != old: break
		if is_door and stage.door_phase == Phase.OPEN:
			# The touching tick counted; every tick after it must not.
			if held.is_empty(): held = _shown()
			else: _check(stage.belt_ticks == clock and _shown() == held, label + " moved while the door opened")
		else:
			_check(stage.belt_ticks == clock + 1, label + " clock skipped %d" % stage.belt_ticks)
		clock = stage.belt_ticks
	_release_inputs()
	_check(stage.zone == z + 1 and clock > 0, label + " did not advance")
	if stage.zone != z + 1: return
	# The old clock is dropped the moment the new map exists.
	_fresh(z + 1, 0, label + " arrival")
	_check(is_door == (stage.door_phase == Phase.SCROLL) and (stage.old_world == null) == not is_door, label + " arrival state")
	if is_door:
		var guard := 0
		while stage.door_phase != Phase.NONE and guard < 400:
			await physics_frame
			guard += 1
			_check(stage.belt_ticks == 0 and _in_step(_shown(), z + 1, 0, _speeds()), label + " moved during %d" % stage.door_phase)
			if guard != 5: continue
			# The pause menu can open while the camera crosses the seam.
			paused = true
			await physics_frame
			var held_door := [stage.door_phase, stage.door_tick, stage.belt_ticks, stage.player.position]
			await _wait(10)
			_check(stage.door_phase == Phase.SCROLL and held_door == [stage.door_phase, stage.door_tick, stage.belt_ticks, stage.player.position], label + " door moved while paused")
			paused = false
		_mix(guard)
		_check(stage.old_world == null and stage.door_phase == Phase.NONE, label + " door did not finish")
	# No jump when control returns: one step per tick from zero.
	for tick in range(1, 4):
		await physics_frame
		_fresh(z + 1, tick, "%s resumed %d" % [label, tick])
	await process_frame
	_check(_released(gone) and not is_instance_valid(old) and stage.old_world == null, label + " left the old world alive")
	gone.clear()
	# A crossing builds the same zone as a direct entry. The only difference
	# is its history, which no node count may show.
	# Both sides run long enough for the player's lazily made helpers to exist.
	await _wait(60)
	var crossed := _counts()
	stage._enter(z + 1)
	await _wait(63)
	_check(crossed == _counts(), "%s counts %s direct %s" % [label, crossed, _counts()])
	print("ANIMATION crossing Z%02d>Z%02d door=%s" % [z + 1, z + 2, is_door])

func _pauses() -> void:
	for zone in ANIMATED:
		stage._enter(zone)
		stage.player.position = FEET[zone] - Vector2(0, 15)
		_freeze(true)
		var canvases := [stage.machinery]
		if stage.backdrop.canvas and stage.backdrop.canvas != stage.machinery: canvases.append(stage.backdrop.canvas)
		var draws: Array[int] = [0, 0]
		for i in canvases.size():
			canvases[i].draw.connect(func(): draws[i] += 1)
		await _wait(37)
		_check(draws[0] + draws[1] > 0, "Z%02d no draws before the pause" % (zone + 1))
		paused = true
		# The redraw queued by the last tick lands within these frames.
		await _wait(2)
		var held := [stage.belt_ticks, _shown(), draws.duplicate()]
		await _wait(30)
		_check([stage.belt_ticks, _shown(), draws] == held, "Z%02d moved while paused" % (zone + 1))
		paused = false
		var speeds := _speeds()
		var last: int = stage.belt_ticks
		for i in 6:
			await physics_frame
			_check(stage.belt_ticks - last == 1, "Z%02d resume step %d" % [zone + 1, stage.belt_ticks - last])
			_check(_in_step(_shown(), zone, stage.belt_ticks, speeds), "Z%02d resume phase" % (zone + 1))
			last = stage.belt_ticks
		for value: int in _shown(): _mix(value)
		print("ANIMATION pause Z%02d draws=%s" % [zone + 1, draws])

# A real death, or the retry key, until the stage has built the next player.
func _respawn(manual: bool) -> void:
	var id: int = stage.player.get_instance_id()
	if manual:
		Input.action_press("reset_lab")
		await physics_frame
		Input.action_release("reset_lab")
	else:
		stage.player.kill()
	var guard := 0
	while stage.player.get_instance_id() == id and guard < 300:
		await physics_frame
		guard += 1

func _deaths() -> void:
	# The first death of a run makes one shared object that stays; later ones reuse it.
	stage._enter(0)
	await _wait(3)
	await _respawn(false)
	for zone in ANIMATED:
		stage._enter(zone)
		_freeze(false)
		await _wait(60)
		var base := _counts()
		for n in 4:
			await _wait(37 + n * 5)
			var gone := _refs()
			var retries: int = stage.retries
			await _respawn(n == 3)
			var label := "Z%02d %s %d" % [zone + 1, "death" if n < 3 else "retry", n]
			_check(stage.retries == retries + 1 and stage.belt_ticks == 0, "%s restart clock %d" % [label, stage.belt_ticks])
			_freeze(false)
			await _wait(3)
			_fresh(zone, 3, label)
			# Same age as the baseline: what the player makes lazily exists by now.
			await _wait(57)
			_check(_released(gone) and stage.old_world == null, label + " old loops alive")
			gone.clear()
			_check(_counts() == base, "%s counts %s expected %s" % [label, _counts(), base])
			# Retried rooms hold what a first visit held, whatever the retry count.
			_check(base[0] == baseline[zone][0] and base[2] == baseline[zone][2], "%s nodes %s differ from first visit %s" % [label, base, baseline[zone]])
		print("ANIMATION deaths Z%02d retries=%d" % [zone + 1, stage.retries])

# Bad samples and staged leaks. Only what the checks above would reject is listed.
func _counter_examples() -> void:
	var caught := {"phase_off_by_one": true}
	for sample in [[7, 20, [36, -36]], [12, 4, []]]:
		var zone: int = sample[0]
		var tick: int = sample[1]
		var speeds: Array = sample[2]
		_check(_in_step(_expected(zone, tick, speeds), zone, tick, speeds), "good sample rejected")
		if _in_step(_expected(zone, tick - 1, speeds), zone, tick, speeds): caught.phase_off_by_one = false
	_check(_restarted(3, 3), "fresh clock rejected")
	caught.clock_not_reset = not _restarted(50, 3)
	stage._enter(7)
	await _wait(3)
	var base := _counts()
	var leak := Node2D.new()
	stage.world.add_child(leak)
	caught.leaked_node = _counts() != base
	leak.free()
	var orphan := Node.new()
	caught.orphan_node = _counts() != base
	orphan.free()
	_check(_counts() == base, "counts did not return")
	var kept := Backdrop.new(Backdrop.Kind.WHEELS)
	var refs := [weakref(kept)]
	caught.leaked_backdrop = not _released(refs)
	kept = null
	_check(_released(refs), "freed backdrop reported alive")
	caught.live_world = not _released(_refs())
	for name: String in caught: _check(caught[name], "counter-example missed: " + name)
	print("ANIMATION counter-examples detected: " + ", ".join(caught.keys().filter(func(name): return caught[name])))

func _run() -> void:
	root.get_node("SessionService").save_path = "user://factory_animation_regression_test.json"
	if not Map.available():
		push_error("Restore factory assets before testing")
		quit(1)
		return
	change_scene_to_file("res://scenes/repair_lab.tscn")
	await scene_changed
	await physics_frame
	stage = current_scene
	await _replay()
	await _visits()
	for z in [6, 7, 8, 9, 11, 12]: await _crossing(z)
	await _pauses()
	await _deaths()
	await _counter_examples()
	stage.music.stop()
	stage.music.stream = null
	print("ANIMATION RESULT checks=%d failures=%d trace=%d" % [checks, failures, trace])
	quit(1 if failures else 0)
