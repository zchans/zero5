extends RefCounted

# Observer for the unchanged input replay. The previous sample is the last
# grounded pose before takeoff, not the frame that received the jump input.
const Rules := preload("res://scripts/runtime/route_rules.gd")
const HUD := 16
const HEADROOM := 30
const SURFACE := 2
const VIEW := Vector2i(Rules.WIDTH, Rules.HEIGHT)
# Fully visible frames before contact when a landing starts out of view. Falling
# at 7 px a frame with the player as high as the sprite allows leaves 14.
const DESCENT_LEAD := 14
var step := ""
var failures := 0
var jumps := 0
var grabs := 0
var climbs := 0
var drops := 0
var falls := 0
var blind_descents := 0
var _zone := -1
var _previous := {}
var _flight := {}
var _views: Array[Vector2i] = []
var _jump_steps: Array[String] = []

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("FACTORY JUMP " + message)

func observe(tree: SceneTree) -> void:
	var stage := tree.current_scene
	var p: FeelPlayer = stage.player
	var camera: Camera2D = stage.camera
	var feet := p.global_position + Vector2.DOWN * p._body_shape.size.y / 2
	var now := {
		"tick": stage.elapsed, "feet": feet.round(),
		"view": Vector2i(camera.get_screen_center_position().round()) - VIEW/2,
		"ladder": p.ladder != null, "floor": p.is_on_floor(),
		"belt": p.is_on_floor() and not is_zero_approx(p.get_platform_velocity().x)
	}
	if stage.zone != _zone:
		_check(_flight.is_empty(), "unfinished flight at zone boundary")
		if _previous.get("ladder", false):
			print("LADDER EXIT Z%02d tick=%d into next zone" % [_zone+1, now.tick])
		_zone = stage.zone
		_previous = now
		return
	if now.ladder and not _previous.ladder:
		var entry := "down" if step.begins_with("d") else "direct_up"
		var start := _previous
		if not _flight.is_empty():
			start = _flight
			entry = "grab"
			grabs += 1
			_check(start.kind == "jump" and start.step.begins_with("u"), "unexpected ladder transfer")
			_flight = {}
		climbs += 1
		print("LADDER Z%02d %s tick=%d view=%s from=%s caught=%s at=%d" % [
			_zone+1, entry, start.tick, start.view, start.feet, now.feet, now.tick])
	elif _previous.ladder and not now.ladder:
		if not now.floor and p.velocity.y > 0:
			_begin("ladder_drop")
		print("LADDER EXIT Z%02d tick=%d feet=%s" % [_zone+1, now.tick, now.feet])
	elif _previous.floor and not now.floor and not now.ladder:
		_begin("jump" if p.velocity.y < 0 else "drop" if p._drop_ticks else "fall")
	if not _flight.is_empty():
		_views.append(now.view)
	if now.floor and not now.ladder and not _flight.is_empty():
		_land(stage, now, feet.x, p._body_shape.size.x/2)
		_flight = {}
	_previous = now

func _begin(kind: String) -> void:
	_check(_flight.is_empty(), "overlapping flights")
	_flight = _previous.duplicate()
	_flight.kind = kind
	_flight.step = step
	_views.clear()

# Build exposed support at the actual contact height. Contiguous floor pieces
# form one surface. A wall rising out of a long solid row splits that surface.
static func _support(world: Node2D, width: int, y: int, x: float, half: float) -> Vector2i:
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
	# The center can still hang outside the ledge at first contact.
	for i in range(maxi(0, floori(x-half)), mini(width, ceili(x+half))):
		if cells[i] != 1: continue
		var left := i
		var right := i+1
		while left > 0 and cells[left-1] == 1: left -= 1
		while right < width and cells[right] == 1: right += 1
		return Vector2i(left, right)
	return Vector2i.ZERO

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
		"start": start, "missing_x": Rules.LANDING - visible,
		"above": maxi(0, view.y + HUD - (land.y - HEADROOM)),
		"below": maxi(0, land.y + SURFACE - (view.y + VIEW.y)),
	}

func _land(stage: Node, now: Dictionary, x: float, half: float) -> void:
	var dest := Vector2i(now.feet)
	var span := _support(stage.world, stage.map.size.x, dest.y, x, half)
	var info := "Z%02d %s %s tick=%d view=%s from=%s to=%s at=%d" % [
		_zone+1, _flight.kind, _flight.step, _flight.tick, _flight.view, _flight.feet, dest, now.tick]
	_check(span.y > span.x, info + " no exposed floor at first contact")
	if span.y <= span.x: return
	var result := measure(_flight.view, span, roundi(_flight.feet.x), dest)
	var missing: bool = result.missing_x + result.above + result.below > 0
	var contact := minf(x+half, span.y) - maxf(x-half, span.x)
	var belt := ""
	if _flight.belt: belt += " belt_start"
	if now.belt: belt += " belt_end"
	info += " span=%s strip=%d missing(x,top,bottom)=(%d,%d,%d) contact=%.2f%s" % [
		span, result.start, result.missing_x, result.above, result.below, contact, belt]
	if x < span.x or x >= span.y: info += " EDGE_CONTACT"
	if _flight.kind == "jump":
		jumps += 1
		_jump_steps.append("%d/%s" % [_zone+1, _flight.step])
		_check(not missing, info)
	else:
		if _flight.kind == "drop": drops += 1
		else: falls += 1
		if missing:
			blind_descents += 1
			# Count consecutive fully visible physics frames before contact.
			# -1 means the strip is still clipped on the landing frame.
			var lead := -1
			for i in range(_views.size()-1, -1, -1):
				var sample := measure(_views[i], span, roundi(_flight.feet.x), dest)
				if sample.missing_x + sample.above + sample.below > 0: break
				lead += 1
			info += " DESCENT_OUT_OF_VIEW lead=%d" % lead
			_check(lead >= DESCENT_LEAD, info)
	print("LAND ", info)

func _check_boundaries() -> void:
	var view := Vector2i.ZERO
	var dest := Vector2i(225, 100)
	_check(measure(view, Vector2i(216,260), 100, dest).missing_x == 0, "exact fit")
	_check(measure(view, Vector2i(217,260), 100, dest).missing_x == 1, "right edge")
	_check(measure(view, Vector2i(-8,23), 80, Vector2i(12,100)).missing_x == 1, "left edge")
	_check(measure(view, Vector2i(110,126), 80, Vector2i(120,100)).missing_x == 8, "narrow ledge")
	var floor_span := Vector2i(0,700)
	_check(measure(view, floor_span, 130, Vector2i(130,45)).above == 1, "HUD overlap")
	_check(measure(view, floor_span, 130, Vector2i(130,159)).below == 1, "surface clipped")
	_check(measure(Vector2i(200,0), floor_span, 280, Vector2i(350,100)).start == 338, "local strip")

func finish(route: Array) -> bool:
	_check_boundaries()
	var expected_jumps: Array[String] = []
	var expected_climbs := 0
	var expected_drops := 0
	for z in route.size():
		for token in route[z].split(" "):
			match token[0]:
				"j": expected_jumps.append("%d/%s" % [z+1, token])
				"u", "d": expected_climbs += 1
				"v": expected_drops += 1
	_check(jumps > 0 and _jump_steps == expected_jumps, "jump landing sequence differs from route")
	_check(climbs == expected_climbs and grabs > 0, "missing ladder entry")
	_check(drops == expected_drops and _flight.is_empty(), "unresolved descent")
	print("FACTORY JUMPS landings=%d grabs=%d ladders=%d drops=%d falls=%d hidden_descents=%d failures=%d" % [
		jumps, grabs, climbs, drops, falls, blind_descents, failures])
	return failures == 0
