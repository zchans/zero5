extends SceneTree

# ED13: end-to-end verification of ladders, one-way pads, bidirectional conveyors,
# moving platforms, hazards (water/damage/spikes/void + spike/pit cells), pickups,
# breakables, polarity switches/anchors, terminals, checkpoints, isolated checkpoint
# persistence, and zone-transition restoration via EXT01 StageRoute.
const Route := preload("res://scripts/runtime/stage_route.gd")
const Zone := preload("res://scripts/runtime/stage_zone.gd")
const Factory := preload("res://scripts/runtime/factory_zones.gd")
const LevelProps := preload("res://scripts/runtime/level_props.gd")
const T := preload("res://scripts/feel_tuning.gd")

var checks := 0
var failures := 0
var trace := 0
var stage: Node
var repo := ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
var temp_dir := OS.get_cache_dir().path_join("zero5-ed13-%d" % OS.get_process_id())
var exported_path := ""
var isolated_save := ""
var main_save_before_exists := false
var main_save_before_text := ""

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ED13 PROPS " + label)

func _record_trace() -> void:
	if not is_instance_valid(stage) or not is_instance_valid(stage.player):
		return
	var p: FeelPlayer = stage.player
	for v: int in [stage.zone, roundi(p.position.x), roundi(p.position.y), p.hp, stage.retries]:
		trace = posmod(trace * 131 + v, 1000000007)

func _tick() -> void:
	await physics_frame
	_record_trace()

func _ticks(count: int) -> void:
	for i in count:
		await _tick()

func _wait(done: Callable, label: String, limit := 240) -> bool:
	for i in limit:
		if done.call():
			return true
		await _tick()
	_check(false, "%s timed out at %s" % [label, stage.player.position if is_instance_valid(stage.player) else Vector2.ZERO])
	return false

func _hold(action: String, done: Callable, label: String, limit := 240) -> void:
	Input.action_press(action)
	await _wait(done, label, limit)
	Input.action_release(action)

func _place(x: float, feet_y: float) -> void:
	stage.player.position = Vector2(x, feet_y - 15.0)
	stage.player.velocity = Vector2.ZERO
	await _ticks(6)

func _feet_y() -> float:
	return stage.player.position.y + 15.0

func _standing() -> bool:
	return is_instance_valid(stage.player) and stage.player.is_on_floor() and stage.player.death_ticks == 0

func _export_sample() -> bool:
	DirAccess.make_dir_recursive_absolute(temp_dir)
	exported_path = temp_dir.path_join("props_lab.json")
	var out := []
	var code := OS.execute("python3", [
		repo.path_join("tools/level/export.py"),
		repo.path_join("levels/props_lab.tmj"),
		"-o", exported_path,
	], out, true)
	_check(code == 0 and FileAccess.file_exists(exported_path), "export props_lab.tmj failed: %s" % [out])
	return code == 0

func _open_exported() -> void:
	if is_instance_valid(stage):
		stage.free()
	var scene: Node = load("res://scenes/level.tscn").instantiate()
	scene.level_path = exported_path
	scene.props_runtime.save_path = isolated_save
	stage = scene
	root.add_child(stage)
	current_scene = stage

func _run() -> void:
	main_save_before_exists = FileAccess.file_exists("user://checkpoint.json")
	if main_save_before_exists:
		main_save_before_text = FileAccess.get_file_as_string("user://checkpoint.json")
	isolated_save = "user://level_props/ed13_test_%d.checkpoint.json" % OS.get_process_id()
	if FileAccess.file_exists(isolated_save):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(isolated_save))

	if _export_sample():
		await _test_ladders_and_pads()
		await _test_conveyors_and_drop_through()
		await _test_moving_platform_and_hazards()
		await _test_pickups_breakable_checkpoint_and_retry()
		await _test_polarity_and_terminal()
		await _test_zone_transition_exported()
		await _test_ext01_zone_restore()
		await _test_back_again()

	# Verify formal campaign save user://checkpoint.json was never created or modified.
	var main_after_exists := FileAccess.file_exists("user://checkpoint.json")
	_check(main_after_exists == main_save_before_exists, "main user://checkpoint.json existence changed")
	if main_save_before_exists and main_after_exists:
		_check(FileAccess.get_file_as_string("user://checkpoint.json") == main_save_before_text, "main user://checkpoint.json modified")

	if is_instance_valid(stage):
		stage.free()
	for path in [exported_path, exported_path.replace(".json", ".index.json"), ProjectSettings.globalize_path(isolated_save)]:
		if path and FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(temp_dir)

	print("ED13 PROPS RESULT checks=%d failures=%d trace=%d" % [checks, failures, trace])
	quit(1 if failures else 0)

# --- 1. Ladders (cell H + object ladder) and one-way pad drop-through ---------

func _test_ladders_and_pads() -> void:
	_open_exported()
	_check(stage.problems.is_empty(), "exported props_lab had problems: %s" % [stage.problems])
	await _wait(_standing, "initial stand")

	# Terrain ladder cell H at col 4 (center x=72), y=80..144.
	await _place(72, 144)
	await _hold("move_up", func(): return stage.player.ladder == null and absf(_feet_y() - 80.0) < 2.0, "climb terrain ladder H")
	await _ticks(8)
	_check(_standing() and absf(_feet_y() - 80.0) < 2.0, "stand on top of terrain ladder H: %s" % _feet_y())

	# Object ladder workshop.ladder-1 at x=280..296 (center 288), y=64..144 with top_step=true.
	await _place(288, 144)
	await _hold("move_up", func(): return stage.player.ladder == null and absf(_feet_y() - 64.0) < 2.0, "climb object ladder")
	await _ticks(8)
	_check(_standing() and absf(_feet_y() - 64.0) < 2.0, "stand on top_step of object ladder: %s" % _feet_y())

	# One-way pad at (160, 108, 48x6): stand on top then drop through with down+jump.
	await _place(184, 108)
	_check(_standing() and absf(_feet_y() - 108.0) < 1.5, "stand on pad: %s" % _feet_y())
	Input.action_press("move_down")
	Input.action_press("jump")
	await _ticks(4)
	Input.action_release("jump")
	Input.action_release("move_down")
	await _wait(func(): return _feet_y() > 130.0 and _standing(), "drop through pad to floor")
	_check(absf(_feet_y() - 144.0) < 1.5, "landed on floor after pad drop-through: %s" % _feet_y())

# --- 2. Bidirectional conveyors: visual direction/travel == physical velocity --

func _test_conveyors_and_drop_through() -> void:
	_open_exported()
	await _wait(_standing, "conveyor stage ready")

	# Terrain belts (< and >) in map.belts: ±36 px/s.
	_check(stage.map.belts.size() == 2, "expected 2 terrain belts, got %d" % stage.map.belts.size())
	# Object conveyors in props_runtime.belts: right 72 px/s, left -48 px/s.
	_check(stage.props_runtime.belts.size() == 2, "expected 2 custom conveyors, got %d" % stage.props_runtime.belts.size())

	var right_strip = null
	var left_strip = null
	for strip in stage.props_runtime.belts:
		if strip.id == "workshop.conv-right":
			right_strip = strip
		elif strip.id == "workshop.conv-left":
			left_strip = strip
	_check(right_strip != null and left_strip != null, "custom conveyor strips present")
	if right_strip == null or left_strip == null:
		return
	_check(right_strip.body.constant_linear_velocity.x == 72.0 and right_strip.direction == 1,
		"right conveyor vel/dir mismatch: %s / %d" % [right_strip.body.constant_linear_velocity.x, right_strip.direction])
	_check(left_strip.body.constant_linear_velocity.x == -48.0 and left_strip.direction == -1,
		"left conveyor vel/dir mismatch: %s / %d" % [left_strip.body.constant_linear_velocity.x, left_strip.direction])

	# Stand on right custom conveyor (x=104..168, top y=80, +72 px/s) for 30 physics ticks = +36 px.
	await _place(112, 80)
	_check(_standing() and absf(_feet_y() - 80.0) < 1.5, "stand on right conveyor: %s" % _feet_y())
	var x0: float = stage.player.position.x
	var travel0: int = right_strip.travel
	await _ticks(30)
	var dx_right: float = stage.player.position.x - x0
	var dtravel_right: int = right_strip.travel - travel0
	_check(dx_right > 32.0 and absf(dx_right - 36.0) <= 2.5, "right conveyor physical displacement expected ~36, got %.2f" % dx_right)
	_check(absf(float(dtravel_right) - 36.0) <= 1.0, "right conveyor visual travel expected ~36, got %d" % dtravel_right)

	# Drop through right one-way conveyor with down+jump (at x=120, clear of pad-1 at x=160).
	await _place(120, 80)
	Input.action_press("move_down")
	Input.action_press("jump")
	await _ticks(4)
	Input.action_release("jump")
	Input.action_release("move_down")
	await _wait(func(): return _feet_y() > 130.0 and _standing(), "drop through custom conveyor")
	_check(absf(_feet_y() - 144.0) < 1.5, "landed below conveyor: %s" % _feet_y())

	# Stand on left custom conveyor (x=184..248, top y=80, -48 px/s) for 30 ticks = -24 px.
	await _place(236, 80)
	_check(_standing() and absf(_feet_y() - 80.0) < 1.5, "stand on left conveyor: %s" % _feet_y())
	var xl0: float = stage.player.position.x
	var travell0: int = left_strip.travel
	await _ticks(30)
	var dx_left: float = stage.player.position.x - xl0
	var dtravel_left: int = left_strip.travel - travell0
	_check(dx_left < -20.0 and absf(dx_left + 24.0) <= 2.5, "left conveyor physical displacement expected ~-24, got %.2f" % dx_left)
	_check(absf(float(dtravel_left) + 24.0) <= 1.0, "left conveyor visual travel expected ~-24, got %d" % dtravel_left)

	# Terrain right belt (x=96..144, top y=144, +36 px/s) and left belt (x=144..192, -36 px/s).
	await _place(108, 144)
	var tx0: float = stage.player.position.x
	await _ticks(30)
	_check(absf((stage.player.position.x - tx0) - 18.0) <= 2.0, "terrain right belt carried %.2f" % (stage.player.position.x - tx0))
	await _place(180, 144)
	var txl0: float = stage.player.position.x
	await _ticks(30)
	_check(absf((stage.player.position.x - txl0) + 18.0) <= 2.0, "terrain left belt carried %.2f" % (stage.player.position.x - txl0))

# --- 3. Moving platform and hazards (water, damage, spikes, void, spike cell) -

func _test_moving_platform_and_hazards() -> void:
	_open_exported()
	await _wait(_standing, "moving platform stage ready")

	var plat: MovingPlatform = stage.props_runtime.nodes_by_id.get("workshop.plat-1")
	_check(plat != null and plat.travel == Vector2(48, 0) and plat.speed == 60.0, "moving platform configured")
	if plat != null:
		await _place(plat.position.x, plat.position.y - 4.0)
		var px0: float = stage.player.position.x
		await _ticks(24)
		_check(stage.player.position.x > px0 + 10.0, "moving platform carried player from %.1f to %.1f" % [px0, stage.player.position.x])

	# Water area at x=368..408, y=96..144.
	await _place(388, 144)
	await _ticks(4)
	_check(not stage.player.water_sources.is_empty(), "player entered water area")
	await _place(320, 144)
	await _ticks(4)
	_check(stage.player.water_sources.is_empty(), "player exited water area")

	# Continuous damage area at x=424..448, y=112..144, damage=3.
	var hp_before: int = stage.player.hp
	await _place(436, 144)
	_check(stage.player.hp == hp_before - 3 and stage.player.death_ticks == 0,
		"damage area expected hp=%d, got %d" % [hp_before - 3, stage.player.hp])

	# Spikes EnvironmentArea at x=464..488, y=128..144 respects invulnerability while active,
	# then deals lethal damage once invulnerability ends.
	_check(stage.player.invulnerable_ticks > 0, "invulnerability active after damage area")
	await _place(476, 144)
	_check(stage.player.death_ticks == 0, "spikes area must respect invulnerability")
	var old_world_id: int = stage.world.get_instance_id()
	await _wait(func(): return stage.player.death_ticks > 0, "spikes area lethal after invulnerability", 140)
	await _wait(func(): return stage.world.get_instance_id() != old_world_id and _standing(), "retry after spikes area")
	_check(stage.player.hp == T.MAX_HP and stage.player.position.distance_to(Vector2(32, 129)) < 2.0,
		"respawned at start after spikes area death")

	# Terrain spike cell ^ at col 14 (x=224..240, y=144..160) kills on foot contact.
	old_world_id = stage.world.get_instance_id()
	stage.player.position = Vector2(232, 129)
	stage.player.velocity = Vector2.ZERO
	await _wait(func(): return stage.player.death_ticks > 0, "terrain spike cell kills", 30)
	await _wait(func(): return stage.world.get_instance_id() != old_world_id and _standing(), "retry after terrain spike cell")

	# Void EnvironmentArea at x=500..516, y=128..144 kills immediately.
	old_world_id = stage.world.get_instance_id()
	stage.player.position = Vector2(508, 129)
	stage.player.velocity = Vector2.ZERO
	await _wait(func(): return stage.player.death_ticks > 0, "void area kills", 30)
	await _wait(func(): return stage.world.get_instance_id() != old_world_id and _standing(), "retry after void area")

# --- 4. Pickups, breakable crate, checkpoint, retry rollback & isolated save --

func _test_pickups_breakable_checkpoint_and_retry() -> void:
	_open_exported()
	await _wait(_standing, "pickup/checkpoint stage ready")
	var session := root.get_node("SessionService")
	var base_crystals: int = session.crystals

	# Phase A: collect pickups + break crate BEFORE touching checkpoint, then die -> everything rolls back.
	await _place(532, 144) # crystal-temp (+4, persist=false)
	await _place(552, 144) # crystal-keep (+5, persist=true)
	_check(session.crystals == base_crystals + 9, "crystals before death expected %d, got %d" % [base_crystals + 9, session.crystals])
	var crate: BreakableCrate = stage.props_runtime.nodes_by_id.get("workshop.crate-1")
	_check(crate != null, "crate exists before break")
	if crate != null:
		crate.take_damage(2, stage.player.position, "saber")
		await _ticks(4)
		_check(not is_instance_valid(crate), "crate destroyed and freed")

	var old_world_id: int = stage.world.get_instance_id()
	stage.player.kill()
	await _wait(func(): return stage.world.get_instance_id() != old_world_id and _standing(), "retry before checkpoint")
	_check(session.crystals == base_crystals, "pre-checkpoint retry rolled back crystals: %d vs %d" % [session.crystals, base_crystals])
	_check(stage.props_runtime.nodes_by_id.has("workshop.crystal-temp") and stage.props_runtime.nodes_by_id.has("workshop.crystal-keep"),
		"pickups restored after pre-checkpoint retry")
	_check(stage.props_runtime.nodes_by_id.has("workshop.crate-1"), "breakable crate restored after pre-checkpoint retry")

	# Phase B: collect both crystals + break crate -> activate checkpoint -> collect post-checkpoint crystal -> die!
	await _place(532, 144) # crystal-temp (+4, persist=false)
	await _place(552, 144) # crystal-keep (+5, persist=true)
	crate = stage.props_runtime.nodes_by_id.get("workshop.crate-1")
	if crate != null:
		crate.take_damage(2, stage.player.position, "saber")
		await _ticks(4)
	# Activate checkpoint at (624, 144).
	await _place(624, 144)
	_check(stage.props_runtime.active_checkpoint == "workshop.cp-1", "checkpoint activated")
	var saved_file: Dictionary = stage.props_runtime.read_isolated_save()
	_check(not saved_file.is_empty() and saved_file.get("checkpoint") == "workshop.cp-1" and int(saved_file.get("crystals", -1)) == base_crystals + 9,
		"isolated checkpoint save written: %s" % [saved_file])

	# Collect crystal-post (+3) AFTER checkpoint, then die.
	await _place(644, 144)
	_check(session.crystals == base_crystals + 12, "crystals after post-cp pickup: %d" % session.crystals)
	old_world_id = stage.world.get_instance_id()
	stage.player.kill()
	await _wait(func(): return stage.world.get_instance_id() != old_world_id and _standing(), "retry after checkpoint")

	# Respawned at checkpoint (624, 129); crystals restored to checkpoint snapshot (+9);
	# persist=true pickup & broken crate stay gone; persist=false pickups respawned; one-shot cp stays active.
	_check(stage.player.position.distance_to(Vector2(624, 129)) < 2.0, "respawned at checkpoint: %s" % stage.player.position)
	_check(session.crystals == base_crystals + 9, "post-cp retry restored saved crystals %d, got %d" % [base_crystals + 9, session.crystals])
	_check(not stage.props_runtime.nodes_by_id.has("workshop.crystal-keep"), "persist=true pickup stayed collected")
	_check(not stage.props_runtime.nodes_by_id.has("workshop.crate-1"), "broken crate stayed destroyed")
	_check(stage.props_runtime.nodes_by_id.has("workshop.crystal-temp"), "persist=false pickup respawned")
	_check(stage.props_runtime.nodes_by_id.has("workshop.crystal-post"), "post-cp pickup respawned")
	var cp_after: Checkpoint = stage.props_runtime.nodes_by_id.get("workshop.cp-1")
	_check(cp_after != null and cp_after.active, "one-shot checkpoint remains active after retry")

# --- 5. Polarity switch/anchor pairing and terminal dialog/teleport -----------

func _test_polarity_and_terminal() -> void:
	var sw: PolaritySwitch = stage.props_runtime.nodes_by_id.get("workshop.switch-1")
	var anchor: PolarityAnchor = stage.props_runtime.nodes_by_id.get("workshop.anchor-1")
	_check(sw != null and anchor != null, "switch and anchor built")
	if sw != null and anchor != null:
		_check(anchor.polarity == PolarityAnchor.POLARITY_RED, "anchor starts red")
		var red_x: float = anchor.position.x
		sw.take_damage(2, stage.player.position, "saber")
		await _wait(func(): return anchor.is_settled() and anchor.polarity == PolarityAnchor.POLARITY_BLUE, "anchor moves to blue target", 120)
		_check(anchor.position.x > red_x + 50.0, "anchor shifted from %.1f to %.1f" % [red_x, anchor.position.x])

	# Terminal at (686, 144), message has \n split into 2 lines, teleport=true to (32, 144).
	var term: InteractionTerminal = stage.props_runtime.nodes_by_id.get("workshop.term-1")
	_check(term != null and term.message == "第一行\n第二行", "terminal message unescaped: %s" % [term.message if term else null])
	if term != null:
		await _place(686, 144)
		term.activate()
		_check(paused and stage.player.interaction_locked, "terminal pauses game on activate")
		term._close(true)
		_check(not paused and not stage.player.interaction_locked, "terminal unpauses on close")
		_check(stage.player.position.distance_to(Vector2(32, 129)) < 2.0, "terminal teleported player to (32,129): %s" % stage.player.position)

# --- 6. Zone transition recovery in exported two-room level -------------------

func _test_zone_transition_exported() -> void:
	# Walk through workshop.exit (704, 144) into vault (zone 1).
	await _place(700, 144)
	await _hold("move_right", func(): return stage.zone == 1, "cross into vault")
	await _wait(_standing, "stand in vault")
	_check(stage.props_runtime.zone_id == "vault", "props_runtime switched to vault")
	_check(stage.props_runtime.active_checkpoint == "" and stage.props_runtime.respawn_override == null,
		"previous zone checkpoint cleared on zone transition")
	_check(stage.player.position.distance_to(Vector2(32, 129)) < 2.0, "arrived at vault spawn: %s" % stage.player.position)
	_check(not stage.props_runtime.nodes_by_id.has("workshop.cp-1") and stage.props_runtime.nodes_by_id.has("vault.cp-1"),
		"vault props replaced workshop props cleanly")

# --- 7. Zone transition recovery via EXT01 StageRoute test entry --------------

func _test_ext01_zone_restore() -> void:
	if is_instance_valid(stage):
		stage.free()
	var rows := range(10).map(func(y): return ("#" if y == 9 else ".").repeat(15))
	var custom_zone := {
		"id": "ed13-ext01", "name": "机关接入段", "cells": rows,
		"spawn": Vector2(32, 144), "exit": Vector2(216, 144), "exit_kind": Zone.Exit.HALL,
		"props": [
			{"id": "ed13-ext01.water", "kind": "hazard_area", "at": Vector2(64, 96), "size": Vector2(32, 48), "effect": "water", "damage": 3},
			{"id": "ed13-ext01.cp", "kind": "checkpoint", "at": Vector2(128, 144), "spawn_offset": Vector2.ZERO, "one_shot": true},
			{"id": "ed13-ext01.conv", "kind": "conveyor", "at": Vector2(144, 112), "size": Vector2(48, 16), "direction": "left", "speed": 48.0, "one_way": true},
		],
	}
	var next_plain := {
		"id": "ed13-plain", "name": "无机关段", "cells": rows,
		"spawn": Vector2(40, 144), "exit": Vector2(216, 144), "exit_kind": Zone.Exit.HALL,
	}
	var scene: Node = load("res://scenes/repair_lab.tscn").instantiate()
	scene.route = Route.new([custom_zone, next_plain], "EXT01机关恢复")
	scene.props_runtime.save_path = isolated_save
	stage = scene
	_check(stage.route.problems.is_empty(), "EXT01 route with props valid: %s" % [stage.route.problems])
	root.add_child(stage)
	current_scene = stage
	await _wait(_standing, "EXT01 zone 0 ready")

	# Touch water & checkpoint in zone 0.
	await _place(80, 144)
	_check(not stage.player.water_sources.is_empty(), "EXT01 zone 0 water active")
	await _place(128, 144)
	_check(stage.props_runtime.active_checkpoint == "ed13-ext01.cp", "EXT01 zone 0 checkpoint active")

	# Cross to zone 1 (plain zone without props).
	await _place(212, 144)
	await _hold("move_right", func(): return stage.zone == 1, "EXT01 cross to plain zone")
	await _wait(_standing, "EXT01 zone 1 ready")
	_check(stage.player.water_sources.is_empty(), "water cleared in zone 1")
	_check(stage.props_runtime.active_checkpoint == "" and stage.props_runtime.respawn_override == null, "checkpoint cleared in zone 1")
	_check(stage.props_runtime.belts.is_empty() and stage.props_runtime.nodes_by_id.is_empty(), "no leftover prop nodes or belts in zone 1")
	_check(stage.player.position.distance_to(Vector2(40, 129)) < 2.0, "zone 1 spawned at its own spawn")

	# Retrying in zone 1 must stay at zone 1 spawn, never jumping back to zone 0's checkpoint.
	var old_world_id: int = stage.world.get_instance_id()
	stage.player.kill()
	await _wait(func(): return stage.world.get_instance_id() != old_world_id and _standing(), "EXT01 zone 1 retry")
	_check(stage.zone == 1 and stage.player.position.distance_to(Vector2(40, 129)) < 2.0,
		"zone 1 retry stayed at zone 1 spawn: %s" % stage.player.position)

# --- 8. Rooms that can be entered again ---------------------------------------

# Two rooms with a way there and back; the first has a crystal that is only there once and one that comes back.
func _test_back_again() -> void:
	if is_instance_valid(stage):
		stage.free()
	var room := func(id: String, objects: Array) -> Dictionary:
		return {"id": id, "name": id, "size": [240, 160], "properties": {}, "terrain": [{"kind": "solid", "rect": [0, 144, 240, 16]}],
			"objects": objects.map(func(o: Array) -> Dictionary: return {"id": id + "." + o[0], "name": o[0], "kind": o[1], "at": o[2], "properties": o[3]})}
	var crystal := func(persist: bool) -> Dictionary: return {"item": "crystal", "amount": 5, "persist": persist}
	var way := func(target: String) -> Dictionary: return {"style": "hall", "target": target, "gate": "style"}
	var level := {"format": "zero5-level", "schema_version": 1, "id": "again", "name": "again", "start": "a.start", "properties": {}, "rooms": [
		room.call("a", [["start", "player_start", [24, 144], {}], ["back", "player_start", [184, 144], {}], ["once", "pickup", [80, 132], crystal.call(true)],
			["more", "pickup", [120, 132], crystal.call(false)], ["cp", "checkpoint", [152, 144], {"spawn_dx": 0, "spawn_dy": 0, "one_shot": true}],
			["out", "exit", [224, 144], way.call("b.start")]]),
		room.call("b", [["start", "player_start", [56, 144], {}], ["home", "exit", [16, 144], {"style": "bend", "target": "a.back", "gate": "style"}],
			["end", "exit", [224, 144], way.call("")]])]}
	var session: Node = root.get_node("SessionService")
	exported_path = temp_dir.path_join("again.json")
	var file := FileAccess.open(exported_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(level))
	file.close()
	_open_exported()
	if not _check_ok(stage.problems.is_empty(), "level with a way back: %s" % [stage.problems]):
		return
	await _wait(_standing, "stand in the first room")
	var before: int = session.crystals
	await _place(80, 144)
	await _place(120, 144)
	_check(session.crystals == before + 10, "both crystals taken: %d" % (session.crystals - before))
	await _place(152, 144)
	_check(stage.props_runtime.active_checkpoint == "a.cp", "checkpoint reached before leaving")
	await _place(216, 144)
	await _hold("move_right", func(): return stage.zone == 1, "go to the second room")
	await _wait(_standing, "stand in the second room")
	await _hold("move_left", func(): return stage.zone == 0, "go back")
	await _wait(_standing, "stand in the first room again")
	var here: Dictionary = stage.props_runtime.nodes_by_id
	_check(not here.has("a.once") and here.has("a.more"), "after coming back only the crystal that respawns is there: %s" % [here.keys()])
	_check(session.crystals == before + 10, "crystals kept on the way back: %d" % (session.crystals - before))
	# The checkpoint belongs to the visit before: a death now starts from the spawn that was come in by.
	var old_world: int = stage.world.get_instance_id()
	stage.player.kill()
	await _wait(func(): return stage.world.get_instance_id() != old_world and _standing(), "retry after coming back")
	_check(stage.player.position.distance_to(Vector2(184, 129)) < 2.0, "starts again where the room was entered: %s" % stage.player.position)
	_check(not stage.props_runtime.nodes_by_id.has("a.once") and session.crystals == before + 10, "still taken after the retry")

func _check_ok(ok: bool, label: String) -> bool:
	_check(ok, label)
	return ok
