extends RefCounted

# Turns a level into the zones the stage plays, so that levels and the factory
# share one flow. A new kind of object or terrain needs an entry here; until then
# a level that holds one is refused instead of played without it. How the rooms are
# connected is up to level_passages.gd, what happens in them to level_events.gd, and
# the machines, hazards and items to level_props.gd.
const Loader := preload("res://scripts/runtime/level_loader.gd")
const Passages := preload("res://scripts/runtime/level_passages.gd")
const Events := preload("res://scripts/runtime/level_events.gd")
const Props := preload("res://scripts/runtime/level_props.gd")
const Zone := preload("res://scripts/runtime/stage_zone.gd")
const TERRAIN := {"solid": "#", "ladder": "H"}  # characters of stage_zone.gd
const TEMPLATES := {"factory_guard": "res://scripts/factory_guard.gd"}
const BOSSES := {"factory_hellbat": "res://scripts/factory_hellbat.gd"}
# Properties of each kind: the values to choose from, or a type, the least and the most value.
const KINDS := {
	"player_start": {},
	"guard": {"template": TEMPLATES, "patrol": [TYPE_FLOAT, 1], "cooldown": [TYPE_INT, 0], "group": [TYPE_STRING, ""], "wave": [TYPE_INT, 1]},
	"pad": {},
	"exit": {"style": Passages.STYLES, "target": [TYPE_STRING, ""], "gate": Passages.GATES},
	"boss": {"template": BOSSES, "dash": [TYPE_INT, 48], "group": [TYPE_STRING, ""], "wave": [TYPE_INT, 1]},
	"encounter": {"trigger": Events.TRIGGERS, "gap": [TYPE_INT, 0], "limit": [TYPE_INT, 1], "again": Events.AGAIN},
	"event": {"when": Events.WHEN, "source": [TYPE_STRING, ""], "hp": [TYPE_INT, 0], "do": Events.DO, "target": [TYPE_STRING, ""],
		"delay": [TYPE_INT, 0], "times": [TYPE_INT, 1]},
}
# Properties that name another object of the same room, with the kinds that it can be.
const REFERENCES := {
	"guard": {"group": ["encounter"]},
	"boss": {"group": ["encounter"]},
	"event": {"source": ["encounter", "boss"], "target": ["exit", "encounter", "boss"]},
	"polarity_switch": {"target": ["polarity_anchor"]},
}
const NAMES := {"player_start": "出生点", "encounter": "遭遇组", "boss": "首领", "exit": "出口", "polarity_anchor": "磁极轨道"}
# What files from before a property was added do not have.
const ADDED := {"gate": "style", "group": "", "wave": 1}
const RECTANGLES := ["pad", "encounter"]
const PAD_HEIGHT := 6
# From the feet of a boss to its origin.
const BOSS_ORIGIN := Vector2(0, -3)

var source: String
var level := {}
var route: Passages
var events: Events
var problems := PackedStringArray()
var notes := PackedStringArray()  # the faults of the route, for the console
var _kinds := {}    # id -> kind
var _items := []
var _whole := true

# With `start`, the level begins at that spawn instead of its own.
static func open(path: String, start := "") -> RefCounted:
	var loader := Loader.read(path)
	if loader.problems.is_empty():
		var whole: bool = not start or start == loader.level.start
		if start: loader.level.start = start
		return build(loader.level, loader.source, whole)
	var refused := new()
	refused.source = loader.source
	refused.problems = loader.problems
	return refused

# A level that is not played `whole` has rooms before its start, which is no mistake.
static func build(from: Dictionary, name := "", whole := true) -> RefCounted:
	var builder := new()
	builder._whole = whole
	builder.source = name.get_file()
	builder.level = from
	builder._build()
	return builder

func _say(place: String, text: String) -> String:
	return "%s：%s：%s" % [source, place, text]

static func _terrain_char(kind: String) -> String:
	return TERRAIN.get(kind, Props.TERRAIN.get(kind, ""))

static func _kind_spec(kind: String) -> Variant:
	if KINDS.has(kind): return KINDS[kind]
	return Props.KINDS.get(kind)

func _build() -> void:
	_properties(level.properties, {}, "关卡")
	for room: Dictionary in level.rooms:
		_properties(room.properties, {}, "房间 " + room.id)
		for part: Dictionary in room.terrain:
			if not _terrain_char(part.kind):
				problems.append(_say("房间 " + room.id, "这个版本的游戏还没有地形 %s" % part.kind))
		for item: Dictionary in room.objects: _object(item)
	_check_target(level.start, "关卡", "start", ["player_start"])
	for item: Dictionary in _items:
		for key: String in item.properties:
			var named: Variant = item.properties[key]
			if not named is String or not named: continue
			if item.kind == "exit" and key == "target": _check_target(named, item.id, key, ["player_start"])
			elif REFERENCES.get(item.kind, {}).has(key): _check_target(named, item.id, key, REFERENCES[item.kind][key], item.id.get_slice(".", 0))
	if problems: return
	events = Events.new(level)
	var made := Passages.new(level, _zone, _whole, events)
	for problem in made.problems: problems.append(_say("关卡", problem))
	if problems: return
	route = made
	for fault: Dictionary in made.faults + events.faults:
		var place: String = "房间 " + fault.room if fault.room else "关卡"
		notes.append(_say(fault.objects[0] if fault.objects.size() == 1 else place, "%s，%s" % [fault.title, fault.more]))

func _object(item: Dictionary) -> void:
	var spec: Variant = _kind_spec(item.kind)
	if spec == null:
		problems.append(_say(item.id, "这个版本的游戏还没有类型 %s" % item.kind))
		return
	_properties(item.properties, spec, item.id)
	if Props.is_prop_kind(item.kind):
		var wrong := Props.check_shape(item)
		if wrong: problems.append(_say(item.id, wrong))
	elif (item.kind in RECTANGLES) != item.has("size"):
		problems.append(_say(item.id, "%s 是一个点，不能有 size" % item.kind if item.has("size") else "缺少 size"))
	elif item.kind == "pad" and item.size.y != PAD_HEIGHT:
		problems.append(_say(item.id, "踏板的高固定为 %d，现在是 %d" % [PAD_HEIGHT, item.size.y]))
	_kinds[item.id] = item.kind
	_items.append(item)

# Reports what is missing, unknown or of the wrong type. Numbers become what the zone expects.
func _properties(values: Dictionary, specs: Dictionary, place: String) -> void:
	for key: String in specs:
		if values.has(key): continue
		if ADDED.has(key): values[key] = ADDED[key]
		else: problems.append(_say(place, "缺少属性 %s" % key))
	for key: String in values:
		var shown := Loader.shown(values[key])
		if not specs.has(key):
			problems.append(_say(place, "这个版本的游戏还没有属性 %s" % key))
		elif specs[key] is Dictionary:
			if not values[key] is String or not specs[key].has(values[key]):
				problems.append(_say(place, "%s 可选 %s，现在是 %s" % [key, "、".join(specs[key].keys()), shown]))
		else:
			var rule: Array = specs[key]
			var value: Variant = Loader.convert_to(values[key], rule[0])
			if value == null: problems.append(_say(place, "%s 应为%s，现在是 %s" % [key, Loader.TYPE_NAMES[rule[0]], shown]))
			elif rule.size() >= 2 and rule[0] in [TYPE_INT, TYPE_FLOAT] and value < rule[1]:
				problems.append(_say(place, "%s 至少为 %s，现在是 %s" % [key, rule[1], shown]))
			elif rule.size() >= 3 and rule[0] in [TYPE_INT, TYPE_FLOAT] and value > rule[2]:
				problems.append(_say(place, "%s 至多为 %s，现在是 %s" % [key, rule[2], shown]))
			else: values[key] = value

# With a room, the object has to be in it.
func _check_target(id: String, place: String, field: String, kinds: Array, room := "") -> void:
	if _kinds.get(id) not in kinds:
		problems.append(_say(place, "%s 要填一个%s的完整编号，找不到 %s" % [field, "或".join(kinds.map(func(kind: String) -> String: return NAMES[kind])), Loader.shown(id)]))
	elif room and id.get_slice(".", 0) != room: problems.append(_say(place, "%s 只能填同一个房间里的对象，%s 在别的房间" % [field, id]))

func _zone(room: Dictionary, ways: Array, start: Vector2) -> Dictionary:
	var size: Vector2i = room.size / Zone.CELL
	var rows := []
	for y in size.y: rows.append(".".repeat(size.x))
	for part: Dictionary in room.terrain:
		var cell_char := _terrain_char(part.kind)
		var from: Vector2i = part.rect.position / Zone.CELL
		var to: Vector2i = part.rect.end / Zone.CELL
		for y in range(from.y, to.y):
			rows[y] = rows[y].left(from.x) + cell_char.repeat(to.x - from.x) + rows[y].substr(to.x)
	var spec := {"id": room.id, "name": room.name, "cells": rows, "spawn": start, "pads": [], "guards": [], "props": []}
	for item: Dictionary in room.objects:
		match item.kind:
			"pad": spec.pads.append([item.at.x + item.size.x / 2.0, item.at.y, item.size.x])
			# Those of an encounter come when it is their turn.
			"guard": if not item.properties.group: spec.guards.append({"at": Vector2(item.at), "patrol": item.properties.patrol,
				"cooldown": item.properties.cooldown, "id": item.id})
			_: if Props.is_prop_kind(item.kind): spec.props.append(Props.from_object(item))
	if ways.is_empty(): spec.hints = [{"text": ["这里没有出口"]}]
	elif ways.size() > 1: spec.hints = [{"text": ["这里有 %d 个出口" % ways.size(), "%d 个出口" % ways.size()]}]
	elif ways[0].kind == Zone.Exit.LADDER: spec.hints = [{"text": ["爬梯子离开"]}]
	elif not Passages.Passage.is_door(ways[0].kind): spec.hints = [{"text": ["向左前进"], "x": Vector2(ways[0].at.x, INF)}]
	return spec
