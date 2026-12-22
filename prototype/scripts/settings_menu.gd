class_name SettingsMenu
extends Control

signal close_requested
signal equipment_changed(loadout: String, main_weapon: String, sub_weapon: String)

const VIEW_SIZE := Vector2(240, 160)
const TILEMAP_WIDTH := 240.0
const TRANSITION_TICKS := 16
const SELECTOR_EXPAND_TICKS := 8

const PAGE_EQUIP := 0
const PAGE_SUPPLIES := 1
const PAGE_CONTROL := 2
const PAGE_SYSTEM := 3
const PAGE_AUDIO := 4
const PAGE_NAMES := ["EQUIP", "SUPPLIES", "CONTROL", "SYSTEM", "AUDIO"]
const PAGE_ROW_COUNTS := [4, 2, 11, 5, 3]

const LOADOUTS := ["A", "B"]
const WEAPON_ORDER := ["buster", "saber"]
const UNLOCKED_WEAPONS := ["buster", "saber"]
const AUDIO_BUSES := ["master", "music", "sfx"]
const AUDIO_LABELS := ["MASTER", "MUSIC", "SFX"]
const CONTROL_ACTIONS: Array[StringName] = [
	&"move_up",
	&"move_down",
	&"move_left",
	&"move_right",
	&"jump",
	&"main_attack",
	&"sub_attack",
	&"dash",
	&"switch_loadout",
	&"pause",
]
const CONTROL_LABELS := ["UP", "DOWN", "LEFT", "RIGHT", "JUMP", "MAIN", "SUB", "DASH", "SET CHANGE", "PAUSE"]

enum TransitionKind {
	NONE,
	OPEN,
	CLOSE,
	SLIDE,
}

const UI := preload("res://scripts/ui_style.gd")
var _stick_state := Vector2i.ZERO
var title_context := false
var _confirm_action := ""

var _settings_store: Object
var _open := false
var _close_signal_pending := false
var _page := PAGE_EQUIP
var _rows: Array[int] = [0, 0, 0, 0, 0]
var _capture_action: StringName = &""
var _active_loadout := "A"
var _status_text := ""
var _status_ticks := 0
var _animation_tick := 0

var _transition_kind := TransitionKind.NONE
var _transition_tick := 0
var _transition_target_page := PAGE_EQUIP
var _transition_direction := 1
var _buffered_transition_input: InputEvent

var _selector_slot := ""
var _selector_weapon := ""
var _selector_expand_tick := 0

var _ui_audio: AudioStreamPlayer

var _last_audible := {"master": 1.0, "music": 0.8, "sfx": 1.0}
var _fallback_loadouts := {
	"A": {"main": "saber", "sub": "buster"},
	"B": {"main": "buster", "sub": "saber"},
}
var _fallback_volumes := {"master": 1.0, "music": 0.8, "sfx": 1.0}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size = VIEW_SIZE
	if size == Vector2.ZERO:
		size = VIEW_SIZE
	clip_contents = true

	_ui_audio = AudioStreamPlayer.new()
	_ui_audio.process_mode = Node.PROCESS_MODE_ALWAYS
	_ui_audio.bus = &"SFX"
	add_child(_ui_audio)
	visible = _open
	set_process_input(true)
	set_process(true)
	queue_redraw()


func bind_settings(settings_store: Object) -> void:
	_settings_store = settings_store
	_active_loadout = _read_active_loadout()
	for bus: String in AUDIO_BUSES:
		var current := _volume_for(bus)
		if current > 0.0:
			_last_audible[bus] = current
	queue_redraw()


func open_menu() -> void:
	if _open:
		return
	_open = true
	visible = true
	_page = PAGE_CONTROL if title_context else PAGE_EQUIP
	_transition_target_page = _page
	_transition_kind = TransitionKind.OPEN
	_transition_tick = 0
	_buffered_transition_input = null
	_capture_action = &""
	_confirm_action = ""
	_close_weapon_selector()
	_active_loadout = _read_active_loadout()
	grab_focus()
	queue_redraw()


func close_menu() -> void:
	if not _open or _transition_kind == TransitionKind.CLOSE:
		return
	_capture_action = &""
	_close_weapon_selector()
	_transition_kind = TransitionKind.CLOSE
	_transition_tick = 0
	_play_ui_sound("cancel")
	queue_redraw()


func is_menu_open() -> bool:
	return _open


func is_transitioning() -> bool:
	return _transition_kind != TransitionKind.NONE or _close_signal_pending


func current_page_name() -> String:
	return PAGE_NAMES[_page]


func current_page_index() -> int:
	return _page


func selected_row() -> int:
	return _rows[_page]


func is_capturing_binding() -> bool:
	return not _capture_action.is_empty()


func captured_action_name() -> StringName:
	return _capture_action


func weapon_selector_open() -> bool:
	return not _selector_slot.is_empty()


func selected_weapon() -> String:
	return _selector_weapon


func active_loadout_id() -> String:
	return _active_loadout


func equipment_weapon(loadout: String, slot: String) -> String:
	return _weapon_for(loadout, slot)


func volume_value(bus: String) -> float:
	return _volume_for(bus)


func set_page(page_index: int) -> void:
	_confirm_action = ""
	_status_text = ""
	var next_page := posmod(page_index, PAGE_NAMES.size())
	if title_context and next_page < PAGE_CONTROL:
		next_page = PAGE_AUDIO if page_index < _page else PAGE_CONTROL
	if next_page == _page or _transition_kind != TransitionKind.NONE:
		return
	_capture_action = &""
	_close_weapon_selector()
	if not _open:
		_page = next_page
		_transition_target_page = next_page
		queue_redraw()
		return
	_transition_target_page = next_page
	var forward_distance := posmod(next_page - _page, PAGE_NAMES.size())
	_transition_direction = -1 if forward_distance > PAGE_NAMES.size() / 2 else 1
	_transition_kind = TransitionKind.SLIDE
	_transition_tick = 0
	_play_ui_sound("slide")
	queue_redraw()


func select_row(row_index: int) -> void:
	_rows[_page] = clampi(row_index, 0, PAGE_ROW_COUNTS[_page] - 1)
	_close_weapon_selector()
	queue_redraw()


func _physics_process(_delta: float) -> void:
	if not _open:
		return
	_animation_tick = (_animation_tick + 1) % 1440
	if _status_ticks > 0:
		_status_ticks -= 1
		if _status_ticks == 0:
			_status_text = ""
	if weapon_selector_open() and _selector_expand_tick < SELECTOR_EXPAND_TICKS:
		_selector_expand_tick += 1
	_advance_transition()
	queue_redraw()


func _advance_transition() -> void:
	if _transition_kind == TransitionKind.NONE:
		return
	_transition_tick += 1
	if _transition_tick < TRANSITION_TICKS:
		return
	match _transition_kind:
		TransitionKind.OPEN:
			_transition_kind = TransitionKind.NONE
		TransitionKind.SLIDE:
			_page = _transition_target_page
			_transition_kind = TransitionKind.NONE
		TransitionKind.CLOSE:
			_transition_kind = TransitionKind.NONE
			_open = false
			visible = false
			release_focus()
			_close_signal_pending = true
	_transition_tick = 0
	if _transition_kind == TransitionKind.NONE and _open and is_instance_valid(_buffered_transition_input):
		var buffered := _buffered_transition_input
		_buffered_transition_input = null
		_replay_buffered_input.call_deferred(buffered)


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadMotion:
		var axis_event := event as InputEventJoypadMotion
		if axis_event.axis not in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
			return
		var value := signi(int(signf(axis_event.axis_value))) if absf(axis_event.axis_value) >= 0.5 else 0
		var axis_index := 0 if axis_event.axis == JOY_AXIS_LEFT_X else 1
		if _stick_state[axis_index] == value:
			return
		_stick_state[axis_index] = value
		if value == 0:
			return
		var command := InputEventAction.new()
		command.pressed = true
		command.action = (&"move_left" if value < 0 else &"move_right") if axis_index == 0 else (&"move_up" if value < 0 else &"move_down")
		_input(command)
		return
	if not _open:
		return
	if is_capturing_binding():
		_handle_binding_capture(event)
		return
	if not event.is_pressed():
		return
	if _transition_kind != TransitionKind.NONE:
		if _transition_kind != TransitionKind.CLOSE and _is_menu_command(event) and not _is_non_navigation_echo(event):
			_buffered_transition_input = event.duplicate() as InputEvent
			_consume_input()
		return
	if event is InputEventKey and event.echo and not _is_navigation_event(event):
		return

	if weapon_selector_open():
		_handle_weapon_selector_input(event)
		return
	if _is_page_left_event(event):
		set_page(_page - 1)
		_consume_input()
		return
	if _is_page_right_event(event):
		set_page(_page + 1)
		_consume_input()
		return
	if _is_close_event(event):
		if not _confirm_action.is_empty():
			_confirm_action = ""
			_status_text = ""
		else:
			close_menu()
		_consume_input()
		return
	if _is_up_event(event):
		_move_selection(Vector2i.UP)
		_consume_input()
		return
	if _is_down_event(event):
		_move_selection(Vector2i.DOWN)
		_consume_input()
		return
	if _is_left_event(event):
		_adjust_current(-1)
		_consume_input()
		return
	if _is_right_event(event):
		_adjust_current(1)
		_consume_input()
		return
	if _is_confirm_event(event):
		_activate_current()
		_consume_input()


func _replay_buffered_input(event: InputEvent) -> void:
	if _open and _transition_kind == TransitionKind.NONE and is_instance_valid(event):
		_input(event)


func _is_menu_command(event: InputEvent) -> bool:
	return (
		_is_page_left_event(event)
		or _is_page_right_event(event)
		or _is_close_event(event)
		or _is_navigation_event(event)
		or _is_confirm_event(event)
	)


func _is_non_navigation_echo(event: InputEvent) -> bool:
	return event is InputEventKey and event.echo and not _is_navigation_event(event)


func _move_selection(direction: Vector2i) -> void:
	_rows[_page] = posmod(_rows[_page] + direction.y, PAGE_ROW_COUNTS[_page])
	_confirm_action = ""
	_play_ui_sound("cursor")
	queue_redraw()


func _adjust_current(direction: int) -> void:
	if _page == PAGE_AUDIO:
		_adjust_audio(direction)
	elif _page == PAGE_EQUIP:
		_activate_current()
	queue_redraw()


func _activate_current() -> void:
	match _page:
		PAGE_EQUIP:
			match _rows[_page]:
				0, 1: _open_weapon_selector("main" if _rows[_page] == 0 else "sub")
				2:
					_call_store(&"switch_active_loadout")
					_active_loadout = _read_active_loadout()
					_save_settings()
				3: close_menu()
		PAGE_SUPPLIES:
			var player := get_tree().get_first_node_in_group("player")
			var session := get_node_or_null("/root/SessionService")
			if _rows[_page] == 0 and player != null and session != null:
				_show_status("已补充生命" if session.use_tank(player) > 0 else "生命已满或储备不足")
			elif session != null:
				_show_status("已保存检查点" if session.save_checkpoint() else "保存失败，请检查磁盘")
		PAGE_CONTROL:
			if _rows[_page] < CONTROL_ACTIONS.size():
				_start_binding_capture(CONTROL_ACTIONS[_rows[_page]])
			else:
				if _store_has_method(&"reset_keyboard_bindings"):
					_call_store(&"reset_keyboard_bindings")
				_save_settings()
				_show_status("已恢复默认按键")
		PAGE_SYSTEM:
			match _rows[_page]:
				0:
					var fullscreen := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
					_call_store(&"set_fullscreen", [not fullscreen])
					_save_settings()
				1:
					if title_context:
						close_menu()
					else:
						_confirm_system("retry")
				2:
					_confirm_system("quit" if title_context else "title")
				3:
					if _store_has_property(&"assist_jump"):
						_settings_store.set("assist_jump", not _settings_store.get("assist_jump"))
						_save_settings()
				4: close_menu()
		PAGE_AUDIO:
			_toggle_audio_mute(AUDIO_BUSES[_rows[_page]])
	queue_redraw()


func _confirm_system(action: String) -> void:
	if _confirm_action != action:
		_confirm_action = action
		_show_status("再次确认执行；方向键或取消返回")
		return
	_confirm_action = ""
	if action == "quit":
		get_node("/root/SoundService").quit_game()
	elif action == "retry":
		var player := get_tree().get_first_node_in_group("player")
		if player != null:
			var session := get_node_or_null("/root/SessionService")
			if session != null and is_instance_valid(session.stage):
				session.retry.call_deferred()
			else:
				player.respawn()
		close_menu()
	elif action == "title":
		get_tree().paused = false
		get_tree().change_scene_to_file("res://scenes/initial_menu.tscn")


func _open_weapon_selector(slot: String) -> void:
	_selector_slot = slot
	_selector_weapon = _weapon_for(_active_loadout, slot)
	_selector_expand_tick = 0
	_play_ui_sound("confirm")
	queue_redraw()


func _close_weapon_selector() -> void:
	_selector_slot = ""
	_selector_weapon = ""
	_selector_expand_tick = 0


func _handle_weapon_selector_input(event: InputEvent) -> void:
	if _is_cancel_event(event) or _is_close_event(event):
		_close_weapon_selector()
		_play_ui_sound("cancel")
		queue_redraw()
		_consume_input()
		return
	if _is_left_event(event) or _is_right_event(event):
		var direction := -1 if _is_left_event(event) else 1
		var current_index := UNLOCKED_WEAPONS.find(_selector_weapon)
		if current_index < 0:
			current_index = 0
		_selector_weapon = UNLOCKED_WEAPONS[posmod(current_index + direction, UNLOCKED_WEAPONS.size())]
		_play_ui_sound("cursor")
		queue_redraw()
		_consume_input()
		return
	if _is_confirm_event(event):
		var changed := _set_weapon(_active_loadout, _selector_slot, _selector_weapon)
		var main_weapon := _weapon_for(_active_loadout, "main")
		var sub_weapon := _weapon_for(_active_loadout, "sub")
		_close_weapon_selector()
		_save_settings()
		if changed:
			equipment_changed.emit(_active_loadout, main_weapon, sub_weapon)
			_show_status("装备已更新")
		_play_ui_sound("confirm")
		queue_redraw()
		_consume_input()


func _set_weapon(loadout: String, slot: String, weapon: String) -> bool:
	var normalized_loadout := _normalize_loadout(loadout)
	var normalized_slot := slot.to_lower()
	var normalized_weapon := _normalize_weapon(weapon)
	if normalized_weapon not in UNLOCKED_WEAPONS:
		return false
	var before_main := _weapon_for(normalized_loadout, "main")
	var before_sub := _weapon_for(normalized_loadout, "sub")
	if _store_has_method(&"set_loadout_weapon"):
		_call_store(&"set_loadout_weapon", [normalized_loadout, normalized_slot, normalized_weapon])
	else:
		var other_slot := "sub" if normalized_slot == "main" else "main"
		var current_weapon: String = _fallback_loadouts[normalized_loadout][normalized_slot]
		if _fallback_loadouts[normalized_loadout][other_slot] == normalized_weapon:
			_fallback_loadouts[normalized_loadout][other_slot] = current_weapon
		_fallback_loadouts[normalized_loadout][normalized_slot] = normalized_weapon
	_fallback_loadouts[normalized_loadout]["main"] = _weapon_for(normalized_loadout, "main")
	_fallback_loadouts[normalized_loadout]["sub"] = _weapon_for(normalized_loadout, "sub")
	return before_main != _weapon_for(normalized_loadout, "main") or before_sub != _weapon_for(normalized_loadout, "sub")


func _adjust_audio(direction: int) -> void:
	var bus: String = AUDIO_BUSES[_rows[PAGE_AUDIO]]
	var next_value := snappedf(clampf(_volume_for(bus) + direction * 0.05, 0.0, 1.0), 0.05)
	_set_volume(bus, next_value)
	if next_value > 0.0:
		_last_audible[bus] = next_value
	_show_status("%s %d" % [bus.to_upper(), roundi(next_value * 100.0)])
	_play_ui_sound("cursor")


func _toggle_audio_mute(bus: String) -> void:
	var current := _volume_for(bus)
	if current > 0.0:
		_last_audible[bus] = current
		_set_volume(bus, 0.0)
		_show_status("已静音")
	else:
		var restored: float = maxf(float(_last_audible.get(bus, 0.8)), 0.05)
		_set_volume(bus, restored)
		_show_status("已恢复音量")
	_play_ui_sound("confirm")


func _set_volume(bus: String, value: float) -> void:
	var normalized_bus := bus.to_lower()
	var normalized_value := clampf(value, 0.0, 1.0)
	_fallback_volumes[normalized_bus] = normalized_value
	if _store_has_method(&"set_volume"):
		_call_store(&"set_volume", [normalized_bus, normalized_value])
	else:
		var audio_bus_name := "SFX" if normalized_bus == "sfx" else normalized_bus.capitalize()
		var bus_index := AudioServer.get_bus_index(audio_bus_name)
		if bus_index >= 0:
			AudioServer.set_bus_mute(bus_index, normalized_value <= 0.0)
			AudioServer.set_bus_volume_db(bus_index, linear_to_db(maxf(normalized_value, 0.0001)))
	_save_settings()
	queue_redraw()


func _start_binding_capture(action: StringName) -> void:
	_capture_action = action
	_show_status("按下新按键；%s 取消" % InputPrompts.label([&"ui_cancel"]))
	_play_ui_sound("confirm")
	queue_redraw()


func _handle_binding_capture(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.is_action_pressed("ui_cancel"):
		_capture_action = &""
		_show_status("已取消")
		_consume_input()
		return
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	var keycode := key_event.physical_keycode if key_event.physical_keycode != KEY_NONE else key_event.keycode
	if keycode == KEY_ESCAPE:
		_capture_action = &""
		_show_status("已取消")
		_play_ui_sound("cancel")
		_consume_input()
		return
	if keycode == KEY_NONE:
		return

	var action := _capture_action
	var accepted := true
	if _store_has_method(&"rebind_keyboard"):
		var result: Variant = _call_store(&"rebind_keyboard", [action, keycode])
		if result is bool:
			accepted = result
	else:
		_rebind_input_map(action, keycode)
	if accepted:
		_capture_action = &""
		_save_settings()
		_show_status("%s 已修改" % _control_label(action))
		_play_ui_sound("confirm")
	else:
		_show_status("按键未改变")
		_play_ui_sound("denied")
	queue_redraw()
	_consume_input()


func _rebind_input_map(action: StringName, keycode: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for existing: InputEvent in InputMap.action_get_events(action):
		if existing is InputEventKey:
			InputMap.action_erase_event(action, existing)
	var replacement := InputEventKey.new()
	replacement.physical_keycode = keycode
	InputMap.action_add_event(action, replacement)


func _save_settings() -> void:
	if _store_has_method(&"save"):
		_call_store(&"save")


func _read_active_loadout() -> String:
	var value: Variant = _active_loadout
	if _store_has_method(&"get_active_loadout"):
		value = _call_store(&"get_active_loadout")
	elif _store_has_property(&"active_loadout"):
		value = _settings_store.get(&"active_loadout")
	return _normalize_loadout(value)


func _weapon_for(loadout: String, slot: String) -> String:
	var normalized_loadout := _normalize_loadout(loadout)
	var normalized_slot := slot.to_lower()
	var value: Variant = _fallback_loadouts[normalized_loadout].get(normalized_slot, "saber")
	if _store_has_method(&"get_loadout_weapon"):
		value = _call_store(&"get_loadout_weapon", [normalized_loadout, normalized_slot])
	return _normalize_weapon(value)


func _volume_for(bus: String) -> float:
	var normalized_bus := bus.to_lower()
	var value: Variant = _fallback_volumes.get(normalized_bus, 1.0)
	if _store_has_method(&"get_volume"):
		value = _call_store(&"get_volume", [normalized_bus])
	if value is int and int(value) > 1:
		return clampf(float(value) / 100.0, 0.0, 1.0)
	return clampf(float(value), 0.0, 1.0)


func _binding_text(action: StringName) -> String:
	if _store_has_method(&"binding_text"):
		var stored: Variant = _call_store(&"binding_text", [action])
		if stored != null and not str(stored).is_empty():
			return str(stored).to_upper().left(16)
	if InputMap.has_action(action):
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey:
				var key_event := event as InputEventKey
				var keycode := key_event.physical_keycode if key_event.physical_keycode != KEY_NONE else key_event.keycode
				return OS.get_keycode_string(keycode).to_upper().left(16)
	return "---"


func _normalize_loadout(value: Variant) -> String:
	if value is int:
		return "B" if int(value) == 1 else "A"
	return "B" if str(value).to_upper() == "B" else "A"


func _normalize_weapon(value: Variant) -> String:
	var normalized := str(value).to_lower()
	return normalized if normalized in WEAPON_ORDER else "saber"


func _control_label(action: StringName) -> String:
	var index := CONTROL_ACTIONS.find(action)
	return CONTROL_ZH[index] if index >= 0 else str(action)


func _show_status(text: String) -> void:
	_status_text = text
	_status_ticks = 90
	queue_redraw()


func _store_has_method(method: StringName) -> bool:
	return is_instance_valid(_settings_store) and _settings_store.has_method(method)


func _store_has_property(property_name: StringName) -> bool:
	if not is_instance_valid(_settings_store):
		return false
	for property: Dictionary in _settings_store.get_property_list():
		if StringName(property.get("name", "")) == property_name:
			return true
	return false


func _call_store(method: StringName, arguments: Array = []) -> Variant:
	if not _store_has_method(method):
		return null
	return _settings_store.callv(method, arguments)


func _is_close_event(event: InputEvent) -> bool:
	if event is InputEventKey:
		var key_event := event as InputEventKey
		var keycode := key_event.physical_keycode if key_event.physical_keycode != KEY_NONE else key_event.keycode
		return keycode == KEY_ESCAPE
	return event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"pause")


func _is_cancel_event(event: InputEvent) -> bool:
	return event.is_action_pressed(&"ui_cancel")


func _is_confirm_event(event: InputEvent) -> bool:
	return event.is_action_pressed(&"ui_accept") or event.is_action_pressed(&"jump")


func _is_page_left_event(event: InputEvent) -> bool:
	if event is InputEventKey:
		var key_event := event as InputEventKey
		var keycode := key_event.physical_keycode if key_event.physical_keycode != KEY_NONE else key_event.keycode
		return keycode == KEY_Q or keycode == KEY_PAGEUP
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).button_index == JOY_BUTTON_LEFT_SHOULDER
	return false


func _is_page_right_event(event: InputEvent) -> bool:
	if event is InputEventKey:
		var key_event := event as InputEventKey
		var keycode := key_event.physical_keycode if key_event.physical_keycode != KEY_NONE else key_event.keycode
		return keycode == KEY_E or keycode == KEY_PAGEDOWN
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).button_index == JOY_BUTTON_RIGHT_SHOULDER
	return false


func _is_up_event(event: InputEvent) -> bool:
	return event.is_action_pressed(&"ui_up") or event.is_action_pressed(&"move_up")


func _is_down_event(event: InputEvent) -> bool:
	return event.is_action_pressed(&"ui_down") or event.is_action_pressed(&"move_down")


func _is_left_event(event: InputEvent) -> bool:
	return event.is_action_pressed(&"ui_left") or event.is_action_pressed(&"move_left")


func _is_right_event(event: InputEvent) -> bool:
	return event.is_action_pressed(&"ui_right") or event.is_action_pressed(&"move_right")


func _is_navigation_event(event: InputEvent) -> bool:
	return _is_up_event(event) or _is_down_event(event) or _is_left_event(event) or _is_right_event(event)


func _consume_input() -> void:
	if is_inside_tree():
		get_viewport().set_input_as_handled()


func _play_ui_sound(kind: String) -> void:
	if not is_instance_valid(_ui_audio):
		return
	var frequency := 720.0
	var duration := 0.035
	match kind:
		"cursor":
			frequency = 820.0
			duration = 0.025
		"confirm":
			frequency = 1080.0
			duration = 0.045
		"cancel":
			frequency = 360.0
			duration = 0.055
		"slide":
			frequency = 620.0
			duration = 0.065
		"denied":
			frequency = 210.0
			duration = 0.075
	_ui_audio.stream = _make_ui_tone(frequency, duration)
	_ui_audio.play()


func _make_ui_tone(frequency: float, duration: float) -> AudioStreamWAV:
	var mix_rate := 22050
	var sample_count := maxi(1, roundi(duration * mix_rate))
	var bytes := PackedByteArray()
	bytes.resize(sample_count)
	for index in sample_count:
		var progress := float(index) / float(sample_count)
		var envelope := 1.0 - progress
		var wave := sin(TAU * frequency * float(index) / float(mix_rate))
		bytes[index] = clampi(roundi(128.0 + wave * envelope * 34.0), 0, 255)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_8_BITS
	stream.mix_rate = mix_rate
	stream.stereo = false
	stream.data = bytes
	return stream


# Checked before confirm in _input, so confirm never shows one of these.
const CLAIMED_BEFORE_CONFIRM := [KEY_Q, KEY_E, KEY_PAGEUP, KEY_PAGEDOWN, KEY_ESCAPE, &"ui_cancel",
	&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"move_up", &"move_down", &"move_left", &"move_right"]
const CONTROL_ZH := ["向上 / 交互", "向下", "向左", "向右", "跳跃", "主武器", "副武器", "冲刺", "切换装备", "暂停"]
const PAGE_ZH := ["装备", "补给", "操作", "系统", "声音"]

func _draw() -> void:
	UI.panel(self, Rect2(0, 0, 240, 160))
	UI.text(self, "系统设置" if title_context else "暂停", Vector2(12, 17), 12)
	UI.text(self, "ZERO / REBIRTH", Vector2(124, 16), 8, UI.MUTED)
	var pages := [2, 3, 4] if title_context else [0, 1, 2, 3, 4]
	for i in pages.size():
		var page: int = pages[i]
		var x := 12.0 + i * 44.0
		if page == _page:
			draw_rect(Rect2(x, 23, 40, 17), UI.ACCENT)
		UI.text(self, PAGE_ZH[page], Vector2(x + 9, 35), 10, UI.INK if page == _page else UI.MUTED)
	var labels: Array[String] = []
	var values: Array[String] = []
	var hint := ""
	match _page:
		PAGE_EQUIP:
			labels.assign(["主武器", "副武器", "切换装备方案", "继续游戏"])
			values.assign([_weapon_label(_weapon_for(_active_loadout, "main")), _weapon_label(_weapon_for(_active_loadout, "sub")), _active_loadout, ""])
			hint = "装备两种武器；选择已装备武器会交换槽位"
		PAGE_SUPPLIES:
			var session := get_node_or_null("/root/SessionService")
			labels.assign(["使用储能罐", "保存检查点"])
			values.assign(["%d / 32" % (session.tank_energy if session else 0), ""])
			hint = "满血时拾取的生命补给会存入储能罐"
		PAGE_CONTROL:
			labels.assign(CONTROL_ZH)
			labels.append("恢复默认按键")
			for action: StringName in CONTROL_ACTIONS:
				values.append(_binding_text(action))
			values.append("")
			hint = "确认改键；按键冲突会交换"
		PAGE_SYSTEM:
			labels.assign(["显示模式", "返回" if title_context else "检查点重试", "退出游戏" if title_context else "返回标题", "跳跃宽限", "关闭菜单"])
			values.assign(["全屏" if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN else "窗口", "", "", "增强" if _store_has_property(&"assist_jump") and _settings_store.get("assist_jump") else "经典", ""])
			hint = "增强模式允许提前起跳和短暂离台起跳" if _rows[_page] == 3 else "检查点自动保存，重试恢复生命和场景物件"
		PAGE_AUDIO:
			labels.assign(["总音量", "音乐", "音效"])
			for bus: String in AUDIO_BUSES:
				values.append("%d%%" % roundi(_volume_for(bus) * 100))
			hint = "左右调整音量；确认切换静音"
	var first := clampi(_rows[_page] - 3, 0, maxi(0, labels.size() - 5))
	for i in range(first, mini(first + 5, labels.size())):
		var y := 47.0 + (i - first) * 15.0
		var selected := i == _rows[_page]
		if selected:
			draw_rect(Rect2(10, y - 1, 220, 15), UI.SELECTED)
			draw_rect(Rect2(10, y - 1, 2, 15), UI.ACCENT)
		UI.text(self, labels[i], Vector2(17, y + 10), 10, UI.TEXT if selected else UI.MUTED)
		UI.text(self, values[i], Vector2(128, y + 10), 9, UI.ACCENT, 96)
	if labels.size() > 5:
		UI.text(self, "%d / %d" % [_rows[_page] + 1, labels.size()], Vector2(194, 130), 8, UI.MUTED)
	UI.text(self, hint, Vector2(12, 132), 8, UI.MUTED, 216)
	draw_line(Vector2(12, 139), Vector2(228, 139), UI.EDGE)
	var confirm := InputPrompts.label([&"jump", &"ui_accept"], CLAIMED_BEFORE_CONFIRM)
	var cancel := InputPrompts.label([&"ui_cancel"])
	var help := "%s 翻页   %s 确认   %s 返回" % ["LB / RB" if InputPrompts.gamepad else "Q / E", confirm, cancel]
	UI.text(self, help, Vector2(12, 152), 9, UI.MUTED, 216)
	if not _status_text.is_empty():
		draw_rect(Rect2(10, 121, 220, 17), UI.INK)
		UI.text(self, _status_text, Vector2(14, 133), 9, UI.ACCENT, 212)
	if weapon_selector_open() or is_capturing_binding():
		draw_rect(Rect2(0, 0, 240, 160), Color(0, 0, 0, 0.75))
		UI.panel(self, Rect2(22, 49, 196, 63))
		UI.text(self, "按下新按键" if is_capturing_binding() else "选择主武器" if _selector_slot == "main" else "选择副武器", Vector2(34, 65), 11)
		UI.text(self, "%s 取消" % cancel if is_capturing_binding() else "<   " + _weapon_label(_selector_weapon) + "   >", Vector2(42, 86), 12, UI.ACCENT)
		UI.text(self, "占用的按键会自动交换" if is_capturing_binding() else "左右选择   %s 确认   %s 取消" % [confirm, cancel], Vector2(34, 102), 9, UI.MUTED, 180)

	if _transition_kind == TransitionKind.OPEN or _transition_kind == TransitionKind.CLOSE:
		var fade := float(_transition_tick) / TRANSITION_TICKS
		if _transition_kind == TransitionKind.OPEN:
			fade = 1.0 - fade
		draw_rect(Rect2(0, 0, 240, 160), Color(0, 0, 0, fade))


func _weapon_label(weapon: String) -> String:
	return "Z 光剑" if weapon == "saber" else "爆破枪"


func _process(_delta: float) -> void:
	# Resume outside the physics step: Godot issue #122378 affects moving bodies
	# when SceneTree is unpaused from physics/deferred callbacks.
	if _close_signal_pending:
		_close_signal_pending = false
		close_requested.emit()
