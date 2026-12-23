extends RefCounted

# Observer for the unchanged input replay. The previous sample is the last
# grounded pose before takeoff, not the frame that received the jump input.
const Checks := preload("res://scripts/runtime/layout_checks.gd")
const HUD := Checks.HUD
const VIEW := Checks.VIEW
const DESCENT_LEAD := Checks.DESCENT_LEAD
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

static func _support(world: Node2D, width: int, y: int, x: float, half: float) -> Vector2i:
	return Checks.support(world, width, y, x, half)

static func measure(view: Vector2i, span: Vector2i, depart: int, land: Vector2i) -> Dictionary:
	return Checks.measure(view, span, depart, land)

func _land(stage: Node, now: Dictionary, x: float, half: float) -> void:
	var dest := Vector2i(now.feet)
	var span := _support(stage.world, stage.map.size.x, dest.y, x, half)
	var info := "Z%02d %s %s tick=%d view=%s from=%s to=%s at=%d" % [
		_zone+1, _flight.kind, _flight.step, _flight.tick, _flight.view, _flight.feet, dest, now.tick]
	_check(span.y > span.x, info + " no exposed floor at first contact")
	if span.y <= span.x: return
	var result := measure(_flight.view, span, roundi(_flight.feet.x), dest)
	var missing: bool = Checks.hidden(result) + result.narrow > 0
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
			# Ground that is too narrow for a landing never counts as seen here.
			var lead := -1 if result.narrow else Checks.lead(_views, span, roundi(_flight.feet.x), dest)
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
