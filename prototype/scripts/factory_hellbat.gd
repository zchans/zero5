extends CharacterBody2D

signal defeated(boss: Node)

const Frames := preload("res://scripts/runtime/hellbat_frames.gd")
const MAX_HP := 36
const FIRST_LOCK := 66
const FIRST_SHOT := 94
const SECOND_LOCK := 96
const SECOND_SHOT := 114
const DASH_WARNING := 144
const DASH_START := 180
const RECOVERY := 216
const CONTACT_RESUMES := 258
const CYCLE := 276
const SPREAD := [-0.34, 0.0, 0.34]
const WARNING := Color("ffaf48")
const OPENING := Color("63e6ca")
var art := Frames.new()
var player: FeelPlayer
var hp := MAX_HP
var tick := 0
var flash := 0
var start_x := 216.0
# The highest point of its flight is 26 px above this, the start of a dash at it.
var ground_y := 141.0
var dash := 160.0
# The second phase adds a volley. The boss of the factory enters it by itself at half of
# its health, one of a level when an event says so.
var phase := 1
var own_phases := true
var facing := -1
var track := 4
var frame := 0
var shot_tick := 0
var aim := Vector2.ZERO
var _body_shape: CollisionShape2D
var _contact_shape: CollisionShape2D

func _ready() -> void:
	process_physics_priority = FrameSnapshot.Phase.ENEMY
	collision_layer = 8
	collision_mask = 0
	add_to_group("damageable")
	var shape := RectangleShape2D.new()
	shape.size = Vector2(30,56)
	_body_shape = CollisionShape2D.new()
	_body_shape.shape = shape
	_body_shape.position.y = -30
	add_child(_body_shape)
	var touch := Area2D.new()
	touch.collision_layer = 16
	touch.collision_mask = 0
	touch.set_meta("contact",3)
	# Wings remain vulnerable to attacks. Only the low core deals dash damage.
	_contact_shape = CollisionShape2D.new()
	_contact_shape.shape = shape.duplicate()
	_contact_shape.position = _body_shape.position
	touch.add_child(_contact_shape)
	add_child(touch)

var dead: bool:
	get: return hp == 0

func recovering() -> bool:
	return tick >= RECOVERY and tick < CONTACT_RESUMES

func can_touch() -> bool:
	return hp > 0 and tick > 30 and not recovering()

func take_damage(amount: int, _source: Vector2, _kind: String) -> void:
	if flash or not hp: return
	hp = maxi(0,hp-amount)
	flash = 8
	if hp == 0:
		shot_tick = 0
		if is_instance_valid(_body_shape):
			_body_shape.set_deferred("disabled", true)
		if is_instance_valid(_contact_shape):
			_contact_shape.set_deferred("disabled", true)
		clear_room_projectiles(get_parent())
		defeated.emit(self)
	queue_redraw()

# The boss and its shots share the room created by RepairLab. An isolated
# boss can also be unattached, or live directly beside its shots under root.
static func clear_room_projectiles(room: Node, include_player := false) -> void:
	if not is_instance_valid(room) or not room.is_inside_tree(): return
	var recurse := room != room.get_tree().root
	for shot: Area2D in room.find_children("*", "Area2D", recurse, false):
		var enemy := shot.is_in_group(&"scrap_projectile")
		if not enemy and not (include_player and shot.is_in_group(&"player_buster")):
			continue
		shot.visible = false
		shot.process_mode = PROCESS_MODE_DISABLED
		shot.remove_from_group(&"scrap_projectile" if enemy else &"player_buster")
		if shot is ScrapProjectile:
			shot._expire()
		else:
			shot.set_deferred("monitoring", false)
			shot.queue_free()

func _physics_process(_delta: float) -> void:
	if not hp: return
	flash = maxi(0,flash-1)
	tick += 1
	track = 4
	frame = tick % 50
	if tick < FIRST_LOCK:
		position.y = ground_y - 26*sin(tick*PI/FIRST_LOCK)
	elif tick < DASH_WARNING:
		track = 8
		frame = tick - FIRST_LOCK
		# Crossing half health late cannot introduce an unannounced volley.
		if tick == FIRST_LOCK or (tick == SECOND_LOCK and (phase == 2 or own_phases and hp <= MAX_HP / 2)):
			shot_tick = FIRST_SHOT if tick == FIRST_LOCK else SECOND_SHOT
			aim = (position + _muzzle()).direction_to(player.position)
		if tick == shot_tick:
			_volley()
			shot_tick = 0
	elif tick < DASH_START:
		track = 9
		frame = tick - DASH_WARNING
	elif tick < RECOVERY:
		if tick == DASH_START:
			_contact_shape.shape.size = Vector2(30, 30)
			_contact_shape.position.y = -17
		track = 19
		frame = tick - DASH_START
		position.x = lerpf(start_x, start_x + facing * dash, frame / float(RECOVERY - DASH_START - 1))
	elif tick == RECOVERY:
		_contact_shape.shape.size = Vector2(30, 56)
		_contact_shape.position.y = -30
		start_x = position.x
		facing *= -1
	elif tick >= CYCLE:
		tick = 0
	queue_redraw()

func _muzzle() -> Vector2:
	return Vector2(facing * 18, -30)

func _volley() -> void:
	for angle in SPREAD:
		var shot := ScrapProjectile.new()
		shot.position = position + _muzzle()
		shot.velocity = aim.rotated(angle) * 104
		shot.projectile_gravity = 0
		shot.set_meta(&"shooter", self)
		get_parent().add_child(shot)
		shot.collision_mask = 1

func _draw() -> void:
	if hp == 0: return
	draw_set_transform(Vector2.ZERO,0,Vector2(-facing,1))
	draw_texture(art.pose(track,frame),-Vector2(Frames.PIVOT),Color(2,2,2) if flash > 3 else Color.WHITE)
	draw_set_transform(Vector2.ZERO)
	if shot_tick:
		# Converging sparks show the actual three firing directions, in world space.
		var radius := 12 + (shot_tick - tick) * 0.5
		for angle in SPREAD:
			var at := (_muzzle() + aim.rotated(angle) * radius).round()
			draw_rect(Rect2(at - Vector2(2,2), Vector2(5,5)), Color("381f36"))
			draw_rect(Rect2(at - Vector2.ONE, Vector2(3,3)), WARNING)
			draw_rect(Rect2(at, Vector2.ONE), Color.WHITE)
	elif track == 9:
		for i in 14:
			var x := facing * (12 * i + frame % 12)
			draw_rect(Rect2(x,-16,6,2), WARNING)
	elif recovering():
		# The contracting bar ends on the last safe tick.
		var width := ceili(28.0 * (CONTACT_RESUMES - tick) / (CONTACT_RESUMES - RECOVERY))
		draw_rect(Rect2(-14,-3,28,3), Color("102136"))
		draw_rect(Rect2(-14,-3,width,2), OPENING)
