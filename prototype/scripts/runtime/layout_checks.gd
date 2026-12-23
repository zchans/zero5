extends RefCounted

# Rules for where guards stand, how many are in view and whether a landing can be
# seen. The factory's tests and the checks of the level editor both call these.
# Lengths are px. Geometry is read from the bodies of the running room, so it is
# the one the game itself collides with.
const Rules := preload("res://scripts/runtime/route_rules.gd")
const VIEW := Vector2i(Rules.WIDTH, Rules.HEIGHT)
const NORMAL := FeelBusterShot.PROFILES[FeelBusterShot.ChargeLevel.NORMAL]
const KINDS := ["idle", "run"]  # a shot leaves lower while running
# Where the player stops to shoot, from the guard. A guard that walks further than
# most needs more room.
const STAND := Vector2i(56, 96)
const COMMON_PATROL := 12
# What has to be in view of a landing: the ground, and air for the sprite below the HUD.
const HUD := 16
const HEADROOM := 30
const SURFACE := 2
const BODY := 15  # half the height of the player
# Fully visible frames before contact when a landing starts out of view. Falling
# at 7 px a frame with the player as high as the sprite allows leaves 14.
const DESCENT_LEAD := 14

# --- how many guards are in view --------------------------------------------------

# The guards of one room, watched for some time.
class Crowd:
	var bounds: Rect2i
	var most := {"count": 0, "at": Vector2i.ZERO, "tick": 0, "boxes": []}
	var full: Array[Dictionary] = []  # the different screens with too many guards, see screens()
	var seen: Array[Rect2] = []  # all that each guard covered so far
	var ticks := 0

	func _init(area: Rect2i) -> void: bounds = area

	# A guard that is not there has a box without area.
	func watch(boxes: Array[Rect2]) -> void:
		for i in boxes.size():
			if i == seen.size(): seen.append(boxes[i])
			else: seen[i] = seen[i].merge(boxes[i])
		var now := peak(bounds, boxes)
		if now.count > most.count: most = {"count": now.count, "at": now.at, "tick": ticks, "boxes": boxes.duplicate()}
		if now.count > Rules.MAX_VISIBLE:
			for screen in screens(bounds, boxes): _keep(full, screen.merged({"tick": ticks, "boxes": boxes.duplicate()}))
		ticks += 1

	# If every guard could be anywhere on its patrol at the same time.
	func potential(patrols: Array[Rect2]) -> Dictionary:
		var sweeps := []
		for i in patrols.size(): sweeps.append(patrols[i].merge(seen[i]) if i < seen.size() and seen[i].has_area() else patrols[i])
		return peak(bounds, sweeps).merged({"boxes": sweeps})

	# The different sets of too many guards that fit on one screen, as indices in `who`.
	# None of them is part of another.
	static func screens(bounds: Rect2i, boxes: Array) -> Array[Dictionary]:
		var ranges := _ranges(bounds, boxes)
		var found: Array[Dictionary] = []
		# The first screen that shows all of a set starts where one of them comes into view.
		var xs := ranges.map(func(span: Rect2i) -> int: return span.position.x)
		var ys := ranges.map(func(span: Rect2i) -> int: return span.position.y)
		xs.sort()
		ys.sort()
		for x: int in xs:
			for y: int in ys:
				var at := Vector2i(x, y)
				var who := range(ranges.size()).filter(func(i: int) -> bool: return ranges[i].has_point(at))
				if who.size() > Rules.MAX_VISIBLE: _keep(found, {"who": who, "at": at})
		return found

	static func _keep(found: Array[Dictionary], screen: Dictionary) -> void:
		var within := func(some: Dictionary, all: Dictionary) -> bool: return some.who.all(func(i: int) -> bool: return i in all.who)
		if found.any(func(other: Dictionary) -> bool: return within.call(screen, other)): return
		found.assign(found.filter(func(other: Dictionary) -> bool: return not within.call(other, screen)))
		found.append(screen)

	# The integer camera origins from which each box is seen with positive area, including
	# the last allowed origin. Merely touching a box edge does not count.
	static func _ranges(bounds: Rect2i, boxes: Array) -> Array[Rect2i]:
		var origins := Rect2i(bounds.position, bounds.size - VIEW + Vector2i.ONE)
		var ranges: Array[Rect2i] = []
		for box: Rect2 in boxes:
			var first := Vector2i(box.position.floor()) - VIEW + Vector2i.ONE
			var visible := origins.has_area() and box.has_area()
			ranges.append(origins.intersection(Rect2i(first, Vector2i(box.end.ceil()) - first)) if visible else Rect2i())
		return ranges

	# Pass one box per guard. Distinct guards with identical boxes still count.
	static func peak(bounds: Rect2i, boxes: Array) -> Dictionary:
		var best := {"count": 0, "at": bounds.position}
		var ranges := _ranges(bounds, boxes).filter(func(span: Rect2i) -> bool: return span.has_area())
		var starts := {}
		for span: Rect2i in ranges: starts[span.position.x] = true
		# Counts only increase where a guard enters. At each such X, sweep the
		# vertical spans of active guards, combining tied arrivals and departures.
		var xs := starts.keys()
		xs.sort()
		for x: int in xs:
			var events := {}
			for span: Rect2i in ranges:
				if x < span.position.x or x >= span.end.x: continue
				events[span.position.y] = events.get(span.position.y, 0) + 1
				events[span.end.y] = events.get(span.end.y, 0) - 1
			var ys := events.keys()
			ys.sort()
			var count := 0
			for y: int in ys:
				count += events[y]
				if count > best.count:
					best = {"count": count, "at": Vector2i(x, y)}
		return best

# --- whether a guard can be shot --------------------------------------------------

# How much of a normal shot at this height meets the box.
static func overlap(box: Rect2, y: float) -> float:
	var half: float = NORMAL.collision.y / 2
	return maxf(0, minf(y + half, box.end.y) - maxf(y - half, box.position.y))

static func floor_at(space: PhysicsDirectSpaceState2D, feet: Vector2) -> bool:
	var hit := space.intersect_ray(PhysicsRayQueryParameters2D.create(feet - Vector2.DOWN, feet + Vector2.DOWN, 1))
	return not hit.is_empty() and absf(hit.position.y - feet.y) < 0.1 and hit.normal.y < 0

# Nothing in it, not even a one-way step: those stop a shot from any side.
static func is_clear(space: PhysicsDirectSpaceState2D, rect: Rect2) -> bool:
	return _touched(space, rect, 1).is_empty()

# Nothing in it that keeps a body out. One can stand and walk in front of a one-way step.
static func has_room(space: PhysicsDirectSpaceState2D, rect: Rect2) -> bool:
	return _touched(space, rect, 64).all(func(hit: Dictionary) -> bool: return hit.collider.is_in_group("one_way_platform"))

static func _touched(space: PhysicsDirectSpaceState2D, rect: Rect2, most: int) -> Array[Dictionary]:
	var query := PhysicsShapeQueryParameters2D.new()
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	query.shape = shape
	query.transform = Transform2D(0, rect.get_center())
	query.collision_mask = 1
	return space.intersect_shape(query, most)

# How far from the guard a player is looked for: one that patrols far is met further away.
static func reach(radius: float) -> Vector2i:
	return STAND + Vector2i.ONE * maxi(0, ceili(radius) - COMMON_PATROL)

# Centres of a player who stands on firm ground with headroom, on one side of the
# guard: level ground first, then nearby ledges. The guard's height never moves the
# player, so a misplaced guard is not met halfway.
static func stands(space: PhysicsDirectSpaceState2D, size: Vector2, feet: Vector2, radius: float, side: int) -> Array[Vector2]:
	var found: Array[Vector2] = []
	var away := reach(radius)
	for dy in range(0, ceili(size.y) + 1):
		for sign_y: int in ([-1, 1] if dy else [1]):
			for distance in range(away.y, away.x - 1, -1):
				var at := feet + Vector2(side * distance, sign_y * dy)
				var half := Vector2(size.x / 2, 0)
				if not floor_at(space, at - half) or not floor_at(space, at + half): continue
				var center := at - Vector2(0, size.y / 2)
				if has_room(space, Rect2(center - size / 2, size).grow(-0.1)): found.append(center)
	return found

# The way of a normal shot from the muzzle to the near side of the target.
static func lane(muzzle: Vector2, target: Rect2, side: int) -> Rect2:
	var way := Rect2(muzzle - NORMAL.collision / 2, NORMAL.collision)
	if side < 0:
		way.end.x = target.position.x
	else:
		way.size.x = way.end.x - target.end.x
		way.position.x = target.end.x
	return way

# Checks one guard along its whole patrol. `feet` is its foot point, `box` its body
# there and `side` where the player comes from. In the result, `stand` is the centre
# of the shooting player or INF, `overlap` the least per kind of shot, and `failed`
# holds what is wrong, each with the guard's x: "floor", "buried", "idle" and "run".
# Factory rooms are held to the `strict` rule: the first place to stand has to do.
static func patrol(space: PhysicsDirectSpaceState2D, player: FeelPlayer, feet: Vector2, box: Rect2, radius: float, side := -1, strict := false) -> Dictionary:
	var result := {"stand": Vector2.INF, "overlap": {}, "failed": {}, "samples": 0}
	var reach := ceili(radius)
	for i in range(0, 2 * reach + 1):
		var dx := (i + 1) / 2 * (1 if i % 2 else -1)  # the foot point first
		result.samples += 1
		var x := feet.x + dx
		if not floor_at(space, Vector2(x, feet.y)): result.failed.get_or_add("floor", {"x": x})
		if not has_room(space, Rect2(box.position + Vector2(dx, 0), box.size).grow(-0.1)): result.failed.get_or_add("buried", {"x": x})
	var first := {}
	for stand in stands(space, player._body_shape.size, feet, 0.0 if strict else radius, side):
		var shots := _shots(space, player, stand, box, reach, side, strict)
		if first.is_empty() or shots.failed.is_empty(): first = shots
		if strict or shots.failed.is_empty(): break
	result.stand = first.get("stand", Vector2.INF)
	result.overlap = first.get("overlap", {})
	result.failed.merge(first.get("failed", {}))
	return result

static func _shots(space: PhysicsDirectSpaceState2D, player: FeelPlayer, stand: Vector2, box: Rect2, reach: int, side: int, strict: bool) -> Dictionary:
	var result := {"stand": stand, "overlap": {}, "failed": {}}
	for kind: String in KINDS:
		var muzzle := stand + player.buster_muzzle_local_position(kind, -side)
		result.overlap[kind] = overlap(box, muzzle.y)
		if result.overlap[kind] < Rules.MIN_OVERLAP:
			result.failed[kind] = {"why": "miss", "x": box.get_center().x, "muzzle": muzzle}
			continue
		# From the near end of the patrol to the far one, as long as the guard is in view.
		for i in range(-reach, reach + 1):
			var target := Rect2(box.position + Vector2(-side * i, 0), box.size)
			if not strict and absf(target.get_center().x - stand.x) > Rules.WIDTH / 2: break
			var way := lane(muzzle, target, side)
			if way.size.x <= 0 or not is_clear(space, way):
				result.failed[kind] = {"why": "blocked", "x": target.get_center().x, "muzzle": muzzle, "lane": way,
					"wall": _wall(space, way, side)}
				break
	return result

# The part of the lane that the first terrain on it takes up, at most one tile long.
static func _wall(space: PhysicsDirectSpaceState2D, way: Rect2, side: int) -> Rect2:
	var hit := Rect2()
	for i in maxi(0, floori(way.size.x)):
		var slice := Rect2(way.position.x + i if side < 0 else way.end.x - i - 1, way.position.y, 1, way.size.y)
		if not is_clear(space, slice.grow(-0.1)): hit = hit.merge(slice) if hit.has_area() else slice
		elif hit.has_area(): break
		if hit.size.x >= 16: break
	return hit

# --- whether a landing can be seen --------------------------------------------------

# One byte per px of the room: 1 where there is ground at this height, 2 where
# something stands in the way of a body on it.
static func _row(world: Node2D, width: int, y: float) -> PackedByteArray:
	var cells := PackedByteArray()
	cells.resize(width)
	for body in world.get_children():
		if not body is StaticBody2D or not (body.collision_layer & 1): continue
		for col in body.get_children():
			if not col is CollisionShape2D or col.disabled: continue
			var rect: Rect2 = col.global_transform * col.shape.get_rect()
			var floor_piece := is_equal_approx(rect.position.y, y)
			if not floor_piece and (col.one_way_collision or rect.end.y <= y-HEADROOM or rect.position.y >= y):
				continue
			for i in range(maxi(0, floori(rect.position.x)), mini(width, ceili(rect.end.x))):
				cells[i] |= 1 if floor_piece else 2
	return cells

static func _run(cells: PackedByteArray, i: int) -> Vector2i:
	var left := i
	var right := i+1
	while left > 0 and cells[left-1] == 1: left -= 1
	while right < cells.size() and cells[right] == 1: right += 1
	return Vector2i(left, right)

# The exposed ground at the actual contact height, from x to x. Contiguous floor
# pieces form one surface. A wall rising out of a long solid row splits it.
static func support(world: Node2D, width: int, y: float, x: float, half: float) -> Vector2i:
	var cells := _row(world, width, y)
	# The center can still hang outside the ledge at first contact.
	for i in range(maxi(0, floori(x-half)), mini(width, ceili(x+half))):
		if cells[i] == 1: return _run(cells, i)
	return Vector2i.ZERO

# What the view lacks of a landing on `span`, reached from `depart`. Ground that is
# too narrow for a whole landing lacks the rest, given as `narrow`, in every view.
static func measure(view: Vector2i, span: Vector2i, depart: int, land: Vector2i) -> Dictionary:
	var start := span.x
	var width := mini(span.y - span.x, Rules.LANDING)
	if depart >= span.y:
		start = span.y - width
	elif depart >= span.x:
		# For vertical drops, jumps through pads or continuous floors, keep
		# the local touchdown in view instead of a remote end of the floor.
		start = clampi(land.x - width/2, span.x, span.y-width)
	var visible := maxi(0, mini(view.x+VIEW.x, start+width) - maxi(view.x, start))
	return {
		"start": start, "missing_x": Rules.LANDING - visible, "narrow": Rules.LANDING - width,
		"above": maxi(0, view.y + HUD - (land.y - HEADROOM)),
		"below": maxi(0, land.y + SURFACE - (view.y + VIEW.y)),
	}

static func hidden(measured: Dictionary) -> int:
	return measured.missing_x - measured.narrow + measured.above + measured.below

# Consecutive fully visible physics frames before contact. -1 means the landing is
# still clipped on the frame of the contact itself, the last of `views`.
static func lead(views: Array[Vector2i], span: Vector2i, depart: int, land: Vector2i) -> int:
	var count := -1
	for i in range(views.size()-1, -1, -1):
		if hidden(measure(views[i], span, depart, land)): break
		count += 1
	return count

# --- where the player can get to --------------------------------------------------

# Horizontal speeds of a jump: straight up, half pressed, running and dashing.
const SPEEDS := [0.0, 60.0, -60.0, FeelTuning.RUN_SPEED, -FeelTuning.RUN_SPEED, FeelTuning.DASH_SPEED, -FeelTuning.DASH_SPEED]
const TAKE_OFF := 16  # px between two places that are tried on the same ground
const PAD_DEPTH := 9  # clear of a one-way step that is dropped through
const JUMP := 52  # px that a jump rises

# The ladders of a room: x of the middle, and y of both ends.
static func ladders(world: Node2D) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for node in world.get_children():
		if node is ClimbLadder: found.append({"x": node.position.x, "top": node.position.y, "foot": node.position.y + node.height})
	return found

# Whether one can get hold of a ladder from this ground: walking by, jumping up to its
# foot, or climbing down from its top.
static func can_climb(space: PhysicsDirectSpaceState2D, ground: Dictionary, ladder: Dictionary) -> bool:
	if ladder.x <= ground.from - 8 or ladder.x >= ground.to + 8 or ground.y < ladder.top or ground.y - BODY - JUMP > ladder.foot: return false
	if ground.y <= ladder.foot: return true
	# Up to where the middle of the body is at the foot of the ladder.
	return [0, -7, 7].any(func(side: int) -> bool:
		return has_room(space, Rect2(ladder.x + side - 7.4, ladder.foot - BODY, 14.8, ground.y - ladder.foot + BODY - 0.1)))

# All ground of a room: {"y", "from", "to"} and the `solid` pieces of it, from x to x.
# Between those it is a step that one can drop through.
static func surfaces(world: Node2D, width: int) -> Array[Dictionary]:
	var heights := {}  # y -> its solid pieces
	for body in world.get_children():
		if not body is StaticBody2D or not (body.collision_layer & 1): continue
		for col in body.get_children():
			if not col is CollisionShape2D or col.disabled: continue
			var rect: Rect2 = col.global_transform * col.shape.get_rect()
			var solid: Array = heights.get_or_add(rect.position.y, [])
			if not col.one_way_collision: solid.append(Vector2(rect.position.x, rect.end.x))
	var found: Array[Dictionary] = []
	for y: float in heights:
		var cells := _row(world, width, y)
		var i := 0
		while i < width:
			if cells[i] == 1:
				var span := _run(cells, i)
				found.append({"y": y, "from": span.x, "to": span.y,
					"solid": heights[y].filter(func(piece: Vector2) -> bool: return piece.x < span.y and piece.y > span.x)})
				i = span.y
			else: i += 1
	return found

# Where a body with this speed comes down, as its centre, or INF if it leaves the room.
static func flight(player: FeelPlayer, at: Vector2, speed: Vector2, bottom: float) -> Vector2:
	var hit := KinematicCollision2D.new()
	while at.y < bottom:
		var step := speed / FeelTuning.PHYSICS_FPS
		speed.y = minf(speed.y + FeelTuning.GRAVITY / FeelTuning.PHYSICS_FPS, FeelTuning.MAX_FALL_SPEED)
		if step.x and player.test_move(Transform2D(0, at), Vector2(step.x, 0), hit): step.x = hit.get_travel().x
		at.x += step.x
		if step.y and player.test_move(Transform2D(0, at), Vector2(0, step.y), hit):
			at.y += hit.get_travel().y
			if step.y > 0: return at
			speed.y = 0
		else: at.y += step.y
	return Vector2.INF

# Follows running, jumping, dashing and ladders from ground to ground, without climbing walls.
# `view_of` gives the view's corner for a standing player's centre. The result holds
# the ground that was reached in the order of getting to know it, each with its way:
# {"ground", "source" (the ground it starts from), "from" and "to" (feet), "gap" (px
# between the two), "missing" (see measure)}. The first is where the player starts and
# has no way.
static func ways(world: Node2D, size: Vector2i, player: FeelPlayer, start: Vector2, view_of: Callable) -> Array[Dictionary]:
	var ground := surfaces(world, size.x)
	var space := player.get_world_2d().direct_space_state
	var body := player._body_shape.size
	var foot := Vector2(0, body.y / 2)
	var under := func(feet: Vector2) -> int:
		for i in ground.size():
			if absf(ground[i].y - feet.y) < 1 and feet.x + body.x / 2 > ground[i].from and feet.x - body.x / 2 < ground[i].to: return i
		return -1
	var first: int = under.call(flight(player, start, Vector2.ZERO, size.y) + foot)
	if first < 0: return []
	var climbs := ladders(world)
	var edges := {first: {}}  # index of the ground -> {index of the next: best way}
	var waiting: Array[int] = [first]
	while waiting:
		var here: int = waiting.pop_front()
		var level: Dictionary = ground[here]
		var tries := _tries(space, body, level)
		for ladder in climbs:
			if can_climb(space, level, ladder): tries.append_array(_climbs(space, body, ladder))
		for attempt: Array in tries:
			var land := flight(player, attempt[1], attempt[2], size.y)
			var there: int = under.call(land + foot) if land.is_finite() else here
			if there < 0 or there == here: continue
			var to := ground[there]
			var way := {"ground": to, "source": level, "from": Vector2(attempt[0], attempt[3] if attempt.size() > 3 else level.y),
				"to": Vector2(land.x, to.y).round(), "gap": maxi(0, maxi(to.from - level.to, level.from - to.to))}
			way.missing = measure(view_of.call(way.from - foot), Vector2i(to.from, to.to), attempt[0], Vector2i(way.to))
			# On to the top of a ladder one climbs, there is no landing.
			if way.from.distance_to(way.to) < 1: way.missing.merge({"missing_x": way.missing.narrow, "above": 0, "below": 0}, true)
			if not edges[here].has(there) or _better(way, edges[here][there]): edges[here][there] = way
			if not edges.has(there):
				edges[there] = {}
				waiting.append(there)
	# Always goes on with the landing that is seen best, so that one out of view is
	# only taken where there is no other way on.
	var found: Array[Dictionary] = [{"ground": ground[first]}]
	var known := {first: true}
	while known.size() < edges.size():
		var best := {}
		var next := -1
		for here: int in known:
			for there: int in edges[here]:
				if known.has(there) or best and not _better(edges[here][there], best): continue
				best = edges[here][there]
				next = there
		known[next] = true
		found.append(best)
	return found

# What is tried from this ground: [x of the feet, the centre where the flight begins, speed].
static func _tries(space: PhysicsDirectSpaceState2D, body: Vector2, level: Dictionary) -> Array:
	var tries := []
	var half := body / 2
	# The centre can hang over the ledge by almost half the body.
	var places := range(level.from, level.to, TAKE_OFF)
	places.append_array([level.to, level.from - floori(half.x), level.to + floori(half.x)])
	for x: int in places:
		var center := Vector2(x, level.y - half.y)
		if not has_room(space, Rect2(center - half, body).grow(-0.1)): continue
		for speed: float in SPEEDS: tries.append([x, center, Vector2(speed, FeelTuning.JUMP_VELOCITY)])
		if not level.solid.any(func(piece: Vector2) -> bool: return x + half.x > piece.x and x - half.x < piece.y):
			tries.append([x, center + Vector2(0, PAD_DEPTH), Vector2.ZERO])
	for speed: float in SPEEDS:
		if not speed: continue
		var edge: int = level.to if speed > 0 else level.from
		var center := Vector2(edge + signf(speed) * (half.x + 0.1), level.y - half.y)
		if has_room(space, Rect2(center - half, body).grow(-0.1)): tries.append([edge, center, Vector2(speed, 0)])
	return tries

# Letting go of a ladder, anywhere on it and to either side. Those have a fourth value,
# the height of the feet, from where one looks for the landing.
static func _climbs(space: PhysicsDirectSpaceState2D, body: Vector2, ladder: Dictionary) -> Array:
	var tries := []
	var heights := range(int(ladder.top), int(ladder.foot), TAKE_OFF)
	heights.append(int(ladder.foot))
	for y: int in heights:
		var center := Vector2(ladder.x, y - body.y / 2)
		if not has_room(space, Rect2(center - body / 2, body).grow(-0.1)): continue
		for speed: float in [0.0, FeelTuning.RUN_SPEED, -FeelTuning.RUN_SPEED]: tries.append([int(ladder.x), center, Vector2(speed, 0), y])
	return tries

static func _better(way: Dictionary, than: Dictionary) -> bool:
	var less := hidden(way.missing) - hidden(than.missing)
	return less < 0 or less == 0 and absf(way.to.x - way.from.x) < absf(than.to.x - than.from.x)
