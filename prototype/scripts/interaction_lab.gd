extends Node2D

const UI := preload("res://scripts/ui_style.gd")
var player: FeelPlayer
var settings_menu: SettingsMenu
var manual_paused := false
var hitstop_ticks := 0
var camera: Camera2D
var gauges := preload("res://scripts/runtime/health_gauges.gd").new()

func _ready() -> void:
	process_physics_priority = FrameSnapshot.Phase.STAGE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_floor(Rect2(-16, 140, 752, 20))
	_floor(Rect2(-16, 0, 16, 160))
	_floor(Rect2(720, 0, 16, 160))
	var platform := OneWayPlatform.new()
	platform.position = Vector2(120, 61)
	platform.platform_size = Vector2(72, 6)
	add_child(platform)
	var ladder := ClimbLadder.new()
	ladder.position = Vector2(120, 58)
	ladder.height = 82
	add_child(ladder)
	var moving := MovingPlatform.new()
	moving.position = Vector2(469, 105)
	moving.travel = Vector2(60, -32)
	add_child(moving)
	var water := EnvironmentArea.new()
	water.position = Vector2(350, 111)
	water.area_size = Vector2(120, 58)
	add_child(water)
	var spikes := EnvironmentArea.new()
	spikes.kind = EnvironmentArea.Kind.SPIKES
	spikes.position = Vector2(578, 136)
	spikes.area_size = Vector2(24, 8)
	add_child(spikes)
	var crate := BreakableCrate.new()
	crate.position = Vector2(203, 130)
	add_child(crate)
	for x in [170, 227]:
		var pickup := SupplyPickup.new()
		pickup.position = Vector2(x, 128)
		add_child(pickup)
	var checkpoint := Checkpoint.new()
	checkpoint.position = Vector2(267, 125)
	add_child(checkpoint)
	var terminal := InteractionTerminal.new()
	terminal.position = Vector2(47, 125)
	terminal.message = "欢迎进入交互训练。\n按 {up} 抓梯，松开方向停在梯上。\n单向平台：{down}＋{jump} 穿降。\n打碎补给箱，满血补给存入储能罐。\n水中重力与落速减半。\n检查点自动保存，可从标题继续。"
	add_child(terminal)
	var return_terminal := InteractionTerminal.new()
	return_terminal.position = Vector2(671, 125)
	return_terminal.title = "训练传送站"
	return_terminal.message = "通讯正常。\n按 {confirm} 返回训练入口；{cancel} 取消。"
	return_terminal.teleport = true
	return_terminal.destination = Vector2(25, 125)
	add_child(return_terminal)
	player = FeelPlayer.new()
	player.position = Vector2(25, 125)
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(player)
	player.attack_landed.connect(_hit)
	camera = Camera2D.new()
	camera.position = Vector2(120, 80)
	add_child(camera)
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	var _hud := Control.new()
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.draw.connect(_draw_hud.bind(_hud))
	get_node("/root/PromptService").changed.connect(_hud.queue_redraw)
	layer.add_child(_hud)
	layer.add_child(gauges)
	var view := preload("res://scripts/runtime/stage_view.gd").new()
	view.present.connect(gauges.present.bind(player))
	add_child(view)
	settings_menu = SettingsMenu.new()
	settings_menu.size = Vector2(240,160)
	settings_menu.bind_settings(get_node("/root/SettingsService"))
	settings_menu.close_requested.connect(_close_menu)
	layer.add_child(settings_menu)
	get_node("/root/SessionService").register_stage.call_deferred(self)

func _floor(rect: Rect2) -> void:
	var body := StaticBody2D.new()
	body.position = rect.get_center()
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	var collision := CollisionShape2D.new()
	collision.shape = shape
	body.add_child(collision)
	add_child(body)

func _physics_process(_delta: float) -> void:
	if hitstop_ticks > 0:
		if not manual_paused:
			player.buffer_hitstop_input()
		hitstop_ticks -= 1
		if hitstop_ticks == 0 and not manual_paused:
			get_tree().paused = false
	camera.position.x = clampf(roundf(player.position.x), 120, 600)

func _hit(label: String) -> void:
	hitstop_ticks = maxi(hitstop_ticks, FeelTuning.hitstop_for(label))
	get_tree().paused = true

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and not event.is_echo() and not settings_menu.is_menu_open():
		manual_paused = true
		get_tree().paused = true
		settings_menu.open_menu()
		get_viewport().set_input_as_handled()

func _close_menu() -> void:
	manual_paused = false
	get_tree().paused = hitstop_ticks > 0
	player.suppress_menu_close_inputs_until_released()

func _draw() -> void:
	draw_rect(Rect2(0,0,720,160), Color("0b1c2a"))
	for x in range(0, 720, 16):
		draw_line(Vector2(x, 25),Vector2(x, 140),Color("122a37"))
	draw_rect(Rect2(0,140,720,20), Color("304958"))
	draw_line(Vector2(0,140),Vector2(720,140), UI.ACCENT)
	UI.text(self, "梯子 / 单向平台",Vector2(79,37),10,UI.ACCENT)
	UI.text(self, "补给箱",Vector2(184,108),9,UI.MUTED)
	UI.text(self, "水中物理",Vector2(325,62),10,UI.ACCENT)
	UI.text(self, "移动平台",Vector2(465,47),10,UI.ACCENT)
	UI.text(self, "尖刺",Vector2(566,116),9,UI.MUTED)

func _draw_hud(hud: Control) -> void:
	UI.panel(hud, Rect2(4,4,232,17))
	UI.text(hud, "交互训练",Vector2(10,16),9,UI.ACCENT)
	var menu := "%s 菜单" % InputPrompts.label([&"pause"])
	UI.text(hud, menu,Vector2(230-UI.width_of(menu,9),16),9,UI.MUTED)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_instance_valid(settings_menu) and get_tree().current_scene == self and not get_tree().paused:
		manual_paused = true
		get_tree().paused = true
		settings_menu.open_menu()
