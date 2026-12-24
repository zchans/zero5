extends "res://scripts/runtime/stage_route.gd"

# The rooms of a level and the connections between them. A connection has two ends that
# keep their ids: the exit where it starts and the spawn that this names as its `target`.
# It leads one way, a second one leads back. Rooms are numbered as they are found from the
# start, so nothing depends on how the map or the file lists them.
#
# A way of a level also has the `id` of its exit, the `target`, a `gate`, and the one that is
# `given` in the map.
const Passage := preload("res://scripts/runtime/factory_passage.gd")
const Events := preload("res://scripts/runtime/level_events.gd")
const STYLES := {"hall": Zone.Exit.HALL, "shutter": Zone.Exit.SHUTTER, "lock": Zone.Exit.LOCK, "drop": Zone.Exit.DROP,
	"bend": Zone.Exit.BEND, "ladder": Zone.Exit.LADDER, "boss": Zone.Exit.BOSS}
# As the style says, so that a lock waits for the guards, or always, or never. Whatever
# opens an exit during play changes the `gate` of its way, see level_events.gd.
const GATES := {"style": "", "open": "", "shut": ""}
# A door hangs in the right edge of its room, whatever x the map gives it. The tips
# need a point in front of it: this far from the edge, as in the factory.
const DOOR_FRONT := 38
# How far from the left edge one arrives through a door. The leaf pushes out who starts
# closer, and the player walks in from the edge while the view moves on.
const DOOR_ROOM := Vector2i(24, 120)
# A ladder has to end above this, for the feet of who climbs it to come to the way out.
const LADDER_TOP := 52

# What does not fit together: "why", "level" (as in tools/level/CHECKS.md), "room",
# "objects", "at" if it has a place, a `title` and `more` for people.
var faults: Array[Dictionary] = []
var _ways: Array[Array] = []
var _found_by: Array[Dictionary] = []  # the way that first led to each zone
var _level: Dictionary
var _events: Events

# `zone_of` gives the definition of a room, from the room, its ways and the arrival.
# A level that is not played `whole` has rooms before its start, which is no mistake.
func _init(level: Dictionary, zone_of: Callable, whole := true, events: Events = null) -> void:
	_level = level
	_events = events if events else Events.new(level)
	var room_of := {}  # spawn id -> room
	var spawns := {}   # spawn id -> foot point
	for room: Dictionary in level.rooms:
		for item: Dictionary in room.objects:
			if item.kind != "player_start": continue
			room_of[item.id] = room
			spawns[item.id] = Vector2(item.at)
	var order := [room_of[level.start]]
	_found_by.append({"id": "", "kind": Zone.NO_EXIT, "target": level.start, "arrives": spawns[level.start]})
	while _ways.size() < order.size():
		var room: Dictionary = order[_ways.size()]
		var exits: Array = room.objects.filter(func(item: Dictionary) -> bool: return item.kind == "exit")
		exits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id < b.id)
		_ways.append([])
		for exit: Dictionary in exits:
			var way := {"id": exit.id, "kind": STYLES[exit.properties.style], "at": Vector2(exit.at), "to": END,
				"arrives": Vector2.ZERO, "target": exit.properties.target, "gate": exit.properties.gate, "given": exit.properties.gate}
			if Passage.is_door(way.kind): way.at.x = room.size.x - DOOR_FRONT
			if way.target:
				way.arrives = spawns[way.target]
				way.to = order.find(room_of[way.target])
				if way.to < 0:
					way.to = order.size()
					order.append(room_of[way.target])
					_found_by.append(way)
			_ways[-1].append(way)
	super(range(order.size()).map(func(i: int) -> Dictionary: return zone_of.call(order[i], _ways[i], _found_by[i].arrives)), level.name)
	if problems.is_empty(): _look(whole)

func _check_ends() -> void: pass

func ways(index: int) -> Array:
	return _ways[index]

func way_in(index: int) -> Dictionary:
	return _found_by[index]

# The ways that lead into a zone, the one it was found by first. Of those that arrive at
# the same place in the same manner there is one.
func arrivals(index: int) -> Array:
	var found := [_found_by[index]]
	for way: Dictionary in _all():
		var known := found.any(func(other: Dictionary) -> bool: return other.target == way.target and other.kind == way.kind)
		if way.to == index and not known: found.append(way)
	return found

func _all() -> Array:
	var found := []
	for here: Array in _ways: found.append_array(here)
	return found

# Whether nobody can leave through this exit because there is nothing to climb.
static func lacks_ladder(way: Dictionary, zone: Zone) -> bool:
	if way.kind != Zone.Exit.LADDER: return false
	for y in ceili(float(LADDER_TOP) / Zone.CELL):
		for x in zone.cells[y].length():
			if zone.cells[y][x] == "H" and absf((x + 0.5) * Zone.CELL - way.at.x) < Passage.REACH: return false
	return not zone.props.any(func(prop: Dictionary) -> bool:
		return prop.kind == "ladder" and prop.at.y < LADDER_TOP and absf(prop.at.x + prop.size.x / 2 - way.at.x) < Passage.REACH)

# --- what does not fit together -----------------------------------------------------

func _look(whole: bool) -> void:
	for i in size():
		for way: Dictionary in _ways[i]:
			if lacks_ladder(way, zone(i)): _fault("ladder", "fail", i, [way.id], way.at, "出口没有梯子",
				"要爬梯子离开。梯子在出口左右 %d px 以内，顶端离房间上边最多 %d px" % [Passage.REACH, (LADDER_TOP - 1) / Zone.CELL * Zone.CELL])
		_overlaps(i)
		var known := []
		for way: Dictionary in arrivals(i):
			if not Passage.is_door(way.kind) or way.target in known: continue
			known.append(way.target)
			var x := int(way.arrives.x)
			if x < DOOR_ROOM.x: _fault("near", "note", i, [way.target], way.arrives, "离左边太近",
				"从门进来的出生点离左边至少 %d px，现在是 %d，重试时会被门推开" % [DOOR_ROOM.x, x])
			if x > DOOR_ROOM.y: _fault("far", "note", i, [way.target], way.arrives, "离左边太远",
				"从门进来的出生点离左边最多 %d px，现在是 %d，玩家会从左边一直滑到这里" % [DOOR_ROOM.y, x])
	if whole: _look_at_all()

func _fault(why: String, level: String, index: int, objects: Array, at: Variant, title: String, more: String) -> void:
	faults.append({"why": why, "level": level, "room": zone(index).id if index >= 0 else "", "objects": objects, "at": at,
		"title": title, "more": more})

func _overlaps(index: int) -> void:
	var width := zone(index).size.x
	var here: Array = _ways[index]
	for i in here.size():
		for j in range(i + 1, here.size()):
			var common := Passage.mouth(here[i], width).intersection(Passage.mouth(here[j], width))
			if common.has_area(): _fault("overlap", "risk", index, [here[i].id, here[j].id], common.get_center(), "两个出口叠在一起",
				"%s 和 %s 的触发范围重合，玩家走不进后一个" % [here[i].id, here[j].id])

func _look_at_all() -> void:
	var known := range(size()).map(func(i: int) -> String: return zone(i).id)
	var spare: Array[Dictionary] = []  # spawns that are neither the start nor a target
	var targets := _all().map(func(way: Dictionary) -> String: return way.target) + [_level.start]
	for room: Dictionary in _level.rooms:
		if room.id in known:
			for item: Dictionary in room.objects:
				if item.kind == "player_start" and item.id not in targets: spare.append(item)
		else:
			_fault("unreachable", "risk", -1, [], null, "没有出口通到这里", "试玩时不会出现。让一个出口通往这里的出生点")
			faults[-1].room = room.id
	var doors := []  # [from, to] of all that are not shut for good
	var ends := []   # [zone, exit or event]
	for i in size():
		for event: Dictionary in _events.finishers(zone(i).id): ends.append([i, event])
		for way: Dictionary in _ways[i]:
			if _stays_shut(way): continue
			if way.to == END: ends.append([i, way])
			else: doors.append([i, way.to])
	var entered := _reach([0], doors)
	for i in size():
		if i in entered: continue
		var shut := _all().filter(func(way: Dictionary) -> bool: return way.to == i and _stays_shut(way))
		_fault("shut", "risk", i, [], null, "现在进不来",
			"通到这里的出口封闭着，也没有事件打开它：%s" % _names(shut) if shut else "前面的房间就进不去")
	ends = ends.filter(func(end: Array) -> bool: return end[0] in entered)
	if ends.size() > 1:
		for end: Array in ends:
			_fault("end", "note", end[0], [end[1].id], end[1].at, "从这里出去就通关", "能通关的地方有 %d 处：%s。只要一处时，给其余的出口填上通往，或删掉通关的事件" % [
				ends.size(), _names(ends.map(func(other: Array) -> Dictionary: return other[1]))])
	if ends:
		var home := _reach(ends.map(func(end: Array) -> int: return end[0]), doors.map(func(door: Array) -> Array: return [door[1], door[0]]))
		for i: int in entered:
			if i not in home: _fault("stuck", "risk", i, [], null, "进来以后到不了终点", "从这里出去的路都到不了能通关的地方")
	else: _fault("endless", "note", -1, [], null, "走得到的房间里没有能通关的地方", "走出没有填通往的出口，或发生通关的事件，才会通关")
	for item in spare:
		_fault("unused", "note", known.find(item.id.get_slice(".", 0)), [item.id], Vector2(item.at), "没有出口通到这个出生点", "不连也可以，选中它能从这里试玩")

func _stays_shut(way: Dictionary) -> bool:
	return way.gate == "shut" and _events.openers(way.id).is_empty()

static func _names(ways_out: Array) -> String:
	return "、".join(ways_out.map(func(way: Dictionary) -> String: return way.id))

# The zones that one gets to from these, through doors given as [from, to].
static func _reach(from: Array, doors: Array) -> Array:
	var found := []
	var waiting := from.duplicate()
	while waiting:
		var here: int = waiting.pop_back()
		if here in found: continue
		found.append(here)
		for door: Array in doors:
			if door[0] == here: waiting.append(door[1])
	return found
