class_name InputPrompts
extends Node

# Button names for on-screen prompts. Labels are read from the live InputMap and
# follow the last device used, so remapping or picking up a pad updates them.
signal changed

const MAX_NAME := 7
const STICK_THRESHOLD := 0.5
const KEY_NAMES := {
	KEY_ESCAPE: "Esc", KEY_SPACE: "空格", KEY_BACKSPACE: "退格",
	KEY_LEFT: "←", KEY_RIGHT: "→", KEY_UP: "↑", KEY_DOWN: "↓",
	KEY_PAGEUP: "PgUp", KEY_PAGEDOWN: "PgDn", KEY_INSERT: "Ins", KEY_DELETE: "Del",
	KEY_CAPSLOCK: "Caps", KEY_NUMLOCK: "NumLk", KEY_SCROLLLOCK: "ScrLk",
	KEY_KP_ENTER: "NumEnt", KEY_KP_MULTIPLY: "Num*", KEY_KP_DIVIDE: "Num/",
	KEY_KP_SUBTRACT: "Num-", KEY_KP_ADD: "Num+", KEY_KP_PERIOD: "Num.",
}
# Xbox names, as in the settings menu. Other pads share the positions.
const BUTTON_NAMES := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_BACK: "Select", JOY_BUTTON_START: "Start",
	JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_DPAD_UP: "↑", JOY_BUTTON_DPAD_DOWN: "↓",
	JOY_BUTTON_DPAD_LEFT: "←", JOY_BUTTON_DPAD_RIGHT: "→",
}

static var gamepad := false

func _ready() -> void:
	gamepad = not Input.get_connected_joypads().is_empty()
	# Menus consume their input, so listen before the viewport hands it out.
	get_window().window_input.connect(_track_device)
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	get_node("/root/SettingsService").settings_changed.connect(changed.emit)

func _track_device(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		_set_gamepad(false)
	elif event is InputEventJoypadButton and event.pressed:
		_set_gamepad(true)
	elif event is InputEventJoypadMotion and absf(event.axis_value) >= STICK_THRESHOLD:
		_set_gamepad(true)

func _on_joy_connection_changed(_device: int, connected: bool) -> void:
	if not connected and Input.get_connected_joypads().is_empty():
		_set_gamepad(false)

func _set_gamepad(value: bool) -> void:
	if gamepad == value: return
	gamepad = value
	changed.emit()

# First input bound to `actions` on the current device. `claimed` lists what the
# caller checks earlier (action names, or fixed key codes), since a key claimed
# there never reaches these actions. Falls back to the other device.
static func label(actions: Array, claimed: Array = []) -> String:
	for pad: bool in [gamepad, not gamepad]:
		for action: StringName in actions:
			for event: InputEvent in InputMap.action_get_events(action):
				if (event is not InputEventKey) == pad and not _is_claimed(event, claimed):
					return _event_name(event)
	return "?"

static func _is_claimed(event: InputEvent, claimed: Array) -> bool:
	var probe: InputEvent = event.duplicate()
	if event is InputEventKey:
		# Game keys store the physical code and ui_* keys the logical one.
		# A real key press carries both.
		probe.keycode = _keycode(event)
		probe.physical_keycode = probe.keycode
	else:
		probe.device = 0 # ui_* pad events match every pad, the game's only the first.
	for owner: Variant in claimed:
		if owner is int:
			if event is InputEventKey and probe.keycode == owner: return true
		elif InputMap.event_is_action(probe, owner):
			return true
	return false

static func _event_name(event: InputEvent) -> String:
	if event is InputEventKey:
		return key_name(_keycode(event))
	if event is InputEventJoypadButton:
		return BUTTON_NAMES.get(event.button_index, "B%d" % event.button_index)
	if event is InputEventJoypadMotion:
		match event.axis:
			JOY_AXIS_LEFT_X, JOY_AXIS_RIGHT_X: return "←" if event.axis_value < 0 else "→"
			JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_Y: return "↑" if event.axis_value < 0 else "↓"
			JOY_AXIS_TRIGGER_LEFT: return "LT"
			JOY_AXIS_TRIGGER_RIGHT: return "RT"
	return "?"

static func key_name(keycode: Key) -> String:
	if KEY_NAMES.has(keycode): return KEY_NAMES[keycode]
	# Punctuation keys are named by their character, not "BracketLeft".
	if keycode > KEY_SPACE and keycode < 0x7f: return String.chr(keycode)
	var text := OS.get_keycode_string(keycode).replace("Kp ", "Num")
	return text if text.length() <= MAX_NAME else text.left(MAX_NAME - 1) + "…"

static func _keycode(event: InputEventKey) -> Key:
	return event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode

# Results screens. Pads have no retry button, and attack buttons are still being
# mashed when a boss dies, so the loadout button (idle there) retries instead.
# Check this before the title keys: retry may be rebound to Enter or Space.
static func is_result_retry(event: InputEvent) -> bool:
	return event.is_action_pressed(&"reset_lab") or (event is InputEventJoypadButton and event.is_action_pressed(&"switch_loadout"))

static func result_retry_label() -> String:
	return label([&"reset_lab", &"switch_loadout"])

static func result_title_label() -> String:
	return label([&"ui_accept", &"pause"], [&"reset_lab"])
