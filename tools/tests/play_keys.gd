extends SceneTree

# Plays one playtest with keyboard events, which a replay cannot send: F5, the pause
# menu and the way back. Started by test_level_play.py in the place of the engine's
# main scene, with the options of prototype/editor/play_stage.gd plus --keys=CASE.
var stage: Node

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var case := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--keys="): case = argument.trim_prefix("--keys=")
	change_scene_to_file("res://editor/play_stage.tscn")
	await scene_changed
	stage = current_scene
	await call(case)

func _event(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)

func _ticks(count: int) -> void:
	for i in count: await physics_frame

func _tap(key: Key) -> void:
	_event(key, true)
	await _ticks(3)
	_event(key, false)
	await _ticks(3)

func _walk(count: int) -> void:
	_event(KEY_RIGHT, true)
	await _ticks(count)
	_event(KEY_RIGHT, false)
	await _ticks(2)

# Opens the menu and turns to its system page.
func _menu(row: int) -> void:
	await _tap(KEY_ESCAPE)
	await _ticks(30)
	if not paused: printerr("ERROR: the menu did not pause the game")
	while stage.settings_menu._page != stage.settings_menu.PAGE_SYSTEM:
		await _tap(KEY_E)
		await _ticks(30)
	while stage.settings_menu._rows[stage.settings_menu.PAGE_SYSTEM] != row: await _tap(KEY_DOWN)

# Everything that can happen between two ticks, and a way back through the menu.
func everything() -> void:
	await _walk(20)
	await _tap(KEY_F5)
	await _walk(35)
	await _tap(KEY_F5)
	_event(KEY_F5, true)
	_event(KEY_F5, false)
	_event(KEY_F5, true)
	_event(KEY_F5, false)
	await _walk(60)
	await _tap(KEY_R)
	await _walk(10)
	await _tap(KEY_ESCAPE)
	await _ticks(30)
	await _tap(KEY_Q)  # turns pages in the menu, switches weapons in the game
	await _tap(KEY_ESCAPE)
	await _ticks(30)
	await _tap(KEY_Q)
	await _walk(25)
	await _menu(1)
	await _tap(KEY_ENTER)
	await _tap(KEY_ENTER)
	await _ticks(30)
	await _walk(30)
	await _menu(3)
	await _tap(KEY_ENTER)
	await _tap(KEY_ESCAPE)
	await _ticks(30)
	await _walk(15)
	await _menu(2)
	await _tap(KEY_ENTER)
	await _tap(KEY_ENTER)

func leave() -> void:
	await _walk(20)
	await _tap(KEY_F10)

# Someone who jumps with F10 keeps doing so.
func bound() -> void:
	root.get_node("SettingsService").rebind_keyboard(&"jump", KEY_F10)
	await _ticks(20)
	await _tap(KEY_F10)
	await _ticks(20)
	_event(KEY_F10, true)
	await _ticks(20)
	root.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
