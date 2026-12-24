extends "res://scripts/level_stage.gd"

# Checks the layout of a level for tools/level/check.py. The rules are those of
# layout_checks.gd, on the running rooms; this file only walks through the rooms and
# writes down what was found, as described in tools/level/CHECKS.md.
#   godot --headless --fixed-fps 60 --path prototype res://editor/check_stage.tscn -- --level=FILE --out=FILE [--record=FILE]… [--runner=PORT]
# Records are those of play_stage.gd. They have to be of the same level.
# The check is given up when PORT on this machine closes, see runner_link.gd.
const Checks := preload("res://scripts/runtime/layout_checks.gd")
const Rules := preload("res://scripts/runtime/route_rules.gd")
const Zone := preload("res://scripts/runtime/stage_zone.gd")
const RunnerLink := preload("res://editor/runner_link.gd")
const VERSION := 1
const WATCH := 180  # ticks the guards of a room are watched, as in factory_layout_test.gd

var out := ""
var records: Array[Array] = []  # lines of each file
var findings: Array[Dictionary] = []
var rooms: Array[Dictionary] = []

func _ready() -> void:
	var record_paths := []
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="): out = argument.trim_prefix("--out=")
		if argument.begins_with("--record="): record_paths.append(argument.trim_prefix("--record="))
		if argument.begins_with("--runner="):
			var link := RunnerLink.new(int(argument.trim_prefix("--runner=")))
			link.closed.connect(get_tree().quit.bind(1))
			add_child(link)
	super()
	set_physics_process(false)  # no exits, hazards or retries
	if problems: return _finish()
	for path: String in record_paths:
		var lines := []
		for text in FileAccess.get_file_as_string(path).split("\n", false):
			var line: Variant = JSON.parse_string(text)
			if not line is Dictionary: continue
			if line.has("tick"): line.tick = int(line.tick)  # JSON only knows floats
			lines.append(line)
		records.append(lines)
	_check.call_deferred()

func _retry() -> void: pass

func _finish() -> void:
	var file := FileAccess.open(out, FileAccess.WRITE)
	if file: file.store_string(JSON.stringify({"format": "zero5-check", "schema_version": VERSION,
		"problems": problems, "rooms": rooms, "findings": findings}, "", false))
	get_tree().quit(0 if file and problems.is_empty() else 1)

# Every room that has a spawn, also those that cannot be reached yet.
func _check() -> void:
	var todo := {}  # room id -> a spawn in it
	for room: Dictionary in loaded.level.rooms:
		for item: Dictionary in room.objects:
			if item.kind == "player_start": todo.get_or_add(room.id, item.id)
	for fault: Dictionary in route.faults + loaded.events.faults:
		var finding := fault.merged({"rule": "event" if fault in loaded.events.faults else "link", "marks": []})
		if fault.at == null: finding.erase("at")
		else:
			finding.at = _point(fault.at)
			finding.marks = [_mark("bad", _mouth(fault))]
		findings.append(finding)
	while true:
		for index in route.size():
			if todo.erase(route.zone(index).id): await _check_room(index)
		if todo.is_empty(): break
		var other := Builder.open(level_path, todo.values()[0])
		if other.problems:
			problems = other.problems
			break
		loaded = other
		route = other.route
	_finish()

# What to mark for a fault: the mouth of an exit, an encounter or event, or the player at a spawn.
func _mouth(fault: Dictionary) -> Rect2:
	for room: Dictionary in loaded.level.rooms:
		for item: Dictionary in room.objects:
			if item.id in fault.objects and item.kind == "encounter": return Rect2(item.at, item.size)
			if item.id in fault.objects and item.kind == "event": return Rect2(item.at - Vector2i(7, 7), Vector2(14, 14))
	for index in route.size():
		for way: Dictionary in route.ways(index):
			if way.id in fault.objects: return Passage.mouth(way, route.zone(index).size.x)
	return Rect2(fault.at - Vector2(9, 30), Vector2(18, 30))

func _check_room(index: int) -> void:
	_enter(index)
	for i in 4: await get_tree().physics_frame
	var here := route.zone(index)
	_spawns()
	# Once from every place where one can come in.
	var routes := []
	var from := []
	var doors := []
	for way: Dictionary in route.arrivals(index):
		if Passage.is_door(way.kind) and way.arrives not in doors:
			doors.append(way.arrives)
			_walk_in(way)
		if way.arrives in from: continue
		from.append(way.arrives)
		routes.append(Checks.ways(world, map.size, player, way.arrives - Vector2(0, 15), func(center: Vector2) -> Vector2i:
			return Vector2i(_camera_target(center)) - Checks.VIEW / 2))
		_landings(here, routes[-1])
	for way: Dictionary in route.ways(index): _exit(here, way, routes)
	for group: Dictionary in loaded.events.rooms[here.id].groups:
		if group.trigger == "area": _area(group, routes)
	for item: Dictionary in _objects("boss"): _boss(item)
	await _guards(here, index)

# A player who comes through a door walks from the left edge to the spawn.
func _walk_in(way: Dictionary) -> void:
	var path := Rect2(0, way.arrives.y - 30, way.arrives.x, 30)
	if way.arrives.x <= Passage.HOUSING + 1 or Checks.has_room(world.get_world_2d().direct_space_state, path.grow_side(SIDE_LEFT, -Passage.HOUSING).grow(-0.1)): return
	_found("link", "risk", [way.target], way.arrives, {"why": "walled", "title": "门开在墙里", "more": "从门进来要从房间左边走到这里，中间有地形",
		"marks": [_mark("bad", path)]})

func _found(rule: String, level: String, objects: Array, at: Vector2, more: Dictionary) -> void:
	findings.append({"rule": rule, "level": level, "room": route.zone(zone).id, "objects": objects, "at": _point(at)}.merged(more))

static func _point(at: Vector2) -> Array:
	return [snappedf(at.x, 0.01), snappedf(at.y, 0.01)]

# What the editor draws: a role and a rectangle.
static func _mark(role: String, rect: Rect2) -> Array:
	return [role, rect.position.x, rect.position.y, rect.size.x, rect.size.y]

static func _view(corner: Vector2i) -> Array:
	return _mark("view", Rect2(corner, Checks.VIEW))

func _body(center: Vector2) -> Rect2:
	return Rect2(center - player._body_shape.size / 2, player._body_shape.size)

# Also those that no exit leads to: the editor can start at each of them.
func _spawns() -> void:
	var space := world.get_world_2d().direct_space_state
	# The shut door that one comes through is no ground. For a spawn in it see `near` in level_passages.gd.
	var door := passage.get_children().filter(func(leaf: Node) -> bool: return leaf.position.x == 0)
	for leaf: StaticBody2D in door: leaf.collision_layer = 0
	for item: Dictionary in _objects("player_start"):
		var feet := Vector2(item.at)
		var body := _body(feet - Vector2(0, 15))
		var why := "buried" if not Checks.has_room(space, body.grow(-0.1)) else "floor" if not Checks.floor_at(space, feet) else ""
		if why: _found("spawn", "fail" if why == "buried" else "risk", [item.id], feet, {"why": why, "marks": [_mark("bad", body)]})
	for leaf: StaticBody2D in door: leaf.collision_layer = 1

# --- encounters -------------------------------------------------------------------

# Bosses are measured in _boss() and stay out of the rooms.
func add_enemy(enemy: Dictionary) -> Node2D:
	return super(enemy) if enemy.kind == "guard" else null

# Whether one gets into an area, walking or on a ladder. Jumps are only looked at roughly.
func _area(group: Dictionary, routes: Array) -> void:
	var grounds := []
	for ways: Array in routes: grounds.append_array(ways.map(func(way: Dictionary) -> Dictionary: return way.ground))
	if grounds.is_empty(): return
	var walks := grounds.map(func(ground: Dictionary) -> Rect2: return Rect2(ground.from - 7, ground.y - 30, ground.to - ground.from + 14, 30))
	walks += Checks.ladders(world).map(func(ladder: Dictionary) -> Rect2: return Rect2(ladder.x - 8, ladder.top - 30, 16, ladder.foot - ladder.top + 30))
	var touches := func(rect: Rect2) -> bool: return rect.intersects(group.area)
	if walks.any(touches): return
	var near := walks.any(func(walk: Rect2) -> bool:
		return touches.call(walk.grow_individual(Rules.MAX_GAP, Checks.JUMP, Rules.MAX_GAP, map.size.y)))
	_found("event", "note" if near else "risk", [group.id], group.area.get_center(), {"why": "jump" if near else "far",
		"title": "走过去碰不到触发框" if near else "到不了触发框",
		"more": "要跳起来或落下时才碰得到，可能从旁边绕过去。把框拉到地面" if near else "能站的地方都离它太远，敌人不会出现",
		"marks": [_mark("bad", group.area)]})

# All that the body of a boss covers: it hovers at both ends of its dash.
func _boss(item: Dictionary) -> void:
	var feet := Vector2(item.at)
	var end := feet + Vector2(item.properties.dash * (1 if feet.x < map.size.x / 2.0 else -1), 0)
	var body := func(at: Vector2, rise: int) -> Rect2: return Rect2(at.x - 15, at.y - 61 - rise, 30, 56 + rise)
	var parts := {"hover": body.call(feet, 26), "dash": body.call(feet, 0).merge(body.call(end, 0)), "turn": body.call(end, 26)}
	var space := world.get_world_2d().direct_space_state
	for why: String in parts:
		if Checks.has_room(space, parts[why].grow(-0.1)): continue
		_found("boss", "fail", [item.id], feet, {"why": why, "to": _point(end), "outside": parts[why].position.x < 0 or parts[why].end.x > map.size.x,
			"marks": [_mark("patrol", parts.dash), _mark("bad", parts[why])]})
		return

# --- guards ---------------------------------------------------------------------

func _guards(here: Zone, index: int) -> void:
	var ids := _ids("guard")
	var events := loaded.events
	var there := {}
	for node in world.get_children(): if node is RmzClassicEnemy: there[node.get_meta(&"id")] = node
	var summary := {"id": here.id, "guards": ids.size(), "bosses": _ids("boss").size()}
	rooms.append(summary)
	if ids.is_empty(): return
	# Those who come later are put in their places for a moment.
	var later := _objects("guard").filter(func(item: Dictionary) -> bool: return not there.has(item.id))
	for item: Dictionary in later: there[item.id] = _add_guard({"id": item.id, "at": Vector2(item.at)}.merged(item.properties))
	var guards := ids.map(func(id: String) -> RmzClassicEnemy: return there[id])
	var space := world.get_world_2d().direct_space_state
	var patrols: Array[Rect2] = []
	for i in ids.size():
		var guard: RmzClassicEnemy = guards[i]
		var box := _guard_body(guard)
		box.position += guard.origin - guard.global_position
		patrols.append(box.grow_individual(guard.patrol_distance, 0, guard.patrol_distance, 0))
		# The player comes from where the room is entered, the first way in if there are more,
		# or from where the guard is called up.
		var from := float(here.spawn.x)
		for group: Dictionary in events.rooms[here.id].groups:
			if group.trigger == "area" and events.group_has(group, ids[i]): from = group.area.get_center().x
		var side := -1 if from <= guard.origin.x else 1
		var result := Checks.patrol(space, player, guard.origin, box, guard.patrol_distance, side)
		if result.failed.is_empty() and result.stand.is_finite(): continue
		var marks := [_mark("patrol", patrols[i]), _mark("bad", box)]
		var failed := {}
		for kind: String in result.failed:
			failed[kind] = {"x": result.failed[kind].x}
			if result.failed[kind].has("why"): failed[kind].why = result.failed[kind].why
			# Beyond the sides of the room is solid ground that the editor does not show.
			if kind == "buried": failed[kind].outside = result.failed[kind].x - box.size.x / 2 < 0 \
				or result.failed[kind].x + box.size.x / 2 > map.size.x
			if result.failed[kind].has("lane"):
				marks.append(_mark("shot", result.failed[kind].lane))
				if result.failed[kind].wall.has_area(): marks.append(_mark("bad", result.failed[kind].wall))
			elif result.failed[kind].has("muzzle"): marks.append(_mark("shot", Checks.lane(result.failed[kind].muzzle, box, side)))
		var away := Checks.reach(guard.patrol_distance)
		if not result.stand.is_finite(): failed.stand = {"x": guard.origin.x, "near": away.x, "far": away.y}
		else: marks.append(_mark("player", _body(result.stand)))
		_found("guard", "fail", [ids[i]], guard.origin, {"failed": failed, "side": side, "overlap": result.overlap,
			"stand": _point(result.stand + Vector2(0, 15)) if result.stand.is_finite() else null, "marks": marks,
			"played": _defeats(ids[i])})
	_close(ids, patrols, here.id)
	var width := _guard_body(guards[0]).size.x
	# Those who are sure to be there together are watched as one set.
	var sets := [ids.filter(func(id: String) -> bool: return not later.any(func(item: Dictionary) -> bool: return item.id == id))]
	for group: Dictionary in events.rooms[here.id].groups:
		if not group.begins: continue
		for wave: Array in group.waves: sets.append(wave.slice(0, group.limit).map(func(enemy: Dictionary) -> String: return enemy.id))
	var crowds := sets.map(func(_who: Array) -> Checks.Crowd: return Checks.Crowd.new(Rect2i(Vector2i.ZERO, map.size)))
	var crowd := Checks.Crowd.new(Rect2i(Vector2i.ZERO, map.size))  # all of them, for where they get to
	for tick in WATCH:
		if not guards.all(func(guard: Variant) -> bool: return is_instance_valid(guard)): break
		var boxes: Array[Rect2] = []
		for guard in guards: boxes.append(_guard_body(guard))
		crowd.watch(boxes)
		for i in sets.size():
			var some: Array[Rect2] = []
			for k in ids.size(): some.append(boxes[k] if ids[k] in sets[i] else Rect2())
			crowds[i].watch(some)
		await get_tree().physics_frame
	for item: Dictionary in later: if is_instance_valid(there[item.id]): there[item.id].free()
	var full: Array[Dictionary] = []
	for one: Checks.Crowd in crowds: for screen in one.full: Checks.Crowd._keep(full, screen)
	var potential := crowd.potential(patrols)
	var most := func(screen: Dictionary) -> int: return events.most(here.id, screen.who.map(func(i: int) -> String: return ids[i]))
	var screens := Checks.Crowd.screens(crowd.bounds, potential.boxes)
	if screens: potential.count = maxi(screens.map(most).max(), mini(potential.count, Rules.MAX_VISIBLE))
	summary.merge({"most": crowds.map(func(one: Checks.Crowd) -> int: return one.most.count).max(), "potential": potential.count, "ticks": crowd.ticks})
	# What was seen says more than what is possible with the same guards.
	var possible := screens.filter(func(screen: Dictionary) -> bool:
		return most.call(screen) > Rules.MAX_VISIBLE and not full.any(func(other: Dictionary) -> bool:
			var common: int = screen.who.filter(func(i: int) -> bool: return i in other.who).size()
			return common == mini(screen.who.size(), other.who.size())))
	for screen: Dictionary in full + possible:
		var who: Array = screen.who.map(func(i: int) -> String: return ids[i])
		var boxes: Array = screen.get("boxes", potential.boxes)
		var played := _crowds(here.id, who, patrols[0].size.y, width)
		var level := "fail" if screen.has("tick") or played.get("count", 0) > Rules.MAX_VISIBLE else "risk"
		# Guards that hold a gate are fought together on purpose.
		if passages.any(func(out: Passage) -> bool: return out.outgoing == Passage.Kind.LOCK and out.way.gate == "style"): level = "note"
		var more := {"count": who.size() if screen.has("tick") else most.call(screen), "ticks": crowd.ticks, "locked": level == "note", "played": played,
			"marks": [_view(screen.at)] + screen.who.map(func(i: int) -> Array: return _mark("bad", boxes[i]))}
		if screen.has("tick"): more.tick = screen.tick
		_found("crowd", level, who, Rect2(screen.at, Checks.VIEW).get_center(), more)

# Guards that can stand in each other look like one, and shoot like two. Those that
# are joined by others are one finding.
func _close(ids: Array, patrols: Array[Rect2], room: String) -> void:
	var group := range(ids.size())
	var pairs := []
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			if not patrols[i].intersection(patrols[j]).has_area() or loaded.events.most(room, [ids[i], ids[j]]) < 2: continue
			pairs.append([i, j])
			var old: int = group[j]
			group = group.map(func(of: int) -> int: return group[i] if of == old else of)
	for first: int in ids.size():
		var who := range(ids.size()).filter(func(i: int) -> bool: return group[i] == group[first])
		if who.size() < 2 or who[0] != first: continue
		var here := pairs.filter(func(pair: Array) -> bool: return pair[0] in who)
		var common := here.map(func(pair: Array) -> Rect2: return patrols[pair[0]].intersection(patrols[pair[1]]))
		_found("close", "risk", who.map(func(i: int) -> String: return ids[i]), common[0].get_center(), {
			"pairs": range(here.size()).map(func(k: int) -> Array: return [ids[here[k][0]], ids[here[k][1]], common[k].size.x]),
			"marks": who.map(func(i: int) -> Array: return _mark("patrol", patrols[i])) + common.map(func(rect: Rect2) -> Array: return _mark("bad", rect))})

static func _guard_body(guard: RmzClassicEnemy) -> Rect2:
	var shape := guard._body_collision
	return shape.global_transform * shape.shape.get_rect()

# --- landings --------------------------------------------------------------------

# Ground that can only be entered without seeing the landing first.
func _landings(here: Zone, ways: Array[Dictionary]) -> void:
	for way in ways:
		if not way.has("missing") or not Checks.hidden(way.missing): continue
		var known := func(other: Dictionary) -> bool: return other.rule == "blind" and other.room == here.id and [other.from, other.to] == [_point(way.from), _point(way.to)]
		if findings.any(known): continue  # also from another way in
		var span := Vector2i(way.ground.from, way.ground.to)
		var played := _played_landings(here.id, way.ground, way.source)
		var level := "risk"
		if played: level = "fail" if played.hidden else "note"
		_found("blind", level, [], (way.from + way.to) / 2, {"from": _point(way.from), "to": _point(way.to), "gap": way.gap,
			"missing": _missing(way.missing), "played": played,
			"marks": [_view(Vector2i(_camera_target(way.from - Vector2(0, 15))) - Checks.VIEW / 2), _mark("player", _body(way.from - Vector2(0, 15))),
				_mark("bad", Rect2(way.missing.start, way.to.y - Checks.HEADROOM, mini(span.y - span.x, Rules.LANDING), Checks.HEADROOM + Checks.SURFACE))]})

static func _missing(measured: Dictionary) -> Dictionary:
	return {"x": measured.missing_x - measured.narrow, "above": measured.above, "below": measured.below}

# An exit that running, jumping, dashing and ladders do not lead to, from any way in.
func _exit(here: Zone, way: Dictionary, routes: Array) -> void:
	var space := world.get_world_2d().direct_space_state
	var known: Array[Dictionary] = []  # the ground that one gets to
	for ways: Array in routes: known.append_array(ways.map(func(other: Dictionary) -> Dictionary: return other.ground))
	# Where one stands to leave, see reached() of factory_passage.gd.
	var goals := Checks.surfaces(world, map.size.x).filter(func(ground: Dictionary) -> bool:
		return absf(ground.y - way.at.y) < 6 and ground.from < way.at.x + Passage.REACH and ground.to > way.at.x - Passage.REACH)
	if way.kind in [Zone.Exit.LADDER, Zone.Exit.DROP]:
		var ladders := Checks.ladders(world).filter(func(ladder: Dictionary) -> bool:
			return absf(ladder.x - way.at.x) < Passage.REACH and (ladder.top < 52 if way.kind == Zone.Exit.LADDER else ladder.top < way.at.y + 24 and ladder.foot > way.at.y - 24))
		if known.any(func(ground: Dictionary) -> bool: return ladders.any(func(ladder: Dictionary) -> bool: return Checks.can_climb(space, ground, ladder))): return
		if way.kind == Zone.Exit.LADDER:
			if ladders and known: _found("exit", "risk", [way.id], way.at, {"why": "climb",
				"marks": [_mark("bad", Rect2(ladders[0].x - 8, ladders[0].top, 16, ladders[0].foot - ladders[0].top))]})
			return
	if goals.is_empty():
		# A door also opens for who jumps at it.
		if not Passage.is_door(way.kind): _found("exit", "fail", [way.id], way.at,
			{"why": "floor", "marks": [_mark("bad", _body(way.at - Vector2(0, 15)))]})
		return
	var near := {}
	for ground in known:
		for goal: Dictionary in goals:
			if ground.y == goal.y and ground.from == goal.from: return
			var gap := maxi(0, maxi(goal.from - ground.to, ground.from - goal.to))
			if near.is_empty() or gap + absf(ground.y - goal.y) < near.gap + absf(near.rise):
				near = {"gap": gap, "rise": ground.y - goal.y, "ground": ground, "goal": goal}
	if near.is_empty(): return
	var from := Vector2(clampi(int(way.at.x), near.ground.from, near.ground.to), near.ground.y)
	var played := _played_landings(here.id, near.goal)
	_found("exit", "note" if played else "risk", [way.id], way.at, {"why": "far", "from": _point(from), "gap": near.gap, "rise": near.rise, "played": played,
		"marks": [_mark("bad", Rect2(near.goal.from, near.goal.y - 2, near.goal.to - near.goal.from, 4)), _mark("player", _body(from - Vector2(0, 15)))]})

# --- what playtests of the same level showed -----------------------------------------

func _defeats(id: String) -> Dictionary:
	for i in records.size():
		for line: Dictionary in records[i]:
			if line.get("type") == "defeat" and line.id == id: return {"record": i, "tick": line.tick}
	return {}

# The most of these guards that were in view at once.
func _crowds(room: String, who: Array, height: float, width: float) -> Dictionary:
	var most := {}
	for i in records.size():
		for line: Dictionary in records[i]:
			if line.get("type") != "tick" or line.get("room") != room: continue
			var view := Rect2(line.camera[0], line.camera[1], Checks.VIEW.x, Checks.VIEW.y)
			var count := 0
			for id: String in who:
				if id not in line.guards: continue
				var at: Array = line.guards[id]
				if view.intersects(Rect2(at[0] - width / 2, at[1] - height, width, height)): count += 1
			if count > most.get("count", 0): most = {"record": i, "tick": line.tick, "count": count}
	return most

static func _stood(line: Dictionary, ground: Dictionary) -> bool:
	return absf(line.player[1] - ground.y) < 1 and line.player[0] > ground.from - 8 and line.player[0] < ground.to + 8

# The least favourable landing on this ground, coming from `source` if given, or nothing.
func _played_landings(room: String, ground: Dictionary, source := {}) -> Dictionary:
	var worst := {}
	for i in records.size():
		var off := {}  # the last tick on the ground before this flight
		var views: Array[Vector2i] = []
		var rising := false
		for line: Dictionary in records[i]:
			if line.get("type") != "tick" or line.get("room") != room:
				if line.get("type") in ["room", "death", "restart"]: off = {}
				continue
			var view := Vector2i(Vector2(line.camera[0], line.camera[1]).round())
			if not line.has("on"):
				if views.is_empty() and off: rising = line.player[1] < off.player[1]
				views.append(view)
				continue
			if line.on == "floor" and off and views and _stood(line, ground) and (source.is_empty() or _stood(off, source)):
				views.append(view)
				var land := Vector2i(roundi(line.player[0]), roundi(ground.y))
				var span := Vector2i(ground.from, ground.to)
				var depart := roundi(off.player[0])
				var missing := Checks.measure(Vector2i(Vector2(off.camera[0], off.camera[1]).round()), span, depart, land)
				var lead := Checks.lead(views, span, depart, land)
				var hidden: bool = Checks.hidden(missing) > 0 and (rising or lead < Checks.DESCENT_LEAD)
				if worst.is_empty() or hidden and (not worst.hidden or lead < worst.lead):
					worst = {"record": i, "tick": off.tick, "landed": line.tick, "jump": rising, "lead": lead, "hidden": hidden,
						"missing": _missing(missing)}
			off = line
			views.clear()
	return worst
