extends SceneTree

const FERRIC_SCENE := preload("res://scenes/ferric_slice.tscn")
const TEST_CONFIG_PATH := "user://rockman_zero5_rmz3_menu_contract_test.cfg"
const PAGE_NAMES := ["EQUIP", "SUPPLIES", "CONTROL", "SYSTEM", "AUDIO"]
const TRANSITION_FRAME_MIN := 15
const TRANSITION_FRAME_MAX := 18

var failures := 0
var stage: Node2D
var settings: Node
var close_signal_count := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	_release_actions()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_CONFIG_PATH))
	settings = root.get_node("SettingsService")
	settings.config_path = TEST_CONFIG_PATH
	settings.reset_defaults()
	settings.save()

	stage = FERRIC_SCENE.instantiate()
	root.add_child(stage)
	await process_frame
	await _wait_physics(2)

	var menu: SettingsMenu = stage.settings_menu
	if not is_instance_valid(menu):
		_check(false, "stage creates a valid RMZ3 settings menu")
		await _cleanup()
		push_error("RMZ3_MENU_CONTRACT_TEST: %d failure(s)" % failures)
		quit(1)
		return
	if not _preflight(menu):
		await _cleanup()
		push_error("RMZ3_MENU_CONTRACT_TEST: %d failure(s)" % failures)
		quit(1)
		return
	await _test_open_transition(menu)
	await _test_five_page_cycle(menu)
	await _test_weapon_selector(menu)
	await _test_keyboard_capture_and_conflict(menu)
	await _test_audio_extension(menu)
	await _test_close_transition(menu)

	await _cleanup()

	if failures == 0:
		print("RMZ3_MENU_CONTRACT_TEST: PASS")
		quit(0)
	else:
		push_error("RMZ3_MENU_CONTRACT_TEST: %d failure(s)" % failures)
		quit(1)


func _test_open_transition(menu: SettingsMenu) -> void:
	_check(not menu.is_menu_open() and not menu.visible, "RMZ3 menu starts closed")
	stage._open_settings_menu()
	_check(stage.manual_paused and paused, "opening the menu pauses gameplay immediately")
	_check(menu.is_menu_open() and menu.visible, "opening exposes the full 240x160 menu")
	_check(_is_transitioning(menu), "opening starts the original-style fade transition")
	var frame_count := await _wait_for_transition(menu)
	_check(
		frame_count >= TRANSITION_FRAME_MIN and frame_count <= TRANSITION_FRAME_MAX,
		"opening fade completes in the 16-Tick scheduling window (observed %d frames)" % frame_count
	)
	_check(menu.current_page_index() == 0 and menu.current_page_name() == PAGE_NAMES[0], "opening transition finishes on Equipment")


func _test_five_page_cycle(menu: SettingsMenu) -> void:
	for expected_page in range(1, PAGE_NAMES.size()):
		_send_key(menu, KEY_E)
		_check(_is_transitioning(menu), "R/PageDown starts a slide toward %s" % PAGE_NAMES[expected_page])
		var frame_count := await _wait_for_transition(menu)
		_check(
			frame_count >= TRANSITION_FRAME_MIN and frame_count <= TRANSITION_FRAME_MAX,
			"page slide to %s uses the 16-Tick scheduling window (observed %d frames)" % [PAGE_NAMES[expected_page], frame_count]
		)
		_check(
			menu.current_page_index() == expected_page and menu.current_page_name() == PAGE_NAMES[expected_page],
			"R/PageDown reaches %s" % PAGE_NAMES[expected_page]
		)

	_send_key(menu, KEY_E)
	await _wait_for_transition(menu)
	_check(menu.current_page_index() == 0, "R/PageDown wraps AUDIO to EQUIP")
	_send_key(menu, KEY_Q)
	await _wait_for_transition(menu)
	_check(menu.current_page_index() == 4 and menu.current_page_name() == "AUDIO", "L/PageUp wraps EQUIP to AUDIO")
	await _go_to_page(menu, 0)

	_send_key(menu, KEY_E)
	_send_key(menu, KEY_E)
	var buffered_frames := await _wait_for_transition(menu, 40)
	_check(menu.current_page_index() == 2 and menu.current_page_name() == "CONTROL", "rapid double page input advances twice instead of dropping the second press")
	_check(buffered_frames >= TRANSITION_FRAME_MIN * 2 and buffered_frames <= TRANSITION_FRAME_MAX * 2, "buffered page input completes as two scheduled transitions")
	await _go_to_page(menu, 0)


func _test_weapon_selector(menu: SettingsMenu) -> void:
	settings.reset_defaults()
	menu.bind_settings(settings)
	await _go_to_page(menu, 0)
	menu.select_row(0)
	_send_action(menu, &"ui_accept")
	_check(_weapon_selector_open(menu), "confirming MAIN opens the second-level weapon selector")
	_check(_selected_weapon(menu) == "saber", "weapon selector starts on the equipped Main weapon")

	_send_action(menu, &"move_right")
	_check(_selected_weapon(menu) == "buster", "selector advances only to an unlocked weapon")
	for _step in 4:
		_send_action(menu, &"move_right")
		_check(_selected_weapon(menu) in ["saber", "buster"], "locked Rod and Shield cannot receive selector focus")
	var selector_steps := 0
	while _selected_weapon(menu) != "buster" and selector_steps < 4:
		_send_action(menu, &"move_right")
		selector_steps += 1
	_check(_selected_weapon(menu) == "buster", "Buster remains reachable while locked weapons are skipped")
	_send_action(menu, &"ui_accept")
	_check(not _weapon_selector_open(menu), "confirming a weapon closes the second-level selector")
	_check(
		settings.get_loadout_weapon("A", "main") == "buster"
			and settings.get_loadout_weapon("A", "sub") == "saber",
		"equipping the occupied Sub weapon swaps Main and Sub"
	)

	menu.select_row(0)
	_send_action(menu, &"ui_accept")
	_send_action(menu, &"move_right")
	_send_action(menu, &"ui_cancel")
	_check(not _weapon_selector_open(menu) and menu.is_menu_open(), "Sub/Cancel backs out of weapon selection without closing the menu")
	_check(
		settings.get_loadout_weapon("A", "main") == "buster"
			and settings.get_loadout_weapon("A", "sub") == "saber",
		"cancelling weapon selection leaves equipment unchanged"
	)


func _test_keyboard_capture_and_conflict(menu: SettingsMenu) -> void:
	settings.reset_defaults()
	menu.bind_settings(settings)
	await _go_to_page(menu, 2)
	var jump_row := SettingsMenu.CONTROL_ACTIONS.find(&"jump")
	var dash_row := SettingsMenu.CONTROL_ACTIONS.find(&"dash")
	_check(jump_row >= 0 and dash_row >= 0, "PC control page exposes Jump and Dash rows")
	if jump_row < 0 or dash_row < 0:
		return

	menu.select_row(jump_row)
	_send_action(menu, &"ui_accept")
	_check(menu.is_capturing_binding() and menu.captured_action_name() == &"jump", "confirming Jump enters keyboard capture")
	_send_key(menu, KEY_T)
	_check(not menu.is_capturing_binding() and settings.get_keyboard_bindings(&"jump") == [KEY_T], "captured key replaces Jump's keyboard binding")

	menu.select_row(dash_row)
	_send_action(menu, &"ui_accept")
	_send_key(menu, KEY_T)
	_check(settings.get_keyboard_bindings(&"dash") == [KEY_T], "captured conflicting key moves to Dash")
	_check(settings.get_keyboard_binding(&"jump") == KEY_C, "the displaced Jump action receives Dash's previous key")

	menu.select_row(jump_row)
	_send_action(menu, &"ui_accept")
	_send_key(menu, KEY_ESCAPE)
	_check(not menu.is_capturing_binding() and menu.is_menu_open(), "Escape cancels key capture without closing the menu")
	_check(settings.get_keyboard_binding(&"jump") == KEY_C, "cancelled capture preserves the existing binding")


func _test_audio_extension(menu: SettingsMenu) -> void:
	settings.reset_defaults()
	menu.bind_settings(settings)
	await _go_to_page(menu, 4)
	menu.select_row(1)
	var before := float(settings.get_volume("Music"))
	_send_action(menu, &"move_left")
	var lowered := float(settings.get_volume("Music"))
	_check(is_equal_approx(lowered, maxf(0.0, before - 0.05)), "PC Audio page changes Music in five-percent steps")
	_send_action(menu, &"ui_accept")
	_check(is_zero_approx(settings.get_volume("Music")), "confirm toggles the selected audio bus off")
	_send_action(menu, &"ui_accept")
	_check(is_equal_approx(settings.get_volume("Music"), lowered), "confirm restores the previous audible volume")


func _test_close_transition(menu: SettingsMenu) -> void:
	close_signal_count = 0
	menu.close_requested.connect(func() -> void: close_signal_count += 1)
	_send_key(menu, KEY_ESCAPE)
	_check(_is_transitioning(menu), "Pause/Cancel starts the closing fade")
	_check(menu.visible and paused and stage.manual_paused, "gameplay remains paused during the closing fade")
	_send_key(menu, KEY_ESCAPE)
	var frame_count := await _wait_for_transition(menu)
	_check(
		frame_count >= TRANSITION_FRAME_MIN and frame_count <= TRANSITION_FRAME_MAX,
		"closing fade completes in the 16-Tick scheduling window (observed %d frames)" % frame_count
	)
	await process_frame
	_check(not menu.is_menu_open() and not menu.visible, "menu hides after its closing transition")
	_check(close_signal_count == 1, "closing emits exactly one close request")
	_check(not stage.manual_paused and not paused, "stage resumes only after the closing transition")


func _go_to_page(menu: SettingsMenu, page_index: int) -> void:
	menu.set_page(page_index)
	await _wait_for_transition(menu)
	_check(menu.current_page_index() == page_index, "test navigation reached page %d" % page_index)


func _preflight(menu: SettingsMenu) -> bool:
	var methods: Array[StringName] = [
		&"is_transitioning",
		&"weapon_selector_open",
		&"selected_weapon",
	]
	var complete := true
	for method: StringName in methods:
		if menu.has_method(method):
			continue
		complete = false
		_check(false, "RMZ3 menu exposes %s()" % method)
	return complete


func _is_transitioning(menu: SettingsMenu) -> bool:
	return bool(menu.call(&"is_transitioning"))


func _weapon_selector_open(menu: SettingsMenu) -> bool:
	return bool(menu.call(&"weapon_selector_open"))


func _selected_weapon(menu: SettingsMenu) -> String:
	return String(menu.call(&"selected_weapon"))


func _wait_for_transition(menu: SettingsMenu, maximum_frames: int = 30) -> int:
	var frame_count := 0
	while _is_transitioning(menu) and frame_count < maximum_frames:
		await physics_frame
		frame_count += 1
	_check(not _is_transitioning(menu), "menu transition finishes within %d process frames" % maximum_frames)
	return frame_count


func _send_action(menu: SettingsMenu, action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	menu._input(event)


func _send_key(menu: SettingsMenu, keycode: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.pressed = true
	menu._input(event)


func _release_actions() -> void:
	for action: StringName in [
		&"move_left", &"move_right", &"move_up", &"move_down", &"jump",
		&"main_attack", &"sub_attack", &"dash", &"pause", &"switch_loadout",
	]:
		if InputMap.has_action(action):
			Input.action_release(action)


func _cleanup() -> void:
	_release_actions()
	paused = false
	if is_instance_valid(stage):
		stage.queue_free()
		await process_frame
	if is_instance_valid(settings):
		settings.reset_defaults()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_CONFIG_PATH))


func _wait_physics(ticks: int) -> void:
	for _tick in ticks:
		await physics_frame


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		push_error("FAIL: " + label)
