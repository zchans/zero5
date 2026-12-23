extends Node2D

# One end or both of the ways that meet a zone, see stage_route.gd: how the player came
# in, and one exit. Both ends of a way use its style and the number of the zone it leads
# to. A zone with more exits has more of these, only the first with the entry.
const Zone := preload("res://scripts/runtime/stage_zone.gd")
const Kind := Zone.Exit
# Exit kinds in route order, for tests that still index them.
static var LINKS := preload("res://scripts/runtime/factory_zones.gd").old_links()
const HOLD := 8
const PAN := 16
const Door := preload("res://scripts/runtime/factory_door_frames.gd")
var art: Door
var closing := 0
const DARK := Color("101725")
const DEEP := Color("192338")
const RAIL := Color("38455c")
const STEEL := Color("607089")
const EDGE := Color("9baabe")
const LIGHT := Color("70eed4")
const AMBER := Color("ffc461")
const RED := Color("ff775c")
const DIGITS := [0x7b6f,0x2492,0x73e7,0x73cf,0x5bc9,0x79cf,0x79ef,0x7249,0x7bef,0x7bcf]
const FLAG := 0
# Half width of where one stands to leave.
const REACH := 16
# A hall this close to the edge of its zone reaches up to it.
const HALL := 80

var way := {}  # the exit, empty without one
var index: int
var spawn: Vector2
var goal: Vector2
var width: int
var incoming := -1
var outgoing := -1
# The exit at the end of the stage shows a flag, not a number.
var last: bool:
	get: return way.is_empty() or way.to < 0
# Where the hall that the player came through goes on, -1 left and 1 right.
var side := -1
# An exit does not take the player who arrives in front of it, until having left it once.
var armed := true
var opening := 0
var locked := false
var arrival := 0
var pan_distance := 0.0
var near_exit := false
# A door hangs in the seam between two maps: its housing is split between
# this map's right edge and the next map's left edge. One door per seam. The
# stage keeps it shut until touched, opens it with the game paused, scrolls
# into the next map and closes it there.
# Each map ends in one solid 16 px housing tile at the seam; the closed door
# assembly spans both tiles.
const HOUSING := 16
# The entry leaf stays fully open while the stage scrolls into the room.
var entry_open := false
# The map being left stops drawing its exit once the next map owns the seam.
var show_exit := true
# Last drawn frame of each door, keyed by entry. Read by the door layout test.
var drawn := {}

# `came` and `out` are the two ways, empty where there is none.
func setup(size: Vector2i, number: int, came: Dictionary, out: Dictionary, from_x: float, frames: Door) -> void:
	art = frames
	index = number
	way = out
	width = size.x
	if came:
		spawn = came.arrives
		incoming = came.kind
	if out:
		goal = out.at
		outgoing = out.kind
	# Until update_gate() runs, which it does not while the view moves on.
	var gate: String = way.get("gate", "style")
	locked = gate == "shut" or gate == "style" and outgoing == Kind.LOCK
	if incoming in [Kind.HALL, Kind.BEND] and spawn.x * 2 > width: side = 1
	# A shut leaf is solid. It is also the lock of the guarded room.
	if is_door(incoming): _add_leaf_body(entry_seam())
	if is_door(outgoing): _add_leaf_body(exit_seam())
	if from_x >= 0 and incoming == Kind.HALL:
		arrival = PAN
		if side < 0 and spawn.x <= HALL: pan_distance = clampf(from_x - spawn.x, 0.0, 192.0)
	elif from_x >= 0 and incoming >= 0 and not is_door(incoming):
		arrival = PAN

func _add_leaf_body(seam: Vector2) -> void:
	var body := StaticBody2D.new()
	body.position = seam + Vector2(0,-32)
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	shape.shape.size = Vector2(HOUSING*2,64)
	body.add_child(shape)
	add_child(body)

# Floor point of the seam on each side, in this map's coordinates.
func entry_seam() -> Vector2:
	return Vector2(0, spawn.y)

func exit_seam() -> Vector2:
	return Vector2(width, goal.y)

static func is_door(kind: int) -> bool:
	return kind in [Kind.SHUTTER, Kind.LOCK, Kind.BOSS]

func open_ticks() -> int:
	return art.tracks[Door.OPEN].size()

func advance_opening() -> void:
	opening += 1
	queue_redraw()

func camera_shift() -> float:
	return -roundf(pan_distance * smoothstep(0.0, PAN, arrival))

# Player x at which the body (half width 7.5) meets the door housing.
func touch_x() -> float:
	return width - HOUSING - 8.5

# Where the feet of a player who leaves are, a little generously. See reached().
static func mouth(out: Dictionary, zone_width: int) -> Rect2:
	if is_door(out.kind): return Rect2(zone_width - HOUSING - 8.5, out.at.y - 48, HOUSING + 8.5, 54)
	if out.kind == Kind.LADDER: return Rect2(out.at.x - REACH, 0, REACH * 2, 52)
	var tall := 24 if out.kind == Kind.DROP else 6
	return Rect2(out.at - Vector2(REACH, tall), Vector2(REACH * 2, tall * 2))

func update_gate(feet: Vector2, sealed: bool) -> void:
	if arrival > 0:
		arrival -= 1
		queue_redraw()
	elif closing > 0:
		closing -= 1
		queue_redraw()
	if outgoing < 0: return
	if locked != sealed:
		locked = sealed
		queue_redraw()
	near_exit = absf(feet.x - goal.x) <= 60 and absf(feet.y - goal.y) <= 52
	# A jump does not count as going away, nor does a double one, 103 px high.
	armed = armed or not mouth(way, width).grow_side(SIDE_TOP, 112).has_point(feet)

func reached(player: FeelPlayer) -> bool:
	if outgoing < 0 or locked or not armed or player.death_ticks: return false
	var feet := player.position + Vector2(0,15)
	if is_door(outgoing):
		# Touching the shut door, on the floor or in the air within the 64 px
		# opening. The body is 15 px wide. Never detach a ladder.
		return player.ladder == null and player.hurt_ticks == 0 \
				and player.position.x >= touch_x() \
				and feet.y >= goal.y-48 and feet.y < goal.y+6
	if outgoing == Kind.LADDER:
		return player.ladder != null and absf(feet.x - goal.x) < REACH and feet.y < 52
	if outgoing == Kind.DROP and player.ladder != null:
		return absf(feet.x - goal.x) < REACH and absf(feet.y - goal.y) < 24
	return player.is_on_floor() and absf(feet.x-goal.x) < REACH and absf(feet.y-goal.y) < 6

func _draw() -> void:
	if incoming >= 0:
		match incoming:
			Kind.DROP: _hatch(Vector2(spawn.x,20), 1, index+1)
			Kind.LADDER: _hatch(spawn, -1, index+1)
			Kind.SHUTTER, Kind.LOCK, Kind.BOSS: _seam_door(true)
			_: _hall(spawn, side, incoming, index+1, true)
	if outgoing < 0: return
	var number := FLAG if last else int(way.to)+1
	match outgoing:
		Kind.LADDER: _hatch(Vector2(goal.x,20), -1, number, RED if locked else LIGHT)
		Kind.DROP: _hatch(goal, 1, number, RED if locked else LIGHT)
		Kind.SHUTTER, Kind.LOCK, Kind.BOSS: if show_exit: _seam_door(false)
		_: _hall(goal, -1 if outgoing == Kind.BEND else 1, outgoing, number, false)

# The door is the original object: its pivot sits on the seam at the floor
# line, so the two halves fill the 32 px wall column of both maps.
func _seam_door(entry: bool) -> void:
	var track := 0
	var tick := 0
	if entry and entry_open:
		track = 1
	elif entry and closing > 0:
		track = Door.CLOSE
		tick = art.tracks[Door.CLOSE].size()-closing
	elif not entry and opening > 0:
		track = Door.OPEN
		tick = opening-1
	var seam := entry_seam() if entry else exit_seam()
	var pivot := Vector2i(seam)
	var pose := art.pose(track,tick)
	draw_texture(pose, Vector2(pivot - Door.PIVOT))
	drawn[entry] = {"frame": art.tracks[track][clampi(tick,0,art.tracks[track].size()-1)],
			"pivot": pivot, "seam": Vector2i(seam), "texture": pose}
	if not entry and locked:
		var x := int(seam.x) - 10
		var y := int(seam.y) - 64
		_box(x-6,y-31,13,16,DARK)
		_box(x-4,y-24,9,7,RED)
		draw_rect(Rect2(x-3,y-29,7,7),RED,false,2)
		_box(x,y-22,1,3,DARK)

func _box(x: int, y: int, w: int, h: int, color: Color) -> void:
	draw_rect(Rect2(x,y,w,h), color)

func _sign(x: int, y: int, number: int, color: Color) -> void:
	_box(x-8,y-2,16,9,DARK)
	if number == FLAG:
		_box(x-3,y-1,1,7,color)
		for i in 5: _box(x-2,y-1+i,5-2*absi(i-2),1,color)
		return
	for digit in [number / 10 % 10, number % 10]:
		for i in 15:
			if DIGITS[digit] & (1 << (14-i)):
				_box(x-4+i%3, y+i/3, 1, 1, color)
		x += 5

# Continue the conduit outside the new room while the camera passes the jamb.
# Its rails are anchored to world coordinates, including the last pan frame.
func _approach(left: int, top: int, floor_y: int, color: Color) -> void:
	_box(left, -80, -left, floor_y+240, DARK)
	for x in range(left, 0, 48):
		_box(x+1,top-54,37,50,DEEP)
		_box(x+4,top-42,30,9,RAIL)
		_box(x+6,top-40,26,5,DARK)
		_box(x+6,top-21,25,6,DARK)
		_box(x+9,top-20,19,2,color)
		_box(x+1,floor_y+8,37,46,DEEP)
		for dy in [13,19,25]:
			_box(x+5,floor_y+dy,27,3,RAIL)
	for dy in [-64,-57,-11]:
		_box(left,top+dy,-left,5,RAIL)
		_box(left,top+dy,-left,1,STEEL)
	_box(left,floor_y,-left,7,RAIL)
	_box(left,floor_y+1,-left,1,STEEL)

func _hall(feet: Vector2, toward: int, kind: int, number: int, entry: bool) -> void:
	var heavy := is_door(kind)
	var blocked := locked and not entry
	var color := RED if blocked or kind == Kind.BOSS else AMBER if heavy else LIGHT
	var height := 64 if heavy else 38
	var x := int(feet.x)
	var y := int(feet.y)
	var center := x + (toward * 16 if entry else 0)
	# The short corridor extends behind the camera while it catches up on entry.
	# Its room-side edge stops at the jamb, as at the exit.
	var left := (-192 if camera_shift() != 0 and entry else _hall_end(x, -1)) if toward < 0 else room_edge(center, toward)
	var right := room_edge(center, toward) if toward < 0 else _hall_end(x, 1)
	var span := right-left
	var top := y-height
	if left < 0:
		_approach(left, top, y, color)
	_box(left,top,span,height,DEEP)
	_box(left,top,span,6,DARK)
	_box(left,top+9,span,2,RAIL)
	_box(left,y-8,span,8,DARK)
	for i in range(left+3,right-5,16):
		_box(i,top+6,4,height-8,RAIL)
		_box(i+1,top+6,1,height-9,STEEL)
		_box(i,y-6,4,2,color)
	_box(left,y-2,span,2,STEEL)
	_box(left,y-2,span,1,EDGE)
	var post := center - toward*13
	_box(post-3,top-2,7,height+2,DARK)
	_box(post-2,top,5,height,STEEL)
	_box(post-1,top+1,3,height-3,RAIL)
	_box(post-1,top+9,2,8,color)
	_box(post-1,y-8,2,4,color)
	_box(center-16,top-4,33,9,DARK)
	_box(center-15,top-3,31,2,EDGE)
	_box(center-15,top-1,31,4,RAIL)
	for dx in [-13,9]:
		_box(center+dx,top,5,2,color)
	_sign(center,top-1,number,color)
	if blocked:
		_box(x-4,y-24,9,7,RED)
		draw_rect(Rect2(x-3,y-29,7,7),RED,false,2)
		_box(x,y-22,1,3,DARK)
	elif not heavy and (not entry or arrival):
		var dir := -toward if entry else toward
		for i in 2:
			for dy in range(-3,4):
				_box(x + dir*(4+i*6-absi(dy)),y-19+dy,2,1,color)

# Halls in the middle of a zone, which only levels have, end after a while.
func _hall_end(x: int, toward: int) -> int:
	var edge := 0 if toward < 0 else width
	return edge if absi(edge - x) <= HALL else x + toward * HALL

# The corridor box ends on the room side inside the jamb at both ends.
static func room_edge(center: int, toward: int) -> int:
	return center - toward*15

func _hatch(at: Vector2, direction: int, number: int, color := LIGHT) -> void:
	var x := int(at.x)
	var y := int(at.y)
	_box(x-18,y-4,36,4,DARK)
	_box(x-18,y-4,36,1,STEEL)
	var housing := y if y == 20 else y-22
	for dx in [-18,14]:
		_box(x+dx,housing,4,19,RAIL)
		_box(x+dx+1,housing+2,1,15,EDGE)
	for dx in [-18,12]:
		_box(x+dx,y-3,6,2,color)
	var base := y+8 if y == 20 else y-14
	for i in 2:
		for dx in range(-4,5):
			_box(x+dx,base+direction*(i*5-absi(dx)),1,2,color)
	_sign(x-25,base-2,number,color)
