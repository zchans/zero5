class_name InitialMenu
extends Node2D

const SETTINGS_MENU := preload("res://scripts/settings_menu.gd")
const ARCHIVE_READER := preload("res://scripts/runtime/archive_reader.gd")
const ARCHIVE_DATA := preload("res://scripts/runtime/archive_data.gd")
const ARMOR_CHIPS := preload("res://scripts/runtime/armor_chips.gd")
const MENU_ART := preload("res://scripts/runtime/rmz_menu_art.gd")
const SKY := preload("res://assets/foundry/sky.png")
const UI := preload("res://scripts/ui_style.gd")

const CANYON := "res://scenes/scrap_canyon.tscn"
const VISIBLE_ROWS := 7
const LIST_TOP := 35.0
const ROW_H := 12.0
const LEFT_PANEL_RECT := Rect2(6, 5, 130, 120)
const RIGHT_PANEL_RECT := Rect2(140, 5, 94, 120)
const SCROLLBAR_TRACK := Rect2(129, 36, 4, 83)
const BOTTOM_BAR_RECT := Rect2(0, 128, 240, 32)

static var _tone_cache: Dictionary = {}

var MENU_ITEMS := [
	"继续游戏",
	"磁轨熔炉  /  FERRIC",
	"动作训练",
	"场景交互训练",
	"Ferric 示例关卡",
	"海堤接力",
	"资料档案",
	"设置",
	"退出游戏",
]
var MENU_DESCRIPTIONS := [
	"从已保存的检查点继续",
	"启动三座磁轨，阻止失控的废铁巨兽",
	"跑跳、冲刺、蹬墙与剑枪战斗",
	"梯子、平台、补给与交互组件",
	"已有的三房间原型",
	"六屏跑跳训练，不覆盖任务存档",
	"行动手册、世界设定、任务简报与通讯记录",
	"按键、显示与声音",
	"关闭游戏",
]
var MENU_SCENES := [
	"",
	"res://scenes/foundry.tscn",
	"res://scenes/feel_lab.tscn",
	"res://scenes/interaction_lab.tscn",
	"res://scenes/ferric_slice.tscn",
	"res://scenes/skyway.tscn",
]

var _stick_state := Vector2i.ZERO
var selected_index := 1
var settings_menu: SettingsMenu
var archive_reader: ARCHIVE_READER
var _has_save := false
var _save_data: Dictionary = {}
var _scroll_top := 0
var _tick := 0
var _last_mouse_pos := Vector2(-1, -1)
var _ui_audio: AudioStreamPlayer


func _ready() -> void:
	if preload("res://scripts/runtime/factory_map.gd").available():
		MENU_ITEMS.insert(6, "修理工厂 · 突入")
		MENU_DESCRIPTIONS.insert(6, "穿越十五个区域，挑战地狱蝙蝠")
		MENU_SCENES.append("res://scenes/repair_lab.tscn")
	MENU_ITEMS.insert(MENU_SCENES.size(), "废料峡谷 · 主线")
	MENU_DESCRIPTIONS.insert(MENU_SCENES.size(), "切换磁极穿过九个房间，挑战铁极恒河鳄")
	MENU_SCENES.append(CANYON)
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = false
	_save_data = get_node("/root/SessionService").read_save()
	_has_save = not _save_data.is_empty()
	selected_index = 0 if _has_save else 1
	_sync_scroll()

	_ui_audio = AudioStreamPlayer.new()
	_ui_audio.process_mode = Node.PROCESS_MODE_ALWAYS
	_ui_audio.bus = &"SFX"
	add_child(_ui_audio)

	settings_menu = SETTINGS_MENU.new()
	settings_menu.size = Vector2(240, 160)
	settings_menu.title_context = true
	settings_menu.bind_settings(get_node("/root/SettingsService"))
	settings_menu.close_requested.connect(queue_redraw)
	$Interface.add_child(settings_menu)

	archive_reader = ARCHIVE_READER.new()
	archive_reader.size = Vector2(240, 160)
	archive_reader.closed.connect(queue_redraw)
	$Interface.add_child(archive_reader)

	var prompt_service := get_node_or_null("/root/PromptService")
	if prompt_service != null and prompt_service.has_signal("changed"):
		prompt_service.changed.connect(queue_redraw)
	queue_redraw()


func _exit_tree() -> void:
	if is_instance_valid(_ui_audio):
		_ui_audio.stop()
	var prompt_service := get_node_or_null("/root/PromptService")
	if prompt_service != null and prompt_service.has_signal("changed") and prompt_service.changed.is_connected(queue_redraw):
		prompt_service.changed.disconnect(queue_redraw)


func _physics_process(_delta: float) -> void:
	if _is_overlay_open():
		return
	_tick = (_tick + 1) % 1440
	queue_redraw()


func _is_overlay_open() -> bool:
	return (is_instance_valid(settings_menu) and settings_menu.is_menu_open()) \
		or (is_instance_valid(archive_reader) and archive_reader.is_reader_open())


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
		if value == 0 or _is_overlay_open():
			return
		var command := InputEventAction.new()
		command.pressed = true
		command.action = (&"move_left" if value < 0 else &"move_right") if axis_index == 0 else (&"move_up" if value < 0 else &"move_down")
		_input(command)
		return
	if _is_overlay_open():
		return
	if event is InputEventMouseMotion:
		_handle_mouse_motion(event as InputEventMouseMotion)
		return
	if event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
		return
	if not event.is_pressed():
		return
	if event.is_action_pressed("move_up") or event.is_action_pressed("ui_up"):
		_move(-1)
	elif event.is_action_pressed("move_down") or event.is_action_pressed("ui_down"):
		_move(1)
	elif not event.is_echo() and (event.is_action_pressed("ui_accept") or event.is_action_pressed("jump")):
		# Consume before change_scene removes this node from its viewport.
		get_viewport().set_input_as_handled()
		_activate_selection()
		return
	elif not event.is_echo() and event.is_action_pressed("pause"):
		_play_ui_sound("confirm")
		settings_menu.open_menu()
	else:
		return
	get_viewport().set_input_as_handled()
	queue_redraw()


func _handle_mouse_motion(event: InputEventMouseMotion) -> void:
	var pos := _event_local_pos(event.position)
	if pos == _last_mouse_pos:
		return
	_last_mouse_pos = pos
	var visible_count := mini(VISIBLE_ROWS, maxi(0, MENU_ITEMS.size() - _scroll_top))
	for slot in visible_count:
		if _row_rect(slot).has_point(pos):
			var idx := _scroll_top + slot
			if idx == 0 and not _has_save:
				return
			if idx != selected_index:
				selected_index = idx
				_play_ui_sound("cursor")
				queue_redraw()
			return


func _handle_mouse_button(event: InputEventMouseButton) -> void:
	if not event.pressed:
		return
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			_move(-1)
			get_viewport().set_input_as_handled()
			queue_redraw()
		MOUSE_BUTTON_WHEEL_DOWN:
			_move(1)
			get_viewport().set_input_as_handled()
			queue_redraw()
		MOUSE_BUTTON_LEFT:
			var pos := _event_local_pos(event.position)
			var visible_count := mini(VISIBLE_ROWS, maxi(0, MENU_ITEMS.size() - _scroll_top))
			for slot in visible_count:
				if _row_rect(slot).has_point(pos):
					var idx := _scroll_top + slot
					if idx == 0 and not _has_save:
						_play_ui_sound("denied")
						get_viewport().set_input_as_handled()
						return
					selected_index = idx
					_sync_scroll()
					get_viewport().set_input_as_handled()
					_activate_selection()
					return


func _event_local_pos(viewport_pos: Vector2) -> Vector2:
	if is_inside_tree():
		return get_canvas_transform().affine_inverse() * viewport_pos
	return viewport_pos


func _row_rect(slot: int) -> Rect2:
	return Rect2(11.0, LIST_TOP + float(slot) * ROW_H, 115.0, ROW_H - 1.0)


func _move(direction: int) -> void:
	selected_index = posmod(selected_index + direction, MENU_ITEMS.size())
	if selected_index == 0 and not _has_save:
		selected_index = posmod(selected_index + direction, MENU_ITEMS.size())
	_sync_scroll()
	_play_ui_sound("cursor")


func _sync_scroll() -> void:
	var max_scroll := maxi(0, MENU_ITEMS.size() - VISIBLE_ROWS)
	if selected_index < _scroll_top:
		_scroll_top = selected_index
	elif selected_index >= _scroll_top + VISIBLE_ROWS:
		_scroll_top = selected_index - VISIBLE_ROWS + 1
	_scroll_top = clampi(_scroll_top, 0, max_scroll)


func _activate_selection() -> void:
	if selected_index == 0:
		if not _has_save:
			_play_ui_sound("denied")
			return
		_play_ui_sound("confirm")
		get_node("/root/SessionService").continue_game()
	elif selected_index == MENU_SCENES.size():
		archive_reader.open_reader()
	elif selected_index == MENU_SCENES.size() + 1:
		_play_ui_sound("confirm")
		settings_menu.open_menu()
	elif selected_index >= MENU_SCENES.size() + 2:
		_play_ui_sound("cancel")
		get_node("/root/SoundService").quit_game()
	else:
		_play_ui_sound("confirm")
		get_tree().change_scene_to_file(MENU_SCENES[selected_index])


func _draw() -> void:
	_sync_scroll()
	# Backdrop: Foundry sky + deep cyber-navy tint + subtle 8px blueprint grid.
	draw_texture_rect(SKY, Rect2(0, 0, 240, 160), false)
	draw_rect(Rect2(0, 0, 240, 160), Color("081228b8"))
	for gx in range(0, 240, 8):
		draw_rect(Rect2(gx, 0, 1, 128), Color("14447855"))
	for gy in range(0, 128, 8):
		draw_rect(Rect2(0, gy, 240, 1), Color("14447855"))
	# RMZ3 metallic top border (3px).
	draw_rect(Rect2(0, 0, 240, 1), UI.OUTLINE)
	draw_rect(Rect2(0, 1, 240, 1), UI.METAL_LIGHT)
	draw_rect(Rect2(0, 2, 240, 1), UI.METAL_SHADE)

	_draw_left_panel()
	_draw_right_dossier()
	_draw_bottom_bar()


func _draw_left_panel() -> void:
	UI.cyber_panel(self, LEFT_PANEL_RECT, true)
	# Title header (y = 8..31)
	draw_rect(Rect2(11, 10, 3, 20), UI.CRIMSON)
	draw_rect(Rect2(11, 10, 1, 20), Color("ff9aa4"))
	UI.text_shadow(self, "洛克人 ZERO 5", Vector2(18, 21), 13, UI.METAL_LIGHT)
	UI.text_shadow(self, "REBIRTH // 重生协议", Vector2(18, 30), 7, UI.CYAN_BRIGHT)
	draw_rect(Rect2(10, 33, 122, 1), UI.CYAN_DARK)

	var archive_idx := MENU_SCENES.size()
	var unread := ARCHIVE_DATA.unread_count()
	var visible_count := mini(VISIBLE_ROWS, maxi(0, MENU_ITEMS.size() - _scroll_top))
	for slot in visible_count:
		var idx := _scroll_top + slot
		var row_rect := _row_rect(slot)
		var is_selected := idx == selected_index
		var disabled := idx == 0 and not _has_save
		if is_selected:
			draw_rect(row_rect, Color("124b74"))
			draw_rect(Rect2(row_rect.position.x + 1.0, row_rect.position.y + 1.0, row_rect.size.x - 2.0, 1.0), UI.CYAN_BRIGHT)
			MENU_ART.draw_bracket_cursor(self, row_rect, _tick, true)
		var color := UI.MUTED if disabled else (UI.GOLD if is_selected else UI.TEXT)
		var max_w := 102.0
		if disabled:
			max_w = 64.0
		elif idx == archive_idx and unread > 0:
			max_w = 80.0
		UI.text_shadow(self, MENU_ITEMS[idx], Vector2(row_rect.position.x + 8.0, row_rect.position.y + 9.0), 9, color, max_w)
		if disabled:
			var tag := "暂无存档"
			UI.text_shadow(self, tag, Vector2(row_rect.end.x - 4.0 - UI.width_of(tag, 7), row_rect.position.y + 9.0), 7, UI.MUTED)
		elif idx == archive_idx and unread > 0:
			var badge := "NEW"
			UI.text_shadow(self, badge, Vector2(row_rect.end.x - 4.0 - UI.width_of(badge, 7), row_rect.position.y + 9.0), 7, UI.GOLD)

	if MENU_ITEMS.size() > VISIBLE_ROWS:
		UI.scrollbar(self, SCROLLBAR_TRACK, selected_index, VISIBLE_ROWS, MENU_ITEMS.size())


func _draw_right_dossier() -> void:
	UI.cyber_panel(self, RIGHT_PANEL_RECT, false)
	# Top row (y = 11..46): Zero portrait + active loadout & Main/Sub weapons.
	MENU_ART.draw_zero_portrait(self, Vector2(144, 11), Vector2(34, 34))
	var loadout := "A"
	var main_weapon := "saber"
	var sub_weapon := "buster"
	var settings := get_node_or_null("/root/SettingsService")
	if settings != null:
		if settings.has_method("get_active_loadout"):
			loadout = str(settings.get_active_loadout())
		if settings.has_method("get_loadout_weapon"):
			main_weapon = str(settings.get_loadout_weapon(loadout, "main"))
			sub_weapon = str(settings.get_loadout_weapon(loadout, "sub"))

	UI.text_shadow(self, "方案 %s" % loadout, Vector2(184, 18), 8, UI.GOLD, 44)
	_draw_weapon_slot(Vector2(184, 21), main_weapon, "主")
	_draw_weapon_slot(Vector2(207, 21), sub_weapon, "副")

	# Thin 1px cyan divider separating weapons from armor strip (y = 48).
	draw_rect(Rect2(145, 48, 84, 1), UI.CYAN_DARK)

	# Compact Head/Body/Foot armor chip strip (y = 50..67).
	for i in ARMOR_CHIPS.SLOTS.size():
		var slot: String = ARMOR_CHIPS.SLOTS[i]
		var chip_id := "none"
		if settings != null and settings.has_method("get_armor_chip"):
			chip_id = str(settings.get_armor_chip(slot))
		var base_x := 145.0 + float(i) * 28.0
		_draw_armor_slot(Vector2(base_x, 61.0), Vector2(base_x + 8.0, 50.0), slot, chip_id)

	# Horizontal cyan divider at y = 69..70.
	draw_rect(Rect2(145, 69, 84, 1), UI.CYAN_MID)
	draw_rect(Rect2(145, 70, 84, 1), UI.CYAN_DARK)

	# Dynamic dossier preview (y = 72..120).
	var info := _dossier_for(selected_index)
	UI.text_shadow(self, str(info["code"]), Vector2(146, 84), 12, UI.GOLD)
	var badge_kind := str(info.get("icon", ""))
	if badge_kind == "disk":
		MENU_ART.draw_disk_icon(self, Vector2(214, 72), ARCHIVE_DATA.unread_count() == 0, true)
	elif badge_kind == "tank":
		var tank := clampi(int(_save_data.get("tank", 0)), 0, 32)
		MENU_ART.draw_subtank_icon(self, Vector2(212, 71), tank, 32)

	UI.text_shadow(self, str(info["title"]), Vector2(146, 96), 9, UI.TEXT, 84)
	draw_rect(Rect2(146, 99, 82, 1), UI.CYAN_DARK)
	UI.text_shadow(self, str(info["line1"]), Vector2(146, 109), 8, UI.CYAN_BRIGHT, 84)
	UI.text_shadow(self, str(info["line2"]), Vector2(146, 119), 8, UI.MUTED, 84)


func _draw_weapon_slot(top_left: Vector2, weapon: String, slot_label: String) -> void:
	var box := Rect2(top_left, Vector2(18, 18))
	draw_rect(box, UI.PANEL_DARK)
	draw_rect(box, UI.CYAN_DARK, false, 1.0)
	MENU_ART.draw_weapon_icon(self, weapon, top_left + Vector2(1, 1))
	var lw := UI.width_of(slot_label, 7)
	UI.text_shadow(self, slot_label, Vector2(top_left.x + roundf((18.0 - lw) * 0.5), top_left.y + 24.0), 7, UI.MUTED)


func _draw_armor_slot(letter_pos: Vector2, box_pos: Vector2, slot: String, chip_id: String) -> void:
	var equipped := chip_id != "none"
	var slot_short := str(ARMOR_CHIPS.SLOT_SHORT.get(slot, ""))
	UI.text_shadow(self, slot_short, letter_pos, 7, UI.GOLD if equipped else UI.MUTED)
	var box := Rect2(box_pos, Vector2(18, 18))
	draw_rect(box, Color("0a3654") if equipped else UI.PANEL_DARK)
	draw_rect(box, UI.CYAN_BRIGHT if equipped else UI.CYAN_DARK, false, 1.0)
	if equipped:
		draw_rect(Rect2(box_pos, Vector2(2, 1)), UI.GOLD)
		draw_rect(Rect2(box_pos, Vector2(1, 2)), UI.GOLD)
		draw_rect(Rect2(box_pos + Vector2(16, 17), Vector2(2, 1)), UI.GOLD)
		draw_rect(Rect2(box_pos + Vector2(17, 16), Vector2(1, 2)), UI.GOLD)
	MENU_ART.draw_chip_icon(self, slot, chip_id, box_pos + Vector2(1, 1))


func _dossier_for(index: int) -> Dictionary:
	var scene_count := MENU_SCENES.size()
	if index == 0:
		if _has_save:
			var saved_scene := str(_save_data.get("scene", ""))
			var stage_name := _scene_short_name(saved_scene)
			var tank := clampi(int(_save_data.get("tank", 0)), 0, 32)
			return {
				"code": "SAVE",
				"title": stage_name,
				"line1": "检查点已就绪",
				"line2": "P罐 %d/32" % tank,
				"icon": "tank",
			}
		return {
			"code": "SAVE",
			"title": "继续游戏",
			"line1": "暂无检查点",
			"line2": "进入任务自动保存",
		}
	if index == scene_count:
		var total := ARCHIVE_DATA.total_count()
		var unread := ARCHIVE_DATA.unread_count()
		return {
			"code": "DATA",
			"title": "资料档案",
			"line1": "%d 份资料" % total,
			"line2": "%d 份未读" % unread if unread > 0 else "已全部阅读",
			"icon": "disk",
		}
	if index == scene_count + 1:
		return {
			"code": "SYS",
			"title": "系统设置",
			"line1": "按键 · 显示 · 音量",
			"line2": "跳跃宽限 · 装备方案",
		}
	if index >= scene_count + 2:
		return {
			"code": "EXIT",
			"title": "退出游戏",
			"line1": "释放音频资源",
			"line2": "关闭当前窗口",
		}
	if MENU_SCENES[index] == CANYON:
		return {
			"code": "04",
			"title": "废料峡谷",
			"line1": "九个房间 · 磁极机关",
			"line2": "首领 · 铁极恒河鳄",
		}
	match index:
		1:
			return {
				"code": "01",
				"title": "磁轨熔炉",
				"line1": "八区域 · 三座磁轨",
				"line2": "首领 · 废铁巨兽",
			}
		2:
			return {
				"code": "TR-1",
				"title": "动作训练",
				"line1": "跑跳 · 冲刺 · 蹬墙",
				"line2": "剑枪连击与蓄力",
			}
		3:
			return {
				"code": "TR-2",
				"title": "场景交互",
				"line1": "梯子 · 平台 · 补给",
				"line2": "终端与传送站测试",
			}
		4:
			return {
				"code": "EX-1",
				"title": "示例关卡",
				"line1": "三房间经典原型",
				"line2": "基础战斗流程验证",
			}
		5:
			return {
				"code": "02",
				"title": "海堤接力",
				"line1": "六屏高速跑跳",
				"line2": "独立计时 · 不覆存档",
			}
		6:
			return {
				"code": "03",
				"title": "修理工厂",
				"line1": "十五区域 · 六扇门",
				"line2": "首领 · 地狱蝙蝠",
			}
		_:
			return {
				"code": "01",
				"title": "磁轨熔炉",
				"line1": "行动准备就绪",
				"line2": "",
			}


func _scene_short_name(scene_path: String) -> String:
	match scene_path:
		"res://scenes/foundry.tscn":
			return "磁轨熔炉"
		"res://scenes/feel_lab.tscn":
			return "动作训练"
		"res://scenes/interaction_lab.tscn":
			return "场景交互"
		"res://scenes/ferric_slice.tscn":
			return "示例关卡"
		_:
			return "已存进度"


func _draw_bottom_bar() -> void:
	draw_rect(BOTTOM_BAR_RECT, UI.BG_DEEP)
	draw_rect(Rect2(0, 128, 240, 1), UI.OUTLINE)
	draw_rect(Rect2(0, 129, 240, 1), UI.METAL_LIGHT)
	draw_rect(Rect2(0, 130, 240, 1), UI.METAL_SHADE)
	draw_rect(Rect2(0, 131, 240, 1), UI.CYAN_DARK)
	UI.text_shadow(self, MENU_DESCRIPTIONS[selected_index], Vector2(10, 141), 9, UI.CYAN_BRIGHT, 220)
	UI.text_shadow(self, _controls_hint(), Vector2(10, 154), 8, UI.MUTED, 220)


# Claims follow the check order in _input.
func _controls_hint() -> String:
	var up := InputPrompts.label([&"ui_up", &"move_up"])
	var down := InputPrompts.label([&"ui_down", &"move_down"], [&"ui_up", &"move_up"])
	var accept := InputPrompts.label([&"jump", &"ui_accept"], [&"ui_up", &"move_up", &"ui_down", &"move_down"])
	return "%s / %s 选择    %s 确认" % [up, down, accept]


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
