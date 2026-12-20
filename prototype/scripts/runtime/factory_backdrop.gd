extends RefCounted

# Background loops for zones 08 and 13. They add no collision. Their phase
# comes only from the zone physics clock, so the camera and redraw timing cannot
# shift it.
const UI := preload("res://scripts/ui_style.gd")

# Zone 08: two non-solid catwalks cross the shaft, at (16..224, 288..312) and
# (96..224, 512..536). Their railings repeat one bay every 48 px, with a 9 px
# gap between the rail and the beam. Each bay that no ladder passes holds a
# small drive wheel. The layer draws behind the map, so the rail, posts and beam
# frame every wheel, and every opaque tile covers it. The wheels turn clockwise
# together, a quarter turn in four steps, in dim wall colours. Nothing moves
# along a belt or a ladder.
const WHEEL_TICKS := 20
const WHEELS := [Vector2i(44, 294), Vector2i(92, 294), Vector2i(188, 294), Vector2i(124, 518), Vector2i(172, 518)]
const WHEEL_RADIUS := 4
# Tip of the first spoke at each step; the other three are quarter turns of it.
const SPOKES := [Vector2i(3, 0), Vector2i(3, 1), Vector2i(2, 2), Vector2i(1, 3)]
const RIM := Color("304659")
const SPOKE := Color("3b5366")
const HUB := Color("2b3e52")

# Zone 13: air drawn into the drop vent. The existing direction chevrons and
# the streaks share one 8 px phase, so the two always move together.
const VENT_TICKS := 4
const VENT := Rect2(184, 114, 40, 43)
const VENT_PITCH := 8
const CHEVRON := Vector2(202, 126)
const STREAKS := [189, 193, 211, 215]
const STREAK := Vector2(1, 3)
const AIR := Color("6f8f9c")

enum Kind { NONE, WHEELS, VENT }

var kind := Kind.NONE
var ticks := 1
var period := 1
var offset := 0
var on_screen := false
var areas: Array[Rect2] = []
# The node whose drawing shows this loop; redrawn only on a visible change.
var canvas: CanvasItem

func _init(zone: int) -> void:
	match zone:
		7:
			kind = Kind.WHEELS
			ticks = WHEEL_TICKS
			period = SPOKES.size()
			for at: Vector2i in WHEELS:
				areas.append(Rect2(Vector2(at - Vector2i.ONE * WHEEL_RADIUS), Vector2.ONE * (WHEEL_RADIUS * 2 + 1)))
		12:
			kind = Kind.VENT
			ticks = VENT_TICKS
			period = VENT_PITCH
			areas.append(VENT)

func phase(tick: int) -> int:
	return posmod(tick / ticks, period)

# Same contract as FactoryBelt.advance: true only when a visible pixel changes
# or the loop enters or leaves the view. The phase also advances off screen.
func advance(tick: int, view: Rect2) -> bool:
	var next := phase(tick)
	var shown := false
	for area in areas:
		shown = shown or view.intersects(area)
	var changed := shown != on_screen or (shown and offset != next)
	on_screen = shown
	offset = next
	return changed

# Pixels of one wheel at a step, relative to its centre, as [offset, colour].
static func wheel(step: int) -> Array:
	var pixels := {}
	for dy in range(-WHEEL_RADIUS, WHEEL_RADIUS + 1):
		for dx in range(-WHEEL_RADIUS, WHEEL_RADIUS + 1):
			if roundi(Vector2(dx, dy).length()) == WHEEL_RADIUS:
				pixels[Vector2i(dx, dy)] = RIM
	var tip: Vector2i = SPOKES[posmod(step, SPOKES.size())]
	for k in 4:
		for t in range(1, maxi(absi(tip.x), absi(tip.y)) + 1):
			var n := float(t) / maxi(absi(tip.x), absi(tip.y))
			pixels[Vector2i(roundi(tip.x * n), roundi(tip.y * n))] = SPOKE
		tip = Vector2i(-tip.y, tip.x)
	pixels[Vector2i.ZERO] = HUB
	var out := []
	for at in pixels:
		out.append([at, pixels[at]])
	return out

func draw_wheels(target: CanvasItem) -> void:
	if not on_screen: return
	var pixels := wheel(offset)
	for centre: Vector2i in WHEELS:
		for pixel in pixels:
			target.draw_rect(Rect2(Vector2(centre + pixel[0]), Vector2.ONE), pixel[1])

# Tips of the three downward chevrons.
func chevrons() -> Array[Vector2]:
	var tips: Array[Vector2] = []
	for i in 3:
		tips.append(CHEVRON + Vector2(0, i * VENT_PITCH + offset))
	return tips

# Airflow segments, clipped to the vent. Inner and outer columns are half a
# pitch apart; both follow the chevron phase.
func streaks() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for x: int in STREAKS:
		var lag := VENT_PITCH / 2 if x in [193, 211] else 0
		for y in range(-VENT_PITCH, int(VENT.size.y), VENT_PITCH):
			var part := Rect2(Vector2(x, VENT.position.y + y + offset + lag), STREAK).intersection(VENT)
			if part.has_area(): out.append(part)
	return out

func draw_vent(target: CanvasItem) -> void:
	if not on_screen: return
	for part in streaks():
		target.draw_rect(part, AIR)
	for tip in chevrons():
		target.draw_line(tip - Vector2(5, 4), tip, UI.ACCENT, 2)
		target.draw_line(tip + Vector2(5, -4), tip, UI.ACCENT, 2)
