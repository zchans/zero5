extends SceneTree

# ED10: the first level that a designer has built in Tiled, tuned with an AI and
# cleared by hand, in the game itself instead of the playtest. The keys of that
# clear are given to the exported level again, tick by tick, and have to lead to
# the same places. What changes the way the sample plays shows up here.
#   python3 tools/level/play.py levels/outpost.tmj --from room-1.player-start-1    # to play it
const Map := preload("res://scripts/runtime/factory_map.gd")
const SCENE := "res://scenes/level.tscn"
const FIXTURE := "res://tests/fixtures/editor_demo.json"
const FEET := Vector2(0, 15)

# Puts the recorded keys in the place of the real ones, before the game reads them.
class Keys extends Node:
	var lines := []  # one of them for each tick
	var at := 0
	func _init(runs: Array) -> void:
		process_physics_priority = FrameSnapshot.Phase.INPUT + 1
		for run: Array in runs:
			for i in int(run[0]): lines.append(run[1])
	func _physics_process(_delta: float) -> void:
		var inputs: FrameSnapshot = get_node("/root/FrameInput")
		var line: Dictionary = lines[at] if at < lines.size() else {}
		var held: Dictionary = line.get("held", {})
		inputs.direction_edge = int(line.get("direction_edge", 0))
		for action in FrameSnapshot.ACTIONS:
			inputs._strength[action] = float(held.get(String(action), 0))
			inputs._held[action] = held.has(String(action))
			inputs._pressed[action] = String(action) in line.get("pressed", [])
			inputs._released[action] = String(action) in line.get("released", [])
		at += 1

# Sees what a tick has come to, after everything else in it.
class Eyes extends Node:
	signal seen
	func _init() -> void: process_physics_priority = FrameSnapshot.Phase.VIEW + 1
	func _physics_process(_delta: float) -> void: seen.emit()

var sample: Dictionary
var temp := ""
var stage: Node
var parts := 0  # that came to their end: a script error only stops the function it is in
var checks := 0
var failures := 0
var trace := 0

func _init() -> void:
	# A script error stops _run silently; this still ends with a result line.
	create_timer(240).timeout.connect(func():
		_check(false, "stuck")
		_finish())
	_run.call_deferred()

func _check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error("EDITOR DEMO " + label)
	return ok

func _finish() -> void:
	print("EDITOR DEMO RESULT checks=%d failures=%d trace=%d" % [checks, failures, trace])
	quit(1 if failures else 0)

func _run() -> void:
	root.get_node("SessionService").save_path = "user://editor_demo_test.json"
	sample = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	temp = ProjectSettings.globalize_path("user://editor_demo_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(temp)
	if _check(Map.available(), "needs the local factory assets"):
		var level := _export()
		if level:
			var first := await _play(level)
			_check(first == await _play(level), "the same keys led elsewhere the second time")
			await _without_keys(level)
			_check(parts == 3 and first.size() > 300 and sample.path.size() > 30, "not everything was looked at")
	for file in DirAccess.get_files_at(temp): DirAccess.remove_absolute(temp.path_join(file))
	DirAccess.remove_absolute(temp)
	_finish()

func _export() -> String:
	var repo := ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
	var target := temp.path_join("level.json")
	var output := []
	var code := OS.execute("python3", ["-B", repo.path_join("tools/level/export.py"), repo.path_join(sample.map), "-o", target], output, true)
	return target if _check(code == 0, "the sample cannot be exported: %s" % [output]) else ""

func _open(level: String, keys: Array) -> Eyes:
	await physics_frame
	if current_scene: current_scene.free()
	var settings: GameSettingsStore = root.get_node("SettingsService")
	settings.assist_jump = sample.settings.assist_jump
	stage = load(SCENE).instantiate()
	stage.level_path = level
	stage.start = sample.entrance
	var eyes := Eyes.new()
	stage.add_child(Keys.new(keys))
	stage.add_child(eyes)
	root.add_child(stage)
	current_scene = stage
	_check(stage.problems.is_empty(), "the level did not load: %s" % [stage.problems])
	return eyes

func _guards() -> int:
	return get_nodes_in_group("enemy").filter(func(guard: Node) -> bool: return not guard.dead).size()

func _note(values: Array) -> void:
	for value: int in values: trace = posmod(trace * 131 + value, 1000000007)

# One line for each tick: place, health and guards left.
func _play(level: String) -> Array:
	var other := "" if "sha256:" + FileAccess.get_sha256(level) == sample.digest else " (the map is not the one that was recorded)"
	var eyes := await _open(level, sample.keys)
	var hits := []
	var seen := []
	stage.player.hurt.connect(func(_amount: int, _at: Vector2, _kind: String) -> void: hits.append(seen.size()))
	var defeats := []
	var ids: Array = JSON.parse_string(FileAccess.get_file_as_string(level)).rooms[0].objects.filter(func(item: Dictionary) -> bool: return item.kind == "guard").map(func(item: Dictionary) -> String: return item.id)
	for guard in get_nodes_in_group("enemy"):
		var id: String = ids.pop_front()
		guard.defeated.connect(func(_guard: Node) -> void: defeats.append([seen.size(), id]))
	var length := 0
	for run: Array in sample.keys: length += int(run[0])
	while seen.size() < length:
		await eyes.seen
		var feet: Vector2 = stage.player.position + FEET
		seen.append([snappedf(feet.x, 0.01), snappedf(feet.y, 0.01), stage.player.hp, _guards(), stage.clear])
		_note([roundi(feet.x * 4), roundi(feet.y * 4), stage.player.hp, _guards(), int(stage.clear)])
	for wanted: Array in sample.path:
		var tick := int(wanted[0])
		var got: Array = seen[tick]
		if not _check(Vector2(got[0], got[1]).distance_to(Vector2(wanted[1], wanted[2])) < 0.02 and got[2] == int(wanted[3]) and got[3] == int(wanted[4]),
				"tick %d: at %s instead of %s%s" % [tick, got, wanted.slice(1), other]): break
	_check(hits == sample.hits.map(func(hit: Array) -> int: return int(hit[0])), "hit at %s instead of %s" % [hits, sample.hits])
	_check(defeats == sample.defeats.map(func(fall: Array) -> Array: return [int(fall[0]), fall[1]]), "defeats %s instead of %s" % [defeats, sample.defeats])
	_check(stage.clear and not seen[-2][4] and seen.size() == int(sample.clear), "the clear is not on the last tick" + other)
	parts += 1
	return seen

# The level is not over by itself, and who does nothing at the start is left alone.
func _without_keys(level: String) -> void:
	var eyes := await _open(level, [])
	for i in 300: await eyes.seen
	_check(not stage.clear and stage.player.hp == int(sample.path[0][3]) and _guards() == int(sample.path[0][4]), "standing still for 5 seconds: %d health, %d guards" % [stage.player.hp, _guards()])
	parts += 1
