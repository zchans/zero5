class_name FeelPlayer
extends CharacterBody2D

signal health_changed(current: int, maximum: int)
signal telemetry_updated(data: Dictionary)
signal attack_landed(label: String)
signal respawned()
signal died()
# Where the damage came from, so that a playtest can name its source.
signal hurt(amount: int, source_position: Vector2, kind: String)

@export var fall_limit_y := 240.0
var water_sources: Array[Node] = []
static var _shared_ladder_effects: Dictionary = {}
static var _shared_zero_sprites: PrivateZeroSpriteSet
static var _shared_combat_assets: RmzCombatAssetLibrary
var _ladder_effects: Dictionary = {}
var ladder: Node2D
var ladder_tick := 0
var ladder_submotion := 1
var ladder_transition_ticks := 0
var ladder_detach_ticks := 0
var jump_dash_window := 0
var interaction_locked := false
var door_2d := false
var door_airborne := false
# The stage walks the player through an open door. Otherwise the pose holds
# while the game is paused for the door.
var door_walk := false
var _drop_platforms: Array[PhysicsBody2D] = []
var _drop_ticks := 0
const MOTIONS := preload("res://scripts/rmz_zero_motion_library.gd")

const T := preload("res://scripts/feel_tuning.gd")
const BUSTER_SHOT := preload("res://scripts/buster_shot.gd")
const PRIVATE_ZERO_SPRITES := preload("res://scripts/private_zero_sprite_set.gd")
const COMBAT_ASSET_LIBRARY := preload("res://scripts/rmz_combat_asset_library.gd")
const SABER_HITBOXES := preload("res://scripts/rmz_saber_hitbox_library.gd")
const PRIVATE_ACTOR_LOCAL_ORIGIN := Vector2(2, 12)
const PRIVATE_BODY_PIVOT := Vector2i(50, 72)
const PRIVATE_SOURCE_FACING_LEFT := -1


class AfterimageSample:
	extends RefCounted

	var world_position := Vector2.ZERO
	var facing := 1
	var action_state := "idle"
	var animation := "idle"
	var animation_frame := 0
	var physics_frame := 0
	var frame_texture: Texture2D
	var age_ticks := 0


var spawn_point := Vector2.ZERO
var facing := 1
var state := "idle"
var hp := T.MAX_HP

var coyote_ticks := 0
var jump_assist_store: GameSettingsStore
var jump_buffer_ticks := 0
var dash_ticks := 0
var dash_cooldown_ticks := 0
var loadout_switch_cooldown_ticks := 0
var wall_regrab_lock_ticks := 0
var hurt_ticks := 0
var invulnerable_ticks := 0
var death_ticks := 0
var air_jumps_remaining := 0
var _auto_recover_ticks := 0
var buster_cooldown_ticks := 0
var _buster_buffer_ticks := 0
var _hitstop_presses: Dictionary[StringName, bool] = {}
var _cut_jump_next_tick := false
var _resume_pending := false
var _menu_held: Array[StringName] = []
var air_move_speed := T.RUN_SPEED
var run_start_ticks := 0
var previous_axis := 0.0
var horizontal_input_axis := 0.0
var _horizontal_input_priority := 0
var _jump_includes_dash := false
var _left_input_was_pressed := false
var _right_input_was_pressed := false
var run_gait_tick := 0
var run_gait_active := false
var wall_jump_direction := 0
var wall_contact_ticks := 0
var last_wall_normal := Vector2.ZERO
var wall_visual_kind := ""
var wall_visual_tick := 0

var saber_pending := false
var saber_hold_ticks := 0
var air_saber_phase := ""
var combo_index := -1
var combo_queued := false
var saber_attack_family := ""
var attack_data: Dictionary = {}
var attack_tick := 0
var attack_hit_ids: Dictionary = {}
var saber_visual_kind := ""
var saber_visual_tick := 0
var saber_visual_ticks_remaining := 0
var buster_visual_motion_kind := ""
var buster_visual_tick := 0
var buster_visual_ticks_remaining := 0
var buster_pending := false
var buster_hold_ticks := 0

var _collision: CollisionShape2D
var _body_shape: RectangleShape2D
var _dash_shape_active := false
var _private_zero_sprites: PrivateZeroSpriteSet
var _combat_assets: RmzCombatAssetLibrary
var using_original_zero_sprites := false
var dash_jump_trail_active := false
var afterimages: Array[AfterimageSample] = []
var _trail_sample_cooldown := 0
var _moved_as_ground_dash_this_tick := false
var _moved_distance_this_tick := 0.0
var _wall_visual_started_this_tick := false


@onready var _inputs: FrameSnapshot = get_node("/root/FrameInput")

func _ready() -> void:
	process_physics_priority = FrameSnapshot.Phase.PLAYER
	for effect: String in ["saber_ladder", "saber_ladder_charge"]:
		var path := "res://assets_local/zero_mmz3/ladder_effects/" + effect + ".res"
		if not ResourceLoader.exists(path):
			path = path.trim_suffix(".res") + ".tres"
		if not _shared_ladder_effects.has(effect) and ResourceLoader.exists(path):
			_shared_ladder_effects[effect] = load(path)
	_ladder_effects = _shared_ladder_effects
	spawn_point = global_position
	jump_assist_store = get_node_or_null("/root/SettingsService") as GameSettingsStore
	collision_layer = 2
	collision_mask = 1 | 16
	floor_snap_length = 2.0
	floor_max_angle = deg_to_rad(48.0)
	motion_mode = CharacterBody2D.MOTION_MODE_GROUNDED
	_body_shape = RectangleShape2D.new()
	_body_shape.size = Vector2(15, 30)
	_collision = CollisionShape2D.new()
	_collision.shape = _body_shape
	add_child(_collision)
	if _shared_zero_sprites == null:
		_shared_zero_sprites = PRIVATE_ZERO_SPRITES.new()
		_shared_zero_sprites.load_frames()
	_private_zero_sprites = _shared_zero_sprites
	using_original_zero_sprites = _private_zero_sprites.available
	if _shared_combat_assets == null:
		_shared_combat_assets = COMBAT_ASSET_LIBRARY.new()
		_shared_combat_assets.load_resources()
	_combat_assets = _shared_combat_assets
	var settings := _settings_service()
	if settings != null:
		var active_callable := Callable(self, "_on_active_loadout_changed")
		if settings.has_signal("active_loadout_changed") and not settings.is_connected("active_loadout_changed", active_callable):
			settings.connect("active_loadout_changed", active_callable)
		var loadout_callable := Callable(self, "_on_loadout_changed")
		if settings.has_signal("loadout_changed") and not settings.is_connected("loadout_changed", loadout_callable):
			settings.connect("loadout_changed", loadout_callable)
	add_to_group("player")
	health_changed.emit(hp, T.MAX_HP)
	queue_redraw()


# Stages keep ticking during hitstop. Merge repeated presses into one edge per
# action, leaving hold duration and all gameplay timers on the player clock.
func buffer_hitstop_input() -> void:
	if _resume_pending or interaction_locked or hurt_ticks > 0 or death_ticks > 0:
		return
	if _inputs.released("jump"):
		_cut_jump_next_tick = true
	_sample_horizontal_input()
	for action: StringName in [&"jump", &"dash", &"main_attack", &"sub_attack"]:
		if action not in _menu_held and _inputs.pressed(action):
			_hitstop_presses[action] = true


func _just_pressed(action: StringName) -> bool:
	return action not in _menu_held and (_hitstop_presses.has(action) or _inputs.pressed(action))


func _held(action: StringName) -> bool:
	return action not in _menu_held and _inputs.held(action)


func _physics_process(delta: float) -> void:
	_step_player(delta)
	_hitstop_presses.clear()


# Door 2D owns movement until the stage finishes its area change.
# Run/fall are animation choices, separate from the locked control state.
func begin_door_2d(airborne: bool) -> void:
	door_2d = true
	door_airborne = airborne
	interaction_locked = true
	_hitstop_presses.clear()
	jump_buffer_ticks = 0
	jump_dash_window = 0
	_auto_recover_ticks = 0
	_cut_jump_next_tick = false
	_clear_wall_visual()
	dash_ticks = 0
	_moved_as_ground_dash_this_tick = false
	dash_jump_trail_active = false
	afterimages.clear()
	_trail_sample_cooldown = 0
	_set_dash_shape(false)
	_apply_collision_pose()
	cancel_weapon_state_for_equipment_change()
	velocity = Vector2.ZERO
	state = "fall" if airborne else "run"
	queue_redraw()


func end_door_2d() -> void:
	interaction_locked = false
	door_2d = false
	door_walk = false
	state = "fall" if door_airborne else "idle"
	door_airborne = false
	suppress_menu_close_inputs_until_released()


func _step_player(delta: float) -> void:
	if door_2d:
		# The project retry key remains available while gameplay input is locked.
		if _inputs.held(&"reset_lab") or _inputs.pressed(&"reset_lab"):
			respawn()
			return
		if door_walk and not door_airborne: run_gait_tick += 1
		queue_redraw()
		return
	_sample_horizontal_input()
	_tick_environment()
	if interaction_locked:
		_buster_buffer_ticks = 0
		jump_buffer_ticks = 0
		velocity = Vector2.ZERO
		queue_redraw()
		return
	_update_menu_input_locks()
	if _just_pressed(&"reset_lab"):
		respawn()
		return

	_age_afterimages()
	_moved_as_ground_dash_this_tick = false
	_moved_distance_this_tick = 0.0
	_wall_visual_started_this_tick = false
	_tick_timers()
	var can_act := hurt_ticks == 0 and death_ticks == 0
	if can_act:
		_handle_loadout_switch_input()
	if dash_ticks == 0 and _dash_shape_active and _can_restore_standing_shape():
		_set_dash_shape(false)
	if death_ticks > 0:
		state = "reboot"
		velocity = Vector2.ZERO
		death_ticks -= 1
		if death_ticks == 0:
			respawn()
		_emit_telemetry()
		queue_redraw()
		return

	var assist := is_instance_valid(jump_assist_store) and jump_assist_store.assist_jump
	var was_on_floor := is_on_floor()
	if was_on_floor:
		coyote_ticks = 4 if assist else T.COYOTE_TICKS
		air_jumps_remaining = 1 if equipped_armor("foot") == "double_jump" else 0
	else:
		coyote_ticks = maxi(0, coyote_ticks - 1)
		if equipped_armor("foot") != "double_jump":
			air_jumps_remaining = 0

	var jump_pressed := can_act and _just_pressed(&"jump")
	var dash_pressed := can_act and _just_pressed(&"dash")
	if jump_pressed:
		# One represents the current update; zero configured ticks means no future buffering.
		jump_buffer_ticks = 5 if assist else T.JUMP_BUFFER_TICKS + 1
	else:
		jump_buffer_ticks = maxi(0, jump_buffer_ticks - 1)

	# Enhanced landing assistance carries a chord only as long as its jump lives.
	if jump_pressed or jump_buffer_ticks == 0:
		_jump_includes_dash = false
	if jump_buffer_ticks > 0:
		_jump_includes_dash = _jump_includes_dash or dash_pressed
		if is_on_floor() and _jump_includes_dash:
			dash_pressed = true

	# A deliberate drop consumes the jump before a ladder or dash can claim it.
	var vertical := 0.0
	if can_act:
		var up := _inputs.strength("move_up") if &"move_up" not in _menu_held else 0.0
		var down := _inputs.strength("move_down") if &"move_down" not in _menu_held else 0.0
		vertical = signf(down - up)
	var dropping := jump_pressed and vertical > 0 and _handle_drop_through()
	if dropping:
		dash_pressed = false
	elif hurt_ticks == 0 and _handle_ladder(vertical, jump_pressed):
		return
	if can_act:
		_maybe_promote_wall_dash_jump()
	if jump_dash_window > 0:
		if dash_pressed and velocity.y < 0:
			air_move_speed = T.DASH_SPEED
			dash_jump_trail_active = true
		jump_dash_window -= 1

	var suppress_gravity_for_ground_dash := false
	if hurt_ticks > 0:
		state = "hurt"
	else:
		# A jump can take the last active dash frame even when Dash was just released.
		if dash_ticks == 0 and dash_pressed and dash_cooldown_ticks == 0 and is_on_floor():
			_start_dash()
		if dash_ticks > 0:
			if not is_on_floor():
				_leave_ground_dash()
				_normal_motion()
			elif jump_buffer_ticks > 0 and _can_restore_standing_shape():
				_start_dash_jump()
			elif not _held("dash") and not dash_pressed:
				_end_dash()
				_normal_motion()
			else:
				_dash_motion()
				suppress_gravity_for_ground_dash = true
		else:
			_normal_motion()

	var position_before_move := global_position
	move_and_slide()
	_moved_distance_this_tick = global_position.distance_to(position_before_move)
	if is_on_wall():
		last_wall_normal = get_wall_normal()
		wall_contact_ticks = 2
		air_jumps_remaining = 1 if equipped_armor("foot") == "double_jump" else 0
	# Zero's GBA update order moves with current velocity, then adds gravity.
	if not suppress_gravity_for_ground_dash and not is_on_floor():
		velocity.y = minf(velocity.y + T.GRAVITY * water_factor() * delta, T.MAX_FALL_SPEED * water_factor())

	if dash_ticks > 0:
		if _moved_as_ground_dash_this_tick and not is_on_floor():
			_leave_ground_dash()
		else:
			dash_ticks -= 1
			if dash_ticks == 0 or is_on_wall():
				_end_dash()

	_update_wall_visual_state()
	_cancel_walk_saber_if_locomotion_changed()
	if not air_saber_phase.is_empty() and (is_on_floor() or wall_visual_kind == "slide"):
		_clear_attack(false)
	# Use this tick's facing, floor and wall contact for both weapons.
	if can_act:
		_handle_weapon_input()
	_sync_saber_visual_motion()
	_sync_buster_visual_motion()

	if global_position.y > fall_limit_y:
		kill()
		return

	_update_attack()
	if equipped_armor("head") == "auto_recover" \
			and is_on_floor() \
			and absf(velocity.x) < 0.1 \
			and hurt_ticks == 0 \
			and death_ticks == 0 \
			and hp < T.MAX_HP \
			and attack_data.is_empty():
		_auto_recover_ticks += 1
		if _auto_recover_ticks >= 150:
			_auto_recover_ticks = 0
			heal(1)
	else:
		_auto_recover_ticks = 0
	_update_state()
	_update_run_gait_clock()
	_update_dash_jump_trail_state(was_on_floor)
	_update_afterimage_sampling()
	_apply_collision_pose()
	_emit_telemetry()
	queue_redraw()


func _tick_timers() -> void:
	dash_cooldown_ticks = maxi(0, dash_cooldown_ticks - 1)
	loadout_switch_cooldown_ticks = maxi(0, loadout_switch_cooldown_ticks - 1)
	wall_regrab_lock_ticks = maxi(0, wall_regrab_lock_ticks - 1)
	hurt_ticks = maxi(0, hurt_ticks - 1)
	invulnerable_ticks = maxi(0, invulnerable_ticks - 1)
	buster_cooldown_ticks = maxi(0, buster_cooldown_ticks - 1)
	if buster_visual_ticks_remaining > 0:
		buster_visual_ticks_remaining -= 1
		buster_visual_tick += 1
	saber_visual_ticks_remaining = maxi(0, saber_visual_ticks_remaining - 1)
	wall_contact_ticks = maxi(0, wall_contact_ticks - 1)


func _sample_horizontal_input() -> void:
	var edge := _inputs.direction_edge
	var left_strength := _inputs.strength("move_left")
	var right_strength := _inputs.strength("move_right")
	var left_pressed := left_strength > 0.0
	var right_pressed := right_strength > 0.0
	var left_became_pressed := left_pressed and not _left_input_was_pressed
	var right_became_pressed := right_pressed and not _right_input_was_pressed
	_left_input_was_pressed = left_pressed
	_right_input_was_pressed = right_pressed

	if not left_pressed and not right_pressed:
		horizontal_input_axis = 0.0
		_horizontal_input_priority = 0
		return
	if left_pressed and not right_pressed:
		horizontal_input_axis = -1.0
		_horizontal_input_priority = -1
		return
	if right_pressed and not left_pressed:
		horizontal_input_axis = 1.0
		_horizontal_input_priority = 1
		return

	if edge != 0:
		_horizontal_input_priority = edge
	elif left_became_pressed != right_became_pressed:
		_horizontal_input_priority = -1 if left_became_pressed else 1
	elif _horizontal_input_priority == 0:
		if not is_equal_approx(left_strength, right_strength):
			_horizontal_input_priority = -1 if left_strength > right_strength else 1
		else:
			_horizontal_input_priority = facing
	horizontal_input_axis = -1.0 if _horizontal_input_priority < 0 else 1.0


func _slide_under_ceiling() -> void:
	# A shortened body is still needed after the dash timer expires. Keep
	# steering, but do not extend dash damage, trails or jump eligibility.
	jump_buffer_ticks = 0
	coyote_ticks = 0
	run_start_ticks = 0
	previous_axis = horizontal_input_axis
	if horizontal_input_axis != 0:
		facing = signi(int(horizontal_input_axis))
	else:
		# Never carry a released input off the end of a platform.
		var foot := global_position + Vector2(facing * 9, 13)
		var floor_ray := PhysicsRayQueryParameters2D.create(foot, foot + Vector2(0, 5), 1)
		if get_world_2d().direct_space_state.intersect_ray(floor_ray).is_empty():
			velocity = Vector2.ZERO
			return
	velocity = Vector2(facing * _effective_run_speed(), 0)


func _normal_motion() -> void:
	if _dash_shape_active and is_on_floor():
		_slide_under_ceiling()
		return
	var axis := horizontal_input_axis
	var wall_jump_input_locked := not is_on_floor() and wall_regrab_lock_ticks > 0 and wall_jump_direction != 0
	var ground_saber_locked := is_on_floor() and _ground_saber_locks_horizontal_motion()
	if not is_zero_approx(axis) and not wall_jump_input_locked and not ground_saber_locked:
		facing = 1 if axis > 0.0 else -1

	var run_speed := _effective_run_speed()
	if is_on_floor():
		if ground_saber_locked:
			velocity.x = 0.0
			run_start_ticks = 0
		elif is_zero_approx(axis):
			velocity.x = 0.0
			run_start_ticks = 0
		elif is_zero_approx(previous_axis):
			run_start_ticks = T.RUN_START_TICKS
			velocity.x = axis * T.RUN_START_SPEED
			run_start_ticks -= 1
		elif signf(axis) != signf(previous_axis):
			run_start_ticks = 0
			velocity.x = axis * run_speed
		elif run_start_ticks > 0:
			velocity.x = axis * T.RUN_START_SPEED
			run_start_ticks -= 1
		else:
			velocity.x = axis * run_speed
		if not is_zero_approx(velocity.x):
			air_move_speed = absf(velocity.x)
	else:
		if wall_regrab_lock_ticks > 0 and wall_jump_direction != 0:
			velocity.x = float(wall_jump_direction) * air_move_speed
		elif is_zero_approx(axis):
			velocity.x = 0.0
		else:
			velocity.x = axis * air_move_speed
	previous_axis = 0.0 if ground_saber_locked else axis

	var touching_wall := is_on_wall() or wall_contact_ticks > 0
	var wall_normal := get_wall_normal() if is_on_wall() else last_wall_normal
	if velocity.y < 0.0 and (_cut_jump_next_tick or _inputs.released("jump")):
		velocity.y = 0.0
	_cut_jump_next_tick = false
	if jump_buffer_ticks > 0:
		if touching_wall and wall_regrab_lock_ticks == 0:
			_start_wall_jump(wall_normal)
		elif is_on_floor() or coyote_ticks > 0:
			_sound("jump")
			velocity.y = T.JUMP_VELOCITY
			jump_dash_window = 3 # Initialization is the first of four original rise checks.
			air_move_speed = maxf(absf(velocity.x), run_speed)
			jump_buffer_ticks = 0
			coyote_ticks = 0
		elif not touching_wall and air_jumps_remaining > 0 and equipped_armor("foot") == "double_jump" and _just_pressed(&"jump"):
			air_jumps_remaining -= 1
			_sound("jump")
			velocity.y = T.JUMP_VELOCITY
			_cut_jump_next_tick = false
			jump_dash_window = 0
			jump_buffer_ticks = 0
			coyote_ticks = 0
			dash_jump_trail_active = false
			_clear_wall_visual()
			air_move_speed = maxf(air_move_speed, run_speed)

		if jump_buffer_ticks == 0:
			_cut_jump_next_tick = not _held("jump")

	var wall_slide_speed := _effective_wall_slide_speed() * water_factor()
	if touching_wall and wall_regrab_lock_ticks == 0 and velocity.y > wall_slide_speed:
		var pressing_wall := not is_zero_approx(axis) and signf(axis) == -signf(wall_normal.x)
		if pressing_wall:
			velocity.y = wall_slide_speed

	if wall_regrab_lock_ticks == 0 and velocity.y < 0.0 and not is_zero_approx(axis):
		var requested_direction := 1 if axis > 0.0 else -1
		# A normal wall jump keeps facing the old wall through its forced phase;
		# pressing away is what triggers DM005's four-Tick turn animation.
		if wall_visual_kind == "jump" and requested_direction == wall_jump_direction:
			_begin_wall_visual("jump_turn")
		elif wall_visual_kind in ["dash_jump", "dash_jump_promoted"] and requested_direction != wall_jump_direction:
			_begin_wall_visual("dash_jump_turn")


func _ground_saber_locks_horizontal_motion() -> bool:
	return not attack_data.is_empty() and saber_attack_family in ["combo", "charge"]


func _start_wall_jump(wall_normal: Vector2) -> void:
	_sound("jump")
	wall_jump_direction = 1 if wall_normal.x > 0.0 else -1
	var dash_wall_jump := _held("dash") or _just_pressed(&"dash")
	air_move_speed = T.DASH_SPEED if dash_wall_jump else T.WALL_JUMP_X
	velocity = Vector2(float(wall_jump_direction) * air_move_speed, _effective_wall_jump_y())
	wall_regrab_lock_ticks = T.WALL_REGRAB_LOCK_TICKS
	jump_buffer_ticks = 0
	coyote_ticks = 0
	air_jumps_remaining = 1 if equipped_armor("foot") == "double_jump" else 0
	if dash_wall_jump:
		facing = wall_jump_direction
		dash_cooldown_ticks = T.DASH_COOLDOWN_TICKS
		dash_jump_trail_active = true
		_trail_sample_cooldown = 0
		_begin_wall_visual("dash_jump")
	else:
		# RMZ3 changes horizontal velocity without changing X_FLIP here.
		facing = -wall_jump_direction
		dash_jump_trail_active = false
		_begin_wall_visual("jump")


func _maybe_promote_wall_dash_jump() -> void:
	if wall_visual_kind != "jump" or wall_visual_tick >= 4 or velocity.y >= 0.0:
		return
	if not _held("dash") and not _just_pressed(&"dash"):
		return
	air_move_speed = T.DASH_SPEED
	velocity.x = float(wall_jump_direction) * air_move_speed
	facing = wall_jump_direction
	dash_cooldown_ticks = T.DASH_COOLDOWN_TICKS
	dash_jump_trail_active = true
	_trail_sample_cooldown = 0
	_begin_wall_visual("dash_jump_promoted")


func _update_wall_visual_state() -> void:
	var sliding := _can_show_wall_slide()
	if sliding:
		var wall_normal := _current_wall_normal()
		facing = 1 if wall_normal.x > 0.0 else -1
		velocity.y = _effective_wall_slide_speed() * water_factor()
		if wall_visual_kind != "slide":
			_begin_wall_visual("slide")
	elif wall_visual_kind == "slide":
		_clear_wall_visual()

	if wall_visual_kind in ["jump", "jump_turn", "dash_jump", "dash_jump_promoted", "dash_jump_turn"]:
		if is_on_floor() or velocity.y > 0.0 or hurt_ticks > 0 or death_ticks > 0:
			_clear_wall_visual()

	if not wall_visual_kind.is_empty() and not _wall_visual_started_this_tick:
		wall_visual_tick += 1
		if wall_visual_kind in ["jump_turn", "dash_jump_turn"] and wall_visual_tick >= 4:
			_clear_wall_visual()


func _can_show_wall_slide() -> bool:
	if is_on_floor() or wall_regrab_lock_ticks > 0 or velocity.y < 0.0:
		return false
	if not is_on_wall() and wall_contact_ticks == 0:
		return false
	var wall_normal := _current_wall_normal()
	if is_zero_approx(wall_normal.x):
		return false
	var axis := horizontal_input_axis
	return not is_zero_approx(axis) and signf(axis) == -signf(wall_normal.x)


func _current_wall_normal() -> Vector2:
	return get_wall_normal() if is_on_wall() else last_wall_normal


func _begin_wall_visual(visual_kind: String) -> void:
	wall_visual_kind = visual_kind
	wall_visual_tick = 0
	_wall_visual_started_this_tick = true


func _clear_wall_visual() -> void:
	wall_visual_kind = ""
	wall_visual_tick = 0


func _start_dash() -> void:
	_sound("dash")
	var axis := horizontal_input_axis
	if not is_zero_approx(axis):
		facing = 1 if axis > 0.0 else -1
	dash_jump_trail_active = false
	_trail_sample_cooldown = 0
	dash_ticks = T.DASH_TICKS
	velocity = Vector2(facing * T.DASH_SPEED, 0.0)
	_set_dash_shape(true)


func _dash_motion() -> void:
	if attack_data.is_empty() and horizontal_input_axis != 0:
		facing = 1 if horizontal_input_axis > 0 else -1
	state = "dash"
	_moved_as_ground_dash_this_tick = true
	velocity = Vector2(facing * T.DASH_SPEED, 0.0)
	air_move_speed = T.DASH_SPEED


func _start_dash_jump() -> void:
	if horizontal_input_axis != 0:
		facing = signi(int(horizontal_input_axis))
	_cut_jump_next_tick = not _held("jump")
	dash_ticks = 0
	dash_cooldown_ticks = T.DASH_COOLDOWN_TICKS
	dash_jump_trail_active = true
	air_move_speed = T.DASH_SPEED
	velocity = Vector2(facing * T.DASH_SPEED, T.JUMP_VELOCITY)
	jump_buffer_ticks = 0
	coyote_ticks = 0
	_set_dash_shape(false)


func _leave_ground_dash() -> void:
	# Preserve Dash horizontal magnitude, but let the next airborne Tick use fall physics.
	dash_ticks = 0
	dash_cooldown_ticks = T.DASH_COOLDOWN_TICKS
	air_move_speed = T.DASH_SPEED


func _end_dash() -> void:
	dash_ticks = 0
	dash_cooldown_ticks = T.DASH_COOLDOWN_TICKS
	velocity.x = facing * minf(absf(velocity.x), T.DASH_END_SPEED)
	if _can_restore_standing_shape():
		_set_dash_shape(false)


func _set_dash_shape(active: bool) -> void:
	if _dash_shape_active == active:
		return
	_dash_shape_active = active
	if active:
		_body_shape.size = Vector2(26, 22)
		_collision.position.y = 4.0
	else:
		_body_shape.size = Vector2(15, 30)
		_collision.position.y = 0.0


func _apply_collision_pose() -> void:
	if _dash_shape_active:
		return
	var desired_size := Vector2(14, 30) if wall_visual_kind == "slide" else Vector2(15, 30)
	if _body_shape.size != desired_size:
		_body_shape.size = desired_size
	_collision.position.y = 0.0


func _can_restore_standing_shape() -> bool:
	if not is_inside_tree():
		return true
	# Feet stay fixed. Only the top eight pixels are new, and a one-way
	# platform above us must behave exactly as it does during upward motion.
	var probe := RectangleShape2D.new()
	probe.size = Vector2(15, 8)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = probe
	query.transform = Transform2D(0.0, global_position - Vector2(0, 11))
	query.collision_mask = 1
	query.exclude = [get_rid()]
	for hit in get_world_2d().direct_space_state.intersect_shape(query):
		if not hit.collider.is_in_group("one_way_platform"):
			return false
	return true


func _settings_service() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/SettingsService")


func active_loadout_id() -> String:
	var settings := _settings_service()
	if settings != null and settings.has_method("get_active_loadout"):
		var value := String(settings.call("get_active_loadout")).to_upper()
		if value == "A" or value == "B":
			return value
	return "A"


var level_weapon := "settings"

func equipped_weapon(slot: String) -> String:
	var normalized_slot := slot.to_lower()
	if normalized_slot != "main" and normalized_slot != "sub":
		return ""
	if level_weapon != "settings":
		if normalized_slot == "main": return level_weapon
		return "saber" if level_weapon == "buster" else "buster"
	var settings := _settings_service()
	if settings != null and settings.has_method("get_loadout_weapon"):
		var weapon := String(settings.call("get_loadout_weapon", active_loadout_id(), normalized_slot)).to_lower()
		if weapon == "saber" or weapon == "buster":
			return weapon
	return "saber" if normalized_slot == "main" else "buster"


func slot_for_weapon(weapon: String) -> String:
	var normalized_weapon := weapon.to_lower()
	if equipped_weapon("main") == normalized_weapon:
		return "main"
	if equipped_weapon("sub") == normalized_weapon:
		return "sub"
	return "main" if normalized_weapon == "saber" else "sub"


func action_for_weapon(weapon: String) -> StringName:
	return &"main_attack" if slot_for_weapon(weapon) == "main" else &"sub_attack"


func equipped_armor(slot: String) -> String:
	var settings := _settings_service()
	if settings != null and settings.has_method("get_armor_chip"):
		return String(settings.call("get_armor_chip", slot))
	return "none"


func _charge_semi_ticks() -> int:
	return 26 if equipped_armor("head") == "quick_charge" else T.SABER_CHARGE_TICKS


func _charge_full_ticks() -> int:
	return 78 if equipped_armor("head") == "quick_charge" else T.SABER_FULL_CHARGE_TICKS


func _effective_run_speed() -> float:
	return T.RUN_SPEED * 1.2 if equipped_armor("foot") == "quick_foot" else T.RUN_SPEED


func _effective_wall_jump_y() -> float:
	return -321.0 if equipped_armor("foot") == "wall_boost" else T.WALL_JUMP_Y


func _effective_wall_slide_speed() -> float:
	return T.WALL_SLIDE_SPEED * 0.5 if equipped_armor("foot") == "spike_grip" else T.WALL_SLIDE_SPEED


func _handle_loadout_switch_input() -> void:
	if loadout_switch_cooldown_ticks > 0 or not _just_pressed(&"switch_loadout"):
		return
	var settings := _settings_service()
	if settings == null or not settings.has_method("switch_active_loadout"):
		return
	settings.call("switch_active_loadout")
	if settings.has_method("save"):
		settings.call("save")
	loadout_switch_cooldown_ticks = 6


func _on_active_loadout_changed(_loadout: String) -> void:
	cancel_weapon_state_for_equipment_change()


func _on_loadout_changed(loadout: String, _main_weapon: String, _sub_weapon: String) -> void:
	if loadout == active_loadout_id():
		cancel_weapon_state_for_equipment_change()


func cancel_weapon_state_for_equipment_change() -> void:
	_clear_attack()
	_clear_buster_visual()
	_clear_buster_charge()
	queue_redraw()


func suppress_menu_close_inputs_until_released() -> void:
	_hitstop_presses.clear()
	_buster_buffer_ticks = 0
	jump_buffer_ticks = 0
	_resume_pending = true


func _update_menu_input_locks() -> void:
	# Mask only keys carried out of a menu. A different action can start while
	# the confirmation key is still held. Preserve uninterrupted attack holds.
	if _resume_pending:
		_resume_pending = false
		_menu_held.clear()
		for action: StringName in [&"main_attack", &"sub_attack", &"dash", &"jump", &"move_up", &"move_down", &"switch_loadout", &"reset_lab"]:
			if _inputs.held(action) or _inputs.pressed(action):
				_menu_held.append(action)
		var saber := action_for_weapon("saber")
		var buster := action_for_weapon("buster")
		if saber_pending and _inputs.held(saber):
			_menu_held.erase(saber)
		else:
			saber_pending = false
			saber_hold_ticks = 0
			if air_saber_phase == "hold":
				_begin_air_saber_end()
		if buster_pending and _inputs.held(buster):
			_menu_held.erase(buster)
		else:
			_clear_buster_charge()
		return
	for i in range(_menu_held.size() - 1, -1, -1):
		if not _inputs.held(_menu_held[i]):
			_menu_held.remove_at(i)


func _handle_weapon_input() -> void:
	if hurt_ticks > 0 or death_ticks > 0 or interaction_locked:
		return
	var auto_charge := equipped_armor("head") == "auto_charge"
	var semi_ticks := _charge_semi_ticks()
	var full_ticks := _charge_full_ticks()
	var saber_action := action_for_weapon("saber")
	var buster_action := action_for_weapon("buster")
	var auto_saber_fired := false
	if _just_pressed(saber_action):
		if attack_data.is_empty():
			if auto_charge and saber_hold_ticks >= semi_ticks:
				var auto_level := 2 if saber_hold_ticks >= full_ticks else 1
				saber_pending = false
				saber_hold_ticks = 0
				auto_saber_fired = true
				_start_saber_attack(auto_level)
			else:
				_start_saber_attack(0)
		elif _can_continue_standing_combo():
			combo_queued = true

	# Charge belongs to the held input, not to the current attack animation.
	# A press during recovery (or another input lock) must not require a re-press.
	if _held(saber_action):
		if not auto_saber_fired:
			saber_pending = true
			saber_hold_ticks += 1
	elif auto_charge and attack_data.is_empty():
		saber_hold_ticks = mini(saber_hold_ticks + 1, full_ticks)

	if saber_pending and not _held(saber_action):
		var charge_level := 0
		if saber_hold_ticks >= full_ticks:
			charge_level = 2
		elif saber_hold_ticks >= semi_ticks:
			charge_level = 1
		saber_pending = false
		saber_hold_ticks = 0
		if charge_level > 0:
			_start_saber_attack(charge_level)
		elif air_saber_phase == "hold":
			_begin_air_saber_end()

	# One pending tap, consumed on the first legal tick even if the shot cap is full.
	var shot_level := FeelBusterShot.ChargeLevel.NORMAL
	var auto_buster_fired := false
	if _just_pressed(buster_action):
		if auto_charge and buster_cooldown_ticks == 0 and buster_hold_ticks >= semi_ticks:
			shot_level = FeelBusterShot.ChargeLevel.FULL if buster_hold_ticks >= full_ticks else FeelBusterShot.ChargeLevel.SEMI
			buster_pending = false
			buster_hold_ticks = 0
			auto_buster_fired = true
		else:
			_buster_buffer_ticks = T.BUSTER_BUFFER_TICKS + 1
	if _held(buster_action):
		if not auto_buster_fired:
			buster_pending = true
			buster_hold_ticks += 1
	elif auto_charge and attack_data.is_empty() and buster_cooldown_ticks == 0:
		buster_hold_ticks = mini(buster_hold_ticks + 1, full_ticks)
	if buster_pending and not _held(buster_action):
		if buster_hold_ticks >= full_ticks:
			shot_level = FeelBusterShot.ChargeLevel.FULL
		elif buster_hold_ticks >= semi_ticks:
			shot_level = FeelBusterShot.ChargeLevel.SEMI
		buster_pending = false
		buster_hold_ticks = 0
	if buster_cooldown_ticks == 0 and (_buster_buffer_ticks > 0 or shot_level > FeelBusterShot.ChargeLevel.NORMAL):
		_buster_buffer_ticks = 0
		_fire_buster(shot_level)
	elif _buster_buffer_ticks > 0:
		_buster_buffer_ticks -= 1


func _start_saber_attack(charge_level: int = 0) -> void:
	_sound("saber")
	air_saber_phase = ""
	if charge_level > 0:
		attack_data = T.CHARGE_SLASH.duplicate()
		attack_data["label"] = "charge-%d" % charge_level
		attack_data["damage"] = 4 if charge_level == 1 else T.CHARGE_SLASH["damage"]
		combo_index = -1
		saber_attack_family = "charge"
	else:
		var continuing_combo := _can_continue_standing_combo()
		var start_family := "combo" if continuing_combo else _normal_saber_start_family()
		if start_family == "walk":
			saber_attack_family = "walk"
			combo_index = -1
			attack_data = T.SABER_WALK_ATTACK.duplicate()
			attack_data["label"] = "saber-walk"
		else:
			saber_attack_family = start_family
			combo_index = (combo_index + 1) % T.SABER_ATTACKS.size() if continuing_combo else 0
			attack_data = T.SABER_ATTACKS[combo_index].duplicate()
			attack_data["label"] = "saber-%d" % (combo_index + 1)
	attack_tick = 0
	saber_visual_tick = 0
	saber_visual_kind = _select_saber_visual_kind(charge_level)
	if charge_level == 0 and saber_visual_kind == "saber_air":
		air_saber_phase = "open"
	if is_instance_valid(ladder):
		var body_motion := MOTIONS.load_motion(29, 1 if charge_level > 0 else 0)
		if body_motion != null:
			attack_data["recovery"] = body_motion.duration() - int(attack_data["startup"]) - int(attack_data["active"])
	saber_visual_ticks_remaining = 1
	attack_hit_ids.clear()
	combo_queued = false


func _normal_saber_start_family() -> String:
	if wall_visual_kind == "slide" or not is_on_floor():
		return "context"
	if dash_ticks > 0 or _dash_shape_active or _moved_as_ground_dash_this_tick:
		return "context"
	var axis := horizontal_input_axis
	if not is_zero_approx(axis):
		return "walk"
	return "combo"


func _can_continue_standing_combo() -> bool:
	return not attack_data.is_empty() \
		and saber_attack_family == "combo" \
		and combo_index >= 0 \
		and combo_index < T.SABER_ATTACKS.size() - 1 \
		and is_on_floor() \
		and wall_visual_kind.is_empty() \
		and dash_ticks == 0 \
		and not _dash_shape_active \
		and not _moved_as_ground_dash_this_tick


func _update_attack() -> void:
	if attack_data.is_empty():
		return
	if not air_saber_phase.is_empty():
		_update_air_saber_attack()
		return
	# Preserve the last logical animation Tick even though gameplay ownership ends
	# later in this function. This does not extend the hitbox or cancel window.
	saber_visual_tick = attack_tick
	saber_visual_ticks_remaining = 1
	var startup: int = attack_data["startup"]
	var active: int = attack_data["active"]
	var total: int = startup + active + int(attack_data["recovery"])
	_query_saber_hits()
	attack_tick += 1
	if combo_queued and not _can_continue_standing_combo():
		combo_queued = false
	# Buffered follow-ups transition after the first six motion ticks, matching the early command window.
	if combo_queued and attack_tick >= 6 and _can_continue_standing_combo():
		_start_saber_attack(0)
		return
	if attack_tick >= total:
		_finish_saber_attack()


func _update_air_saber_attack() -> void:
	if is_on_floor() or wall_visual_kind == "slide" or hurt_ticks > 0 or death_ticks > 0:
		_clear_attack(false)
		return
	if air_saber_phase == "open" and attack_tick >= T.SABER_AIR_OPEN_TICKS:
		if saber_pending and _held(action_for_weapon("saber")):
			_begin_air_saber_hold()
		else:
			_begin_air_saber_end()
		return

	saber_visual_tick = attack_tick
	saber_visual_ticks_remaining = 1
	match air_saber_phase:
		"open":
			_query_saber_hits()
			attack_tick += 1
		"hold":
			_query_saber_hits()
			attack_tick += 1
		"end":
			attack_tick += 1
			if attack_tick >= T.SABER_AIR_END_TICKS:
				_finish_saber_attack()


func _begin_air_saber_hold() -> void:
	air_saber_phase = "hold"
	attack_tick = 0
	saber_visual_tick = 0
	saber_visual_kind = "saber_air_hold"
	saber_visual_ticks_remaining = 1
	attack_data["label"] = "saber-air-hold"
	combo_index = -1
	combo_queued = false


func _begin_air_saber_end() -> void:
	if air_saber_phase == "end" or attack_data.is_empty():
		return
	air_saber_phase = "end"
	attack_tick = 0
	saber_visual_tick = 0
	saber_visual_kind = "saber_air_end"
	saber_visual_ticks_remaining = 1
	attack_data["label"] = "saber-air-end"
	combo_index = -1
	combo_queued = false


func _finish_saber_attack() -> void:
	attack_data.clear()
	attack_tick = 0
	combo_index = -1
	combo_queued = false
	saber_attack_family = ""
	air_saber_phase = ""


func _select_saber_visual_kind(charge_level: int) -> String:
	if is_instance_valid(ladder):
		return "saber_ladder_charge" if charge_level > 0 else "saber_ladder"
	if wall_visual_kind == "slide":
		return "saber_wall_charge" if charge_level > 0 else "saber_wall"
	if charge_level > 0:
		return "saber_air_charge" if not is_on_floor() else "saber_charge"
	if dash_ticks > 0 or _dash_shape_active or _moved_as_ground_dash_this_tick:
		return "saber_dash"
	if not is_on_floor():
		return "saber_air"
	if saber_attack_family == "walk":
		return "saber_run_1" if attack_tick < T.SABER_WALK_OPENING_TICKS else "saber_run_2"
	return "saber_%d" % maxi(1, combo_index + 1)


func _query_saber_hits() -> void:
	if attack_data.is_empty():
		return
	for box: Dictionary in current_saber_hitboxes_local():
		var shape := RectangleShape2D.new()
		shape.size = box["size"] as Vector2
		_query_saber_shape(
			shape,
			global_position + (box["center"] as Vector2),
			int(attack_data["damage"]),
			String(attack_data["label"])
		)


func current_saber_hitboxes_local() -> Array[Dictionary]:
	var pose_facing := _saber_effect_visual_facing(saber_visual_kind)
	var source_boxes := SABER_HITBOXES.boxes_for_tick(saber_visual_kind, saber_visual_tick, pose_facing)
	var local_boxes: Array[Dictionary] = []
	for source_box: Dictionary in source_boxes:
		var local_box := source_box.duplicate()
		local_box["center"] = PRIVATE_ACTOR_LOCAL_ORIGIN + (source_box["center"] as Vector2)
		local_boxes.append(local_box)
	return local_boxes


func _query_saber_shape(shape: Shape2D, center: Vector2, damage: int, label: String) -> void:
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = Transform2D(0.0, center)
	query.collision_mask = 8
	query.collide_with_areas = true
	query.collide_with_bodies = true
	query.exclude = [get_rid()]
	var hits := get_world_2d().direct_space_state.intersect_shape(query, 16)
	for hit: Dictionary in hits:
		var target: Object = hit.get("collider")
		if not is_instance_valid(target) or not target.has_method("take_damage"):
			continue
		var target_id := target.get_instance_id()
		if attack_hit_ids.has(target_id):
			continue
		attack_hit_ids[target_id] = true
		target.call("take_damage", damage, global_position, label)
		attack_landed.emit(label)


func _fire_buster(charge_level: int = FeelBusterShot.ChargeLevel.NORMAL) -> bool:
	if get_tree().get_nodes_in_group("player_buster").size() >= T.MAX_BUSTER_SHOTS:
		return false
	_sound("buster")
	var launch_kind := _buster_motion_kind()
	var shot := BUSTER_SHOT.new() as FeelBusterShot
	shot.direction = facing
	shot.charge_level = charge_level
	shot.shooter = self
	shot.combat_assets = _combat_assets
	shot.launch_kind = launch_kind
	shot.muzzle_offset = buster_muzzle_local_position(launch_kind, shot.direction)
	if charge_level == FeelBusterShot.ChargeLevel.NORMAL and (dash_ticks > 0 or _moved_as_ground_dash_this_tick):
		shot.damage = T.BUSTER_DASH_DAMAGE
	shot.position = position + shot.muzzle_offset
	get_parent().add_child(shot)
	buster_cooldown_ticks = 23 if launch_kind == "ladder" else T.BUSTER_COOLDOWN_TICKS
	buster_visual_motion_kind = launch_kind
	buster_visual_tick = 0
	buster_visual_ticks_remaining = 23 if launch_kind == "ladder" else T.BUSTER_WALL_VISUAL_TICKS if launch_kind == "wall" else T.BUSTER_COOLDOWN_TICKS
	return true


func buster_muzzle_local_position(motion_kind: String, shot_direction: int = 0) -> Vector2:
	var normalized_kind := motion_kind if T.BUSTER_MUZZLE_SOURCE_OFFSETS.has(motion_kind) else "idle"
	var source_offset: Vector2 = T.BUSTER_MUZZLE_SOURCE_OFFSETS[normalized_kind]
	var resolved_direction := facing if shot_direction == 0 else signi(shot_direction)
	return PRIVATE_ACTOR_LOCAL_ORIGIN + Vector2(float(resolved_direction) * source_offset.x, source_offset.y)


func take_damage(amount: int, source_position: Vector2, kind: String = "contact") -> void:
	if amount <= 0 or interaction_locked or invulnerable_ticks > 0 or death_ticks > 0:
		return
	var body_chip := equipped_armor("body")
	var effective_amount := amount
	var normalized_kind := kind.to_lower()
	match body_chip:
		"thermal_guard":
			if normalized_kind in ["hazard", "thermal", "burn", "lava", "furnace", "damage"]:
				effective_amount = maxi(1, floori(float(amount) * 0.5))
		"hydro_guard":
			if normalized_kind in ["contact", "hydro", "water", "ice", "hazard"]:
				effective_amount = maxi(1, amount - 1)
		"field_guard":
			if normalized_kind in ["projectile", "shot", "bolt", "field", "laser", "enemy_shot"]:
				effective_amount = maxi(1, amount - 1)
	_hitstop_presses.clear()
	_cut_jump_next_tick = false
	_detach_ladder()
	jump_dash_window = 0
	coyote_ticks = 0
	jump_buffer_ticks = 0
	_auto_recover_ticks = 0
	_sound("hurt")
	hp = maxi(0, hp - effective_amount)
	health_changed.emit(hp, T.MAX_HP)
	_clear_attack()
	_clear_buster_visual()
	_clear_buster_charge()
	_end_dash()
	dash_jump_trail_active = false
	_trail_sample_cooldown = 0
	_clear_wall_visual()
	invulnerable_ticks = T.INVULNERABLE_TICKS + (15 if body_chip == "thermal_guard" else 0)
	var away := signf(global_position.x - source_position.x)
	if is_zero_approx(away):
		away = -float(facing)
	velocity = Vector2(away * T.HURT_KNOCKBACK_X, T.HURT_KNOCKBACK_Y)
	if body_chip == "absorber":
		velocity.x *= 0.5
		velocity.y *= 0.5
	hurt_ticks = T.HURT_TICKS
	hurt.emit(effective_amount, source_position, kind)
	if hp <= 0:
		kill()


func respawn() -> void:
	_hitstop_presses.clear()
	_cut_jump_next_tick = false
	_detach_ladder()
	_restore_drop_collisions()
	interaction_locked = false
	door_2d = false
	door_airborne = false
	door_walk = false
	jump_dash_window = 0
	jump_buffer_ticks = 0
	coyote_ticks = 0
	air_jumps_remaining = 0
	_auto_recover_ticks = 0
	water_sources.clear()
	global_position = spawn_point
	velocity = Vector2.ZERO
	facing = 1
	hp = T.MAX_HP
	hurt_ticks = 0
	death_ticks = 0
	invulnerable_ticks = 30
	dash_ticks = 0
	dash_cooldown_ticks = 0
	loadout_switch_cooldown_ticks = 0
	dash_jump_trail_active = false
	afterimages.clear()
	_trail_sample_cooldown = 0
	_moved_as_ground_dash_this_tick = false
	_moved_distance_this_tick = 0.0
	air_move_speed = _effective_run_speed()
	run_start_ticks = 0
	previous_axis = 0.0
	run_gait_tick = 0
	run_gait_active = false
	wall_jump_direction = 0
	wall_regrab_lock_ticks = 0
	wall_contact_ticks = 0
	last_wall_normal = Vector2.ZERO
	_clear_wall_visual()
	_clear_buster_visual()
	_clear_buster_charge()
	_set_dash_shape(false)
	_clear_attack()
	health_changed.emit(hp, T.MAX_HP)
	respawned.emit()


func _clear_attack(clear_charge: bool = true) -> void:
	attack_data.clear()
	attack_tick = 0
	attack_hit_ids.clear()
	combo_index = -1
	combo_queued = false
	saber_attack_family = ""
	air_saber_phase = ""
	if clear_charge:
		saber_pending = false
		saber_hold_ticks = 0
	saber_visual_kind = ""
	saber_visual_tick = 0
	saber_visual_ticks_remaining = 0


func _clear_buster_visual() -> void:
	buster_visual_motion_kind = ""
	buster_visual_tick = 0
	buster_visual_ticks_remaining = 0


func _clear_buster_charge() -> void:
	_buster_buffer_ticks = 0
	buster_pending = false
	buster_hold_ticks = 0


func _sync_buster_visual_motion() -> void:
	if buster_visual_ticks_remaining > 0:
		buster_visual_motion_kind = _buster_motion_kind()


func _sync_saber_visual_motion() -> void:
	if attack_data.is_empty():
		return
	match air_saber_phase:
		"open":
			saber_visual_kind = "saber_air"
			return
		"hold":
			saber_visual_kind = "saber_air_hold"
			return
		"end":
			saber_visual_kind = "saber_air_end"
			return
	var charge_level := 1 if String(attack_data.get("label", "")).begins_with("charge-") else 0
	saber_visual_kind = _select_saber_visual_kind(charge_level)


func _cancel_walk_saber_if_locomotion_changed() -> void:
	if saber_attack_family != "walk" or attack_data.is_empty():
		return
	var axis := horizontal_input_axis
	if is_zero_approx(axis) or not is_on_floor() or wall_visual_kind == "slide" \
			or dash_ticks > 0 or _moved_as_ground_dash_this_tick or _dash_shape_active:
		_clear_attack(false)


func _update_state() -> void:
	if hurt_ticks > 0:
		state = "hurt"
	elif dash_ticks > 0 or _moved_as_ground_dash_this_tick:
		state = "dash"
	elif _dash_shape_active:
		state = "dash"
	elif wall_visual_kind == "slide":
		state = "wall"
	elif wall_visual_kind in ["jump", "jump_turn"]:
		state = "wall_jump"
	elif wall_visual_kind in ["dash_jump", "dash_jump_promoted", "dash_jump_turn"]:
		state = "wall_dash_jump"
	elif not attack_data.is_empty():
		state = String(attack_data["label"])
	elif not is_on_floor():
		if velocity.y < 0.0:
			state = "jump"
		else:
			state = "fall"
	elif absf(velocity.x) > 5.0:
		state = "run"
	else:
		state = "idle"


func _update_run_gait_clock() -> void:
	var gait_is_active := is_on_floor() \
		and absf(velocity.x) > 5.0 \
		and (state == "run" or saber_attack_family == "walk") \
		and dash_ticks == 0 \
		and not _dash_shape_active \
		and wall_visual_kind.is_empty()
	if gait_is_active:
		run_gait_tick = run_gait_tick + 1 if run_gait_active else 0
	else:
		run_gait_tick = 0
	run_gait_active = gait_is_active


func run_gait_slot() -> int:
	return _private_zero_sprites.run_gait_slot_for_tick(run_gait_tick)


func _attack_phase() -> String:
	if attack_data.is_empty():
		return "-"
	if air_saber_phase == "end":
		return "recover"
	if SABER_HITBOXES.has_action(saber_visual_kind):
		if not current_saber_hitboxes_local().is_empty():
			return "active"
		var pose_facing := _saber_effect_visual_facing(saber_visual_kind)
		for prior_tick in saber_visual_tick:
			if not SABER_HITBOXES.boxes_for_tick(saber_visual_kind, prior_tick, pose_facing).is_empty():
				return "recover"
		return "start"
	var startup: int = attack_data["startup"]
	var active_end := startup + int(attack_data["active"])
	if attack_tick < startup:
		return "start"
	if attack_tick < active_end:
		return "active"
	return "recover"


func _emit_telemetry() -> void:
	telemetry_updated.emit({
		"state": state,
		"position": global_position.round(),
		"velocity": velocity,
		"floor": is_on_floor(),
		"wall": is_on_wall(),
		"wall_visual": wall_visual_kind,
		"wall_tick": wall_visual_tick,
		"coyote": coyote_ticks,
		"buffer": jump_buffer_ticks,
		"dash": dash_ticks,
		"trail": afterimages.size(),
		"attack": _attack_phase(),
		"charge": saber_hold_ticks,
		"buster_charge": buster_hold_ticks,
		"loadout": active_loadout_id(),
		"main_weapon": equipped_weapon("main"),
		"sub_weapon": equipped_weapon("sub"),
		"hp": hp,
	})


func _age_afterimages() -> void:
	for index in range(afterimages.size() - 1, -1, -1):
		var sample := afterimages[index]
		sample.age_ticks += 1
		if sample.age_ticks >= T.DASH_AFTERIMAGE_LIFETIME_TICKS:
			afterimages.remove_at(index)


func _update_dash_jump_trail_state(was_on_floor: bool) -> void:
	if not dash_jump_trail_active:
		return
	if hurt_ticks > 0 or death_ticks > 0 or is_on_wall() or state == "wall":
		dash_jump_trail_active = false
		_trail_sample_cooldown = 0
		return
	# Keep the trail on the landing Tick and through an immediate chained jump.
	if was_on_floor and is_on_floor():
		dash_jump_trail_active = false
		_trail_sample_cooldown = 0


func _update_afterimage_sampling() -> void:
	var trail_is_emitting := _moved_as_ground_dash_this_tick or dash_jump_trail_active
	if not trail_is_emitting:
		_trail_sample_cooldown = 0
		return
	if _moved_distance_this_tick <= 0.01:
		_trail_sample_cooldown = maxi(0, _trail_sample_cooldown - 1)
		return
	if _trail_sample_cooldown > 0:
		_trail_sample_cooldown -= 1
		return
	_capture_afterimage()
	_trail_sample_cooldown = T.DASH_AFTERIMAGE_SAMPLE_TICKS - 1


func _capture_afterimage() -> void:
	var sample := AfterimageSample.new()
	sample.world_position = global_position
	sample.facing = facing
	sample.action_state = state
	sample.physics_frame = int(Engine.get_physics_frames())
	if using_original_zero_sprites:
		var pose_data: Dictionary = _current_private_pose_data(sample.physics_frame)
		sample.animation = String(pose_data.get("animation", state))
		sample.animation_frame = int(pose_data.get("frame", 0))
		sample.frame_texture = pose_data.get("texture") as Texture2D
	else:
		sample.animation = state
		sample.animation_frame = sample.physics_frame
	while afterimages.size() >= T.DASH_AFTERIMAGE_LIMIT:
		afterimages.pop_front()
	afterimages.append(sample)


func afterimage_count() -> int:
	return afterimages.size()


func afterimage_contains_state(expected_state: String) -> bool:
	for sample in afterimages:
		if sample.action_state == expected_state:
			return true
	return false


func afterimage_positions() -> PackedVector2Array:
	var positions := PackedVector2Array()
	for sample in afterimages:
		positions.append(sample.world_position)
	return positions


func private_sprite_scale_x(pose_facing: int) -> float:
	# The extracted MMZ3 source frames face left before any transform.
	return -float(pose_facing)


func private_visual_facing() -> int:
	# Wall attacks fire away from the surface, while the attached body faces it.
	return -facing if wall_visual_kind == "slide" else facing


func _draw() -> void:
	if death_ticks > 0:
		_draw_reboot_fragments()
		return
	_draw_afterimages()
	if invulnerable_ticks > 0 and int(Engine.get_physics_frames()) % 4 < 2:
		return
	_draw_actor_visual(Vector2.ZERO, 1.0)
	_draw_saber()
	_draw_charge()


func _draw_afterimages() -> void:
	for sample in afterimages:
		# Age zero overlaps the live body exactly; reveal it on the following Tick.
		if sample.age_ticks <= 0:
			continue
		var remaining := 1.0 - float(sample.age_ticks) / float(T.DASH_AFTERIMAGE_LIFETIME_TICKS)
		var alpha := 0.42 * clampf(remaining, 0.0, 1.0)
		var offset := to_local(sample.world_position)
		if sample.frame_texture != null:
			_draw_private_texture(sample.frame_texture, offset, sample.facing, Color(0.66, 0.90, 1.0, alpha))
		else:
			_draw_fallback_actor(offset, alpha, sample.action_state, sample.facing, sample.physics_frame)


func _draw_actor_visual(offset: Vector2, alpha: float) -> void:
	if using_original_zero_sprites:
		var pose_data := _current_private_pose_data(int(Engine.get_physics_frames()))
		var texture: Texture2D = pose_data.get("texture") as Texture2D
		if texture != null:
			_draw_private_texture(texture, offset, private_visual_facing(), Color(1.0, 1.0, 1.0, alpha))
			return
	_draw_fallback_actor(offset, alpha, state, facing, int(Engine.get_physics_frames()))


func _current_private_pose_data(physics_frame: int) -> Dictionary:
	if is_instance_valid(ladder):
		var motion_id := 7
		var submotion := ladder_submotion
		var tick := ladder_tick
		if not attack_data.is_empty():
			motion_id = 29
			submotion = 1 if saber_visual_kind.ends_with("charge") else 0
			tick = saber_visual_tick
		elif buster_visual_ticks_remaining > 0:
			motion_id = 13
			submotion = 1
			tick = buster_visual_tick
		var motion := MOTIONS.load_motion(motion_id, submotion)
		if motion != null:
			var texture := motion.texture_at_tick(mini(tick, motion.duration() - 1) if motion.loop_start_tick < 0 else tick)
			return {"texture": texture}
	if hurt_ticks > 0:
		return _private_zero_sprites.pose_data_for("hurt", velocity.y, dash_ticks, hurt_ticks, physics_frame)
	if saber_visual_ticks_remaining > 0:
		var gait_frame := run_gait_slot()
		var saber_pose: Dictionary = _private_zero_sprites.saber_pose_data_for(saber_visual_kind, saber_visual_tick, gait_frame)
		if not saber_pose.is_empty():
			return saber_pose
	if buster_visual_ticks_remaining > 0:
		var gait_frame := run_gait_slot()
		var buster_pose: Dictionary = _private_zero_sprites.buster_pose_data_for(buster_visual_motion_kind, buster_visual_tick, gait_frame)
		if not buster_pose.is_empty():
			return buster_pose
	if not wall_visual_kind.is_empty():
		var wall_pose: Dictionary = _private_zero_sprites.wall_pose_data_for(wall_visual_kind, wall_visual_tick)
		if not wall_pose.is_empty():
			return wall_pose
	if state == "run":
		return _private_zero_sprites.run_pose_data_for(run_gait_slot())
	return _private_zero_sprites.pose_data_for(state, velocity.y, dash_ticks, hurt_ticks, physics_frame)


func _buster_motion_kind() -> String:
	if is_instance_valid(ladder):
		return "ladder"
	if wall_visual_kind == "slide":
		return "wall"
	if dash_ticks > 0 or _moved_as_ground_dash_this_tick or _dash_shape_active:
		return "dash"
	if not is_on_floor():
		return "air"
	if absf(velocity.x) > 5.0:
		return "run"
	return "idle"


func _draw_private_texture(texture: Texture2D, offset: Vector2, pose_facing: int, modulate: Color) -> void:
	_draw_private_texture_at_pivot(
		texture,
		offset,
		pose_facing,
		modulate,
		PRIVATE_BODY_PIVOT,
		PRIVATE_SOURCE_FACING_LEFT
	)


func _draw_private_texture_at_pivot(
	texture: Texture2D,
	offset: Vector2,
	pose_facing: int,
	modulate: Color,
	pivot: Vector2i,
	source_facing: int
) -> void:
	var scale_x := float(pose_facing * source_facing)
	draw_set_transform(offset + PRIVATE_ACTOR_LOCAL_ORIGIN, 0.0, Vector2(scale_x, 1.0))
	draw_texture(texture, -Vector2(pivot), modulate)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_fallback_actor(offset: Vector2, alpha: float, pose_state: String, pose_facing: int, physics_frame: int) -> void:
	draw_set_transform(offset, 0.0, Vector2(float(pose_facing), 1.0))
	var red := Color(0.86, 0.10, 0.14, alpha)
	var dark_red := Color(0.43, 0.04, 0.08, alpha)
	var white := Color(0.91, 0.94, 0.90, alpha)
	var charcoal := Color(0.08, 0.10, 0.13, alpha)
	var skin := Color(0.96, 0.70, 0.50, alpha)
	var cyan := Color(0.28, 0.88, 0.84, alpha)
	var running_pose := pose_state in ["run", "saber-walk"]
	var bob := 1.0 if running_pose and int(physics_frame / 4) % 2 == 0 else 0.0
	if pose_state == "dash":
		_rect_px(Vector2.ZERO, -15, 3, 10, 4, dark_red)
		_rect_px(Vector2.ZERO, -11, -1, 11, 6, red)
		_rect_px(Vector2.ZERO, -2, -5, 10, 7, red)
		_rect_px(Vector2.ZERO, 2, -2, 8, 5, skin)
		_rect_px(Vector2.ZERO, 8, -1, 3, 2, cyan)
		_rect_px(Vector2.ZERO, -2, 3, 15, 6, charcoal)
		_rect_px(Vector2.ZERO, 7, 7, 10, 4, red)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	# Lightweight fallback for builds that intentionally omit the private sprite frames.
	_rect_px(Vector2.ZERO, -13, -9 + bob, 8, 4, dark_red)
	_rect_px(Vector2.ZERO, -16, -6 + bob, 11, 4, red)
	_rect_px(Vector2.ZERO, -18, -2 + bob, 9, 3, dark_red)
	# Helmet and face.
	_rect_px(Vector2.ZERO, -6, -15 + bob, 12, 5, red)
	_rect_px(Vector2.ZERO, -8, -12 + bob, 16, 4, red)
	_rect_px(Vector2.ZERO, -4, -9 + bob, 10, 6, skin)
	_rect_px(Vector2.ZERO, 4, -8 + bob, 3, 2, cyan)
	_rect_px(Vector2.ZERO, -2, -16 + bob, 4, 3, white)
	# Torso, arms and waist.
	_rect_px(Vector2.ZERO, -5, -3 + bob, 10, 8, charcoal)
	_rect_px(Vector2.ZERO, -4, -3 + bob, 8, 3, white)
	_rect_px(Vector2.ZERO, -6, 4 + bob, 12, 3, red)
	_rect_px(Vector2.ZERO, 5, -3 + bob, 4, 8, red)
	_rect_px(Vector2.ZERO, 7, 3 + bob, 4, 4, white)
	# Legs keep a narrow collision-readable stance.
	var stride := 2.0 if running_pose and int(physics_frame / 4) % 2 == 0 else 0.0
	_rect_px(Vector2.ZERO, -5 - stride, 7 + bob, 5, 8, white)
	_rect_px(Vector2.ZERO, 1 + stride, 7 + bob, 5, 8, charcoal)
	_rect_px(Vector2.ZERO, -8 - stride, 12 + bob, 8, 4, red)
	_rect_px(Vector2.ZERO, 1 + stride, 12 + bob, 9, 4, red)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_saber() -> void:
	if saber_visual_ticks_remaining <= 0:
		return
	var effect_pose := _current_saber_effect_pose_data()
	if not effect_pose.is_empty():
		var effect_texture: Texture2D = effect_pose.get("texture") as Texture2D
		if effect_texture != null:
			_draw_private_texture_at_pivot(
				effect_texture,
				Vector2.ZERO,
				_saber_effect_visual_facing(saber_visual_kind),
				Color.WHITE,
				effect_pose.get("pivot", PRIVATE_BODY_PIVOT) as Vector2i,
				int(effect_pose.get("source_facing", PRIVATE_SOURCE_FACING_LEFT))
			)
		# An original motion can intentionally be blank during delay or recovery.
		# Never replace those ticks with the procedural fallback blade.
		return
	if attack_data.is_empty():
		return
	var phase := _attack_phase()
	if phase == "recover" and attack_tick > int(attack_data["startup"]) + int(attack_data["active"]) + 2:
		return
	var reach := float(attack_data["reach"])
	var hand := _flip_point(Vector2(9, 1))
	var tip_y := -12.0 if combo_index != 2 else 9.0
	var tip := _flip_point(Vector2(9.0 + reach, tip_y))
	draw_line(hand, tip, Color(0.21, 0.95, 0.77, 0.42), 6.0, false)
	draw_line(hand, tip, Color(0.79, 1.0, 0.91), 2.0, false)
	if phase == "active":
		var arc_center := _flip_point(Vector2(10, -1))
		var start_angle := -1.45 if facing > 0 else PI - 1.45
		draw_arc(arc_center, reach, start_angle, start_angle + 1.65, 8, Color(0.24, 0.95, 0.82, 0.75), 2.0, false)


func _current_saber_effect_pose_data() -> Dictionary:
	if _ladder_effects.has(saber_visual_kind):
		var motion: RmzSpriteMotion = _ladder_effects[saber_visual_kind]
		return {"texture": motion.texture_at_tick(saber_visual_tick), "pivot": motion.pivot, "source_facing": motion.source_facing}
	if saber_visual_ticks_remaining <= 0 or _private_zero_sprites == null:
		return {}
	if not _private_zero_sprites.has_saber_effect_for_visual(saber_visual_kind):
		return {}
	return _private_zero_sprites.saber_effect_pose_data_for(saber_visual_kind, saber_visual_tick)


func _saber_effect_visual_facing(visual_kind: String) -> int:
	return private_visual_facing() if visual_kind.begins_with("saber_wall") else facing


func _draw_charge() -> void:
	_draw_charge_slot(slot_for_weapon("saber"), saber_pending, saber_hold_ticks)
	_draw_charge_slot(slot_for_weapon("buster"), buster_pending, buster_hold_ticks)


func _draw_charge_slot(slot: String, pending: bool, charge_ticks: int) -> void:
	var show_charge := pending or equipped_armor("head") == "auto_charge"
	if not show_charge or charge_ticks < _charge_semi_ticks():
		return
	if _combat_assets == null or not _combat_assets.available:
		return
	var pose_data := charge_effect_pose_data(slot, charge_ticks)
	var texture := pose_data.get("texture") as Texture2D
	if texture == null:
		return
	var pivot: Vector2i = pose_data.get("pivot", Vector2i(80, 96)) as Vector2i
	draw_texture(texture, PRIVATE_ACTOR_LOCAL_ORIGIN + _charge_effect_offset() - Vector2(pivot))


func charge_effect_pose_data(slot: String, charge_ticks: int) -> Dictionary:
	var semi_ticks := _charge_semi_ticks()
	if _combat_assets == null or not _combat_assets.available or charge_ticks < semi_ticks:
		return {}
	if slot != "main" and slot != "sub":
		return {}
	var level := "full" if charge_ticks >= _charge_full_ticks() else "semi"
	var resource_id := "charge_%s_%s" % [slot, level]
	# Palette changes at full charge without restarting the slot's animation.
	return _combat_assets.pose_data(resource_id, charge_ticks - semi_ticks)


func _charge_effect_offset() -> Vector2:
	if wall_visual_kind == "slide":
		return Vector2(0, -20)
	if dash_ticks > 0 or _moved_as_ground_dash_this_tick or _dash_shape_active:
		return Vector2(facing * 8, -12)
	return Vector2(facing * 2, -20)


func _draw_reboot_fragments() -> void:
	var spread := float(45 - death_ticks) * 0.18
	for index in 8:
		var angle := TAU * float(index) / 8.0
		var point := Vector2(cos(angle), sin(angle)) * spread
		draw_rect(Rect2(point - Vector2.ONE, Vector2(2, 2)), Color(0.91, 0.12, 0.16), true)


func _rect_px(offset: Vector2, x: float, y: float, width: float, height: float, color: Color) -> void:
	draw_rect(Rect2(offset + Vector2(x, y), Vector2(width, height)), color, true)


func _flip_point(point: Vector2) -> Vector2:
	return point if facing > 0 else Vector2(-point.x, point.y)


func water_factor() -> float:
	if equipped_armor("foot") == "hydro_dash":
		return 1.0
	return 0.5 if not water_sources.is_empty() else 1.0

func heal(amount: int) -> int:
	if death_ticks > 0 or amount <= 0:
		return 0
	var restored := mini(amount, T.MAX_HP - hp)
	hp += restored
	health_changed.emit(hp, T.MAX_HP)
	return restored

func kill() -> void:
	if death_ticks > 0:
		return
	if door_2d: end_door_2d()
	_sound("death")
	hp = 0
	death_ticks = 45
	hurt_ticks = 0
	air_jumps_remaining = 0
	_auto_recover_ticks = 0
	_hitstop_presses.clear()
	_cut_jump_next_tick = false
	_detach_ladder()
	cancel_weapon_state_for_equipment_change()
	_end_dash()
	velocity = Vector2.ZERO
	afterimages.clear()
	dash_jump_trail_active = false
	health_changed.emit(hp, T.MAX_HP)
	died.emit()

func _tick_environment() -> void:
	ladder_detach_ticks = maxi(0, ladder_detach_ticks - 1)
	for i in range(water_sources.size() - 1, -1, -1):
		if not is_instance_valid(water_sources[i]):
			water_sources.remove_at(i)
	if _drop_ticks > 0:
		_drop_ticks -= 1
		if _drop_ticks == 0:
			_restore_drop_collisions()

func _handle_drop_through() -> bool:
	if not is_on_floor() or is_instance_valid(ladder):
		return false
	var found := false
	for i in get_slide_collision_count():
		var body := get_slide_collision(i).get_collider() as PhysicsBody2D
		if body != null and body.is_in_group("one_way_platform"):
			add_collision_exception_with(body)
			_drop_platforms.append(body)
			found = true
	if found:
		if dash_ticks > 0:
			_end_dash()
		_drop_ticks = 16
		ladder_detach_ticks = 10
		jump_buffer_ticks = 0
		coyote_ticks = 0
		global_position.y += 3
		velocity.y = 60
	return found

func _restore_drop_collisions() -> void:
	for body in _drop_platforms:
		if is_instance_valid(body):
			remove_collision_exception_with(body)
	_drop_platforms.clear()
	_drop_ticks = 0

func _detach_ladder() -> void:
	if is_instance_valid(ladder):
		_drop_ticks = 12
	ladder = null
	ladder_transition_ticks = 0
	ladder_detach_ticks = 10

# For a stage that moves the player away from the ladder. Platforms are solid again at once.
func let_go() -> void:
	_detach_ladder()
	_restore_drop_collisions()

func _handle_ladder(direction: float, jump_pressed: bool) -> bool:
	if not is_instance_valid(ladder):
		if jump_pressed or is_zero_approx(direction) or ladder_detach_ticks > 0:
			return false
		for candidate: Node2D in get_tree().get_nodes_in_group("ladder"):
			if candidate.can_grab(self, direction):
				ladder = candidate
				for platform: PhysicsBody2D in get_tree().get_nodes_in_group("one_way_platform"):
					add_collision_exception_with(platform)
					_drop_platforms.append(platform)
				global_position.x = ladder.global_position.x
				ladder_tick = 0
				ladder_submotion = 0 if direction < 0 else 3
				var entry := MOTIONS.load_motion(7, ladder_submotion)
				ladder_transition_ticks = entry.duration() if entry != null else 8
				cancel_weapon_state_for_equipment_change()
				_end_dash()
				afterimages.clear()
				dash_jump_trail_active = false
				_clear_wall_visual()
				jump_buffer_ticks = 0
				break
	if not is_instance_valid(ladder):
		return false
	air_jumps_remaining = 1 if equipped_armor("foot") == "double_jump" else 0
	_auto_recover_ticks = 0
	if jump_pressed and direction >= 0:
		_detach_ladder()
		cancel_weapon_state_for_equipment_change()
		velocity.y = 0
		jump_buffer_ticks = 0
		air_move_speed = _effective_run_speed()
		return false
	state = "ladder"
	velocity = Vector2.ZERO
	if attack_data.is_empty() and buster_visual_ticks_remaining == 0 and horizontal_input_axis != 0:
		facing = signi(int(horizontal_input_axis))
	_handle_weapon_input()
	if ladder_transition_ticks > 0:
		ladder_transition_ticks -= 1
		ladder_tick += 1
		if ladder_transition_ticks == 0:
			if ladder_submotion == 2 or ladder_submotion == 5:
				_detach_ladder()
				_restore_drop_collisions()
				queue_redraw()
				return true
			ladder_submotion = 1 if ladder_submotion == 0 else 4
			ladder_tick = 0
	elif attack_data.is_empty() and buster_visual_ticks_remaining == 0:
		if direction != 0:
			var next_submotion := 1 if direction < 0 else 4
			if ladder_submotion != next_submotion:
				ladder_tick = 0
			ladder_submotion = next_submotion
			velocity.y = direction * 120
			move_and_slide()
			ladder_tick += 1
			var top := ladder.global_position.y - 15
			var bottom: float = ladder.global_position.y + ladder.height - 15
			if direction < 0 and global_position.y <= top:
				global_position.y = top
				ladder_submotion = 2
				ladder_tick = 0
				var exit_motion := MOTIONS.load_motion(7, 2)
				ladder_transition_ticks = exit_motion.duration() if exit_motion != null else 8
			elif direction > 0 and (global_position.y >= bottom or is_on_floor()):
				_detach_ladder()
	_update_attack()
	_emit_telemetry()
	queue_redraw()
	return true


func _sound(kind: String) -> void:
	var sound := get_node_or_null("/root/SoundService")
	if sound != null:
		sound.play(kind)
