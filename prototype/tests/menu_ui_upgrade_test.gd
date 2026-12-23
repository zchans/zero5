extends SceneTree

const INITIAL_MENU_SCENE := preload("res://scenes/initial_menu.tscn")
const INTERACTION_LAB_SCENE := preload("res://scenes/interaction_lab.tscn")
const SKYWAY_SCENE := preload("res://scenes/skyway.tscn")
const REPAIR_LAB_SCENE := preload("res://scenes/repair_lab.tscn")
const FactoryMap := preload("res://scripts/runtime/factory_map.gd")
const ArchiveCatalog := preload("res://scripts/runtime/archive_data.gd")
const MenuArt := preload("res://scripts/runtime/rmz_menu_art.gd")

const TEST_CONFIG := "user://menu_ui_upgrade_test.cfg"
const TEST_SAVE := "user://menu_ui_upgrade_test.json"

var failures: Array[String] = []
var checks := 0
var settings: Node
var session: Node


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	settings = root.get_node("SettingsService")
	session = root.get_node("SessionService")
	settings.config_path = TEST_CONFIG
	settings.reset_defaults()
	settings.save()
	session.save_path = TEST_SAVE
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	ArchiveCatalog.reset_runtime_state()

	await _test_archive_catalog_and_reader()
	await _test_title_menu_and_mouse()
	await _test_pause_menu_upgrades()
	await _test_stage_pause_integration()

	paused = false
	settings.reset_defaults()
	ArchiveCatalog.reset_runtime_state()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_CONFIG))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	await root.get_node("SoundService").release_audio()

	if failures.is_empty():
		print("MENU_UI_UPGRADE_TEST: PASS checks=%d" % checks)
		quit(0)
	else:
		for failure in failures:
			push_error("FAIL: " + failure)
		push_error("MENU_UI_UPGRADE_TEST: %d failure(s)" % failures.size())
		quit(1)


func _test_archive_catalog_and_reader() -> void:
	var cats := ArchiveCatalog.categories()
	_check(cats.size() == 4, "archive defines 4 categories")
	_check(ArchiveCatalog.total_count() >= 13, "archive ships with >= 13 built-in materials")
	_check(ArchiveCatalog.unread_count() == ArchiveCatalog.total_count(), "all archive materials start unread")

	settings.rebind_keyboard(&"jump", KEY_T)
	var formatted := ArchiveCatalog.format_text("按 {jump} 跳跃")
	_check(formatted == "按 T 跳跃", "archive format_text tracks rebound keys: " + formatted)
	settings.reset_defaults()

	var before_comms := ArchiveCatalog.entries_for_category("comms").size()
	ArchiveCatalog.record_terminal("测试记录终端", "第一行内容。\n第二行内容。")
	_check(ArchiveCatalog.entries_for_category("comms").size() == before_comms + 1, "record_terminal appends new terminal entry to comms")
	ArchiveCatalog.record_terminal("测试记录终端", "更新后第一行。\n更新后第二行。")
	_check(ArchiveCatalog.entries_for_category("comms").size() == before_comms + 1, "record_terminal deduplicates by title")

	var reader := preload("res://scripts/runtime/archive_reader.gd").new()
	root.add_child(reader)
	await process_frame
	reader.open_reader(0)
	_check(reader.is_reader_open() and not reader.is_reading_entry(), "archive reader opens in list mode")
	_check(reader.current_category_index() == 0, "archive reader starts on requested category")

	_send_key(reader, KEY_E)
	_check(reader.current_category_index() == 1, "E switches to next archive category")
	_send_key(reader, KEY_Q)
	_check(reader.current_category_index() == 0, "Q switches back to previous archive category")

	var entry_id := reader.current_entry_id()
	_check(not entry_id.is_empty() and not ArchiveCatalog.is_read(entry_id), "selected archive entry starts unread")
	_send_action(reader, &"ui_accept")
	_check(reader.is_reading_entry(), "confirm enters reading mode")
	_check(ArchiveCatalog.is_read(entry_id), "opening entry marks it as read")
	_check(reader.current_page_index() == 0 and reader.current_page_count() >= 1, "reading mode starts on page 0")
	if reader.current_page_count() > 1:
		_send_action(reader, &"move_right")
		_check(reader.current_page_index() == 1, "right advances archive page")
		_send_action(reader, &"move_left")
		_check(reader.current_page_index() == 0, "left returns to previous archive page")

	_send_action(reader, &"ui_cancel")
	_check(reader.is_reader_open() and not reader.is_reading_entry(), "cancel in reading mode returns to list without closing reader")
	_send_action(reader, &"ui_cancel")
	_check(not reader.is_reader_open(), "cancel in list mode closes archive reader")
	reader.queue_free()
	await process_frame


func _test_title_menu_and_mouse() -> void:
	var title: Node2D = INITIAL_MENU_SCENE.instantiate()
	root.add_child(title)
	current_scene = title
	await process_frame
	await _ticks(2)

	var archive_idx: int = title.MENU_SCENES.size()
	_check(title.MENU_ITEMS[archive_idx] == "资料档案", "title exposes 资料档案 entry right after scenes")
	_check(title.MENU_ITEMS[archive_idx + 1] == "设置", "title exposes 设置 entry after 资料档案")
	_check(title.MENU_ITEMS[title.MENU_ITEMS.size() - 1] == "退出游戏", "退出游戏 remains final title item")

	# Opening Archive from title screen.
	title.selected_index = archive_idx
	title._activate_selection()
	_check(title.archive_reader.is_reader_open(), "activating 资料档案 opens title ArchiveReader")
	# While archive is open, title ignores up/down navigation.
	var before_idx: int = title.selected_index
	_send_action(title, &"move_down")
	_check(title.selected_index == before_idx, "title ignores navigation while ArchiveReader is open")
	title.archive_reader.close_reader()
	_check(not title.archive_reader.is_reader_open(), "closing ArchiveReader returns control to title")

	# Mouse hover on enabled row moves selection accurately; disabled row 0 is ignored.
	title.selected_index = 1
	title._scroll_top = 0
	var motion_disabled := InputEventMouseMotion.new()
	motion_disabled.position = Vector2(50, 40)
	title._input(motion_disabled)
	_check(title.selected_index == 1, "hovering disabled 继续游戏 row does not select it")

	var motion_row2 := InputEventMouseMotion.new()
	motion_row2.position = Vector2(50, 35 + 2 * 12 + 5)
	title._input(motion_row2)
	_check(title.selected_index == 2, "hovering row 2 moves title cursor accurately")

	title.queue_free()
	current_scene = null
	await process_frame


func _test_pause_menu_upgrades() -> void:
	var lab: Node2D = INTERACTION_LAB_SCENE.instantiate()
	root.add_child(lab)
	current_scene = lab
	await _ticks(3)

	var player: FeelPlayer = lab.player
	var menu: SettingsMenu = lab.settings_menu

	# Terminal interaction records itself into ArchiveData.
	var terminal: InteractionTerminal
	for child in lab.get_children():
		if child is InteractionTerminal and not child.teleport:
			terminal = child
			break
	_check(terminal != null, "interaction lab has a non-teleport terminal")
	if terminal != null:
		player.global_position = terminal.global_position
		await _ticks(3)
		terminal.activate()
		terminal._close()
		var comms := ArchiveCatalog.entries_for_category("comms")
		var found := false
		for entry: Dictionary in comms:
			if String(entry.get("title", "")) == terminal.title:
				found = true
				break
		_check(found, "interacting with world terminal records its log into ArchiveData")

	# Open pause menu.
	lab.manual_paused = true
	paused = true
	menu.open_menu()
	await _ticks(20)
	_check(menu.current_page_index() == SettingsMenu.PAGE_EQUIP, "in-game pause opens on EQUIP")

	# EQUIP: Left/Right on Row 3 ("继续游戏") must NOT close the menu.
	menu.select_row(3)
	_send_action(menu, &"move_right")
	await _ticks(2)
	_check(menu.is_menu_open() and not menu.is_transitioning(), "right on EQUIP row 3 does not close the menu")

	# EQUIP: Left/Right on Row 2 toggles Loadout A/B.
	var before_loadout := menu.active_loadout_id()
	menu.select_row(2)
	_send_action(menu, &"move_right")
	_check(menu.active_loadout_id() != before_loadout, "right on EQUIP row 2 toggles A/B loadout")

	# SUPPLIES: P-Tank usage heals missing HP accurately, Row 2 opens embedded ArchiveReader.
	menu.set_page(SettingsMenu.PAGE_SUPPLIES)
	await _ticks(20)
	player.hp = 10
	session.tank_energy = 12
	menu.select_row(0)
	menu._activate_current()
	_check(player.hp == FeelTuning.MAX_HP and session.tank_energy == 6, "P-tank heals only missing HP and preserves surplus energy")

	menu.select_row(2)
	menu._activate_current()
	_check(menu.is_archive_open(), "SUPPLIES row 2 opens embedded ArchiveReader")
	# While archive is open, Q/E must NOT slide SettingsMenu behind it.
	_send_key(menu, KEY_E)
	_check(menu.current_page_index() == SettingsMenu.PAGE_SUPPLIES and not menu.is_transitioning(), "SettingsMenu ignores input while ArchiveReader is open")
	menu.archive_reader.close_reader()
	_check(not menu.is_archive_open(), "closing ArchiveReader returns to SettingsMenu SUPPLIES")

	# CONTROL: Human-readable key names (e.g., '[' instead of 'BRACKETLEFT').
	menu.set_page(SettingsMenu.PAGE_CONTROL)
	await _ticks(20)
	settings.rebind_keyboard(&"jump", KEY_BRACKETLEFT)
	var disp: String = menu._binding_text(&"jump")
	_check(disp == "[", "CONTROL page formats punctuation cleanly via InputPrompts.key_name (got %s)" % disp)
	settings.reset_defaults()

	# SYSTEM: Left/Right toggles assist_jump on Row 3.
	menu.set_page(SettingsMenu.PAGE_SYSTEM)
	await _ticks(20)
	var before_assist := bool(settings.get("assist_jump"))
	menu.select_row(3)
	_send_action(menu, &"move_right")
	_check(bool(settings.get("assist_jump")) != before_assist, "right on SYSTEM row 3 toggles assist_jump")
	settings.reset_defaults()

	# Close menu cleanly.
	menu.close_menu()
	await _ticks(20)
	_check(not menu.is_menu_open() and not paused, "pause menu closes cleanly")

	lab.queue_free()
	current_scene = null
	await process_frame


func _test_stage_pause_integration() -> void:
	# Skyway pause menu integration.
	session.tank_energy = 7
	session.crystals = 3
	var sky: Node2D = SKYWAY_SCENE.instantiate()
	root.add_child(sky)
	current_scene = sky
	await _ticks(3)
	_check(sky.settings_menu != null and not sky.settings_menu.is_menu_open(), "skyway attaches SettingsMenu")
	sky._unhandled_input(_action_event(&"pause"))
	_check(paused and sky.manual_paused and sky.settings_menu.is_menu_open(), "pause in skyway opens SettingsMenu instead of quitting")
	await _ticks(20)
	sky.settings_menu.close_menu()
	await _ticks(20)
	_check(not paused and not sky.manual_paused and not sky.settings_menu.is_menu_open(), "closing skyway pause menu resumes gameplay")
	_check(session.tank_energy == 7 and session.crystals == 3, "skyway pause does not mutate SessionService")
	sky.queue_free()
	current_scene = null
	await process_frame

	# Repair Factory pause menu integration (when local assets exist).
	if FactoryMap.available():
		var factory: Node2D = REPAIR_LAB_SCENE.instantiate()
		root.add_child(factory)
		current_scene = factory
		await _ticks(3)
		_check(factory.settings_menu != null and not factory.settings_menu.is_menu_open(), "repair_lab attaches SettingsMenu")
		factory._unhandled_input(_action_event(&"pause"))
		_check(paused and factory.manual_paused and factory.settings_menu.is_menu_open(), "pause in repair_lab opens SettingsMenu")
		await _ticks(20)
		factory.settings_menu.close_menu()
		await _ticks(20)
		_check(not paused and not factory.manual_paused and not factory.settings_menu.is_menu_open(), "closing repair_lab pause menu resumes gameplay")
		_check(session.tank_energy == 7 and session.crystals == 3, "repair_lab pause does not mutate SessionService")
		factory.queue_free()
		current_scene = null
		await process_frame


func _action_event(action: StringName) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


func _send_action(target: Node, action: StringName) -> void:
	target._input(_action_event(action))


func _send_key(target: Node, keycode: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = true
	target._input(event)


func _ticks(count: int) -> void:
	for _i in count:
		await physics_frame
	await process_frame


func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
