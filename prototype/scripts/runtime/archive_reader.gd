class_name ArchiveReader
extends Control

signal closed

const UI := preload("res://scripts/ui_style.gd")
const RmzMenuArt := preload("res://scripts/runtime/rmz_menu_art.gd")
const ArchiveCatalog := preload("res://scripts/runtime/archive_data.gd")

const VIEW_SIZE := Vector2(240, 160)
const VISIBLE_ROWS := 5
const ROW_STRIDE := 17.0

const LIST_PANE_RECT := Rect2(10, 32, 110, 94)
const PREVIEW_PANE_RECT := Rect2(124, 32, 106, 94)
const SCROLLBAR_TRACK := Rect2(113, 36, 4, 86)
const READ_PANE_RECT := Rect2(10, 26, 220, 106)

const PREVIEW_READ_RECT := Rect2(174, 111, 50, 13)
const READ_PREV_RECT := Rect2(14, 114, 52, 14)
const READ_BACK_RECT := Rect2(92, 114, 56, 14)
const READ_NEXT_RECT := Rect2(174, 114, 52, 14)
const LEFT_TAB_RECT := Rect2(0, 146, 72, 14)
const RIGHT_TAB_RECT := Rect2(168, 146, 72, 14)

const CLAIMED_BEFORE_CONFIRM := [
	KEY_Q, KEY_E, KEY_PAGEUP, KEY_PAGEDOWN, KEY_ESCAPE, &"ui_cancel",
	&"ui_up", &"ui_down", &"ui_left", &"ui_right",
	&"move_up", &"move_down", &"move_left", &"move_right",
]

var _open := false
var _reading := false
var _category_index := 0
var _selected_rows: Array[int] = []
var _scroll_offsets: Array[int] = []
var _page_index := 0
var _tick := 0
var _stick_state := Vector2i.ZERO
var _last_mouse_pos := Vector2(-1, -1)
var _hover_target := ""

var _ui_audio: AudioStreamPlayer
var _tone_cache: Dictionary = {}
var _prompt_connected := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size = VIEW_SIZE
	if size == Vector2.ZERO:
		size = VIEW_SIZE
	clip_contents = true

	_ensure_state_arrays()

	_ui_audio = AudioStreamPlayer.new()
	_ui_audio.process_mode = Node.PROCESS_MODE_ALWAYS
	_ui_audio.bus = &"SFX"
	add_child(_ui_audio)

	var prompt_service := get_node_or_null("/root/PromptService")
	if prompt_service != null and prompt_service.has_signal("changed"):
		prompt_service.changed.connect(queue_redraw)
		_prompt_connected = true

	visible = _open
	set_process_input(true)
	queue_redraw()


func _exit_tree() -> void:
	if is_instance_valid(_ui_audio):
		_ui_audio.stop()
	if _prompt_connected:
		var prompt_service := get_node_or_null("/root/PromptService")
		if prompt_service != null and prompt_service.has_signal("changed") and prompt_service.changed.is_connected(queue_redraw):
			prompt_service.changed.disconnect(queue_redraw)
		_prompt_connected = false


func open_reader(initial_category := 0) -> void:
	_ensure_state_arrays()
	var cats := ArchiveCatalog.categories()
	_category_index = clampi(initial_category, 0, maxi(0, cats.size() - 1))
	_reading = false
	_page_index = 0
	_stick_state = Vector2i.ZERO
	_hover_target = ""
	_last_mouse_pos = Vector2(-1, -1)
	_clamp_selection(_category_index)
	_open = true
	visible = true
	if is_inside_tree():
		grab_focus()
	_play_ui_sound("confirm")
	queue_redraw()


func close_reader() -> void:
	if not _open:
		return
	_open = false
	_reading = false
	_page_index = 0
	_hover_target = ""
	visible = false
	if is_inside_tree():
		release_focus()
	_play_ui_sound("cancel")
	queue_redraw()
	closed.emit()


func is_reader_open() -> bool:
	return _open


func is_reading_entry() -> bool:
	return _open and _reading


func current_category_index() -> int:
	return _category_index


func current_entry_id() -> String:
	var entry := _current_entry()
	return str(entry.get("id", ""))


func current_page_index() -> int:
	return _page_index


func current_page_count() -> int:
	var entry := _current_entry()
	if entry.is_empty():
		return 0
	var pages: Array = entry.get("pages", [])
	return pages.size()


func _physics_process(_delta: float) -> void:
	if not _open:
		return
	_tick = (_tick + 1) % 1440
	queue_redraw()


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
		if value == 0 or not _open:
			return
		var command := InputEventAction.new()
		command.pressed = true
		command.action = (&"move_left" if value < 0 else &"move_right") if axis_index == 0 else (&"move_up" if value < 0 else &"move_down")
		_input(command)
		return

	if not _open:
		return

	if event is InputEventMouseMotion:
		_handle_mouse_motion(event as InputEventMouseMotion)
		return

	if event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
		return

	if not event.is_pressed():
		return
	if event is InputEventKey and event.echo and not _is_navigation_event(event):
		return

	if _reading:
		_handle_reading_input(event)
	else:
		_handle_list_input(event)


func _handle_list_input(event: InputEvent) -> void:
	if _is_cancel_event(event):
		close_reader()
		_consume_input()
		return
	if _is_page_left_event(event) or _is_left_event(event):
		_shift_category(-1)
		_consume_input()
		return
	if _is_page_right_event(event) or _is_right_event(event):
		_shift_category(1)
		_consume_input()
		return
	if _is_up_event(event):
		_move_row(-1)
		_consume_input()
		return
	if _is_down_event(event):
		_move_row(1)
		_consume_input()
		return
	if _is_confirm_event(event):
		_enter_reading()
		_consume_input()


func _handle_reading_input(event: InputEvent) -> void:
	if _is_cancel_event(event):
		_exit_reading()
		_consume_input()
		return
	if _is_page_left_event(event) or _is_left_event(event) or _is_up_event(event):
		_turn_page(-1)
		_consume_input()
		return
	if _is_page_right_event(event) or _is_right_event(event) or _is_down_event(event):
		_turn_page(1)
		_consume_input()
		return
	if _is_confirm_event(event):
		if _page_index + 1 < current_page_count():
			_turn_page(1)
		else:
			_exit_reading()
		_consume_input()


func _handle_mouse_motion(event: InputEventMouseMotion) -> void:
	var local_event := make_input_local(event) as InputEventMouseMotion
	if local_event == null:
		return
	var pos := local_event.position
	if pos == _last_mouse_pos:
		return
	_last_mouse_pos = pos

	var new_hover := ""
	if _reading:
		var can_prev := _page_index > 0
		var can_next := _page_index + 1 < current_page_count()
		if can_prev and (READ_PREV_RECT.has_point(pos) or LEFT_TAB_RECT.has_point(pos)):
			new_hover = "read_prev"
		elif can_next and (READ_NEXT_RECT.has_point(pos) or RIGHT_TAB_RECT.has_point(pos)):
			new_hover = "read_next"
		elif READ_BACK_RECT.has_point(pos):
			new_hover = "read_back"
	else:
		var cats := ArchiveCatalog.categories()
		for i in cats.size():
			if _tab_rect(i).has_point(pos):
				new_hover = "tab_%d" % i
				break
		if new_hover.is_empty():
			var entries := _current_entries()
			var scroll := _scroll_offsets[_category_index]
			var visible_count := mini(VISIBLE_ROWS, maxi(0, entries.size() - scroll))
			for slot in visible_count:
				if _row_rect(slot).has_point(pos):
					var row_idx := scroll + slot
					new_hover = "row_%d" % row_idx
					if _selected_rows[_category_index] != row_idx:
						_selected_rows[_category_index] = row_idx
						_play_ui_sound("cursor")
						queue_redraw()
					break
		if new_hover.is_empty() and PREVIEW_READ_RECT.has_point(pos):
			new_hover = "preview_read"
		elif new_hover.is_empty() and LEFT_TAB_RECT.has_point(pos):
			new_hover = "tab_prev"
		elif new_hover.is_empty() and RIGHT_TAB_RECT.has_point(pos):
			new_hover = "tab_next"

	if new_hover != _hover_target:
		_hover_target = new_hover
		queue_redraw()


func _handle_mouse_button(event: InputEventMouseButton) -> void:
	if not event.pressed:
		return
	var local_event := make_input_local(event) as InputEventMouseButton
	if local_event == null:
		return
	var pos := local_event.position

	match event.button_index:
		MOUSE_BUTTON_RIGHT:
			if _reading:
				_exit_reading()
			else:
				close_reader()
			_consume_input()
		MOUSE_BUTTON_WHEEL_UP:
			if _reading:
				_turn_page(-1)
			else:
				_move_row(-1)
			_consume_input()
		MOUSE_BUTTON_WHEEL_DOWN:
			if _reading:
				_turn_page(1)
			else:
				_move_row(1)
			_consume_input()
		MOUSE_BUTTON_LEFT:
			if _reading:
				_handle_reading_click(pos)
			else:
				_handle_list_click(pos)
			_consume_input()


func _handle_list_click(pos: Vector2) -> void:
	var cats := ArchiveCatalog.categories()
	for i in cats.size():
		if _tab_rect(i).has_point(pos):
			_set_category(i)
			return
	if LEFT_TAB_RECT.has_point(pos):
		_shift_category(-1)
		return
	if RIGHT_TAB_RECT.has_point(pos):
		_shift_category(1)
		return
	var entries := _current_entries()
	var scroll := _scroll_offsets[_category_index]
	var visible_count := mini(VISIBLE_ROWS, maxi(0, entries.size() - scroll))
	for slot in visible_count:
		if _row_rect(slot).has_point(pos):
			_selected_rows[_category_index] = scroll + slot
			_enter_reading()
			return
	if PREVIEW_PANE_RECT.has_point(pos) and not entries.is_empty():
		_enter_reading()


func _handle_reading_click(pos: Vector2) -> void:
	var can_prev := _page_index > 0
	var can_next := _page_index + 1 < current_page_count()
	if READ_PREV_RECT.has_point(pos) or (can_prev and LEFT_TAB_RECT.has_point(pos)):
		_turn_page(-1)
	elif READ_NEXT_RECT.has_point(pos) or (can_next and RIGHT_TAB_RECT.has_point(pos)):
		_turn_page(1)
	elif READ_BACK_RECT.has_point(pos):
		_exit_reading()


func _set_category(index: int) -> void:
	_ensure_state_arrays()
	var cats := ArchiveCatalog.categories()
	if cats.is_empty():
		return
	var next_index := posmod(index, cats.size())
	if next_index == _category_index:
		return
	_category_index = next_index
	_clamp_selection(_category_index)
	_play_ui_sound("slide")
	queue_redraw()


func _shift_category(delta: int) -> void:
	_set_category(_category_index + delta)


func _move_row(delta: int) -> void:
	_ensure_state_arrays()
	var entries := _current_entries()
	if entries.is_empty():
		return
	var next_row := posmod(_selected_rows[_category_index] + delta, entries.size())
	_selected_rows[_category_index] = next_row
	_sync_scroll(_category_index, entries.size())
	_play_ui_sound("cursor")
	queue_redraw()


func _enter_reading() -> void:
	var entry := _current_entry()
	if entry.is_empty():
		_play_ui_sound("denied")
		return
	var entry_id := str(entry.get("id", ""))
	ArchiveCatalog.mark_read(entry_id)
	_reading = true
	_page_index = 0
	_hover_target = ""
	_play_ui_sound("confirm")
	queue_redraw()


func _exit_reading() -> void:
	if not _reading:
		return
	_reading = false
	_page_index = 0
	_hover_target = ""
	_play_ui_sound("cancel")
	queue_redraw()


func _turn_page(delta: int) -> void:
	var total := current_page_count()
	if total <= 0:
		_play_ui_sound("denied")
		return
	var target := _page_index + delta
	if target < 0 or target >= total:
		_play_ui_sound("denied")
		return
	_page_index = target
	_play_ui_sound("slide")
	queue_redraw()


func _ensure_state_arrays() -> void:
	var cat_count := ArchiveCatalog.categories().size()
	while _selected_rows.size() < cat_count:
		_selected_rows.append(0)
	while _scroll_offsets.size() < cat_count:
		_scroll_offsets.append(0)


func _clamp_selection(cat_idx: int) -> void:
	_ensure_state_arrays()
	var count := _entries_for_index(cat_idx).size()
	if count <= 0:
		_selected_rows[cat_idx] = 0
		_scroll_offsets[cat_idx] = 0
		return
	_selected_rows[cat_idx] = clampi(_selected_rows[cat_idx], 0, count - 1)
	_sync_scroll(cat_idx, count)


func _sync_scroll(cat_idx: int, total_count: int) -> void:
	var max_scroll := maxi(0, total_count - VISIBLE_ROWS)
	var scroll := clampi(_scroll_offsets[cat_idx], 0, max_scroll)
	var row := _selected_rows[cat_idx]
	if row < scroll:
		scroll = row
	elif row >= scroll + VISIBLE_ROWS:
		scroll = row - VISIBLE_ROWS + 1
	_scroll_offsets[cat_idx] = clampi(scroll, 0, max_scroll)


func _entries_for_index(cat_idx: int) -> Array[Dictionary]:
	var cats := ArchiveCatalog.categories()
	if cat_idx < 0 or cat_idx >= cats.size():
		var empty: Array[Dictionary] = []
		return empty
	return ArchiveCatalog.entries_for_category(str(cats[cat_idx]["id"]))


func _current_entries() -> Array[Dictionary]:
	return _entries_for_index(_category_index)


func _current_entry() -> Dictionary:
	_ensure_state_arrays()
	var entries := _current_entries()
	if entries.is_empty():
		return {}
	var row := clampi(_selected_rows[_category_index], 0, entries.size() - 1)
	return entries[row]


func _tab_rect(index: int) -> Rect2:
	return Rect2(10.0 + float(index) * 56.0, 15.0, 52.0, 14.0)


func _row_rect(slot: int) -> Rect2:
	return Rect2(13.0, 36.0 + float(slot) * ROW_STRIDE, 98.0, 16.0)


func _draw() -> void:
	if not _open:
		return
	_ensure_state_arrays()
	var cats := ArchiveCatalog.categories()
	var grid_offset := Vector2(fmod(float(_tick) * 0.15, 16.0), fmod(float(_tick) * 0.08, 16.0))
	UI.blueprint_bg(self, Rect2(Vector2.ZERO, VIEW_SIZE), grid_offset)

	var left_key := "LB" if InputPrompts.gamepad else "Q"
	var right_key := "RB" if InputPrompts.gamepad else "E"
	var left_tab := ""
	var right_tab := ""
	if _reading:
		var total_pages := current_page_count()
		if _page_index > 0:
			left_tab = "上一页"
		if _page_index + 1 < total_pages:
			right_tab = "下一页"
	elif not cats.is_empty():
		left_tab = str(cats[posmod(_category_index - 1, cats.size())]["short_label"])
		right_tab = str(cats[posmod(_category_index + 1, cats.size())]["short_label"])

	UI.chassis_frame(self, Rect2(Vector2.ZERO, VIEW_SIZE), left_tab, right_tab, left_key if not left_tab.is_empty() else "", right_key if not right_tab.is_empty() else "")

	var total := ArchiveCatalog.total_count()
	var unread := ArchiveCatalog.unread_count()
	var header_title := "资料阅读" if _reading else "档案资料库"
	UI.text_shadow(self, header_title, Vector2(10, 12), 9, UI.CYAN_BRIGHT)
	var badge := "未读 %d/%d" % [unread, total] if unread > 0 else "已全阅 %d" % total
	var badge_color := UI.GOLD if unread > 0 else UI.MUTED
	UI.text_shadow(self, badge, Vector2(230.0 - UI.width_of(badge, 8), 12), 8, badge_color)

	if _reading:
		_draw_reading_view()
	else:
		_draw_list_view(cats)


func _draw_list_view(cats: Array[Dictionary]) -> void:
	# Top category tabs (y = 15..29)
	for i in cats.size():
		var cat: Dictionary = cats[i]
		var rect := _tab_rect(i)
		var active := i == _category_index
		var hovered := _hover_target == "tab_%d" % i
		var fill := UI.PANEL_FILL if active else UI.PANEL_DARK
		var border := UI.CYAN_BRIGHT if active else (UI.CYAN_MID if hovered else UI.METAL_DARK)
		draw_rect(rect, fill)
		draw_rect(rect, border, false, 1.0)
		if active:
			draw_rect(Rect2(rect.position.x + 1, rect.position.y + 1, rect.size.x - 2, 2), UI.CYAN_BRIGHT)
		var label := str(cat["short_label"])
		var label_w := UI.width_of(label, 9)
		var label_x := rect.position.x + roundf((rect.size.x - label_w) * 0.5)
		UI.text_shadow(self, label, Vector2(label_x, rect.position.y + 11), 9, UI.TEXT if active else UI.MUTED)
		if _category_has_unread(str(cat["id"])):
			draw_rect(Rect2(rect.end.x - 5, rect.position.y + 3, 2, 2), UI.GOLD)

	var entries := _current_entries()
	_clamp_selection(_category_index)
	var sel_idx := _selected_rows[_category_index]
	var scroll := _scroll_offsets[_category_index]

	# Left pane: scrollable document list
	UI.cyber_panel(self, LIST_PANE_RECT, true)
	if entries.is_empty():
		UI.text_shadow(self, "暂无记录", Vector2(36, 78), 9, UI.MUTED)
	else:
		var visible_count := mini(VISIBLE_ROWS, maxi(0, entries.size() - scroll))
		for slot in visible_count:
			var idx := scroll + slot
			var entry: Dictionary = entries[idx]
			var row_rect := _row_rect(slot)
			var selected := idx == sel_idx
			var entry_read := ArchiveCatalog.is_read(str(entry["id"]))
			if selected:
				draw_rect(row_rect, UI.SELECTED)
				draw_rect(Rect2(row_rect.position.x + 1.0, row_rect.position.y + 1.0, row_rect.size.x - 2.0, 1.0), UI.CYAN_BRIGHT)
				RmzMenuArt.draw_bracket_cursor(self, row_rect.grow(-1.0), _tick, true)
			RmzMenuArt.draw_disk_icon(self, Vector2(row_rect.position.x + 6, row_rect.position.y + 1), entry_read, selected)
			var title := str(entry.get("title", ""))
			UI.text_shadow(self, title, Vector2(row_rect.position.x + 22, row_rect.position.y + 11), 8, UI.GOLD if selected else UI.MUTED, 74)
	UI.scrollbar(self, SCROLLBAR_TRACK, sel_idx, VISIBLE_ROWS, entries.size())

	# Right pane: RMZ3 metallic-trimmed preview card
	UI.cyber_panel(self, PREVIEW_PANE_RECT, false)
	var current := _current_entry()
	if not current.is_empty():
		var code := str(current.get("code", ""))
		var title := str(current.get("title", ""))
		var is_read := ArchiveCatalog.is_read(str(current["id"]))
		var summary_raw := str(current.get("summary", ""))
		var summary := ArchiveCatalog.format_text(summary_raw) if bool(current.get("dynamic_keys", false)) else summary_raw
		var pages: Array = current.get("pages", [])

		# Interior metallic-cyan header strip with document code & read badge
		draw_rect(Rect2(126, 34, 102, 13), UI.PANEL_DARK)
		draw_rect(Rect2(126, 46, 102, 1), UI.CYAN_MID)
		UI.text_shadow(self, code, Vector2(130, 44), 8, UI.CYAN_BRIGHT)
		var state_text := "已读" if is_read else "未读"
		var state_color := UI.MUTED if is_read else UI.GOLD
		UI.text_shadow(self, state_text, Vector2(224.0 - UI.width_of(state_text, 8), 44), 8, state_color)

		var title_lines := _wrap_text(title, 94.0, 9, 2)
		var y := 58.0
		for line: String in title_lines:
			UI.text_shadow(self, line, Vector2(130, y), 9, UI.TEXT, 94)
			y += 11.0

		draw_line(Vector2(130, y - 5.0), Vector2(224, y - 5.0), UI.CYAN_DARK, 1.0)
		var max_summary_lines := 3 if title_lines.size() == 1 else 2
		var summary_lines := _wrap_text(summary, 94.0, 8, max_summary_lines)
		var sy := y + 4.0
		for line: String in summary_lines:
			UI.text_shadow(self, line, Vector2(130, sy), 8, UI.MUTED, 94)
			sy += 11.0

		var page_label := "共 %d 页" % pages.size()
		UI.text_shadow(self, page_label, Vector2(130, 121), 8, UI.CYAN_MID)

		var confirm_key := _confirm_label()
		var read_text := "%s 阅读" % confirm_key
		var read_w := UI.width_of(read_text, 8)
		var read_hover := _hover_target == "preview_read"
		if read_hover:
			draw_rect(PREVIEW_READ_RECT, UI.SELECTED)
			draw_rect(PREVIEW_READ_RECT, UI.CYAN_BRIGHT, false, 1.0)
		UI.text_shadow(self, read_text, Vector2(224.0 - read_w, 121), 8, UI.GOLD if read_hover else UI.GREEN_HP)

	# Bottom controls bar
	var confirm_hint := _confirm_label()
	var cancel_hint := _cancel_label()
	var list_options: Array[String] = [
		"↑/↓ 选择  ←/→ 分类  %s 阅读  %s 返回" % [confirm_hint, cancel_hint],
		"↑/↓ 选择  %s 阅读  %s 返回" % [confirm_hint, cancel_hint],
		"%s 阅读  %s 返回" % [confirm_hint, cancel_hint],
	]
	var controls := UI.fit(list_options, 220.0, 8)
	UI.text_shadow(self, controls, Vector2(10, 139), 8, UI.MUTED, 220)


func _draw_reading_view() -> void:
	var entry := _current_entry()
	var code := str(entry.get("code", ""))
	var title := str(entry.get("title", ""))
	var pages: Array = entry.get("pages", [])
	var page_total := maxi(1, pages.size())
	var page_idx := clampi(_page_index, 0, page_total - 1)
	var page_badge := "第 %d/%d 页" % [page_idx + 1, page_total]

	var header_text := _trim_to_width("%s %s" % [code, title], 144.0, 8)
	UI.cyber_panel(self, READ_PANE_RECT, true, header_text)

	# Matching top-right page indicator pill aligned with cyber_panel header ribbon (y=21..31)
	var badge_w := ceili(UI.width_of(page_badge, 8)) + 8
	var badge_rect := Rect2(READ_PANE_RECT.end.x - 4.0 - float(badge_w), READ_PANE_RECT.position.y - 5.0, float(badge_w), 11.0)
	draw_rect(badge_rect, UI.OUTLINE)
	draw_rect(badge_rect.grow(-1.0), UI.CYAN_DARK)
	draw_rect(Rect2(badge_rect.position.x + 1, badge_rect.position.y + 1, badge_rect.size.x - 2, 1), UI.CYAN_BRIGHT)
	UI.text_shadow(self, page_badge, Vector2(badge_rect.position.x + 4.0, badge_rect.position.y + 9.0), 8, UI.GOLD)

	var raw_page := str(pages[page_idx]) if page_idx < pages.size() else ""
	var display_page := ArchiveCatalog.format_text(raw_page) if bool(entry.get("dynamic_keys", false)) else raw_page
	var lines := display_page.split("\n")
	for i in mini(5, lines.size()):
		UI.text_shadow(self, lines[i], Vector2(18, 46 + i * 14), 9, UI.TEXT, 204)

	# In-panel page navigation footer
	draw_line(Vector2(16, 111), Vector2(224, 111), UI.CYAN_DARK, 1.0)
	var has_prev := page_idx > 0
	var has_next := page_idx + 1 < page_total
	_draw_action_button(READ_PREV_RECT, "上一页", has_prev, _hover_target == "read_prev", -1)
	_draw_action_button(READ_BACK_RECT, "返回列表", true, _hover_target == "read_back", 0)
	_draw_action_button(READ_NEXT_RECT, "下一页", has_next, _hover_target == "read_next", 1)

	# Page dots centered above navigation bar if multiple pages
	if page_total > 1:
		var dot_span := float(page_total) * 6.0 - 2.0
		var dot_x := 120.0 - dot_span * 0.5
		for i in page_total:
			var dot_color := UI.CYAN_BRIGHT if i == page_idx else UI.METAL_DARK
			draw_rect(Rect2(dot_x + float(i) * 6.0, 107, 4, 2), dot_color)

	# Bottom controls bar
	var confirm_hint := _confirm_label()
	var cancel_hint := _cancel_label()
	var confirm_action := "下一页" if has_next else "返回"
	var read_options: Array[String] = [
		"←/→ 翻页  %s %s  %s 返回列表" % [confirm_hint, confirm_action, cancel_hint],
		"%s %s  %s 返回列表" % [confirm_hint, confirm_action, cancel_hint],
		"%s %s  %s 返回" % [confirm_hint, confirm_action, cancel_hint],
	]
	var controls := UI.fit(read_options, 220.0, 8)
	UI.text_shadow(self, controls, Vector2(10, 141), 8, UI.MUTED, 220)


func _draw_action_button(rect: Rect2, label: String, enabled: bool, hovered: bool, arrow_dir: int = 0) -> void:
	var fill := UI.SELECTED if (enabled and hovered) else UI.PANEL_DARK
	var border := UI.GOLD if (enabled and hovered) else (UI.CYAN_MID if enabled else UI.METAL_DARK)
	var text_color := UI.TEXT if (enabled and hovered) else (UI.CYAN_BRIGHT if enabled else UI.METAL_SHADE)
	draw_rect(rect, fill)
	draw_rect(rect, border, false, 1.0)
	var w := UI.width_of(label, 8)
	var arrow_gap := 6.0 if arrow_dir != 0 else 0.0
	var content_w := w + arrow_gap
	var start_x := rect.position.x + roundf((rect.size.x - content_w) * 0.5)
	var cy := rect.position.y + 7.0
	if arrow_dir < 0:
		UI.draw_mini_arrow(self, Vector2(start_x + 1.0, cy), -1, text_color)
		UI.text_shadow(self, label, Vector2(start_x + arrow_gap, rect.position.y + 10), 8, text_color)
	elif arrow_dir > 0:
		UI.text_shadow(self, label, Vector2(start_x, rect.position.y + 10), 8, text_color)
		UI.draw_mini_arrow(self, Vector2(start_x + w + 4.0, cy), 1, text_color)
	else:
		UI.text_shadow(self, label, Vector2(start_x, rect.position.y + 10), 8, text_color)


func _category_has_unread(category_id: String) -> bool:
	for entry: Dictionary in ArchiveCatalog.entries_for_category(category_id):
		if not ArchiveCatalog.is_read(str(entry["id"])):
			return true
	return false


func _wrap_text(text: String, max_width: float, font_size: int, max_lines: int) -> Array[String]:
	var out: Array[String] = []
	var clean := text.replace("\r\n", "\n").replace("\r", "\n")
	for paragraph: String in clean.split("\n"):
		var current := ""
		for i in paragraph.length():
			var ch := paragraph.substr(i, 1)
			var candidate := current + ch
			if not current.is_empty() and UI.width_of(candidate, font_size) > max_width:
				out.append(current)
				if out.size() >= max_lines:
					out[max_lines - 1] = _trim_to_width(out[max_lines - 1] + "…", max_width, font_size)
					return out
				current = ch
			else:
				current = candidate
		if not current.is_empty():
			out.append(current)
			if out.size() >= max_lines:
				return out
	return out


func _trim_to_width(value: String, max_width: float, font_size: int) -> String:
	if UI.width_of(value, font_size) <= max_width:
		return value
	var trimmed := value
	while trimmed.length() > 1 and UI.width_of(trimmed + "…", font_size) > max_width:
		trimmed = trimmed.left(trimmed.length() - 1)
	return trimmed + "…"


func _confirm_label() -> String:
	return InputPrompts.label([&"jump", &"ui_accept"], CLAIMED_BEFORE_CONFIRM)


func _cancel_label() -> String:
	return InputPrompts.label([&"ui_cancel"])


func _is_cancel_event(event: InputEvent) -> bool:
	if event is InputEventKey:
		var key_event := event as InputEventKey
		var keycode := key_event.physical_keycode if key_event.physical_keycode != KEY_NONE else key_event.keycode
		return keycode == KEY_ESCAPE
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).button_index == JOY_BUTTON_B or event.is_action_pressed(&"ui_cancel")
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
