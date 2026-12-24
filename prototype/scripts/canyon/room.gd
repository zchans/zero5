extends Node2D

# The still part of one room: ground, pads, spikes, rails, scenery and the two doorways.
# Who moves in it is up to scrap_canyon.gd.
const Rooms := preload("res://scripts/canyon/rooms.gd")
const MAP := "res://assets/stages/ferric/map/"
const TILES := preload("res://assets/stages/ferric/map/tiles.png")
const DECOR := preload("res://assets/stages/ferric/map/decor.png")
const HAZARD := preload("res://assets/stages/ferric/map/hazard.png")
const RAIL := preload("res://assets/stages/ferric/map/magnet-rail.png")
const DOOR := preload("res://assets/stages/ferric/map/door.png")
const LOCK := preload("res://assets/stages/ferric/map/magnet-lock.png")
const ARENA := preload("res://assets/stages/ferric/boss/arena.png")
const CELL := 16
const OPENING := 20  # ticks a door takes

class Door extends StaticBody2D:
	var shape := CollisionShape2D.new()
	var kind := "hall"  # hall, lock or boss
	var open := 0
	var wanted := false

	func _physics_process(_delta: float) -> void:
		var next := clampi(open + (1 if wanted else -1), 0, OPENING)
		if next == open: return
		if open == 0: get_node("/root/SoundService").play("relay")
		open = next
		shape.disabled = open > OPENING / 2
		queue_redraw()

	func _draw() -> void:
		var steps := 6 if kind == "lock" else 4
		var cell := roundi(open / float(OPENING) * (steps - 1))
		var sheet: Texture2D = LOCK if kind == "lock" else DOOR
		draw_texture_rect_region(sheet, Rect2(-8, -48, 16, 48), Rect2(cell * 16, 48 if kind == "boss" else 0, 16, 48))

var data: Dictionary
var size := Vector2.ZERO
var way_in: Door
var way_out: Door
var floor_in := 0.0
var _cells := {}

static func build(room: Dictionary, at: Vector2) -> Node2D:
	var node := new()
	node.data = room
	node.size = Vector2(room.size) * CELL
	node.position = at
	node.floor_in = Rooms.floor_in(room)
	return node

func _ready() -> void:
	z_index = -5
	process_mode = PROCESS_MODE_PAUSABLE
	_cells = Rooms.grid(data)
	for r in Rooms.blocks(data): _solid(Rect2(r.position * CELL, r.size * CELL))
	for p: Array in data.pads: _solid(Rect2(p[0] * CELL, p[1] * CELL, p[2] * CELL, 6), true)
	if data.has("floor_px"):
		# The arena of the boss study: 208 px between its walls, the floor at 136.
		_solid(Rect2(0, 136, 240, 24))
		_solid(Rect2(0, -40, 16, 136 - 48 + 40))
		_solid(Rect2(224, -40, 16, 200))
	_solid(Rect2(0, -40, size.x, 24))
	for s: Array in data.spikes:
		var area := Area2D.new()
		area.collision_layer = 16
		area.collision_mask = 0
		area.set_meta("contact", 3)
		var shape := CollisionShape2D.new()
		shape.shape = RectangleShape2D.new()
		(shape.shape as RectangleShape2D).size = Vector2(s[2] * CELL - 6, 8)
		area.position = Vector2(s[0] + s[2] / 2.0, s[1] + 1) * CELL - Vector2(0, 4)
		area.add_child(shape)
		# The hurtbox asks the parent of what it touches.
		add_child(area)
	way_in = _door(Vector2(8, floor_in), "hall")
	if data.has("way_out"):
		way_out = _door(Vector2(size.x - 8, data.way_out * CELL), "lock" if data.has("lock") else "hall")

func can_touch() -> bool:
	return true

func _door(at: Vector2, kind: String) -> Door:
	var door := Door.new()
	door.position = at
	door.kind = kind
	door.collision_layer = 1
	door.collision_mask = 0
	door.shape.shape = RectangleShape2D.new()
	(door.shape.shape as RectangleShape2D).size = Vector2(16, 48)
	door.shape.position = Vector2(0, -24)
	door.add_child(door.shape)
	add_child(door)
	return door

func _solid(rect: Rect2, one_way := false) -> void:
	var body := StaticBody2D.new()
	body.position = rect.get_center()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	(shape.shape as RectangleShape2D).size = rect.size
	shape.one_way_collision = one_way
	body.add_child(shape)
	if one_way: body.add_to_group("one_way_platform")
	add_child(body)

func _full(x: int, y: int) -> bool:
	var w: int = data.size.x
	return x < 0 or y < 0 or x >= w or y >= data.size.y or _cells.has(Vector2i(x, y))

# Which of the 24 ground tiles a solid cell shows, from the cells around it.
func tile(x: int, y: int) -> int:
	var up := not _full(x, y - 1)
	var down := not _full(x, y + 1)
	var left := not _full(x - 1, y)
	var right := not _full(x + 1, y)
	var mix := posmod(x * 7 + y * 13 + x * y, 11)
	if left and right: return 18 if up else 20 if down else 19
	if up: return 0 if left else 3 if right else 1 + mix % 2
	if down: return 8 if left else 11 if right else 9 + mix % 2
	if left: return 4
	if right: return 5
	if not _full(x - 1, y - 1): return 12
	if not _full(x + 1, y - 1): return 13
	if not _full(x - 1, y + 1): return 14
	if not _full(x + 1, y + 1): return 15
	return 17 if posmod(x * 5 + y * 11 + x * x, 37) == 5 else 16 if mix in [2, 8] else 6 + mix % 2

func _stamp(sheet: Texture2D, index: int, columns: int, cell: Vector2, at: Vector2) -> void:
	draw_texture_rect_region(sheet, Rect2(at, cell), Rect2(Vector2(index % columns, index / columns) * cell, cell))

func _draw() -> void:
	if data.has("floor_px"):
		draw_texture(ARENA, Vector2.ZERO)
		return
	for p: Array in data.get("props", []):
		if p[0] == "decor": _stamp(DECOR, p[1], 4, Vector2(48, 48), Vector2(p[2] - 24, p[3] - 48))
	for track: Array in data.get("rails", []): _track(track[0], track[1])
	for m: Vector2 in data.get("magnets", []): draw_rect(Rect2(m.x - 1, 0, 2, 2), Color("2a2438"))
	for p: Array in data.get("props", []):
		if p[0] == "tiles": _stamp(TILES, p[1], 8, Vector2(16, 16), Vector2(p[2] - 8, p[3] - 16))
	for c: Vector2i in _cells: _stamp(TILES, tile(c.x, c.y), 8, Vector2(16, 16), Vector2(c) * CELL)
	for p: Array in data.pads:
		for i in p[2]: _stamp(TILES, 21 if i == 0 else 23 if i == p[2] - 1 else 22, 8, Vector2(16, 16), Vector2(p[0] + i, p[1]) * CELL)
	for s: Array in data.spikes:
		for i in s[2]: _stamp(HAZARD, 0, 2, Vector2(16, 16), Vector2(s[0] + i, s[1]) * CELL)

func _track(red: Vector2, blue: Vector2) -> void:
	var flat := red.y == blue.y
	var step := (blue - red).sign() * 16
	var at := red + step
	while (at - red).length() < (blue - red).length() - 8:
		_stamp(RAIL, 0 if flat else 1, 4, Vector2(16, 16), at - Vector2(8, 8))
		at += step
	_stamp(RAIL, 2, 4, Vector2(16, 16), red - Vector2(8, 8))
	_stamp(RAIL, 3, 4, Vector2(16, 16), blue - Vector2(8, 8))
