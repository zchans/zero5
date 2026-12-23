extends RefCounted

# The encounters, waves and events of a level, room by room. An encounter is a group of
# guards and bosses that name it as their `group`. They come in waves. An event is one
# condition and one action, both about something in its own room. This table does not
# change; what happens in a room is up to a Run, which begins anew with every entry.
# What a designer needs to know, with a table tick by tick, is in tools/level/ENCOUNTERS.md.

# What an event waits for and does, with the kinds that its `source` and `target` can be.
const WHEN := {"clear": "encounter", "start": "encounter", "hp": "boss"}
const DO := {"open": "exit", "shut": "exit", "start": "encounter", "phase": "boss", "finish": ""}
const TRIGGERS := {"area": "", "room": "", "event": ""}
const AGAIN := {"reset": "", "keep": ""}
const ENEMIES := ["guard", "boss"]
# Ticks that a mark shows where somebody is about to appear in front of the player.
const WARNING := 30

var rooms := {}  # room id -> {"groups", "events", "bosses" that are there from the start}
# What does not fit together, like that of level_passages.gd.
var faults: Array[Dictionary] = []
var _opened := {}  # exit id -> the events that open it, of those that can happen

func _init(level: Dictionary) -> void:
	for room: Dictionary in level.rooms:
		rooms[room.id] = {"groups": [], "events": [], "bosses": []}
		_read(room, rooms[room.id])
		_look(room.id, rooms[room.id])

func _read(room: Dictionary, here: Dictionary) -> void:
	var members := {}
	for item in _of(room, ENEMIES):
		var enemy := {"id": item.id, "kind": item.kind, "at": Vector2(item.at), "wave": item.properties.wave}
		for key: String in ["patrol", "cooldown", "dash"]:
			if item.properties.has(key): enemy[key] = item.properties[key]
		if item.properties.group: members.get_or_add(item.properties.group, []).append(enemy)
		elif item.kind == "boss": here.bosses.append(enemy)
	for item in _of(room, ["encounter"]):
		var waves := {}
		for enemy: Dictionary in members.get(item.id, []): waves.get_or_add(enemy.wave, []).append(enemy)
		var numbers := waves.keys()
		numbers.sort()
		here.groups.append({"id": item.id, "area": Rect2(item.at, item.size), "numbers": numbers,
			"waves": numbers.map(func(number: int) -> Array: return waves[number])}.merged(item.properties))
	for item in _of(room, ["event"]):
		here.events.append({"id": item.id, "at": Vector2(item.at)}.merged(item.properties))

# By id, so that nothing depends on the order in the file.
static func _of(room: Dictionary, kinds: Array) -> Array:
	var found: Array = room.objects.filter(func(item: Dictionary) -> bool: return item.kind in kinds)
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id < b.id)
	return found

# The events that open this exit.
func openers(exit: String) -> Array:
	return _opened.get(exit, [])

# Events that end the stage, and that can happen.
func finishers(room: String) -> Array:
	return rooms[room].events.filter(func(event: Dictionary) -> bool: return event.do == "finish" and event.can)

# How many of these guards of a room can be there at the same time. Of an encounter it is
# one wave at most, and no more than its limit. Some are never there together, see _apart().
func most(room: String, ids: Array) -> int:
	var counts := {}  # group id -> how many of them it has at once
	var groups: Array = rooms[room].groups.filter(func(group: Dictionary) -> bool:
		counts[group.id] = mini(group.limit, group.waves.map(func(wave: Array) -> int:
			return wave.filter(func(enemy: Dictionary) -> bool: return enemy.id in ids).size()).max() if group.waves else 0)
		return counts[group.id] > 0)
	var sum := ids.filter(func(id: String) -> bool:
		return not groups.any(func(group: Dictionary) -> bool: return group_has(group, id))).size()
	var rivals := []
	for group: Dictionary in groups:
		if groups.any(func(other: Dictionary) -> bool: return _apart(rooms[room], group, other)): rivals.append(group)
		else: sum += counts[group.id]
	return sum + _heaviest(rooms[room], rivals, counts, [], 0)

static func group_has(group: Dictionary, id: String) -> bool:
	return group.waves.any(func(wave: Array) -> bool: return wave.any(func(enemy: Dictionary) -> bool: return enemy.id == id))

func _heaviest(here: Dictionary, groups: Array, counts: Dictionary, with: Array, from: int) -> int:
	var best := 0
	for i in range(from, groups.size()):
		if with.any(func(other: Dictionary) -> bool: return _apart(here, groups[i], other)): continue
		best = maxi(best, counts[groups[i].id] + _heaviest(here, groups, counts, with + [groups[i]], i + 1))
	return best

# Whether one of them only ever begins, also again, when the other has been cleared.
static func _apart(here: Dictionary, one: Dictionary, two: Dictionary) -> bool:
	if one.id not in two.after and two.id not in one.after: return false
	if (one if one.id in two.after else two).starts == 1: return true
	return here.events.all(func(event: Dictionary) -> bool:
		if not event.can or event.do != "start" or event.target not in [one.id, two.id]: return true
		var other: String = two.id if event.target == one.id else one.id
		return event.when == "clear" and (event.source == other or here.groups.any(func(group: Dictionary) -> bool:
			return group.id == event.source and other in group.after)))

# --- what does not fit together -----------------------------------------------------

func _fault(why: String, level: String, room: String, item: Dictionary, title: String, more: String) -> void:
	faults.append({"why": why, "level": level, "room": room, "objects": [item.id],
		"at": item.area.get_center() if item.has("area") else item.at, "title": title, "more": more})

func _look(room: String, here: Dictionary) -> void:
	var kinds := {}  # id -> kind, of what can be a source
	for group: Dictionary in here.groups:
		kinds[group.id] = "encounter"
		for wave: Array in group.waves:
			for enemy: Dictionary in wave: kinds[enemy.id] = enemy.kind
	for boss: Dictionary in here.bosses: kinds[boss.id] = "boss"
	var home := {}  # boss id -> the group that it comes with
	for group: Dictionary in here.groups:
		for wave: Array in group.waves:
			for enemy: Dictionary in wave: home[enemy.id] = group.id
	for event: Dictionary in here.events:
		event.fits = _fits(room, event, kinds)
	# Whether it can happen at all: from the groups that begin by themselves on.
	var begins := {}
	for group: Dictionary in here.groups: begins[group.id] = group.trigger != "event"
	var more := true
	while more:
		more = false
		for event: Dictionary in here.events:
			if event.get("can") or not event.fits: continue
			var from: String = home.get(event.source, "") if event.when == "hp" else event.source
			event.can = begins.get(from, from == "")
			if not event.can: continue
			more = true
			if event.do == "start": begins[event.target] = true
	for event: Dictionary in here.events:
		if not event.has("can"): event.can = false
	_order(here)
	_number(here, home)
	for event: Dictionary in here.events:
		if event.can and event.do == "open": _opened.get_or_add(event.target, []).append(event)
	for group: Dictionary in here.groups:
		group.begins = begins[group.id]
		if group.waves.is_empty(): _fault("empty", "risk", room, group, "遭遇组里没有敌人", "一开始就算清空。选中守卫或首领，填上归哪个遭遇组")
		if not group.begins: _fault("idle", "risk", room, group, "遭遇组不会开始", "它等事件来开始，但没有能发生的事件做这件事，里面的敌人不会出现")
		for i in group.numbers.size():
			if group.numbers[i] == i + 1: continue
			_fault("wave", "note", room, group, "没有第 %d 波" % (i + 1), "波次是 %s，按先后接着出现" % "、".join(group.numbers.map(str)))
			break
	for event: Dictionary in here.events:
		if event.can and event.do == "shut" and openers(event.target).is_empty():
			_fault("closed", "risk", room, event, "关上以后不会再打开", "%s 关上以后，没有事件把它打开" % event.target)
	_loops(room, here, home)

# How often each group can begin in one visit, at most: an event happens no more often than
# what it waits for. Grows from the groups that begin by themselves on, `times` ends it.
func _number(here: Dictionary, home: Dictionary) -> void:
	var starts := {}
	for group: Dictionary in here.groups: starts[group.id] = 0 if group.trigger == "event" else 1
	var events: Array = here.events.filter(func(event: Dictionary) -> bool: return event.can and event.do == "start")
	var more := true
	while more:
		more = false
		for group: Dictionary in here.groups:
			var count := 0 if group.trigger == "event" else 1
			for event: Dictionary in events:
				if event.target == group.id: count += mini(event.times, starts.get(home.get(event.source, event.source), 1))
			more = more or count > starts[group.id]
			starts[group.id] = count
	for group: Dictionary in here.groups: group.starts = starts[group.id]

# The groups that have to be cleared before each one can begin.
func _order(here: Dictionary) -> void:
	for group: Dictionary in here.groups: group.after = []
	for round in here.groups.size():
		for group: Dictionary in here.groups:
			if group.trigger != "event": continue
			var common: Variant = null
			for event: Dictionary in here.events:
				if not event.can or event.do != "start" or event.target != group.id: continue
				var before := []
				if event.when == "clear":
					before = [event.source]
					for other: Dictionary in here.groups: if other.id == event.source: before += other.after
				common = before if common == null else common.filter(func(id: String) -> bool: return id in before)
			group.after = common.filter(func(id: String) -> bool: return id != group.id) if common else []

# Whether condition and action are complete and about the right kinds.
func _fits(room: String, event: Dictionary, kinds: Dictionary) -> bool:
	var names := {"encounter": "遭遇组", "boss": "首领", "exit": "出口", "": ""}
	var wrong := PackedStringArray()
	if not event.source: wrong.append("没有选条件里的%s" % names[WHEN[event.when]])
	elif kinds.get(event.source, "exit") != WHEN[event.when]: wrong.append("条件要的是%s，%s 不是" % [names[WHEN[event.when]], event.source])
	if DO[event.do]:
		if not event.target: wrong.append("没有选动作的%s" % names[DO[event.do]])
		elif kinds.get(event.target, "exit") != DO[event.do]: wrong.append("动作要的是%s，%s 不是" % [names[DO[event.do]], event.target])
	if wrong: _fault("unfit", "fail", room, event, "事件不会发生", "。".join(wrong))
	return wrong.is_empty()

# Groups that lead back to themselves. That is allowed, `times` puts an end to it.
func _loops(room: String, here: Dictionary, home: Dictionary) -> void:
	var next := {}  # group id -> [group that it starts, event]
	for event: Dictionary in here.events:
		if event.can and event.do == "start":
			next.get_or_add(home.get(event.source, event.source), []).append([event.target, event])
	for group: Dictionary in here.groups:
		if group.starts < 2: continue
		var seen := {}
		var waiting := [group.id]
		while waiting:
			for step: Array in next.get(waiting.pop_back(), []):
				if step[0] == group.id and not seen.has(group.id):
					_fault("loop", "note", room, group, "遭遇组会重复出现", "由 %s 再次开始，最多再来 %d 次" % [step[1].id, group.starts - 1])
				if not seen.has(step[0]):
					seen[step[0]] = true
					waiting.append(step[0])

# --- in the room -------------------------------------------------------------------

# One visit of a room. The stage calls step() once a tick before it looks at the exits, but
# not while a door is crossed or the player is dying. So what happens on a tick is seen by
# the exits on that same tick.
#
# Within a step, in this order: groups begin, enemies appear, waves and groups end, the
# events that wait for one of these are due, and what is due is done, by id. What an action
# leads to is only looked at in the next step, so nothing goes round in circles in one tick.
class Run:
	enum { WAITS, FIGHTS, CLEARED }
	const LATE := 1000000  # after all that is made up for
	var here: Dictionary   # of `rooms`
	var stage: Object      # has add_enemy(enemy), gate_exit(id, gate) and finish(event id)
	var kept: Dictionary   # groups that were cleared and do not come with another visit; belongs to the stage
	var tick := 0
	var states := {}       # group id -> {"now", "wave", "left", "coming", "there", "next"}
	var bosses := {}       # boss id -> node
	# All that happened, for records: "in_room" is the tick. Of the type "group" what it
	# "does": start, wave or clear. Of "arrive" who, of "event" what it did.
	var log: Array[Dictionary] = []
	var _news := {}        # conditions that came true, as "start:id" and "clear:id"
	var _count := {}       # event id -> how often it happened
	var _low := {}         # event id -> the boss that was already seen below its limit
	var _due: Array[Dictionary] = []

	func _init(room: Dictionary, on: Object, cleared: Dictionary) -> void:
		here = room
		stage = on
		kept = cleared

	# As the room is entered. Who is there now needs no mark.
	func begin() -> void:
		for boss: Dictionary in here.bosses: _add(boss)
		for group: Dictionary in here.groups:
			states[group.id] = {"now": CLEARED if kept.has(group.id) else WAITS, "past": kept.has(group.id)}
			if states[group.id].past: _catch_up(group)
			elif group.trigger == "room": _start(group, true)

	func step(player: Rect2) -> void:
		tick += 1
		for group: Dictionary in here.groups:
			if states[group.id].now == WAITS and group.trigger == "area" and group.area.intersects(player): _start(group)
			if states[group.id].now == FIGHTS: _fight(group)
		var news := _news
		_news = {}
		for event: Dictionary in here.events:
			if not event.fits or not _meets(event, news): continue
			if _count.get(event.id, 0) == event.times: continue
			_count[event.id] = _count.get(event.id, 0) + 1
			_due.append({"tick": tick + event.delay, "event": event, "order": LATE})
		var ready := _due.filter(func(item: Dictionary) -> bool: return item.tick <= tick)
		ready.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.event.id < b.event.id if a.order == b.order else a.order < b.order)
		for due: Dictionary in ready: _do(due.event)
		_due = _due.filter(func(item: Dictionary) -> bool: return item.tick > tick)

	# All that a group of an earlier visit led to happens with the first step, or a door that
	# it opened would stay shut. In the order of the fights: the start, the bosses, the end.
	func _catch_up(group: Dictionary) -> void:
		_note("group", group.id, {"does": "clear", "kept": true})
		for event: Dictionary in here.events:
			var order := -1
			if event.when == "hp": order = 100 - event.hp if group.waves.any(func(wave: Array) -> bool:
				return wave.any(func(enemy: Dictionary) -> bool: return enemy.id == event.source)) else -1
			elif event.source == group.id: order = 0 if event.when == "start" else 101
			if order < 0 or not event.fits: continue
			_count[event.id] = 1
			_due.append({"tick": 1, "event": event, "order": 1000 * kept.keys().find(group.id) + order})

	# Whether there is somebody left to beat, now or later. A door that waits for all guards
	# stays shut until then, also in the pause between two waves.
	func busy() -> bool:
		return boss_up() != null or here.groups.any(func(group: Dictionary) -> bool: return states[group.id].now != CLEARED and group.begins or _comes(group.id))

	func boss_up() -> Object:
		for boss: Variant in bosses.values(): if _is_up(boss): return boss
		return null

	# The group that is fought, with its wave and the number of waves, or nothing.
	func fight() -> Dictionary:
		for group: Dictionary in here.groups:
			if states[group.id].now == FIGHTS and group.waves: return {"wave": states[group.id].wave + 1, "of": group.waves.size()}
		return {}

	# Those who appear soon, as [enemy, ticks left].
	func coming() -> Array:
		var found := []
		for state: Dictionary in states.values():
			for item: Array in state.get("coming", []): found.append([item[0], item[1] - tick])
		return found

	func _comes(group: String) -> bool:
		return _due.any(func(item: Dictionary) -> bool: return item.event.do == "start" and item.event.target == group)

	static func _is_up(node: Variant) -> bool:
		return is_instance_valid(node) and not node.dead

	func _note(type: String, id: String, more := {}) -> void:
		log.append({"type": type, "in_room": tick, "id": id}.merged(more))

	func _happened(what: String, group: Dictionary) -> void:
		_news["%s:%s" % [what, group.id]] = true
		_note("group", group.id, {"does": what})

	func _start(group: Dictionary, at_once := false) -> void:
		var state: Dictionary = states[group.id]
		state.merge({"now": FIGHTS, "wave": -1, "left": [], "coming": [], "there": [], "next": tick}, true)
		_happened("start", group)
		_next_wave(group, at_once)

	func _next_wave(group: Dictionary, at_once := false) -> void:
		var state: Dictionary = states[group.id]
		if state.wave + 1 >= group.waves.size(): return
		state.wave += 1
		state.next = -1
		state.left = group.waves[state.wave].duplicate()
		_note("group", group.id, {"does": "wave", "wave": group.numbers[state.wave]})
		_call_up(group, at_once)

	# Fills the places that are free.
	func _call_up(group: Dictionary, at_once := false) -> void:
		var state: Dictionary = states[group.id]
		while state.left and state.there.size() + state.coming.size() < group.limit:
			var enemy: Dictionary = state.left.pop_front()
			if at_once: state.there.append(_add(enemy))
			else: state.coming.append([enemy, tick + WARNING])

	func _fight(group: Dictionary) -> void:
		var state: Dictionary = states[group.id]
		state.there = state.there.filter(_is_up)
		for item: Array in state.coming: if item[1] <= tick: state.there.append(_add(item[0]))
		state.coming = state.coming.filter(func(item: Array) -> bool: return item[1] > tick)
		_call_up(group)
		if state.there or state.coming: return
		if state.wave + 1 >= group.waves.size():
			state.now = CLEARED
			if group.again == "keep": kept[group.id] = true
			_happened("clear", group)
			return
		if state.next < 0: state.next = tick + group.gap
		if state.next <= tick: _next_wave(group)

	func _add(enemy: Dictionary) -> Object:
		var node: Object = stage.add_enemy(enemy)
		if enemy.kind == "boss": bosses[enemy.id] = node
		_note("arrive", enemy.id)
		return node

	func _meets(event: Dictionary, news: Dictionary) -> bool:
		if event.when != "hp": return news.has("%s:%s" % [event.when, event.source])
		var boss: Variant = bosses.get(event.source)
		if not is_instance_valid(boss) or _low.get(event.id) == boss or boss.hp * 100 > boss.MAX_HP * event.hp: return false
		_low[event.id] = boss
		return true

	func _do(event: Dictionary) -> void:
		var done := true
		match event.do:
			"open", "shut": stage.gate_exit(event.target, event.do)
			"start":
				done = states[event.target].now != FIGHTS and not states[event.target].past
				if done: _start(_group(event.target))
			"phase":
				done = _is_up(bosses.get(event.target)) and bosses[event.target].phase < 2
				if done: bosses[event.target].phase = 2
			"finish": stage.finish(event.id)
		_note("event", event.id, {"do": event.do, "target": event.target, "count": _count[event.id]}.merged({} if done else {"idle": true}))

	func _group(id: String) -> Dictionary:
		return here.groups.filter(func(group: Dictionary) -> bool: return group.id == id)[0]
