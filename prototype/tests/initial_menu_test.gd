extends SceneTree

const INITIAL_MENU := preload("res://scenes/initial_menu.tscn")

var failures: Array[String] = []


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	root.get_node("SessionService").save_path = "user://initial_menu_test_missing.json"
	var menu: Variant = INITIAL_MENU.instantiate()
	root.add_child(menu)
	await process_frame
	_check(menu.selected_index == 1, "without a save title defaults to the foundry")
	_check(menu.MENU_SCENES[1] == "res://scenes/foundry.tscn", "full mission has its own entry")
	_send_action(menu, &"move_down")
	_check(menu.selected_index == 2, "down selects movement training")
	_send_action(menu, &"move_down")
	_check(menu.selected_index == 3, "down selects interaction training")
	_send_action(menu, &"move_down")
	_check(menu.selected_index == 4, "down selects existing Ferric slice")
	_send_action(menu, &"move_up")
	_check(menu.selected_index == 3, "up returns to interaction training")
	_send_action(menu, &"pause")
	_send_settings_action(menu.settings_menu, &"move_down")
	for _frame in 20:
		await physics_frame
	_check(menu.settings_menu.is_menu_open(), "pause shortcut opens title settings")
	_check(menu.settings_menu.current_page_name() == "CONTROL", "title settings opens controls rather than unusable equipment")
	_check(menu.settings_menu.selected_row() == 1, "input during opening is buffered")
	menu.settings_menu.close_menu()
	for _frame in 20:
		await physics_frame
	_check(not menu.settings_menu.is_menu_open(), "settings closes back to title")

	await root.get_node("SoundService").release_audio()
	if failures.is_empty():
		print("INITIAL MENU TEST PASS")
		quit(0)
		return
	for failure in failures:
		push_error(failure)
	quit(1)


func _send_action(menu: Variant, action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	menu._input(event)


func _send_settings_action(menu: Variant, action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	menu._input(event)


func _check(condition: bool, label: String) -> void:
	if not condition:
		failures.append(label)
