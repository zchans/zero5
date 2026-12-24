extends SceneTree

# 废料峡谷 from the title menu to the result page. The replay only presses buttons: it never
# sets a position, a health value or the state of a machine. `--from=N` starts in room N while
# working on the stage, and then the run does not count as a pass.
const Rooms := preload("res://scripts/canyon/rooms.gd")
const Gharial := preload("res://scripts/canyon/gharial.gd")
const KEYS: Array[StringName] = [&"move_left", &"move_right", &"move_up", &"jump", &"dash", &"main_attack", &"sub_attack"]
var failures := 0
var stage: Node
var p: FeelPlayer
var clock := 0
var shot: StringName
var hold := {}
var deaths := 0
var trace := false

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if ok: return
	failures += 1
	push_error(label)

func _run() -> void:
	_layout()
	var session := root.get_node("SessionService")
	session.save_path = "user://scrap_canyon_test.json"
	change_scene_to_file("res://scenes/initial_menu.tscn")
	for i in 4: await physics_frame
	var at: int = current_scene.MENU_SCENES.find("res://scenes/scrap_canyon.tscn")
	_check(at > 0, "the stage is in the menu")
	current_scene.selected_index = at
	current_scene._activate_selection()
	for i in 6: await physics_frame
	stage = current_scene
	p = stage.player
	shot = p.action_for_weapon("buster")
	p.died.connect(func() -> void:
		deaths += 1
		print("  died in room %d at %s" % [stage.index + 1, _at()]))
	p.hurt.connect(func(amount: int, _from: Vector2, kind: String) -> void:
		print("  hurt %d by %s at %s, room %d" % [amount, kind, _at().round(), stage.index + 1]))
	var from := 0
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--from="): from = int(argument.trim_prefix("--from=")) - 1
		if argument == "--trace": trace = true
	if from:
		stage._enter(from)
		p.global_position = stage.places[from].position + Vector2(36, stage.rooms[from].floor_in - 15)
		p.spawn_point = p.global_position
		stage.camp = from
		await _tick()
	for i in range(from, Rooms.LIST.size()):
		var began := clock
		await call("_room%d" % (i + 1))
		if failures:
			print("stopped in room %d at %s" % [i + 1, _at()])
			break
		if i + 1 < Rooms.LIST.size(): await _through(i)
		if failures: break
		print("room %d %s: %d ticks, hp %d" % [i + 1, Rooms.LIST[i].name, clock - began, p.hp])
	if not failures:
		_check(stage.clear, "the boss goes down")
		_check(from > 0 or stage.freed, "the workers are free")
		_check(deaths == (1 if from else 2) and stage.retries == deaths, "only the two planned deaths")
		_check(session.read_save().is_empty(), "the stage leaves the saved game alone")
		for i in 3: await physics_frame
		var back := InputEventAction.new()
		back.action = &"ui_accept"
		back.pressed = true
		stage._unhandled_input(back)
		for i in 4: await physics_frame
		_check(current_scene.scene_file_path.ends_with("initial_menu.tscn"), "the result page leads back to the title")
	print("SCRAP CANYON: %d ticks, %d deaths, %d failures" % [clock, deaths, failures])
	quit(1 if failures or from else 0)

# --- what can be told without playing -----------------------------------------------------

func _layout() -> void:
	var places := Rooms.places()
	for i in Rooms.LIST.size():
		var room: Dictionary = Rooms.LIST[i]
		var grid := Rooms.grid(room)
		var where: String = room.name
		if i + 1 < Rooms.LIST.size():
			var out: float = places[i].position.y + room.way_out * 16
			_check(is_equal_approx(out, places[i + 1].position.y + Rooms.floor_in(Rooms.LIST[i + 1])), where + ": floors meet at the door")
		if room.has("floor_px"): continue
		_check(grid.has(Vector2i(1, room.way_in)) and not grid.has(Vector2i(1, room.way_in - 1)), where + ": floor behind the entrance")
		for foe: Array in room.get("foes", []):
			if foe[0] == "drone": continue
			var row: int = foe[2] / 16
			for x: float in [foe[1] - foe[3] - 9, foe[1] + foe[3] + 9]:
				_check(grid.has(Vector2i(int(x) / 16, row)) and not grid.has(Vector2i(int(x) / 16, row - 1)), "%s: %s has ground under all of its patrol" % [where, foe[0]])
		for thing: Array in room.get("things", []):
			var foot := Vector2i(int(thing[1]) / 16, int(thing[2]) / 16)
			var pad: bool = room.pads.any(func(q: Array) -> bool: return q[1] == foot.y and foot.x >= q[0] and foot.x < q[0] + q[2])
			_check(grid.has(foot) or pad, "%s: %s stands on something" % [where, thing[0]])
		for s: Array in room.spikes:
			for x in s[2]: _check(grid.has(Vector2i(s[0] + x, s[1] + 1)) and not grid.has(Vector2i(s[0] + x, s[1])), where + ": spikes stand on ground")
		# At most two enemies on any screen, and one turret among them.
		for left in range(0, int(room.size.x * 16) - 239, 8):
			var seen: Array = room.get("foes", []).filter(func(f: Array) -> bool: return f[1] >= left and f[1] < left + 240)
			if room.size.y > 20: continue
			_check(seen.size() <= 2 and seen.filter(func(f: Array) -> bool: return f[0] == "turret").size() <= 1, "%s: crowded at %d" % [where, left])

# --- buttons ------------------------------------------------------------------------------

func _at() -> Vector2:
	return p.global_position - stage.places[stage.index].position

func _tick(keys: Array = []) -> void:
	for key in KEYS:
		if key in keys:
			if not Input.is_action_pressed(key): Input.action_press(key)
		elif Input.is_action_pressed(key): Input.action_release(key)
	clock += 1
	await physics_frame

func _fire() -> Array:
	return [shot] if clock % 14 < 2 else []

# Walks to x, up steps and over gaps. Stops to shoot at what is in the way.
func _go(x: float, limit := 900, fight := true) -> void:
	var up := 0
	for i in limit:
		if stage.passing or failures: return
		var here := _at()
		var d := 1 if x > here.x else -1
		if absf(x - here.x) < 3 and p.is_on_floor(): break
		var keys: Array = [&"move_right" if d > 0 else &"move_left"]
		var foe := _foe(d) if fight else null
		if foe and p.is_on_floor():
			if p.facing == d: keys.clear()
			keys += _fire()
		elif p.is_on_floor() and up == 0:
			var cells: Dictionary = stage.rooms[stage.index]._cells
			var row := int(here.y + 15.5) / 16
			var ahead := Vector2i(int(here.x + d * 16) / 16, row)
			if cells.has(ahead - Vector2i(0, 1)) or not cells.has(Vector2i(int(here.x + d * 10) / 16, row)) and _spikes(ahead) or p.is_on_wall(): up = 20
		if up:
			up -= 1
			if up: keys.append(&"jump")
		await _tick(keys)
	await _tick()
	if absf(_at().x - x) > 8: _check(false, "stuck on the way to %d at %s" % [x, _at()])

# A gap with spikes in it. Any other drop is walked down.
func _spikes(from: Vector2i) -> bool:
	return Rooms.LIST[stage.index].spikes.any(func(s: Array) -> bool: return from.x >= s[0] and from.x < s[0] + s[2] and s[1] >= from.y)

func _foe(d: int) -> Node2D:
	for foe in stage.foes:
		if not is_instance_valid(foe) or foe.dead: continue
		var away: Vector2 = foe.position - p.position
		if away.x * d > 0 and absf(away.x) < 112 and absf(away.y) < 20: return foe
	return null

func _wait(limit: int, until: Callable, keys: Callable = func() -> Array: return []) -> bool:
	for i in limit:
		if until.call(): return true
		if stage.passing and i > 60: return false
		await _tick(keys.call())
	return until.call()

func _through(i: int) -> void:
	var door := float(Rooms.LIST[i].size.x * 16)
	for n in 900:
		if stage.index == i + 1 and not stage.passing: break
		var foe := _foe(1)
		await _tick(_fire() if foe else [&"move_right"] if _at().x < door + 40 else [])
	_check(stage.index == i + 1 and not stage.passing, "the door out of room %d opens, stood at %s" % [i + 1, _at()])
	await _tick()

# One press of the buster at a switch of the room, and the pole it leaves.
func _pole(want: int) -> void:
	for i in 3:
		if stage.pole == want: return
		await _tick([shot])
		await _wait(120, func() -> bool: return stage.pole == want)
	_check(stage.pole == want, "the switch can be hit from %s" % _at())

func _riding(rail: PolarityAnchor) -> bool:
	return p.is_on_floor() and absf(p.position.x - rail.position.x) < 31 and absf(p.position.y + 15 - (rail.position.y - 6)) < 2

func _settle(rail: PolarityAnchor) -> void:
	_check(await _wait(220, rail.is_settled), "a platform arrives")

# From the platform or ledge under the player onto the next one.
func _hop(rail: PolarityAnchor) -> void:
	var d := 1 if rail.position.x > p.position.x else -1
	var key: StringName = &"move_right" if d > 0 else &"move_left"
	# To the edge first.
	for i in 40:
		var ray := PhysicsRayQueryParameters2D.create(p.global_position + Vector2(d * 5, 10), p.global_position + Vector2(d * 5, 22), 1)
		if p.get_world_2d().direct_space_state.intersect_ray(ray).is_empty(): break
		await _tick([key])
	for i in 70:
		var keys: Array = [&"jump"] if i < 16 else []
		if absf(rail.position.x - p.position.x) > 4: keys.append(&"move_right" if rail.position.x > p.position.x else &"move_left")
		await _tick(keys)
		if i > 4 and p.is_on_floor(): break
	await _tick()
	_check(_riding(rail), "a hop lands on the platform, at %s for %s" % [_at(), rail.position - stage.places[stage.index].position])

# Holds the given buttons until Zero dies, then looks at where the retry starts.
func _lose(keys: Array, camp: int) -> void:
	var before := deaths
	for i in 3000:
		if deaths > before: break
		# Over the crate and the foe, into whatever hurts.
		await _tick(keys + ([&"jump"] if not keys.is_empty() and _at().x < 330 and clock % 30 < 20 else []))
	_check(deaths == before + 1, "Zero can die in room %d" % (stage.index + 1))
	await _wait(400, func() -> bool: return p.death_ticks == 0 and p.hp == FeelTuning.MAX_HP)
	for i in 10: await _tick()
	_check(p.hp == FeelTuning.MAX_HP and stage.index == camp, "the retry starts in room %d with full health, got %d with %d" % [camp + 1, stage.index + 1, p.hp])
	_check(p.global_position.distance_to(p.spawn_point) < 4 and p.is_on_floor(), "the retry starts at the checkpoint, at %s" % _at())
	_check(stage.foes.size() == Rooms.LIST[camp].get("foes", []).size(), "the foes are back")

func _face(d: int) -> void:
	if p.facing != d: await _tick([&"move_right" if d > 0 else &"move_left"])
	await _tick()

# --- room by room -------------------------------------------------------------------------

func _room1() -> void:
	await _lose([&"move_right"], 0)
	await _go(748)

func _room2() -> void:
	var before := p.hp
	await _go(92)
	await _pole(Rooms.RED)
	await _settle(stage.rails[0])
	await _hop(stage.rails[0])
	await _face(1)
	await _pole(Rooms.BLUE)
	await _settle(stage.rails[0])
	await _go(420)
	_check(p.hp == before, "the first rail costs no health")

func _room3() -> void:
	await _go(76)
	await _hop(stage.rails[0])
	await _face(1)
	await _pole(Rooms.BLUE)
	await _settle(stage.rails[0])
	await _hop(stage.rails[1])
	await _face(1)
	await _pole(Rooms.RED)
	await _settle(stage.rails[1])
	_check(stage.foes[0].pulled or stage.foes[0].held > 0, "the red pole lifts the hauler off the landing")
	await _go(660)

func _room4() -> void:
	_check(not stage.unlocked(), "the station is locked at first")
	await _go(262)
	_check(stage.freed and stage.unlocked(), "the bypass frees the workers and the way")
	_check(stage.camp == 3, "the station is a checkpoint")
	await _go(440)

func _room5() -> void:
	await _hop(stage.rails[0])
	await _face(1)
	for i in 2:
		await _pole(Rooms.BLUE if i == 0 else Rooms.RED)
		await _settle(stage.rails[i])
		await _hop(stage.rails[i + 1])
		await _face(1)
	await _pole(Rooms.BLUE)
	await _settle(stage.rails[2])
	# Off the last platform and over to the ledge of the door.
	await _go(stage.rails[2].position.x - stage.places[4].position.x + 18, 60, false)
	for i in 60:
		await _tick([&"move_right", &"jump"] if i < 18 else [&"move_right"])
		if i > 4 and p.is_on_floor(): break
	_check(_at().y < 70, "the ledge of the door can be reached, at %s" % _at())
	await _go(205, 300, false)

func _room6() -> void:
	var boss: ScrapBehemoth = stage.boss
	_check(boss.armor_plates == 4 and not stage.unlocked(), "four plates, and the way is shut")
	var up := 0
	for i in 3600:
		if boss.dead or p.death_ticks: break
		var here := _at()
		var away := boss.position.x - p.position.x
		var d := 1 if away > 0 else -1
		var keys: Array = []
		var open := boss.current_state == ScrapBehemoth.State.RECOVER
		if up: up -= 1
		if boss.current_state == ScrapBehemoth.State.CHARGE and absf(away) < 82 and p.is_on_floor() and up == 0: up = 22
		elif not open and boss.armor_plates and boss.polarity_cooldown_remaining == 0 and p.is_on_floor() and up == 0 and boss.current_state == ScrapBehemoth.State.STALK and boss.state_ticks < 40:
			# The switch behind the player.
			keys.append(&"move_left" if d > 0 else &"move_right")
			up = 12
		if up > 0: keys.append(&"jump")
		if not p.is_on_floor():
			if boss.current_state == ScrapBehemoth.State.CHARGE: keys.append(&"move_right" if d > 0 else &"move_left")
			if p.velocity.y > -120 and p.velocity.y < 60 and clock % 6 < 3: keys.append(shot)
		elif up == 0:
			if boss.current_state != ScrapBehemoth.State.CHARGE and absf(away) < 78 and not open and here.x > 34 and here.x < 206: keys.append(&"move_left" if d > 0 else &"move_right")
			elif p.facing != d: keys.append(&"move_right" if d > 0 else &"move_left")
			else: keys += _fire()
		await _tick(keys)
	_check(boss.dead, "the Behemoth goes down, plates left %d, hp %d" % [boss.armor_plates, boss.hp])
	_check(boss.armor_plates < 4, "a change of pole tears plates off")
	await _tick()
	await _wait(60, p.is_on_floor)

func _room7() -> void:
	var healed := p.hp
	await _go(80)
	_check(stage.camp == 6 and healed > 0, "the long pit starts with a checkpoint")
	await _hop(stage.rails[0])
	await _face(1)
	await _pole(Rooms.BLUE)
	await _settle(stage.rails[0])
	await _hop(stage.rails[1])
	await _face(1)
	await _pole(Rooms.RED)
	await _settle(stage.rails[1])
	await _hop(stage.rails[2])
	await _face(1)
	await _pole(Rooms.BLUE)
	await _settle(stage.rails[2])
	await _go(820)

func _room8() -> void:
	await _go(180)
	# Up between the two walls.
	var last := 0
	for i in 500:
		if p.is_on_floor() and _at().y < 100: break
		var keys: Array = [&"move_right"]
		if p.is_on_floor() or p.is_on_wall() and p.velocity.y >= 0 and clock - last > 8: last = clock
		if clock - last < 14 and clock != last: keys.append(&"jump")
		await _tick(keys)
	_check(_at().y < 100, "the wall can be climbed")
	await _go(250)
	_check(stage.camp == 7, "a checkpoint before the boss")

# Reads the poses of the boss as a person would, with no look ahead.
func _room9() -> void:
	await _lose([], 7)
	await _go(250)
	await _through(7)
	var boss: Gharial = stage.boss
	_check(boss.hp == 80, "the boss is whole again after a retry")
	var up := 0
	var charge := 0
	var seen := ""
	for i in 9000:
		if stage.clear or p.death_ticks: break
		if boss.st != seen:
			seen = boss.st
			if trace: print("    %d %s hp %d / %d at %s" % [clock, seen, boss.hp, p.hp, _at().round()])
		if boss.st == "intro":
			await _tick(_fire())
			continue
		var keys: Array = []
		var here := _at()
		var side := 1 if here.x > boss.spot.x else -1
		var behind: bool = side != boss.facing
		var toward: StringName = &"move_left" if side > 0 else &"move_right"
		var from: StringName = &"move_right" if side > 0 else &"move_left"
		var floor: bool = p.is_on_floor()
		var gap: float = (here.x - boss.front()) * boss.facing - 7.5
		var busy := false
		if up: up -= 1
		if boss.held:
			await _tick(_fire() if clock % 4 < 2 else [])
			continue
		for b in boss.blocks:
			var g: float = (here.x - b.at.x) * b.side - 15.5
			if b.st == "lane":
				if g > -30 and g < 110: busy = true
				if not b.high and g > 0 and g < 38 and floor: up = 18
			elif b.st == "charge": busy = busy or b.was == "idle" and absf(here.x - b.at.x) < 40
			elif b.st == "fly" and b.at.y > -30:
				g = (here.x - b.at.x) * signf(boss.spot.x - b.at.x) - 15.5
				if g > -31 and g < 44:
					busy = true
					if floor: up = 18
		if boss.hook and boss.hook.out:
			busy = true
			var g: float = (here.x - boss.hook.position.x) * boss.hook.side - 14.5
			if g > 0 and g < 46 and floor and up == 0: up = 18
		if boss.st in ["bite", "dash", "rewind"]:
			if not behind and (boss.st == "dash" and gap < 48 or boss.st != "dash" and boss.t > 19 and gap < 28) and floor: up = 20
			if not behind and not floor: keys.append(toward)
			elif behind and boss.st == "dash" and not boss.again and absf(here.x - boss.spot.x) > 50: keys.append(toward)
		elif boss.st in ["roar", "leap", "lock", "clamp"]:
			# To the wall on the side of the scrap, up it, and down behind the pile.
			var s := -1 if (boss.spot.x > 120 if boss.st == "roar" else boss.side > 0) else 1
			var wall := 16.0 if s < 0 else 224.0
			var pile: Array = boss.blocks.filter(func(b: Node2D) -> bool: return b.st == "slide")
			var gone: bool = boss.st == "clamp" and not pile.is_empty() and absf(pile[0].at.x - wall) > 26
			if not gone:
				keys.append(&"move_right" if s > 0 else &"move_left")
				if absf(here.x - wall) > 40 and floor: keys.append(&"dash")
				elif floor and up == 0 and boss.st != "roar" and not (boss.st == "leap" and boss.t < 24): up = 18
				elif not floor and p.is_on_wall() and here.y > 52 and p.velocity.y > -60 and up == 0: up = 14
		elif boss.st in Gharial.OPEN and not busy:
			if p.facing == side: keys.append(toward)
		elif not busy:
			var e := absf(here.x - boss.spot.x) - 88
			var space := 224 - here.x if side > 0 else here.x - 16
			if e > 14: keys.append(toward)
			elif e < -14 and space > 24: keys.append(from)
			elif p.facing == side: keys.append(toward)
		if up: keys.append(&"jump")
		# Holds a charge, lets it go when nothing is in the way.
		var free: bool = p.facing == -side and floor and (boss.plates == 0 or behind)
		if boss.st in Gharial.OPEN: keys += _fire()
		elif charge >= 44 and free: charge = 0
		else:
			charge += 1
			keys.append(shot)
		await _tick(keys)
	await _tick()
	for i in 200:
		if stage.clear: break
		await _tick()
	_check(stage.clear, "the Gharial goes down: %s, hp %d, player %d" % [boss.st, boss.hp, p.hp])
