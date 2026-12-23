extends Node2D

const UI := preload("res://scripts/ui_style.gd")
const Guard := preload("res://scripts/foundry_enemy.gd")
const Sensor := preload("res://scripts/foundry_hurtbox.gd")
const SETTINGS_MENU := preload("res://scripts/settings_menu.gd")
const DECKS := [
	Rect2(0,140,238,20), Rect2(278,124,216,36), Rect2(540,140,172,20),
	Rect2(752,124,150,36), Rect2(946,108,104,52), Rect2(1090,140,350,20),
]
# x, patrol radius (zero = sentry). Floor height is derived, never eyeballed.
const POSTS := [Vector2i(142,14), Vector2i(402,0), Vector2i(650,12),
	Vector2i(846,8), Vector2i(1254,0), Vector2i(1364,8)]
const START := Vector2(32,125)
const CHECK := Vector2(574,125)
const FINISH := 1406
var player: FeelPlayer
var guards: Array[PatrolEnemy] = []
var clear := false
var manual_paused := false
var ticks := 0
var retries := 0
var lit := false
var hud := Control.new()
var gauges := preload("res://scripts/runtime/health_gauges.gd").new()
var settings_menu: SettingsMenu
@onready var camera: Camera2D = $Camera2D

func _ready() -> void:
	process_physics_priority = FrameSnapshot.Phase.STAGE
	for deck: Rect2 in DECKS:
		_solid(deck)
	_solid(Rect2(-16,-80,16,240))
	_solid(Rect2(1440,-80,16,240))
	player = FeelPlayer.new()
	player.position = START
	player.fall_limit_y = 165
	add_child(player)
	player.add_child(Sensor.new())
	player.suppress_menu_close_inputs_until_released()
	player.respawned.connect(func(): retries += 1)
	for post in POSTS:
		for deck: Rect2 in DECKS:
			if post.x < deck.position.x or post.x >= deck.end.x:
				continue
			var guard := Guard.new()
			guard.position = Vector2(post.x, deck.position.y - Guard.SIZE.y / 2)
			guard.player = player
			guard.patrol_distance = post.y
			guard.sentry = post.y == 0
			add_child(guard)
			guards.append(guard)
			break
	$Interface.process_mode = Node.PROCESS_MODE_ALWAYS
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$Interface.add_child(hud)
	$Interface.add_child(gauges)
	settings_menu = SETTINGS_MENU.new()
	settings_menu.size = Vector2(240, 160)
	settings_menu.bind_settings(get_node("/root/SettingsService"))
	settings_menu.close_requested.connect(_close_settings_menu)
	$Interface.add_child(settings_menu)
	hud.draw.connect(_draw_hud)
	var view := preload("res://scripts/runtime/stage_view.gd").new()
	view.present.connect(_present)
	add_child(view)

func _solid(rect: Rect2) -> void:
	var body := StaticBody2D.new()
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	var collision := CollisionShape2D.new()
	collision.shape = shape
	body.position = rect.get_center()
	body.add_child(collision)
	add_child(body)

func _physics_process(_delta: float) -> void:
	if clear:
		return
	ticks += 1
	if player.death_ticks or not player.is_on_floor():
		return
	if not lit and player.position.x >= CHECK.x:
		lit = true
		player.spawn_point = CHECK
		get_node("/root/SoundService").play("relay")
	if player.position.x >= FINISH:
		clear = true
		player.process_mode = PROCESS_MODE_DISABLED
		for guard in guards:
			if is_instance_valid(guard):
				guard.process_mode = PROCESS_MODE_DISABLED
		for bolt in get_tree().get_nodes_in_group("scrap_projectile"):
			bolt.queue_free()

func _present() -> void:
	gauges.present(player)
	camera.position.x = roundf(clampf(player.position.x + 24, 120, 1320))
	queue_redraw()
	hud.queue_redraw()

func _open_settings_menu() -> void:
	manual_paused = true
	get_tree().paused = true
	settings_menu.open_menu()

func _close_settings_menu() -> void:
	manual_paused = false
	get_tree().paused = false
	if is_instance_valid(player):
		player.suppress_menu_close_inputs_until_released()

func _unhandled_input(event: InputEvent) -> void:
	if clear:
		if InputPrompts.is_result_retry(event):
			get_tree().reload_current_scene()
		elif event.is_action_pressed("pause") or event.is_action_pressed("ui_accept"):
			get_tree().change_scene_to_file("res://scenes/initial_menu.tscn")
		return
	if event.is_action_pressed("pause") and not event.is_echo():
		if is_instance_valid(settings_menu) and not settings_menu.is_menu_open():
			_open_settings_menu()
			get_viewport().set_input_as_handled()

func _draw() -> void:
	var left := camera.position.x - 120
	for i in 16:
		draw_rect(Rect2(left,i*8,240,8), Color("1d2350").lerp(Color("ff9a77"), i/15.0))
	draw_circle(Vector2(left+182,64),25,Color("ffda99"))
	for i in 12:
		var x := i*46 - int(left*0.15) + left - 40
		var h := 18 + (i*17)%36
		draw_rect(Rect2(x,114-h,32,h),Color("614770"))
		draw_rect(Rect2(x+5,100-h,4,16),Color("614770"))
		draw_rect(Rect2(x+5,100-h,4,2),Color("ffba73"))
		for n in 4:
			draw_rect(Rect2(x+4+n*6,120-h,3,2),Color("fdaf79"))
	draw_rect(Rect2(left,112,240,48),Color("31476d"))
	for i in 22:
		draw_rect(Rect2(left+(i*73+ticks/4)%240,113+(i*7)%45,10,1),Color("7a8db2"))
	for d: Rect2 in DECKS:
		draw_rect(d,Color("10192e"))
		draw_rect(Rect2(d.position,Vector2(d.size.x,3)),Color("72edda"))
		for x in range(int(d.position.x)+4,int(d.end.x)-9,14):
			draw_rect(Rect2(x,d.position.y+6,10,6),Color("344669"))
		for i in 3:
			var x := d.end.x - 18 + i*6
			draw_line(Vector2(x,d.position.y+7),Vector2(x+3,d.position.y+3),Color("ffb542"),2)
	for beacon in [CHECK.x, FINISH]:
		var light := Color("73ffcd") if (lit if beacon == CHECK.x else clear) else Color("ffcb67")
		draw_rect(Rect2(beacon-2,101,4,39),Color("172343"))
		draw_rect(Rect2(beacon,101,18,10),light)
		draw_rect(Rect2(beacon+4,105,9,2),Color("172343"))

func _draw_hud() -> void:
	UI.panel(hud,Rect2(4,4,232,18))
	UI.text(hud,"海堤接力",Vector2(10,17),10,UI.ACCENT)
	UI.text(hud,"%.1f s   %d m" % [ticks/60.0, ceili(maxf(0,FINISH-player.position.x)/16)],Vector2(142,17),9)
	if clear:
		UI.panel(hud,Rect2(28,48,184,64))
		UI.text(hud,"海堤接力完成",Vector2(44,68),12,UI.ACCENT)
		UI.text(hud,"用时 %.2f 秒    重试 %d 次" % [ticks/60.0,retries], Vector2(44,85),9)
		UI.text(hud,"%s 重开    %s 返回标题" % [InputPrompts.result_retry_label(),InputPrompts.result_title_label()],Vector2(44,101),9)
	elif player.position.x < 100:
		UI.text(hud,"向右到达灯塔    %s 暂停" % InputPrompts.label([&"pause"]),Vector2(12,38),9)
