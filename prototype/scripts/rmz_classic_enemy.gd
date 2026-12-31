class_name RmzClassicEnemy
extends CharacterBody2D

signal damaged(current: int, maximum: int, kind: String)
signal defeated(enemy: RmzClassicEnemy)

const LIBRARY := preload("res://scripts/rmz_classic_enemy_library.gd")
const PROJECTILE := preload("res://scripts/classic_enemy_projectile.gd")

enum Kind {
	PANTHEON_HUNTER,
	METTAUR,
	BATRING,
}

const ACTOR_IDS := [&"pantheon_hunter", &"mettaur", &"batring"]
const MAX_HP := [6, 4, 5]
const BODY_SIZES := [Vector2(18, 30), Vector2(18, 16), Vector2(22, 18)]
const CONTACT_SIZES := [Vector2(20, 31), Vector2(20, 17), Vector2(24, 20)]
const HUNTER_WALK_SPEED := 28.0
const HUNTER_SHOT_TICK := 20

@export var kind := Kind.PANTHEON_HUNTER
@export var initial_direction := -1
@export var patrol_distance := 42.0
@export_range(1, 16, 1) var contact_damage := 2
## Walking and standing speeds are world-space intents. move_and_slide() adds
## the floor's constant_linear_velocity (conveyor belts) on top of velocity, so
## grounded walkers subtract it to hold their patrol. Disable for an enemy that
## should deliberately ride a moving floor.
@export var hold_against_conveyors := true

var hp := 1
var direction := -1
var dead := false
var flash_ticks := 0
var defeat_ticks := 0
var animation_tick := 0
var current_submotion := -1
var state := &""
var state_ticks := 0
var hunter_size: Vector2 = BODY_SIZES[0]
var hunter_speed := 120.0
var hunter_rest := 75

func hunter_muzzle() -> Vector2:
	return Vector2(float(direction) * 13.0, -21.0) * hunter_size / BODY_SIZES[0]

func _body_size() -> Vector2:
	return hunter_size if kind == Kind.PANTHEON_HUNTER else BODY_SIZES[kind]

var cooldown_ticks := 0
var origin := Vector2.ZERO
var flight_velocity := Vector2.ZERO
var target: Node2D

# Other hunters commit to the attack as soon as they acquire the target.
var require_continuous_aim := false

var _motion: RmzSpriteMotion
var _body_collision: CollisionShape2D
var _contact_area: Area2D
var _contact_collision: CollisionShape2D
var _floor_probe: RayCast2D


func _ready() -> void:
	process_physics_priority = FrameSnapshot.Phase.ENEMY
	process_mode = Node.PROCESS_MODE_PAUSABLE
	collision_layer = 8
	collision_mask = 1
	motion_mode = CharacterBody2D.MOTION_MODE_GROUNDED
	floor_snap_length = 2.0
	direction = 1 if initial_direction >= 0 else -1
	hp = MAX_HP[kind]
	origin = global_position
	_build_collisions()
	add_to_group("enemy")
	add_to_group("damageable")
	match kind:
		Kind.PANTHEON_HUNTER:
			_set_state(&"patrol", 0, 9)
		Kind.METTAUR:
			_set_state(&"hidden", 40, 2)
		Kind.BATRING:
			_set_state(&"sleep", 0, 1)
	queue_redraw()


func _physics_process(delta: float) -> void:
	flash_ticks = maxi(0, flash_ticks - 1)
	cooldown_ticks = maxi(0, cooldown_ticks - 1)
	if dead:
		defeat_ticks -= 1
		queue_redraw()
		if defeat_ticks <= 0:
			queue_free()
		return
	for body in _contact_area.get_overlapping_bodies():
		if body is FeelPlayer and body.invulnerable_ticks == 0:
			_on_contact_body_entered(body)

	_resolve_target()
	match kind:
		Kind.PANTHEON_HUNTER:
			_update_hunter(delta)
		Kind.METTAUR:
			_update_mettaur(delta)
		Kind.BATRING:
			_update_batring(delta)
	animation_tick += 1
	if state_ticks > 0:
		state_ticks -= 1
	queue_redraw()


func set_player_target(player: Node2D) -> void:
	target = player


func take_damage(amount: int, _source_position: Vector2, kind_name: String = "hit") -> void:
	if dead or amount <= 0:
		return
	if kind == Kind.METTAUR and state == &"hidden":
		flash_ticks = 2
		return
	hp = maxi(0, hp - amount)
	flash_ticks = 5
	damaged.emit(hp, MAX_HP[kind], kind_name)
	if hp == 0:
		_begin_defeat()


func force_defeat() -> void:
	if dead:
		return
	hp = 0
	_begin_defeat()


func _hunter_has_target() -> bool:
	return _target_in_front(126.0, 42.0)


func _update_hunter(delta: float) -> void:
	velocity.y = minf(velocity.y + 900.0 * delta, 420.0)
	var walking := false
	if state == &"fire":
		velocity.x = _ground_velocity_x(0.0)
		# Keep floor compensation on the cancellation tick. After launch the
		# rest of the animation and its cooldown are unconditional.
		if state_ticks >= HUNTER_SHOT_TICK and require_continuous_aim and not _hunter_has_target():
			_set_state(&"patrol", 0, 9)
		elif state_ticks == HUNTER_SHOT_TICK:
			_spawn_projectile(Vector2(float(direction) * hunter_speed, 0), hunter_muzzle())
		elif state_ticks <= 0:
			cooldown_ticks = hunter_rest
			_set_state(&"patrol", 0, 9)
	else:
		if cooldown_ticks <= 0 and _hunter_has_target():
			_set_state(&"fire", 32, 0)
			return
		var offset := global_position.x - origin.x
		if (direction < 0 and offset <= -patrol_distance) or (direction > 0 and offset >= patrol_distance):
			_turn()
		_update_floor_probe()
		_floor_probe.force_raycast_update()
		if is_on_floor() and not _floor_probe.is_colliding():
			_turn()
		velocity.x = _ground_velocity_x(float(direction) * HUNTER_WALK_SPEED)
		walking = true
	var start_x := global_position.x
	move_and_slide()
	# Only a wall ahead reverses the walk. A belt can leave us touching a wall
	# behind us after an edge or endpoint turn; flipping back would face the wall.
	if is_on_wall() and get_wall_normal().x * float(direction) < 0.0:
		_turn()
	elif walking and hold_against_conveyors and is_on_floor() and (global_position.x - start_x) * float(direction) <= 0.0:
		# A belt that pushes us into a wall is stopped during move_and_slide()'s
		# separate platform step, which does not report is_on_wall(). No forward
		# progress while walking means the way ahead is blocked, so turn as well.
		_turn()


func _update_mettaur(delta: float) -> void:
	velocity.y = minf(velocity.y + 900.0 * delta, 420.0)
	velocity.x = _ground_velocity_x(0.0)
	move_and_slide()
	if state == &"hidden":
		if state_ticks <= 0 and _target_distance() <= 112.0:
			direction = -1 if target.global_position.x < global_position.x else 1
			_set_state(&"opening", 8, 3)
	elif state == &"opening" and state_ticks <= 0:
		_set_state(&"exposed", 44, 4)
	elif state == &"exposed":
		if state_ticks == 28:
			for vertical_speed in [-34.0, 0.0, 34.0]:
				_spawn_projectile(Vector2(float(direction) * 105.0, vertical_speed), Vector2(float(direction) * 10.0, -12.0))
		if state_ticks <= 0:
			_set_state(&"hidden", 55, 2)


func _update_batring(delta: float) -> void:
	if state == &"sleep":
		velocity = Vector2.ZERO
		if _target_distance() <= 100.0 and target.global_position.y > global_position.y:
			direction = -1 if target.global_position.x < global_position.x else 1
			_set_state(&"opening", 60, 2)
	elif state == &"opening" and state_ticks <= 0:
		var aim := (target.global_position + Vector2(0, -10) - global_position).normalized()
		flight_velocity = aim * 92.0
		_set_state(&"swoop", 86, 0)
	elif state == &"swoop":
		velocity = flight_velocity
		move_and_slide()
		if state_ticks <= 0 or is_on_wall():
			_set_state(&"return", 0, 3)
	elif state == &"return":
		var to_origin := origin - global_position
		if to_origin.length() <= 3.0:
			global_position = origin
			velocity = Vector2.ZERO
			_set_state(&"closing", 60, 4)
		else:
			velocity = to_origin.normalized() * 72.0
			move_and_slide()
	elif state == &"closing" and state_ticks <= 0:
		_set_state(&"sleep", 0, 1)


func _build_collisions() -> void:
	var body_shape := RectangleShape2D.new()
	body_shape.size = _body_size()
	_body_collision = CollisionShape2D.new()
	_body_collision.position = Vector2(0, -_body_size().y * 0.5) if kind != Kind.BATRING else Vector2.ZERO
	_body_collision.shape = body_shape
	add_child(_body_collision)

	_contact_area = Area2D.new()
	_contact_area.collision_layer = 16
	_contact_area.collision_mask = 2
	_contact_area.monitoring = true
	_contact_area.monitorable = false
	var contact_shape := RectangleShape2D.new()
	contact_shape.size = hunter_size + Vector2(2, 1) if kind == Kind.PANTHEON_HUNTER else CONTACT_SIZES[kind]
	_contact_collision = CollisionShape2D.new()
	_contact_collision.position = _body_collision.position
	_contact_collision.shape = contact_shape
	_contact_area.add_child(_contact_collision)
	_contact_area.body_entered.connect(_on_contact_body_entered)
	add_child(_contact_area)

	_floor_probe = RayCast2D.new()
	_floor_probe.enabled = kind != Kind.BATRING
	_floor_probe.collision_mask = 1
	_floor_probe.exclude_parent = true
	add_child(_floor_probe)
	_update_floor_probe()


func _set_state(next_state: StringName, ticks: int, submotion: int) -> void:
	state = next_state
	state_ticks = ticks
	_set_motion(submotion)


func _set_motion(submotion: int) -> void:
	if current_submotion == submotion:
		return
	current_submotion = submotion
	animation_tick = 0
	_motion = LIBRARY.load_motion(ACTOR_IDS[kind], submotion)


func _spawn_projectile(projectile_velocity: Vector2, offset: Vector2) -> void:
	var projectile := PROJECTILE.new() as ClassicEnemyProjectile
	projectile.velocity = projectile_velocity
	projectile.position = position + offset
	projectile.shooter = self
	get_parent().add_child(projectile)


func _resolve_target() -> void:
	if is_instance_valid(target):
		return
	var players := get_tree().get_nodes_in_group("player")
	if not players.is_empty():
		target = players[0] as Node2D


func _target_distance() -> float:
	return global_position.distance_to(target.global_position) if is_instance_valid(target) else INF


func _target_in_front(max_x: float, max_y: float) -> bool:
	if not is_instance_valid(target):
		return false
	var offset := target.global_position - global_position
	return absf(offset.x) <= max_x and absf(offset.y) <= max_y and signf(offset.x) == float(direction)


# Horizontal body velocity that yields `world_speed` after move_and_slide()
# carries us with the floor. get_platform_velocity() and is_on_floor() describe
# the contact found by the previous physics tick, which is also the platform
# move_and_slide() carries us with this tick, so the two cancel even on the tick
# that steps onto or off a belt. Patrol turns still use the world-space offset,
# so a blocked carry (a belt pushing into a wall) cannot accumulate either.
func _ground_velocity_x(world_speed: float) -> float:
	if hold_against_conveyors and is_on_floor():
		return world_speed - get_platform_velocity().x
	return world_speed


func _turn() -> void:
	direction *= -1
	_update_floor_probe()


func _update_floor_probe() -> void:
	if not is_instance_valid(_floor_probe):
		return
	_floor_probe.position = Vector2(float(direction) * (_body_size().x * 0.5 + 2.0), -2.0)
	_floor_probe.target_position = Vector2(0, 8.0)


func _begin_defeat() -> void:
	dead = true
	defeat_ticks = 18
	velocity = Vector2.ZERO
	_body_collision.set_deferred("disabled", true)
	_contact_collision.set_deferred("disabled", true)
	_contact_area.set_deferred("monitoring", false)
	defeated.emit(self)


func _on_contact_body_entered(body: Node2D) -> void:
	if not dead and body.has_method("take_damage"):
		body.call("take_damage", contact_damage, global_position, "enemy_contact")


func _draw() -> void:
	if dead:
		var elapsed := float(18 - defeat_ticks)
		for particle_index in 8:
			var angle := TAU * float(particle_index) / 8.0
			var point := Vector2.from_angle(angle) * elapsed * 0.55
			draw_rect(Rect2(point - Vector2.ONE, Vector2(2, 2)), Color("ff9a3d"), true)
		return
	if _motion == null:
		return
	var frame_tick := animation_tick
	if _motion.loop_start_tick < 0:
		frame_tick = mini(frame_tick, maxi(0, _motion.duration() - 1))
	var texture := _motion.texture_at_tick(frame_tick)
	if texture == null:
		return
	var modulate := Color(1.8, 1.8, 1.8) if flash_ticks > 0 and flash_ticks % 2 == 1 else Color.WHITE
	var facing := Vector2(float(direction * _motion.source_facing), 1.0)
	if kind == Kind.PANTHEON_HUNTER: facing *= hunter_size / BODY_SIZES[0]
	draw_set_transform(Vector2.ZERO, 0.0, facing)
	draw_texture(texture, -Vector2(_motion.pivot), modulate)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
