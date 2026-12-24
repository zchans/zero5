extends Node2D

const Route := preload("res://scripts/runtime/stage_route.gd")
const Factory := preload("res://scripts/runtime/factory_zones.gd")
const Map := preload("res://scripts/runtime/factory_map.gd")
const Passage := preload("res://scripts/runtime/factory_passage.gd")
const UI := preload("res://scripts/ui_style.gd")
const Hellbat := preload("res://scripts/factory_hellbat.gd")
const Backdrop := preload("res://scripts/runtime/factory_backdrop.gd")
const LevelProps := preload("res://scripts/runtime/level_props.gd")
const SETTINGS_MENU := preload("res://scripts/settings_menu.gd")
const TRACK := preload("res://assets/foundry/shift.ogg")
const BOSS_TRACK := preload("res://assets/foundry/overload.ogg")
# Former layout of the zone data, for tests that still index it.
static var PADS := Factory.old_parts("pads")
static var PATROLS := Factory.old_parts("guards")
# Zones to play, in order. Set another route before the stage enters the tree.
var route := Route.new(Factory.SPECS)
var map := Map.new()
var player: FeelPlayer
var boss: Hellbat
var world: Node2D
var machinery: Node2D
var backdrop := Backdrop.new()
# One for each way out of the zone. `passage` is the first of them, which also has the
# entry, until the player opens a door or ends the stage: then it is that one.
var passages: Array[Passage] = []
var props_runtime := LevelProps.new()
var passage: Passage
var came := {}  # the way into the zone, see stage_route.gd
var door_art := Passage.Door.new()
var belt_ticks := 0
var clear := false
var _retrying := false
var manual_paused := false
var hud := Control.new()
var gauges := preload("res://scripts/runtime/health_gauges.gd").new()
var settings_menu: SettingsMenu
var leave_name := "标题"
var layer := 2
var zone := 0
var elapsed := 0
var retries := 0
var gate_ticks := 0
# When a landing is out of sight, the view runs ahead of the falling player.
# From the middle of the view it is 80 px to either edge. The status bar takes
# 16 and the falling sprite 28 above the player's centre, so 36 are left. A floor
# shows two pixel rows once it lies 80 - 15 - 2 below a standing centre.
const LOOK_AHEAD := 36.0
const LANDING_IN_VIEW := 63.0
const LOOK_STEP := 4.0
const VIEW_STEP := 8.0
var followed_y := 0.0
var cut_view := true
# Door crossing: the game pauses, the leaf opens, the camera scrolls into the
# next map while the player walks through, the leaf closes, control returns.
enum Door2D { NONE, OPEN, SCROLL, CLOSE }
const SCROLL_SPEED := 4.0
const TIP_X := 100.0
# Half width of an internal drop.
const WARP_REACH := 20
var door_phase := Door2D.NONE
var door_tick := 0
var scroll_ticks := 0
var scroll_from := Vector2.ZERO
var scroll_to := Vector2.ZERO
var walk_from := Vector2.ZERO
var walk_to := Vector2.ZERO
var old_world: Node2D
var old_size := Vector2i.ZERO
var music := AudioStreamPlayer.new()

@onready var camera: Camera2D = $Camera2D

func _ready() -> void:
	process_physics_priority = FrameSnapshot.Phase.STAGE
	music.bus = &"Music"
	music.volume_db = -8
	add_child(music)
	$Interface.process_mode = Node.PROCESS_MODE_ALWAYS
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$Interface.add_child(hud)
	$Interface.add_child(gauges)
	settings_menu = SETTINGS_MENU.new()
	settings_menu.size = Vector2(240, 160)
	settings_menu.bind_settings(get_node("/root/SettingsService"))
	settings_menu.close_requested.connect(_close_settings_menu)
	settings_menu.leave = _leave
	settings_menu.leave_name = leave_name
	$Interface.add_child(settings_menu)
	hud.draw.connect(_draw_hud)
	var view := preload("res://scripts/runtime/stage_view.gd").new()
	view.present.connect(_present)
	add_child(view)
	if _open(): _enter(0)
	else: set_physics_process(false)

# Whether there is a route that can be played.
func _open() -> bool:
	for problem in route.problems: push_error("Stage route: " + problem)
	if route.problems.is_empty() and not _missing_art(): return true
	_invalid_data()
	return false

# The local material that the zones of this route need and that is not there.
func _missing_art() -> String:
	var zones := range(route.size())
	if zones.any(func(i): return route.ways(i).any(func(way): return Passage.is_door(way.kind))) and not door_art.read(): return "门"
	if zones.any(func(i): return not route.zone(i).guards.is_empty()) and not Map.Guard.load_frames(): return "守卫"
	return ""

# Puts the player into a zone, at the end of the way that leads there.
func _enter(index: int, from_x := -1.0, keep_old := false, by := {}) -> void:
	camera.offset = Vector2.ZERO
	camera.limit_left = 0
	camera.limit_top = 0
	zone = index
	came = by if by else route.way_in(zone)
	var here := route.zone(zone)
	var is_retry := _retrying
	props_runtime.bind_session(get_node_or_null("/root/SessionService"), route.title)
	props_runtime.begin_zone(here, is_retry)
	# Zones that follow the player's height do not use the floor.
	layer = _floor_at(came.arrives.y - 15) if here.floors else 2
	gate_ticks = 0
	belt_ticks = 0
	clear = false
	_retrying = false
	cut_view = true
	boss = null
	door_phase = Door2D.NONE
	door_tick = 0
	if old_world:
		old_world.free()
		old_world = null
	if keep_old:
		old_world = world
	elif world:
		world.free()
	world = Node2D.new()
	add_child(world)
	if not map.decode(here):
		_invalid_data()
		return
	var scenery := Sprite2D.new()
	scenery.texture = ImageTexture.create_from_image(map.image)
	scenery.centered = false
	world.add_child(scenery)
	# Loops run on belt_ticks. The wheels draw behind the map image, so opaque
	# tiles always cover them; the vent draws with the machinery.
	backdrop = Backdrop.new(here.loop)
	if backdrop.kind == Backdrop.Kind.WHEELS:
		var rear := Node2D.new()
		rear.show_behind_parent = true
		# Bind the loop itself, so this layer keeps the state it was made with.
		rear.draw.connect(_draw_wheels.bind(rear, backdrop))
		scenery.add_child(rear)
		backdrop.canvas = rear
	map.build(world)
	passages.clear()
	for way: Dictionary in route.ways(zone) if route.ways(zone) else [{}]:
		passages.append(Passage.new())
		passages[-1].setup(map.size, zone, came if passages.size() == 1 else {}, way, from_x, door_art)
		world.add_child(passages[-1])
	passage = passages[0]
	camera.offset.x = passage.camera_shift()
	machinery = Node2D.new()
	machinery.draw.connect(_draw_machinery.bind(scenery.texture))
	world.add_child(machinery)
	if backdrop.kind == Backdrop.Kind.VENT: backdrop.canvas = machinery
	for spec in here.pads:
		var pad := OneWayPlatform.new()
		pad.position = Vector2(spec[0],spec[1]+3)
		pad.platform_size.x = spec[2]
		world.add_child(pad)
	for spec in here.ladders:
		var ladder := ClimbLadder.new()
		ladder.position = Vector2(spec[0],spec[1])
		ladder.height = spec[2]
		world.add_child(ladder)
	props_runtime.build(world, here)
	player = FeelPlayer.new()
	player.position = came.arrives-Vector2(0,15)
	props_runtime.apply_spawn(player)
	world.add_child(player)
	if passage.side > 0: player.facing = -1
	_disarm()
	player.fall_limit_y = map.size.y+20
	player.add_child(preload("res://scripts/foundry_hurtbox.gd").new())
	player.suppress_menu_close_inputs_until_released()
	player.respawned.connect(_retry)
	if from_x >= 0 and Passage.is_door(passage.incoming):
		# _scroll places the player in the seam and walks it in.
		passage.entry_open = true
	for spec in here.guards: _add_guard(spec)
	if here.boss and not _add_boss(here.boss.at): return _invalid_data()
	if boss or not music.playing: _play(BOSS_TRACK if boss else TRACK)
	_room_limits()
	_present()
	queue_redraw()

# `spec` is like GUARD of stage_zone.gd.
func _add_guard(spec: Dictionary) -> RmzClassicEnemy:
	var guard := preload("res://scripts/factory_guard.gd").new()
	guard.position = spec.at
	guard.patrol_distance = spec.patrol
	guard.set_meta(&"id", spec.id)
	world.add_child(guard)
	guard.set_player_target(player)
	guard.cooldown_ticks = spec.cooldown
	return guard

# Whether its material is there. `at` is its origin, `id` its name in a level.
func _add_boss(at: Vector2, id := "") -> bool:
	boss = Hellbat.new()
	if not boss.art.read():
		boss.free()
		return false
	boss.player = player
	boss.position = at
	boss.start_x = at.x
	boss.set_meta(&"id", id)
	world.add_child(boss)
	return true

func _play(track: AudioStream) -> void:
	music.stream = track
	music.stream.loop = true
	if DisplayServer.get_name() != "headless": music.play()

# Where the player ends up after the stage.
func _leave() -> void:
	get_tree().change_scene_to_file("res://scenes/initial_menu.tscn")

func _invalid_data() -> void:
	push_error("Repair Factory data incomplete")
	process_mode = PROCESS_MODE_DISABLED
	_leave.call_deferred()

func _retry() -> void:
	_retrying = true
	gate_ticks = 0
	retries += 1
	_enter.call_deferred(zone, -1.0, false, came)

# Whether an exit is kept shut, by its gate or by guards.
func _locked(out := passage) -> bool:
	var gate: String = out.way.get("gate", "style")
	if gate != "style": return gate == "shut"
	return out.outgoing == Passage.Kind.LOCK and _guarded()

# Whether there is somebody left to beat in the room.
func _guarded() -> bool:
	return get_tree().get_first_node_in_group("enemy") != null

# What goes on in a room besides, once a tick before the exits are looked at. The rooms of
# the factory have nothing of that kind.
func _events() -> void: pass

# Who arrives in front of an exit does not leave through it at once.
func _disarm() -> void:
	for out in passages:
		if out.way: out.armed = not Passage.mouth(out.way, out.width).has_point(player.position + Vector2(0,15))

func _physics_process(_delta: float) -> void:
	if clear: return
	elapsed += 1
	if door_phase != Door2D.NONE:
		_door_step()
		return
	belt_ticks += 1
	if not player.death_ticks and not _retrying: _events()
	if clear: return
	var feet := player.position+Vector2(0,15)
	var panning := passage.arrival > 0 and passage.pan_distance > 0
	for out in passages: out.update_gate(feet, _locked(out))
	if panning: camera.offset.x = passage.camera_shift()
	if player.door_2d and passage.opening == 0 and passage.arrival == 0:
		player.end_door_2d()
	if player.death_ticks:
		passage.opening = 0
		gate_ticks = 0
		return
	for rect in map.hazards:
		if rect.has_point(feet):
			player.kill()
			return
	if route.zone(zone).boss:
		if not _retrying and boss.hp == 0:
			_finish_stage()
		return
	var warp := route.zone(zone).warp
	if warp and absf(feet.x - warp[0].x) < WARP_REACH and absf(feet.y - warp[0].y) <= 1 and player.is_on_floor():
		player.position = warp[1]-Vector2(0,15)
		player.velocity = Vector2.ZERO
		cut_view = true
		return
	var out := _reached()
	if out < 0:
		gate_ticks = 0
	elif Passage.is_door(passages[out].outgoing) and passages[out].way.to != zone:
		# Touching the leaf pauses the room. Only the player keeps processing,
		# for its door pose and the retry key.
		passage = passages[out]
		player.begin_door_2d(not player.is_on_floor())
		_hold(world, true)
		door_phase = Door2D.OPEN
		_door_step()
	else:
		gate_ticks += 1
		if gate_ticks == Passage.HOLD: _cross.call_deferred(world.get_instance_id(), out)

# The exit that the player is at, or -1.
func _reached() -> int:
	for i in passages.size():
		if passages[i].reached(player): return i
	return -1

func _finish_stage() -> void:
	clear = true
	Hellbat.clear_room_projectiles(world, true)
	_hold(world, true)
	player.process_mode = PROCESS_MODE_DISABLED
	music.stop()
	hud.queue_redraw()

func _door_step() -> void:
	match door_phase:
		Door2D.OPEN:
			if passage.opening < passage.open_ticks():
				passage.advance_opening()
			gate_ticks = passage.opening
			if passage.opening == passage.open_ticks():
				_scroll.call_deferred(world.get_instance_id())
		Door2D.SCROLL:
			door_tick += 1
			var t := float(door_tick) / scroll_ticks
			player.position = walk_from.lerp(walk_to, t)
			camera.position = scroll_from.lerp(scroll_to, t).round()
			if door_tick == scroll_ticks:
				door_phase = Door2D.CLOSE
				door_tick = 0
				_room_limits()
				player.door_walk = false
				passage.entry_open = false
				passage.closing = passage.art.tracks[Passage.Door.CLOSE].size()
				passage.queue_redraw()
		Door2D.CLOSE:
			passage.closing -= 1
			passage.queue_redraw()
			if passage.closing == 0:
				_finish_door()

# The next map is built at the origin; the map being left moves to its far
# side of the seam, so both share one door while the camera crosses it.
func _scroll(source_id: int) -> void:
	if source_id != world.get_instance_id() or door_phase != Door2D.OPEN or gate_ticks == 0: return
	if passage.last:
		_finish_stage()
		return
	var left_world := world
	var left_passage := passage
	var left_player := player
	old_size = map.size
	var from_player := player.position
	var from_camera := camera.get_screen_center_position()
	var airborne := player.door_airborne
	# Next-map coordinates of the map being left: its exit seam meets x = 0
	# on the next map's entry floor.
	var spawn: Vector2 = left_passage.way.arrives
	var shift := Vector2(0, spawn.y) - left_passage.exit_seam()
	_enter(left_passage.way.to, from_player.x - from_camera.x + 120, true, left_passage.way)
	left_world.position = shift
	left_passage.show_exit = false
	left_passage.queue_redraw()
	player.begin_door_2d(airborne)
	player.facing = 1
	# Same pose on both sides of the seam.
	player.run_gait_tick = left_player.run_gait_tick
	# This deferred handoff needs only one active player and reset listener.
	left_player.free()
	_hold(world, true)
	walk_from = from_player + shift
	walk_to = Vector2(spawn.x, walk_from.y)
	player.position = walk_from
	player.door_walk = true
	# Target first, with the new room's own limits; then open the view to both maps.
	scroll_to = _camera_target(Vector2(walk_to.x, spawn.y - 15))
	camera.limit_left = mini(camera.limit_left, int(shift.x))
	camera.limit_top = mini(0, int(shift.y))
	camera.limit_bottom = maxi(map.size.y, int(shift.y) + old_size.y)
	scroll_from = (from_camera + shift).round()
	camera.position = scroll_from
	scroll_ticks = maxi(1, ceili(scroll_from.distance_to(scroll_to) / SCROLL_SPEED))
	door_phase = Door2D.SCROLL
	door_tick = 0

# Pause a map while a door is crossed. Many actors pick their own process mode,
# so each is held and restored; only the player keeps running for its pose
# and the retry key.
func _hold(root: Node, held: bool) -> void:
	if root == player:
		root.process_mode = Node.PROCESS_MODE_PAUSABLE if held else Node.PROCESS_MODE_INHERIT
		return
	if held and not root.has_meta(&"door_mode"):
		root.set_meta(&"door_mode", root.process_mode)
		root.process_mode = Node.PROCESS_MODE_DISABLED
	elif not held and root.has_meta(&"door_mode"):
		root.process_mode = root.get_meta(&"door_mode")
		root.remove_meta(&"door_mode")
	for child in root.get_children():
		_hold(child, held)

func _finish_door() -> void:
	if old_world:
		old_world.queue_free()
		old_world = null
		queue_redraw()
	_room_limits()
	door_phase = Door2D.NONE
	_hold(world, false)
	player.end_door_2d()
	gate_ticks = 0

func _cross(source_id: int, out := 0) -> void:
	# A retry can invalidate a queued crossing during the same physics tick.
	if source_id != world.get_instance_id() or player.death_ticks or passages[out].locked: return
	var way := passages[out].way
	if gate_ticks != Passage.HOLD: return
	if way.to < 0:
		passage = passages[out]
		_finish_stage()
	elif way.to == zone:
		# To another place of the same zone, which stays as it is.
		player.let_go()
		player.position = way.arrives - Vector2(0,15)
		player.velocity = Vector2.ZERO
		cut_view = true
		gate_ticks = 0
		_disarm()
	else:
		var screen_x := player.position.x - camera.get_screen_center_position().x + 120
		_enter(way.to, screen_x, false, way)

func _camera_target(pos: Vector2) -> Vector2:
	return Vector2(clampf(pos.x,camera.limit_left+120,camera.limit_right-120),clampf(pos.y,80,map.size.y-80)).round()

# The view stops at the map's own edge. A door's wall column is split between
# two maps, so a room shows only its half of the wall and the door; both halves
# are in view only while the camera scrolls across the seam.
func _room_limits() -> void:
	camera.limit_left = 0
	camera.limit_top = 0
	var view_right := route.zone(zone).view_right
	camera.limit_right = view_right if view_right else map.size.x
	camera.limit_bottom = map.size.y

func _follow() -> void:
	var held := player.ladder != null or player.is_on_floor()
	var landing := INF if held or player.velocity.y <= 0 else _landing_ahead()
	var floors := route.zone(zone).floors
	var y := _floor_view(landing) if floors else _fall_view(landing)
	var target := _camera_target(Vector2(player.position.x, y))
	if floors: target.x = maxf(target.x, floors[layer] + 120)
	# Grabbing a ladder moves the player up to 8 px onto its axis in one tick.
	if not cut_view and absf(target.x - camera.position.x) <= 8:
		target.x = move_toward(camera.position.x, target.x, 2 if player.ladder else 5)
	camera.position = target
	cut_view = false

# Where the player's centre comes to rest if it keeps its present course, or INF.
# Looking straight down would find a ledge only once the player is above it.
func _landing_ahead() -> float:
	var space := get_world_2d().direct_space_state
	var at := player.position
	var speed := player.velocity
	# A wall stops the player, but a held direction resumes where the wall ends.
	if not speed.x: speed.x = player.horizontal_input_axis * player.air_move_speed
	var wall := KinematicCollision2D.new()
	while at.y < map.size.y:
		var step := speed / FeelTuning.PHYSICS_FPS
		speed.y = minf(speed.y + FeelTuning.GRAVITY / FeelTuning.PHYSICS_FPS, FeelTuning.MAX_FALL_SPEED)
		if step.x and player.test_move(Transform2D(0, at), Vector2(step.x, 0), wall):
			step.x = wall.get_travel().x
		at.x += step.x
		# The body is 14 px wide on a wall and 15 elsewhere. Wider rays would run
		# inside the wall and stop at every tile.
		for x in [-7, 0, 7]:
			var feet := at + Vector2(x, 15)
			var hit := space.intersect_ray(PhysicsRayQueryParameters2D.create(feet, feet + Vector2(0, step.y), 1))
			# A ray that starts on the seam of two tiles reports no normal there.
			if hit and hit.normal.y < 0: return hit.position.y - 15
		at.y += step.y
	return INF

# The view follows the player's height. In a long fall it runs ahead, stops where
# it will rest after the landing, and lets the player catch up.
func _fall_view(landing: float) -> float:
	var y := _camera_target(player.position).y
	if cut_view:
		followed_y = y
		return y
	var ahead := camera.position.y - followed_y
	var goal := 0.0
	# A level jump rises 52 px, so its own landing never counts as out of view.
	if landing != INF and (ahead >= 1 or landing - y > LANDING_IN_VIEW):
		var rest := minf(landing, map.size.y - 80)
		goal = clampf(rest - y, 0, maxf(0, player.position.y + LOOK_AHEAD - y))
	# Ease the lead in. It may shrink as fast as the player falls, which holds the
	# view still. Giving it up moves the view back by no more than LOOK_STEP.
	var fall := y - followed_y
	var gain := clampf(minf(1 + minf(ahead, goal - ahead)/4, VIEW_STEP - fall), 1, LOOK_STEP)
	ahead = clampf(goal, ahead - maxf(0, LOOK_STEP + fall), ahead + gain)
	followed_y = y
	return y + ahead

# Frames whole floors, 160 px apart.
func _floor_view(landing: float) -> float:
	var y := player.position.y
	var ladder := player.ladder != null
	if landing != INF: layer = _floor_at(landing)
	elif ladder or player.is_on_floor(): layer = _floor_at(y)
	var goal := layer*160.0 + 80
	var step := 6.0
	if ladder:
		# Move only with the climb, from one floor's view to the other. A jump
		# from the lower floor grabs at most 20 px above the ladder's foot.
		var top: float = player.ladder.position.y - 15
		var foot: float = player.ladder.position.y + player.ladder.height - 20
		var upper := _floor_at(top)*160.0 + 80
		goal = remap(clampf(y, top, foot), top, foot, upper, upper + 160)
		step = LOOK_STEP
	elif landing != INF:
		goal = minf(goal, maxf(camera.position.y, y + LOOK_AHEAD))
		step = VIEW_STEP
	return goal if cut_view else move_toward(camera.position.y, goal, step)

func _floor_at(y: float) -> int:
	return clampi(floori((y + 12)/160), 0, route.zone(zone).floors.size() - 1)

func _present() -> void:
	if not player: return
	if is_instance_valid(boss) and not clear:
		gauges.present(player, boss.hp, Hellbat.MAX_HP)
	else:
		gauges.present(player)
	# Clearing the boss takes the player's body out of the physics space.
	if door_phase == Door2D.NONE and player.death_ticks == 0 and not clear:
		_follow()
	# Cull belts and loops against this frame's view, not the last one.
	camera.force_update_scroll()
	var view := Rect2(camera.get_screen_center_position() - Vector2(120,80), Vector2(240,160))
	for belt in map.belts:
		if belt.advance(belt_ticks, view):
			machinery.queue_redraw()
	props_runtime.advance(belt_ticks, view)
	if backdrop.advance(belt_ticks, view):
		backdrop.canvas.queue_redraw()
	hud.queue_redraw()

func _draw() -> void:
	# Both foreground maps have transparent tiles. Keep the old wall in its
	# own coordinate system until the camera leaves the seam.
	if old_world:
		draw_set_transform(old_world.position)
		_draw_wall(old_size)
		draw_set_transform(Vector2.ZERO)
	_draw_wall(map.size)

func _draw_wall(size: Vector2i) -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("17243a"))
	for x in range(0,size.x,48):
		draw_rect(Rect2(x,0,44,size.y),Color("233448"))
		for y in range(0,size.y,32):
			draw_rect(Rect2(x+4,y,36,28),Color("1c2c40"))
			draw_rect(Rect2(x+6,y+2,12,2),Color("395565"))

func _draw_wheels(target: CanvasItem, loop: Backdrop) -> void:
	loop.draw_wheels(target)

func _draw_machinery(atlas: Texture2D) -> void:
	for belt in map.belts:
		belt.draw(machinery, atlas)
	# Both mouths of an internal drop use the same illuminated rim.
	for mouth: Vector2 in route.zone(zone).warp:
		var rim := mouth-Vector2(WARP_REACH,3)
		machinery.draw_rect(Rect2(rim,Vector2(WARP_REACH*2,3)),UI.ACCENT)
		for dx in [0,WARP_REACH*2-4]:
			machinery.draw_rect(Rect2(rim+Vector2(dx,-6),Vector2(4,6)),UI.EDGE)
			machinery.draw_rect(Rect2(rim+Vector2(dx,-6),Vector2(4,2)),UI.ACCENT)
	if backdrop.kind == Backdrop.Kind.VENT: backdrop.draw_vent(machinery)

# Wordings from fullest to shortest; the top bar shows the first that fits.
func _tips() -> Array[String]:
	for out in passages:
		if not out.near_exit: continue
		if out.way.get("gate") == "shut": return ["这个出口封闭着", "封闭"]
		if _locked(out): return ["击破守卫开门"]
		if out.last: return ["出口就在前面", "出口"]
		if out.way.to == zone: return ["通往本区另一处", "通往别处"]
		var next := route.zone(out.way.to).name
		match out.outgoing:
			Passage.Kind.LADDER: return ["上行至" + next]
			Passage.Kind.DROP: return ["下行至" + next]
			Passage.Kind.BEND: return ["向左进" + next]
			Passage.Kind.BOSS: return ["首领门 · " + next]
			_: return ["通往" + next]
	var keys := {"up": InputPrompts.label([&"move_up"]), "down": InputPrompts.label([&"move_down"]), "jump": InputPrompts.label([&"jump"])}
	var tips: Array[String] = []
	for wording: String in route.zone(zone).hint(player.position, layer):
		tips.append(wording.format(keys))
	if tips: return tips
	if passages.any(func(out: Passage) -> bool: return out.way.get("gate", "style") == "style" and _locked(out)): return ["击破守卫解锁"]
	return ["向右前进"]

func _title() -> String:
	return "%02d/%02d %s" % [zone+1,route.size(),route.zone(zone).name]

func _draw_hud() -> void:
	if not player: return
	hud.draw_rect(Rect2(0,0,240,16),Color("091527ed"))
	UI.text(hud,_title(),Vector2(5,12),9,UI.ACCENT,TIP_X-9)
	var back := "%s 暂停" % InputPrompts.label([&"pause"])
	var back_x := 236.0-ceilf(UI.width_of(back,9))
	var room := back_x-TIP_X-4
	UI.text(hud,UI.fit(_tips(),room,9),Vector2(TIP_X,12),9,UI.TEXT,room)
	UI.text(hud,back,Vector2(back_x,12),9,UI.MUTED)
	if clear:
		UI.panel(hud,Rect2(34,46,172,68))
		var result := route.title + "通关"
		UI.text(hud,result,Vector2(maxf(40,119-ceilf(UI.width_of(result,12)/2)),65),12,UI.ACCENT,160)
		UI.text(hud,"用时 %02d:%02d    重试 %d" % [elapsed/3600,elapsed/60%60,retries],Vector2(64,83),9)
		var choices := "%s 重试    %s 返回%s" % [InputPrompts.result_retry_label(),InputPrompts.result_title_label(),leave_name]
		UI.text(hud,choices,Vector2(minf(64,202-ceilf(UI.width_of(choices,9))),101),9)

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
			_leave()
		return
	if not is_instance_valid(player):
		if event.is_action_pressed("pause"):
			_leave()
		return
	if event.is_action_pressed("pause") and not event.is_echo() and door_phase == Door2D.NONE:
		if is_instance_valid(settings_menu) and not settings_menu.is_menu_open():
			_open_settings_menu()
			get_viewport().set_input_as_handled()

func _exit_tree() -> void:
	props_runtime.cleanup_on_exit()
	music.stop()
