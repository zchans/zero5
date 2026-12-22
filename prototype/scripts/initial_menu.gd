class_name InitialMenu
extends Node2D

const SETTINGS_MENU := preload("res://scripts/settings_menu.gd")
const SKY := preload("res://assets/foundry/sky.png")
const UI := preload("res://scripts/ui_style.gd")
var MENU_ITEMS := ["继续游戏", "磁轨熔炉  /  FERRIC", "动作训练", "场景交互训练", "Ferric 示例关卡", "海堤接力", "设置", "退出游戏"]
var MENU_DESCRIPTIONS := ["从已保存的检查点继续", "启动三座磁轨，阻止失控的废铁巨兽", "跑跳、冲刺、蹬墙与剑枪战斗", "梯子、平台、补给与交互组件", "已有的三房间原型", "六屏跑跳训练，不覆盖任务存档", "按键、显示与声音", "关闭游戏"]
var MENU_SCENES := ["", "res://scenes/foundry.tscn", "res://scenes/feel_lab.tscn", "res://scenes/interaction_lab.tscn", "res://scenes/ferric_slice.tscn", "res://scenes/skyway.tscn"]
var _stick_state := Vector2i.ZERO
var selected_index := 1
var settings_menu: SettingsMenu
var _has_save := false

func _ready() -> void:
	if preload("res://scripts/runtime/factory_map.gd").available():
		MENU_ITEMS.insert(6,"修理工厂 · 突入")
		MENU_DESCRIPTIONS.insert(6,"穿越十五个区域，挑战地狱蝙蝠")
		MENU_SCENES.append("res://scenes/repair_lab.tscn")
		MENU_ITEMS.insert(7,"返修支线")
		MENU_DESCRIPTIONS.insert(7,"原创九区，全程与传送带周旋")
		MENU_SCENES.append("res://scenes/rework_line.tscn")
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = false
	_has_save = not get_node("/root/SessionService").read_save().is_empty()
	selected_index = 0 if _has_save else 1
	settings_menu = SETTINGS_MENU.new()
	settings_menu.size = Vector2(240, 160)
	settings_menu.title_context = true
	settings_menu.bind_settings(get_node("/root/SettingsService"))
	$Interface.add_child(settings_menu)
	get_node("/root/PromptService").changed.connect(queue_redraw)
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
		if value == 0:
			return
		var command := InputEventAction.new()
		command.pressed = true
		command.action = (&"move_left" if value < 0 else &"move_right") if axis_index == 0 else (&"move_up" if value < 0 else &"move_down")
		_input(command)
		return
	if settings_menu.is_menu_open() or not event.is_pressed():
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
		settings_menu.open_menu()
	else:
		return
	get_viewport().set_input_as_handled()
	queue_redraw()

func _move(direction: int) -> void:
	selected_index = posmod(selected_index + direction, MENU_ITEMS.size())
	if selected_index == 0 and not _has_save:
		selected_index = posmod(selected_index + direction, MENU_ITEMS.size())

func _activate_selection() -> void:
	if selected_index == 0:
		get_node("/root/SessionService").continue_game()
	elif selected_index == MENU_SCENES.size():
		settings_menu.open_menu()
	elif selected_index > MENU_SCENES.size():
		get_node("/root/SoundService").quit_game()
	else:
		get_tree().change_scene_to_file(MENU_SCENES[selected_index])

func _draw() -> void:
	draw_texture_rect(SKY, Rect2(0,0,240,160),false)
	draw_rect(Rect2(0,0,240,160),Color("12132d38"))
	draw_rect(Rect2(0,0,135,160),Color("080d20e9"))
	draw_rect(Rect2(134,0,1,160),Color("ffcd8280"))
	draw_rect(Rect2(10,9,2,25), Color("ff7258"))
	UI.text(self, "洛克人 ZERO 5", Vector2(18,22), 15)
	UI.text(self, "重生协议", Vector2(18,34), 9, UI.ACCENT)
	var pitch := minf(10.0, floorf(91.0 / MENU_ITEMS.size()))
	for i in MENU_ITEMS.size():
		var y := 36.0 + i * pitch
		if i == selected_index:
			draw_rect(Rect2(9,y,119,pitch), UI.SELECTED)
			draw_rect(Rect2(9,y,2,pitch), UI.ACCENT)
		var color := UI.MUTED if i == 0 and not _has_save else UI.TEXT
		UI.text(self, MENU_ITEMS[i], Vector2(17,y+pitch-1), 9, color, 110)
		if i == 0 and not _has_save:
			UI.text(self, "暂无存档", Vector2(89,y+pitch-1), 7, UI.MUTED)
	# The missions from the sixth entry on have their own card.
	var card := selected_index - 3 if selected_index >= 5 and selected_index < MENU_SCENES.size() else 1
	UI.text(self, "%02d" % card, Vector2(149,105), 19, Color("ffdd97"))
	UI.text(self, ["磁轨熔炉", "海堤接力", "修理工厂", "返修支线"][card - 1], Vector2(149,119), 12, UI.TEXT)
	draw_rect(Rect2(0,128,240,32), Color("0a1024f0"))
	UI.text(self, MENU_DESCRIPTIONS[selected_index], Vector2(11,140), 9, UI.ACCENT)
	UI.text(self, _controls_hint(), Vector2(11,153), 8, UI.MUTED, 220)

# Claims follow the check order in _input.
func _controls_hint() -> String:
	var up := InputPrompts.label([&"ui_up", &"move_up"])
	var down := InputPrompts.label([&"ui_down", &"move_down"], [&"ui_up", &"move_up"])
	var accept := InputPrompts.label([&"jump", &"ui_accept"], [&"ui_up", &"move_up", &"ui_down", &"move_down"])
	return "%s / %s 选择    %s 确认" % [up, down, accept]
