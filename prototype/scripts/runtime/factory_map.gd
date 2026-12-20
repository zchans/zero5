extends RefCounted

const Belt := preload("res://scripts/runtime/factory_belt.gd")
const Bank := preload("res://scripts/runtime/factory_bank.gd")
const BossFrames := preload("res://scripts/runtime/hellbat_frames.gd")
const Guard := preload("res://scripts/factory_guard.gd")
const SOURCES := Bank.SOURCES + preload("res://scripts/runtime/factory_door_frames.gd").SOURCES + Guard.SOURCES
const CAP_SIDE := 0x8001
const CAP := 0x800e
const RUNG := 0x800f
const PIT := 0x401
const SPIKE := 17
const WEST := 0x2001
const EAST := 0x4001

# Each matrix is a block of the original terrain chunk map, except that the
# pressure room stacks 49 above 50 where the original has 50 on top. Rows run
# top to bottom. Zero marks a null, filler or pit chunk, never a warp
# destination. Evidence: FACTORY_CONNECTIONS.md, tests/factory_connection_test.gd.
const ZONES := [
	["装卸廊", [[0,8,9],[0,7,6],[3,4,5]], Vector2(32,448), Vector2(692,144)],
	["冲压段", [[0,0,13],[10,11,12]], Vector2(48,224), Vector2(688,80)],
	["回流管道", [[14,16,18],[15,17,19]], Vector2(48,112), Vector2(694,96)],
	["冷却槽", [[20,21,22,23,24],[0,0,0,0,25]], Vector2(32,96), Vector2(1150,304)],
	["隔离闸", [[26]], Vector2(40,144), Vector2(202,144)],
	["封锁室", [[27]], Vector2(40,144), Vector2(202,144)],
	["维修闸", [[28]], Vector2(40,144), Vector2(202,144)],
	["垂直装配线", [[33],[32],[31],[30],[29]], Vector2(40,784), Vector2(212,96)],
	["传送带", [[34,35,36,37,38]], Vector2(54,128), Vector2(1160,128)],
	["回收井", [[39],[40],[41],[42]], Vector2(190,144), Vector2(42,592)],
	["运载台", [[43,44,45],[0,0,46],[0,0,47]], Vector2(42,112), Vector2(688,432)],
	["检修口", [[48]], Vector2(36,112), Vector2(202,0)],
	["泄压室", [[49],[50]], Vector2(46,112), Vector2(202,304)],
	["主控闸", [[51]], Vector2(42,144), Vector2(202,144)],
	["主控室", [[52,53]], Vector2(38,144), Vector2.ZERO],
]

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

func decode(zone := 0) -> bool:
	if data.screens.is_empty() and not data.read(): return false
	var rows: Array = ZONES[zone][1]
	size = Vector2i(rows[0].size()*240,rows.size()*160)
	image = Image.create(size.x,size.y,false,Image.FORMAT_RGBA8)
	image.fill(Color.TRANSPARENT)
	grid.clear()
	belts.clear()
	hazards.clear()
	for y in rows.size():
		for x in rows[y].size():
			var room: int = rows[y][x]
			if room == 0: continue
			var bank := 4 if room >= 51 else 3 if room in [26,27,28,30] else 1
			if not data.stamp(room,bank,Vector2i(x*15,y*10),image,grid):
				push_error("Unknown factory block in room %d" % room)
				return false
	return true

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
