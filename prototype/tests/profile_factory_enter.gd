extends SceneTree

# PERF01: how long entering a Repair Factory zone takes. One process is one run;
# tools/profile_factory_enter.py starts several and aggregates them. The game is
# not changed: timing subclasses of the stage and its map are built from source,
# and the real flows (_ready, crossings, death and respawn) call into them.
#   load    first load of the stage in this process, up to the first drawn frame
#   first   first entry of each zone (01 comes from _ready)
#   reload  stage freed and loaded again in the same process (ends in zone 01)
#   switch  crossings after such a reload, zones 02-15: the only way to see a
#           zone again, as the route never leads back. Boss art, sprites and
#           shaders are cached by then; the map's 16 px blocks are decoded anew.
#   retry   death, respawn and rebuild of the zone
# enter_ms is the synchronous _enter call; frame_ms is the interval between the
# two drawn frames around it, so it is the hitch the player sees.
# Args: [output.json] [passes=N] [retries=N] [draw=all|skip]

const SCENE := "res://scenes/repair_lab.tscn"
const ZONE_COUNT := 15
const WARM := 12
const BASE := 8
const LIMIT := 900
const STAGE_SOURCE := """
extends "res://scripts/repair_lab.gd"
var probe
func _enter(index: int, from_x := -1.0, keep_old := false, by := {}) -> void:
	var started := Time.get_ticks_usec()
	super(index, from_x, keep_old, by)
	probe.entered(index, (Time.get_ticks_usec() - started) / 1000.0, map)
"""
const MAP_SOURCE := """
extends "res://scripts/runtime/factory_map.gd"
var decode_ms := 0.0
var build_ms := 0.0
func decode(zone: Zone) -> bool:
	var started := Time.get_ticks_usec()
	var ok := super(zone)
	decode_ms = (Time.get_ticks_usec() - started) / 1000.0
	return ok
func build(stage: Node2D) -> void:
	var started := Time.get_ticks_usec()
	super(stage)
	build_ms = (Time.get_ticks_usec() - started) / 1000.0
"""

var passes := 2
var retries := 1
var skip_draw := true
var headless := false
var stage: Node
var stage_script: GDScript
var map_script: GDScript
var samples: Array[Dictionary] = []
var kind := ""
var pending := {}
var intervals: Array[float] = []
var last_frame := 0
var counts := {}
var failed := false

func _init() -> void:
	_run.call_deferred()

# Reject bad input before any long run and before any file is touched.
func _options(args: PackedStringArray) -> bool:
	var seen := {}
	for arg in args:
		var option := arg.split("=", true, 1)
		if option.size() != 2 or seen.has(option[0]): return false
		seen[option[0]] = true
		if option[0] == "draw":
			if not option[1] in ["all", "skip"]: return false
			skip_draw = option[1] == "skip"
			continue
		if not option[1].is_valid_int(): return false
		var value := int(option[1])
		match option[0]:
			"passes":
				if value < 1: return false
				passes = value
			"retries":
				if value < 0: return false
				retries = value
			_: return false
	return true

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var output := ""
	if not args.is_empty() and not args[0].contains("="):
		output = args[0]
		args.remove_at(0)
	if not _options(args):
		printerr("ENTER PROFILE expected [output.json] [passes=N>=1] [retries=N>=0] [draw=all|skip]")
		quit(2)
		return
	root.get_node("SessionService").save_path = "user://profile_factory_enter.json"
	headless = DisplayServer.get_name() == "headless"
	if headless: print("ENTER PROFILE headless: nothing is drawn, frame_ms is the process interval")
	Engine.max_fps = 0
	_frame_signal().connect(_on_frame)
	await _load("load")
	for pass_index in passes:
		if failed: return
		if pass_index > 0: await _load("reload")
		# Retries go in the last pass. They rebuild only the current zone, so even
		# with a single pass the next zone is still new when it is entered.
		await _route("first" if pass_index == 0 else "switch", pass_index == passes - 1)
	if failed: return
	stage.music.stop()
	stage.music.stream = null
	# Freeing the stage and waiting lets the audio thread let go of its streams.
	stage.free()
	stage = null
	OS.delay_msec(100)
	for i in 5: await process_frame
	print("ENTER PROFILE done samples=%d" % samples.size())
	quit(0 if _write(output) else 1)

func _frame_signal() -> Signal:
	return process_frame if headless else RenderingServer.frame_post_draw

func _on_frame() -> void:
	var now := Time.get_ticks_usec()
	if not pending.is_empty():
		var since: int = pending.get("since", last_frame)
		pending["frame_ms"] = (now - since - pending.get("excluded", 0)) / 1000.0
		pending.erase("since")
		pending.erase("excluded")
		pending = {}
		intervals.clear()
	elif last_frame:
		intervals.append((now - last_frame) / 1000.0)
		if intervals.size() > BASE: intervals.pop_front()
	last_frame = now

# Waiting ticks need no pixels. The interval that spans an undrawn stretch is
# meaningless, so the history restarts when drawing resumes.
func _draw_frames(on: bool) -> void:
	if headless or not skip_draw or RenderingServer.render_loop_enabled == on: return
	RenderingServer.render_loop_enabled = on
	last_frame = 0
	intervals.clear()

func _sample(name: String, zone: int) -> Dictionary:
	var key := "%s %d" % [name, zone]
	counts[key] = counts.get(key, 0) + 1
	var base: Variant = null
	if not intervals.is_empty():
		var sorted := intervals.duplicate()
		sorted.sort()
		base = sorted[ceili(sorted.size() / 2.0) - 1]
	var sample := {"kind": name, "zone": zone, "ordinal": counts[key], "base_ms": base}
	samples.append(sample)
	return sample

# Called by the timed stage right after the real _enter returns.
func entered(index: int, enter_ms: float, map: RefCounted) -> void:
	var parts := {"enter_ms": enter_ms, "decode_ms": map.decode_ms, "build_ms": map.build_ms}
	# The load kinds build their sample around this call.
	if kind in ["load", "reload"]:
		pending = parts
		return
	if kind.is_empty() or not pending.is_empty():
		_fail("unexpected entry of zone %02d" % (index + 1))
		return
	pending = _sample(kind, index + 1)
	pending.merge(parts)

func _fail(message: String) -> void:
	if failed: return
	failed = true
	printerr("ENTER PROFILE FAILED " + message)
	quit(1)

# Ticks until the condition holds. A stuck flow must end the process.
func _until(condition: Callable, what: String) -> bool:
	for i in LIMIT:
		if failed: return false
		if condition.call(): return true
		await physics_frame
	_fail("timeout: %s (zone %02d)" % [what, stage.zone + 1 if stage else 0])
	return false

func _warm() -> void:
	_draw_frames(true)
	for i in WARM: await _frame_signal()

func _load(name: String) -> void:
	_draw_frames(true)
	if stage:
		stage.free()
		stage = null
	for i in WARM: await _frame_signal()
	var total := _sample(name, 1)
	kind = name
	var started := Time.get_ticks_usec()
	var packed: PackedScene = load(SCENE)
	var loaded := Time.get_ticks_usec()
	var node: Node = packed.instantiate() if packed else null
	var instanced := Time.get_ticks_usec()
	if not node:
		_fail("cannot load the stage")
		return
	# Compiling the probes is not part of the game, so it is taken out.
	if not stage_script:
		map_script = _script(MAP_SOURCE)
		stage_script = _script(STAGE_SOURCE)
		if failed: return
	# Swapping the script makes the members anew; free the first set.
	for member in [node.hud, node.gauges, node.music]: member.free()
	node.set_script(stage_script)
	node.probe = self
	node.map = map_script.new()
	var added := Time.get_ticks_usec()
	root.add_child(node)
	current_scene = node
	stage = node
	var ready := Time.get_ticks_usec()
	if pending.is_empty():
		_fail("_ready did not enter zone 01")
		return
	var zone_one := pending
	total.merge(zone_one)
	total.merge({"res_ms": (loaded - started) / 1000.0, "instantiate_ms": (instanced - loaded) / 1000.0, "ready_ms": (ready - added) / 1000.0, "since": started, "excluded": added - instanced})
	pending = total
	await _frame_signal()
	total["scene_ms"] = total["instantiate_ms"] + total["ready_ms"]
	total["first_frame_ms"] = total["frame_ms"] - total["res_ms"] - total["scene_ms"]
	if name == "load":
		# The same entry as the first of zone 01: _ready and the frame after it.
		var first := _sample("first", 1)
		first.merge(zone_one)
		first["base_ms"] = null
		first["frame_ms"] = total["frame_ms"] - total["res_ms"] - total["instantiate_ms"]
	kind = ""

func _script(source: String) -> GDScript:
	var script := GDScript.new()
	script.source_code = source
	if script.reload() != OK: _fail("cannot compile a probe")
	return script

func _settled() -> bool:
	return stage.door_phase == stage.Door2D.NONE and stage.passage.arrival == 0 and stage.passage.closing == 0 and not stage.player.interaction_locked

func _drawn() -> bool:
	return pending.is_empty()

func _settle() -> bool:
	_draw_frames(false)
	return await _until(_settled, "room did not settle")

func _route(name: String, with_retries: bool) -> void:
	for z in ZONE_COUNT:
		if with_retries:
			for i in retries:
				if not await _retry(z): return
		if z == ZONE_COUNT - 1: return
		if not await _cross(z, name): return

func _retry(z: int) -> bool:
	if not await _settle(): return false
	var before := samples.size()
	kind = "retry"
	stage.player.kill()
	# The death animation itself supplies the drawn frames before the sample.
	if not await _until(func(): return stage.player.death_ticks <= WARM, "no death"): return false
	_draw_frames(true)
	if not await _until(func(): return samples.size() > before and _drawn(), "no respawn"): return false
	kind = ""
	if stage.zone != z: _fail("retry left zone %02d" % (z + 1))
	return not failed

# The same ways across as tests/factory_passage_test.gd, through real ticks.
func _cross(z: int, name: String) -> bool:
	if not await _settle(): return false
	for guard in get_nodes_in_group("enemy"): guard.free()
	await _warm()
	await physics_frame
	var player: FeelPlayer = stage.player
	var passage: Node = stage.passage
	var before := samples.size()
	var door: bool = passage.is_door(passage.outgoing)
	kind = name
	if door:
		player.position = Vector2(passage.touch_x(), passage.goal.y - 15)
		# Opening the leaf takes 68 ticks; draw only the last ones.
		if not await _until(func(): return stage.door_phase != stage.Door2D.NONE, "door not touched"): return false
		_draw_frames(false)
		if not await _until(func(): return stage.zone != z or stage.passage.opening >= stage.passage.open_ticks() - WARM - 4, "door did not open"): return false
		_draw_frames(true)
	elif passage.outgoing == passage.Kind.LADDER:
		player.position = Vector2(passage.goal.x - 2, 97)
		Input.action_press("jump")
		Input.action_press("move_up")
	else:
		player.position = passage.goal - Vector2(0, 15)
		if passage.outgoing == passage.Kind.DROP: Input.action_press("move_down")
	var crossed: bool = await _until(func(): return samples.size() > before and _drawn(), "no crossing")
	for action in ["jump", "move_up", "move_down"]: Input.action_release(action)
	if not crossed: return false
	kind = ""
	if stage.zone != z + 1: _fail("did not advance from zone %02d" % (z + 1))
	return not failed

func _write(output: String) -> bool:
	if output.is_empty(): return true
	var meta := {"godot": Engine.get_version_info()["string"], "rendering_method": RenderingServer.get_current_rendering_method(), "display_driver": DisplayServer.get_name(), "adapter": RenderingServer.get_video_adapter_name(), "cpu": OS.get_processor_name(), "cpu_count": OS.get_processor_count(), "window": [root.size.x, root.size.y], "passes": passes, "retries": retries, "draw": "skip" if skip_draw else "all", "max_fps": Engine.max_fps}
	var file := FileAccess.open(output, FileAccess.WRITE)
	if file == null:
		printerr("ENTER PROFILE cannot open %s (%s)" % [output, error_string(FileAccess.get_open_error())])
		return false
	var written := file.store_string(JSON.stringify({"meta": meta, "samples": samples}))
	file.flush()
	var ok := written and file.get_error() == OK
	file.close()
	if not ok: printerr("ENTER PROFILE cannot write " + output)
	return ok
