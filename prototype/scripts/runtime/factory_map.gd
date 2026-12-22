extends RefCounted

const Belt := preload("res://scripts/runtime/factory_belt.gd")
const Bank := preload("res://scripts/runtime/factory_bank.gd")
const BossFrames := preload("res://scripts/runtime/hellbat_frames.gd")
const Guard := preload("res://scripts/factory_guard.gd")
const Zone := preload("res://scripts/runtime/stage_zone.gd")
const Factory := preload("res://scripts/runtime/factory_zones.gd")
const Look := preload("res://scripts/runtime/factory_skin.gd")
const SOURCES := Bank.SOURCES + preload("res://scripts/runtime/factory_door_frames.gd").SOURCES + Guard.SOURCES
const CAP_SIDE := 0x8001
const CAP := 0x800e
const RUNG := 0x800f
const PIT := 0x401
const SPIKE := 17
const WEST := 0x2001
const EAST := 0x4001
# Colours of terrain that has no original tiles, by attribute.
const PLAIN := {1: Color("4d5f78"), CAP_SIDE: Color("8fa6c4"), CAP: Color("8fa6c4"), RUNG: Color("6b7f9c"), WEST: Color("a494b4"),
	EAST: Color("a494b4"), PIT: Color("0b1019"), SPIKE: Color("ff775c")}

# Former layout of the zone data, for tests that still index it.
static var ZONES := Factory.old_zones()

var data := Bank.new()
var grid := {}
var image: Image
var size: Vector2i
var belts: Array[Belt] = []
var hazards: Array[Rect2] = []

static func available() -> bool:
	for path in SOURCES + BossFrames.sources():
		if not FileAccess.file_exists(path): return false
	return true

func decode(zone: Zone) -> bool:
	size = zone.size
	image = Image.create(size.x,size.y,false,Image.FORMAT_RGBA8)
	image.fill(Color.TRANSPARENT)
	grid.clear()
	belts.clear()
	hazards.clear()
	if zone.cells:
		_read(zone.cells)
		if zone.art.is_empty():
			_plain()
			return true
		if data.screens.is_empty() and not data.read(): return false
		return Look.paint(zone.art,grid,size/16,data,image)
	if data.screens.is_empty() and not data.read(): return false
	var rows := zone.screens
	for y in rows.size():
		for x in rows[y].size():
			var room: int = rows[y][x]
			if room == 0: continue
			var bank := Bank.bank_for(room)
			if not data.stamp(room,bank,Vector2i(x*15,y*10),image,grid):
				push_error("Unknown factory block in room %d" % room)
				return false
	return true

func _read(rows: Array) -> void:
	for y in rows.size():
		for x in rows[y].length():
			var at := Vector2i(x,y)
			var attr: int = Zone.CELL_KINDS[rows[y][x]]
			if attr == RUNG and grid.get(at + Vector2i.UP,0) not in [CAP,RUNG]: attr = CAP
			grid[at] = attr

func _plain() -> void:
	for at: Vector2i in grid:
		if grid[at]: image.fill_rect(Rect2i(at*16,Vector2i(16,16)),PLAIN[grid[at]])

func build(stage: Node2D) -> void:
	for y in size.y/16:
		var x := 0
		while x < size.x/16:
			var attr: int = grid.get(Vector2i(x,y),0)
			if attr == CAP:
				var length := 1
				while grid.get(Vector2i(x,y+length)) == RUNG: length += 1
				var ladder := ClimbLadder.new()
				ladder.position = Vector2(x*16+8,y*16)
				ladder.height = length*16
				ladder.visible = false
				stage.add_child(ladder)
			if attr in [1,WEST,EAST,PIT,SPIKE]:
				var first := x
				while grid.get(Vector2i(x,y)) == attr: x += 1
				var rect := Rect2(first*16,y*16,(x-first)*16,16)
				if attr == PIT or attr == SPIKE:
					hazards.append(rect)
				else:
					var floor_body := solid(stage,rect,attr in [WEST,EAST])
					if attr == WEST or attr == EAST:
						floor_body.constant_linear_velocity.x = 36 if attr == EAST else -36
						belts.append(Belt.new(rect, floor_body))
				continue
			if attr == CAP or attr == CAP_SIDE:
				solid(stage,Rect2(x*16,y*16,16,4),true)
			x += 1
	# Downward shafts with no matching lower screen have an explicit boundary.
	solid(stage,Rect2(-16,0,16,size.y))
	solid(stage,Rect2(size.x,0,16,size.y))
	solid(stage,Rect2(0,-16,size.x,16))

static func solid(stage: Node2D, rect: Rect2, one_way := false) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.position = rect.get_center()
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	var col := CollisionShape2D.new()
	col.shape = shape
	col.one_way_collision = one_way
	if one_way: body.add_to_group("one_way_platform")
	body.add_child(col)
	stage.add_child(body)
	return body
