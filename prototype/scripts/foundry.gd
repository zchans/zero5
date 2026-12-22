extends Node2D

const UI := preload("res://scripts/ui_style.gd")
const Art := preload("res://scripts/foundry_art.gd")
const Boar := preload("res://scripts/foundry_boar.gd")
const Guard := preload("res://scripts/foundry_enemy.gd")
const Sensor := preload("res://scripts/foundry_hurtbox.gd")
const Progress := preload("res://scripts/foundry_progress.gd")
const SECTORS := ["落日装卸场", "磁轨吊桥", "冷却管廊", "高架控制室", "熔流转运", "炉心回路", "检修通道", "压铸车间"]
const COMMANDS := ["攻击蓝色开关，接通磁轨", "向右越过吊桥", "越过熔沟，前往上层", "按 {up} 爬梯，击中高处开关", "搭乘移动平台越过熔池", "接通最后一座磁轨", "补给后向右进入车间", "红灯起跳，停机时反击"]
const RELAY_POINTS := [Vector2(206,126),Vector2(831,56),Vector2(1258,126)]
const GATE_X := [452,936,1440]
const ARENA := 1680
var player: FeelPlayer
var boss: ScrapBehemoth
var art := Art.new()
var hud := Control.new()
var gauges := preload("res://scripts/runtime/health_gauges.gd").new()
var settings_menu := SettingsMenu.new()
var overlay := CollisionDebugOverlay.new()
var gates: Array[RoomDoor] = []
var shuttle: MovingPlatform
var switches: Array[PolaritySwitch] = []
var rails: Array[PolarityAnchor] = []
var checkpoints: Array[Checkpoint] = []
var guards: Array[PatrolEnemy] = []
var supplies: Array[Node] = []
var relays := 0
var taken := 0
var defeated := 0
var ticks := 0
var checkpoint_index := 0
var hitstop_ticks := 0
var manual_paused := false
var in_arena := false
var clear := false
var finish_delay := 0
var message := ""
var message_ticks := 0
var sector := 0
var spark_ticks := 0
var spark_position := Vector2.ZERO
var music := AudioStreamPlayer.new()
var save_ok := true
@onready var camera: Camera2D = $Camera2D
@onready var session := get_node("/root/SessionService")
@onready var sound := get_node("/root/SoundService")

func _ready() -> void:
	process_physics_priority = FrameSnapshot.Phase.STAGE
	process_mode = Node.PROCESS_MODE_ALWAYS
	$World.process_mode = Node.PROCESS_MODE_PAUSABLE
	$Actors.process_mode = Node.PROCESS_MODE_PAUSABLE
	art.z_index = -10
	$World.add_child(art)
	Boar.prepare_frames()
	music.bus = &"Music"
	music.stream = preload("res://assets/foundry/shift.ogg")
	music.stream.loop = true
	music.volume_db = -7
	music.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(music)
	if DisplayServer.get_name() != "headless" and not session.pending_restore.get("world", {}).get("clear", false):
		music.play()
	_build_route()
	player = FeelPlayer.new()
	player.position = Vector2(Progress.SPAWNS[0],125)
	player.fall_limit_y = 172
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	$Actors.add_child(player)
	player.add_child(Sensor.new())
	player.suppress_menu_close_inputs_until_released()
	player.attack_landed.connect(_impact)
	_spawn_guards()
	var view := preload("res://scripts/runtime/stage_view.gd").new()
	view.present.connect(_present)
	add_child(view)
	add_child(overlay)
	overlay.bind_player(player)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.draw.connect(_draw_hud)
	$Interface.add_child(hud)
	$Interface.add_child(gauges)
	settings_menu.size = Vector2(240,160)
	settings_menu.bind_settings(get_node("/root/SettingsService"))
	settings_menu.close_requested.connect(_close_menu)
	$Interface.add_child(settings_menu)
	session.register_stage.call_deferred(self)
	_notify("切断熔炉供能  /  启动三座磁轨", 110)

func _build_route() -> void:
	for pair in [[0,292],[394,578],[638,1040],[1190,1290],[1386,1920]]:
		_solid(Rect2(pair[0],140,pair[1]-pair[0],20))
	# Keep wall jumps inside the camera and prevent climbing over a locked gate.
	_solid(Rect2(0,-16,1920,16),false)
	_solid(Rect2(-16,-80,16,240),false)
	_solid(Rect2(1920,-80,16,240),false)
	_solid(Rect2(647,98,37,8),true,true)
	_solid(Rect2(137,91,54,8),true,true)
	_solid(Rect2(699,70,159,8),true,true)
	_solid(Rect2(1054,61,46,8),true,true)
	_solid(Rect2(1503,98,43,8),true,true)
	for pair in [[292,394],[578,638],[1040,1190],[1290,1386]]:
		var pit := Rect2(pair[0],151,pair[1]-pair[0],19)
		art.pits.append(pit)
		var lava := Area2D.new()
		lava.collision_layer = 16
		lava.collision_mask = 0
		lava.position = pit.get_center() + Vector2(0,1)
		lava.set_meta("furnace",true)
		_shape(lava,pit.size-Vector2(4,2))
		$World.add_child(lava)
	var ladder := ClimbLadder.new()
	ladder.position = Vector2(728,70)
	ladder.height = 70
	$World.add_child(ladder)
	shuttle = MovingPlatform.new()
	shuttle.position = Vector2(1064,122)
	shuttle.travel = Vector2(100,-24)
	shuttle.platform_size = Vector2(46,8)
	shuttle.speed = 44
	$World.add_child(shuttle)
	for i in 3:
		var gate := RoomDoor.new()
		gate.position = Vector2(GATE_X[i],60)
		gate.door_size = Vector2(12,160)
		$World.add_child(gate)
		gates.append(gate)
		var relay := PolaritySwitch.new()
		relay.position = RELAY_POINTS[i]
		relay.starting_polarity = -1
		relay.polarity_requested.connect(_activate.bind(i))
		$Actors.add_child(relay)
		switches.append(relay)
		var rail := PolarityAnchor.new()
		rail.position = [Vector2(344,130),Vector2(893,104),Vector2(1338,118)][i]
		rail.platform_size = Vector2(52,8)
		rail.starting_polarity = -1
		rail.blue_target_offset = Vector2(0,54 if i != 1 else -66)
		rail.red_target_offset = Vector2.ZERO
		$World.add_child(rail)
		rails.append(rail)
		var point := Checkpoint.new()
		point.position = Vector2(Progress.SPAWNS[i+1],125)
		point.trigger_size = Vector2(16,300)
		point.activated.connect(_mark.bind(i+1))
		$Actors.add_child(point)
		checkpoints.append(point)
	for pos in [Vector2(164,79),Vector2(795,56),Vector2(1077,47),Vector2(1525,84),Vector2(1620,130)]:
		var item: Node2D
		if pos.x == 1620:
			item = BreakableCrate.new()
			item.drop_health = 8
			item.broken.connect(_take.bind(supplies.size()))
		else:
			item = SupplyPickup.new()
			item.kind = SupplyPickup.Kind.CRYSTAL if pos.x < 1500 else SupplyPickup.Kind.HEALTH
			item.amount = 1 if pos.x < 1500 else 6
			item.body_entered.connect(_collect.bind(supplies.size()))
		item.position = pos
		$Actors.add_child(item)
		supplies.append(item)

func _shape(body: CollisionObject2D, size: Vector2) -> CollisionShape2D:
	var shape := RectangleShape2D.new()
	shape.size = size
	var collision := CollisionShape2D.new()
	collision.shape = shape
	body.add_child(collision)
	return collision

func _solid(rect: Rect2, paint := true, one_way := false) -> void:
	var body := StaticBody2D.new()
	body.position = rect.get_center()
	body.collision_layer = 1
	body.collision_mask = 0
	_shape(body,rect.size).one_way_collision = one_way
	if one_way:
		body.add_to_group("one_way_platform")
	$World.add_child(body)
	if paint:
		art.floors.append(rect)

# Stable save bit, x, floor y, patrol radius. Retire bits 3, 6, 7 without
# shifting old saves. Keep the ladder approach and the final rail landings clear.
const GUARDS := [
	Vector4i(0,121,140,27), Vector4i(1,433,140,6), Vector4i(2,556,140,0),
	Vector4i(5,810,70,8), Vector4i(4,918,140,0), Vector4i(8,1505,140,18),
]

func _spawn_guards() -> void:
	for entry in GUARDS:
		var guard := Guard.new()
		guard.player = player
		guard.position = Vector2(entry.y, entry.z - Guard.SIZE.y / 2)
		guard.patrol_distance = entry.w
		guard.sentry = entry.w == 0
		guard.defeated.connect(_on_defeated.bind(entry.x))
		$Actors.add_child(guard)
		guards.append(guard)

func _collect(body: Node2D, index: int) -> void:
	if body == player and not player.death_ticks:
		_take(index)

func _take(index: int) -> void:
	taken |= 1 << index

func _on_defeated(_guard: PatrolEnemy, index: int) -> void:
	defeated |= 1 << index
	sound.play("impact")

func _activate(_polarity: int, index: int) -> void:
	if index < relays:
		switches[index].set_polarity(1)
		return
	if index > relays or absf(player.position.x - RELAY_POINTS[index].x) > 145:
		switches[index].set_polarity(-1)
		return
	relays += 1
	_power(index)
	sound.play("relay")
	_notify("磁轨已接通   %d / 3" % relays, 66)

func _power(index: int) -> void:
	var relay := switches[index]
	relay.set_polarity(1)
	relay.set_deferred("collision_layer", 0)
	rails[index].set_polarity(1)
	gates[index].open_door()

func _mark(_point: Node, _actor: Node2D, _spawn: Vector2, index: int) -> void:
	checkpoint_index = index
	_lock_previous_points()
	sound.play("pickup")
	_notify("检查点   %d / 3" % index, 75)

func _lock_previous_points() -> void:
	for i in checkpoint_index:
		checkpoints[i].active = true
		checkpoints[i].queue_redraw()

# Inventory survives retry, so its pickup mask must advance with it.
func sync_inventory(world: Dictionary) -> void:
	world.taken = taken
	world.ticks = ticks

func capture_progress() -> Dictionary:
	return {"relays": relays, "taken": taken, "defeated": defeated, "ticks": ticks, "clear": clear}

func restore_progress(data: Dictionary) -> void:
	taken = int(data.taken)
	defeated = int(data.defeated)
	ticks = int(data.ticks)
	relays = int(data.relays)
	checkpoint_index = relays
	_lock_previous_points()
	for i in relays:
		_power(i)
	for i in guards.size():
		if defeated & (1 << GUARDS[i].x):
			guards[i].queue_free()
	for i in supplies.size():
		if taken & (1 << i):
			supplies[i].queue_free()
	camera.position.x = clampf(Progress.SPAWNS[checkpoint_index],120,1800)
	_notify("检查点已恢复", 65)
	if data.clear:
		clear = true
		_show_results()

func _physics_process(_delta: float) -> void:
	if manual_paused:
		return
	if hitstop_ticks > 0:
		player.buffer_hitstop_input()
		hitstop_ticks -= 1
		if hitstop_ticks == 0:
			get_tree().paused = false
		return
	if clear:
		if finish_delay > 0:
			finish_delay -= 1
			if finish_delay == 0:
				_show_results()
		hud.queue_redraw()
		return
	ticks += 1
	message_ticks = maxi(0,message_ticks-1)
	spark_ticks = maxi(0,spark_ticks-1)
	sector = clampi(floori(player.position.x / 240),0,7)
	if not in_arena and player.position.x >= ARENA+24 and relays == 3 and not player.death_ticks:
		_start_fight()

func _present() -> void:
	if in_arena and is_instance_valid(boss) and not clear:
		gauges.present(player, boss.hp, ScrapBehemoth.MAX_HP, boss.armor_plates)
	else:
		gauges.present(player)
	var target := 1800.0 if in_arena else clampf(player.position.x+24,120,1800)
	camera.position.x = roundf(move_toward(camera.position.x,target,9))
	art.scroll = roundi(camera.position.x)-120
	art.tick = ticks
	art.queue_redraw()
	hud.queue_redraw()
	queue_redraw()

func _start_fight() -> void:
	in_arena = true
	music.stream = preload("res://assets/foundry/overload.ogg")
	music.stream.loop = true
	if DisplayServer.get_name() != "headless":
		music.play()
	_solid(Rect2(ARENA-12,-80,12,220))
	for projectile in get_tree().get_nodes_in_group("scrap_projectile"):
		projectile.queue_free()
	boss = Boar.new()
	boss.position = Vector2(1865,126)
	boss.set_player_target(player)
	boss.configure_arena(1706,1894,false)
	boss.defeated.connect(_victory)
	$Actors.add_child(boss)
	_notify("废铁巨兽   /   躲开冲锋，趁停机反击", 105)

func _victory(_boss: ScrapBehemoth) -> void:
	clear = true
	music.stop()
	finish_delay = 55
	player.interaction_locked = true
	player.invulnerable_ticks = 120
	for projectile in get_tree().get_nodes_in_group("scrap_projectile"):
		projectile.queue_free()
	sound.play("clear")
	session.capture_checkpoint()
	save_ok = session.last_error.is_empty()

func _show_results() -> void:
	gauges.hide()
	music.stop()
	finish_delay = 0
	get_tree().paused = true
	hud.queue_redraw()

func _impact(label: String) -> void:
	spark_position = player.position + Vector2(player.facing * 21,-5)
	spark_ticks = 7
	hitstop_ticks = maxi(hitstop_ticks,FeelTuning.hitstop_for(label))
	get_tree().paused = true
	sound.play("impact")

func _draw() -> void:
	# Light the actual path of the overhead carrier and the three relay cables.
	var origin := Vector2(1064,122)
	draw_dashed_line(origin, origin+shuttle.travel, Color("f9b963a0"),1,4)
	for i in 3:
		if absf(RELAY_POINTS[i].x-camera.position.x) > 300:
			continue
		var powered := i < relays
		var light := Color("79fdda") if powered else Color("ffbb53")
		var start: Vector2 = RELAY_POINTS[i] + Vector2(0,-18)
		var end := Vector2(GATE_X[i],start.y)
		draw_dashed_line(start,end,Color(light,0.55),1,3)
		var marker := start.lerp(end, fmod(ticks/110.0,1.0))
		draw_rect(Rect2(marker.round(),Vector2(3,2)),light)
		if not powered:
			var y := -5 if ticks%36 < 18 else -7
			draw_colored_polygon(PackedVector2Array([start+Vector2(-4,y),start+Vector2(4,y),start+Vector2(0,y+4)]),light)
	if spark_ticks:
		for i in 6:
			var dir := Vector2.RIGHT.rotated(i*TAU/6)
			draw_line(spark_position+dir*(8-spark_ticks),spark_position+dir*(13-spark_ticks),Color("ffe695"),1)

func _notify(text: String, duration: int) -> void:
	message = text
	message_ticks = duration

func _unhandled_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo() or manual_paused:
		return
	if clear:
		if finish_delay:
			return
		# Retry first: it may be rebound to Enter or Space, which are also ui_accept.
		if event.is_action_pressed("main_attack") or event.is_action_pressed("reset_lab"):
			get_tree().paused = false
			get_tree().reload_current_scene()
		elif event.is_action_pressed("jump") or event.is_action_pressed("ui_accept") or event.is_action_pressed("pause"):
			get_tree().paused = false
			get_tree().change_scene_to_file("res://scenes/initial_menu.tscn")
		return
	if event.is_action_pressed("toggle_hitboxes"):
		overlay.toggle()
	elif event.is_action_pressed("pause"):
		_open_menu()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready() and not clear and not manual_paused and get_tree().current_scene == self:
		_open_menu()

func _open_menu() -> void:
	manual_paused = true
	get_tree().paused = true
	settings_menu.open_menu()

func _close_menu() -> void:
	manual_paused = false
	get_tree().paused = hitstop_ticks > 0
	player.suppress_menu_close_inputs_until_released()

func _draw_hud() -> void:
	if clear and not finish_delay:
		_draw_results()
		return
	hud.draw_rect(Rect2(0,0,240,17),Color("0c1329ed"))
	UI.text(hud,"%02d  %s" % [sector+1,SECTORS[sector]],Vector2(8,12),9)
	UI.text(hud,"磁轨 %d/3" % relays,Vector2(176,12),8,UI.ACCENT)
	if in_arena and is_instance_valid(boss):
		if boss.current_state == ScrapBehemoth.State.RECOVER:
			UI.text(hud,"核心暴露",Vector2(101,30),9,UI.ACCENT)
	if not in_arena or message_ticks > 0:
		var tip: String = message if message_ticks > 0 else COMMANDS[sector].format({"up": InputPrompts.label([&"move_up"])})
		if not message_ticks and sector == 1 and player.position.x > 401:
			tip = "前方检查点   →"
		if not message_ticks and relays < 3 and player.position.x > RELAY_POINTS[relays].x + 18:
			tip = "←  返回击中蓝色开关"
		if not message_ticks and sector in [0,3,5] and relays > [0,3,5].find(sector):
			tip = "磁轨已接通   →"
		var w := UI.FONT.get_string_size(tip,HORIZONTAL_ALIGNMENT_LEFT,-1,8).x
		hud.draw_rect(Rect2(116-w/2,19,w+8,13),Color("11172ddd"))
		UI.text(hud,tip,Vector2(120-w/2,29),8,Color("ffeca5"))

func _draw_results() -> void:
	hud.draw_rect(Rect2(0,0,240,160),Color("090d21c9"))
	UI.panel(hud, Rect2(18,17,204,126))
	hud.draw_rect(Rect2(18,17,204,2), UI.ACCENT)
	UI.text(hud,"磁轨熔炉   /   任务完成", Vector2(34,41),13,UI.ACCENT)
	UI.text(hud,"三座磁轨已接通，熔炉已停机。",Vector2(34,59),9)
	var count := 0
	for i in guards.size():
		count += (defeated >> GUARDS[i].x) & 1
	UI.text(hud,"用时   %02d:%02d     击破   %d/%d" % [ticks/3600,ticks/60%60,count,guards.size()],Vector2(34,81),9)
	UI.text(hud,"水晶   %d/3" % session.crystals,Vector2(34,98),9,Color("ffcd78"))
	UI.text(hud,"已保存" if save_ok else "保存失败",Vector2(151,98),8,UI.MUTED)
	hud.draw_line(Vector2(33,110),Vector2(204,110),UI.EDGE)
	var title := InputPrompts.label([&"jump",&"ui_accept",&"pause"],[&"main_attack",&"reset_lab"])
	UI.text(hud,"%s  返回标题      %s  再挑战" % [title,InputPrompts.label([&"main_attack",&"reset_lab"])],Vector2(34,130),9)
