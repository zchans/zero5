extends RefCounted

# The 15 zones of the repair factory. Field meanings: stage_zone.gd.
const Zone := preload("res://scripts/runtime/stage_zone.gd")
const Backdrop := preload("res://scripts/runtime/factory_backdrop.gd")
const CLIMB := ["跳起按 {up} 抓梯", "按 {up} 抓梯", "跳起按上抓梯"]
const FALL := ["{down}＋{jump} 穿过传送带", "{down}＋{jump} 下穿", "下＋跳 下穿"]
const LADDER_MOUTH := ["梯口按 {down}"]

# `screens` is a block of the original terrain chunk map, except that the
# pressure room stacks 49 above 50 where the original has 50 on top. Zero marks a
# null, filler or pit chunk, never a warp destination.
# Evidence: FACTORY_CONNECTIONS.md, tests/factory_connection_test.gd.
const SPECS := [
	{
		"id": "factory-01", "name": "装卸廊",
		"screens": [[0,8,9],[0,7,6],[3,4,5]],
		"spawn": Vector2(32,448), "exit": Vector2(692,144), "exit_kind": Zone.Exit.HALL,
		"guards": [Vector2(160,448), Vector2(384,448)],
		# The upper floors have no left screen.
		"floors": [240, 240, 0],
		"hints": [
			{"text": CLIMB, "floor": 2, "x": Vector2(610,750)},
			{"text": CLIMB, "floor": 1, "x": Vector2(210,350)},
			{"text": ["向左越过台阶"], "floor": 1},
		],
	}, {
		"id": "factory-02", "name": "冲压段",
		"screens": [[0,0,13],[10,11,12]],
		"spawn": Vector2(48,224), "exit": Vector2(688,80), "exit_kind": Zone.Exit.HALL,
		"pads": [[304,256,56], [526,112,52]],
		"hints": [
			{"text": ["从左侧跳上平台"], "y": Vector2(-INF,145)},
			{"text": CLIMB, "x": Vector2(570,INF)},
		],
	}, {
		"id": "factory-03", "name": "回流管道",
		"screens": [[14,16,18],[15,17,19]],
		"spawn": Vector2(48,112), "exit": Vector2(694,96), "exit_kind": Zone.Exit.HALL,
		"pads": [[334,192,60]],
		"guards": [Vector2(560,160)],
	}, {
		"id": "factory-04", "name": "冷却槽",
		"screens": [[20,21,22,23,24],[0,0,0,0,25]],
		"spawn": Vector2(32,96), "exit": Vector2(1150,304), "exit_kind": Zone.Exit.SHUTTER,
		"pads": [[176,96,64], [368,96,64], [560,96,64]],
		"guards": [Vector2(830,96)],
		"hints": [{"text": LADDER_MOUTH}],
	}, {
		"id": "factory-05", "name": "隔离闸",
		"screens": [[26]],
		"spawn": Vector2(40,144), "exit": Vector2(202,144), "exit_kind": Zone.Exit.SHUTTER,
	}, {
		"id": "factory-06", "name": "封锁室",
		"screens": [[27]],
		"spawn": Vector2(40,144), "exit": Vector2(202,144), "exit_kind": Zone.Exit.LOCK,
		"guards": [Vector2(184,144)],
	}, {
		"id": "factory-07", "name": "维修闸",
		"screens": [[28]],
		"spawn": Vector2(40,144), "exit": Vector2(202,144), "exit_kind": Zone.Exit.SHUTTER,
	}, {
		"id": "factory-08", "name": "垂直装配线",
		"screens": [[33],[32],[31],[30],[29]],
		"spawn": Vector2(40,784), "exit": Vector2(212,96), "exit_kind": Zone.Exit.HALL,
		"ladders": [[152,256,304]],
		"loop": Backdrop.Kind.WHEELS,
		"hints": [{"text": CLIMB}],
	}, {
		"id": "factory-09", "name": "传送带",
		"screens": [[34,35,36,37,38]],
		"spawn": Vector2(54,128), "exit": Vector2(1160,128), "exit_kind": Zone.Exit.DROP,
		"pads": [[180,128,24], [388,112,24], [712,128,112], [832,128,32], [1038,128,28]],
		"guards": [Vector2(950,128)],
		"hints": [{"text": ["跳过尖刺"]}],
	}, {
		"id": "factory-10", "name": "回收井",
		"screens": [[39],[40],[41],[42]],
		"spawn": Vector2(190,144), "exit": Vector2(42,592), "exit_kind": Zone.Exit.BEND,
		"pads": [[141,592,166]],
		"hints": [{"text": ["向左进通道"], "y": Vector2(528,INF)}, {"text": FALL}],
	}, {
		"id": "factory-11", "name": "运载台",
		"screens": [[43,44,45],[0,0,46],[0,0,47]],
		"spawn": Vector2(42,112), "exit": Vector2(688,432), "exit_kind": Zone.Exit.HALL,
		"pads": [[204,112,56], [272,112,48], [348,112,72], [560,432,128]],
		"guards": [Vector2(548,112)],
		"hints": [{"text": LADDER_MOUTH}],
	}, {
		"id": "factory-12", "name": "检修口",
		"screens": [[48]],
		"spawn": Vector2(36,112), "exit": Vector2(202,0), "exit_kind": Zone.Exit.LADDER,
		"pads": [[116,112,56], [192,112,64]],
		"hints": [{"text": CLIMB}],
	}, {
		"id": "factory-13", "name": "泄压室",
		"screens": [[49],[50]],
		"spawn": Vector2(46,112), "exit": Vector2(202,304), "exit_kind": Zone.Exit.SHUTTER,
		"pads": [[48,304,64]],
		"guards": [Vector2(174,304)],
		"warp": [Vector2(204,160), Vector2(40,304)],
		"loop": Backdrop.Kind.VENT,
		"hints": [{"text": ["右侧传送至下层"], "y": Vector2(-INF,160)}],
	}, {
		"id": "factory-14", "name": "主控闸",
		"screens": [[51]],
		"spawn": Vector2(42,144), "exit": Vector2(202,144), "exit_kind": Zone.Exit.BOSS,
	}, {
		"id": "factory-15", "name": "主控室",
		"screens": [[52,53]],
		"spawn": Vector2(38,144),
		"boss": {"at": Vector2(216,141)}, "view_right": 336,
		"hints": [{"text": ["地狱蝙蝠"]}],
	},
]

# The same data in the layout of the former constants, read-only. Only for tests
# that still index them; new code reads the zones.
static func old_zones() -> Array:
	return _view(func(spec): return [spec.name, spec.screens, spec.spawn, spec.get("exit", Vector2.ZERO)])

static func old_links() -> Array:
	return _view(func(spec): return spec.get("exit_kind")).slice(0, -1)

static func old_parts(field: String) -> Dictionary:
	var out := {}
	for i in SPECS.size():
		if SPECS[i].has(field): out[i] = SPECS[i][field]
	out.make_read_only()
	return out

static func _view(pick: Callable) -> Array:
	var out := SPECS.map(pick)
	for item in out: if item is Array: item.make_read_only()
	out.make_read_only()
	return out
