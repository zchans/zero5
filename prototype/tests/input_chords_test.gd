extends SceneTree

const SCENE := preload("res://scenes/interaction_lab.tscn")
const T := preload("res://scripts/feel_tuning.gd")
var stage: Node2D
var player: FeelPlayer
var failures := 0
var orders := 0
var held: Array[int] = []

func _init() -> void:
	_run.call_deferred()

func _key(code: int, down := true) -> void:
	if down:
		held.append(code)
	else:
		held.erase(code)
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _release() -> void:
	for code in held.duplicate():
		_key(code, false)

func _ticks(count := 1) -> void:
	for i in count:
		await physics_frame
	await process_frame

func _reset(at := Vector2(80, 125)) -> void:
	_release()
	for shot in get_nodes_in_group("player_buster"):
		shot.queue_free()
	player.respawn()
	player.position = at
	player.buster_cooldown_ticks = 0
	await _ticks(2)

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		if failures <= 8:
			push_error(message)

func _run() -> void:
	var settings := root.get_node("SettingsService")
	settings.config_path = "user://chords_test_settings.cfg"
	settings.reset_defaults()
	root.get_node("SessionService").save_path = "user://chords_test_save.json"
	stage = SCENE.instantiate()
	root.add_child(stage)
	player = stage.player
	await _ticks(3)
	await _directions()
	await _dash_edges()
	await _freeze()
	await _resume_and_rebind()
	await _landing_and_timing()
	await _cooldown()
	await _priority()
	await _permutations([], [KEY_LEFT, KEY_C, KEY_Z, KEY_X, KEY_S])
	_check(orders == 120, "all permutation cases ran")
	_release()
	stage.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(settings.config_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://chords_test_save.json"))
	print("INPUT_CHORDS_TEST: %d orders, %d failures" % [orders, failures])
	quit(1 if failures else 0)

func _directions() -> void:
	await _reset()
	_key(KEY_RIGHT)
	_key(KEY_LEFT)
	_key(KEY_S)
	await _ticks()
	var shot := get_first_node_in_group("player_buster") as FeelBusterShot
	_check(player.velocity.x < 0 and shot != null and shot.direction == -1, "latest left turns both body and shot")
	_key(KEY_LEFT, false)
	await _ticks()
	_check(player.velocity.x > 0, "releasing left restores held right")
	await _reset()
	_key(KEY_LEFT)
	_key(KEY_RIGHT)
	await _ticks()
	_check(player.velocity.x > 0, "latest right wins")
	_key(KEY_RIGHT, false)
	await _ticks()
	_check(player.velocity.x < 0, "releasing right restores held left")
	_key(KEY_LEFT, false)
	_key(KEY_RIGHT)
	_key(KEY_LEFT)
	await _ticks()
	_check(player.velocity.x < 0, "re-press within one tick overrides polling history")

func _dash_edges() -> void:
	for release in [false, true]:
		await _reset()
		_key(KEY_C)
		await _ticks(3)
		if release:
			_key(KEY_C, false)
		_key(KEY_LEFT)
		_key(KEY_Z)
		await _ticks()
		_check(player.velocity.x == -T.DASH_SPEED and player.velocity.y < 0, "turn on dash jump, released=%s" % release)
	await _reset()
	_key(KEY_C)
	_key(KEY_C, false)
	await _ticks()
	_check(player.velocity.x == T.DASH_SPEED, "sub-tick dash still starts")
	await _ticks()
	_check(player.dash_ticks == 0 and player.velocity.x == 0, "sub-tick dash ends without sticking")
	await _reset()
	_key(KEY_Z)
	_key(KEY_Z, false)
	await _ticks()
	_check(player.position.y < 125, "sub-tick jump still starts")
	await _ticks(10)
	_check(player.is_on_floor(), "sub-tick jump remains short")

func _freeze() -> void:
	await _reset()
	await physics_frame
	stage._hit("saber-1")
	_key(KEY_Z)
	_key(KEY_C)
	_key(KEY_S)
	_key(KEY_X)
	await _ticks()
	_check(paused and player.is_on_floor() and player.saber_hold_ticks == 0, "hitstop freezes movement and charge")
	_release()
	while paused:
		await _ticks()
	await _ticks()
	_check(player.position.y < 125 and player.dash_jump_trail_active, "short jump and dash survive hitstop")
	_check(player.saber_visual_kind == "saber_air" and get_nodes_in_group("player_buster").size() == 1, "hitstop retains both attacks")
	await _ticks(12)
	_check(player.is_on_floor() and player.dash_ticks == 0 and not player.saber_pending, "released keys do not stick after hitstop")

	await _reset()
	_key(KEY_Z)
	await _ticks(2)
	await physics_frame
	stage._hit("saber-1")
	_key(KEY_Z, false)
	_key(KEY_RIGHT)
	_key(KEY_LEFT)
	await _ticks(5)
	_check(player.velocity.y >= 0, "releasing jump during a freeze cuts ascent")
	_check(player.velocity.x < 0, "opposite directions during hitstop preserve event order")

	await _reset()
	await physics_frame
	stage._hit("saber-1")
	_key(KEY_S)
	await _ticks()
	_release()
	stage.manual_paused = true
	_key(KEY_X)
	_key(KEY_C)
	_key(KEY_Z)
	await _ticks(5)
	stage._close_menu()
	await _ticks()
	_release()
	await _ticks(3)
	_check(player.is_on_floor() and player.dash_ticks == 0 and player.attack_data.is_empty() and get_nodes_in_group("player_buster").is_empty(), "manual pause discards frozen inputs and menu keys")

func _resume_and_rebind() -> void:
	await _reset()
	_key(KEY_X)
	player.suppress_menu_close_inputs_until_released()
	await _ticks()
	_key(KEY_Z)
	_key(KEY_S)
	await _ticks()
	_check(player.velocity.y < 0 and get_nodes_in_group("player_buster").size() == 1, "held menu key leaves other actions responsive")
	_check(player.attack_data.is_empty() and not player.saber_pending, "held confirmation does not start charging")
	await _reset()
	_key(KEY_X)
	_key(KEY_S)
	await _ticks(42)
	_release()
	player.suppress_menu_close_inputs_until_released()
	await _ticks(2)
	_check(player.attack_data.is_empty() and get_nodes_in_group("player_buster").is_empty(), "release inside menu discards charged attacks")
	await _reset()
	var settings := root.get_node("SettingsService")
	settings.rebind_keyboard(&"jump", KEY_U)
	settings.rebind_keyboard(&"dash", KEY_O)
	_key(KEY_U)
	_key(KEY_O)
	_key(KEY_LEFT)
	_key(KEY_S)
	await _ticks()
	var shot := get_first_node_in_group("player_buster") as FeelBusterShot
	_check(player.velocity.x == -T.DASH_SPEED and player.velocity.y < 0 and shot != null and shot.launch_kind == "air", "rebound keys use the same priority")
	_release()
	settings.reset_defaults()

func _landing_and_timing() -> void:
	for delay in [1, 2, 3, 4]:
		await _reset()
		_key(KEY_RIGHT)
		_key(KEY_Z)
		await _ticks(delay)
		_key(KEY_C)
		await _ticks()
		_check((player.velocity.x == T.DASH_SPEED) == (delay <= 3), "dash after jump, delay=%d" % delay)
	for assist in [false, true]:
		await _reset(Vector2(80, 118))
		player.jump_assist_store.assist_jump = assist
		player.velocity.y = 240
		_key(KEY_RIGHT)
		_key(KEY_C)
		_key(KEY_Z)
		await _ticks(3)
		if assist:
			_check(player.velocity.y < 0 and player.velocity.x == T.DASH_SPEED, "assist preserves buffered dash jump across landing")
		else:
			_check(player.is_on_floor() and player.dash_ticks == 0, "classic does not auto-jump or dash on landing")
	player.jump_assist_store.assist_jump = false

	await _reset(Vector2(80, 118))
	player.velocity.y = 240
	_key(KEY_X)
	await _ticks()
	_key(KEY_X, false)
	_key(KEY_X)
	await _ticks()
	_check(player.is_on_floor() and player.saber_attack_family == "combo", "fresh landing slash replaces ending air slash")

func _cooldown() -> void:
	for remaining in [3, 4]:
		await _reset()
		player.buster_cooldown_ticks = remaining + 1
		_key(KEY_S)
		await _ticks()
		_key(KEY_S, false)
		await _ticks(remaining - 1)
		_check(get_nodes_in_group("player_buster").is_empty(), "buffer respects cooldown")
		await _ticks()
		_check(get_nodes_in_group("player_buster").size() == (1 if remaining == 3 else 0), "three tick window, remaining=%d" % remaining)
	await _reset()
	player.buster_cooldown_ticks = 3
	_key(KEY_S)
	await _ticks()
	_release()
	player.invulnerable_ticks = 0
	player.take_damage(1, player.position + Vector2.RIGHT)
	await _ticks(5)
	_check(get_nodes_in_group("player_buster").is_empty(), "hurt cancels pending shot")

func _priority() -> void:
	await _reset(Vector2(120, 43))
	_key(KEY_DOWN)
	_key(KEY_Z)
	_key(KEY_C)
	await _ticks(2)
	_check(player.position.y > 43 and not is_instance_valid(player.ladder) and player.dash_ticks == 0 and player.velocity.y > 0, "drop through before dash and ladder")
	await _reset(Vector2(120, 43))
	_key(KEY_DOWN)
	_key(KEY_UP)
	_key(KEY_Z)
	await _ticks()
	_check(player.velocity.y < 0, "opposite vertical keys are neutral")
	await _reset()
	_key(KEY_R)
	_key(KEY_X)
	_key(KEY_C)
	_key(KEY_Z)
	await _ticks()
	_check(player.position == player.spawn_point and player.attack_data.is_empty() and player.dash_ticks == 0, "reset consumes this tick")
	await _reset()
	_key(KEY_Q)
	_key(KEY_X)
	await _ticks()
	_check(player.active_loadout_id() == "B" and player.attack_data.is_empty() and get_nodes_in_group("player_buster").size() == 1, "switch precedes weapon mapping")
	root.get_node("SettingsService").reset_defaults()

func _permutations(prefix: Array, remaining: Array) -> void:
	if not remaining.is_empty():
		for code in remaining:
			var rest := remaining.duplicate()
			rest.erase(code)
			await _permutations(prefix + [code], rest)
		return
	await _reset()
	for code in prefix:
		_key(code)
	await _ticks()
	var shots := get_nodes_in_group("player_buster")
	var ok: bool = player.velocity.x == -T.DASH_SPEED and player.velocity.y < 0 and player.dash_jump_trail_active \
			and player.saber_visual_kind == "saber_air" and player.air_saber_phase == "open" \
			and player.saber_hold_ticks == 1 and player.buster_hold_ticks == 1 and shots.size() == 1 \
			and shots[0].direction == -1 and shots[0].launch_kind == "air"
	_check(ok, "chord %s: v=%s saber=%s/%s shots=%d" % [prefix, player.velocity, player.saber_visual_kind, player.air_saber_phase, shots.size()])
	orders += 1
