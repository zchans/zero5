extends SceneTree

const SETTINGS_STORE := preload("res://scripts/game_settings.gd")
const TEST_CONFIG_PATH := "user://rockman_zero5_game_settings_test.cfg"
const LEGACY_CONFIG_PATH := "user://rockman_zero5_game_settings_v1_test.cfg"

var failures := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_CONFIG_PATH))
	var settings = SETTINGS_STORE.new()
	_check(not settings.initialize(TEST_CONFIG_PATH), "missing configuration starts from defaults")
	_test_default_state(settings)
	_test_equipment(settings)
	_test_audio(settings)
	_test_input_rebinding(settings)
	_test_persistence(settings)
	_test_legacy_input_migration()
	_test_corrupt_configuration(settings)
	settings.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_CONFIG_PATH))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(LEGACY_CONFIG_PATH))

	if failures == 0:
		print("GAME_SETTINGS_TEST: PASS")
		quit(0)
	else:
		push_error("GAME_SETTINGS_TEST: %d failure(s)" % failures)
		quit(1)


func _test_default_state(settings) -> void:
	_check(settings.get_active_loadout() == "A", "loadout A starts active")
	_check(settings.get_loadout_weapon("A", "main") == "saber", "loadout A main defaults to Saber")
	_check(settings.get_loadout_weapon("A", "sub") == "buster", "loadout A sub defaults to Buster")
	_check(settings.get_loadout_weapon("B", "main") == "buster", "loadout B main defaults to Buster")
	_check(settings.get_loadout_weapon("B", "sub") == "saber", "loadout B sub defaults to Saber")
	_check(settings.get_volume("Master") == 1.0, "Master volume defaults to one")
	_check(settings.get_volume("music") == 1.0, "audio bus queries are case insensitive")

	for action: StringName in SETTINGS_STORE.ACTION_NAMES:
		_check(InputMap.has_action(action), "%s action is registered" % action)
		_check(_action_keyboard_count(action) > 0, "%s has a keyboard binding" % action)
	# Arrows move, Z jumps, C dashes, X swings the main weapon, S fires the other.
	var wanted := {&"move_left": [KEY_LEFT], &"move_right": [KEY_RIGHT], &"move_up": [KEY_UP], &"move_down": [KEY_DOWN],
		&"jump": [KEY_Z], &"dash": [KEY_C], &"main_attack": [KEY_X], &"sub_attack": [KEY_S]}
	for action: StringName in wanted:
		_check(settings.get_keyboard_bindings(action) == wanted[action] and _action_keyboard_count(action) == 1 and _action_has_key(action, wanted[action][0]), "%s has its default key" % action)
	_check(_action_has_joy_axis(&"move_up", JOY_AXIS_LEFT_Y, -1.0), "menu up supports the left stick")
	_check(_action_has_joy_button(&"move_down", JOY_BUTTON_DPAD_DOWN), "menu down supports the d-pad")
	_check(_action_has_key(&"switch_loadout", KEY_Q), "loadout switch defaults to Q")
	_check(_action_has_joy_button(&"switch_loadout", JOY_BUTTON_BACK), "loadout switch defaults to controller Back")
	_check(not _has_any_joypad_event(&"reset_lab"), "reset_lab remains keyboard-only")
	var legacy_reset := InputEventJoypadButton.new()
	legacy_reset.button_index = JOY_BUTTON_BACK
	InputMap.action_add_event(&"reset_lab", legacy_reset)
	settings.apply_input_map()
	_check(not _has_any_joypad_event(&"reset_lab"), "settings remove the prototype's legacy reset Back binding")


func _test_equipment(settings) -> void:
	_check(settings.set_loadout_weapon("A", "main", "buster"), "choosing the other weapon updates the slot")
	_check(settings.get_loadout_weapon("A", "main") == "buster", "selected weapon moves into the main slot")
	_check(settings.get_loadout_weapon("A", "sub") == "saber", "occupied weapon automatically swaps to the sub slot")
	_check(settings.get_loadout_weapon("A", "main") != settings.get_loadout_weapon("A", "sub"), "the two equipment slots stay mutually exclusive")
	_check(not settings.set_loadout_weapon("A", "main", "shield"), "unknown equipment is rejected")
	settings.loadouts[&"A"] = {&"main": &"saber", &"sub": &"future_weapon"}
	_check(settings.set_loadout_weapon("A", "main", "buster"), "a non-conflicting future loadout can replace one slot")
	_check(settings.get_loadout_weapon("A", "sub") == "future_weapon", "non-conflicting equipment leaves the other slot unchanged")
	settings.reset_defaults()
	_check(settings.set_active_loadout("B"), "active loadout can be changed")
	_check(settings.switch_active_loadout() == "A", "active loadout can be toggled")


func _test_audio(settings) -> void:
	var sfx_index := AudioServer.get_bus_index(&"SFX")
	if sfx_index >= 0:
		AudioServer.remove_bus(sfx_index)
	settings.apply_audio()
	sfx_index = AudioServer.get_bus_index(&"SFX")
	_check(sfx_index >= 0, "a missing SFX audio bus is created")
	_check(AudioServer.get_bus_send(sfx_index) == &"Master", "new audio buses feed the Master bus")
	_check(settings.set_volume("Music", 0.25), "Music volume can be changed")
	var music_index := AudioServer.get_bus_index(&"Music")
	_check(is_equal_approx(AudioServer.get_bus_volume_db(music_index), linear_to_db(0.25)), "linear Music volume is applied to AudioServer")
	_check(settings.set_volume("Master", -2.0), "volume setters clamp below zero")
	var master_index := AudioServer.get_bus_index(&"Master")
	_check(settings.get_volume("Master") == 0.0 and AudioServer.is_bus_mute(master_index), "zero Master volume mutes its bus")
	settings.set_volume("SFX", 3.0)
	_check(settings.get_volume("SFX") == 1.0, "volume setters clamp above one")


func _test_input_rebinding(settings) -> void:
	var main_attack_joy_before := _joypad_event_count(&"main_attack")
	_check(settings.rebind_keyboard(&"sub_attack", KEY_X), "keyboard controls can be rebound")
	_check(settings.get_keyboard_bindings(&"sub_attack") == [KEY_X], "rebind replaces only the selected keyboard binding")
	_check(settings.get_keyboard_binding(&"main_attack") == KEY_S, "a conflicting keyboard binding swaps actions")
	_check(_action_has_joy_button(&"main_attack", JOY_BUTTON_X), "main-attack controller binding survives keyboard rebind")
	_check(_joypad_event_count(&"main_attack") == main_attack_joy_before, "keyboard rebind does not duplicate controller events")
	_check(settings.binding_text(&"sub_attack") == OS.get_keycode_string(KEY_X), "binding text describes the current keyboard input")
	_check(not settings.rebind_keyboard(&"unknown_action", KEY_T), "unknown actions cannot be rebound")


func _test_persistence(settings) -> void:
	settings.set_active_loadout("B")
	settings.set_loadout_weapon("B", "main", "saber")
	settings.set_volume("Music", 0.35)
	settings.rebind_keyboard(&"dash", KEY_CTRL)
	settings.set_fullscreen(true)
	_check(settings.save(), "settings save through ConfigFile")

	var restored = SETTINGS_STORE.new()
	_check(restored.initialize(TEST_CONFIG_PATH), "saved settings load from an injected path")
	_check(restored.fullscreen, "fullscreen preference persists")
	_check(restored.get_active_loadout() == "B", "active loadout persists")
	_check(restored.get_loadout_weapon("B", "main") == "saber" and restored.get_loadout_weapon("B", "sub") == "buster", "equipment persists")
	_check(is_equal_approx(restored.get_volume("Music"), 0.35), "audio volume persists")
	_check(restored.get_keyboard_binding(&"dash") == KEY_CTRL, "keyboard bindings persist")
	restored.free()


func _test_legacy_input_migration() -> void:
	var legacy_config := ConfigFile.new()
	legacy_config.set_value("general", "version", 1)
	for action: StringName in SETTINGS_STORE.ACTION_NAMES:
		if action == &"main_attack" or action == &"sub_attack":
			continue
		legacy_config.set_value("input", String(action), SETTINGS_STORE.OLD_KEYBOARD_BINDINGS[action].duplicate())
	legacy_config.set_value("input", "saber", [KEY_Z])
	legacy_config.set_value("input", "buster", [KEY_X])
	_check(legacy_config.save(LEGACY_CONFIG_PATH) == OK, "a version-one configuration fixture can be saved")

	if not InputMap.has_action(&"saber"):
		InputMap.add_action(&"saber")
	if not InputMap.has_action(&"buster"):
		InputMap.add_action(&"buster")
	var migrated = SETTINGS_STORE.new()
	_check(migrated.initialize(LEGACY_CONFIG_PATH), "version-one settings load through the compatibility path")
	_check(migrated.get_keyboard_binding(&"main_attack") == KEY_Z, "legacy Saber binding migrates to main attack")
	_check(migrated.get_keyboard_binding(&"sub_attack") == KEY_X, "legacy Buster binding migrates to sub attack")
	_check(not InputMap.has_action(&"saber") and not InputMap.has_action(&"buster"), "legacy InputMap action IDs are removed")
	_check(migrated.save(), "migrated settings save in the current format")

	var saved_config := ConfigFile.new()
	_check(saved_config.load(LEGACY_CONFIG_PATH) == OK, "the migrated configuration remains readable")
	_check(saved_config.get_value("general", "version", 0) == GameSettingsStore.CONFIG_VERSION, "the migrated configuration records the current version")
	_check(saved_config.has_section_key("input", "main_attack") and saved_config.has_section_key("input", "sub_attack"), "current attack action IDs are persisted")
	_check(not saved_config.has_section_key("input", "saber") and not saved_config.has_section_key("input", "buster"), "legacy attack action IDs are not written back")
	migrated.free()
	_test_old_defaults()


# Files written while WASD was the default. Untouched keys move on, chosen keys stay.
func _test_old_defaults() -> void:
	for chosen: int in [KEY_NONE, KEY_CTRL]:
		for complete: bool in [true, false]:
			var old_config := ConfigFile.new()
			old_config.set_value("general", "version", 3)
			old_config.set_value("audio", "Music", 0.25)
			for action: StringName in SETTINGS_STORE.ACTION_NAMES:
				if complete or action != &"move_down":
					old_config.set_value("input", String(action), SETTINGS_STORE.OLD_KEYBOARD_BINDINGS[action].duplicate())
			if chosen: old_config.set_value("input", "dash", [chosen])
			old_config.save(LEGACY_CONFIG_PATH)
			var store = SETTINGS_STORE.new()
			store.initialize(LEGACY_CONFIG_PATH)
			var from: Dictionary = SETTINGS_STORE.OLD_KEYBOARD_BINDINGS if chosen else SETTINGS_STORE.DEFAULT_KEYBOARD_BINDINGS
			for action: StringName in SETTINGS_STORE.ACTION_NAMES:
				var expected: Array = [chosen] if chosen and action == &"dash" else from[action]
				_check(store.get_keyboard_bindings(action) == expected, "old file, chosen %d: %s" % [chosen, action])
			_check(is_equal_approx(store.get_volume("Music"), 0.25), "the other settings of an old file stay")
			# Someone who sets the old keys by hand in the new version keeps them.
			store.keyboard_bindings = SETTINGS_STORE.OLD_KEYBOARD_BINDINGS.duplicate(true)
			store.save()
			store.initialize(LEGACY_CONFIG_PATH)
			_check(store.get_keyboard_bindings(&"move_left") == [KEY_A, KEY_LEFT], "keys chosen in the new version stay")
			store.free()


func _test_corrupt_configuration(settings) -> void:
	var file := FileAccess.open(TEST_CONFIG_PATH, FileAccess.WRITE)
	file.store_string("[this is not a valid ConfigFile\nvalue = ???")
	file.close()
	Engine.print_error_messages = false
	var malformed_fell_back: bool = not settings.initialize(TEST_CONFIG_PATH)
	Engine.print_error_messages = true
	_check(malformed_fell_back, "a malformed configuration reports a safe fallback")
	_check(settings.get_active_loadout() == "A", "malformed configuration restores the active loadout default")
	_check(settings.get_loadout_weapon("A", "main") == "saber", "malformed configuration restores equipment defaults")
	_check(settings.get_volume("Master") == 1.0, "malformed configuration restores audio defaults")
	_check(settings.get_keyboard_binding(&"dash") == KEY_C, "malformed configuration restores input defaults")
	settings.reset_defaults()
	_check(settings.get_keyboard_bindings(&"move_left") == [KEY_LEFT], "reset_defaults reapplies all default keys")


func _action_keyboard_count(action: StringName) -> int:
	var count := 0
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventKey:
			count += 1
	return count


func _action_has_key(action: StringName, keycode: int) -> bool:
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventKey and event.physical_keycode == keycode:
			return true
	return false


func _action_has_joy_button(action: StringName, button_index: int) -> bool:
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventJoypadButton and event.button_index == button_index:
			return true
	return false


func _action_has_joy_axis(action: StringName, axis: int, value: float) -> bool:
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventJoypadMotion and event.axis == axis and is_equal_approx(event.axis_value, value):
			return true
	return false


func _has_any_joypad_event(action: StringName) -> bool:
	return _joypad_event_count(action) > 0


func _joypad_event_count(action: StringName) -> int:
	var count := 0
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventJoypadButton or event is InputEventJoypadMotion:
			count += 1
	return count


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		push_error("FAIL: " + label)
