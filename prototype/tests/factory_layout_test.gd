extends SceneTree

# Test-only geometry and live combat checks. Never edit the production patrol table.
const Rules := preload("res://scripts/runtime/route_rules.gd")
const Factory := preload("res://scripts/runtime/factory_map.gd")
const Guard := preload("res://scripts/factory_guard.gd")
const Density := preload("res://tests/factory_density.gd")
const Checks := preload("res://scripts/runtime/layout_checks.gd")
const NORMAL := Checks.NORMAL
var failures := 0
var warnings := 0
var checks := 0
var patrol_samples := 0
var hits := 0
var guard_count := 0
var sampled_ticks := 0
var stage: Node

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FACTORY LAYOUT " + label)

func _run() -> void:
	root.get_node("SessionService").save_path = "user://factory_layout_test.json"
	if not Factory.available():
		push_error("Restore the project snapshot before running factory_layout_test")
		quit(1)
		return
	change_scene_to_file("res://scenes/repair_lab.tscn")
	for i in 4: await physics_frame
	stage = current_scene
	_check(root.get_visible_rect().size == Vector2(Rules.WIDTH, Rules.HEIGHT), "viewport")
	_density_cases()
	for zone in Factory.ZONES.size():
		stage._enter(zone)
		for i in 4: await physics_frame
		var guards := get_nodes_in_group("enemy")
		var config: Array = stage.PATROLS.get(zone, [])
		var label := "Z%02d %s" % [zone + 1, Factory.ZONES[zone][0]]
		_check(guards.size() == config.size(), label + " patrol count")
		if stage.boss:
			_check(guards.is_empty(), label + " boss room has unclassified escorts")
			print(label, " boss (excluded from regular density)")
			continue
		var sweeps: Array[Rect2] = []
		var probes := []
		for i in guards.size():
			var g: Guard = guards[i]
			var box := _body(g)
			var span := Vector2(g.patrol_distance, 0)
			var at_origin := Rect2(box.position + g.origin - g.global_position, box.size)
			sweeps.append(Rect2(at_origin.position - span, box.size + span * 2))
			guard_count += 1
			var id := "%s guard %d feet=%s" % [label, i+1, g.origin]
			_check(config.has(g.origin) and g.collision_layer & 8 != 0, id + " spawn or damage layer")
			if guard_count == 1: _shot_cases(at_origin, g.origin, stage.player)
			var stand := _audit_patrol(g, at_origin, id)
			if stand.is_finite(): probes.append([i, stand, id])
		await _audit_density(label, guards, sweeps)
		# Recreate a clean encounter for each input, after collecting all geometry.
		for probe in probes:
			for kind in ["idle", "run"]:
				await _live_shot(zone, probe[0], probe[1], probe[2], kind)
	for zone in stage.PATROLS:
		_check(zone >= 0 and zone < Factory.ZONES.size(), "unknown patrol zone %s" % zone)
	_check(guard_count > 0 and hits == guard_count * 2, "live shot coverage")
	print("FACTORY LAYOUT zones=%d guards=%d samples=%d hits=%d ticks=%d checks=%d warnings=%d failures=%d" % [
		Factory.ZONES.size(), guard_count, patrol_samples, hits, sampled_ticks, checks, warnings, failures])
	quit(1 if failures else 0)

func _body(g: Guard) -> Rect2:
	var shape := g._body_collision
	return shape.global_transform * shape.shape.get_rect()

# Sample simultaneous positions for three seconds, extending to 20 seconds
# wherever conveyor motion could carry a guard beyond its nominal patrol.
func _audit_density(label: String, guards: Array, sweeps: Array) -> void:
	if guards.is_empty():
		print(label, " guards=0")
		return
	var cam: Camera2D = stage.camera
	var start := Vector2i(cam.limit_left, cam.limit_top)
	var bounds := Rect2i(start, Vector2i(cam.limit_right, cam.limit_bottom) - start)
	var ticks := (3 if stage.map.belts.is_empty() else 20) * Engine.physics_ticks_per_second
	var crowd := Checks.Crowd.new(bounds)
	var bodies: Array[Rect2] = []
	for tick in ticks:
		bodies.clear()
		for i in guards.size():
			if not is_instance_valid(guards[i]):
				_check(false, label + " lost actor during patrol sampling")
				return
			bodies.append(_body(guards[i]))
		crowd.watch(bodies)
		sampled_ticks += 1
		await physics_frame
	for i in guards.size():
		var g: Guard = guards[i]
		var r := crowd.seen[i]
		var half := _body(g).size.x / 2
		var left := r.position.x + half
		var right := r.end.x - half
		var excess := maxf(g.origin.x-left, right-g.origin.x) - g.patrol_distance
		# The patrol reverses on the tick after crossing its endpoint.
		if excess > 1.0:
			warnings += 1
			print("WARNING %s guard %d origin=%s radius=%s observed=[%.2f,%.2f] excess=%.2f" % [
				label, i+1, g.origin, g.patrol_distance, left, right, excess])
	var peak: int = crowd.most.count
	var potential := crowd.potential(sweeps)
	var info := "%s guards=%d peak=%d at=%s tick=%d potential=%d at=%s" % [
		label, guards.size(), peak, crowd.most.at, crowd.most.tick, potential.count, potential.at]
	if stage._locked():
		print(info, " locked encounter, recorded separately")
		return
	print(info)
	_check(peak <= Rules.MAX_VISIBLE, info + " simultaneous crowd")
	if potential.count > Rules.MAX_VISIBLE and peak <= Rules.MAX_VISIBLE:
		warnings += 1
		print("WARNING patrol envelopes can overlap: ", info)

func _density_cases() -> void:
	var bounds := Rect2i(0, 0, Rules.WIDTH * 2, Rules.HEIGHT * 2)
	var a := Rect2(0, 0, 16, 16)
	var edge := Rect2(Rules.WIDTH + 16, 0, 16, 16)
	var below := Rect2(0, Rules.HEIGHT + 16, 16, 16)
	var same := [a, a, a]
	var spread := [a, a, edge]
	var sweep := [a, a, edge.grow(2)]
	_check(Density.peak(bounds, same).count > Rules.MAX_VISIBLE, "reject three stacked guards")
	_check(Density.peak(bounds, [a, below]).count == 1, "vertical separation")
	var result := Density.peak(bounds, sweep)
	_check(Density.peak(bounds, [a, edge.grow(1)]).count == 1, "touching edge is invisible")
	_check(Density.peak(bounds, [a, below.grow(2)]).count == 2, "one-pixel vertical overlap")
	var last := Rect2(bounds.end - Vector2i.ONE, Vector2.ONE)
	_check(Density.peak(bounds, [last]).at == bounds.end - Density.VIEW, "last possible camera origin")
	_check(Density.peak(bounds, spread).count == 2 and result.count == 3, "patrol-only crowd at seam")
	_check(result.at == Vector2i(15, 0), "locate one-pixel overlap")
	var far := Rect2(bounds.end.x - 16, 0, 16, 16)
	var who := func(boxes: Array) -> Array: return Checks.Crowd.screens(bounds, boxes).map(func(screen: Dictionary) -> Array: return screen.who)
	_check(who.call([a, far, a, far, a, far]) == [[0, 2, 4], [1, 3, 5]], "every crowded screen")
	_check(who.call([a, a, a, a]) == [[0, 1, 2, 3]] and who.call(spread) == [], "no part of a crowd again")

func _shot_cases(box: Rect2, feet: Vector2, player: FeelPlayer) -> void:
	var center := feet - Vector2(0, player._body_shape.size.y/2)
	for kind in ["idle", "run"]:
		for direction in [-1, 1]:
			var muzzle := center + player.buster_muzzle_local_position(kind, direction)
			_check((muzzle.x - feet.x)*direction > 0, kind + " facing")
			_check(Checks.overlap(box, muzzle.y) >= Rules.MIN_OVERLAP, kind + " level hit")
			for offset in [-32, 16]:
				var shifted := Rect2(box.position + Vector2(0, offset), box.size)
				_check(Checks.overlap(shifted, muzzle.y) < Rules.MIN_OVERLAP, kind + " reject shifted target")

# Factory patrols on this route are approached from the left.
func _audit_patrol(g: Guard, box: Rect2, label: String) -> Vector2:
	var found := Checks.patrol(stage.world.get_world_2d().direct_space_state, stage.player, g.origin, box, g.patrol_distance, -1, true)
	patrol_samples += found.samples
	print(label, " stand=", found.stand, " min_overlap=", found.overlap)
	_check(found.stand.is_finite(), label + " no supported firing position")
	_check(found.failed.is_empty(), "%s %s required overlap=%s" % [label, found.failed, Rules.MIN_OVERLAP])
	return found.stand

func _live_shot(zone: int, index: int, stand: Vector2, label: String, kind: String) -> void:
	stage._enter(zone)
	var p: FeelPlayer = stage.player
	var guard: Guard = get_nodes_in_group("enemy")[index]
	p.position = stand
	for i in 3: await physics_frame
	if kind == "run":
		Input.action_press("move_right")
		for i in 3: await physics_frame
	var hp := guard.hp
	var fire := p.action_for_weapon("buster")
	Input.action_press(fire)
	await physics_frame
	Input.action_release(fire)
	await physics_frame
	Input.action_release("move_right")
	var shot := get_first_node_in_group("player_buster") as FeelBusterShot
	var valid := shot != null and shot.launch_kind == kind and shot.charge_level == FeelBusterShot.ChargeLevel.NORMAL
	if valid:
		valid = shot.collision_size() == NORMAL.collision and shot.collision_mask & guard.collision_layer != 0
	for i in 24:
		if guard.hp < hp: break
		await physics_frame
	var hit := valid and guard.hp == hp - NORMAL.damage
	if hit: hits += 1
	_check(hit, "%s %s missed or wrong shot from %s hp=%s" % [label, kind, stand, guard.hp])
