extends RefCounted

const Backdrop := preload("res://scripts/runtime/factory_backdrop.gd")
const Props := preload("res://scripts/runtime/level_props.gd")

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
const CELL_KINDS := {".": 0, "#": 0x1, "H": 0x800f, "<": 0x2001, ">": 0x4001, "^": 17, "x": 0x401}
# A guard entry is a foot point or these: half its patrol range in px, the ticks before its
# first shot, and its id in a level. The values here are those of a bare foot point.
const GUARD := {"at": Vector2.ZERO, "patrol": 12, "cooldown": 75, "id": ""}
const FIELDS := {
	"id": "",                 # stable name, unique in the route
	"name": "",               # shown in the top bar and on exits
	"screens": [],            # terrain: rows of original screens, 0 where there is none
	"cells": [],              # or own terrain: rows of CELL_KINDS characters
	"spawn": Vector2.ZERO,
	"exit": Vector2.ZERO,
	"exit_kind": NO_EXIT,     # only the last zone can do without; its exit or its boss ends the stage
	"pads": [],               # added one-way steps: [centre x, top, width]
	"ladders": [],            # added ladders: [centre x, top, height]
	"props": [],              # ED13 interactive props, hazards, pickups, switches, terminals and checkpoints
	"guards": [],             # foot points or entries like GUARD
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
var props: Array:
	get: return _spec.props
var guards: Array:
	get: return _spec.guards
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
	_spec.guards = _spec.guards.map(_guard)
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
	var points := warp + [spawn]
	for guard in guards:
		if guard is Dictionary and guard.size() == GUARD.size() and _is_number(guard.patrol) and guard.patrol >= 1 and guard.cooldown is int and guard.cooldown >= 0:
			points.append(guard.at)
		else:
			_problems.append("guard %s" % [guard])
	if exit_kind != NO_EXIT: points.append(exit)
	if boss: points.append(boss.get("at") if boss.size() == 1 else boss)
	for point in points:
		if not point is Vector2 or not area.has_point(point): _problems.append("point %s outside the zone" % [point])
	for part in pads + ladders:
		if not part is Array or part.size() != 3 or not part.all(_is_number) or part[2] <= 0 or not area.has_point(Vector2(part[0], part[1])):
			_problems.append("part %s" % [part])
	for prop in props:
		var prop_err := Props.validate_prop(prop, area)
		if prop_err: _problems.append(prop_err)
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

# Every guard gets all of GUARD. Anything else is left for _check to report.
static func _guard(entry: Variant) -> Variant:
	if entry is Vector2: return GUARD.merged({"at": entry}, true)
	return GUARD.merged(entry, true) if entry is Dictionary else entry

static func _is_number(value: Variant) -> bool:
	return value is int or value is float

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
