extends SceneTree

# LV03: checks every room connection of the factory route against the original
# stage data and prints the evidence table kept in FACTORY_CONNECTIONS.md.
#
# Two sources, both read only:
# - mmzret/rmz3 2a28700e, src/stage/repair_factory/landscape.c. sChunkMap1 is the
#   terrain chunk map (32 x 10 screens); sScreenBehavior >> 12 is the camera
#   scroll type of each chunk (0 free, 2..D sticky when neighbours differ by two
#   or more, F void). spawn.c gRepairFactoryEntityCoord holds the 2D doors.
# - the local screen.bin and metatile_attr.bin: terrain on both sides of a seam.
#
# The tables below copy only the positions of the 51 route screens and the six
# door spawns. A change to the recorded outcome must be mirrored in the document.
const Map := preload("res://scripts/runtime/factory_map.gd")
const Passage := preload("res://scripts/runtime/factory_passage.gd")

# Screen -> [chunk x, chunk y, camera scroll type] in the original stage.
const ORIGIN := {
	3: [1,7,0], 4: [2,7,0], 5: [3,7,0], 6: [3,6,2], 7: [2,6,2], 8: [2,5,0], 9: [3,5,0],
	10: [4,5,0], 11: [5,5,0], 12: [6,5,0], 13: [6,4,0], 14: [7,4,0], 15: [7,5,0], 16: [8,4,0],
	17: [8,5,0], 18: [9,4,0], 19: [9,5,0], 20: [10,4,0], 21: [11,4,0], 22: [12,4,0], 23: [13,4,0],
	24: [14,4,0], 25: [14,5,0], 26: [15,5,2], 27: [16,5,0], 28: [17,5,2], 29: [18,5,0], 30: [18,4,0],
	31: [18,3,0], 32: [18,2,0], 33: [18,1,0], 34: [19,1,0], 35: [20,1,0], 36: [21,1,0], 37: [22,1,0],
	38: [23,1,0], 39: [23,2,0], 40: [23,3,0], 41: [23,4,0], 42: [23,5,0], 43: [24,5,0], 44: [25,5,0],
	45: [26,5,0], 46: [26,6,0], 47: [26,7,0], 48: [27,7,1], 49: [27,6,2], 50: [27,5,2], 51: [28,5,0],
	52: [29,5,2], 53: [30,5,2],
}
# 2D door spawns in pixels. Each sits in the last column of the screen on its left.
const DOORS := [[3584,928,"gray"], [3824,928,"gray"], [4064,928,"gray"], [4304,928,"gray"],
	[6704,928,"blue"], [6944,928,"blue"]]

# Recorded outcome of the current route.
const ADAPTED_PAIRS := ["49/50"]
const CAMERA_LOCKS := ["06/05", "07/04", "08/07", "09/06"]
const LINK_KINDS := ["open", "open", "open", "wall", "wall", "wall", "wall", "open", "ladder",
	"open", "open", "ladder", "wall", "wall"]
const DOOR_LINKS := [3, 4, 5, 6, 12, 13]
# Zone 10 leaves from the left ledge; the original opening of 42 is on the right.
const EXIT_ADAPTED := [9]
# Zones 10 and 13 start away from the ladder that leads in.
const ENTRY_ADAPTED := [8, 11]

# Independently recorded seam profiles. "|" separates left and right, "/" top
# and bottom. Values are the open rows or columns, then optional ladder columns.
const PROFILES := {
	"03|04":"1-7", "04|05":"3-7", "06/05":"11-13@12", "07|06":"3-8", "07/04":"-",
	"08|09":"2-7", "08/07":"1-3@2", "09/06":"-", "10|11":"1-5", "11|12":"1-3",
	"13/12":"9-11@10", "14|16":"6-9", "14/15":"9-14", "16|18":"1-9", "16/17":"0-8",
	"18/19":"-", "15|17":"0-1", "17|19":"-", "20|21":"1-5", "21|22":"1-5",
	"22|23":"1-5", "23|24":"3-5", "24/25":"9-11@10", "33/32":"4-6@5", "32/31":"1-13",
	"31/30":"1-13", "30/29":"11-13@12", "34|35":"2-8", "35|36":"1-7", "36|37":"1-9",
	"37|38":"1-8", "39/40":"1-13", "40/41":"1-13", "41/42":"3-13", "43|44":"1-9",
	"44|45":"1-6", "45/46":"11-13@12", "46/47":"1-6@2", "49/50":"-", "52|53":"0-8",
	# Connections between zones, in traversal order.
	"09|10":"5-8", "13|14":"1-4", "18|20":"1-5", "25|26":"-", "26|27":"-",
	"27|28":"-", "28|29":"-", "33|34":"1-5", "38/39":"11-13@12", "42|43":"3-6",
	"47|48":"2-6", "49/48":"11-13@12", "50|51":"-", "51|52":"-",
}

var data
var override := {}
var checks := 0
var failures := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FACTORY CONNECTION " + label)

func _attr(room: int, x: int, y: int) -> int:
	var key := Vector3i(room, x, y)
	if override.has(key): return override[key]
	var id: int = data.screens.decode_u16((room*150 + y*15 + x)*2)
	return data.attributes.decode_u16(id*2)

# Attribute 0x801 fills the original null chunks; its low byte is a full block.
static func _solid(attr: int) -> bool:
	return attr == 1 or attr == 0x801

static func _label(a: int, b: int, vertical: bool) -> String:
	return "%02d%s%02d" % [a, "/" if vertical else "|", b]

static func _span(items: Array) -> String:
	if items.is_empty(): return "-"
	var parts := PackedStringArray()
	var start: int = items[0]
	var last: int = items[0]
	for i in range(1, items.size() + 1):
		if i < items.size() and items[i] == last + 1:
			last = items[i]
			continue
		parts.append(str(start) if start == last else "%d-%d" % [start, last])
		if i < items.size():
			start = items[i]
			last = items[i]
	return ",".join(parts)

# a is the left or upper screen. Rows for a side seam, columns for a floor seam.
func _seam(a: int, b: int, vertical: bool) -> Dictionary:
	var open: Array[int] = []
	var ladder: Array[int] = []
	for i in (15 if vertical else 10):
		var ea := _attr(a, i, 9) if vertical else _attr(a, 14, i)
		var eb := _attr(b, i, 0) if vertical else _attr(b, 0, i)
		if not _solid(ea) and not _solid(eb): open.append(i)
		if vertical and ((ea in [Map.CAP, Map.RUNG] and eb == Map.RUNG) or (eb == Map.CAP and not _solid(ea))):
			ladder.append(i)
	var kind := "ladder" if not ladder.is_empty() else "open" if not open.is_empty() else "wall"
	return {"kind": kind, "open": open, "ladder": ladder}

static func _record_profile(out: Dictionary, key: String, seam: Dictionary) -> void:
	var profile := _span(seam.open)
	if not seam.ladder.is_empty():
		profile += "@" + _span(seam.ladder)
	out.profiles[key] = profile

static func _offset(a: int, b: int) -> Vector2i:
	return Vector2i(ORIGIN[b][0] - ORIGIN[a][0], ORIGIN[b][1] - ORIGIN[a][1])

static func _camera(a: int, b: int) -> String:
	return "same" if absi(ORIGIN[a][2] - ORIGIN[b][2]) <= 1 else "lock"

static func _door(left: int) -> Array:
	for d in DOORS:
		if int(d[0]/240) == ORIGIN[left][0] and int(d[1]/160) == ORIGIN[left][1]:
			return d
	return []

# Align each endpoint independently by the screen it actually occupies. Z13's
# reversed stack makes the zone's bounding rectangle an invalid global anchor.
static func _global_seam(zone: int, spec: Array, cell: Vector2i, entry: bool) -> Vector2:
	var rows: Array = spec[1]
	var room: int = rows[cell.y][cell.x]
	var passage := Passage.new()
	passage.setup(Vector2i(rows[0].size() * 240, rows.size() * 160), zone, {"kind": -1, "arrives": spec[2]}, {"kind": -1, "at": spec[3], "to": -1}, -1.0, null)
	var point := passage.entry_seam() if entry else passage.exit_seam()
	passage.free()
	var origin := Vector2(ORIGIN[room][0], ORIGIN[room][1])
	return point + (origin - Vector2(cell)) * Vector2(240,160)

static func _cell(rows: Array, point: Vector2) -> Vector2i:
	return Vector2i(int(point.x/240), int(minf(point.y, rows.size()*160 - 1)/160))

func _pair(a: int, b: int, vertical: bool, zone: int, out: Dictionary) -> void:
	var original := _offset(a, b) == (Vector2i(0,1) if vertical else Vector2i(1,0))
	var seam := _seam(a, b, vertical)
	var camera := _camera(a, b) if original else "n/a"
	_record_profile(out, _label(a, b, vertical), seam)
	out.pairs.append(_label(a, b, vertical))
	if not original: out.adapted.append(_label(a, b, vertical))
	if camera == "lock": out.locks.append(_label(a, b, vertical))
	out.text.append("PAIR Z%02d %s %s %s rows=%s ladder=%s camera=%d/%d %s" % [zone+1, _label(a, b, vertical),
		"confirmed" if original else "adapted", seam.kind, _span(seam.open), _span(seam.ladder),
		ORIGIN[a][2], ORIGIN[b][2], camera])

func _link(i: int, zones: Array, kinds: Array, out: Dictionary) -> void:
	var rows_a: Array = zones[i][1]
	var rows_b: Array = zones[i+1][1]
	var goal: Vector2 = zones[i][3]
	var spawn: Vector2 = zones[i+1][2]
	var ca := _cell(rows_a, goal)
	var cb := _cell(rows_b, spawn)
	var exit_room: int = rows_a[ca.y][ca.x]
	var entry_room: int = rows_b[cb.y][cb.x]
	var local_goal := goal - Vector2(ca*Vector2i(240,160))
	var local_spawn := spawn - Vector2(cb*Vector2i(240,160))
	var d := _offset(exit_room, entry_room) if exit_room and entry_room else Vector2i.ZERO
	if absi(d.x) + absi(d.y) != 1:
		out.detached.append(i)
		out.kinds.append("none")
		out.text.append("LINK L%02d %02d>%02d detached" % [i+1, exit_room, entry_room])
		return
	var vertical := d.x == 0
	var first := exit_room if d.x + d.y > 0 else entry_room
	var second := entry_room if first == exit_room else exit_room
	var seam := _seam(first, second, vertical)
	_record_profile(out, _label(first, second, vertical), seam)
	var source := [] if vertical else _door(first)
	var door: String = "" if source.is_empty() else source[2]
	var camera := _camera(first, second)
	var project_door := Passage.is_door(kinds[i])
	out.kinds.append(seam.kind)
	if door != "": out.doors.append(i)
	if project_door: out.project_doors.append(i)
	if project_door and not source.is_empty():
		var left := _global_seam(i, zones[i], ca, false)
		var right := _global_seam(i+1, zones[i+1], cb, true)
		# Measured project offset from the reported spawn, not proof of the
		# original engine's object origin or trigger position.
		var expected := Vector2(source[0], source[1]) + Vector2(16,16)
		if left != expected or right != expected:
			out.misaligned.append(i)
		out.text.append("DOOR L%02d exit=%s entry=%s expected=%s" % [i+1, left, right, expected])
	if camera == "lock": out.lock_links.append(i)
	var exit_ok: bool
	var entry_ok: bool
	if vertical:
		var col_exit := int(local_goal.x/16)
		var col_entry := int(local_spawn.x/16)
		exit_ok = col_exit in seam.ladder and (local_goal.y >= 80) == (d.y > 0)
		entry_ok = col_entry in seam.ladder and (local_spawn.y < 80) == (d.y > 0)
	else:
		exit_ok = (local_goal.x >= 120) == (d.x > 0)
		entry_ok = (local_spawn.x < 120) == (d.x > 0)
	if not exit_ok: out.exits.append(i)
	if not entry_ok: out.entries.append(i)
	var direction: String = {Vector2i(1,0): "right", Vector2i(-1,0): "left", Vector2i(0,1): "down", Vector2i(0,-1): "up"}[d]
	out.text.append("LINK L%02d %02d>%02d %s %s %s rows=%s ladder=%s door=%s camera=%d/%d %s passage=%s exit=%s entry=%s" % [
		i+1, exit_room, entry_room, direction, _label(first, second, vertical), seam.kind, _span(seam.open),
		_span(seam.ladder), door if door != "" else "-", ORIGIN[first][2], ORIGIN[second][2], camera,
		Passage.Kind.keys()[kinds[i]], "seam" if exit_ok else "adapted", "seam" if entry_ok else "adapted"])

# Unused matrix cells must not hide a route screen of the original grid.
func _zeros(zones: Array, out: Dictionary) -> void:
	var taken := {}
	for room in ORIGIN: taken[Vector2i(ORIGIN[room][0], ORIGIN[room][1])] = room
	for z in zones.size():
		var rows: Array = zones[z][1]
		var anchor := Vector2i(-1, -1)
		var base := Vector2i.ZERO
		for y in rows.size():
			for x in rows[y].size():
				if rows[y][x] and anchor.x < 0:
					anchor = Vector2i(x, y)
					base = Vector2i(ORIGIN[rows[y][x]][0], ORIGIN[rows[y][x]][1]) - anchor
		for y in rows.size():
			for x in rows[y].size():
				if rows[y][x] == 0 and taken.has(base + Vector2i(x, y)):
					out.zeros.append("Z%02d(%d,%d)=%02d" % [z+1, x, y, taken[base + Vector2i(x, y)]])

func _evaluate(zones: Array, kinds: Array) -> Dictionary:
	var out := {"profiles": {}, "misaligned": [], "pairs": [], "adapted": [], "locks": [], "kinds": [], "doors": [], "project_doors": [],
		"lock_links": [], "exits": [], "entries": [], "detached": [], "zeros": [], "text": PackedStringArray()}
	for z in zones.size():
		var rows: Array = zones[z][1]
		for y in rows.size():
			for x in rows[y].size():
				var room: int = rows[y][x]
				if room == 0: continue
				if x + 1 < rows[y].size() and rows[y][x+1]: _pair(room, rows[y][x+1], false, z, out)
				if y + 1 < rows.size() and rows[y+1][x]: _pair(room, rows[y+1][x], true, z, out)
	for i in zones.size() - 1: _link(i, zones, kinds, out)
	_zeros(zones, out)
	return out

static func _summary(out: Dictionary) -> Dictionary:
	var keys := ["misaligned", "adapted", "locks", "kinds", "doors", "project_doors", "lock_links", "exits", "entries", "detached", "zeros"]
	var s := {"profiles": out.profiles}
	for k in keys:
		var items: Array = out[k].duplicate()
		if k in ["adapted", "locks", "zeros"]: items.sort()
		s[k] = items
	return s

static func _recorded() -> Dictionary:
	return {"profiles": PROFILES, "misaligned": [], "adapted": ADAPTED_PAIRS, "locks": CAMERA_LOCKS, "kinds": LINK_KINDS, "doors": DOOR_LINKS,
		"project_doors": DOOR_LINKS, "lock_links": DOOR_LINKS, "exits": EXIT_ADAPTED,
		"entries": ENTRY_ADAPTED, "detached": [], "zeros": []}

static func _copy_zones() -> Array:
	return Map.ZONES.duplicate(true)

func _counterexamples() -> void:
	var recorded := _recorded()
	var kinds: Array = Passage.LINKS.duplicate()
	# Both bad endpoints stay on the correct screens. Even moving both
	# together must fail, not just mismatches between the halves.
	var zones := _copy_zones()
	zones[3][3].y -= 64
	var shifted := _evaluate(zones, kinds)
	_check(shifted.misaligned == [3] and _summary(shifted) != recorded, "L04 exit raised 64 px")
	zones[4][2].y -= 64
	_check(_evaluate(zones, kinds).misaligned == [3], "L04 both halves raised 64 px")
	zones[3][3].y += 64
	_check(_evaluate(zones, kinds).misaligned == [3], "L04 entry raised 64 px")
	# A narrower opening still has kind 'open'. Check the actual rows.
	override = {Vector3i(3, 14, 1): 1}
	var narrower := _evaluate(_copy_zones(), kinds)
	override = {}
	_check(narrower.profiles["03|04"] == "2-7" and _summary(narrower) != recorded, "lost opening row 1")
	# Two conveyor screens swapped.
	zones = _copy_zones()
	zones[8][1] = [[34,36,35,37,38]]
	var out := _evaluate(zones, kinds)
	_check(_summary(out) != recorded and "36|35" in out.adapted, "swapped screens 35 and 36 not reported")
	# The original order of the pressure room clears the recorded adaptation.
	zones = _copy_zones()
	zones[12][1] = [[50],[49]]
	out = _evaluate(zones, kinds)
	_check(not "49/50" in out.adapted and "50/49" in out.pairs, "original 50 above 49 not recognised")
	_check(_summary(out) != recorded, "restored pressure room order not reported as a change")
	# A door on a seam that the original leaves open.
	var doors_moved := kinds.duplicate()
	doors_moved[7] = Passage.Kind.SHUTTER
	out = _evaluate(_copy_zones(), doors_moved)
	_check(out.project_doors != out.doors, "door on the open 33|34 seam not reported")
	# Zone 10 leaving through the original right-hand opening.
	zones = _copy_zones()
	zones[9][3] = Vector2(200, 592)
	out = _evaluate(zones, kinds)
	_check(not 9 in out.exits and _summary(out) != recorded, "exit moved to the 42|43 opening not reported")
	# A blocked rung turns the 38/39 ladder into a plain opening.
	override = {Vector3i(38, 12, 9): 1, Vector3i(39, 12, 0): 1}
	out = _evaluate(_copy_zones(), kinds)
	override = {}
	_check(out.kinds[8] == "open" and _summary(out) != recorded, "blocked 38/39 ladder not reported")
	# Dropping screen 10 leaves a route screen hidden behind an unused cell.
	zones = _copy_zones()
	zones[1][1] = [[0,0,13],[0,11,12]]
	out = _evaluate(zones, kinds)
	_check("Z02(0,1)=10" in out.zeros, "hidden screen 10 not reported")

func _run() -> void:
	var map := Map.new()
	if not Map.available() or not map.data.read():
		push_error("Restore the project snapshot before running factory_connection_test")
		quit(1)
		return
	data = map.data
	# The evidence table covers each route screen exactly once.
	var seen := {}
	for room in ORIGIN:
		var at := Vector2i(ORIGIN[room][0], ORIGIN[room][1])
		_check(not seen.has(at), "two screens at chunk %s" % at)
		seen[at] = room
	var listed := []
	for zone in Map.ZONES:
		for row in zone[1]:
			for room in row:
				if room: listed.append(room)
	listed.sort()
	_check(listed == range(3, 54) and ORIGIN.size() == 51, "route does not use screens 03-53 once each")
	_check(Passage.LINKS.size() == Map.ZONES.size() - 1, "one link per zone boundary")
	var out := _evaluate(Map.ZONES, Passage.LINKS)
	var summary := _summary(out)
	var recorded := _recorded()
	_check(out.pairs.size() == 40 and out.profiles.size() == PROFILES.size(), "40 seams and 14 links")
	for key in PROFILES:
		_check(out.profiles.get(key) == PROFILES[key], "%s opening %s expected %s" % [
			key, out.profiles.get(key), PROFILES[key]])
	for key in recorded:
		if key == "profiles": continue
		_check(summary[key] == recorded[key], "%s is %s, recorded %s" % [key, summary[key], recorded[key]])
	# Doors, walls and camera locks fall on the same seams of the original.
	for i in LINK_KINDS.size():
		_check((LINK_KINDS[i] == "wall") == (i in DOOR_LINKS), "L%02d wall and door disagree" % (i+1))
	_counterexamples()
	for line in out.text: print(line)
	var confirmed: int = out.pairs.size() - out.adapted.size()
	print("CONNECTION RESULT checks=%d failures=%d pairs=%d confirmed=%d adapted=%d links=%d doors=%d trace=%d" % [
		checks, failures, out.pairs.size(), confirmed, out.adapted.size(), out.kinds.size(), out.doors.size(),
		"\n".join(out.text).hash()])
	quit(1 if failures else 0)
