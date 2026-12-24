extends RefCounted

# 废料峡谷 room by room, from left to right. Sizes and places are in 16 px cells unless
# noted; `way_in` and `way_out` are the rows of the floor in front of the two doorways.
# The next room is hung so that the floors of a doorway meet.
#
# solid   [x, y, w, h]                pads    [x, y, w], one-way, 6 px thick
# spikes  [x, y, w], one row, stand on what is below them
# rails   red and blue centre of a 48 x 12 magnet platform, in px
# relays  [x, floor] of a polarity switch in px. `hung` ones have no floor under them
# foes    [kind, x, floor, patrol] in px   things  [kind, x, floor] in px
# props   [sheet, cell, x, floor] in px, only for the eye
const CELL := 16
const RED := 1
const BLUE := -1

const LIST := [
	{
		"name": "夕照堆场", "size": Vector2i(50, 10), "way_in": 7, "way_out": 7, "pole": BLUE,
		"hint": "前往废料峡谷深处   →",
		"solid": [[0, 7, 25, 3], [13, 6, 3, 1], [16, 5, 3, 2], [25, 9, 4, 1], [29, 7, 21, 3], [37, 5, 5, 2]],
		"pads": [[30, 4, 3]], "spikes": [[25, 8, 4]],
		"foes": [["hauler", 170, 112, 14], ["drone", 496, 88, 26], ["hauler", 560, 112, 12], ["turret", 736, 112, 0]],
		"things": [["health", 504, 64]],
		"props": [["decor", 0, 90, 112], ["decor", 2, 330, 112], ["decor", 3, 376, 112], ["decor", 0, 700, 112], ["decor", 1, 560, 48],
			["tiles", 24, 24, 112], ["tiles", 28, 136, 112], ["tiles", 25, 488, 112], ["tiles", 29, 632, 80], ["tiles", 26, 760, 112]],
	},
	{
		"name": "单轨吊台", "size": Vector2i(30, 13), "way_in": 7, "way_out": 7, "pole": BLUE,
		"hint": "用{shot}击中开关，把吊台吸过来", "hint_after": "站上吊台，再击中开关",
		"solid": [[0, 7, 7, 6], [7, 11, 13, 2], [19, 7, 1, 2], [20, 7, 10, 6]],
		"pads": [[10, 9, 3]], "spikes": [],
		"rails": [[Vector2(138, 118), Vector2(278, 118)]],
		"relays": [Vector2(56, 112), Vector2(352, 112)],
		"props": [["decor", 0, 250, 176], ["decor", 2, 180, 176], ["decor", 3, 430, 112], ["tiles", 27, 400, 112], ["tiles", 31, 24, 112]],
	},
	{
		"name": "交错轨道", "size": Vector2i(44, 13), "way_in": 7, "way_out": 7, "pole": RED,
		"hint": "两块吊台极性相反，靠拢时换台",
		"solid": [[0, 7, 6, 6], [6, 11, 19, 2], [24, 7, 1, 2], [25, 7, 19, 6]],
		"pads": [[9, 9, 3]], "spikes": [[13, 10, 3], [18, 10, 4]],
		"rails": [[Vector2(122, 118), Vector2(216, 118)], [Vector2(358, 118), Vector2(296, 118)]],
		"relays": [Vector2(448, 112)],
		"magnets": [Vector2(560, 84)],
		"foes": [["hauler", 540, 112, 16], ["turret", 672, 112, 0]],
		"things": [["health", 616, 112]],
		"props": [["decor", 1, 560, 48], ["decor", 2, 640, 112], ["decor", 0, 380, 176], ["tiles", 30, 480, 112], ["tiles", 24, 24, 112]],
	},
	{
		"name": "救援车站", "size": Vector2i(30, 10), "way_in": 7, "way_out": 7, "pole": BLUE, "lock": "bypass",
		"hint": "接通安全旁路，放开被困的工人", "hint_after": "救援轨道已放行   →",
		"solid": [[0, 7, 30, 3]], "pads": [], "spikes": [],
		"things": [["checkpoint", 72, 112], ["worker", 150, 112], ["worker", 190, 112], ["cart", 360, 112], ["bypass", 262, 112]],
		"props": [["decor", 3, 112, 112], ["decor", 1, 170, 48], ["decor", 0, 420, 112], ["tiles", 28, 230, 112], ["tiles", 31, 300, 112]],
	},
	{
		"name": "拉升竖井", "size": Vector2i(15, 34), "way_in": 31, "way_out": 5, "pole": RED,
		"hint": "连续切换磁极，逐台上升",
		"solid": [[0, 31, 15, 3], [13, 30, 1, 1], [13, 21, 1, 1], [13, 12, 1, 1], [11, 5, 3, 2], [1, 24, 2, 1], [1, 14, 2, 1]],
		"pads": [], "spikes": [],
		"rails": [[Vector2(104, 486), Vector2(104, 358)], [Vector2(168, 214), Vector2(168, 342)], [Vector2(104, 198), Vector2(104, 86)]],
		"relays": [Vector2(216, 480), Vector2(216, 336), Vector2(216, 192)],
		"foes": [["drone", 70, 290, 28], ["drone", 170, 140, 30]],
		"things": [["health", 32, 224]],
		"props": [["tiles", 29, 32, 384], ["tiles", 27, 40, 496]],
	},
	{
		"name": "拆解间", "size": Vector2i(15, 10), "way_in": 7, "way_out": 7, "pole": BLUE, "lock": "clear", "boss": "behemoth",
		"hint": "切换磁极，拆下它的装甲",
		"solid": [[0, 7, 15, 3]], "pads": [], "spikes": [],
		"relays": [Vector2(26, 72), Vector2(214, 72)], "hung": true,
		"props": [["decor", 1, 120, 48]],
	},
	{
		"name": "长坑", "size": Vector2i(54, 13), "way_in": 7, "way_out": 7, "pole": RED,
		"hint": "连换两次磁极，越过长坑",
		"solid": [[0, 7, 6, 6], [6, 11, 38, 2], [43, 7, 1, 2], [44, 7, 10, 6]],
		"pads": [[9, 9, 3], [39, 9, 3]], "spikes": [[13, 10, 5], [21, 10, 5], [29, 10, 5]],
		"rails": [[Vector2(122, 118), Vector2(248, 118)], [Vector2(456, 118), Vector2(328, 118)], [Vector2(536, 118), Vector2(662, 118)]],
		"relays": [Vector2(290, 104), Vector2(498, 104), Vector2(752, 112)], "hung": true,
		"foes": [["drone", 400, 72, 40], ["drone", 602, 72, 34]],
		"things": [["checkpoint", 48, 112], ["health", 800, 112]],
		"props": [["decor", 0, 300, 176], ["decor", 2, 440, 176], ["decor", 3, 790, 112], ["decor", 0, 610, 176], ["tiles", 26, 24, 112]],
	},
	{
		"name": "车间闸口", "size": Vector2i(20, 16), "way_in": 13, "way_out": 7, "pole": RED,
		"hint": "蹬墙登上闸口", "hint_after": "前方是车间核心   →",
		"solid": [[0, 13, 12, 3], [8, 0, 2, 10], [12, 7, 8, 9]], "pads": [], "spikes": [],
		"things": [["health", 48, 208], ["checkpoint", 240, 112]],
		"props": [["decor", 0, 90, 208], ["decor", 3, 285, 112], ["tiles", 30, 24, 208]],
	},
	{
		"name": "身体铸造车间", "size": Vector2i(15, 10), "floor_px": 136, "pole": RED, "boss": "gharial",
		"hint": "", "solid": [], "pads": [], "spikes": [],
	},
]

static func floor_in(room: Dictionary) -> int:
	return room.floor_px if room.has("floor_px") else room.way_in * CELL

# Where each room hangs in the level, in px.
static func places() -> Array[Rect2]:
	var out: Array[Rect2] = []
	var at := Vector2.ZERO
	for room: Dictionary in LIST:
		if not out.is_empty():
			var last: Dictionary = LIST[out.size() - 1]
			at.x = out[-1].end.x
			at.y = out[-1].position.y + last.way_out * CELL - floor_in(room)
		out.append(Rect2(at, Vector2(room.size) * CELL))
	return out

# Every solid block of a room in cells, the two gate walls included.
static func blocks(room: Dictionary) -> Array[Rect2i]:
	var out: Array[Rect2i] = []
	for r: Array in room.solid: out.append(Rect2i(r[0], r[1], r[2], r[3]))
	if room.has("floor_px"): return out
	var w: int = room.size.x
	var h: int = room.size.y
	for gate: Array in [[0, room.way_in], [w - 1, room.way_out]]:
		out.append(Rect2i(gate[0], 0, 1, gate[1] - 3))
		out.append(Rect2i(gate[0], gate[1], 1, h - gate[1]))
	return out

static func grid(room: Dictionary) -> Dictionary:
	var out := {}
	for r in blocks(room):
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x): out[Vector2i(x, y)] = true
	return out
