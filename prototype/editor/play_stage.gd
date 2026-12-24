extends "res://scripts/level_stage.gd"

# Plays a snapshot of a map for tools/level/play.py and writes down what happens,
# as described in tools/level/PLAYTEST.md. Builds leave this folder out.
#   godot --path prototype res://editor/play_stage.tscn -- --session=DIR --digest=sha256:… [--from=ID] [--replay=FILE] [--runner=PORT]
# DIR holds level.json and receives record.jsonl. The save data has to be in it too.
# The game ends when PORT on this machine closes, see runner_link.gd.
const Shot := preload("res://scripts/classic_enemy_projectile.gd")
const BossShot := preload("res://scripts/scrap_projectile.gd")
const View := preload("res://scripts/runtime/route_rules.gd")
const RunnerLink := preload("res://editor/runner_link.gd")
const FORMAT := "zero5-playtest"
const VERSION := 2  # check.py needs the `on` of 2
const RESTART_KEY := KEY_F5
const LEAVE_KEY := KEY_F10
const FEET := Vector2(0, 15)  # from the player's centre; the map gives feet

class Step extends Node:
	signal taken
	func _init(priority: int) -> void: process_physics_priority = priority
	func _physics_process(_delta: float) -> void: taken.emit()

var options := {"session": "", "digest": "", "from": "", "replay": "", "runner": ""}
var record: FileAccess
var tick := 0        # number of the tick to be written next
var guards := {}     # object id -> node, of the current room, with the bosses
var shots := []      # [node, guard id, tick] of those in the air
var replay := []     # ticks of an earlier record
var orders := []     # what its player did besides the game's own keys
var _why := "start"  # why the next room is entered; empty: through an exit
var _killer := {}
var _restart_asked := false
var _menu_retry := false
var _rearmed := false  # the menu touched the weapons, which drops a charge
var _cleared := false
var _told := 0         # lines of run.log that were written
@onready var inputs: FrameSnapshot = get_node("/root/FrameInput")
@onready var settings: GameSettingsStore = get_node("/root/SettingsService")

func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		for key: String in options:
			if argument.begins_with("--%s=" % key): options[key] = argument.trim_prefix("--%s=" % key)
	leave_name = "编辑器"
	start = options["from"]
	level_path = options.session.path_join("level.json")
	# Before everything else in a tick, and after the view has settled.
	for step: Array in [[FrameSnapshot.Phase.INPUT + 1, _before], [FrameSnapshot.Phase.VIEW + 1, _after]]:
		var node := Step.new(step[0])
		node.taken.connect(step[1])
		add_child(node)
	settings.active_loadout_changed.connect(func(_loadout: String) -> void: _rearmed = true)
	settings.loadout_changed.connect(func(_loadout: String, _main: String, _sub: String) -> void: _rearmed = true)
	if options.runner:
		var link := RunnerLink.new(int(options.runner))
		link.closed.connect(_finish.bind("stopped"))
		add_child(link)
	super()
	settings_menu.leave_hint = "结束试玩"

func _open() -> bool:
	if not options.session or not OS.get_user_data_dir().simplify_path().begins_with(options.session.simplify_path() + "/"):
		problems.append("试玩：存档目录 %s 不在试玩目录里，没有启动，正式存档不受影响" % OS.get_user_data_dir())
		return _refuse()
	record = FileAccess.open(options.session.path_join("record.jsonl"), FileAccess.WRITE)
	if not record:
		problems.append("试玩：写不了记录，%s" % error_string(FileAccess.get_open_error()))
		return _refuse()
	var digest := "sha256:" + FileAccess.get_sha256(level_path)
	if digest != options.digest:
		problems.append("试玩：关卡文件的摘要是 %s，应为 %s" % [digest, options.digest])
		return _refuse()
	if options.replay and not _read_replay(): return _refuse()
	if not super(): return _refuse()
	get_window().title = "试玩 %s，从 %s 出发 · %s 从入口重来 · %s 返回编辑器" % [route.title, loaded.level.start,
		InputPrompts.key_name(RESTART_KEY), InputPrompts.key_name(LEAVE_KEY)]
	_write({"type": "start", "format": FORMAT, "schema_version": VERSION, "level": loaded.level.id, "digest": digest,
		"entrance": loaded.level.start, "settings": _settings(), "notes": loaded.notes})
	return true

func _refuse() -> bool:
	for problem in problems: printerr(problem)
	if record: _write({"type": "refused", "problems": problems})
	record = null
	get_tree().quit(1)
	return false

func _invalid_data() -> void:
	problems.append("试玩：房间 %s 的数据不完整" % route.zone(zone).id)
	_refuse()

func _write(line: Dictionary) -> void:
	if not record: return
	record.store_line(JSON.stringify(line, "", false))
	record.flush()  # what is written stays if the game is stopped from outside

func _event(type: String, line := {}) -> void:
	_write({"type": type, "tick": tick, "room": route.zone(zone).id}.merged(line))

static func _at(point: Vector2) -> Array:
	return [snappedf(point.x, 0.01), snappedf(point.y, 0.01)]

func _settings() -> Dictionary:
	return {"assist_jump": settings.assist_jump, "active_loadout": settings.active_loadout, "loadouts": settings.loadouts,
		"armor_chips": settings.armor_chips}

# --- one tick -------------------------------------------------------------------

func _before() -> void:
	if options.replay: _feed()
	# Leaves the old room at the end of the tick, like a retry, so that every run
	# from the entrance starts alike.
	if _restart_asked and not _why:
		_restart_asked = false
		_why = "restart"
		_event("restart")
		(func() -> void:
			elapsed = 0
			retries = 0
			kept.clear()
			props_runtime.forget()
			_cleared = false
			_enter(0)).call_deferred()

func _after() -> void:
	if not record or _cleared: return
	var line := {"type": "tick", "tick": tick, "frame": Engine.get_physics_frames(), "room": route.zone(zone).id, "held": {}}
	for action in FrameSnapshot.ACTIONS:
		if inputs.held(action): line.held[action] = snappedf(inputs.strength(action), 0.001)
	for edge: Array in [["pressed", inputs.pressed], ["released", inputs.released]]:
		var actions := FrameSnapshot.ACTIONS.filter(edge[1])
		if actions: line[edge[0]] = actions
	if inputs.direction_edge: line.direction_edge = inputs.direction_edge
	line.merge({"player": _at(player.position + FEET), "hp": player.hp, "state": player.state,
		"camera": _at(camera.get_screen_center_position() - Vector2(View.WIDTH, View.HEIGHT) / 2), "guards": {}})
	if player.ladder: line.on = "ladder"
	elif player.is_on_floor(): line.on = "floor"
	for id: String in guards:
		var guard: Variant = guards[id]
		if not is_instance_valid(guard) or guard.dead: continue
		if guard is Hellbat: line.get_or_add("bosses", {})[id] = _at(guard.position) + [guard.hp, guard.phase]
		else: line.guards[id] = _at(guard.position) + [guard.state]
	# Freed nodes must not stay in here: a loop over keys that were freed never ends.
	shots = shots.filter(func(shot: Array) -> bool: return is_instance_valid(shot[0]) and not shot[0].is_queued_for_deletion())
	if shots: line.shots = shots.map(func(shot: Array) -> Array: return _at(shot[0].position) + [shot[1]])
	# Ticks since the room was entered, as level_events.gd counts them.
	line.in_room = run.tick
	_tell_run()
	_write(line)
	tick += 1
	if clear:
		_cleared = true
		_event("clear", {"in_room": run.tick + 1, "by": ended_by if ended_by else passage.way.id, "elapsed": elapsed, "retries": retries})
	_take_orders()

# --- what happens in the room -----------------------------------------------------

# What went on with the encounters, on lines of its own before that of the tick.
func _tell_run() -> void:
	while run and _told < run.log.size():
		_event(run.log[_told].type, run.log[_told])
		_told += 1

func _enter(index: int, from_x := -1.0, keep_old := false, by := {}) -> void:
	var entry := {"why": _why} if _why else {"why": "exit", "by": by.id}
	_tell_run()
	super(index, from_x, keep_old, by)
	_why = ""
	_killer = {}
	guards.clear()
	shots.clear()
	_told = 0
	if problems: return
	for node in world.get_children(): _on_child(node)
	world.child_entered_tree.connect(_on_child)
	player.hurt.connect(_on_hurt)
	player.died.connect(_on_died)
	_event("room", entry)

func _retry() -> void:
	if _why: return  # a restart from the entrance is on its way
	_menu_retry = _menu_retry or settings_menu.is_menu_open()
	_why = "menu" if _menu_retry else "death" if player.hp == 0 or _killer else "key"
	super()

func _on_child(node: Node) -> void:
	if node.has_meta(&"id"):
		var id: String = node.get_meta(&"id")
		guards[id] = node
		node.defeated.connect(func(_guard: Node) -> void: _event("defeat", {"id": id}))
	elif node is Shot or node is BossShot:
		var by: Variant = guards.find_key(node.shooter if node is Shot else node.get_meta(&"shooter", null))
		shots.append([node, by if by else "", tick])

# The source is the shot or guard that stands exactly where the damage came from.
func _on_hurt(amount: int, at: Vector2, kind: String) -> void:
	var line := {"by": "", "cause": kind, "damage": amount, "hp": player.hp, "player": _at(player.position + FEET), "at": _at(at)}
	match kind:
		"enemy_projectile", "scrap_debris":
			line.cause = "shot"
			for shot: Array in shots:
				if is_instance_valid(shot[0]) and shot[0].global_position == at:
					line.by = shot[1]
					line.fired = shot[2]
		"enemy_contact", "contact":
			line.cause = "touch"
			for id: String in guards:
				if is_instance_valid(guards[id]) and guards[id].global_position == at: line.by = id
	_event("hit", line)
	_killer = {"by": line.by, "cause": line.cause} if player.hp == 0 else {}

func _on_died() -> void:
	if not _killer: _killer = {"by": "", "cause": "fall" if player.global_position.y > player.fall_limit_y else "hazard"}
	_event("death", _killer.merged({"player": _at(player.position + FEET)}))

# --- menu, keys and the way back ----------------------------------------------------

func _open_settings_menu() -> void:
	if options.replay: return _leave()
	super()
	_rearmed = false

func _close_settings_menu() -> void:
	super()
	_event("menu", {"retry": _menu_retry, "rearmed": _rearmed, "settings": _settings()})
	_menu_retry = false

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode in [RESTART_KEY, LEAVE_KEY] \
			and not GameSettingsStore.ACTION_NAMES.any(event.is_action):
		if event.keycode == LEAVE_KEY: _leave()
		elif not options.replay: _restart_asked = true
	elif not clear: super(event)
	elif InputPrompts.is_result_retry(event):
		if not options.replay: _restart_asked = true
	elif event.is_action_pressed("pause") or event.is_action_pressed("ui_accept"): _leave()

func _leave() -> void:
	_finish("left")

func _finish(why: String) -> void:
	if not record: return
	_event("end", {"why": why})
	record = null
	process_mode = PROCESS_MODE_DISABLED
	get_node("/root/SoundService").quit_game()

func _exit_tree() -> void:
	if record: _event("end", {"why": "closed"})
	record = null
	super()

# --- replaying an earlier record ------------------------------------------------------

func _read_replay() -> bool:
	for text in FileAccess.get_file_as_string(options.replay).split("\n", false):
		var line: Variant = JSON.parse_string(text)
		if not line is Dictionary: continue
		match line.get("type"):
			"tick": replay.append(line)
			"restart", "menu": orders.append(line)
			"start": _use(line.get("settings", {}))
	if not replay: problems.append("试玩：%s 不是试玩记录" % options.replay.get_file())
	return not replay.is_empty()

func _use(chosen: Dictionary) -> void:
	if not chosen: return
	settings.assist_jump = chosen.assist_jump
	for loadout: String in chosen.loadouts:
		for slot: String in chosen.loadouts[loadout]: settings.set_loadout_weapon(loadout, slot, chosen.loadouts[loadout][slot])
	settings.set_active_loadout(chosen.active_loadout)
	for slot: String in chosen.get("armor_chips", {}): settings.set_armor_chip(slot, chosen.armor_chips[slot])

# The menu stops the game between two ticks, so what was done in it comes before the
# next one. A room that is entered again is then complete when that tick begins.
func _take_orders() -> void:
	while orders and orders[0].tick <= tick:
		var order: Dictionary = orders.pop_front()
		if order.type == "restart":
			_restart_asked = true
			continue
		_use(order.settings)
		_rearmed = order.get("rearmed", false)
		if _rearmed: player.cancel_weapon_state_for_equipment_change()
		_menu_retry = order.retry
		if order.retry: player.respawn()
		_close_settings_menu()

# Puts the recorded keys in the place of the real ones.
func _feed() -> void:
	_take_orders()
	if tick >= replay.size() or _cleared and not _restart_asked and not _why:
		_finish("replayed")
		return
	var line: Dictionary = replay[tick]
	var held: Dictionary = line.get("held", {})
	inputs.direction_edge = int(line.get("direction_edge", 0))
	for action in FrameSnapshot.ACTIONS:
		inputs._strength[action] = float(held.get(String(action), 0))
		inputs._held[action] = held.has(String(action))
		inputs._pressed[action] = String(action) in line.get("pressed", [])
		inputs._released[action] = String(action) in line.get("released", [])
