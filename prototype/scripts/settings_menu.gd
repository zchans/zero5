class_name SettingsMenu
extends Control

signal close_requested
signal equipment_changed(loadout: String, main_weapon: String, sub_weapon: String)
signal armor_changed(slot: String, chip_id: String)

const VIEW_SIZE := Vector2(240, 160)
const TILEMAP_WIDTH := 240.0
const TRANSITION_TICKS := 16
const SELECTOR_EXPAND_TICKS := 8
const HEAL_FLASH_DURATION := 18
const CONTROL_VISIBLE_ROWS := 5

const PAGE_EQUIP := 0
const PAGE_SUPPLIES := 1
const PAGE_CONTROL := 2
const PAGE_SYSTEM := 3
const PAGE_AUDIO := 4
const PAGE_NAMES := ["EQUIP", "SUPPLIES", "CONTROL", "SYSTEM", "AUDIO"]
const PAGE_ROW_COUNTS := [7, 3, 11, 5, 3]

const LOADOUTS := ["A", "B"]
const ARMOR_SLOTS := ["head", "body", "foot"]
const WEAPON_ORDER := ["buster", "saber"]
const UNLOCKED_WEAPONS := ["buster", "saber"]
const SELECTOR_WEAPONS := ["buster", "saber", "rod", "shield"]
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

# Checked before confirm in _input, so confirm never shows one of these.
const CLAIMED_BEFORE_CONFIRM := [KEY_Q, KEY_E, KEY_PAGEUP, KEY_PAGEDOWN, KEY_ESCAPE, &"ui_cancel",
	&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"move_up", &"move_down", &"move_left", &"move_right"]
const CONTROL_ZH := ["向上 / 交互", "向下", "向左", "向右", "跳跃", "主武器", "副武器", "冲刺", "切换装备", "暂停"]
const PAGE_ZH := ["装备", "补给", "操作", "系统", "声音"]
const AUDIO_ZH := ["总音量", "音乐", "音效"]

const LEFT_SHOULDER_RECT := Rect2(4, 146, 78, 14)
const RIGHT_SHOULDER_RECT := Rect2(158, 146, 78, 14)
const WEAPON_MODAL_RECT := Rect2(16, 36, 208, 88)
const ARMOR_MODAL_RECT := Rect2(14, 34, 212, 94)
const CAPTURE_MODAL_RECT := Rect2(18, 44, 204, 74)

enum TransitionKind {
	NONE,
	OPEN,
	CLOSE,
	SLIDE,
}

const UI := preload("res://scripts/ui_style.gd")
const RmzMenuArt := preload("res://scripts/runtime/rmz_menu_art.gd")
const ArmorCatalog := preload("res://scripts/runtime/armor_chips.gd")
const ArchiveCatalog := preload("res://scripts/runtime/archive_data.gd")
const ArchiveReader := preload("res://scripts/runtime/archive_reader.gd")

static var _tone_cache := {}

var archive_reader: ArchiveReader
var title_context := false
# Set by a stage: what leaving it does, and where that leads.
var leave := Callable()
var leave_name := "标题"
var leave_hint := "返回标题界面"
var _page := PAGE_EQUIP
var _confirm_action := ""

var _stick_state := Vector2i.ZERO
var _settings_store: Object
var _open := false
var _close_signal_pending := false
var _rows: Array[int] = [0, 0, 0, 0, 0]
var _equip_col := 0
var _control_scroll := 0
var _capture_action: StringName = &""
var _active_loadout := "A"
var _status_text := ""
var _status_ticks := 0
var _animation_tick := 0
var _heal_flash_ticks := 0

var _transition_kind := TransitionKind.NONE
var _transition_tick := 0
var _transition_target_page := PAGE_EQUIP
var _transition_direction := 1
var _buffered_transition_input: InputEvent

var _selector_slot := ""
var _selector_weapon := ""
var _selector_expand_tick := 0

var _armor_selector_slot := ""
var _armor_selector_chip := ""
var _armor_selector_expand_tick := 0

var _last_mouse_pos := Vector2(-1, -1)
var _hover_target := ""

var _ui_audio: AudioStreamPlayer
var _prompt_connected := false

var _last_audible := {"master": 1.0, "music": 0.8, "sfx": 1.0}
var _fallback_loadouts := {
	"A": {"main": "saber", "sub": "buster"},
	"B": {"main": "buster", "sub": "saber"},
}
var _fallback_armor := {"head": "none", "body": "none", "foot": "none"}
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

	archive_reader = ArchiveReader.new()
	archive_reader.size = VIEW_SIZE
	archive_reader.position = Vector2.ZERO
	add_child(archive_reader)
	archive_reader.closed.connect(_on_archive_closed)

	var prompt_service := get_node_or_null("/root/PromptService")
	if prompt_service != null and prompt_service.has_signal("changed"):
		prompt_service.changed.connect(queue_redraw)
		_prompt_connected = true

	visible = _open
	set_process_input(true)
	set_process(true)
	queue_redraw()


func _exit_tree() -> void:
	if is_instance_valid(_ui_audio):
		_ui_audio.stop()
		_ui_audio.stream = null
	if _prompt_connected:
		var prompt_service := get_node_or_null("/root/PromptService")
		if prompt_service != null and prompt_service.has_signal("changed") and prompt_service.changed.is_connected(queue_redraw):
			prompt_service.changed.disconnect(queue_redraw)
		_prompt_connected = false


func bind_settings(settings_store: Object) -> void:
	_settings_store = settings_store
	_active_loadout = _read_active_loadout()
	for slot: String in ARMOR_SLOTS:
		_fallback_armor[slot] = _armor_chip_for(slot)
	for bus: String in AUDIO_BUSES:
		var current := _volume_for(bus)
		if current > 0.0:
			_last_audible[bus] = current
	queue_redraw()


func open_menu() -> void:
	if _open:
		return
	if is_archive_open():
		archive_reader.close_reader()
	_open = true
	visible = true
	_page = PAGE_CONTROL if title_context else PAGE_EQUIP
	_transition_target_page = _page
	_transition_kind = TransitionKind.OPEN
	_transition_tick = 0
	_buffered_transition_input = null
	_capture_action = &""
	_confirm_action = ""
	_status_text = ""
	_status_ticks = 0
	_heal_flash_ticks = 0
	_hover_target = ""
	_last_mouse_pos = Vector2(-1, -1)
	_stick_state = Vector2i.ZERO
	_close_weapon_selector()
	_close_armor_selector()
	_sync_equip_col(_rows[PAGE_EQUIP])
	_sync_control_scroll()
	_active_loadout = _read_active_loadout()
	grab_focus()
	queue_redraw()


func close_menu() -> void:
	if not _open or _transition_kind == TransitionKind.CLOSE:
		return
	if is_archive_open():
		archive_reader.close_reader()
	_capture_action = &""
	_confirm_action = ""
	_close_weapon_selector()
	_close_armor_selector()
	_transition_kind = TransitionKind.CLOSE
	_transition_tick = 0
	_play_ui_sound("cancel")
	queue_redraw()


func open_archive_reader(category := 0) -> void:
	if not is_instance_valid(archive_reader):
		return
	_confirm_action = ""
	_status_text = ""
	_status_ticks = 0
	_close_weapon_selector()
	_close_armor_selector()
	move_child(archive_reader, get_child_count() - 1)
	archive_reader.open_reader(category)
	queue_redraw()


func is_archive_open() -> bool:
	return is_instance_valid(archive_reader) and archive_reader.is_reader_open()


func _on_archive_closed() -> void:
	_stick_state = Vector2i.ZERO
	_hover_target = ""
	_last_mouse_pos = Vector2(-1, -1)
	if _open and _transition_kind != TransitionKind.CLOSE and is_inside_tree():
		grab_focus()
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


func armor_selector_open() -> bool:
	return not _armor_selector_slot.is_empty()


func selected_armor_chip() -> String:
	return _armor_selector_chip


func armor_chip(slot: String) -> String:
	return _armor_chip_for(slot)


func active_loadout_id() -> String:
	return _active_loadout


func equipment_weapon(loadout: String, slot: String) -> String:
	return _weapon_for(loadout, slot)


func volume_value(bus: String) -> float:
	return _volume_for(bus)


func set_page(page_index: int) -> void:
	_confirm_action = ""
	_status_text = ""
	_status_ticks = 0
	var next_page := posmod(page_index, PAGE_NAMES.size())
	if title_context and next_page < PAGE_CONTROL:
		next_page = PAGE_AUDIO if page_index < _page else PAGE_CONTROL
	if next_page == _page or _transition_kind != TransitionKind.NONE:
		return
	_capture_action = &""
	_close_weapon_selector()
	_close_armor_selector()
	_hover_target = ""
	if not _open:
		_page = next_page
		_transition_target_page = next_page
		queue_redraw()
		return
	_transition_target_page = next_page
	var vis := _visible_pages()
	var cur_vis := vis.find(_page)
	var nxt_vis := vis.find(next_page)
	if cur_vis >= 0 and nxt_vis >= 0 and vis.size() > 1:
		var forward_dist := posmod(nxt_vis - cur_vis, vis.size())
		_transition_direction = -1 if forward_dist > vis.size() / 2 else 1
	else:
		var forward_distance := posmod(next_page - _page, PAGE_NAMES.size())
		_transition_direction = -1 if forward_distance > PAGE_NAMES.size() / 2 else 1
	_transition_kind = TransitionKind.SLIDE
	_transition_tick = 0
	_play_ui_sound("slide")
	queue_redraw()


func select_row(row_index: int) -> void:
	_rows[_page] = clampi(row_index, 0, PAGE_ROW_COUNTS[_page] - 1)
	if _page == PAGE_EQUIP:
		_sync_equip_col(_rows[PAGE_EQUIP])
	elif _page == PAGE_CONTROL:
		_sync_control_scroll()
	_close_weapon_selector()
	_close_armor_selector()
	queue_redraw()


func _physics_process(_delta: float) -> void:
	if not _open:
		return
	_animation_tick = (_animation_tick + 1) % 1440
	if _status_ticks > 0:
		_status_ticks -= 1
		if _status_ticks == 0:
			_status_text = ""
	if _heal_flash_ticks > 0:
		_heal_flash_ticks -= 1
	if weapon_selector_open() and _selector_expand_tick < SELECTOR_EXPAND_TICKS:
		_selector_expand_tick += 1
	if armor_selector_open() and _armor_selector_expand_tick < SELECTOR_EXPAND_TICKS:
		_armor_selector_expand_tick += 1
	_advance_transition()
	if not is_archive_open():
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
	if is_archive_open():
		return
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
	if event is InputEventMouseMotion:
		_handle_mouse_motion(event as InputEventMouseMotion)
		return
	if event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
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
	if armor_selector_open():
		_handle_armor_selector_input(event)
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
			_status_ticks = 0
			_play_ui_sound("cancel")
			queue_redraw()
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


func _handle_mouse_motion(event: InputEventMouseMotion) -> void:
	if _transition_kind != TransitionKind.NONE:
		return
	var local_event := make_input_local(event) as InputEventMouseMotion
	if local_event == null:
		return
	var pos := local_event.position
	if _last_mouse_pos.x >= 0.0 and pos.distance_squared_to(_last_mouse_pos) < 1.0:
		return
	_last_mouse_pos = pos

	if weapon_selector_open():
		var new_modal_hover := ""
		for idx in SELECTOR_WEAPONS.size():
			if _weapon_card_rect(idx).has_point(pos):
				var candidate: String = SELECTOR_WEAPONS[idx]
				if candidate in UNLOCKED_WEAPONS:
					new_modal_hover = "weapon_%d" % idx
					if _selector_weapon != candidate:
						_selector_weapon = candidate
						_play_ui_sound("cursor")
						queue_redraw()
				break
		if new_modal_hover != _hover_target:
			_hover_target = new_modal_hover
			queue_redraw()
		return

	if armor_selector_open():
		var new_armor_hover := ""
		var chip_ids := ArmorCatalog.chip_ids_for_slot(_armor_selector_slot)
		for idx in chip_ids.size():
			if _armor_card_rect(idx, chip_ids.size()).has_point(pos):
				var candidate: String = chip_ids[idx]
				new_armor_hover = "armor_%d" % idx
				if _armor_selector_chip != candidate:
					_armor_selector_chip = candidate
					_play_ui_sound("cursor")
					queue_redraw()
				break
		if new_armor_hover != _hover_target:
			_hover_target = new_armor_hover
			queue_redraw()
		return

	var new_hover := ""
	var vis := _visible_pages()
	for i in vis.size():
		if _page_tab_rect(i, vis.size()).has_point(pos):
			new_hover = "tab_%d" % vis[i]
			break
	if new_hover.is_empty():
		if LEFT_SHOULDER_RECT.has_point(pos):
			new_hover = "shoulder_left"
		elif RIGHT_SHOULDER_RECT.has_point(pos):
			new_hover = "shoulder_right"
	if new_hover.is_empty():
		var hovered_row := _hit_test_row(_page, pos)
		if hovered_row >= 0:
			new_hover = "row_%d" % hovered_row
			if _rows[_page] != hovered_row:
				_rows[_page] = hovered_row
				if _page == PAGE_EQUIP:
					_sync_equip_col(hovered_row)
				_confirm_action = ""
				_play_ui_sound("cursor")
				queue_redraw()
	if new_hover != _hover_target:
		_hover_target = new_hover
		queue_redraw()


func _handle_mouse_button(event: InputEventMouseButton) -> void:
	if not event.pressed or _transition_kind != TransitionKind.NONE:
		return
	var local_event := make_input_local(event) as InputEventMouseButton
	if local_event == null:
		return
	var pos := local_event.position

	if weapon_selector_open():
		match event.button_index:
			MOUSE_BUTTON_RIGHT:
				_close_weapon_selector()
				_play_ui_sound("cancel")
				queue_redraw()
				_consume_input()
			MOUSE_BUTTON_WHEEL_UP:
				_cycle_selector_weapon(-1)
				_consume_input()
			MOUSE_BUTTON_WHEEL_DOWN:
				_cycle_selector_weapon(1)
				_consume_input()
			MOUSE_BUTTON_LEFT:
				var clicked_card := false
				for idx in SELECTOR_WEAPONS.size():
					if _weapon_card_rect(idx).has_point(pos):
						clicked_card = true
						var candidate: String = SELECTOR_WEAPONS[idx]
						if candidate in UNLOCKED_WEAPONS:
							_selector_weapon = candidate
							_confirm_weapon_selector()
						else:
							_show_status("该武器尚未解锁")
							_play_ui_sound("denied")
						break
				if not clicked_card and not WEAPON_MODAL_RECT.has_point(pos):
					_close_weapon_selector()
					_play_ui_sound("cancel")
					queue_redraw()
				_consume_input()
		return

	if armor_selector_open():
		match event.button_index:
			MOUSE_BUTTON_RIGHT:
				_close_armor_selector()
				_play_ui_sound("cancel")
				queue_redraw()
				_consume_input()
			MOUSE_BUTTON_WHEEL_UP:
				_cycle_armor_selector(-1)
				_consume_input()
			MOUSE_BUTTON_WHEEL_DOWN:
				_cycle_armor_selector(1)
				_consume_input()
			MOUSE_BUTTON_LEFT:
				var chip_ids := ArmorCatalog.chip_ids_for_slot(_armor_selector_slot)
				var clicked_card := false
				for idx in chip_ids.size():
					if _armor_card_rect(idx, chip_ids.size()).has_point(pos):
						clicked_card = true
						_armor_selector_chip = chip_ids[idx]
						_confirm_armor_selector()
						break
				if not clicked_card and not ARMOR_MODAL_RECT.has_point(pos):
					_close_armor_selector()
					_play_ui_sound("cancel")
					queue_redraw()
				_consume_input()
		return

	match event.button_index:
		MOUSE_BUTTON_RIGHT:
			if not _confirm_action.is_empty():
				_confirm_action = ""
				_status_text = ""
				_status_ticks = 0
				_play_ui_sound("cancel")
				queue_redraw()
			else:
				close_menu()
			_consume_input()
		MOUSE_BUTTON_WHEEL_UP:
			if _page == PAGE_AUDIO and _audio_slider_rect(_rows[PAGE_AUDIO]).grow(4.0).has_point(pos):
				_adjust_audio(1)
			else:
				_move_selection(Vector2i.UP)
			_consume_input()
		MOUSE_BUTTON_WHEEL_DOWN:
			if _page == PAGE_AUDIO and _audio_slider_rect(_rows[PAGE_AUDIO]).grow(4.0).has_point(pos):
				_adjust_audio(-1)
			else:
				_move_selection(Vector2i.DOWN)
			_consume_input()
		MOUSE_BUTTON_LEFT:
			var vis := _visible_pages()
			for i in vis.size():
				if _page_tab_rect(i, vis.size()).has_point(pos):
					set_page(vis[i])
					_consume_input()
					return
			if LEFT_SHOULDER_RECT.has_point(pos):
				set_page(_page - 1)
				_consume_input()
				return
			if RIGHT_SHOULDER_RECT.has_point(pos):
				set_page(_page + 1)
				_consume_input()
				return
			var clicked_row := _hit_test_row(_page, pos)
			if clicked_row >= 0:
				if _rows[_page] != clicked_row:
					_rows[_page] = clicked_row
					if _page == PAGE_EQUIP:
						_sync_equip_col(clicked_row)
					_confirm_action = ""
				if _page == PAGE_AUDIO:
					var slider := _audio_slider_rect(clicked_row)
					if slider.grow_individual(2.0, 4.0, 2.0, 4.0).has_point(pos):
						var ratio := clampf((pos.x - slider.position.x) / maxf(1.0, slider.size.x), 0.0, 1.0)
						var bus: String = AUDIO_BUSES[clicked_row]
						var next_val := snappedf(ratio, 0.05)
						_set_volume(bus, next_val)
						if next_val > 0.0:
							_last_audible[bus] = next_val
						_show_status("%s %d%%" % [AUDIO_ZH[clicked_row], roundi(next_val * 100.0)])
						_play_ui_sound("cursor")
						_consume_input()
						return
				_activate_current()
				_consume_input()
				return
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


func _sync_equip_col(row: int) -> void:
	if row in [0, 1, 2]:
		_equip_col = 0
	elif row in [4, 5, 6]:
		_equip_col = 1


func _move_selection(direction: Vector2i) -> void:
	if _page == PAGE_EQUIP:
		var cur := _rows[PAGE_EQUIP]
		if direction.y > 0:
			match cur:
				0:
					cur = 1
				1:
					cur = 2
				2:
					cur = 3
				3:
					cur = 4 if _equip_col == 1 else 0
				4:
					cur = 5
				5:
					cur = 6
				_:
					cur = 3
		elif direction.y < 0:
			match cur:
				0:
					cur = 3
				1:
					cur = 0
				2:
					cur = 1
				3:
					cur = 6 if _equip_col == 1 else 2
				4:
					cur = 3
				5:
					cur = 4
				_:
					cur = 5
		_rows[PAGE_EQUIP] = cur
		_sync_equip_col(cur)
	else:
		_rows[_page] = posmod(_rows[_page] + direction.y, PAGE_ROW_COUNTS[_page])
		if _page == PAGE_CONTROL:
			_sync_control_scroll()
	_confirm_action = ""
	_play_ui_sound("cursor")
	queue_redraw()


func _adjust_current(direction: int) -> void:
	match _page:
		PAGE_AUDIO:
			_adjust_audio(direction)
		PAGE_EQUIP:
			var cur := _rows[PAGE_EQUIP]
			var next_row := cur
			match cur:
				0:
					next_row = 4
				1:
					next_row = 5
				2:
					next_row = 6
				3:
					next_row = 2 if direction < 0 else 6
				4:
					next_row = 0
				5:
					next_row = 1
				6:
					next_row = 2
			if next_row != cur:
				_rows[PAGE_EQUIP] = next_row
				_sync_equip_col(next_row)
				_confirm_action = ""
				_play_ui_sound("cursor")
		PAGE_SYSTEM:
			match _rows[_page]:
				0:
					_toggle_fullscreen()
				3:
					_toggle_assist_jump()
	queue_redraw()


func _activate_current() -> void:
	match _page:
		PAGE_EQUIP:
			match _rows[_page]:
				0, 1:
					_open_weapon_selector("main" if _rows[_page] == 0 else "sub")
				2:
					_toggle_loadout()
				3:
					close_menu()
				4:
					_open_armor_selector("head")
				5:
					_open_armor_selector("body")
				6:
					_open_armor_selector("foot")
		PAGE_SUPPLIES:
			var player := get_tree().get_first_node_in_group("player")
			var session := get_node_or_null("/root/SessionService")
			match _rows[_page]:
				0:
					if player != null and session != null:
						var used: int = session.use_tank(player)
						if used > 0:
							_heal_flash_ticks = HEAL_FLASH_DURATION
							_show_status("已回复 +%d 点生命" % used)
							_play_ui_sound("confirm")
						else:
							_show_status("生命已满或储量不足")
							_play_ui_sound("denied")
					else:
						_show_status("当前无法使用储能罐")
						_play_ui_sound("denied")
				1:
					if session != null and is_instance_valid(session.stage):
						if session.save_checkpoint():
							_show_status("已保存当前检查点")
							_play_ui_sound("confirm")
						else:
							_show_status("保存失败，请检查磁盘")
							_play_ui_sound("denied")
					else:
						_show_status("当前关卡使用分区重试")
						_play_ui_sound("denied")
				2:
					open_archive_reader()
		PAGE_CONTROL:
			if _rows[_page] < CONTROL_ACTIONS.size():
				_start_binding_capture(CONTROL_ACTIONS[_rows[_page]])
			else:
				if _store_has_method(&"reset_keyboard_bindings"):
					_call_store(&"reset_keyboard_bindings")
				_save_settings()
				_show_status("已恢复默认按键")
				_play_ui_sound("confirm")
		PAGE_SYSTEM:
			match _rows[_page]:
				0:
					_toggle_fullscreen()
				1:
					if title_context:
						close_menu()
					else:
						_confirm_system("retry")
				2:
					_confirm_system("quit" if title_context else "title")
				3:
					_toggle_assist_jump()
				4:
					close_menu()
		PAGE_AUDIO:
			_toggle_audio_mute(AUDIO_BUSES[_rows[_page]])
	queue_redraw()


func _toggle_loadout() -> void:
	if _store_has_method(&"switch_active_loadout"):
		_call_store(&"switch_active_loadout")
		_active_loadout = _read_active_loadout()
	else:
		_active_loadout = "B" if _active_loadout == "A" else "A"
	_save_settings()
	_play_ui_sound("cursor")
	_show_status("已切换至方案 %s" % _active_loadout)


func _toggle_fullscreen() -> void:
	var fullscreen := _is_fullscreen()
	_call_store(&"set_fullscreen", [not fullscreen])
	_save_settings()
	_play_ui_sound("confirm")
	_show_status("显示模式：%s" % ("全屏" if not fullscreen else "窗口"))


func _toggle_assist_jump() -> void:
	if _store_has_property(&"assist_jump"):
		var next_val := not bool(_settings_store.get("assist_jump"))
		_settings_store.set("assist_jump", next_val)
		_save_settings()
		_play_ui_sound("confirm")
		_show_status("跳跃宽限：%s" % ("增强" if next_val else "经典"))


func _confirm_system(action: String) -> void:
	if _confirm_action != action:
		_confirm_action = action
		_show_status("再次确认执行；方向键或取消返回")
		_play_ui_sound("cursor")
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
		if leave.is_valid(): leave.call()
		else: get_tree().change_scene_to_file("res://scenes/initial_menu.tscn")


func _open_weapon_selector(slot: String) -> void:
	_close_armor_selector()
	_selector_slot = slot
	_selector_weapon = _weapon_for(_active_loadout, slot)
	_selector_expand_tick = 0
	_hover_target = ""
	_play_ui_sound("confirm")
	queue_redraw()


func _close_weapon_selector() -> void:
	_selector_slot = ""
	_selector_weapon = ""
	_selector_expand_tick = 0


func _cycle_selector_weapon(direction: int) -> void:
	var current_index := UNLOCKED_WEAPONS.find(_selector_weapon)
	if current_index < 0:
		current_index = 0
	_selector_weapon = UNLOCKED_WEAPONS[posmod(current_index + direction, UNLOCKED_WEAPONS.size())]
	_play_ui_sound("cursor")
	queue_redraw()


func _confirm_weapon_selector() -> void:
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


func _handle_weapon_selector_input(event: InputEvent) -> void:
	if _is_cancel_event(event) or _is_close_event(event):
		_close_weapon_selector()
		_play_ui_sound("cancel")
		queue_redraw()
		_consume_input()
		return
	if _is_left_event(event) or _is_right_event(event):
		var direction := -1 if _is_left_event(event) else 1
		_cycle_selector_weapon(direction)
		_consume_input()
		return
	if _is_confirm_event(event):
		_confirm_weapon_selector()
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


func _open_armor_selector(slot: String) -> void:
	var normalized_slot := slot.strip_edges().to_lower()
	if normalized_slot not in ARMOR_SLOTS:
		return
	_close_weapon_selector()
	_armor_selector_slot = normalized_slot
	_armor_selector_chip = _armor_chip_for(normalized_slot)
	_armor_selector_expand_tick = 0
	_hover_target = ""
	_play_ui_sound("confirm")
	queue_redraw()


func _close_armor_selector() -> void:
	_armor_selector_slot = ""
	_armor_selector_chip = ""
	_armor_selector_expand_tick = 0


func _cycle_armor_selector(direction: int) -> void:
	var chips := ArmorCatalog.chip_ids_for_slot(_armor_selector_slot)
	if chips.is_empty():
		return
	var current_index := chips.find(_armor_selector_chip)
	if current_index < 0:
		current_index = 0
	_armor_selector_chip = chips[posmod(current_index + direction, chips.size())]
	_play_ui_sound("cursor")
	queue_redraw()


func _confirm_armor_selector() -> void:
	var slot := _armor_selector_slot
	var chip_id := _armor_selector_chip
	var changed := _set_armor_chip(slot, chip_id)
	var equipped_chip := _armor_chip_for(slot)
	var chip_name := String(ArmorCatalog.chip_info(slot, equipped_chip).get("name", ""))
	_close_armor_selector()
	_save_settings()
	if changed:
		armor_changed.emit(slot, equipped_chip)
	_show_status("已装备 " + chip_name)
	_play_ui_sound("confirm")
	queue_redraw()


func _handle_armor_selector_input(event: InputEvent) -> void:
	if _is_cancel_event(event) or _is_close_event(event):
		_close_armor_selector()
		_play_ui_sound("cancel")
		queue_redraw()
		_consume_input()
		return
	if _is_left_event(event) or _is_up_event(event):
		_cycle_armor_selector(-1)
		_consume_input()
		return
	if _is_right_event(event) or _is_down_event(event):
		_cycle_armor_selector(1)
		_consume_input()
		return
	if _is_confirm_event(event):
		_confirm_armor_selector()
		_consume_input()


func _set_armor_chip(slot: String, chip_id: String) -> bool:
	var normalized_slot := slot.strip_edges().to_lower()
	if normalized_slot not in ARMOR_SLOTS:
		return false
	var normalized_chip := ArmorCatalog.sanitize(normalized_slot, chip_id)
	var before := _armor_chip_for(normalized_slot)
	if _store_has_method(&"set_armor_chip"):
		_call_store(&"set_armor_chip", [normalized_slot, normalized_chip])
	else:
		_fallback_armor[normalized_slot] = normalized_chip
	var after := _armor_chip_for(normalized_slot)
	_fallback_armor[normalized_slot] = after
	return before != after


func _adjust_audio(direction: int) -> void:
	var bus: String = AUDIO_BUSES[_rows[PAGE_AUDIO]]
	var next_value := snappedf(clampf(_volume_for(bus) + direction * 0.05, 0.0, 1.0), 0.05)
	_set_volume(bus, next_value)
	if next_value > 0.0:
		_last_audible[bus] = next_value
	_show_status("%s %d%%" % [AUDIO_ZH[_rows[PAGE_AUDIO]], roundi(next_value * 100.0)])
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
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			_capture_action = &""
			_show_status("已取消")
			_play_ui_sound("cancel")
			queue_redraw()
			_consume_input()
		return
	if event is InputEventJoypadButton and event.is_action_pressed("ui_cancel"):
		_capture_action = &""
		_show_status("已取消")
		_play_ui_sound("cancel")
		queue_redraw()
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
		queue_redraw()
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


func _armor_chip_for(slot: String) -> String:
	var normalized_slot := slot.strip_edges().to_lower()
	if normalized_slot not in ARMOR_SLOTS:
		return "none"
	var value: Variant = _fallback_armor.get(normalized_slot, "none")
	if _store_has_method(&"get_armor_chip"):
		value = _call_store(&"get_armor_chip", [normalized_slot])
	return ArmorCatalog.sanitize(normalized_slot, value)


func _volume_for(bus: String) -> float:
	var normalized_bus := bus.to_lower()
	var value: Variant = _fallback_volumes.get(normalized_bus, 1.0)
	if _store_has_method(&"get_volume"):
		value = _call_store(&"get_volume", [normalized_bus])
	if value is int and int(value) > 1:
		return clampf(float(value) / 100.0, 0.0, 1.0)
	return clampf(float(value), 0.0, 1.0)


func _is_fullscreen() -> bool:
	if _store_has_property(&"fullscreen"):
		return bool(_settings_store.get(&"fullscreen"))
	return DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN


func _binding_text(action: StringName) -> String:
	var keys: Array[int] = []
	if _store_has_method(&"get_keyboard_bindings"):
		var stored: Variant = _call_store(&"get_keyboard_bindings", [action])
		if stored is Array:
			for entry: Variant in stored:
				var code := int(entry)
				if code != KEY_NONE and code not in keys:
					keys.append(code)
	if keys.is_empty() and InputMap.has_action(action):
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey:
				var key_event := event as InputEventKey
				var keycode := key_event.physical_keycode if key_event.physical_keycode != KEY_NONE else key_event.keycode
				if keycode != KEY_NONE and int(keycode) not in keys:
					keys.append(int(keycode))
	if keys.is_empty():
		return "---"
	var names: PackedStringArray = PackedStringArray()
	for code: int in keys:
		names.append(InputPrompts.key_name(code as Key))
		if names.size() >= 2:
			break
	return " / ".join(names)


func _read_player_hp() -> int:
	if is_inside_tree():
		var player := get_tree().get_first_node_in_group("player")
		if player != null and player.get("hp") != null:
			return clampi(int(player.get("hp")), 0, FeelTuning.MAX_HP)
	return FeelTuning.MAX_HP


func _read_tank_energy() -> int:
	if is_inside_tree():
		var session := get_node_or_null("/root/SessionService")
		if session != null:
			return clampi(int(session.tank_energy), 0, 32)
	return 0


func _read_crystals() -> int:
	if is_inside_tree():
		var session := get_node_or_null("/root/SessionService")
		if session != null and session.get("crystals") != null:
			return clampi(int(session.get("crystals")), 0, 9999)
	return 0


func _visible_pages() -> Array[int]:
	if title_context:
		return [PAGE_CONTROL, PAGE_SYSTEM, PAGE_AUDIO]
	return [PAGE_EQUIP, PAGE_SUPPLIES, PAGE_CONTROL, PAGE_SYSTEM, PAGE_AUDIO]


func _sync_control_scroll() -> void:
	var total: int = PAGE_ROW_COUNTS[PAGE_CONTROL]
	var max_scroll := maxi(0, total - CONTROL_VISIBLE_ROWS)
	var row := _rows[PAGE_CONTROL]
	if row < _control_scroll:
		_control_scroll = row
	elif row >= _control_scroll + CONTROL_VISIBLE_ROWS:
		_control_scroll = row - CONTROL_VISIBLE_ROWS + 1
	_control_scroll = clampi(_control_scroll, 0, max_scroll)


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
	if DisplayServer.get_name() == "headless":
		return
	if not is_inside_tree() or not is_instance_valid(_ui_audio):
		return
	if not _tone_cache.has(kind):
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
		_tone_cache[kind] = _make_ui_tone(frequency, duration)
	_ui_audio.stream = _tone_cache[kind]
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


# --- Layout Geometry Helpers (shared by _draw and mouse hit-testing) ---

func _page_tab_rect(vis_idx: int, vis_count: int) -> Rect2:
	var gap := 2.0
	var total_w := 224.0
	var tab_w := floorf((total_w - gap * float(vis_count - 1)) / float(vis_count))
	var span_w := tab_w * float(vis_count) + gap * float(vis_count - 1)
	var start_x := 8.0 + floorf((total_w - span_w) * 0.5)
	return Rect2(start_x + float(vis_idx) * (tab_w + gap), 16.0, tab_w, 12.0)


func _equip_row_rect(row_idx: int) -> Rect2:
	match row_idx:
		0:
			return Rect2(10, 64, 98, 17)
		1:
			return Rect2(10, 84, 98, 17)
		2:
			return Rect2(10, 104, 98, 17)
		3:
			return Rect2(76, 124, 88, 13)
		4:
			return Rect2(132, 64, 98, 17)
		5:
			return Rect2(132, 84, 98, 17)
		_:
			return Rect2(132, 104, 98, 17)


func _supplies_row_rect(row_idx: int) -> Rect2:
	return Rect2(10, 77 + row_idx * 18, 220, 16)


func _control_slot_rect(slot: int) -> Rect2:
	return Rect2(13, 47 + slot * 15, 204, 14)


func _system_row_rect(row_idx: int) -> Rect2:
	return Rect2(10, 35 + row_idx * 18, 220, 16)


func _audio_row_rect(row_idx: int) -> Rect2:
	return Rect2(10, 36 + row_idx * 29, 220, 26)


func _audio_slider_rect(row_idx: int) -> Rect2:
	var row := _audio_row_rect(row_idx)
	return Rect2(22, row.position.y + 14.0, 196, 8)


func _weapon_card_rect(idx: int) -> Rect2:
	return Rect2(24 + idx * 48, 52, 44, 44)


func _armor_card_rect(idx: int, count: int) -> Rect2:
	var card_w := 31.0 if count >= 6 else 37.0
	var gap := 3.0 if count >= 6 else 4.0
	var total_w := float(count) * card_w + float(maxi(0, count - 1)) * gap
	var start_x := floorf(120.0 - total_w * 0.5)
	return Rect2(start_x + float(idx) * (card_w + gap), 48.0, card_w, 36.0)


func _hit_test_row(page_idx: int, pos: Vector2) -> int:
	match page_idx:
		PAGE_EQUIP:
			for i in PAGE_ROW_COUNTS[PAGE_EQUIP]:
				if _equip_row_rect(i).has_point(pos):
					return i
		PAGE_SUPPLIES:
			for i in PAGE_ROW_COUNTS[PAGE_SUPPLIES]:
				if _supplies_row_rect(i).has_point(pos):
					return i
		PAGE_CONTROL:
			var total: int = PAGE_ROW_COUNTS[PAGE_CONTROL]
			var visible_count := mini(CONTROL_VISIBLE_ROWS, maxi(0, total - _control_scroll))
			for slot in visible_count:
				if _control_slot_rect(slot).has_point(pos):
					return _control_scroll + slot
		PAGE_SYSTEM:
			for i in PAGE_ROW_COUNTS[PAGE_SYSTEM]:
				if _system_row_rect(i).has_point(pos):
					return i
		PAGE_AUDIO:
			for i in PAGE_ROW_COUNTS[PAGE_AUDIO]:
				if _audio_row_rect(i).has_point(pos):
					return i
	return -1


# --- Drawing ---

func _draw() -> void:
	if not _open or is_archive_open():
		return

	UI.blueprint_bg(self, Rect2(Vector2.ZERO, VIEW_SIZE), Vector2(floorf(float(_animation_tick) * 0.25), 0.0))

	# Draw sliding page content BEFORE chassis_frame so the side metallic rails cleanly mask sliding edges.
	if _transition_kind == TransitionKind.SLIDE:
		var t := clampf(float(_transition_tick) / float(TRANSITION_TICKS), 0.0, 1.0)
		var ease_t := 1.0 - pow(1.0 - t, 2.0)
		var shift := roundf(ease_t * 226.0)
		_draw_page_content(_page, -float(_transition_direction) * shift)
		_draw_page_content(_transition_target_page, float(_transition_direction) * (226.0 - shift))
	else:
		_draw_page_content(_page, 0.0)

	var active_tab_page := _transition_target_page if _transition_kind == TransitionKind.SLIDE else _page
	_draw_header_and_tabs(active_tab_page)
	_draw_bottom_bar(active_tab_page)

	var vis := _visible_pages()
	var vis_idx := vis.find(active_tab_page)
	if vis_idx < 0:
		vis_idx = 0
	var prev_page := vis[posmod(vis_idx - 1, vis.size())]
	var next_page := vis[posmod(vis_idx + 1, vis.size())]
	var prev_key := "LB" if InputPrompts.gamepad else "Q"
	var next_key := "RB" if InputPrompts.gamepad else "E"
	UI.chassis_frame(self, Rect2(Vector2.ZERO, VIEW_SIZE), PAGE_ZH[prev_page], PAGE_ZH[next_page], prev_key, next_key)

	if weapon_selector_open():
		_draw_weapon_selector_modal()
	elif armor_selector_open():
		_draw_armor_selector_modal()
	elif is_capturing_binding():
		_draw_binding_capture_modal()

	if _transition_kind == TransitionKind.OPEN or _transition_kind == TransitionKind.CLOSE:
		var fade := clampf(float(_transition_tick) / float(TRANSITION_TICKS), 0.0, 1.0)
		if _transition_kind == TransitionKind.OPEN:
			fade = 1.0 - fade
		draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), Color(0, 0, 0, fade))


func _draw_header_and_tabs(active_tab_page: int) -> void:
	# Top header bar (y = 4..15)
	draw_rect(Rect2(6, 4, 228, 11), UI.PANEL_DARK)
	draw_rect(Rect2(6, 15, 228, 1), UI.CYAN_DARK)
	var title := "系统设置" if title_context else "暂停菜单"
	UI.text_shadow(self, title, Vector2(10, 13), 9, UI.CYAN_BRIGHT)
	if not title_context:
		var set_badge := "方案 %s" % _active_loadout
		UI.text_shadow(self, set_badge, Vector2(54, 13), 8, UI.GOLD)
	var tag := "ZERO // REBIRTH"
	UI.text_shadow(self, tag, Vector2(230.0 - UI.width_of(tag, 7), 12), 7, UI.MUTED)

	# Top page tab strip (y = 16..28)
	var vis := _visible_pages()
	var unread := ArchiveCatalog.unread_count()
	for i in vis.size():
		var p: int = vis[i]
		var rect := _page_tab_rect(i, vis.size())
		var active := p == active_tab_page
		var hovered := _hover_target == "tab_%d" % p
		draw_rect(rect, UI.OUTLINE)
		if active:
			draw_rect(Rect2(rect.position.x + 1, rect.position.y + 1, rect.size.x - 2, rect.size.y - 2), UI.CYAN_BRIGHT)
			draw_rect(Rect2(rect.position.x + 1, rect.position.y + 1, rect.size.x - 2, 1), UI.GOLD)
			var lbl: String = PAGE_ZH[p]
			var lx := rect.position.x + roundf((rect.size.x - UI.width_of(lbl, 8)) * 0.5)
			UI.text(self, lbl, Vector2(lx, rect.position.y + 10), 8, UI.OUTLINE)
		else:
			var fill := UI.SELECTED if hovered else UI.PANEL_DARK
			var border := UI.CYAN_MID if hovered else UI.CYAN_DARK
			draw_rect(Rect2(rect.position.x + 1, rect.position.y + 1, rect.size.x - 2, rect.size.y - 2), fill)
			draw_rect(Rect2(rect.position.x + 1, rect.position.y + 1, rect.size.x - 2, 1), border)
			var lbl: String = PAGE_ZH[p]
			var lx := rect.position.x + roundf((rect.size.x - UI.width_of(lbl, 8)) * 0.5)
			UI.text_shadow(self, lbl, Vector2(lx, rect.position.y + 10), 8, UI.TEXT if hovered else UI.MUTED)
		if p == PAGE_SUPPLIES and unread > 0:
			draw_rect(Rect2(rect.end.x - 5, rect.position.y + 3, 2, 2), UI.GOLD)


func _draw_page_content(page_idx: int, x_offset: float) -> void:
	draw_set_transform(Vector2(x_offset, 0.0))
	match page_idx:
		PAGE_EQUIP:
			_draw_page_equip()
		PAGE_SUPPLIES:
			_draw_page_supplies()
		PAGE_CONTROL:
			_draw_page_control()
		PAGE_SYSTEM:
			_draw_page_system()
		PAGE_AUDIO:
			_draw_page_audio()
	draw_set_transform(Vector2.ZERO)


func _draw_page_equip() -> void:
	var hp := _read_player_hp()
	var max_hp := FeelTuning.MAX_HP
	var tank := _read_tank_energy()
	var crystals := _read_crystals()

	# Top Status Bar (Rect2(10, 30, 220, 31))
	UI.cyber_panel(self, Rect2(10, 30, 220, 31), false)
	RmzMenuArt.draw_zero_portrait(self, Vector2(13, 32), Vector2(26, 26))

	# Middle HP & P-Tank bars (x = 43..136)
	var hp_col := UI.GREEN_HP if hp > max_hp / 3 else UI.CRIMSON
	UI.text_shadow(self, "HP", Vector2(43, 41), 7, UI.CYAN_BRIGHT)
	UI.meter_bar(self, Rect2(57, 35, 52, 6), hp, max_hp, hp_col, UI.PANEL_DARK, 8)
	UI.text_shadow(self, "%02d/%02d" % [hp, max_hp], Vector2(112, 41), 7, hp_col, 27)

	UI.text_shadow(self, "P罐", Vector2(43, 54), 7, UI.CYAN_BRIGHT)
	UI.meter_bar(self, Rect2(57, 48, 52, 6), tank, 32, UI.GREEN_HP if tank >= 32 else UI.CYAN_BRIGHT, UI.PANEL_DARK, 8)
	UI.text_shadow(self, "%02d/32" % tank, Vector2(112, 54), 7, UI.GOLD if tank >= 32 else UI.TEXT, 27)

	# Right E-Crystal & Active Loadout Summary Box (Rect2(141, 33, 86, 25))
	var info_box := Rect2(141, 33, 86, 25)
	draw_rect(info_box, UI.PANEL_DARK)
	draw_rect(info_box, UI.CYAN_DARK, false, 1.0)
	UI.text_shadow(self, "E水晶", Vector2(144, 43), 7, UI.MUTED)
	var crys_str := "%04d" % crystals
	UI.text_shadow(self, crys_str, Vector2(224.0 - UI.width_of(crys_str, 7), 43), 7, UI.GOLD)

	var a_str := "A:%s/%s" % [_short_weapon(_weapon_for("A", "main")), _short_weapon(_weapon_for("A", "sub"))]
	var b_str := "B:%s/%s" % [_short_weapon(_weapon_for("B", "main")), _short_weapon(_weapon_for("B", "sub"))]
	var a_active := _active_loadout == "A"
	if a_active:
		draw_rect(Rect2(143, 47, 40, 10), UI.SELECTED)
	else:
		draw_rect(Rect2(185, 47, 40, 10), UI.SELECTED)
	UI.text_shadow(self, a_str, Vector2(144, 55), 7, UI.GOLD if a_active else UI.MUTED, 39)
	UI.text_shadow(self, b_str, Vector2(224.0 - UI.width_of(b_str, 7), 55), 7, UI.GOLD if not a_active else UI.MUTED, 39)

	# Authentic subtle RMZ3 PCB circuit traces (drawn BEFORE the 7 slot panels)
	var sel := _rows[PAGE_EQUIP]
	RmzMenuArt.draw_circuit_link(self, Vector2(108, 72), Vector2(132, 72), true, sel == 0 or sel == 4)
	RmzMenuArt.draw_circuit_link(self, Vector2(108, 92), Vector2(132, 92), true, sel == 1 or sel == 5)
	RmzMenuArt.draw_circuit_link(self, Vector2(108, 112), Vector2(132, 112), true, sel == 2 or sel == 6)

	RmzMenuArt.draw_circuit_link(self, Vector2(59, 81), Vector2(59, 84), false, sel == 0 or sel == 1)
	RmzMenuArt.draw_circuit_link(self, Vector2(59, 101), Vector2(59, 104), false, sel == 1 or sel == 2)
	RmzMenuArt.draw_circuit_link(self, Vector2(181, 81), Vector2(181, 84), false, sel == 4 or sel == 5)
	RmzMenuArt.draw_circuit_link(self, Vector2(181, 101), Vector2(181, 104), false, sel == 5 or sel == 6)

	RmzMenuArt.draw_circuit_link(self, Vector2(58, 121), Vector2(76, 130), false, sel == 2 or sel == 3)
	RmzMenuArt.draw_circuit_link(self, Vector2(182, 121), Vector2(164, 130), false, sel == 6 or sel == 3)

	# 7 Connected 2-Column Slots (0..6)
	for row_idx in PAGE_ROW_COUNTS[PAGE_EQUIP]:
		var rect := _equip_row_rect(row_idx)
		var selected := row_idx == sel
		_draw_row_bg(rect, selected)
		if row_idx == 0 or row_idx == 1:
			var slot := "main" if row_idx == 0 else "sub"
			var weapon := _weapon_for(_active_loadout, slot)
			RmzMenuArt.draw_weapon_icon(self, weapon, Vector2(12, rect.position.y + 1.0), false)
			var action_key := _trim_to_width(InputPrompts.label([&"main_attack" if row_idx == 0 else &"sub_attack"]), 28.0, 7)
			var cap_w := _keycap_width(action_key, 7)
			UI.keycap(self, action_key, Vector2(104.0 - cap_w, rect.position.y + 3.0), 7, selected)
			var lbl_max := maxf(24.0, 104.0 - cap_w - 33.0)
			UI.text_shadow(self, _weapon_label(weapon), Vector2(31, rect.position.y + 12.0), 8, UI.GOLD if selected else UI.CYAN_BRIGHT, lbl_max)
		elif row_idx == 2:
			var badge_col := UI.GOLD if _active_loadout == "A" else UI.CYAN_BRIGHT
			draw_rect(Rect2(13, rect.position.y + 3.0, 14, 11), UI.OUTLINE)
			draw_rect(Rect2(14, rect.position.y + 4.0, 12, 9), UI.CYAN_DARK if selected else UI.PANEL_DARK)
			draw_rect(Rect2(14, rect.position.y + 4.0, 12, 1), badge_col)
			var lx := 14.0 + roundf((12.0 - UI.width_of(_active_loadout, 7)) * 0.5)
			UI.text_shadow(self, _active_loadout, Vector2(lx, rect.position.y + 11.0), 7, badge_col)
			var pill_lbl := "切换" if selected else "A/B"
			var pill_w := UI.width_of(pill_lbl, 7)
			UI.text_shadow(self, pill_lbl, Vector2(103.0 - pill_w, rect.position.y + 11.0), 7, UI.GREEN_HP if selected else UI.MUTED)
			UI.text_shadow(self, "方案 %s" % _active_loadout, Vector2(31, rect.position.y + 12.0), 8, UI.GOLD if selected else badge_col, 48)
		elif row_idx == 3:
			var resume_lbl := "继续游戏"
			var rx := rect.position.x + roundf((rect.size.x - UI.width_of(resume_lbl, 8)) * 0.5)
			UI.text_shadow(self, resume_lbl, Vector2(rx, rect.position.y + 10.0), 8, UI.GREEN_HP if selected else UI.MUTED)
		else:
			var armor_slot: String = ARMOR_SLOTS[row_idx - 4]
			var chip_id := _armor_chip_for(armor_slot)
			var info := ArmorCatalog.chip_info(armor_slot, chip_id)
			var short_badge := String(ArmorCatalog.SLOT_SHORT.get(armor_slot, ""))
			var chip_name := String(info.get("name", ""))
			RmzMenuArt.draw_chip_icon(self, armor_slot, chip_id, Vector2(134, rect.position.y + 1.0))
			draw_rect(Rect2(152, rect.position.y + 3.0, 13, 11), UI.OUTLINE)
			draw_rect(Rect2(153, rect.position.y + 4.0, 11, 9), UI.CYAN_DARK if selected else UI.PANEL_DARK)
			draw_rect(Rect2(153, rect.position.y + 4.0, 11, 1), UI.CYAN_BRIGHT if selected else UI.CYAN_MID)
			var bx := 153.0 + roundf((11.0 - UI.width_of(short_badge, 7)) * 0.5)
			UI.text_shadow(self, short_badge, Vector2(bx, rect.position.y + 11.0), 7, UI.GOLD if selected else UI.CYAN_BRIGHT)
			var name_col := UI.GOLD if selected else (UI.CYAN_BRIGHT if chip_id != "none" else UI.TEXT)
			UI.text_shadow(self, chip_name, Vector2(168, rect.position.y + 12.0), 8, name_col, 58)

	RmzMenuArt.draw_bracket_cursor(self, _equip_row_rect(sel), _animation_tick, true)


func _draw_page_supplies() -> void:
	var hp := _read_player_hp()
	var max_hp := FeelTuning.MAX_HP
	var tank := _read_tank_energy()
	var healable := mini(tank, max_hp - hp)
	var session := get_node_or_null("/root/SessionService")
	var can_save := session != null and is_instance_valid(session.stage)
	var total_docs := ArchiveCatalog.total_count()
	var unread_docs := ArchiveCatalog.unread_count()

	# Top Visual P-Tank & HP Panel (y = 31..73)
	UI.cyber_panel(self, Rect2(10, 31, 220, 42), false)
	RmzMenuArt.draw_subtank_icon(self, Vector2(16, 44), tank, 32)
	UI.text_shadow(self, "P 罐 (储能罐)", Vector2(36, 44), 8, UI.CYAN_BRIGHT)
	UI.text_shadow(self, "%d / 32" % tank, Vector2(36, 54), 8, UI.GOLD if tank >= 32 else UI.TEXT)
	UI.meter_bar(self, Rect2(36, 58, 78, 8), tank, 32, UI.GREEN_HP if tank >= 32 else UI.CYAN_BRIGHT, UI.PANEL_DARK, 8)

	draw_line(Vector2(118, 36), Vector2(118, 68), UI.CYAN_DARK, 1.0)

	UI.text_shadow(self, "Zero 生命值", Vector2(124, 44), 8, UI.CYAN_BRIGHT)
	UI.text_shadow(self, "%d / %d" % [hp, max_hp], Vector2(124, 54), 8, UI.TEXT)
	if healable > 0:
		var preview := "+%d" % healable
		UI.text_shadow(self, preview, Vector2(222.0 - UI.width_of(preview, 8), 54), 8, UI.GREEN_HP)
	var hp_col := UI.GREEN_HP if hp > max_hp / 3 else UI.CRIMSON
	if _heal_flash_ticks > 0 and (_heal_flash_ticks / 2) % 2 == 0:
		hp_col = Color.WHITE
	UI.meter_bar(self, Rect2(124, 58, 98, 8), hp, max_hp, hp_col, UI.PANEL_DARK, 8)

	# 3 Interactive Rows (y = 77..129)
	var sel := _rows[PAGE_SUPPLIES]
	for i in PAGE_ROW_COUNTS[PAGE_SUPPLIES]:
		var rect := _supplies_row_rect(i)
		var selected := i == sel
		_draw_row_bg(rect, selected)
		if selected:
			RmzMenuArt.draw_bracket_cursor(self, rect.grow(-1.0), _animation_tick, true)
		var badge := ""
		var badge_col := UI.MUTED
		match i:
			0:
				UI.text_shadow(self, "使用 P 罐恢复生命", Vector2(18, rect.position.y + 11), 9, UI.GOLD if selected else UI.MUTED)
				if healable > 0:
					badge = "可回复 +%d" % healable
					badge_col = UI.GREEN_HP
				elif hp >= max_hp:
					badge = "生命已满"
				else:
					badge = "储量不足"
			1:
				UI.text_shadow(self, "保存当前检查点", Vector2(18, rect.position.y + 11), 9, UI.GOLD if selected else UI.MUTED)
				if can_save:
					badge = "自动/手动"
					badge_col = UI.CYAN_BRIGHT
				else:
					badge = "分区重试"
			2:
				RmzMenuArt.draw_disk_icon(self, Vector2(17, rect.position.y + 1), unread_docs == 0, selected)
				UI.text_shadow(self, "阅读资料档案", Vector2(35, rect.position.y + 11), 9, UI.GOLD if selected else UI.MUTED)
				if unread_docs > 0:
					badge = "%d 未读" % unread_docs
					badge_col = UI.GOLD
				else:
					badge = "%d 份材料" % total_docs
					badge_col = UI.CYAN_BRIGHT
		UI.text_shadow(self, badge, Vector2(222.0 - UI.width_of(badge, 8), rect.position.y + 11), 8, badge_col)


func _draw_page_control() -> void:
	_sync_control_scroll()
	var sel := _rows[PAGE_CONTROL]
	var total: int = PAGE_ROW_COUNTS[PAGE_CONTROL]

	# Sub-header (y = 31..42)
	UI.text_shadow(self, "按键设置 · 确认改键（冲突自动互换）", Vector2(10, 40), 8, UI.CYAN_BRIGHT, 184)
	var counter := "%d / %d" % [sel + 1, total]
	UI.text_shadow(self, counter, Vector2(228.0 - UI.width_of(counter, 8), 40), 8, UI.GOLD)

	# Scrollable 5-row panel + scrollbar (y = 44..126)
	UI.cyber_panel(self, Rect2(10, 44, 210, 82), false)
	var visible_count := mini(CONTROL_VISIBLE_ROWS, maxi(0, total - _control_scroll))
	for slot in visible_count:
		var idx := _control_scroll + slot
		var rect := _control_slot_rect(slot)
		var selected := idx == sel
		if selected:
			draw_rect(rect, UI.SELECTED)
			draw_rect(Rect2(rect.position.x + 1, rect.position.y + 1, rect.size.x - 2, 1), UI.CYAN_BRIGHT)
			RmzMenuArt.draw_bracket_cursor(self, rect.grow(-1.0), _animation_tick, true)
		elif slot % 2 == 1:
			draw_rect(rect, Color(0.016, 0.094, 0.188, 0.45))

		if idx < CONTROL_ACTIONS.size():
			UI.text_shadow(self, CONTROL_ZH[idx], Vector2(23, rect.position.y + 10), 8, UI.GOLD if selected else UI.MUTED, 94)
			var raw_key := _binding_text(CONTROL_ACTIONS[idx])
			var disp_key := _trim_to_width(raw_key, 76.0, 8)
			var cap_w := _keycap_width(disp_key, 8)
			UI.keycap(self, disp_key, Vector2(206.0 - cap_w, rect.position.y + 1), 8, selected)
		else:
			UI.text_shadow(self, "恢复默认按键", Vector2(23, rect.position.y + 10), 8, UI.GOLD if selected else UI.TEXT)
			var reset_tag := "重置全部"
			UI.text_shadow(self, reset_tag, Vector2(206.0 - UI.width_of(reset_tag, 8), rect.position.y + 10), 8, UI.GOLD if selected else UI.CYAN_MID)

	UI.scrollbar(self, Rect2(223, 46, 4, 78), sel, CONTROL_VISIBLE_ROWS, total)


func _draw_page_system() -> void:
	var sel := _rows[PAGE_SYSTEM]
	var fullscreen := _is_fullscreen()
	var assist := _store_has_property(&"assist_jump") and bool(_settings_store.get("assist_jump"))

	var labels := [
		"显示模式",
		"返回" if title_context else "检查点重试",
		"退出游戏" if title_context else "返回" + leave_name,
		"跳跃宽限",
		"关闭菜单",
	]

	for i in PAGE_ROW_COUNTS[PAGE_SYSTEM]:
		var rect := _system_row_rect(i)
		var selected := i == sel
		var confirming := (i == 1 and _confirm_action == "retry") or (i == 2 and _confirm_action in ["quit", "title"])
		_draw_row_bg(rect, selected, confirming)
		if selected:
			RmzMenuArt.draw_bracket_cursor(self, rect.grow(-1.0), _animation_tick, true)
		UI.text_shadow(self, labels[i], Vector2(18, rect.position.y + 11), 9, UI.GOLD if selected else UI.MUTED)

		var badge := ""
		var badge_col := UI.CYAN_BRIGHT
		var is_toggle := false
		match i:
			0:
				badge = "全屏" if fullscreen else "窗口"
				badge_col = UI.GOLD if selected else UI.CYAN_BRIGHT
				is_toggle = true
			1:
				if confirming:
					badge = "再次确认重试?"
					badge_col = UI.GOLD
				else:
					badge = "回到标题" if title_context else "从检查点重启"
					badge_col = UI.MUTED
			2:
				if confirming:
					badge = "再次确认执行?"
					badge_col = UI.GOLD
				else:
					badge = "安全退出" if title_context else leave_hint
					badge_col = UI.MUTED
			3:
				badge = "增强" if assist else "经典"
				badge_col = UI.GOLD if selected else UI.CYAN_BRIGHT
				is_toggle = true
			4:
				badge = "返回标题" if title_context else "继续游戏"
				badge_col = UI.GREEN_HP if selected else UI.MUTED

		if confirming:
			var bw := ceili(UI.width_of(badge, 8)) + 8
			var pill := Rect2(222.0 - float(bw), rect.position.y + 2.0, float(bw), 12.0)
			draw_rect(pill, Color("5a1420"))
			draw_rect(pill, UI.CRIMSON, false, 1.0)
			UI.text_shadow(self, badge, Vector2(pill.position.x + 4.0, rect.position.y + 11), 8, UI.GOLD)
		elif is_toggle:
			var tw := UI.width_of(badge, 8)
			var right_arrow_x := 218.0
			var text_x := right_arrow_x - 6.0 - tw
			var left_arrow_x := text_x - 6.0
			var arrow_col := UI.GOLD if selected else UI.CYAN_MID
			var cy := rect.position.y + 8.0
			UI.draw_mini_arrow(self, Vector2(left_arrow_x, cy), -1, arrow_col)
			UI.text_shadow(self, badge, Vector2(text_x, rect.position.y + 11), 8, badge_col)
			UI.draw_mini_arrow(self, Vector2(right_arrow_x, cy), 1, arrow_col)
		else:
			UI.text_shadow(self, badge, Vector2(222.0 - UI.width_of(badge, 8), rect.position.y + 11), 8, badge_col)


func _draw_page_audio() -> void:
	var sel := _rows[PAGE_AUDIO]
	for i in PAGE_ROW_COUNTS[PAGE_AUDIO]:
		var rect := _audio_row_rect(i)
		var selected := i == sel
		var bus: String = AUDIO_BUSES[i]
		var vol := _volume_for(bus)
		var muted := is_zero_approx(vol)

		UI.cyber_panel(self, rect, selected)
		if selected:
			RmzMenuArt.draw_bracket_cursor(self, rect.grow(-1.0), _animation_tick, true)

		UI.text_shadow(self, AUDIO_ZH[i], Vector2(18, rect.position.y + 11), 9, UI.GOLD if selected else UI.MUTED)
		var val_text := "[静音]" if muted else "%d%%" % roundi(vol * 100.0)
		var val_col := UI.CRIMSON if muted else (UI.GOLD if selected else UI.CYAN_BRIGHT)
		UI.text_shadow(self, val_text, Vector2(218.0 - UI.width_of(val_text, 8), rect.position.y + 11), 8, val_col)

		var slider := _audio_slider_rect(i)
		var fill_col := UI.CRIMSON if muted else (UI.CYAN_BRIGHT if selected else UI.CYAN_MID)
		UI.meter_bar(self, slider, vol, 1.0, fill_col, UI.PANEL_DARK, 20)


func _draw_bottom_bar(active_tab_page: int) -> void:
	var confirm := InputPrompts.label([&"jump", &"ui_accept"], CLAIMED_BEFORE_CONFIRM)
	var cancel := InputPrompts.label([&"ui_cancel"])
	var hint_options: Array[String] = []
	var hint_col := UI.MUTED
	var hint_size := 8
	var hint_y := 143.0
	match active_tab_page:
		PAGE_EQUIP:
			hint_y = 145.0
			var sel := _rows[PAGE_EQUIP]
			if sel in [4, 5, 6]:
				var armor_slot: String = ARMOR_SLOTS[sel - 4]
				var chip_id := _armor_chip_for(armor_slot)
				var info := ArmorCatalog.chip_info(armor_slot, chip_id)
				var slot_prefix := "头部" if armor_slot == "head" else ("胸部" if armor_slot == "body" else "脚部")
				var desc := String(info.get("desc", ""))
				var full_desc := "%s: %s" % [slot_prefix, desc]
				if UI.width_of(full_desc, 8) > 220.0:
					hint_size = 7
				hint_options = [full_desc, desc]
				hint_col = UI.CYAN_BRIGHT
			else:
				hint_options = [
					"方向键选择  %s 确认/配置  %s 返回" % [confirm, cancel],
					"方向键选择  %s 确认  %s 返回" % [confirm, cancel],
					"%s 确认  %s 返回" % [confirm, cancel],
				]
		PAGE_SUPPLIES:
			hint_options = [
				"满血拾取溢流存入 P 罐  %s 确认  %s 返回" % [confirm, cancel],
				"%s 确认  %s 返回" % [confirm, cancel],
			]
		PAGE_CONTROL:
			hint_options = [
				"↑/↓ 选择  %s 改键（冲突互换）  %s 返回" % [confirm, cancel],
				"%s 改键  %s 返回" % [confirm, cancel],
			]
		PAGE_SYSTEM:
			if _rows[PAGE_SYSTEM] == 3:
				hint_options = [
					"增强：3 帧离台宽限 + 4 帧起跳缓存",
					"增强起跳宽限与落地缓存",
				]
			else:
				hint_options = [
					"←/→ 切换选项  %s 确认  %s 返回" % [confirm, cancel],
					"%s 确认  %s 返回" % [confirm, cancel],
				]
		PAGE_AUDIO:
			hint_options = [
				"←/→ 调节 5%%  %s 静音/恢复  %s 返回" % [confirm, cancel],
				"←/→ 调节  %s 静音  %s 返回" % [confirm, cancel],
			]
	var hint := UI.fit(hint_options, 220.0, hint_size)
	var hx := 120.0 - roundf(UI.width_of(hint, hint_size) * 0.5)
	UI.text_shadow(self, hint, Vector2(maxf(10.0, hx), hint_y), hint_size, hint_col, 220)

	if not _status_text.is_empty():
		var toast := Rect2(10, 128, 220, 16)
		draw_rect(toast, UI.OUTLINE)
		draw_rect(Rect2(toast.position.x + 1, toast.position.y + 1, toast.size.x - 2, toast.size.y - 2), UI.PANEL_DARK)
		draw_rect(Rect2(toast.position.x + 1, toast.position.y + 1, toast.size.x - 2, 1), UI.GOLD)
		draw_rect(Rect2(toast.position.x + 1, toast.end.y - 2, toast.size.x - 2, 1), UI.CYAN_MID)
		var tw := UI.width_of(_status_text, 8)
		var tx := clampf(120.0 - roundf(tw * 0.5), 16.0, 224.0)
		UI.text_shadow(self, _status_text, Vector2(tx, 139), 8, UI.GOLD, 208)


func _draw_weapon_selector_modal() -> void:
	var expand_t := clampf(float(_selector_expand_tick) / float(SELECTOR_EXPAND_TICKS), 0.0, 1.0)
	var cur_h := roundf(lerpf(18.0, WEAPON_MODAL_RECT.size.y, expand_t))
	var center_y := WEAPON_MODAL_RECT.position.y + WEAPON_MODAL_RECT.size.y * 0.5
	var anim_rect := Rect2(WEAPON_MODAL_RECT.position.x, roundf(center_y - cur_h * 0.5), WEAPON_MODAL_RECT.size.x, cur_h)

	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), Color(0, 0, 0, 0.20 + 0.56 * expand_t))
	var header := "选择主武器" if _selector_slot == "main" else "选择副武器"
	UI.cyber_panel(self, anim_rect, true, header)

	if cur_h < 62.0:
		return

	var current_slot_weapon := _weapon_for(_active_loadout, _selector_slot)
	var other_slot := "sub" if _selector_slot == "main" else "main"
	var other_slot_weapon := _weapon_for(_active_loadout, other_slot)

	for idx in SELECTOR_WEAPONS.size():
		var weapon: String = SELECTOR_WEAPONS[idx]
		var card := _weapon_card_rect(idx)
		var locked := weapon not in UNLOCKED_WEAPONS
		var selected := (not locked) and weapon == _selector_weapon

		draw_rect(card, UI.OUTLINE)
		var fill := UI.SELECTED if selected else UI.PANEL_DARK
		var border := UI.CYAN_BRIGHT if selected else (UI.METAL_DARK if locked else UI.CYAN_DARK)
		draw_rect(Rect2(card.position.x + 1, card.position.y + 1, card.size.x - 2, card.size.y - 2), fill)
		draw_rect(Rect2(card.position.x + 1, card.position.y + 1, card.size.x - 2, 1), border)

		RmzMenuArt.draw_weapon_icon(self, weapon, Vector2(card.position.x + 14, card.position.y + 5), locked)

		var name_lbl := _weapon_label(weapon)
		var nx := card.position.x + roundf((card.size.x - UI.width_of(name_lbl, 8)) * 0.5)
		var name_col := UI.GOLD if selected else (UI.METAL_SHADE if locked else UI.TEXT)
		UI.text_shadow(self, name_lbl, Vector2(nx, card.position.y + 31), 8, name_col)

		var sub_lbl := ""
		var sub_col := UI.MUTED
		if locked:
			sub_lbl = "未解锁"
			sub_col = UI.METAL_DARK
		elif weapon == current_slot_weapon:
			sub_lbl = "已装备"
			sub_col = UI.GREEN_HP
		elif weapon == other_slot_weapon:
			sub_lbl = "互换"
			sub_col = UI.CYAN_BRIGHT
		if not sub_lbl.is_empty():
			var sx := card.position.x + roundf((card.size.x - UI.width_of(sub_lbl, 7)) * 0.5)
			UI.text_shadow(self, sub_lbl, Vector2(sx, card.position.y + 41), 7, sub_col)

		if selected:
			RmzMenuArt.draw_bracket_cursor(self, card, _animation_tick, false)

	var confirm := InputPrompts.label([&"jump", &"ui_accept"], CLAIMED_BEFORE_CONFIRM)
	var cancel := InputPrompts.label([&"ui_cancel"])
	var modal_hint := "←/→ 切换  %s 确认  %s 取消" % [confirm, cancel]
	var mhx := 120.0 - roundf(UI.width_of(modal_hint, 8) * 0.5)
	UI.text_shadow(self, modal_hint, Vector2(maxf(20.0, mhx), 114), 8, UI.MUTED, 200)


func _draw_armor_selector_modal() -> void:
	var expand_t := clampf(float(_armor_selector_expand_tick) / float(SELECTOR_EXPAND_TICKS), 0.0, 1.0)
	var cur_h := roundf(lerpf(18.0, ARMOR_MODAL_RECT.size.y, expand_t))
	var center_y := ARMOR_MODAL_RECT.position.y + ARMOR_MODAL_RECT.size.y * 0.5
	var anim_rect := Rect2(ARMOR_MODAL_RECT.position.x, roundf(center_y - cur_h * 0.5), ARMOR_MODAL_RECT.size.x, cur_h)

	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), Color(0, 0, 0, 0.20 + 0.52 * expand_t))
	var header := "选择" + ArmorCatalog.slot_label(_armor_selector_slot)
	UI.cyber_panel(self, anim_rect, true, header)

	if cur_h < 68.0:
		return

	var chips := ArmorCatalog.chips_for_slot(_armor_selector_slot)
	var equipped_chip := _armor_chip_for(_armor_selector_slot)
	var selected_rect := Rect2()

	for idx in chips.size():
		var entry: Dictionary = chips[idx]
		var chip_id := String(entry.get("id", "none"))
		var card := _armor_card_rect(idx, chips.size())
		var selected := chip_id == _armor_selector_chip
		var is_equipped := chip_id == equipped_chip

		draw_rect(card, UI.OUTLINE)
		var fill := UI.SELECTED if selected else UI.PANEL_DARK
		var border := UI.CYAN_BRIGHT if selected else UI.CYAN_DARK
		draw_rect(Rect2(card.position.x + 1, card.position.y + 1, card.size.x - 2, card.size.y - 2), fill)
		draw_rect(Rect2(card.position.x + 1, card.position.y + 1, card.size.x - 2, 1), border)

		var icon_x := card.position.x + floorf((card.size.x - 16.0) * 0.5)
		RmzMenuArt.draw_chip_icon(self, _armor_selector_slot, chip_id, Vector2(icon_x, card.position.y + 4.0))

		if is_equipped:
			UI.text_shadow(self, "●", Vector2(card.end.x - 7.0, card.position.y + 8.0), 6, UI.GREEN_HP)

		var short_lbl := String(entry.get("short", ""))
		var sx := card.position.x + roundf((card.size.x - UI.width_of(short_lbl, 7)) * 0.5)
		UI.text_shadow(self, short_lbl, Vector2(sx, card.position.y + 30.0), 7, UI.GOLD if selected else UI.TEXT)

		if selected:
			selected_rect = card

	if selected_rect.size.x > 0.0:
		RmzMenuArt.draw_bracket_cursor(self, selected_rect, _animation_tick, true)

	# Effect detail box (Rect2(20, 88, 200, 26))
	var detail_rect := Rect2(20, 88, 200, 26)
	draw_rect(detail_rect, UI.OUTLINE)
	draw_rect(Rect2(21, 89, 198, 24), UI.PANEL_DARK)
	draw_rect(Rect2(21, 89, 198, 1), UI.CYAN_DARK)

	var focus_info := ArmorCatalog.chip_info(_armor_selector_slot, _armor_selector_chip)
	var chip_name := String(focus_info.get("name", ""))
	var chip_desc := String(focus_info.get("desc", ""))
	UI.text_shadow(self, chip_name, Vector2(24, 98), 9, UI.GOLD)
	if _armor_selector_chip == equipped_chip:
		var eq_lbl := "[当前装备]"
		UI.text_shadow(self, eq_lbl, Vector2(216.0 - UI.width_of(eq_lbl, 7), 98), 7, UI.GREEN_HP)
	UI.text_shadow(self, chip_desc, Vector2(24, 110), 8, UI.CYAN_BRIGHT, 192)

	var confirm := InputPrompts.label([&"jump", &"ui_accept"], CLAIMED_BEFORE_CONFIRM)
	var cancel := InputPrompts.label([&"ui_cancel"])
	var modal_hint := "←/→ 切换  %s 装备  %s 取消" % [confirm, cancel]
	var mhx := 120.0 - roundf(UI.width_of(modal_hint, 8) * 0.5)
	UI.text_shadow(self, modal_hint, Vector2(maxf(20.0, mhx), 124), 8, UI.MUTED, 200)


func _draw_binding_capture_modal() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), Color(0, 0, 0, 0.76))
	UI.cyber_panel(self, CAPTURE_MODAL_RECT, true, "修改按键")

	var target_lbl := "目标：%s" % _control_label(_capture_action)
	UI.text_shadow(self, target_lbl, Vector2(28, 66), 9, UI.TEXT, 118)
	var cur_key := _trim_to_width(_binding_text(_capture_action), 62.0, 8)
	var cap_w := _keycap_width(cur_key, 8)
	UI.keycap(self, cur_key, Vector2(212.0 - cap_w, 56), 8, false)

	var pulse_col := UI.GOLD if (_animation_tick / 15) % 2 == 0 else UI.CYAN_BRIGHT
	var prompt := "请按下新的键盘按键"
	var px := 120.0 - roundf(UI.width_of(prompt, 10) * 0.5)
	UI.text_shadow(self, prompt, Vector2(px, 88), 10, pulse_col)

	var cancel := InputPrompts.label([&"ui_cancel"])
	var hint := "冲突按键将自动互换  %s 取消" % cancel
	var hx := 120.0 - roundf(UI.width_of(hint, 8) * 0.5)
	UI.text_shadow(self, hint, Vector2(maxf(22.0, hx), 108), 8, UI.MUTED, 196)


func _draw_row_bg(rect: Rect2, selected: bool, danger := false) -> void:
	draw_rect(rect, UI.OUTLINE)
	var fill := Color("3b1220") if danger else (UI.SELECTED if selected else UI.PANEL_DARK)
	var top_edge := UI.CRIMSON if danger else (UI.CYAN_BRIGHT if selected else UI.CYAN_DARK)
	draw_rect(Rect2(rect.position.x + 1, rect.position.y + 1, rect.size.x - 2, rect.size.y - 2), fill)
	draw_rect(Rect2(rect.position.x + 1, rect.position.y + 1, rect.size.x - 2, 1), top_edge)


func _keycap_width(label: String, font_size: int) -> float:
	return float(maxi(ceili(UI.width_of(label, font_size)) + 8, font_size + 4))


func _trim_to_width(value: String, max_width: float, font_size: int) -> String:
	if UI.width_of(value, font_size) <= max_width:
		return value
	var trimmed := value
	while trimmed.length() > 1 and UI.width_of(trimmed + "…", font_size) > max_width:
		trimmed = trimmed.left(trimmed.length() - 1)
	return trimmed + "…"


func _weapon_label(weapon: String) -> String:
	match weapon.to_lower():
		"saber":
			return "Z 光剑"
		"buster":
			return "爆破枪"
		"rod":
			return "拐杖"
		"shield":
			return "护盾"
		_:
			return "Z 光剑"


func _short_weapon(weapon: String) -> String:
	match weapon.to_lower():
		"saber":
			return "剑"
		"buster":
			return "枪"
		"rod":
			return "杖"
		"shield":
			return "盾"
		_:
			return "剑"


func _process(_delta: float) -> void:
	# Resume outside the physics step: Godot issue #122378 affects moving bodies
	# when SceneTree is unpaused from physics/deferred callbacks.
	if _close_signal_pending:
		_close_signal_pending = false
		close_requested.emit()
