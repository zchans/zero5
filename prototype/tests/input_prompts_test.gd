extends SceneTree

# UX01. Prompts follow the InputMap and the last device used, what they name
# really works, and every bindable key keeps the 240 px layouts clear.
# Pad input here is simulated. It does not replace a check on a real pad.
const UI := preload("res://scripts/ui_style.gd")
const Map := preload("res://scripts/runtime/factory_map.gd")
const CONFIG := "user://input_prompts_test.cfg"
const REPAIR := "res://scenes/repair_lab.tscn"
const SKYWAY := "res://scenes/skyway.tscn"
const FOUNDRY := "res://scenes/foundry.tscn"
const TITLE := "res://scenes/initial_menu.tscn"

var failures := 0
var checks := 0
var settings: Node

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	settings = root.get_node("SettingsService")
	settings.config_path = CONFIG
	settings.reset_defaults()
	root.get_node("SessionService").save_path = "user://input_prompts_test_missing.json"
	await _key(KEY_F5)
	_labels()
	await _devices()
	await _menus()
	await _terminal()
	await _results(REPAIR, &"reset_lab")
	await _results(SKYWAY, &"reset_lab")
	await _results(FOUNDRY, &"main_attack")
	await _widths()
	settings.reset_defaults()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CONFIG))
	if failures:
		push_error("INPUT PROMPTS TEST: %d failure(s)" % failures)
	else:
		print("INPUT PROMPTS PASS checks=%d" % checks)
	quit(1 if failures else 0)

func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(what)

# --- names --------------------------------------------------------------------

func _labels() -> void:
	_check(InputPrompts.label([&"move_up"]) == "W" and InputPrompts.label([&"pause"]) == "Esc", "default key names")
	_check(InputPrompts.key_name(KEY_BRACKETLEFT) == "[" and InputPrompts.key_name(KEY_KP_5) == "Num5", "punctuation and keypad names")
	_check(InputPrompts.key_name(KEY_VOLUMEDOWN).length() <= InputPrompts.MAX_NAME, "long key names are cut")
	settings.rebind_keyboard(&"move_up", KEY_T)
	_check(InputPrompts.label([&"move_up"]) == "T", "a remapped key shows at once")
	settings.reset_defaults()
	var pads := InputMap.action_get_events(&"ui_cancel").filter(func(event: InputEvent) -> bool: return event is InputEventJoypadButton)
	_check(pads.size() == 1 and pads[0].button_index == JOY_BUTTON_B, "ui_cancel holds B once after repeated resets")
	_check(InputPrompts.result_retry_label() == "R" and InputPrompts.result_title_label() == "Enter", "default results keys")
	settings.rebind_keyboard(&"reset_lab", KEY_ENTER)
	_check(InputPrompts.result_retry_label() == "Enter" and InputPrompts.result_title_label() != "Enter", "Enter as retry is not also offered as title")
	settings.reset_defaults()

func _devices() -> void:
	var service := root.get_node("PromptService")
	var counter := [0]
	var count := func() -> void: counter[0] += 1
	service.changed.connect(count)
	await _button(JOY_BUTTON_DPAD_LEFT)
	_check(InputPrompts.gamepad and counter[0] == 1, "a pad button switches prompts")
	_check(InputPrompts.label([&"move_up"]) == "↑" and InputPrompts.label([&"jump"]) == "A", "pad names")
	_check(InputPrompts.result_retry_label() == "Select" and InputPrompts.result_title_label() == "Start", "pad results keys")
	await _stick(0.2)
	await _key(KEY_F5)
	await _stick(0.2)
	_check(not InputPrompts.gamepad and counter[0] == 2, "stick drift does not switch prompts")
	await _stick(1.0)
	_check(InputPrompts.gamepad, "a stick push switches prompts")
	await _stick(0.0)
	await _key(KEY_F5)
	service.changed.disconnect(count)

# --- menus --------------------------------------------------------------------

func _menus() -> void:
	await _open(TITLE)
	var menu: SettingsMenu = current_scene.settings_menu
	_check(current_scene._controls_hint() == "↑ / ↓ 选择    空格 确认", "title hint: " + current_scene._controls_hint())
	settings.rebind_keyboard(&"jump", KEY_T)
	_check(current_scene._controls_hint().ends_with("T 确认"), "title hint follows jump")
	settings.reset_defaults()
	await _button(JOY_BUTTON_START)
	await _ticks(20)
	_check(menu.is_menu_open(), "Start opens settings from the title")
	_check(current_scene._controls_hint().ends_with("A 确认"), "title hint follows the pad")
	menu.select_row(4)
	await _button(JOY_BUTTON_A)
	_check(menu.is_capturing_binding(), "A starts key capture")
	await _button(JOY_BUTTON_B)
	_check(not menu.is_capturing_binding() and menu.is_menu_open(), "B leaves key capture")
	await _button(JOY_BUTTON_B)
	await _ticks(20)
	_check(not menu.is_menu_open(), "B closes the settings menu as its help line says")
	# E turns pages in settings, so it can never be the confirm key there.
	settings.rebind_keyboard(&"jump", KEY_E)
	await _key(KEY_F5)
	_check(InputPrompts.label([&"jump", &"ui_accept"], SettingsMenu.CLAIMED_BEFORE_CONFIRM) == "Enter", "settings confirm skips the page keys")
	settings.reset_defaults()

func _terminal() -> void:
	await _open("res://scenes/interaction_lab.tscn")
	var terminal: InteractionTerminal
	for child in current_scene.get_children():
		if child is InteractionTerminal and child.teleport: terminal = child
	# By default Enter also pauses, and here that means close.
	_check(terminal._buttons().confirm == "空格" and terminal._buttons().cancel == "Esc", "terminal keys")
	var text := terminal.message.format(terminal._buttons())
	_check(text.contains("按 空格 返回训练入口；Esc 取消") and not text.contains("{"), "terminal message names the keys")
	await _button(JOY_BUTTON_DPAD_LEFT)
	_check(terminal._buttons().confirm == "A" and terminal._buttons().cancel == "B", "terminal pad buttons")
	current_scene.player.position = terminal.position
	await _ticks(10)
	await _button(JOY_BUTTON_DPAD_UP)
	_check(terminal._opened, "D-pad up opens the terminal")
	await _button(JOY_BUTTON_B)
	_check(not terminal._opened and not paused and current_scene.player.position.x > 600, "B closes the terminal without teleporting")
	await _key(KEY_F5)

# --- results screens ----------------------------------------------------------

func _results(path: String, retry: StringName) -> void:
	for key: Key in [settings.get_keyboard_binding(retry), KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE]:
		settings.reset_defaults()
		settings.rebind_keyboard(retry, key)
		await _cleared(path)
		await _expect_scene(_key.bind(key), path, "%s retry on %s" % [path.get_file(), InputPrompts.key_name(key)])
	settings.reset_defaults()
	await _cleared(path)
	await _expect_scene(_key.bind(KEY_ENTER), TITLE, path.get_file() + " Enter returns to title")
	await _cleared(path)
	await _expect_scene(_button.bind(JOY_BUTTON_START), TITLE, path.get_file() + " Start returns to title")
	await _cleared(path)
	var pad_retry := JOY_BUTTON_X if path == FOUNDRY else JOY_BUTTON_BACK
	await _expect_scene(_button.bind(pad_retry), path, path.get_file() + " pad retry")
	if path != FOUNDRY:
		# Attack is still being mashed when the factory boss falls.
		await _cleared(path)
		var before := current_scene.get_instance_id()
		await _button(JOY_BUTTON_X)
		_check(current_scene.get_instance_id() == before, path.get_file() + " ignores attack on the results")
	await _key(KEY_F5)

func _cleared(path: String) -> void:
	await _open(path)
	current_scene.clear = true
	if path == FOUNDRY: current_scene._show_results()
	await process_frame

func _expect_scene(press: Callable, path: String, what: String) -> void:
	var before := current_scene.get_instance_id()
	await press.call()
	_check(current_scene.get_instance_id() != before and current_scene.scene_file_path == path,
		"%s -> %s" % [what, current_scene.scene_file_path])
	paused = false

# --- 240 px layouts -----------------------------------------------------------

func _widths() -> void:
	var keys := _bindable_keys()
	_check(keys.size() > 120, "only %d keys were checked" % keys.size())
	for entry: Array in Map.ZONES:
		_check(5 + UI.width_of("00/15 " + entry[0], 9) <= 98, "zone name reaches the tip: " + entry[0])
	await _open(REPAIR)
	var stage: Node = current_scene
	var widest := InputPrompts.key_name(keys[0])
	for key in keys:
		if UI.width_of(InputPrompts.key_name(key), 9) > UI.width_of(widest, 9): widest = InputPrompts.key_name(key)
	print("PROMPT WIDEST %s %.0f px" % [widest, UI.width_of(widest, 9)])
	# Tips that carry no key must fit beside the widest back hint.
	var narrow: float = 236.0 - ceilf(UI.width_of(widest + " 返回", 9)) - stage.TIP_X - 4
	for zone in Map.ZONES.size():
		stage._enter(zone)
		for exit in [false, true] if zone < Map.ZONES.size() - 1 else [false]:
			stage.passage.near_exit = exit
			var tip := UI.fit(stage._tips(), narrow, 9)
			_check(UI.width_of(tip, 9) <= narrow, "zone %02d tip %s is wider than %.0f px" % [zone + 1, tip, narrow])
	stage.zone = 9
	stage.passage.near_exit = false
	stage.player.position.y = 100
	var shortened := 0
	for key in keys:
		settings.reset_defaults()
		settings.rebind_keyboard(&"pause", key)
		var name := InputPrompts.label([&"pause"])
		_check(name == InputPrompts.key_name(key), "pause shows " + name)
		var room: float = 236.0 - ceilf(UI.width_of(name + " 返回", 9)) - stage.TIP_X - 4
		var tips: Array[String] = stage._tips()
		_check(UI.width_of(UI.fit(tips, room, 9), 9) <= room, "top bar overlaps with pause on " + name)
		settings.reset_defaults()
		settings.rebind_keyboard(&"reset_lab", key)
		_check(UI.width_of("%s 重试    %s 返回标题" % [InputPrompts.result_retry_label(), InputPrompts.result_title_label()], 9) <= 160, "factory results with retry on " + name)
		settings.reset_defaults()
		settings.rebind_keyboard(&"move_down", key)
		if not UI.fit(stage._tips(), 97, 9).ends_with("穿过传送带"): shortened += 1
	print("PROMPT KEYS %d, drop tip shortened for %d" % [keys.size(), shortened])
	settings.reset_defaults()
	var room: float = 236.0 - ceilf(UI.width_of("Esc 返回", 9)) - stage.TIP_X - 4
	_check(UI.fit(stage._tips(), room, 9) == "S＋空格 穿过传送带", "default drop tip")
	await _button(JOY_BUTTON_DPAD_LEFT)
	_check(UI.fit(stage._tips(), room, 9) == "↓＋A 穿过传送带", "pad drop tip")
	await _key(KEY_F5)
	# Worst case for the lines that name keys. Esc and the page keys are fixed.
	var w := widest
	for line: Array in [
		["%s / %s 选择    %s 确认" % [w, w, w], 220, 8],
		["%s 继续 / Esc 关闭" % w, 208, 8],
		["按 %s 返回训练入口；Esc 取消。" % w, 208, 10],
		["单向平台：%s＋%s 穿降。" % [w, w], 208, 10],
		["LB / RB 翻页   %s 确认   Esc 返回" % w, 216, 9],
		["左右选择   %s 确认   Esc 取消" % w, 180, 9],
		["%s 重开    %s 返回标题" % [w, w], 164, 9],
		["%s  返回标题      %s  再挑战" % [w, w], 184, 9],
		["向右到达灯塔    %s 返回" % w, 224, 9],
		["按 %s 爬梯，击中高处开关" % w, 224, 8],
	]:
		_check(UI.width_of(line[0], line[2]) <= line[1], "%s is %.0f px, limit %d" % [line[0], UI.width_of(line[0], line[2]), line[1]])

func _bindable_keys() -> Array[Key]:
	var keys: Array[Key] = []
	for code in range(KEY_SPACE, 0x7f):
		if String.chr(code).to_upper() == String.chr(code): keys.append(code as Key)
	# Named keys: editing, arrows, modifiers, F1 to F35, media, then the keypad.
	for code in range(0x400001, 0x40001c): keys.append(code as Key)
	for code in range(0x40001c, 0x40003f): keys.append(code as Key)
	for code in [KEY_MENU, KEY_HYPER, KEY_HELP, KEY_BACK, KEY_FORWARD, KEY_STOP, KEY_REFRESH,
			KEY_VOLUMEDOWN, KEY_VOLUMEMUTE, KEY_VOLUMEUP, KEY_MEDIAPLAY, KEY_MEDIASTOP, KEY_MEDIAPREVIOUS,
			KEY_MEDIANEXT, KEY_MEDIARECORD, KEY_HOMEPAGE, KEY_FAVORITES, KEY_SEARCH, KEY_STANDBY,
			KEY_OPENURL, KEY_LAUNCHMAIL, KEY_LAUNCHMEDIA, KEY_JIS_EISU, KEY_JIS_KANA, KEY_YEN, KEY_SECTION]:
		keys.append(code)
	for code in range(KEY_KP_MULTIPLY, KEY_KP_9 + 1): keys.append(code as Key)
	return keys.filter(func(code: Key) -> bool: return not OS.get_keycode_string(code).is_empty())

# --- input --------------------------------------------------------------------

func _open(path: String) -> void:
	paused = false
	change_scene_to_file(path)
	await _ticks(6)

func _ticks(count: int) -> void:
	for i in count: await physics_frame

func _tap(event: InputEvent) -> void:
	event.pressed = true
	Input.parse_input_event(event)
	await _ticks(3)
	var release := event.duplicate()
	release.pressed = false
	Input.parse_input_event(release)
	await _ticks(3)

func _key(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	await _tap(event)

func _button(button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	await _tap(event)

func _stick(value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = value
	Input.parse_input_event(event)
	await _ticks(2)
