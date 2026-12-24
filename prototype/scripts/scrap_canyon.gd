extends Node2D

# 废料峡谷, the first main stage of the plan (README 9.4). Nine rooms in a row, each with one
# use of the magnets: scripts/canyon/rooms.gd holds the layout, this file runs it.
const UI := preload("res://scripts/ui_style.gd")
const Rooms := preload("res://scripts/canyon/rooms.gd")
const Room := preload("res://scripts/canyon/room.gd")
const Rail := preload("res://scripts/canyon/rail.gd")
const Relay := preload("res://scripts/canyon/relay.gd")
const Hauler := preload("res://scripts/canyon/hauler.gd")
const Turret := preload("res://scripts/canyon/turret.gd")
const Drone := preload("res://scripts/canyon/drone.gd")
const Behemoth := preload("res://scripts/canyon/behemoth.gd")
const Gharial := preload("res://scripts/canyon/gharial.gd")
const Sensor := preload("res://scripts/foundry_hurtbox.gd")
const Thing := preload("res://scripts/canyon/thing.gd")
const FAR := preload("res://assets/stages/ferric/map/far.png")
const MID := preload("res://assets/stages/ferric/map/mid.png")
const SCROLL := 44  # ticks from one room to the next
const TRACK := preload("res://assets/foundry/shift.ogg")
const BOSS_TRACK := preload("res://assets/foundry/overload.ogg")
# [who, line]. Zero and Ferric speak as in the boss study.
const TALK := {
	"start": [["Alouette", "身体工厂还在运转。磁极开关能控制轨道上的吊台。"]],
	"bypass": [["工人", "旁路接通了！我们还醒着，别让他们重铸……"], ["Zero", "上车。剩下的交给我。"]],
	"meet": [["Zero", "停线。里面还有醒着的人。"], ["Ferric", "出来时他们会一模一样，再没有谁会被挑出来。"]],
	"down": [["Ferric", "……那他们该怎么办？"], ["Zero", "让他们自己选。"]],
}
var player: FeelPlayer
var places := Rooms.places()
var rooms: Array[Room] = []
var index := -1
var pole := 1
var actors: Node2D  # of the current room, gone with it
var foes: Array[Node] = []
var rails: Array[PolarityAnchor] = []
var relays: Array[PolaritySwitch] = []
var things: Array[Thing] = []
var boss: Node2D
var freed := false  # the bypass of the station is on
var camp := 0  # room of the last checkpoint
var clear := false
var ticks := 0
var retries := 0
var defeated := 0
var moves := 0  # changes of pole
var hitstop := 0
var manual_paused := false
var passing := 0
var _pass := {}
var lines: Array = []
var line_ticks := 0
var said := {}
var hud := Control.new()
var gauges := preload("res://scripts/runtime/health_gauges.gd").new()
var settings_menu := SettingsMenu.new()
var music := AudioStreamPlayer.new()
var sky := Node2D.new()
@onready var camera: Camera2D = $Camera2D
@onready var sound := get_node("/root/SoundService")

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	process_physics_priority = FrameSnapshot.Phase.STAGE
	$World.process_mode = PROCESS_MODE_PAUSABLE
	sky.z_index = -20
	sky.draw.connect(_draw_sky)
	add_child(sky)
	for i in places.size():
		var room := Room.build(Rooms.LIST[i], places[i].position)
		$World.add_child(room)
		rooms.append(room)
	rooms[-2].way_out.kind = "boss"
	music.bus = &"Music"
	music.volume_db = -7
	music.process_mode = PROCESS_MODE_PAUSABLE
	add_child(music)
	player = FeelPlayer.new()
	player.process_mode = PROCESS_MODE_PAUSABLE
	player.position = places[0].position + Vector2(40, rooms[0].floor_in - 15)
	player.fall_limit_y = 100000
	player.z_index = 1
	$World.add_child(player)
	player.add_child(Sensor.new())
	player.suppress_menu_close_inputs_until_released()
	player.attack_landed.connect(_impact)
	player.respawned.connect(_retry)
	var view := preload("res://scripts/runtime/stage_view.gd").new()
	view.present.connect(_present)
	add_child(view)
	$Interface.process_mode = PROCESS_MODE_ALWAYS
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.draw.connect(_draw_hud)
	$Interface.add_child(hud)
	$Interface.add_child(gauges)
	settings_menu.size = Vector2(240, 160)
	settings_menu.bind_settings(get_node("/root/SettingsService"))
	settings_menu.close_requested.connect(_close_menu)
	$Interface.add_child(settings_menu)
	_enter(0)
	camera.position = _aim()
	say("start")

# --- rooms ------------------------------------------------------------------------------

func room() -> Dictionary:
	return Rooms.LIST[index]

func _enter(next: int) -> void:
	index = next
	if is_instance_valid(actors): actors.queue_free()
	for shot in get_tree().get_nodes_in_group("player_buster") + get_tree().get_nodes_in_group("scrap_projectile"): shot.queue_free()
	actors = Node2D.new()
	$World.add_child(actors)
	$World.move_child(player, -1)
	foes.clear()
	rails.clear()
	relays.clear()
	things.clear()
	boss = null
	var data := room()
	var at0 := places[index].position
	pole = data.pole
	rooms[index].way_in.wanted = false
	if rooms[index].way_out: rooms[index].way_out.wanted = false
	for track: Array in data.get("rails", []):
		var rail := Rail.make(at0 + track[0], at0 + track[1], pole)
		actors.add_child(rail)
		rails.append(rail)
	for at: Vector2 in data.get("relays", []):
		var relay := Relay.new()
		relay.position = at0 + at - Vector2(0, 14)
		relay.starting_polarity = pole
		relay.hung = data.get("hung", false) and not rooms[index]._cells.has(Vector2i(int(at.x) / 16, int(at.y) / 16))
		relay.polarity_requested.connect(_switch)
		actors.add_child(relay)
		relays.append(relay)
	for item: Array in data.get("things", []):
		var thing := Thing.new()
		thing.kind = item[0]
		thing.position = at0 + Vector2(item[1], item[2])
		thing.used = freed and thing.kind in ["bypass", "worker", "cart"]
		thing.touched.connect(_touch)
		actors.add_child(thing)
		things.append(thing)
	for item: Array in data.get("foes", []):
		var foe: PatrolEnemy = Hauler.new() if item[0] == "hauler" else Turret.new() if item[0] == "turret" else Drone.new()
		foe.player = player
		foe.patrol_distance = item[3]
		foe.position = at0 + Vector2(item[1], item[2] - (0 if item[0] == "drone" else 13 if item[0] == "hauler" else 14))
		foe.defeated.connect(func(_f: PatrolEnemy) -> void: defeated += 1)
		actors.add_child(foe)
		foes.append(foe)
	match data.get("boss", ""):
		"behemoth":
			boss = Behemoth.new()
			boss.position = at0 + Vector2(190, 92)
			boss.set_player_target(player)
			boss.configure_arena(at0.x + 42, at0.x + 198, false)
		"gharial":
			boss = Gharial.new()
			boss.player = player
			boss.position = at0
			boss.defeated.connect(_win)
	if boss: actors.add_child(boss)
	_play(BOSS_TRACK if boss else TRACK)

# Whether the way on is free, and what is still asked for.
func unlocked() -> bool:
	match room().get("lock", ""):
		"bypass": return freed
		"clear": return not is_instance_valid(boss) or boss.dead
	return true

func _switch(value: int) -> void:
	pole = value
	moves += 1
	for relay: PolaritySwitch in relays: relay.show_pole(pole)
	for rail in rails: rail.set_polarity(pole)
	for foe in foes:
		if not is_instance_valid(foe): continue
		if foe.has_method("flip"): foe.flip()
		if foe.has_method("attract"):
			for at: Vector2 in room().get("magnets", []) if pole == Rooms.RED else []: foe.attract(places[index].position + at)
			if pole != Rooms.RED: foe.release()
	if is_instance_valid(boss) and boss.has_method("apply_polarity"): boss.apply_polarity(pole)
	sound.play("relay")

func _touch(thing: Thing) -> void:
	match thing.kind:
		"checkpoint":
			camp = index
			player.spawn_point = thing.position - Vector2(0, 15)
			sound.play("pickup")
		"health":
			if player.hp == FeelTuning.MAX_HP: return
			player.heal(6)
			sound.play("pickup")
		"bypass":
			freed = true
			for other in things:
				if other.kind in ["worker", "cart"]: other.use()
			sound.play("clear")
			say("bypass")
		_: return
	thing.use()

# Back to the last checkpoint. The room starts over, with all that is in it.
func _retry() -> void:
	if clear: return
	if player.global_position != player.spawn_point: player.global_position = player.spawn_point
	retries += 1
	passing = 0
	hitstop = 0
	lines.clear()
	if boss_room(index) and said.has("meet"): said.meet = 2
	_enter(camp)
	for thing in things:
		if thing.kind == "checkpoint": thing.use()
	camera.position = _aim()

func boss_room(i: int) -> bool:
	return Rooms.LIST[i].get("boss", "") == "gharial"

# --- time -------------------------------------------------------------------------------

func _physics_process(_delta: float) -> void:
	if manual_paused or clear: return
	if hitstop > 0:
		player.buffer_hitstop_input()
		hitstop -= 1
		if hitstop == 0: get_tree().paused = false
		return
	ticks += 1
	line_ticks = maxi(0, line_ticks - 1)
	if line_ticks == 0 and not lines.is_empty():
		lines.pop_front()
		if not lines.is_empty(): line_ticks = _reading(lines[0])
	if passing:
		_pass_on()
		return
	if player.death_ticks: return
	var out := rooms[index].way_out
	var at := player.global_position - places[index].position
	if out:
		var close := absf(at.x - out.position.x) < 40 and absf(at.y + 15 - out.position.y) < 40
		out.wanted = unlocked() and close
		if out.open == Room.OPENING and at.x > places[index].size.x - 14 and not player.hurt_ticks: _pass_start()
	if boss_room(index): _meet()

func _pass_start() -> void:
	passing = SCROLL
	player.let_go()
	player.begin_door_2d(false)
	player.door_walk = true
	player.facing = 1
	var next := places[index + 1]
	_pass = {"from": player.global_position, "to": next.position + Vector2(36, rooms[index + 1].floor_in - 15), "eye": camera.position}
	_pass.look = _aim(index + 1, _pass.to)
	rooms[index + 1].way_in.wanted = true
	rooms[index + 1].way_in.open = Room.OPENING
	rooms[index + 1].way_in.shape.disabled = true
	rooms[index + 1].way_in.queue_redraw()
	if is_instance_valid(actors): actors.process_mode = PROCESS_MODE_DISABLED

func _pass_on() -> void:
	passing -= 1
	var f := 1.0 - passing / float(SCROLL)
	player.global_position = Vector2(lerpf(_pass.from.x, _pass.to.x, f), _pass.to.y if f > 0.3 else lerpf(_pass.from.y, _pass.to.y, f / 0.3))
	camera.position = (_pass.eye as Vector2).lerp(_pass.look, f).round()
	if passing: return
	player.end_door_2d()
	player.velocity = Vector2.ZERO
	_enter(index + 1)

# The two talk first. Any button skips it, and it is not played again after a retry.
func _meet() -> void:
	if not is_instance_valid(boss) or boss.st != "intro": return
	if not said.has("meet"): say("meet")
	if said.meet == 1:
		player.interaction_locked = true
		boss.t = mini(boss.t, Gharial.INTRO - 2)
		var inputs: FrameSnapshot = get_node("/root/FrameInput")
		if boss.t > 20 and (inputs.pressed(&"jump") or inputs.pressed(&"main_attack") or inputs.pressed(&"sub_attack")): lines.clear()
		if not lines.is_empty(): return
		said.meet = 2
		player.interaction_locked = false
		player.suppress_menu_close_inputs_until_released()
	if boss.t < Gharial.INTRO - 60: boss.t = Gharial.INTRO - 60

func _win() -> void:
	clear = true
	music.stop()
	player.interaction_locked = true
	sound.play("clear")
	hud.queue_redraw()

func _impact(label: String) -> void:
	hitstop = maxi(hitstop, FeelTuning.hitstop_for(label))
	get_tree().paused = true
	sound.play("impact")

func say(key: String) -> void:
	if said.has(key): return
	said[key] = 1
	lines = TALK[key].duplicate()
	line_ticks = _reading(lines[0])

func _reading(line: Array) -> int:
	return 70 + line[1].length() * 5

func _play(track: AudioStream) -> void:
	if music.stream == track: return
	music.stream = track
	(track as AudioStreamOggVorbis).loop = true
	if DisplayServer.get_name() != "headless": music.play()

# --- view -------------------------------------------------------------------------------

func _aim(i := index, at := Vector2.INF) -> Vector2:
	var area := places[i]
	if at == Vector2.INF: at = player.global_position
	var inner := area.size - Vector2(240, 160)
	return area.position + Vector2(120, 80) + Vector2(
		clampf(at.x + (24 if player.facing > 0 else -8) - area.position.x - 120, 0, maxf(0, inner.x)),
		clampf(at.y + 24 - area.position.y - 80, 0, maxf(0, inner.y))).round()

func _present() -> void:
	if not passing:
		var goal := _aim()
		camera.position.x = roundf(move_toward(camera.position.x, goal.x, maxf(4, absf(player.velocity.x) / 60 + 1.5)))
		camera.position.y = roundf(move_toward(camera.position.y, goal.y, maxf(3, absf(player.velocity.y) / 60 + 1)))
	camera.offset = Vector2.ZERO
	if is_instance_valid(boss) and boss.get("shake"): camera.offset = Vector2((1 if boss.shake % 4 < 2 else -1) * (2 if boss.shake > 8 else 1), 0)
	if is_instance_valid(boss) and not boss.dead:
		# Not `boss is ScrapBehemoth`: that keeps every script from being freed at exit.
		if boss_room(index): gauges.present(player, boss.hp, Gharial.MAX_HP)
		else: gauges.present(player, boss.hp, ScrapBehemoth.MAX_HP, boss.armor_plates)
	else: gauges.present(player)
	sky.queue_redraw()
	hud.queue_redraw()

func _draw_sky() -> void:
	var corner := camera.position - Vector2(120, 80)
	for layer: Array in [[FAR, 0.12], [MID, 0.35]]:
		var x := -fposmod(corner.x * layer[1], 480.0)
		while x < 240:
			sky.draw_texture(layer[0], corner + Vector2(roundf(x), 0))
			x += 480

func hint() -> String:
	var data := room()
	if data.has("lock") and unlocked(): return data.get("hint_after", "前路已开   →")
	var tip: String = data.hint
	if data.name == "单轨吊台" and moves: tip = data.hint_after
	if data.name == "车间闸口" and player.global_position.y < places[index].position.y + 112: tip = data.hint_after
	return tip.format({"shot": InputPrompts.label([player.action_for_weapon("buster")])})

func _draw_hud() -> void:
	if clear:
		UI.panel(hud, Rect2(22, 34, 196, 88))
		UI.text(hud, "废料峡谷   /   任务完成", Vector2(36, 54), 12, UI.ACCENT)
		UI.text(hud, "身体工厂改为自愿维修站。", Vector2(36, 70), 9)
		UI.text(hud, "用时 %02d:%02d    击破 %d    重试 %d" % [ticks / 3600, ticks / 60 % 60, defeated, retries], Vector2(36, 87), 9)
		UI.text(hud, "%s 重开    %s 返回标题" % [InputPrompts.result_retry_label(), InputPrompts.result_title_label()], Vector2(36, 110), 9)
		return
	hud.draw_rect(Rect2(0, 0, 240, 16), Color("0c1329ed"))
	UI.text(hud, "%d  %s" % [index + 1, room().name], Vector2(26, 12), 9)
	if not room().get("relays", []).is_empty():
		UI.text(hud, "磁极 " + ("> 吸 <" if pole == Rooms.RED else "< 斥 >"), Vector2(170, 12), 9, Color("ff7a68") if pole == Rooms.RED else Color("6cb8ff"))
	if not lines.is_empty():
		hud.draw_rect(Rect2(22, 18, 196, 27), Color("0c1329f2"))
		hud.draw_rect(Rect2(22, 18, 2, 27), UI.ACCENT)
		UI.text(hud, lines[0][0], Vector2(29, 29), 8, UI.ACCENT)
		UI.text(hud, lines[0][1], Vector2(29, 40), 8, UI.TEXT, 186)
		return
	var tip := hint()
	if tip.is_empty() or passing: return
	var w := UI.FONT.get_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
	hud.draw_rect(Rect2(116 - w / 2, 18, w + 8, 13), Color("11172ddd"))
	UI.text(hud, tip, Vector2(120 - w / 2, 28), 8, Color("ffeca5"))

# --- menu -------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if manual_paused: return
	if clear:
		if InputPrompts.is_result_retry(event):
			get_tree().paused = false
			get_tree().reload_current_scene()
		elif event.is_action_pressed("pause") or event.is_action_pressed("ui_accept"):
			get_tree().paused = false
			get_tree().change_scene_to_file("res://scenes/initial_menu.tscn")
	elif event.is_action_pressed("pause") and not event.is_echo():
		manual_paused = true
		get_tree().paused = true
		settings_menu.open_menu()
		get_viewport().set_input_as_handled()

func _close_menu() -> void:
	manual_paused = false
	get_tree().paused = hitstop > 0
	player.suppress_menu_close_inputs_until_released()
