class_name GameSettingsStore
extends Node

signal settings_changed
signal active_loadout_changed(loadout: String)
signal loadout_changed(loadout: String, main_weapon: String, sub_weapon: String)
signal volume_changed(bus: String, value: float)
signal binding_changed(action: StringName, keycode: int)
signal armor_changed(slot: String, chip_id: String)

const ArmorCatalog := preload("res://scripts/runtime/armor_chips.gd")
const DEFAULT_CONFIG_PATH := "user://settings.cfg"
const CONFIG_VERSION := 4

const LOADOUT_NAMES := [&"A", &"B"]
const SLOT_NAMES := [&"main", &"sub"]
const WEAPON_NAMES := [&"saber", &"buster"]
const AUDIO_BUS_NAMES := [&"Master", &"Music", &"SFX"]
const LEGACY_ACTION_NAMES := {
	&"main_attack": &"saber",
	&"sub_attack": &"buster",
}
const ACTION_NAMES := [
	&"move_left",
	&"move_right",
	&"move_up",
	&"move_down",
	&"jump",
	&"main_attack",
	&"sub_attack",
	&"dash",
	&"pause",
	&"reset_lab",
	&"toggle_debug",
	&"toggle_hitboxes",
	&"switch_loadout",
]

const DEFAULT_KEYBOARD_BINDINGS := {
	&"move_left": [KEY_LEFT],
	&"move_right": [KEY_RIGHT],
	&"move_up": [KEY_UP],
	&"move_down": [KEY_DOWN],
	&"jump": [KEY_Z],
	&"main_attack": [KEY_X],
	&"sub_attack": [KEY_S],
	&"dash": [KEY_C],
	&"pause": [KEY_ESCAPE, KEY_ENTER],
	&"reset_lab": [KEY_R],
	&"toggle_debug": [KEY_F1],
	&"toggle_hitboxes": [KEY_F2],
	&"switch_loadout": [KEY_Q],
}

# Defaults up to config version 3. A file that still holds exactly these was never
# rebound by the player, so it moves on to the new ones.
const OLD_KEYBOARD_BINDINGS := {
	&"move_left": [KEY_A, KEY_LEFT],
	&"move_right": [KEY_D, KEY_RIGHT],
	&"move_up": [KEY_W, KEY_UP],
	&"move_down": [KEY_S, KEY_DOWN],
	&"jump": [KEY_SPACE, KEY_K],
	&"main_attack": [KEY_J],
	&"sub_attack": [KEY_I],
	&"dash": [KEY_SHIFT, KEY_L],
	&"pause": [KEY_ESCAPE, KEY_ENTER],
	&"reset_lab": [KEY_R],
	&"toggle_debug": [KEY_F1],
	&"toggle_hitboxes": [KEY_F2],
	&"switch_loadout": [KEY_Q],
}

const DEFAULT_JOYPAD_BINDINGS := {
	&"move_left": [
		{"kind": "axis", "axis": JOY_AXIS_LEFT_X, "value": -1.0},
		{"kind": "button", "button": JOY_BUTTON_DPAD_LEFT},
	],
	&"move_right": [
		{"kind": "axis", "axis": JOY_AXIS_LEFT_X, "value": 1.0},
		{"kind": "button", "button": JOY_BUTTON_DPAD_RIGHT},
	],
	&"move_up": [
		{"kind": "axis", "axis": JOY_AXIS_LEFT_Y, "value": -1.0},
		{"kind": "button", "button": JOY_BUTTON_DPAD_UP},
	],
	&"move_down": [
		{"kind": "axis", "axis": JOY_AXIS_LEFT_Y, "value": 1.0},
		{"kind": "button", "button": JOY_BUTTON_DPAD_DOWN},
	],
	&"jump": [{"kind": "button", "button": JOY_BUTTON_A}],
	&"main_attack": [{"kind": "button", "button": JOY_BUTTON_X}],
	&"sub_attack": [
		{"kind": "button", "button": JOY_BUTTON_Y},
		{"kind": "button", "button": JOY_BUTTON_RIGHT_SHOULDER},
	],
	&"dash": [{"kind": "button", "button": JOY_BUTTON_LEFT_SHOULDER}],
	&"pause": [{"kind": "button", "button": JOY_BUTTON_START}],
	&"reset_lab": [],
	&"toggle_debug": [],
	&"toggle_hitboxes": [],
	&"switch_loadout": [{"kind": "button", "button": JOY_BUTTON_BACK}],
}

var fullscreen := false
var assist_jump := false
var config_path := DEFAULT_CONFIG_PATH
var active_loadout := "A"
var loadouts: Dictionary = {}
var armor_chips: Dictionary = {"head": "none", "body": "none", "foot": "none"}
var volumes: Dictionary = {}
var keyboard_bindings: Dictionary = {}


func _ready() -> void:
	if loadouts.is_empty():
		initialize(config_path)


func initialize(path_override: String = "") -> bool:
	if not path_override.is_empty():
		config_path = path_override
	var loaded := self.load()
	apply_input_map()
	apply_audio()
	apply_display()
	return loaded


func load() -> bool:
	_set_default_values()
	var config := ConfigFile.new()
	var error := config.load(config_path)
	if error != OK:
		return false

	var display_value: Variant = config.get_value("display", "fullscreen", false)
	fullscreen = display_value if display_value is bool else false
	var assist_value: Variant = config.get_value("general", "assist_jump", false)
	assist_jump = assist_value if assist_value is bool else false
	active_loadout = _sanitize_loadout_name(config.get_value("general", "active_loadout", active_loadout))
	for loadout_name: StringName in LOADOUT_NAMES:
		_load_loadout(config, loadout_name)
	for slot: String in ArmorCatalog.SLOTS:
		armor_chips[slot] = ArmorCatalog.sanitize(slot, config.get_value("armor", slot, "none"))

	for bus_name: StringName in AUDIO_BUS_NAMES:
		var stored_volume: Variant = config.get_value("audio", String(bus_name), volumes[bus_name])
		if stored_volume is int or stored_volume is float:
			var numeric_volume := float(stored_volume)
			if is_finite(numeric_volume):
				volumes[bus_name] = clampf(numeric_volume, 0.0, 1.0)

	var loaded_bindings: Dictionary = {}
	var bindings_are_valid := true
	var claimed_keys: Dictionary = {}
	var stored_version: Variant = config.get_value("general", "version", 0)
	var old_file: bool = not stored_version is int or stored_version < 4
	var fallback := OLD_KEYBOARD_BINDINGS if old_file else DEFAULT_KEYBOARD_BINDINGS
	for action: StringName in ACTION_NAMES:
		var stored_keys: Variant = _read_stored_binding(config, action, fallback)
		var keys := _sanitize_key_list(stored_keys)
		if keys.is_empty():
			bindings_are_valid = false
			break
		for keycode: int in keys:
			if claimed_keys.has(keycode):
				bindings_are_valid = false
				break
			claimed_keys[keycode] = action
		if not bindings_are_valid:
			break
		loaded_bindings[action] = keys
	if bindings_are_valid and not (old_file and loaded_bindings == OLD_KEYBOARD_BINDINGS):
		keyboard_bindings = loaded_bindings

	return true


func save() -> bool:
	var config := ConfigFile.new()
	config.set_value("display", "fullscreen", fullscreen)
	config.set_value("general", "assist_jump", assist_jump)
	config.set_value("general", "version", CONFIG_VERSION)
	config.set_value("general", "active_loadout", active_loadout)
	for loadout_name: StringName in LOADOUT_NAMES:
		var current: Dictionary = loadouts[loadout_name]
		config.set_value("equipment", "%s_main" % loadout_name, String(current[&"main"]))
		config.set_value("equipment", "%s_sub" % loadout_name, String(current[&"sub"]))
	for slot: String in ArmorCatalog.SLOTS:
		config.set_value("armor", slot, get_armor_chip(slot))
	for bus_name: StringName in AUDIO_BUS_NAMES:
		config.set_value("audio", String(bus_name), volumes[bus_name])
	for action: StringName in ACTION_NAMES:
		config.set_value("input", String(action), keyboard_bindings[action].duplicate())
	return config.save(config_path) == OK


func reset() -> void:
	_set_default_values()
	apply_input_map()
	apply_audio()
	apply_display()
	active_loadout_changed.emit(active_loadout)
	for loadout_name: StringName in LOADOUT_NAMES:
		var current: Dictionary = loadouts[loadout_name]
		loadout_changed.emit(String(loadout_name), String(current[&"main"]), String(current[&"sub"]))
	for slot: String in ArmorCatalog.SLOTS:
		armor_changed.emit(slot, get_armor_chip(slot))
	settings_changed.emit()


func reset_defaults() -> void:
	reset()


func apply_input_map() -> void:
	_remove_legacy_input_actions()
	for action: StringName in ACTION_NAMES:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.25)
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey:
				InputMap.action_erase_event(action, event)
			elif action == &"reset_lab" and event is InputEventJoypadButton and event.button_index == JOY_BUTTON_BACK:
				# Older prototype scenes assigned Back to reset; it now belongs to loadout switching.
				InputMap.action_erase_event(action, event)
		for keycode: int in keyboard_bindings.get(action, DEFAULT_KEYBOARD_BINDINGS[action]):
			var key_event := InputEventKey.new()
			key_event.physical_keycode = keycode as Key
			InputMap.action_add_event(action, key_event)
		_ensure_default_joypad_events(action)
	# Godot's ui_cancel has no pad button, so B could not close any menu.
	var cancel := InputEventJoypadButton.new()
	cancel.button_index = JOY_BUTTON_B
	cancel.device = -1
	if not InputMap.action_has_event(&"ui_cancel", cancel):
		InputMap.action_add_event(&"ui_cancel", cancel)


func apply_audio() -> void:
	for bus_name: StringName in AUDIO_BUS_NAMES:
		var bus_index := AudioServer.get_bus_index(bus_name)
		if bus_index < 0:
			AudioServer.add_bus()
			bus_index = AudioServer.bus_count - 1
			AudioServer.set_bus_name(bus_index, bus_name)
			if bus_name != &"Master":
				AudioServer.set_bus_send(bus_index, &"Master")
		var linear_volume := float(volumes.get(bus_name, 1.0))
		AudioServer.set_bus_volume_db(bus_index, linear_to_db(maxf(linear_volume, 0.0001)))
		AudioServer.set_bus_mute(bus_index, is_zero_approx(linear_volume))


func get_active_loadout() -> String:
	return active_loadout


func set_active_loadout(loadout_name: String) -> bool:
	var normalized := _normalize_loadout_name(loadout_name)
	if normalized.is_empty() or normalized == active_loadout:
		return false
	active_loadout = normalized
	active_loadout_changed.emit(active_loadout)
	settings_changed.emit()
	return true


func switch_active_loadout() -> String:
	set_active_loadout("B" if active_loadout == "A" else "A")
	return active_loadout


func get_loadout_weapon(loadout_name: String, slot_name: String) -> String:
	var normalized_loadout := _normalize_loadout_name(loadout_name)
	var normalized_slot := _normalize_slot_name(slot_name)
	if normalized_loadout.is_empty() or normalized_slot.is_empty():
		return ""
	return String(loadouts[StringName(normalized_loadout)][StringName(normalized_slot)])


func set_loadout_weapon(loadout_name: String, slot_name: String, weapon_name: String) -> bool:
	var normalized_loadout := _normalize_loadout_name(loadout_name)
	var normalized_slot := _normalize_slot_name(slot_name)
	var normalized_weapon := _normalize_weapon_name(weapon_name)
	if normalized_loadout.is_empty() or normalized_slot.is_empty() or normalized_weapon.is_empty():
		return false

	var loadout_key := StringName(normalized_loadout)
	var slot_key := StringName(normalized_slot)
	var other_slot: StringName = &"sub" if slot_key == &"main" else &"main"
	var current: Dictionary = loadouts[loadout_key]
	if current[slot_key] == StringName(normalized_weapon):
		return false
	if current[other_slot] == StringName(normalized_weapon):
		var replaced_weapon: StringName = current[slot_key]
		current[slot_key] = StringName(normalized_weapon)
		current[other_slot] = replaced_weapon
	else:
		current[slot_key] = StringName(normalized_weapon)
	loadouts[loadout_key] = current
	loadout_changed.emit(normalized_loadout, String(current[&"main"]), String(current[&"sub"]))
	settings_changed.emit()
	return true


func set_weapon(loadout_name: String, slot_name: String, weapon_name: String) -> bool:
	return set_loadout_weapon(loadout_name, slot_name, weapon_name)


func get_weapon(loadout_name: String, slot_name: String) -> String:
	return get_loadout_weapon(loadout_name, slot_name)


func get_armor_chip(slot: String) -> String:
	var normalized_slot := slot.strip_edges().to_lower()
	if normalized_slot not in ArmorCatalog.SLOTS:
		return "none"
	return ArmorCatalog.sanitize(normalized_slot, armor_chips.get(normalized_slot, "none"))


func set_armor_chip(slot: String, chip_id: String) -> bool:
	var normalized_slot := slot.strip_edges().to_lower()
	var normalized_chip := chip_id.strip_edges().to_lower()
	if not ArmorCatalog.is_valid_chip(normalized_slot, normalized_chip):
		return false
	if get_armor_chip(normalized_slot) == normalized_chip:
		return false
	armor_chips[normalized_slot] = normalized_chip
	armor_changed.emit(normalized_slot, normalized_chip)
	settings_changed.emit()
	return true


func get_volume(bus_name: String) -> float:
	var normalized := _normalize_bus_name(bus_name)
	if normalized.is_empty():
		return 0.0
	return float(volumes[StringName(normalized)])


func set_volume(bus_name: String, value: float) -> bool:
	var normalized := _normalize_bus_name(bus_name)
	if normalized.is_empty() or not is_finite(value):
		return false
	var bus_key := StringName(normalized)
	var clamped := clampf(value, 0.0, 1.0)
	if is_equal_approx(float(volumes[bus_key]), clamped):
		return false
	volumes[bus_key] = clamped
	apply_audio()
	volume_changed.emit(normalized, clamped)
	settings_changed.emit()
	return true


func get_keyboard_binding(action_name: StringName) -> int:
	var action := StringName(action_name)
	if not keyboard_bindings.has(action) or keyboard_bindings[action].is_empty():
		return KEY_NONE
	return int(keyboard_bindings[action][0])


func get_keyboard_bindings(action_name: StringName) -> Array[int]:
	var action := StringName(action_name)
	if not keyboard_bindings.has(action):
		return []
	var result: Array[int] = []
	for keycode: int in keyboard_bindings[action]:
		result.append(keycode)
	return result


func binding_text(action_name: StringName) -> String:
	var labels: PackedStringArray = []
	for keycode: int in get_keyboard_bindings(action_name):
		labels.append(OS.get_keycode_string(keycode))
	return " / ".join(labels)


func rebind_keyboard(action_name: StringName, keycode: int) -> bool:
	var action := StringName(action_name)
	if action not in ACTION_NAMES or keycode == KEY_NONE:
		return false
	var previous_keys := get_keyboard_bindings(action)
	if previous_keys.size() == 1 and previous_keys[0] == keycode:
		return false

	var conflicting_action := StringName()
	var conflicting_index := -1
	for candidate: StringName in ACTION_NAMES:
		if candidate == action:
			continue
		var candidate_keys: Array = keyboard_bindings[candidate]
		var found_index := candidate_keys.find(keycode)
		if found_index >= 0:
			conflicting_action = candidate
			conflicting_index = found_index
			break

	keyboard_bindings[action] = [keycode]
	if not conflicting_action.is_empty():
		var conflict_keys: Array = keyboard_bindings[conflicting_action].duplicate()
		if previous_keys.is_empty():
			conflict_keys.remove_at(conflicting_index)
		else:
			conflict_keys[conflicting_index] = previous_keys[0]
		keyboard_bindings[conflicting_action] = conflict_keys
	apply_input_map()
	if not conflicting_action.is_empty():
		binding_changed.emit(conflicting_action, get_keyboard_binding(conflicting_action))
	binding_changed.emit(action, keycode)
	settings_changed.emit()
	return true


func rebind_action(action_name: StringName, binding: Variant) -> bool:
	if binding is InputEventKey:
		var key_event := binding as InputEventKey
		var keycode := key_event.physical_keycode if key_event.physical_keycode != KEY_NONE else key_event.keycode
		return rebind_keyboard(action_name, keycode)
	if binding is int:
		return rebind_keyboard(action_name, binding)
	return false


func query() -> Dictionary:
	return {
		"active_loadout": active_loadout,
		"loadouts": loadouts.duplicate(true),
		"armor_chips": armor_chips.duplicate(true),
		"volumes": volumes.duplicate(true),
		"keyboard_bindings": keyboard_bindings.duplicate(true),
	}


func _set_default_values() -> void:
	fullscreen = false
	assist_jump = false
	active_loadout = "A"
	loadouts = {
		&"A": {&"main": &"saber", &"sub": &"buster"},
		&"B": {&"main": &"buster", &"sub": &"saber"},
	}
	armor_chips = {"head": "none", "body": "none", "foot": "none"}
	volumes = {&"Master": 1.0, &"Music": 1.0, &"SFX": 1.0}
	keyboard_bindings = {}
	for action: StringName in ACTION_NAMES:
		keyboard_bindings[action] = DEFAULT_KEYBOARD_BINDINGS[action].duplicate()


func _load_loadout(config: ConfigFile, loadout_name: StringName) -> void:
	var defaults: Dictionary = loadouts[loadout_name]
	var main_weapon := _normalize_weapon_name(config.get_value(
		"equipment", "%s_main" % loadout_name, String(defaults[&"main"])
	))
	var sub_weapon := _normalize_weapon_name(config.get_value(
		"equipment", "%s_sub" % loadout_name, String(defaults[&"sub"])
	))
	if main_weapon.is_empty() or sub_weapon.is_empty() or main_weapon == sub_weapon:
		return
	loadouts[loadout_name] = {
		&"main": StringName(main_weapon),
		&"sub": StringName(sub_weapon),
	}


func _sanitize_key_list(value: Variant) -> Array[int]:
	var result: Array[int] = []
	if not value is Array and not value is PackedInt32Array and not value is PackedInt64Array:
		return result
	for entry: Variant in value:
		if not entry is int:
			return []
		var keycode := int(entry)
		if keycode == KEY_NONE or keycode in result:
			return []
		result.append(keycode)
	return result


func _read_stored_binding(config: ConfigFile, action: StringName, fallback: Dictionary) -> Variant:
	var action_key := String(action)
	if config.has_section_key("input", action_key):
		return config.get_value("input", action_key)
	var legacy_action: StringName = LEGACY_ACTION_NAMES.get(action, &"")
	if not legacy_action.is_empty() and config.has_section_key("input", String(legacy_action)):
		return config.get_value("input", String(legacy_action))
	return fallback[action]


func _remove_legacy_input_actions() -> void:
	for legacy_action: StringName in LEGACY_ACTION_NAMES.values():
		if InputMap.has_action(legacy_action):
			InputMap.erase_action(legacy_action)


func _ensure_default_joypad_events(action: StringName) -> void:
	for descriptor: Dictionary in DEFAULT_JOYPAD_BINDINGS[action]:
		if _has_joypad_event(action, descriptor):
			continue
		if descriptor["kind"] == "button":
			var button_event := InputEventJoypadButton.new()
			button_event.button_index = int(descriptor["button"])
			InputMap.action_add_event(action, button_event)
		else:
			var motion_event := InputEventJoypadMotion.new()
			motion_event.axis = int(descriptor["axis"])
			motion_event.axis_value = float(descriptor["value"])
			InputMap.action_add_event(action, motion_event)


func _has_joypad_event(action: StringName, descriptor: Dictionary) -> bool:
	for event: InputEvent in InputMap.action_get_events(action):
		if descriptor["kind"] == "button" and event is InputEventJoypadButton:
			if event.button_index == int(descriptor["button"]):
				return true
		elif descriptor["kind"] == "axis" and event is InputEventJoypadMotion:
			if event.axis == int(descriptor["axis"]) and is_equal_approx(event.axis_value, float(descriptor["value"])):
				return true
	return false


func _normalize_loadout_name(value: Variant) -> String:
	var normalized := String(value).strip_edges().to_upper()
	return normalized if StringName(normalized) in LOADOUT_NAMES else ""


func _sanitize_loadout_name(value: Variant) -> String:
	var normalized := _normalize_loadout_name(value)
	return normalized if not normalized.is_empty() else "A"


func _normalize_slot_name(value: Variant) -> String:
	var normalized := String(value).strip_edges().to_lower()
	return normalized if StringName(normalized) in SLOT_NAMES else ""


func _normalize_weapon_name(value: Variant) -> String:
	var normalized := String(value).strip_edges().to_lower()
	return normalized if StringName(normalized) in WEAPON_NAMES else ""


func _normalize_bus_name(value: Variant) -> String:
	var candidate := String(value).strip_edges()
	for bus_name: StringName in AUDIO_BUS_NAMES:
		if candidate.to_lower() == String(bus_name).to_lower():
			return String(bus_name)
	return ""


func reset_keyboard_bindings() -> void:
	keyboard_bindings = DEFAULT_KEYBOARD_BINDINGS.duplicate(true)
	apply_input_map()
	settings_changed.emit()


func set_fullscreen(value: bool) -> void:
	fullscreen = value
	apply_display()
	settings_changed.emit()

func apply_display() -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
