extends "res://scripts/repair_lab.gd"

# Plays a level file exported from a Tiled map, in the same flow as the factory:
#   godot --path prototype res://scenes/level.tscn -- --level=build/levels/demo.json
# A file that cannot be used stops at a page that lists what is wrong.
const Builder := preload("res://scripts/runtime/level_builder.gd")
const OPTION := "--level="
const BODY := Vector2(15, 30)  # of the player, for what begins when it is touched
# A relative path counts from the root of the repository.
var level_path := ""
var problems := PackedStringArray()
# Another entrance than the one in the file.
var start := ""
var loaded: Builder
# What goes on in the current room, see level_events.gd.
var run: Builder.Events.Run
# Encounters that do not come again until the stage starts anew.
var kept := {}
var signs: Node2D
# The event that ended the stage, if it was one.
var ended_by := ""
# The retry after a result reloads the scene, and with it the file.
static var _last_path := ""

func _open() -> bool:
	for argument in OS.get_cmdline_user_args():
		if not level_path and not _last_path and argument.begins_with(OPTION): level_path = argument.trim_prefix(OPTION)
	if not level_path: level_path = _last_path
	_last_path = level_path
	route = null
	if level_path:
		var root := ProjectSettings.globalize_path("res://").path_join("..")
		loaded = Builder.open(level_path if level_path.is_absolute_path() else root.path_join(level_path).simplify_path(), start)
		problems = loaded.problems
		route = loaded.route
		for note in loaded.notes: print(note)
	else:
		problems.append("没有指定关卡文件，请在命令末尾加 -- %s文件" % OPTION)
	if route:
		var missing := _missing_art()
		if missing: problems.append("%s：关卡：缺少本地的%s素材，先运行 tools/restore_project.py" % [level_path.get_file(), missing])
	if problems.is_empty(): return true
	route = null
	gauges.hide()
	for problem in problems: printerr(problem)
	return false

func _missing_art() -> String:
	var missing := super()
	if missing: return missing
	for room: Dictionary in loaded.level.rooms:
		for item: Dictionary in room.objects:
			if item.kind == "guard" and not Map.Guard.load_frames(): return "守卫"
			if item.kind == "boss" and not Hellbat.Frames.new().read(): return "首领"
	return ""

# --- encounters and events ------------------------------------------------------------

func _configure_guard(guard: RmzClassicEnemy, id: String) -> void:
	Builder.Profiles.apply(guard, loaded.guard_profiles[id])

func _enter(index: int, from_x := -1.0, keep_old := false, by := {}) -> void:
	# What events did to the exits ends with the visit.
	for way: Dictionary in route.ways(index): way.gate = way.given
	run = null
	ended_by = ""
	super(index, from_x, keep_old, by)
	if process_mode == PROCESS_MODE_DISABLED: return
	player.level_weapon = loaded.main_weapon
	signs = Node2D.new()
	signs.draw.connect(_draw_signs)
	world.add_child(signs)
	run = Builder.Events.Run.new(loaded.events.rooms[route.zone(zone).id], self, kept)
	run.begin()
	if not boss and music.stream == BOSS_TRACK: _play(TRACK)

func _events() -> void:
	run.step(Rect2(player.position - BODY / 2, BODY))
	for other: Variant in run.bosses.values(): if is_instance_valid(other) and other.dead: other.queue_free()
	boss = run.boss_up()
	signs.queue_redraw()

func _guarded() -> bool:
	return super() or run != null and run.busy()

# For level_events.gd.
func add_enemy(enemy: Dictionary) -> Node2D:
	if enemy.kind == "guard": return _add_guard(enemy)
	var at: Vector2 = enemy.at + Builder.BOSS_ORIGIN
	_add_boss(at, enemy.id)
	boss.ground_y = at.y
	boss.dash = enemy.dash
	if at.x < map.size.x / 2.0: boss.facing = 1  # through the middle of the room
	boss.own_phases = false
	if music.stream != BOSS_TRACK: _play(BOSS_TRACK)
	return boss

func gate_exit(id: String, gate: String) -> void:
	for way: Dictionary in route.ways(zone):
		if way.id == id: way.gate = gate

func finish(event: String) -> void:
	ended_by = event
	_finish_stage()

# Where somebody is about to appear: corners that close in on the place, and a beam.
func _draw_signs() -> void:
	if not run: return
	for item: Array in run.coming():
		var size := Vector2(30, 56) if item[0].kind == "boss" else Vector2(18, 30)
		var left: int = item[1]
		var box := Rect2(item[0].at - Vector2(size.x / 2, size.y), size).grow(left / 3)
		signs.draw_rect(Rect2(item[0].at.x - 1, box.position.y, 2, box.end.y - box.position.y), Color(UI.ACCENT, 0.5 if left % 8 < 4 else 0.2))
		for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
			var at := (box.position + box.size * corner).round()
			signs.draw_rect(Rect2(at - Vector2(5, 2) * corner, Vector2(5, 2)), UI.ACCENT)
			signs.draw_rect(Rect2(at - Vector2(2, 5) * corner, Vector2(2, 5)), UI.ACCENT)

# The objects of one kind in the current room, in the order of the file.
func _objects(kind: String) -> Array:
	var id := route.zone(zone).id
	var room: Dictionary = loaded.level.rooms.filter(func(r: Dictionary) -> bool: return r.id == id)[0]
	return room.objects.filter(func(o: Dictionary) -> bool: return o.kind == kind)

func _ids(kind: String) -> Array:
	return _objects(kind).map(func(o: Dictionary) -> String: return o.id)

func _tips() -> Array[String]:
	for out in passages:
		if out.near_exit and out.way.get("gate") == "shut":
			for event: Dictionary in loaded.events.openers(out.way.id):
				if event.when == "clear": return ["击破这批敌人开门", "击破敌人开门"]
				if event.when == "hp": return ["打倒首领开门" if event.hp == 0 else "首领受伤后开门"]
		if out.way and (out.near_exit or passages.size() == 1) and Builder.Passages.lacks_ladder(out.way, route.zone(zone)): return ["出口缺少梯子"]
	var fight := run.fight() if run and not passages.any(func(out: Passage) -> bool: return out.near_exit) else {}
	if fight.get("of", 0) > 1: return ["敌人 第 %d 波，共 %d 波" % [fight.wave, fight.of], "第 %d/%d 波" % [fight.wave, fight.of]]
	# A room that is left by an event and has no exit.
	if passages.all(func(out: Passage) -> bool: return out.way.is_empty()):
		for event: Dictionary in loaded.events.finishers(route.zone(zone).id):
			if event.when == "clear": return ["击破这批敌人就通关", "击破敌人通关"]
			if event.when == "hp": return ["打倒首领就通关" if event.hp == 0 else "首领受伤后通关"]
	return super()

func _draw_hud() -> void:
	if problems.is_empty():
		super()
		return
	hud.draw_rect(Rect2(0, 0, 240, 160), UI.INK)
	UI.text(hud, "关卡没有载入，共 %d 处问题" % problems.size(), Vector2(6, 14), 10, UI.ACCENT)
	var y := 20.0
	var flags := TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	for i in problems.size():
		# A first problem too long for the page is cut, so that something always shows.
		var lines := int((136 - y) / UI.FONT.get_height(9)) if i == 0 else -1
		var height := UI.FONT.get_multiline_string_size(problems[i], HORIZONTAL_ALIGNMENT_LEFT, 228, 9, lines, flags).y
		if y + height > 136:
			UI.text(hud, "还有 %d 处，见控制台" % (problems.size() - i), Vector2(6, 144), 9, UI.MUTED)
			break
		hud.draw_multiline_string(UI.FONT, Vector2(6, y + UI.FONT.get_ascent(9)), problems[i], HORIZONTAL_ALIGNMENT_LEFT, 228, 9, lines, UI.TEXT, flags)
		y += height + 3
	UI.text(hud, "%s 返回%s" % [InputPrompts.label([&"pause"]), leave_name], Vector2(6, 156), 9, UI.MUTED)
