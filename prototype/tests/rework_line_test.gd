extends SceneTree

# Plays the rework line from the title to the result panel with real key
# presses, then checks that a retry from the panel starts the same stage.
# Steps: a number walks to that x, j jumps towards it and lands, f walks and
# fires, k fires until N enemies are left, w waits N ticks, v drops through.
const Rework := preload("res://scripts/runtime/rework_zones.gd")
const Zone := preload("res://scripts/runtime/stage_zone.gd")
const Map := preload("res://scripts/runtime/factory_map.gd")
const Rules := preload("res://scripts/runtime/route_rules.gd")
const ROUTE := [
	"f180 j232 k1 f520 j585 k0 690",
	"100 j190 285 j365 k0 440 j500 595 j660 690",
	"110 j120 j130 j155 j115 k1 80 j90 j90 j115 j165 217",
	"k1 66 j78 k0 180 217",
	"150 j225 296 j368 424 j500 538 j610 680 j755 850 904 w20 904 w12",
	"170 w20 v1 120 v1 110 v1 90 k0 175 w25 v1 206 w12",
	"118 j190 290 j368 k2 440 j500 566 j625 675 j740 k1 765 j835 935 j1010 k0 1177",
	"217",
]
# The lower way through the sorting floor, for those who miss a jump.
const LOWER := "f175 w40 f258 j285 f340 k3 f440 j480 550 k2 600 j690 k1 904 w12"
var stage: Node

func _init() -> void:
	_run.call_deferred()

func _fail(text: String) -> void:
	push_error("REWORK " + text)
	quit(1)

func _run() -> void:
	root.get_node("SessionService").save_path = "user://rework_test.json"
	var wrong := _layout()
	if wrong: return _fail(wrong)
	change_scene_to_file("res://scenes/initial_menu.tscn")
	for i in 4: await physics_frame
	var at: int = current_scene.MENU_SCENES.find("res://scenes/rework_line.tscn")
	if at < 0: return _fail("no menu entry")
	current_scene.selected_index = at
	current_scene._activate_selection()
	for i in 6: await physics_frame
	stage = current_scene
	for z in ROUTE.size():
		if not await _zone(z, ROUTE[z]): return
	if stage.retries: return _fail("the route died %d times" % stage.retries)
	if not await _boss(): return
	print("REWORK cleared, hp%d after the boss" % stage.player.hp)
	var again := InputEventAction.new()
	again.action = "reset_lab"
	again.pressed = true
	stage._unhandled_input(again)
	for i in 6: await physics_frame
	stage = current_scene
	if stage.scene_file_path != "res://scenes/rework_line.tscn" or stage.zone != 0 or stage.route.zone(0).id != "rework-1":
		return _fail("retry left the stage")
	# Spikes send the player back to the start of the same zone.
	stage._enter(1)
	for i in 6: await physics_frame
	stage.player.position = Vector2(440, 81)
	await _zone(1, "460 w60", true)
	if stage.zone != 1 or stage.retries != 1 or absf(stage.player.position.x - 40) > 1:
		return _fail("spikes: zone %d, retries %d, at %s" % [stage.zone + 1, stage.retries, stage.player.position])
	stage._enter(4)
	for i in 6: await physics_frame
	if not await _zone(4, LOWER): return
	print("REWORK RESULT zones=%d ok" % stage.route.size())
	quit()

# Walk to range and fire. Real shots only.
func _boss() -> bool:
	var fire := String(stage.player.action_for_weapon("buster"))
	_keys(["move_right"], true)
	while stage.player.position.x < 130: await physics_frame
	_keys(["move_right"], false)
	for i in 900:
		if stage.clear: break
		_keys([fire], i % 11 == 0)
		await physics_frame
	_keys([fire], false)
	if not stage.clear or stage.retries:
		_fail("boss: hp %d, retries %d" % [stage.boss.hp if is_instance_valid(stage.boss) else 0, stage.retries])
		return false
	return true

# Every foot point stands on ground with room above, enemies keep off the spawn,
# no view holds more than two of them, and solid cells are painted.
func _layout() -> String:
	for i in Rework.SPECS.size():
		var zone := Zone.new(Rework.SPECS[i])
		if zone.cells.is_empty(): continue
		var map := Map.new()
		if not map.decode(zone): return "zone %d has no picture" % (i + 1)
		var feet := zone.guards + [zone.spawn]
		if not zone.boss: feet.append(zone.exit)
		var foes := zone.guards.duplicate()
		for foe in zone.foes:
			foes.append(foe[1])
			if foe[0] == "mettaur": feet.append(foe[1])
		for at: Vector2 in feet:
			for x in [-7, 7]:
				var cell := Vector2i((at + Vector2(x, 1)) / 16)
				if map.grid.get(cell) not in [1, Map.WEST, Map.EAST] or map.grid.get(cell + Vector2i.UP) != 0 \
						or map.grid.get(cell + Vector2i.UP * 2) != 0:
					return "zone %d: nothing to stand on at %s" % [i + 1, at]
		for a: Vector2 in foes:
			if a.distance_to(zone.spawn) < 80 and not (a.y > zone.spawn.y + 80): return "zone %d: enemy near the spawn" % (i + 1)
			var seen := foes.filter(func(b: Vector2): return b.x >= a.x and b.x < a.x + Rules.WIDTH and absf(b.y - a.y) < Rules.HEIGHT)
			if seen.size() > Rules.MAX_VISIBLE: return "zone %d: crowded at %s" % [i + 1, a]
		for cell: Vector2i in map.grid:
			if map.grid[cell] and map.image.get_pixel(cell.x * 16 + 8, cell.y * 16 + 8).a == 0 and map.grid[cell] != Map.SPIKE:
				return "zone %d: cell %s is not painted" % [i + 1, cell]
	return ""

func _keys(names: Array, down: bool) -> void:
	for key: String in names:
		if down: Input.action_press(key)
		else: Input.action_release(key)

func _standing(p: FeelPlayer) -> bool:
	return p.is_on_floor() or p.death_ticks > 0

func _zone(z: int, steps: String, stay := false) -> bool:
	var p: FeelPlayer = stage.player
	var fire := String(p.action_for_weapon("buster"))
	var report := "%d hp%d" % [z + 1, p.hp]
	for step in steps.split(" "):
		var key := step[0]
		var goal := step.to_int()
		var walking := key in ["f", "j"] or key.is_valid_int()
		var dir := signf(goal - p.position.x)
		var side := "move_right" if dir > 0 else "move_left"
		if key == "j": _keys(["jump"], true)
		if key == "v": _keys(["jump", "move_down"], true)
		if walking: _keys([side], true)
		for i in 400:
			if not is_instance_valid(p) or p != stage.player: break
			if walking and (goal - p.position.x) * dir <= 1: break
			if key == "k" and get_nodes_in_group("enemy").size() <= goal: break
			# A shot can knock the player off a jump; do not push the wall for long.
			if key == "j" and i > 60: break
			if key == "w" and i >= goal: break
			if key == "v" and i > 4: break
			if key in ["f", "k"] and i % 11 == 0: _keys([fire], true)
			else: _keys([fire], false)
			await physics_frame
		_keys([side], false)
		if key in ["j", "v"]:
			for i in 90:
				if not is_instance_valid(p) or (i > 2 and _standing(p)): break
				await physics_frame
		_keys(["jump", "move_down", "move_up", fire], false)
		await physics_frame
		if not is_instance_valid(p): break
		report += " %s=%d,%d/%d" % [step, p.position.x, p.position.y + 15, get_nodes_in_group("enemy").size()]
		if p.death_ticks: break
	for i in 60:
		if not is_instance_valid(p) or p.death_ticks == 0: break
		await physics_frame
	for i in 260:
		if not stage.player.door_2d: break
		await physics_frame
	for i in 14: await physics_frame
	report += " foes" + str(get_nodes_in_group("enemy").size())
	print(report, " hp", p.hp if is_instance_valid(p) else -1)
	if stage.zone != z + 1 and not stay:
		_fail("stopped in zone %d" % (z + 1))
		return false
	return true
