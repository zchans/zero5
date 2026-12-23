class_name InteractionTerminal
extends Node2D

signal activated(player: FeelPlayer)
const UI := preload("res://scripts/ui_style.gd")
const ArchiveCatalog := preload("res://scripts/runtime/archive_data.gd")
# {confirm}, {cancel}, {up}, {down} and {jump} become the current buttons.
@export_multiline var message := "终端已连接。\n按 {confirm} 继续，{cancel} 返回。"
@export var title := "通讯终端"
@export var destination := Vector2.ZERO
@export var teleport := false
@export var interaction_radius := 23.0
var player: FeelPlayer
var _overlay: CanvasLayer
var _dialog: Control
var _opened := false
var _previous_pause := false
var _page := 0
var _lines: PackedStringArray

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_overlay = CanvasLayer.new()
	_overlay.layer = 30
	add_child(_overlay)
	_dialog = Control.new()
	_dialog.size = Vector2(240,160)
	_dialog.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dialog.draw.connect(_draw_dialog)
	_overlay.add_child(_dialog)
	_dialog.hide()
	get_node("/root/PromptService").changed.connect(_dialog.queue_redraw)
	_lines = message.split("\n")

func _process(_delta: float) -> void:
	player = get_tree().get_first_node_in_group("player") as FeelPlayer
	queue_redraw()

func can_interact() -> bool:
	return is_instance_valid(player) and player.is_on_floor() and player.death_ticks == 0 and player.hurt_ticks == 0 and player.global_position.distance_to(global_position) <= interaction_radius

func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo() or not event.is_pressed():
		return
	if _opened:
		if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
			_close()
		elif event.is_action_pressed("ui_accept") or event.is_action_pressed("jump"):
			_page += 1
			if _page * 3 >= _lines.size():
				_close(true)
			else:
				_dialog.queue_redraw()
		else:
			return
		get_viewport().set_input_as_handled()
	elif not get_tree().paused and event.is_action_pressed("move_up") and can_interact():
		get_viewport().set_input_as_handled()
		activate()

func activate() -> void:
	if not can_interact():
		return
	_lines = message.split("\n")
	ArchiveCatalog.record_terminal(title, message)
	player.cancel_weapon_state_for_equipment_change()
	player.interaction_locked = true
	player.velocity = Vector2.ZERO
	player.dash_ticks = 0
	_previous_pause = get_tree().paused
	get_tree().paused = true
	_opened = true
	_page = 0
	_dialog.show()
	_dialog.queue_redraw()
	activated.emit(player)

func _close(accepted: bool = false) -> void:
	_opened = false
	_dialog.hide()
	get_tree().paused = _previous_pause
	if is_instance_valid(player):
		if teleport and accepted:
			player.global_position = destination
		player.interaction_locked = false
		player.suppress_menu_close_inputs_until_released()

func _exit_tree() -> void:
	if _opened:
		get_tree().paused = _previous_pause

# Claims follow the check order in _unhandled_input: by default Enter closes.
func _buttons() -> Dictionary:
	return {
		"confirm": InputPrompts.label([&"jump", &"ui_accept"], [&"ui_cancel", &"pause"]),
		"cancel": InputPrompts.label([&"ui_cancel", &"pause"]),
		"up": InputPrompts.label([&"move_up"]),
		"down": InputPrompts.label([&"move_down"]),
		"jump": InputPrompts.label([&"jump"]),
	}

func _draw_dialog() -> void:
	var buttons := _buttons()
	var panel_rect := Rect2(8, 76, 224, 76)
	UI.cyber_panel(_dialog, panel_rect, true, title)
	var total_pages := maxi(1, ceili(float(_lines.size()) / 3.0))
	var page_text := "%d/%d" % [mini(_page + 1, total_pages), total_pages]
	var badge_w := ceili(UI.width_of(page_text, 8)) + 8
	var badge_rect := Rect2(panel_rect.end.x - 4.0 - float(badge_w), panel_rect.position.y - 5.0, float(badge_w), 11.0)
	_dialog.draw_rect(badge_rect, UI.OUTLINE)
	_dialog.draw_rect(badge_rect.grow(-1.0), UI.CYAN_DARK)
	_dialog.draw_rect(Rect2(badge_rect.position.x + 1, badge_rect.position.y + 1, badge_rect.size.x - 2, 1), UI.CYAN_BRIGHT)
	UI.text_shadow(_dialog, page_text, Vector2(badge_rect.position.x + 4.0, badge_rect.position.y + 9.0), 8, UI.GOLD)
	for i in 3:
		var index := _page * 3 + i
		if index < _lines.size():
			UI.text_shadow(_dialog, _lines[index].format(buttons), Vector2(16, 100 + i * 12), 10, UI.TEXT, 208)
	_dialog.draw_line(Vector2(14, 134), Vector2(226, 134), UI.CYAN_DARK, 1.0)
	UI.text_shadow(_dialog, "已归档", Vector2(16, 146), 8, UI.CYAN_MID)
	var help := "{confirm} 继续 / {cancel} 关闭".format(buttons)
	UI.text_shadow(_dialog, help, Vector2(224.0 - UI.width_of(help, 8), 146), 8, UI.MUTED)

func _draw() -> void:
	draw_rect(Rect2(-8,-14,16,29), Color("284557"))
	draw_rect(Rect2(-6,-12,12,12), UI.ACCENT)
	draw_line(Vector2(-4,-7),Vector2(4,-7), UI.INK, 2)
	if can_interact() and not _opened and not get_tree().paused:
		var hint := "%s 交互" % InputPrompts.label([&"move_up"])
		UI.text_shadow(self, hint, Vector2(-roundf(UI.width_of(hint, 9) / 2), -20), 9, UI.ACCENT)
