extends SceneTree

# LV02: the Repair Factory camera. Everything is driven by real input and read
# back from the screen; the test never asks the camera where it wants to be.
# Falls towards a floor out of view show it early, jumps that land no lower than
# they left keep the plain follow, ladders move the view gently, and entries,
# retries and warps cut.
const Audit := preload("res://tests/factory_jump_audit.gd")

const HALF := Vector2i(120, 80)
const HUD := 16
const HALF_BODY := 15
# The falling sprite reaches this far above the centre, further than the body.
const SPRITE_TOP := 28
const LEAD := 14
const SETTLE := 20
const FALL_STEP := 8
const CORRECTION := 4
const ACTIONS := ["move_left", "move_right", "move_up", "move_down", "jump", "reset_lab"]

var stage: Node
var player: FeelPlayer
var checks := 0
var failures := 0
var trace := 0
var falls := 0
var hidden := 0
var climbs := 0
var flat_jumps := 0
# Recorded runs that the counter-examples corrupt.
var third_drop := {}
var ladder_jump := {}
var ladder_climb: Array = []


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	checks += 1
	if ok:
		return
	failures += 1
	push_error("LV02 FAIL " + message)


func _mix(value: int) -> void:
	trace = posmod(trace * 131 + value, 1000000007)


func _release() -> void:
	for action in ACTIONS:
		Input.action_release(action)


func _sample() -> Dictionary:
	var p: FeelPlayer = stage.player
	var view := Vector2i(stage.camera.get_screen_center_position().round()) - HALF
	return {"p": p.position, "view": view, "floor": p.is_on_floor() and p.ladder == null,
		"ladder": p.ladder != null, "dead": p.death_ticks > 0, "tick": stage.elapsed,
		"height": stage.map.size.y}


func _tick() -> Dictionary:
	await physics_frame
	player = stage.player
	var s := _sample()
	for value: int in [s.view.x, s.view.y, roundi(s.p.x), roundi(s.p.y)]:
		_mix(value)
	return s


func _free_guards() -> void:
	for enemy in get_nodes_in_group("enemy"):
		if enemy != stage.boss and stage.world.is_ancestor_of(enemy):
			enemy.free()


func _enter(zone: int) -> void:
	_release()
	stage._enter(zone)
	_free_guards()
	player = stage.player
	await _tick()


# Stand the player on a floor and wait for a quiet view. A belt keeps carrying
# the player, which the callers that care about x allow for.
func _place(x: float, feet: float, label: String) -> Dictionary:
	_release()
	player.position = Vector2(x, feet - HALF_BODY)
	player.velocity = Vector2.ZERO
	var last := Vector2i(-9999, -9999)
	var still := 0
	var s := {}
	for i in 240:
		s = await _tick()
		still = still + 1 if s.floor and s.view == last else 0
		last = s.view
		if still >= 10:
			return s
	_check(false, "%s never settled at (%.1f,%.1f): player %s view %s" % [label, x, feet, s.p, s.view])
	return s


# ---------------------------------------------------------------- pure rules --

static func _strip_visible(view: Vector2i, fall: Dictionary) -> bool:
	var m := Audit.measure(view, fall.span, fall.depart, fall.land)
	return m.missing_x + m.above + m.below == 0


# Counted as `lead` in factory_jump_audit._land: the airborne frames including
# the contact frame, minus one for that frame.
static func _lead(fall: Dictionary) -> int:
	var lead := -1
	for i in range(fall.contact, 0, -1):
		if not _strip_visible(fall.samples[i].view, fall):
			break
		lead += 1
	return lead


# How far the view centre runs below the plain follow.
static func _ahead(s: Dictionary) -> int:
	return s.view.y + HALF.y - roundi(clampf(s.p.y, HALF.y, s.height - HALF.y))


# While the view runs ahead of the player the whole falling sprite must clear the
# status bar; otherwise the body is enough.
static func _body_out(s: Dictionary) -> bool:
	var y := roundi(s.p.y)
	var reach := SPRITE_TOP if _ahead(s) > 1 else HALF_BODY
	return y - reach < s.view.y + HUD or y + HALF_BODY > s.view.y + HALF.y * 2


# samples[0] is the take-off, samples[contact] the landing tick. Returns one
# "rule: evidence" string per broken rule, the first occurrence of each.
static func _fall_faults(fall: Dictionary, need_lead: bool) -> Dictionary:
	var faults := {}
	var samples: Array = fall.samples
	var contact: int = fall.contact
	if need_lead and not _strip_visible(samples[0].view, fall) and _lead(fall) < LEAD:
		faults["lead"] = "lead=%d, need %d" % [_lead(fall), LEAD]
	for i in samples.size():
		var s: Dictionary = samples[i]
		var at := "t=+%d player=%s view=%s" % [i, s.p, s.view]
		if _body_out(s) and not faults.has("body"):
			var out := 0
			for other in samples:
				out += 1 if _body_out(other) else 0
			faults["body"] = "player cut off on %d ticks, first %s" % [out, at]
		if i == 0:
			continue
		var dy: int = s.view.y - samples[i - 1].view.y
		if i <= contact and dy < 0 and not faults.has("up"):
			faults["up"] = "view moved up %d, %s" % [-dy, at]
		var rise: float = samples[i - 1].p.y - s.p.y
		if -dy > maxi(CORRECTION, ceili(rise)) and not faults.has("backup"):
			faults["backup"] = "view moved up %d while the player rose %.2f, %s" % [-dy, rise, at]
		if absi(dy) > FALL_STEP and not faults.has("speed"):
			faults["speed"] = "view step %d, %s" % [dy, at]
	for i in range(contact + 1, mini(samples.size(), contact + SETTLE + 1)):
		var s: Dictionary = samples[i]
		# A belt may carry the player off again.
		if not s.floor:
			break
		if s.view.y != samples[contact].view.y:
			faults["settle"] = "view top %d on the landing tick, %d later, t=+%d player=%s" % [
				samples[contact].view.y, s.view.y, i, s.p]
			break
	return faults


# A climb record: samples from the entry input to after stepping off, with
# "paused" on the ticks without a direction and "top" on the exit sample.
# limit is the vertical view step allowed on the ladder.
static func _ladder_faults(samples: Array, limit: int) -> Dictionary:
	var faults := {}
	var held := Vector2i.ZERO
	var exit := -1
	for i in range(1, samples.size()):
		var s: Dictionary = samples[i]
		var before: Dictionary = samples[i - 1]
		var step: Vector2i = s.view - before.view
		var at := "t=%d player=%s view=%s->%s" % [s.tick, s.p, before.view, s.view]
		if s.ladder:
			if absi(step.y) > limit and not faults.has("vstep"):
				faults["vstep"] = "vertical step %d on the ladder, %s" % [step.y, at]
			if absi(step.x) > 2 and not faults.has("hstep"):
				faults["hstep"] = "horizontal step %d on the ladder, %s" % [step.x, at]
			# Grab pose, rest or exit pose: nobody climbs, so nothing scrolls.
			if step.y != 0 and s.p.y == before.p.y and not faults.has("idle"):
				faults["idle"] = "view moved %d while the player did not climb, %s" % [step.y, at]
		if s.get("paused", false):
			if not before.get("paused", false):
				held = before.view
			if s.view != held and not faults.has("paused"):
				faults["paused"] = "view moved while the climb was paused, %s" % at
		if s.get("top", false):
			exit = i
		if exit >= 0 and i - exit < SETTLE and s.view.y != samples[exit - 1].view.y and not faults.has("after_top"):
			faults["after_top"] = "vertical move after the top, %s" % at
	return faults


# The first flight at or after `from`: [last supported sample, contact], with -1
# for what did not happen.
static func _flight(samples: Array, from := 1) -> Array:
	var takeoff := -1
	for i in range(from, samples.size()):
		if takeoff < 0 and not samples[i].floor and samples[i - 1].floor:
			takeoff = i - 1
		elif takeoff >= 0 and samples[i].floor:
			return [takeoff, i]
	return [takeoff, -1]


static func _backs_up(samples: Array, ticks := 1000) -> bool:
	return range(1, mini(samples.size(), ticks)).any(func(i: int): return samples[i].view.y < samples[i - 1].view.y)


# -------------------------------------------------------------------- A: falls --

# samples[0] is the last supported sample. Records until SETTLE ticks after
# contact. steer(sample) may drive input during the fall.
func _record_fall(label: String, takeoff: Dictionary, first: Dictionary, steer := Callable()) -> Dictionary:
	var samples := [takeoff, first]
	var contact := 1 if first.floor else -1
	var retries: int = stage.retries
	for i in 200:
		if contact >= 0 and samples.size() > contact + SETTLE:
			break
		if steer.is_valid() and contact < 0:
			steer.call(samples[-1])
		var s := await _tick()
		if s.dead or stage.retries != retries:
			_check(false, "%s died during the fall at %s" % [label, samples[-1].p])
			return {}
		samples.append(s)
		if contact < 0 and s.floor:
			contact = samples.size() - 1
			_release()
	if contact < 0:
		_check(false, "%s never landed, last player %s" % [label, samples[-1].p])
		return {}
	return _fall(label, samples, contact)


func _fall(label: String, samples: Array, contact: int) -> Dictionary:
	var feet: Vector2 = samples[contact].p + Vector2(0, HALF_BODY)
	var span := Audit._support(stage.world, stage.map.size.x, roundi(feet.y), feet.x, 7.5)
	_check(span.y > span.x, "%s no floor under the contact %s" % [label, feet])
	return {"label": label, "samples": samples, "contact": contact, "span": span,
		"depart": roundi(samples[0].p.x), "land": Vector2i(feet.round())}


func _judge_fall(fall: Dictionary, expect_hidden := true) -> void:
	if fall.is_empty():
		return
	falls += 1
	var samples: Array = fall.samples
	var unseen := not _strip_visible(samples[0].view, fall)
	hidden += 1 if unseen else 0
	if expect_hidden:
		_check(unseen, "%s was meant to be a long fall but the landing %s is in view %s at take-off" % [
			fall.label, fall.land, samples[0].view])
	var faults := _fall_faults(fall, true)
	for rule in ["lead", "body", "up", "speed", "settle"]:
		_check(not faults.has(rule), "%s [%s] %s | takeoff player=%s view=%s land=%s at +%d" % [
			fall.label, rule, faults.get(rule, ""), samples[0].p, samples[0].view, fall.land, fall.contact])
	print("FALL %s hidden=%s from=%s to=%s ticks=%d lead=%d view=%d->%d" % [fall.label, unseen,
		Vector2i(samples[0].p.round()), fall.land, fall.contact, _lead(fall),
		samples[0].view.y, samples[fall.contact].view.y])


# A flight that ends well below its top is a fall from the apex on: all the long
# fall rules apply there, and the player stays whole on the way up too.
func _judge_from_apex(label: String, samples: Array, takeoff: int, contact: int) -> void:
	var apex := takeoff
	for i in range(takeoff, contact):
		if samples[i].p.y <= samples[apex].p.y:
			apex = i
	var end := contact + 1
	while end < samples.size() and end <= contact + SETTLE and samples[end].floor:
		end += 1
	var fall := _fall(label, samples.slice(apex, end), contact - apex)
	fall.depart = roundi(samples[takeoff].p.x)
	_judge_fall(fall)
	_check(not samples.slice(takeoff, apex + 1).any(_body_out), "%s player cut off on the way up" % label)


# Wait for the first airborne sample after a supported one.
func _leave(label: String, before: Dictionary) -> Array:
	var last := before
	for i in 90:
		var s := await _tick()
		if not s.floor and not s.ladder:
			return [last, s]
		last = s
	_check(false, "%s never left its support at %s" % [label, last.p])
	return []


func _drop(label: String, before: Dictionary, steer := Callable()) -> Dictionary:
	Input.action_press("move_down")
	Input.action_press("jump")
	var pair := await _leave(label, before)
	if pair.is_empty():
		return {}
	Input.action_release("move_down")
	Input.action_release("jump")
	return await _record_fall(label, pair[0], pair[1], steer)


func _walk_off_case() -> void:
	await _enter(1)
	var s := await _place(70, 224, "Z02 walk-off")
	Input.action_press("move_right")
	var pair := await _leave("Z02 walk-off", s)
	if pair.is_empty():
		return
	var steer := func(last: Dictionary) -> void:
		if last.p.x >= 130:
			Input.action_release("move_right")
	_judge_fall(await _record_fall("Z02 walk-off", pair[0], pair[1], steer))


# The route's own inputs, w20 v42 v42 v42 v42, recorded as one run and cut into
# flights: a belt may walk the player off before the next drop input arrives.
func _route_drops() -> void:
	await _enter(9)
	var samples := []
	for i in 20:
		samples.append(await _tick())
	for n in 4:
		Input.action_press("move_down")
		Input.action_press("jump")
		for i in 42:
			samples.append(await _tick())
		_release()
		for i in 4:
			samples.append(await _tick())
	for i in SETTLE:
		samples.append(await _tick())
	var flights := 0
	var from := 1
	while true:
		var flight := _flight(samples, from)
		var contact: int = flight[1]
		if contact < 0:
			break
		from = contact + 1
		# Up to the next take-off, or SETTLE ticks.
		var end := from
		while end < samples.size() and end <= contact + SETTLE and samples[end].floor:
			end += 1
		flights += 1
		var fall := _fall("Z10 route drop %d" % flights, samples.slice(flight[0], end), contact - flight[0])
		_judge_fall(fall)
		if flights == 3:
			third_drop = fall
	_check(flights == 4, "Z10 route made %d falls, expected 4" % flights)


func _spot_drops() -> void:
	# [belt top, x, whether the landing starts out of view]
	for spec in [[144, 100, true], [144, 150, true], [224, 40, true], [224, 130, true],
			[320, 100, true], [320, 190, true], [400, 40, true], [400, 100, true],
			[496, 150, true], [496, 190, true]]:
		var label := "Z10 drop from %d x=%d" % [spec[0], spec[1]]
		await _enter(9)
		var s := await _place(spec[1], spec[0], label)
		_judge_fall(await _drop(label, s), spec[2])


func _ladders() -> Array:
	var found: Array = []
	for ladder in get_nodes_in_group("ladder"):
		if stage.world.is_ancestor_of(ladder):
			found.append(ladder)
	found.sort_custom(func(a: Node2D, b: Node2D): return a.position.x < b.position.x)
	return found


func _floor_below(x: float, y: float) -> float:
	var space: PhysicsDirectSpaceState2D = stage.get_world_2d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters2D.create(Vector2(x, y), Vector2(x, stage.map.size.y), 1))
	return roundf(hit.position.y) if hit else -1.0


# Put the player on the floor at x, allowing for a belt: start upstream and
# wait until it has carried the player to x.
func _stand_at(x: float, feet: float, label: String, carry := 0.0) -> Dictionary:
	var s := await _place(x, feet, label)
	var drift := signf(player.get_platform_velocity().x)
	if is_zero_approx(drift):
		return s
	x -= player.get_platform_velocity().x / 60.0 * carry
	s = await _place(x - drift * 24, feet, label)
	for i in 90:
		if (player.position.x - x) * drift >= 0:
			break
		s = await _tick()
	return s


# Get on from below by real input: hold up, after a jump if the ladder ends high.
func _grab_from_below(label: String, ladder: ClimbLadder, offset: int, record: Array) -> bool:
	var x := ladder.position.x + offset
	var bottom: float = ladder.position.y + ladder.height
	var feet := _floor_below(x, bottom - 2)
	var jumping := feet > bottom + 1
	# A belt's speed stays with the player for the take-off tick.
	var s := await _stand_at(x, feet, label, 2.0 if jumping else 0.0)
	record.append(s)
	if jumping:
		Input.action_press("jump")
	for i in 60:
		if not jumping or player.position.y <= bottom - 4:
			Input.action_press("move_up")
		s = await _tick()
		record.append(s)
		if s.ladder:
			Input.action_release("jump")
			var from: float = record[-2].p.x - ladder.position.x
			_check(absf(from - offset) <= 1.6, "%s grabbed from %.1f px off the axis, wanted %d" % [label, from, offset])
			return true
	_check(false, "%s could not grab from below, player %s" % [label, s.p])
	return false


# Hold one direction until the ladder lets go, with a ten tick rest half way.
func _ride(label: String, ladder: ClimbLadder, action: String, record: Array) -> void:
	var middle: float = ladder.position.y + ladder.height / 2 - HALF_BODY
	var rested := false
	var s: Dictionary = record[-1]
	Input.action_press(action)
	for i in 400:
		if not rested and s.ladder and absf(s.p.y - middle) <= 2:
			rested = true
			Input.action_release(action)
			for n in 10:
				s = await _tick()
				s["paused"] = true
				record.append(s)
			Input.action_press(action)
		s = await _tick()
		record.append(s)
		if not s.ladder:
			break
	_release()
	_check(rested and not s.ladder, "%s did not climb through: rested=%s player %s" % [label, rested, s.p])
	s["top"] = action == "move_up"
	for i in 45:
		record.append(await _tick())


static func _own_floor(y: float) -> int:
	return clampi(floori((y + 12) / 160), 0, 2) * 160


func _judge_climb(label: String, record: Array) -> void:
	climbs += 1
	# Zone 01 has 160 px between its two views, so it scrolls a little faster.
	var faults := _ladder_faults(record, 4 if stage.zone == 0 else 3)
	for rule in ["vstep", "hstep", "idle", "paused", "after_top"]:
		_check(not faults.has(rule), "%s [%s] %s" % [label, rule, faults.get(rule, "")])
	if stage.zone == 0:
		# Both ends rest on the floor's own frame.
		for s: Dictionary in [record[0], record[-1]]:
			_check(s.view.y == _own_floor(s.p.y), "%s end view top %d, expected %d for player %s" % [
				label, s.view.y, _own_floor(s.p.y), s.p])


func _climb_cases() -> void:
	for zone in [0, 1, 3, 7, 10]:
		await _enter(zone)
		var total := _ladders().size()
		_check(total == {0: 2, 1: 1, 3: 1, 7: 3, 10: 2}[zone], "Z%02d ladder count %d" % [zone + 1, total])
		for index in total:
			for offset in [-7, 7]:
				var tag := "Z%02d ladder %d offset %+d" % [zone + 1, index, offset]
				await _enter(zone)
				var ladder: ClimbLadder = _ladders()[index]
				var record := []
				if await _grab_from_below(tag + " up", ladder, offset, record):
					await _ride(tag + " up", ladder, "move_up", record)
					_judge_climb(tag + " up", record)
					if zone == 0 and ladder_climb.is_empty():
						ladder_climb = record

				await _enter(zone)
				ladder = _ladders()[index]
				var s := await _stand_at(ladder.position.x + offset, ladder.position.y, tag + " down")
				record = [s]
				Input.action_press("move_down")
				for i in 20:
					s = await _tick()
					record.append(s)
					if s.ladder:
						break
				_check(s.ladder, "%s down could not grab from the top, player %s" % [tag, s.p])
				if s.ladder:
					await _ride(tag + " down", ladder, "move_down", record)
					_judge_climb(tag + " down", record)


# The view has caught up with its resting place at contact.
func _check_caught_up(label: String, fall: Dictionary) -> void:
	var left := _ahead(fall.samples[fall.contact])
	_check(left == 0, "%s view still %d px ahead at contact, player %s" % [label, left, fall.samples[fall.contact].p])


# Climb to just under the top, let go and jump off: a long fall down the shaft.
func _ladder_fall_cases() -> void:
	# [zone, ladder by x order, landing starts out of view, direction held]
	for spec in [[0, 0, true], [0, 1, true], [1, 0, true], [3, 0, true],
			[7, 0, true], [7, 1, false], [7, 2, true], [10, 0, true], [10, 1, true],
			[7, 2, true, "move_left"]]:
		var zone: int = spec[0]
		var held: String = spec[3] if spec.size() > 3 else ""
		await _enter(zone)
		# Zone 08 sorts by x: the top, middle and bottom ladders.
		var ladder: ClimbLadder = _ladders()[spec[1]]
		var label := "Z%02d jump off ladder at %s %s" % [zone + 1, Vector2i(ladder.position), held]
		var record := []
		if not await _grab_from_below(label, ladder, 0, record):
			continue
		var top: float = ladder.position.y - HALF_BODY
		var s: Dictionary = record[-1]
		Input.action_press("move_up")
		for i in 400:
			if s.p.y <= top + 8 or not s.ladder:
				break
			s = await _tick()
		Input.action_release("move_up")
		for i in 2:
			s = await _tick()
		_check(s.ladder and s.p.y - top <= 8 and s.p.y > top - 1, "%s not near the top: %s" % [label, s.p])
		if held:
			Input.action_press(held)
		Input.action_press("jump")
		var pair := await _leave(label, s)
		if pair.is_empty():
			continue
		Input.action_release("jump")
		var fall := await _record_fall(label, pair[0], pair[1])
		_judge_fall(fall, spec[2])
		if held and not fall.is_empty():
			# The ledge at 704 is only reached while left stays held.
			_check(fall.land.y == 704, "%s landed at %s, expected the floor at 704" % [label, fall.land])
			_check(not _backs_up(fall.samples, 12), "%s view moved up on the first ticks" % label)
			_check_caught_up(label, fall)
		if zone == 0 and ladder_jump.is_empty():
			ladder_jump = fall


# With the feet 1 px below a ladder's top, a fall starts on the seam of two
# tiles. That seam is no landing, so the view must not turn back to it.
func _ladder_seam_cases() -> void:
	for index in 2:
		var label := "Z01 jump off ladder %d with the feet on a seam" % index
		await _enter(0)
		var ladder: ClimbLadder = _ladders()[index]
		var start := ladder.position + Vector2(0, 1 - HALF_BODY)
		player.position = start
		player.velocity = Vector2.ZERO
		var s := {}
		Input.action_press("move_up")
		for i in 5:
			s = await _tick()
			if s.ladder:
				break
		Input.action_release("move_up")
		# The view has to scroll here from the entry, up to 320 px at 4 px per tick.
		for i in 90:
			s = await _tick()
		_check(s.ladder and s.p == start, "%s not at rest at %s: %s" % [label, start, s.p])
		Input.action_press("move_left")
		Input.action_press("jump")
		var pair := await _leave(label, s)
		if pair.is_empty():
			continue
		Input.action_release("jump")
		var fall := await _record_fall(label, pair[0], pair[1])
		_judge_fall(fall)
		_check(not fall.is_empty() and not _backs_up(fall.samples), "%s view moved up" % label)


# Slide down the right wall of zone 08: a prediction that runs into the wall
# must not flicker between the wall and the floor under it.
func _wall_slide_case() -> void:
	var label := "Z08 walk off into the wall"
	await _enter(7)
	var s := await _place(170, 256, label)
	Input.action_press("move_right")
	var pair := await _leave(label, s)
	if pair.is_empty():
		return
	var slid := [0]
	var steer := func(_last: Dictionary) -> void:
		if player.is_on_wall():
			slid[0] += 1
	var fall := await _record_fall(label, pair[0], pair[1], steer)
	_judge_fall(fall, false)
	if fall.is_empty():
		return
	_check(slid[0] >= 5 and fall.land.y == 320 and absi(fall.land.x - 217) <= 3,
		"%s slid %d ticks and landed at %s" % [label, slid[0], fall.land])


# ------------------------------------------------------------- B: plain jumps --

# The route's own walk and jump tokens. Jumps that stay at or above take-off
# height must show exactly the player's height, clamped to the map.
func _plain_jumps(zone: int, tokens: String, need: int, start := Vector2.ZERO) -> void:
	await _enter(zone)
	var s := await _tick()
	if start != Vector2.ZERO:
		s = await _place(start.x, start.y, "Z%02d jumps" % (zone + 1))
	var flights := 0
	for token in tokens.split(" "):
		var jump := token.begins_with("j")
		var goal := token.to_int()
		var standing := token == "stand"
		var dir := 0.0 if standing else signf(goal - player.position.x)
		var action := "move_right" if dir > 0 else "move_left"
		if jump or standing:
			Input.action_press("jump")
		if not standing:
			Input.action_press(action)
		var samples := [s]
		for i in 200:
			if not standing and (goal - player.position.x) * dir <= 1:
				break
			s = await _tick()
			samples.append(s)
			if standing and i == 39:
				break
		_release()
		for i in (30 if jump else 4):
			s = await _tick()
			samples.append(s)
		if not jump and not standing:
			continue
		var flight := _flight(samples)
		var takeoff: int = flight[0]
		var contact: int = flight[1]
		var label := "Z%02d plain %s" % [zone + 1, token]
		if contact < 0:
			_check(false, "%s no complete flight, player %s" % [label, s.p])
			continue
		var base: float = samples[takeoff].p.y
		var lowest := base
		for i in range(takeoff, contact + 1):
			lowest = maxf(lowest, samples[i].p.y)
		if lowest > base + 0.5:
			_judge_from_apex(label, samples, takeoff, contact)
			continue
		flights += 1
		_check_plain(label, samples, takeoff, contact)
	flat_jumps += flights
	_check(flights >= need, "Z%02d only %d plain jumps, need %d" % [zone + 1, flights, need])
	_check(stage.zone == zone and not s.dead, "Z%02d jump run left its zone or died" % (zone + 1))


# Every tick from take-off shows the player's own height, clamped to the map.
func _check_plain(label: String, samples: Array, takeoff: int, contact: int) -> void:
	var wrong := ""
	for i in range(takeoff, samples.size()):
		# Stop before a later walk off a ledge.
		if i > contact and not samples[i].floor:
			break
		var y := roundi(clampf(samples[i].p.y, HALF.y, samples[i].height - HALF.y))
		if samples[i].view.y + HALF.y != y and wrong.is_empty():
			wrong = "t=+%d player=%s view centre y=%d expected %d" % [i - takeoff, samples[i].p, samples[i].view.y + HALF.y, y]
	_check(wrong.is_empty(), "%s %s" % [label, wrong])


# Jump right from a standing start and record to ten ticks past contact.
# steer(tick, sample) may change the held direction.
func _jump_right(start: Dictionary, steer := Callable()) -> Array:
	var samples := [start]
	Input.action_press("jump")
	Input.action_press("move_right")
	for i in 90:
		if steer.is_valid():
			steer.call(i, samples[-1])
		samples.append(await _tick())
		if i > 5 and samples[-1].floor:
			break
	_release()
	for i in 10:
		samples.append(await _tick())
	return samples


# Out past a belt end, over a floor far below, and back before dropping under
# the take-off height: the view starts towards the deep floor, then takes it back.
func _out_and_back() -> void:
	var label := "Z10 jump out past the belt end and back"
	await _enter(9)
	var steer := func(i: int, last: Dictionary) -> void:
		# Hang past the belt through the top of the jump, then come back.
		if i >= 30:
			Input.action_release("move_right")
			Input.action_press("move_left")
		elif last.p.x >= 196:
			Input.action_release("move_right")
	var samples := await _jump_right(await _place(160, 224, label), steer)
	var contact: int = _flight(samples)[1]
	var deep := 0
	var lead := 0
	for i in range(1, samples.size()):
		# Falling with nothing near below: the case that moves the view.
		deep += 1 if samples[i].p.x > 191 and samples[i].p.y > samples[i - 1].p.y else 0
		lead = maxi(lead, _ahead(samples[i]))
	_check(contact > 0 and deep >= 5 and absf(samples[maxi(contact, 0)].p.y - samples[0].p.y) <= 0.5,
		"%s was not made: %d ticks falling past the belt, player %s" % [label, deep, samples[-1].p])
	if contact < 0:
		return
	_check(lead >= 1 and lead <= 36, "%s expected a small lead, saw %d" % [label, lead])
	_check(_ahead(samples[-1]) == 0, "%s lead not taken back: %d" % [label, _ahead(samples[-1])])
	_judge_change(label, _fall(label, samples, contact))


# Hop at a belt end and step off it late, already falling fast: the lead starts
# then, and the view still may not move more than FALL_STEP in a tick.
func _late_step_off() -> void:
	var label := "Z10 late step off the belt end"
	await _enter(9)
	var steer := func(_i: int, last: Dictionary) -> void:
		if player.velocity.y > 0 and last.p.y >= 190:
			Input.action_press("move_right")
		elif last.p.x >= 178:
			Input.action_release("move_right")
	var samples := await _jump_right(await _place(160, 224, label), steer)
	var contact: int = _flight(samples)[1]
	var feet: Vector2 = samples[-1].p + Vector2(0, HALF_BODY)
	_check(contact > 0 and roundi(feet.y) == 320, "%s was not made, player %s" % [label, samples[-1].p])
	if contact > 0:
		_judge_change(label, _fall(label, samples, contact))


# Jumps that end 32 to 48 px lower: the floor leaves the view at the top, so it
# has to be shown again well before contact.
func _low_landing_jumps() -> void:
	# [zone, x, floor, landing x, landing floor]
	for spec in [[1, 554, 256, 641, 304], [7, 90, 528, 183, 560]]:
		var label := "Z%02d jump down from (%d,%d)" % [spec[0] + 1, spec[1], spec[2]]
		await _enter(spec[0])
		var samples := await _jump_right(await _place(spec[1], spec[2], label))
		var contact: int = _flight(samples)[1]
		var feet: Vector2 = samples[-1].p + Vector2(0, HALF_BODY)
		_check(contact > 0 and roundi(feet.y) == spec[4] and absf(samples[maxi(contact, 0)].p.x - spec[3]) <= 4,
			"%s expected to land at (%d,%d), ended at %s" % [label, spec[3], spec[4], feet])
		if contact > 0:
			_judge_from_apex(label, samples, 0, contact)


# Climb zone 10's left wall with three real wall jumps from the 224 belt, let go
# and fall back onto it from far above.
func _high_fall() -> void:
	var label := "Z10 fall back after three wall jumps"
	await _enter(9)
	var s := await _place(30, 224, label)
	var samples := [s]
	var jumps := 0
	var since := 0
	var contact := -1
	Input.action_press("move_left")
	Input.action_press("jump")
	for i in 200:
		since += 1
		if jumps < 3 and since >= 10 and player.is_on_wall():
			# A wall jump needs a fresh press: let go for one tick first.
			if Input.is_action_pressed("jump"):
				Input.action_release("jump")
			else:
				Input.action_press("jump")
				jumps += 1
				since = 0
		elif jumps == 3 and player.velocity.y >= 0:
			_release()
		s = await _tick()
		samples.append(s)
		if jumps == 3 and s.floor:
			contact = samples.size() - 1
			break
	_release()
	for i in SETTLE:
		samples.append(await _tick())
	var top: float = samples.map(func(a: Dictionary): return a.p.y).min()
	_check(contact > 0 and samples[maxi(contact, 0)].p.y - top > 63,
		"%s was not made: %d wall jumps, top %.1f, player %s" % [label, jumps, top, s.p])
	if contact < 0:
		return
	var faults := _fall_faults(_fall(label, samples, contact), false)
	_check(not faults.has("backup"), "%s [backup] %s" % [label, faults.get("backup", "")])
	_judge_from_apex(label, samples, 0, contact)


# --------------------------------------------------------- D: cuts and freezes --

func _holds(label: String, first: Dictionary, ticks := 20) -> void:
	var moved := ""
	for i in ticks:
		var s := await _tick()
		if s.view != first.view and moved.is_empty():
			moved = "panned after the cut: first %s, +%d %s, player %s" % [first.view, i + 1, s.view, s.p]
	_check(moved.is_empty(), "%s %s" % [label, moved])


# Every entry starts from a different previous view: a few pixels beside the new
# one, and at another height.
func _entry_cuts() -> void:
	for zone in 15:
		for previous in [[8, Vector2(126, 128)], [9, Vector2(100, 400)]]:
			await _enter(previous[0])
			await _place(previous[1].x, previous[1].y, "Z%02d previous view" % (zone + 1))
			var old: Vector2i = _sample().view
			_release()
			stage._enter(zone)
			var first := _sample()
			_free_guards()
			player = stage.player
			await _holds("Z%02d entry from view %s" % [zone + 1, old], first)


# Press the retry key and check the first presented frame of the new room.
func _reset_key(label: String) -> void:
	_release()
	var retries: int = stage.retries
	Input.action_press("reset_lab")
	var first := {}
	# The first sample that counts the retry is the first frame of the new room.
	for i in 3:
		first = await _tick()
		if stage.retries != retries:
			break
	Input.action_release("reset_lab")
	_check(stage.retries == retries + 1, "%s reset key did not retry" % label)
	_free_guards()
	await _holds(label + " retry", first)


# Kill the player, check the frozen view through the death animation, then the cut.
func _die(label: String) -> void:
	var retries: int = stage.retries
	var before := _sample()
	player.kill()
	var moved := ""
	var dead := 0
	var first := {}
	for i in 90:
		var s := await _tick()
		if stage.retries != retries:
			first = s
			break
		dead += 1
		if s.view != before.view and moved.is_empty():
			moved = "view moved in the death animation: %s -> %s at +%d" % [before.view, s.view, i + 1]
	_check(moved.is_empty(), "%s %s" % [label, moved])
	_check(dead >= 40 and not first.is_empty(), "%s death lasted %d ticks" % [label, dead])
	if first.is_empty():
		return
	_free_guards()
	await _holds(label + " respawn", first)


func _start_drop(belt: float, x: float, ticks: int) -> Array:
	await _enter(9)
	var s := await _place(x, belt, "Z10 mid-fall")
	Input.action_press("move_down")
	Input.action_press("jump")
	var pair := await _leave("Z10 mid-fall", s)
	_release()
	for i in ticks:
		pair.append(await _tick())
	return pair


func _retry_cases() -> void:
	await _enter(0)
	await _place(300, 128, "Z01 upper floor")
	await _reset_key("Z01 upper floor")
	await _place(300, 128, "Z01 upper floor")
	await _die("Z01 upper floor death")
	await _enter(1)
	await _place(600, 144, "Z02 far ledge")
	await _reset_key("Z02 far ledge")
	await _enter(1)
	await _place(150, 304, "Z02 floor")
	await _die("Z02 floor death")
	for ticks in [8, 16]:
		var run := await _start_drop(224, 40, ticks)
		var label := "Z10 reset %d ticks into a fall" % ticks
		_check(not run[-1].floor, label + " was not mid-fall")
		await _reset_key(label)
		run = await _start_drop(224, 40, ticks)
		label = "Z10 death %d ticks into a fall" % ticks
		_check(not run[-1].floor, label + " was not mid-fall")
		await _die(label)


func _warp_case() -> void:
	await _enter(12)
	var s := await _place(150, 160, "Z13 upper floor")
	Input.action_press("move_right")
	for i in 90:
		s = await _tick()
		if s.p.y > 240:
			break
	_release()
	_check(s.p.y > 240 and s.p.x < 60, "Z13 warp did not happen, player %s" % s.p)
	await _holds("Z13 warp", s)


func _paused_case() -> void:
	var runs := []
	for pause_at in [-1, 14]:
		await _enter(9)
		var s := await _place(40, 224, "Z10 pause run")
		Input.action_press("move_down")
		Input.action_press("jump")
		await _leave("Z10 pause run", s)
		_release()
		var rows := []
		for i in 60:
			if i == pause_at:
				var held := _sample()
				_check(not held.floor, "Z10 pause was not mid-fall")
				paused = true
				var moved := ""
				for n in 10:
					var still := await _tick()
					if (still.view != held.view or still.p != held.p) and moved.is_empty():
						moved = "moved while paused: %s %s -> %s %s" % [held.p, held.view, still.p, still.view]
				_check(moved.is_empty(), "Z10 " + moved)
				paused = false
			var next := await _tick()
			rows.append([next.p, next.view])
		runs.append(rows)
	var first := -1
	for i in runs[0].size():
		if runs[0][i] != runs[1][i] and first < 0:
			first = i
	_check(first < 0, "Z10 paused fall diverges from the unpaused one at +%d: %s vs %s" % [
		first, runs[1][maxi(first, 0)], runs[0][maxi(first, 0)]])


# A beaten boss disables the world, physics space included. Beating it while the
# player is falling must freeze the view without an engine error.
func _boss_beaten_case() -> void:
	var label := "Z15 boss beaten in mid-jump"
	await _enter(14)
	await _place(60, stage.map.ZONES[14][2].y, label)
	Input.action_press("move_right")
	Input.action_press("jump")
	for i in 60:
		await _tick()
		if player.velocity.y > 0:
			break
	var before := _sample()
	_check(player.velocity.y > 0 and not before.floor and stage.boss != null,
		"%s was not falling: %s" % [label, before.p])
	stage.boss.hp = 0
	await _holds(label, before, 30)
	_check(stage.clear, "%s did not clear the stage" % label)
	_release()


# ------------------------------------------------------ E: changing prediction --

# The view may back up no faster than the larger of CORRECTION and the player's
# own rise; the player stays whole and the view comes to rest at contact.
func _judge_change(label: String, fall: Dictionary) -> void:
	var up := 0
	var samples: Array = fall.samples
	for i in range(1, samples.size()):
		up = maxi(up, samples[i - 1].view.y - samples[i].view.y)
	var faults := _fall_faults(fall, false)
	for rule in ["backup", "body", "speed", "settle"]:
		_check(not faults.has(rule), "%s [%s] %s | land=%s at +%d" % [
			label, rule, faults.get(rule, ""), fall.land, fall.contact])
	print("CHANGE %s land=%s ticks=%d max_up=%d" % [label, fall.land, fall.contact, up])


# Press towards a nearer floor in mid-fall while there is still room: the view
# only has to hold still.
func _steer_cases() -> void:
	# [belt top, x, player y to steer at, x to stop at, expected landing feet]
	for spec in [[224, 46, 268, 62, 320], [400, 108, 440, 126, 496]]:
		var label := "Z10 steer from %d x=%d" % [spec[0], spec[1]]
		await _enter(9)
		var s := await _place(spec[1], spec[0], label)
		var steer := func(last: Dictionary) -> void:
			if last.p.x >= spec[3]:
				Input.action_release("move_right")
			elif last.p.y >= spec[2]:
				Input.action_press("move_right")
		var fall := await _drop(label, s, steer)
		if fall.is_empty():
			continue
		_check(fall.land.y == spec[4], "%s landed at %s, expected feet %d" % [label, fall.land, spec[4]])
		_check(not _backs_up(fall.samples), "%s view moved up although the course only had to hold" % label)
		_judge_change(label, fall)
		_check_caught_up(label, fall)


# Run off course towards a deep floor with the view ahead, then let go or turn
# back over a near one: the view has to come back.
func _turn_cases() -> void:
	# [belt top, start x, drop at x, y to change at, new direction or "", expected feet]
	for spec in [[224, 124, 104, 272, "", 320], [224, 124, 104, 272, "move_right", 320]]:
		var label := "Z10 %s from %d at y=%d" % ["turn back" if spec[4] else "let go", spec[0], spec[3]]
		await _enter(9)
		var s := await _place(spec[1], spec[0], label)
		Input.action_press("move_left")
		for i in 90:
			if s.p.x <= spec[2]:
				break
			s = await _tick()
		var steer := func(last: Dictionary) -> void:
			if last.p.y >= spec[3]:
				Input.action_release("move_left")
				if spec[4]:
					Input.action_press(spec[4])
		var fall := await _drop(label, s, steer)
		if fall.is_empty():
			continue
		_check(fall.land.y == spec[5], "%s landed at %s, expected feet %d" % [label, fall.land, spec[5]])
		_check(_backs_up(fall.samples), "%s never had to take the view back" % label)
		_judge_change(label, fall)


# Slide down the left wall in a long fall and wall-jump out of it, early (small
# lead) and late (full lead).
func _wall_jump_cases() -> void:
	for wait in [6, 12, 20]:
		var label := "Z10 wall jump %d ticks into the fall from 224" % wait
		await _enter(9)
		var s := await _place(30, 224, label)
		var start_tick: int = s.tick
		var jumped := [false, false]
		var steer := func(last: Dictionary) -> void:
			var age: int = last.tick - start_tick
			if not jumped[0]:
				Input.action_press("move_left")
				if age >= wait and player.is_on_wall():
					Input.action_press("jump")
					jumped[0] = true
			elif not jumped[1] and player.velocity.y < 0:
				jumped[1] = true
				Input.action_release("move_left")
		var fall := await _drop(label, s, steer)
		if fall.is_empty():
			continue
		var samples: Array = fall.samples
		var rose := range(1, samples.size()).any(func(i: int): return samples[i].p.y < samples[i - 1].p.y - 3)
		_check(rose, "%s never wall-jumped" % label)
		_judge_change(label, fall)


# ------------------------------------------------------- F: counter-examples --

static func _copy(samples: Array) -> Array:
	return samples.map(func(s: Dictionary): return s.duplicate())


func _counter_examples() -> void:
	var caught: Array[String] = []
	var names := ["plain follow on a long drop", "view frozen on a ladder jump",
		"7 px sideways snap on a grab", "6 px overshoot"]
	if third_drop.is_empty() or ladder_jump.is_empty() or ladder_climb.is_empty():
		_check(false, "counter-examples have no recorded runs")
		return

	# 1: the old rule, centre = clamped player height.
	var plain := third_drop.duplicate()
	plain.samples = _copy(third_drop.samples)
	for s: Dictionary in plain.samples:
		s.view.y = roundi(clampf(s.p.y, 80, s.height - 80)) - HALF.y
	if not _fall_faults(third_drop, true).has("lead") and _fall_faults(plain, true).has("lead"):
		caught.append(names[0])

	# 2: the view stays on the take-off floor until contact.
	var frozen := ladder_jump.duplicate()
	frozen.samples = _copy(ladder_jump.samples)
	for i in frozen.contact:
		frozen.samples[i].view.y = frozen.samples[0].view.y
	if not _fall_faults(ladder_jump, true).has("body") and _fall_faults(frozen, true).has("body"):
		caught.append(names[1])

	# 3: the view jumps with the player onto the axis.
	var snap := _copy(ladder_climb)
	var grab := 0
	while grab < snap.size() and not snap[grab].ladder:
		grab += 1
	for i in range(grab, snap.size()):
		snap[i].view.x += 7
	if not _ladder_faults(ladder_climb, 4).has("hstep") and _ladder_faults(snap, 4).has("hstep"):
		caught.append(names[2])

	# 4: past the rest position by 6 px and back again before contact.
	var over := third_drop.duplicate()
	over.samples = _copy(third_drop.samples)
	for i in range(over.contact - 6, over.contact - 2):
		over.samples[i].view.y = third_drop.samples[third_drop.contact].view.y + 6
	if not _fall_faults(third_drop, true).has("up") and _fall_faults(over, true).has("up"):
		caught.append(names[3])

	print("COUNTER-EXAMPLES detected: ", ", ".join(caught))
	for label in names:
		_check(label in caught, "counter-example not detected: " + label)


func _run() -> void:
	Engine.max_fps = 0
	root.get_node("SessionService").save_path = "user://factory_camera_test.json"
	change_scene_to_file("res://scenes/repair_lab.tscn")
	# At low frame rates many physics ticks pass before the scene is swapped in.
	for i in 120:
		await physics_frame
		if current_scene != null and current_scene.get("player") != null:
			break
	for i in 3:
		await physics_frame
	stage = current_scene
	if stage == null or stage.get("player") == null:
		_check(false, "stage did not load")
		print("CAMERA RESULT checks=%d failures=%d trace=0" % [checks, failures])
		quit(1)
		return
	player = stage.player
	await _walk_off_case()
	await _route_drops()
	await _spot_drops()
	await _ladder_fall_cases()
	await _ladder_seam_cases()
	await _wall_slide_case()
	await _plain_jumps(1, "230 j304 j382", 2, Vector2(215, 256))
	await _plain_jumps(2, "205 j280 330 j348 j420", 1)
	await _plain_jumps(10, "128 j208 j272 j336 j416", 3)
	await _plain_jumps(9, "stand", 1)
	await _out_and_back()
	await _late_step_off()
	await _low_landing_jumps()
	await _high_fall()
	await _climb_cases()
	await _entry_cuts()
	await _retry_cases()
	await _warp_case()
	await _paused_case()
	await _steer_cases()
	await _turn_cases()
	await _wall_jump_cases()
	await _boss_beaten_case()
	_counter_examples()
	_release()
	print("LV02 CAMERA falls=%d hidden=%d climbs=%d plain_jumps=%d" % [falls, hidden, climbs, flat_jumps])
	print("CAMERA RESULT checks=%d failures=%d trace=%d" % [checks, failures, trace])
	quit(1 if failures else 0)
