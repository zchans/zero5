extends RefCounted

const Backdrop := preload("res://scripts/runtime/factory_backdrop.gd")

# Read-only definition of one zone. The stage, its map and its passages take
# everything that differs between zones from here, so adding a zone means adding
# data. Lengths are px in the zone's own coordinates. Spawn, exit, guards and
# warp are foot points; pads and ladders give the height of their top.

# How a zone leads into the next one. Both sides of the boundary use this value.
enum Exit { HALL, SHUTTER, LOCK, DROP, BEND, LADDER, BOSS }
const NO_EXIT := -1
const SCREEN := Vector2i(15, 10)
const CELL := 16
# Terrain characters of `cells`, one per 16 px cell. H is a ladder; its top cell
# is also a one-way step.
# Beside a ladder's top cell, = is the narrow one-way ledge of its hatch.
const CELL_KINDS := {".": 0, "#": 0x1, "H": 0x800f, "=": 0x8001, "<": 0x2001, ">": 0x4001, "^": 17, "x": 0x401}
const FOES := {"mettaur": RmzClassicEnemy.Kind.METTAUR, "batring": RmzClassicEnemy.Kind.BATRING}
# Screens of the original stage file that `art` can take tiles from.
const ART_SCREENS := 114
const FIELDS := {
	"id": "",                 # stable name, unique in the route
	"name": "",               # shown in the top bar and on exits
	"screens": [],            # terrain: rows of original screens, 0 where there is none
	"cells": [],              # or own terrain: rows of CELL_KINDS characters
	"art": {},                # look of `cells`, flat colours if empty: factory_skin.gd
	"spawn": Vector2.ZERO,
	"exit": Vector2.ZERO,
	"exit_kind": NO_EXIT,     # NO_EXIT only in the last zone, the only one that can hold a boss
	"pads": [],               # added one-way steps: [centre x, top, width]
	"ladders": [],            # added ladders: [centre x, top, height]
	"guards": [],
	"foes": [],               # other enemies: [name from FOES, foot point; a batring's centre]
	"warp": [],               # floor vent and the place it leads to in the same zone
	"boss": {},               # {"at": its origin}; the stage is clear when it falls
	"view_right": 0,          # right end of the view, 0 for the map's own edge
	"floors": [],             # view stops at whole 160 px floors: left end of each, top first
	"loop": 0,                # factory_backdrop.gd Kind
	# Top bar advice, the first match counts: {"text": wordings, longest first},
	# optionally limited by "x" and "y" (player centre, both ends excluded) and
	# "floor". {up}, {down} and {jump} become the bound keys.
	"hints": [],
}

var id: String:
	get: return _spec.id
var name: String:
	get: return _spec.name
var screens: Array:
	get: return _spec.screens
var cells: Array:
	get: return _spec.cells
var art: Dictionary:
	get: return _spec.art
var spawn: Vector2:
	get: return _spec.spawn
var exit: Vector2:
	get: return _spec.exit
var exit_kind: int:
	get: return _spec.exit_kind
var pads: Array:
	get: return _spec.pads
var ladders: Array:
	get: return _spec.ladders
var guards: Array:
	get: return _spec.guards
var foes: Array:
	get: return _spec.foes
var warp: Array:
	get: return _spec.warp
var boss: Dictionary:
	get: return _spec.boss
var view_right: int:
	get: return _spec.view_right
var floors: Array:
	get: return _spec.floors
var loop: int:
	get: return _spec.loop
var hints: Array:
	get: return _spec.hints
# Size in px.
var size: Vector2i:
	get:
		if cells: return Vector2i(cells[0].length(), cells.size()) * CELL
		return Vector2i(screens[0].size(), screens.size()) * SCREEN * CELL if screens else Vector2i.ZERO
# What is wrong with the definition. Empty when it can be used.
var problems: PackedStringArray:
	get: return _problems

var _spec: Dictionary
var _problems := PackedStringArray()

func _init(spec: Dictionary) -> void:
	_spec = FIELDS.duplicate(true)
	spec = spec.duplicate(true)
	for key in spec:
		if not FIELDS.has(key):
			_problems.append("unknown field %s" % key)
		elif typeof(spec[key]) != typeof(FIELDS[key]):
			_problems.append("%s must be a %s" % [key, type_string(typeof(FIELDS[key]))])
		else:
			_spec[key] = spec[key]
	_freeze(_spec)
	if _problems.is_empty(): _check()

func _check() -> void:
	if not id: _problems.append("no id")
	if screens.is_empty() == cells.is_empty():
		_problems.append("needs either screens or cells")
		return
	var rows := screens if screens else cells
	for row in rows:
		if typeof(row) != (TYPE_ARRAY if screens else TYPE_STRING):
			_problems.append("terrain row %s" % [row])
			return
		if len(row) != len(rows[0]): _problems.append("terrain rows differ in length")
	for row: Array in screens:
		if not row.all(func(screen): return screen is int): _problems.append("screen numbers %s" % [row])
	for row: String in cells:
		for c in row:
			if not CELL_KINDS.has(c): _problems.append("terrain character %s" % c)
	if _problems: return
	if size.x < SCREEN.x * CELL or size.y < SCREEN.y * CELL: _problems.append("smaller than one screen")
	var area := Rect2(Vector2.ZERO, size).grow(1)
	var points := guards + warp + [spawn]
	if exit_kind != NO_EXIT: points.append(exit)
	if boss: points.append(boss.get("at") if boss.size() == 1 else boss)
	for point in points:
		if not point is Vector2 or not area.has_point(point): _problems.append("point %s outside the zone" % [point])
	for part in pads + ladders:
		if not part is Array or part.size() != 3 or not part.all(_is_number) or part[2] <= 0 or not area.has_point(Vector2(part[0], part[1])):
			_problems.append("part %s" % [part])
	for foe in foes:
		if not foe is Array or foe.size() != 2 or not FOES.has(foe[0]) or not foe[1] is Vector2 or not area.has_point(foe[1]):
			_problems.append("foe %s" % [foe])
	if art and screens: _problems.append("art is for cells only")
	for layer in art:
		if not layer in ["back", "front"] or not art[layer] is Array or not art[layer].all(_is_piece):
			_problems.append("art %s" % [layer])
	if exit_kind != NO_EXIT and not Exit.values().has(exit_kind): _problems.append("exit_kind %d" % exit_kind)
	if boss and (exit_kind != NO_EXIT or warp): _problems.append("a boss zone has no exit or warp")
	if not Backdrop.Kind.values().has(loop): _problems.append("loop %d" % loop)
	if view_right and (view_right < SCREEN.x * CELL or view_right > size.x): _problems.append("view_right %d" % view_right)
	if warp and warp.size() != 2: _problems.append("warp needs two points")
	if floors and floors.size() * SCREEN.y * CELL != size.y: _problems.append("needs one floor per 160 px")
	for left in floors:
		if not _is_number(left) or left < 0 or left > size.x - SCREEN.x * CELL: _problems.append("floor view from %s" % [left])
	for entry in hints:
		if not entry is Dictionary or not _is_hint(entry): _problems.append("hint %s" % [entry])

static func _is_number(value: Variant) -> bool:
	return value is int or value is float

static func _is_piece(piece: Variant) -> bool:
	if not piece is Array or piece.size() != 3 or not piece[0] is int or not piece[1] is Rect2i or not piece[2] is Rect2i: return false
	return piece[0] > 0 and piece[0] < ART_SCREENS and piece[1].has_area() and piece[2].has_area() \
			and Rect2i(Vector2i.ZERO, SCREEN).encloses(piece[1])

static func _is_hint(entry: Dictionary) -> bool:
	var text: Variant = entry.get("text")
	if not text is Array or text.is_empty() or not text.all(func(t): return t is String): return false
	for key in entry:
		if not key in ["text", "x", "y", "floor"]: return false
	return entry.get("x", Vector2.ZERO) is Vector2 and entry.get("y", Vector2.ZERO) is Vector2 and entry.get("floor", 0) is int

static func _freeze(value: Variant) -> void:
	if value is Dictionary:
		for key in value: _freeze(value[key])
		value.make_read_only()
	elif value is Array:
		for item in value: _freeze(item)
		value.make_read_only()

# Wordings of the first hint that applies to a player there, or none.
func hint(at: Vector2, floor_index: int) -> Array:
	for entry: Dictionary in hints:
		var x: Vector2 = entry.get("x", Vector2(-INF, INF))
		var y: Vector2 = entry.get("y", Vector2(-INF, INF))
		if at.x > x.x and at.x < x.y and at.y > y.x and at.y < y.y and entry.get("floor", floor_index) == floor_index:
			return entry.text
	return []
