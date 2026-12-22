extends RefCounted

# Draws `cells` terrain with the original factory tiles. The table holds, for
# each arrangement of solid neighbours, the tiles that the original screens
# 03-24 and 29-48 use most there, so new layouts keep the original look:
# pale broken stone, terracotta edging below ceilings and on ledges.
# Only the picture depends on this; collision always comes from the characters.
const Bank := preload("res://scripts/runtime/factory_bank.gd")
const SOLID := 0x1
const CAP_SIDE := 0x8001
const CAP := 0x800e
const RUNG := 0x800f
const SPIKE := 17
const PIT := 0x401
const WEST := 0x2001
const EAST := 0x4001
# The tile set the wall tiles belong to.
const WALLS := 1

# Neighbour bits, clockwise from the north-west; set where the terrain is solid.
enum { NW = 1, N = 2, NE = 4, E = 8, SE = 16, S = 32, SW = 64, W = 128 }

const DEEP := [12]
const UNDER_FLOOR := [14, 13, 14, 21, 13, 22]
const FLOOR := [1, 1, 20, 1, 2, 1, 10, 11]
const CEILING := [25, 25, 30, 29, 25, 24, 26]
const WALL_LEFT := [36, 36, 34, 144, 145]    # air on its right
const WALL_RIGHT := [37, 37, 101, 35, 102]   # air on its left
const LEDGE_LEFT := [6, 7]                   # below an outer corner
const LEDGE_RIGHT := [39, 40]
const BELTS := {WEST: [166, 167, 168, 169], EAST: [170, 171, 172, 173]}

static func paint(art: Dictionary, grid: Dictionary, size: Vector2i, bank: Bank, image: Image) -> bool:
	for piece: Array in art.get("back", []):
		if not _piece(piece, grid, size, bank, image, false): return false
	for y in size.y:
		for x in size.x:
			var at := Vector2i(x, y)
			for id: int in _tiles(grid, size, at):
				if not _put(bank, id, WALLS, image, at): return false
	for piece: Array in art.get("front", []):
		if not _piece(piece, grid, size, bank, image, true): return false
	return true

# [screen, part of it, target], both in cells. The part repeats over the target.
# `back` lies behind the terrain and leaves out what is solid in the original;
# `front` covers the terrain's own tiles, for door columns and the like.
static func _piece(piece: Array, grid: Dictionary, size: Vector2i, bank: Bank, image: Image, over: bool) -> bool:
	var room: int = piece[0]
	var from: Rect2i = piece[1]
	var to: Rect2i = piece[2]
	for y in to.size.y:
		for x in to.size.x:
			var at := to.position + Vector2i(x, y)
			if not Rect2i(Vector2i.ZERO, size).has_point(at): continue
			if not over and grid.get(at, 0) == SOLID: continue
			var id := bank.tile(room, from.position + Vector2i(x % from.size.x, y % from.size.y))
			# Scenery must not look like something to stand on.
			if not over and bank.attribute(id): continue
			if not _put(bank, id, Bank.bank_for(room), image, at): return false
	return true

static func _put(bank: Bank, id: int, set_number: int, image: Image, at: Vector2i) -> bool:
	var block := bank.block(id, set_number)
	if block == null: return false
	image.blend_rect(block, Rect2i(0, 0, 16, 16), at * 16)
	return true

# Same cell, same tile, on every visit.
static func _pick(from: Array, at: Vector2i) -> int:
	return from[posmod(at.x * 7 + at.y * 13 + (at.x * at.y) % 5, from.size())]

static func _tiles(grid: Dictionary, size: Vector2i, at: Vector2i) -> Array:
	var attr: int = grid.get(at, 0)
	match attr:
		SOLID: return [_solid(grid, size, at)]
		SPIKE: return [337]
		CAP_SIDE: return [76 if grid.get(at + Vector2i.RIGHT, 0) == CAP else 78]
		CAP: return [77]
		RUNG: return [80 if grid.get(at + Vector2i.DOWN, 0) == RUNG else 83]
		WEST, EAST:
			var row: Array = BELTS[attr]
			if grid.get(at + Vector2i.LEFT, 0) not in [attr, SOLID]: return [row[0]]
			if grid.get(at + Vector2i.RIGHT, 0) not in [attr, SOLID]: return [row[3]]
			return [row[1 + at.x % 2]]
		0:
			# The rails of a ladder stand in the cells beside it.
			for side in [-1, 1]:
				var rung := at + Vector2i(side, 0)
				if grid.get(rung, 0) == RUNG:
					var end := 0 if grid.get(rung + Vector2i.DOWN, 0) == RUNG else 3
					return [(79 if side == 1 else 81) + end]
	return []

static func _is_solid(grid: Dictionary, size: Vector2i, at: Vector2i) -> bool:
	# Beyond the map the terrain goes on as at its edge.
	return grid.get(at.clamp(Vector2i.ZERO, size - Vector2i.ONE), 0) == SOLID

static func _mask(grid: Dictionary, size: Vector2i, at: Vector2i) -> int:
	var mask := 0
	var bit := 1
	for step: Vector2i in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(1, 0),
			Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0)]:
		if _is_solid(grid, size, at + step): mask |= bit
		bit <<= 1
	return mask

static func _ledge(grid: Dictionary, size: Vector2i, at: Vector2i) -> bool:
	for up in range(1, 5):
		if not _is_solid(grid, size, at + Vector2i(0, -up)): return true
	return false

static func _solid(grid: Dictionary, size: Vector2i, at: Vector2i) -> int:
	var m := _mask(grid, size, at)
	var above := m & N
	var below := m & S
	var left := m & W
	var right := m & E
	if above and below and left and right:
		if not m & SE: return 28
		if not m & SW: return 31
		# The foot of a ledge has edging, the foot of a full wall has none.
		if not m & NE: return 8 if _ledge(grid, size, at) else _pick(WALL_LEFT, at)
		if not m & NW: return 42 if _ledge(grid, size, at) else _pick(WALL_RIGHT, at)
		return _pick(DEEP if _is_solid(grid, size, at + Vector2i(0, -2)) else UNDER_FLOOR, at)
	if not above and not below:
		if not left: return 48
		return 47 if not right else _pick([49, 50, 51], at)
	if not above:
		if not left: return 38 if m & SW == 0 else 334
		if not right: return 5 if m & SE == 0 else 335
		if m & NW: return 9 if _ledge(grid, size, at + Vector2i.LEFT) else 1
		if m & NE: return 41 if _ledge(grid, size, at + Vector2i.RIGHT) else 1
		return _pick(FLOOR, at)
	if not below:
		if not left: return 23 if not m & NW else 176
		if not right: return 27 if not m & NE else 142
		return _pick(CEILING, at)
	# A wall face. Under a ceiling corner it starts with the end of the edging,
	# under a ledge with the ledge's own edging.
	if not right:
		if m & NE: return 32
		for i in 2:
			if not _is_solid(grid, size, at + Vector2i(0, -2 - i)): return LEDGE_LEFT[i]
		return _pick(WALL_LEFT, at)
	if m & NW: return 33
	for i in 2:
		if not _is_solid(grid, size, at + Vector2i(0, -2 - i)): return LEDGE_RIGHT[i]
	return _pick(WALL_RIGHT, at)
