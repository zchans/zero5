extends SceneTree

const Factory := preload("res://scripts/runtime/factory_map.gd")
const Belt := preload("res://scripts/runtime/factory_belt.gd")
const Backdrop := preload("res://scripts/runtime/factory_backdrop.gd")
const SHAFT := Rect2(0, 0, 240, 1000)
const UI := preload("res://scripts/ui_style.gd")
const SAMPLES := {0:0, 5:3, 15:9, 30:18, 60:36}
const VIEW := Rect2(0, 0, 240, 160)
var checks := 0
var failures := 0
var trace := 0
var stage: Node

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, details: String) -> void:
	checks += 1
	if ok: return
	failures += 1
	push_error("Factory belt " + details)

func _matches(px: int, tick: int, speed: float) -> bool:
	return absf(px - tick * speed / 60.0) <= 0.501

func _all_segments() -> void:
	var east := 0
	var west := 0
	for zone in Factory.ZONES.size():
		stage._enter(zone)
		var belts: Array = stage.map.belts
		_check(belts.size() == (5 if zone in [7,8,9] else 0), "Z%d count" % (zone+1))
		for belt: Belt in belts:
			var r := belt.rect
			var label := "Z%02d %s" % [zone+1, r]
			var speed := belt.body.constant_linear_velocity.x
			var direction := 1 if stage.map.grid[Vector2i(r.position/16)] == Factory.EAST else -1
			if direction == 1: east += 1
			else: west += 1
			_check(speed == direction * 36, label + " physical speed")
			_check(belt.body.position == r.get_center() and belt.body.get_child(0).shape.size == r.size, label + " bounds")
			_check(belt.body.get_child(0).one_way_collision, label + " solid from below")
			_check(stage.belt_ticks == 0 and belt.travel == 0, label + " initial phase")
			var before := 0
			for tick in 81:
				var dirty := belt.advance(tick, r)
				_check(_matches(belt.travel, tick, speed), "%s F%d drift" % [label,tick])
				if tick != 0: _check(dirty == (belt.travel != before), label + " redundant or missed redraw")
				if tick in SAMPLES:
					_check(belt.travel == SAMPLES[tick] * direction, "%s F%d sample" % [label,tick])
				trace = (trace * 31 + posmod(belt.travel, 48) + int(r.size.x)) % 1000000007
				before = belt.travel
			_check(belt.travel == direction * 48, label + " cycle")
			_check(belt.advance(81, Rect2()) and not belt.on_screen, label + " cull")
			_check(not belt.advance(98, Rect2()), label + " hidden redraw")
			_check(belt.advance(100, r) and belt.travel == direction * 60, label + " camera re-entry")
	_check(east == 9 and west == 6, "direction census")
	_check(not _matches(20,60,36) and not _matches(-36,60,36), "expected rejection of old or reversed travel")
	print("BELT zones=15 east=%d west=%d" % [east,west])

func _ride(zone: int, point: Vector2, speed: int) -> void:
	stage._enter(zone)
	var player: FeelPlayer = stage.player
	player.position = point
	for i in 5: await physics_frame
	var found: Belt
	for b in stage.map.belts:
		if b.rect.has_point(point + Vector2(0, 15)): found = b
	_check(found != null, "missing ride at %s" % point)
	if not found: return
	var start := player.position.x
	var origin := found.travel
	var clock: int = stage.belt_ticks
	paused = true
	for i in 5: await physics_frame
	_check(stage.belt_ticks == clock and found.travel == origin and player.position.x == start, "pause drift")
	paused = false
	for t in range(1,61):
		await physics_frame
		var dx := player.position.x - start
		_check(player.is_on_floor() and found.on_screen, "Z%d lost the floor F%d" % [zone+1,t])
		_check(absf(dx - (found.travel - origin)) <= 1.0, "Z%d foot slip F%d" % [zone+1,t])
	_check(absf(player.position.x - start - speed) < 0.1, "ride distance")
	print("BELT ride Z%d player=%.2f surface=%d" % [zone+1, player.position.x - start, found.travel - origin])
	var old_body := found.body
	stage._retry()
	for i in 6:
		await physics_frame
		if not is_instance_valid(old_body): break
	_check(not is_instance_valid(old_body) and stage.belt_ticks < 3, "retry retained old floor or clock")
	for b in stage.map.belts:
		_check(_matches(b.travel, stage.belt_ticks, b.body.constant_linear_velocity.x), "retry phase")

# The optional graphical run exercises the actual draw commands. A striped
# diagnostic atlas gives each source column a unique value without using art.
func _pixels(pair: Array[Belt]) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(112,32)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var canvas := Node2D.new()
	viewport.add_child(canvas)
	var image := Image.create(112,32,false,Image.FORMAT_RGBA8)
	for x in 112:
		image.fill_rect(Rect2i(x,0,1,32),Color8(x*2,0,0))
	var atlas := ImageTexture.create_from_image(image)
	canvas.draw.connect(func():
		for b in pair: b.draw(canvas, atlas))
	for step in 48:
		for b in pair: b.advance(roundi(step * 60.0 / 36.0), VIEW)
		canvas.queue_redraw()
		await RenderingServer.frame_post_draw
		var result := viewport.get_texture().get_image()
		# Treads are inset 2 px, wheel housings extend 1 px farther.
		var bounds := result.get_used_rect()
		_check(bounds == Rect2i(9,8,94,14), "paint bounds %s step %d" % [bounds,step])
		for b in pair:
			var x := int(b.rect.position.x)
			var shift := step if x == 8 else -step
			for u in range(2,46):
				var expected := x + 16 + posmod(u - shift,16)
				_check(result.get_pixel(x+u,10).r8 == expected*2, "panel seam x=%d step=%d" % [x+u,step])
			# The leading pixel of the bright chevron follows the surface.
			var direction := 1 if x == 8 else -1
			var tip := 8 + posmod(shift + direction - 8,24)
			_check(result.get_pixel(x+tip,14).to_rgba32() == Belt.LIGHT.to_rgba32(), "chevron phase %d" % step)
			var rim: Vector2 = Belt.RIM[posmod(shift,12)]
			for cx in [x+4,x+43]:
				var marker := result.get_pixel(cx+int(rim.x),18+int(rim.y))
				_check(marker.to_rgba32() == Belt.LIGHT.to_rgba32(), "wheel x=%d step=%d" % [cx,step])
			for edge in [x,x+47]:
				for y in range(8,24):
					_check(result.get_pixel(edge,y).a == 0.0, "edge bleed x=%d" % edge)
	viewport.free()
	print("BELT pixels=48 phases both directions")

func _adjacent() -> void:
	var lab := Node2D.new()
	var pair: Array[Belt] = []
	for i in 2:
		var r := Rect2(8+i*48,8,48,16)
		var body := Factory.solid(lab,r,true)
		body.constant_linear_velocity.x = 36 if i == 0 else -36
		pair.append(Belt.new(r,body))
	for t in 81:
		for b in pair: b.advance(t,VIEW)
		_check(pair[0].travel == -pair[1].travel, "adjacent direction F%d" % t)
	_check(Belt.RIM[1].x > Belt.RIM[0].x and Belt.RIM[-1].x < Belt.RIM[0].x, "wheel direction")
	if DisplayServer.get_name() != "headless": await _pixels(pair)
	lab.free()

func _mix(value: int) -> void:
	trace = (trace * 31 + value) % 1000000007

static func _luminance(c: Color) -> float:
	return c.srgb_to_linear().get_luminance()

# WCAG contrast ratio.
static func _contrast(a: Color, b: Color) -> float:
	return (maxf(_luminance(a), _luminance(b)) + 0.05) / (minf(_luminance(a), _luminance(b)) + 0.05)

func _census() -> void:
	for zone in Factory.ZONES.size():
		stage._enter(zone)
		var b: Backdrop = stage.backdrop
		var expected: int = {7: Backdrop.Kind.WHEELS, 12: Backdrop.Kind.VENT}.get(zone, Backdrop.Kind.NONE)
		_check(b.kind == expected and b.offset == 0, "Z%02d backdrop kind or phase" % (zone+1))
		_check(stage.world.get_child(0) is Sprite2D, "Z%02d map image is no longer the first world child" % (zone+1))
		match b.kind:
			Backdrop.Kind.WHEELS:
				var layer: Node2D = b.canvas
				_check(layer.get_parent() == stage.world.get_child(0) and layer.show_behind_parent
					and layer.get_child_count() == 0, "wheels are not a childless layer behind the map")
			Backdrop.Kind.VENT:
				_check(b.canvas == stage.machinery, "vent is not drawn with the machinery")
			_:
				_check(b.canvas == null and not b.advance(60, SHAFT), "Z%02d idle backdrop redraws" % (zone+1))

static func _turn(pixels: Array) -> Dictionary:
	var out := {}
	for pixel in pixels:
		out[Vector2i(-pixel[0].y, pixel[0].x)] = pixel[1]
	return out

static func _pixel_map(pixels: Array) -> Dictionary:
	var out := {}
	for pixel in pixels:
		out[pixel[0]] = pixel[1]
	return out

# Zone 08: one 80-frame cycle of the catwalk wheels. Each wheel sits in a
# railing bay, framed by rail and beam, away from ladders, hazards and belt
# tops; four distinct steps make a clockwise quarter turn of a four-fold wheel.
func _wheels() -> void:
	stage._enter(7)
	var b: Backdrop = stage.backdrop
	var map: Factory = stage.map
	var frames := []
	for step in 4:
		var pixels := Backdrop.wheel(step)
		frames.append(_pixel_map(pixels))
		_check(_turn(pixels) == frames[step], "wheel step %d lacks four-fold symmetry" % step)
		for pixel in pixels:
			_check(maxi(absi(pixel[0].x), absi(pixel[0].y)) <= Backdrop.WHEEL_RADIUS, "wheel pixel outside 9 x 9")
			_check(_contrast(pixel[1], Color("17243a")) < 2.0, "wheel colour too strong")
		_mix(pixels.size() * 10 + step)
	for step in 4:
		_check(frames[step] != frames[(step + 1) % 4], "wheel steps %d and %d look the same" % [step, step + 1])
	# The first spoke runs clockwise in screen space: y grows while x shrinks.
	for step in 4:
		var a: Vector2i = Backdrop.SPOKES[step]
		var first: Vector2i = Backdrop.SPOKES[0]
		var c: Vector2i = Backdrop.SPOKES[step + 1] if step < 3 else Vector2i(-first.y, first.x)
		_check(a.x * c.y - a.y * c.x > 0, "wheel turns anticlockwise at step %d" % step)
	for color in [Color("b7d4cf"), Color("74969b"), Belt.LIGHT, Belt.STEEL, Color("8be6cb")]:
		_check(_contrast(color, Color("17243a")) > 4.5, "interactive colour too weak %s" % color)
	var keep_out: Array[Rect2] = map.hazards.duplicate()
	for node in stage.world.get_children():
		if node is ClimbLadder:
			keep_out.append(Rect2(node.position - Vector2(node.width / 2, 16), Vector2(node.width, node.height + 32)))
	for belt in map.belts:
		# The surface and the 16 px a player stands in above it.
		keep_out.append(Rect2(belt.rect.position - Vector2(0, 16), belt.rect.size + Vector2(0, 16)))
	for area in b.areas:
		var centre := Vector2i(area.get_center())
		# A railing bay: open in the middle, rail above and beam below.
		_check(map.image.get_pixelv(centre).a == 0.0 and map.image.get_pixelv(centre - Vector2i(0, 5)).a > 0.0
			and map.image.get_pixelv(centre + Vector2i(0, 5)).a > 0.0, "wheel %s is not framed by a railing bay" % centre)
		for rect in keep_out:
			_check(not area.grow(4).intersects(rect), "wheel %s touches %s" % [centre, rect])
	var copy := Backdrop.new(Backdrop.Kind.WHEELS)
	for tick in 81:
		var dirty := copy.advance(tick, SHAFT)
		_check(copy.offset == (tick / 20) % 4, "wheel F%d phase" % tick)
		_check(dirty == (tick % 20 == 0), "wheel F%d redundant or missed redraw" % tick)
		_mix(copy.offset)
	_check(copy.offset == 0, "wheel cycle seam")
	# The camera moves the view, not the phase.
	_check(copy.advance(88, Rect2(0, 600, 240, 160)) and not copy.on_screen, "wheel cull")
	_check(not copy.advance(96, Rect2(0, 640, 240, 160)), "wheel hidden redraw")
	_check(copy.advance(217, Rect2(0, 200, 240, 160)) and copy.offset == 2, "wheel camera re-entry")
	_check(not copy.advance(217, Rect2(0, 250, 240, 160)), "wheel redraw on camera pan")
	print("BACKDROP wheels=%d steps=4 frames=80 keep_out=%d" % [b.areas.size(), keep_out.size()])

# Zone 13: airflow and chevrons share one 32-frame phase.
func _vent() -> void:
	var b := Backdrop.new(Backdrop.Kind.VENT)
	for tick in 33:
		var dirty := b.advance(tick, Rect2(0, 0, 240, 160))
		_check(b.offset == (tick / 4) % 8, "vent F%d phase" % tick)
		_check(dirty == (tick == 0 or tick % 4 == 0), "vent F%d redundant or missed redraw" % tick)
		var tips := b.chevrons()
		for i in 3:
			_check(tips[i] == Vector2(202, 126 + i * 8 + b.offset), "vent F%d chevron" % tick)
			_check(Backdrop.VENT.grow(-1).has_point(tips[i] - Vector2(5, 4)) and Backdrop.VENT.has_point(tips[i] + Vector2(0, 1)), "chevron outside vent")
		var whole := 0
		for r in b.streaks():
			_check(Backdrop.VENT.encloses(r), "streak outside vent")
			if r.size.y < 3: continue
			whole += 1
			var lag := 4 if int(r.position.x) in [193, 211] else 0
			_check(posmod(int(r.position.y) - 114 - lag - b.offset, 8) == 0, "vent F%d airflow out of step" % tick)
			_mix(int(r.position.y))
		_check(whole >= 16, "vent F%d airflow count %d" % [tick, whole])
		_mix(int(tips[0].y))
	_check(b.offset == 0, "vent cycle seam")
	_check(b.advance(40, Rect2(0, 160, 240, 160)) and not b.on_screen, "vent cull")
	_check(not b.advance(44, Rect2(0, 160, 240, 160)), "vent hidden redraw")
	# The drop trigger is x > 184 on the upper floor; the vent covers it, and
	# stays clear of the entry hatch, the pad, the lower room's guard and its shots.
	_check(Backdrop.VENT.position.x == 184 and Backdrop.VENT.end.x == 224 and Backdrop.VENT.end.y <= 160, "vent trigger cover")
	var pad: Array = stage.PADS[12][0]
	var hatch: Vector2 = Factory.ZONES[12][2]
	for rect in [Rect2(hatch - Vector2(30, 32), Vector2(60, 32)), Rect2(pad[0] - pad[2] / 2, pad[1], pad[2], 6), Rect2(0, 176, 240, 128)]:
		_check(not Backdrop.VENT.intersects(rect), "vent touches %s" % rect)
	_check(Backdrop.AIR.s < UI.ACCENT.s and Backdrop.AIR.srgb_to_linear().get_luminance() < UI.ACCENT.srgb_to_linear().get_luminance() / 2,
		"airflow reads like the marker")
	print("BACKDROP vent steps=8 frames=32 streaks=4 chevrons=3")

# The running level: the zone clock drives both loops, pause freezes them,
# retry restarts them, and each zone redraws only on a visible step.
func _live(zone: int, feet: Vector2, frames: int, steps: int) -> void:
	stage._enter(zone)
	var player: FeelPlayer = stage.player
	player.position = feet - Vector2(0, 15)
	player.set_physics_process(false)
	for node in stage.world.get_children():
		if node.is_in_group("enemy"): node.set_physics_process(false)
	var b: Backdrop = stage.backdrop
	await physics_frame
	await physics_frame
	var draws := [0]
	var count := func(): draws[0] += 1
	b.canvas.draw.connect(count)
	var clock: int = stage.belt_ticks
	for t in frames:
		await physics_frame
	_check(b.on_screen and b.offset == b.phase(stage.belt_ticks), "Z%d live phase" % (zone+1))
	_check(draws[0] == steps, "Z%d redraws %d for %d steps" % [zone+1, draws[0], steps])
	_check(stage.belt_ticks - clock == frames, "Z%d clock" % (zone+1))
	# Screen rows of the loop with this camera; the HUD covers rows 0 to 15.
	var top: float = b.areas[0].position.y - (stage.camera.get_screen_center_position().y - 80)
	_check(top >= 16, "Z%d loop under the HUD at screen y %d" % [zone+1, top])
	var phase := b.offset
	paused = true
	for i in 9: await physics_frame
	_check(b.offset == phase and draws[0] == steps, "Z%d pause drift" % (zone+1))
	paused = false
	b.canvas.draw.disconnect(count)
	var old := b
	stage._retry()
	for i in 6:
		await physics_frame
		if stage.backdrop != old: break
	_check(stage.backdrop != old and stage.belt_ticks < 3 and stage.backdrop.offset == 0, "Z%d retry phase" % (zone+1))
	_mix(draws[0])
	print("BACKDROP live Z%d frames=%d redraws=%d" % [zone+1, frames, draws[0]])

# Zone 08 with a moving camera: on every frame, the wheels and each belt must be
# culled against the view that frame actually shows.
func _sweep() -> void:
	stage._enter(7)
	var player: FeelPlayer = stage.player
	player.set_physics_process(false)
	var b: Backdrop = stage.backdrop
	var wrong := 0
	var frames := 0
	# Each rendered frame whose wheels differ from the last one must redraw.
	# Several physics ticks can share a frame, so this is a lower bound.
	var tally := {"draws": 0, "needed": 0, "last": [b.on_screen, b.offset]}
	var on_draw := func(): tally.draws += 1
	var on_frame := func():
		var now := [b.on_screen, b.offset if b.on_screen else -1]
		if now != tally.last: tally.needed += 1
		tally.last = now
	await process_frame
	tally.last = [b.on_screen, b.offset if b.on_screen else -1]
	b.canvas.draw.connect(on_draw)
	process_frame.connect(on_frame)
	for y in range(120, 780, 9) + range(780, 120, -13):
		player.position = Vector2(120, y)
		await physics_frame
		var view := Rect2(stage.camera.get_screen_center_position() - Vector2(120, 80), Vector2(240, 160))
		frames += 1
		if b.on_screen != b.areas.any(func(a): return view.intersects(a)): wrong += 1
		for belt in stage.map.belts:
			if belt.on_screen != view.intersects(belt.rect): wrong += 1
	b.canvas.draw.disconnect(on_draw)
	process_frame.disconnect(on_frame)
	_check(wrong == 0, "stale view on %d culling decisions" % wrong)
	_check(tally.needed >= 4 and tally.draws >= tally.needed, "wheel redraws %d for %d changed frames" % [tally.draws, tally.needed])
	_mix(frames)
	print("BACKDROP sweep frames=%d stale=%d" % [frames, wrong])

func _canvas(size: Vector2i, paint: Callable) -> Array:
	var viewport := SubViewport.new()
	viewport.size = size
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var canvas := Node2D.new()
	viewport.add_child(canvas)
	canvas.draw.connect(paint.bind(canvas))
	return [viewport, canvas]

# Graphical run only: the real draw calls, phase by phase.
func _backdrop_pixels() -> void:
	var rear := Backdrop.new(Backdrop.Kind.WHEELS)
	var pair := _canvas(Vector2i(240, 560), func(c): rear.draw_wheels(c))
	for step in 4:
		rear.advance(step * Backdrop.WHEEL_TICKS, SHAFT)
		pair[1].queue_redraw()
		await RenderingServer.frame_post_draw
		var shot: Image = pair[0].get_texture().get_image()
		var expected := _pixel_map(Backdrop.wheel(step))
		var painted := 0
		for y in shot.get_height():
			for x in shot.get_width():
				var colour := shot.get_pixel(x, y)
				if colour.a == 0.0: continue
				painted += 1
				var near := Vector2i.ZERO
				for centre: Vector2i in Backdrop.WHEELS:
					if (Vector2i(x, y) - centre).length() <= 6: near = centre
				var at := Vector2i(x, y) - near
				_check(near != Vector2i.ZERO and expected.has(at) and colour.to_rgba32() == expected[at].to_rgba32(), "wheel pixel (%d,%d) step %d" % [x, y, step])
		_check(painted == expected.size() * Backdrop.WHEELS.size(), "wheel pixels %d step %d" % [painted, step])
	pair[0].free()
	var vent := Backdrop.new(Backdrop.Kind.VENT)
	pair = _canvas(Vector2i(240, 160), func(c): vent.draw_vent(c))
	var first := {}
	for step in 8:
		vent.advance(step * Backdrop.VENT_TICKS, Rect2(0, 0, 240, 160))
		pair[1].queue_redraw()
		await RenderingServer.frame_post_draw
		var shot: Image = pair[0].get_texture().get_image()
		_check(Rect2i(Backdrop.VENT).encloses(shot.get_used_rect()), "vent paint outside step %d" % step)
		var marks := {}
		var air := 0
		for x in range(184, 224):
			for y in range(114, 157):
				var colour := shot.get_pixel(x, y)
				if colour.to_rgba32() == UI.ACCENT.to_rgba32():
					marks[Vector2i(x, y - step)] = true
				elif colour.to_rgba32() == Backdrop.AIR.to_rgba32():
					air += 1
					var lag := 4 if x in [193, 211] else 0
					_check(x in Backdrop.STREAKS and posmod(y - 114 - lag - step, 8) < 3, "airflow (%d,%d) step %d" % [x, y, step])
		# Chevrons keep one shape and move with the airflow.
		if step == 0: first = marks
		_check(marks.size() > 20 and marks.keys() == first.keys(), "chevron shape step %d" % step)
		var expected := 0
		for r in vent.streaks(): expected += int(r.get_area())
		_check(air == expected, "airflow pixels %d of %d step %d" % [air, expected, step])
	pair[0].free()
	print("BACKDROP pixels wheels=4 vent=8 phases")

# Reveal the two background walls without their opaque foreground. Align the
# tops and sample the last column of the old room and the first of the new one.
func _wall_pixels() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(96, 801)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var walls := preload("res://scenes/repair_lab.tscn").instantiate()
	walls.process_mode = Node.PROCESS_MODE_DISABLED
	viewport.add_child(walls)
	walls.music.stop()
	walls.camera.enabled = false
	walls.get_node("Interface").hide()
	walls.world.hide()
	walls.old_world = walls.world
	walls.position.x = 48
	viewport.canvas_transform = Transform2D.IDENTITY
	for z in [3, 6, 12]:
		var left: Array = Factory.ZONES[z][1]
		var right: Array = Factory.ZONES[z + 1][1]
		walls.old_size = Vector2i(left[0].size() * 240, left.size() * 160)
		walls.map.size = Vector2i(right[0].size() * 240, right.size() * 160)
		walls.old_world.position.x = -walls.old_size.x
		walls.queue_redraw()
		await RenderingServer.frame_post_draw
		var shot := viewport.get_texture().get_image()
		for x in [1, 49]:
			var h: int = walls.old_size.y if x == 1 else walls.map.size.y
			var label := "L%02d x=%d height=%d" % [z + 1, x, h]
			_check(shot.get_pixel(x, h - 1).to_rgba32() == Color("233448").to_rgba32(), "short wall pillar " + label)
			_check(shot.get_pixel(x, h).a == 0, "wall pillar outside room " + label)
	viewport.free()
	print("BACKDROP wall edges L04 L07 L13")

func _run() -> void:
	root.get_node("SessionService").save_path = "user://factory_machinery_test.json"
	if not Factory.available():
		push_error("Restore factory assets before testing")
		quit(1)
		return
	change_scene_to_file("res://scenes/repair_lab.tscn")
	await scene_changed
	await physics_frame
	stage = current_scene
	_all_segments()
	await _ride(7, Vector2(112,241), -36)
	await _ride(8, Vector2(210,113), 36)
	_census()
	_wheels()
	_vent()
	# Two full cycles each, camera fixed. Belts in zone 08 redraw the
	# machinery, not the wheel layer, so only wheel steps count there.
	await _live(7, Vector2(120,320), 160, 8)
	await _sweep()
	await _live(12, Vector2(150,160), 64, 16)
	# Let the audio mixer release the last zone stream during pixel sampling.
	stage.music.stop()
	stage.music.stream = null
	await _adjacent()
	if DisplayServer.get_name() != "headless":
		await _backdrop_pixels()
		await _wall_pixels()
	print("BELT RESULT checks=%d failures=%d trace=%d" % [checks,failures,trace])
	quit(1 if failures else 0)
