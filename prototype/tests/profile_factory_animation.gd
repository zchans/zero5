extends SceneTree

# Frame cost of the factory background animation: on, frozen (drawn, clock held
# at 0, so nothing redraws) and off (belts, backdrop and wheel layer removed).
# Run with --fixed-fps 60 --disable-vsync: one physics tick and one rendered
# frame per iteration, uncapped, so the wall interval is the full frame cost.
# Percentiles use nearest rank: sorted[ceil(p / 100 * n) - 1].
const Backdrop := preload("res://scripts/runtime/factory_backdrop.gd")
const MODES := ["on", "frozen", "off"]
# Zone index, frozen player feet (null = spawn point). Zone 11 (index 10) has no
# animation and is the control: its three modes show the noise floor.
const ZONES := [[7, Vector2(120, 320)], [8, Vector2(640, 128)], [9, Vector2(120, 225)], [12, Vector2(150, 160)], [10, null]]
const WARMUP := 30

# Holds the zone clock at 0 after the stage's own step, before the view phase.
class Freezer extends Node:
	var stage: Node
	func _init() -> void:
		process_physics_priority = FrameSnapshot.Phase.CONTACT
	func _physics_process(_delta: float) -> void:
		stage.belt_ticks = 0

var stage: Node
# Two full 80-tick cycles of belts and wheels per segment. Short segments in many rotated rounds spread any
# drift of the machine over all three modes.
var rounds := 12
var frames := 160
var headless := false
var results := {}
var rendering := RenderingServer
var viewport_rid: RID

func _init() -> void:
	_run.call_deferred()

# Optional output path, then positive rounds=N and frames=N overrides.
# Do not start a long sampling run or overwrite a file for invalid arguments.
func _options(args: PackedStringArray) -> bool:
	for arg in args:
		var option := arg.split("=", true, 1)
		if option.size() != 2 or not option[1].is_valid_int() or int(option[1]) <= 0:
			return false
		match option[0]:
			"rounds": rounds = int(option[1])
			"frames": frames = int(option[1])
			_: return false
	return true

func _run() -> void:
	root.get_node("SessionService").save_path = "user://profile_factory_animation.json"
	var args := OS.get_cmdline_user_args()
	var output := ""
	if not args.is_empty() and not args[0].contains("="):
		output = args[0]
		args.remove_at(0)
	if not _options(args):
		printerr("ANIMATION PROFILE expected [output.json] [rounds=N] [frames=N] with positive integers")
		quit(2)
		return
	headless = DisplayServer.get_name() == "headless"
	if headless: print("ANIMATION PROFILE headless: script cost only, nothing is rendered")
	Engine.max_fps = 0
	viewport_rid = root.get_viewport_rid()
	rendering.viewport_set_measure_render_time(viewport_rid, true)
	change_scene_to_file("res://scenes/repair_lab.tscn")
	await scene_changed
	await physics_frame
	stage = current_scene
	for zone in ZONES:
		results[zone[0]] = {}
		for mode in MODES: results[zone[0]][mode] = {"rounds": [], "iv": PackedFloat64Array(), "rd": PackedByteArray(), "cpu": PackedFloat64Array(), "gpu": PackedFloat64Array(), "calls": PackedFloat64Array(), "game_s": 0.0, "bad_ticks": 0, "nodes": {}}
	for round in rounds:
		for zone in ZONES:
			for k in MODES.size():
				await _segment(zone, MODES[(k + round) % MODES.size()])
	stage.music.stop()
	stage.music.stream = null
	quit(0 if _report(output) else 1)

func _segment(zone: Array, mode: String) -> void:
	stage._enter(zone[0])
	var player: FeelPlayer = stage.player
	if zone[1] != null: player.position = zone[1] - Vector2(0, 15)
	player.set_physics_process(false)
	for node in get_nodes_in_group("enemy"): node.set_physics_process(false)
	var hits := [0]
	var count := func(): hits[0] += 1
	stage.machinery.draw.connect(count)
	var wheels: CanvasItem = stage.backdrop.canvas if stage.backdrop.kind == Backdrop.Kind.WHEELS else null
	if wheels: wheels.draw.connect(count)
	var freezer: Freezer
	if mode == "frozen":
		freezer = Freezer.new()
		freezer.stage = stage
		root.add_child(freezer)
	elif mode == "off":
		stage.map.belts.clear()
		if wheels: wheels.free()
		stage.backdrop = Backdrop.new()
		stage.machinery.queue_redraw()
	stage.music.stop()
	var tick: Signal = process_frame if headless else rendering.frame_post_draw
	for i in WARMUP: await tick
	var iv := PackedFloat64Array()
	var cpu := PackedFloat64Array()
	var gpu := PackedFloat64Array()
	var calls := PackedFloat64Array()
	var rd := PackedByteArray()
	for array in [iv, cpu, gpu, calls]: array.resize(frames)
	rd.resize(frames)
	var bad := 0
	var physics := Engine.get_physics_frames()
	var last := Time.get_ticks_usec()
	var drawn: int = hits[0]
	for i in frames:
		await tick
		var now := Time.get_ticks_usec()
		iv[i] = (now - last) / 1000.0
		last = now
		cpu[i] = rendering.viewport_get_measured_render_time_cpu(viewport_rid)
		gpu[i] = rendering.viewport_get_measured_render_time_gpu(viewport_rid)
		calls[i] = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		rd[i] = hits[0] - drawn
		drawn = hits[0]
		var step := Engine.get_physics_frames()
		if step - physics != 1: bad += 1
		physics = step
	var cell: Dictionary = results[zone[0]][mode]
	cell["rounds"].append({"median": _pct(iv, 50), "redraws": _sum(rd)})
	cell["iv"].append_array(iv)
	cell["rd"].append_array(rd)
	cell["cpu"].append_array(cpu)
	cell["gpu"].append_array(gpu)
	cell["calls"].append_array(calls)
	cell["game_s"] += frames / 60.0
	cell["bad_ticks"] += bad
	# The freezer belongs to this script, not to the game.
	cell["nodes"] = {"object_nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) - int(freezer != null), "world": _descendants(stage.world), "orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))}
	if freezer: freezer.free()
	stage.machinery.draw.disconnect(count)

func _descendants(node: Node) -> int:
	var total := node.get_child_count()
	for child in node.get_children(): total += _descendants(child)
	return total

func _sum(values: PackedByteArray) -> int:
	var total := 0
	for value in values: total += value
	return total

func _mean(values: PackedFloat64Array) -> float:
	var total := 0.0
	for value in values: total += value
	return total / maxf(1, values.size())

func _pct(values: PackedFloat64Array, p: float) -> float:
	if values.is_empty(): return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[ceili(p / 100.0 * sorted.size()) - 1]

func _split(iv: PackedFloat64Array, rd: PackedByteArray, redrawn: bool) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for i in iv.size():
		if (rd[i] > 0) == redrawn: out.append(iv[i])
	return out

func _report(output: String) -> bool:
	var zones := {}
	var fast := 0
	for zone in ZONES:
		var entry := {}
		for mode in MODES:
			var c: Dictionary = results[zone[0]][mode]
			var iv: PackedFloat64Array = c["iv"]
			var row := {"n": iv.size(), "median_ms": _pct(iv, 50), "p95_ms": _pct(iv, 95), "p99_ms": _pct(iv, 99), "mean_ms": _mean(iv), "max_ms": _pct(iv, 100),
				"redraws_per_s": _sum(c["rd"]) / c["game_s"], "draw_calls_mean": _mean(c["calls"]), "render_cpu_ms_mean": _mean(c["cpu"]), "render_gpu_ms_mean": _mean(c["gpu"]),
				"ticks_not_one_frame": c["bad_ticks"], "nodes": c["nodes"], "round_medians_ms": c["rounds"].map(func(r): return r["median"])}
			if mode == "on":
				row["median_redraw_frames_ms"] = _pct(_split(iv, c["rd"], true), 50)
				row["median_plain_frames_ms"] = _pct(_split(iv, c["rd"], false), 50)
			# Shows that the 60 FPS project cap was off.
			for v in iv: fast += int(v < 16.0)
			entry[mode] = row
			print("ANIMATION PROFILE Z%02d %-6s n=%d med=%.3f p95=%.3f p99=%.3f mean=%.3f max=%.3f rd/s=%.1f calls=%.1f nodes=%d/%d/%d" % [zone[0] + 1, mode, row["n"], row["median_ms"], row["p95_ms"], row["p99_ms"], row["mean_ms"], row["max_ms"], row["redraws_per_s"], row["draw_calls_mean"], c["nodes"]["object_nodes"], c["nodes"]["world"], c["nodes"]["orphans"]])
		for other in ["frozen", "off"]:
			var diffs := PackedFloat64Array()
			for r in rounds: diffs.append(results[zone[0]]["on"]["rounds"][r]["median"] - results[zone[0]][other]["rounds"][r]["median"])
			entry["on_minus_" + other] = {"median_ms": _pct(diffs, 50), "min_ms": _pct(diffs, 0.0001), "max_ms": _pct(diffs, 100)}
			print("ANIMATION PROFILE Z%02d on-%s diff median=%.3f min=%.3f max=%.3f" % [zone[0] + 1, other, entry["on_minus_" + other]["median_ms"], entry["on_minus_" + other]["min_ms"], entry["on_minus_" + other]["max_ms"]])
		zones["zone%02d" % (zone[0] + 1)] = entry
	var meta := {"godot": Engine.get_version_info()["string"], "rendering_method": rendering.get_current_rendering_method(), "display_driver": DisplayServer.get_name(), "adapter": rendering.get_video_adapter_name(), "cpu": OS.get_processor_name(), "cpu_count": OS.get_processor_count(), "window": [root.size.x, root.size.y], "samples_per_segment": frames, "warmup_frames": WARMUP, "rounds": rounds, "max_fps": Engine.max_fps, "render_time_measured": not headless, "frames_under_16ms": fast}
	if output.is_empty(): return true
	var file := FileAccess.open(output, FileAccess.WRITE)
	if file == null:
		printerr("ANIMATION PROFILE cannot open %s (%s)" % [output, error_string(FileAccess.get_open_error())])
		return false
	var written := file.store_string(JSON.stringify({"meta": meta, "zones": zones}, "\t"))
	file.flush()
	var ok := written and file.get_error() == OK
	file.close()
	if not ok: printerr("ANIMATION PROFILE cannot write " + output)
	return ok
