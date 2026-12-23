extends "res://scripts/repair_lab.gd"

# Plays a level file exported from a Tiled map, in the same flow as the factory:
#   godot --path prototype res://scenes/level.tscn -- --level=build/levels/demo.json
# A file that cannot be used stops at a page that lists what is wrong.
const Builder := preload("res://scripts/runtime/level_builder.gd")
const OPTION := "--level="
# A relative path counts from the root of the repository.
var level_path := ""
var problems := PackedStringArray()
# Another entrance than the one in the file.
var start := ""
var loaded: Builder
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

# The objects of one kind in the current room, in the order of the file.
func _objects(kind: String) -> Array:
	var id := route.zone(zone).id
	var room: Dictionary = loaded.level.rooms.filter(func(r: Dictionary) -> bool: return r.id == id)[0]
	return room.objects.filter(func(o: Dictionary) -> bool: return o.kind == kind)

func _ids(kind: String) -> Array:
	return _objects(kind).map(func(o: Dictionary) -> String: return o.id)

func _tips() -> Array[String]:
	for out in passages:
		if out.way and (out.near_exit or passages.size() == 1) and Builder.Passages.lacks_ladder(out.way, route.zone(zone)): return ["出口缺少梯子"]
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
