extends RefCounted

# Turns a level into the zones the stage plays, so that levels and the factory
# share one flow. A new kind of object or terrain needs an entry here; until then
# a level that holds one is refused instead of played without it.
const Loader := preload("res://scripts/runtime/level_loader.gd")
const Route := preload("res://scripts/runtime/stage_route.gd")
const Zone := preload("res://scripts/runtime/stage_zone.gd")
const Passage := preload("res://scripts/runtime/factory_passage.gd")
const Props := preload("res://scripts/runtime/level_props.gd")
const TERRAIN := {"solid": "#"}  # characters of stage_zone.gd
const TEMPLATES := {"factory_guard": "res://scripts/factory_guard.gd"}
const STYLES := {"hall": Zone.Exit.HALL, "shutter": Zone.Exit.SHUTTER, "lock": Zone.Exit.LOCK, "drop": Zone.Exit.DROP,
	"bend": Zone.Exit.BEND, "ladder": Zone.Exit.LADDER, "boss": Zone.Exit.BOSS}
# Properties of each kind: the values to choose from, or a type and optional limits.
const KINDS := {
	"player_start": {},
	"guard": {"template": TEMPLATES, "patrol": [TYPE_FLOAT, 1], "cooldown": [TYPE_INT, 0]},
	"pad": {},
	"exit": {"style": STYLES, "target": [TYPE_STRING, ""]},
}
const PAD_HEIGHT := 6
# A door hangs in the right edge of its room, whatever x the map gives it. The tips
# need a point in front of it: this far from the edge, as in the factory.
const DOOR_FRONT := 38
# The leaf of an entry door pushes out a player who starts closer to the edge than this.
const DOOR_ROOM := 24

var source: String
var level := {}
var route: Route
var problems := PackedStringArray()
var notes := PackedStringArray()
var _starts := {}   # object id -> [room, foot point]
var _exits := {}    # room id -> exit
var _anchors := {}  # polarity_anchor id -> room id
var _switches := [] # [switch item, room id]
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
		for item: Dictionary in room.objects: _object(item, room)
	_check_target(level.start, "关卡", "start")
	for id in _exits:
		var target: Variant = _exits[id].properties.get("target")
		if target is String and target: _check_target(target, _exits[id].id, "target")
	for entry in _switches:
		var sw: Dictionary = entry[0]
		var target: Variant = sw.properties.get("target")
		if target is String and target:
			if not _anchors.has(target):
				problems.append(_say(sw.id, "target 要填一个磁极轨道平台的完整编号，找不到 %s" % Loader.shown(target)))
			elif _anchors[target] != entry[1]:
				notes.append(_say(sw.id, "联动轨道 %s 在另一个房间，本房不会触发" % target))
	if problems: return
	var specs := _chain()
	if problems: return
	var made := Route.new(specs, level.name)
	for problem in made.problems: problems.append(_say("关卡", problem))
	if made.problems.is_empty(): route = made

func _object(item: Dictionary, room: Dictionary) -> void:
	var spec: Variant = _kind_spec(item.kind)
	if spec == null:
		problems.append(_say(item.id, "这个版本的游戏还没有类型 %s" % item.kind))
		return
	_properties(item.properties, spec, item.id)
	if Props.is_prop_kind(item.kind):
		var shape_err := Props.check_shape(item)
		if shape_err: problems.append(_say(item.id, shape_err))
	elif (item.kind == "pad") != item.has("size"):
		problems.append(_say(item.id, "缺少 size" if item.kind == "pad" else "%s 是一个点，不能有 size" % item.kind))
	elif item.kind == "pad" and item.size.y != PAD_HEIGHT:
		problems.append(_say(item.id, "踏板的高固定为 %d，现在是 %d" % [PAD_HEIGHT, item.size.y]))
	if item.kind == "player_start": _starts[item.id] = [room, item.at]
	if item.kind == "polarity_anchor": _anchors[item.id] = room.id
	if item.kind == "polarity_switch": _switches.append([item, room.id])
	if item.kind == "exit":
		if _exits.has(room.id): problems.append(_say(item.id, "一个房间目前只能有一个出口，已有 %s" % _exits[room.id].id))
		else: _exits[room.id] = item

# Reports what is missing, unknown or of the wrong type. Numbers become what the zone expects.
func _properties(values: Dictionary, specs: Dictionary, place: String) -> void:
	for key: String in specs:
		if not values.has(key): problems.append(_say(place, "缺少属性 %s" % key))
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

func _check_target(id: String, place: String, field: String) -> void:
	if not _starts.has(id): problems.append(_say(place, "%s 要填一个出生点的完整编号，找不到 %s" % [field, Loader.shown(id)]))

# The rooms in the order they are played, from the start through each exit.
func _chain() -> Array:
	var specs := []
	var played := {}
	var behind_door := false
	var at: String = level.start
	while at:
		var room: Dictionary = _starts[at][0]
		var way: Dictionary = _exits.get(room.id, {})
		played[room.id] = true
		specs.append(_zone(room, _starts[at][1], way))
		if behind_door and _starts[at][1].x < DOOR_ROOM:
			notes.append(_say(at, "从门进来的出生点离左边至少 %d px，现在是 %d，重试时会被门推开" % [DOOR_ROOM, _starts[at][1].x]))
		behind_door = way and Passage.is_door(STYLES[way.properties.style])
		at = way.properties.target if way else ""
		if at and played.has(_starts[at][0].id):
			problems.append(_say(way.id, "target 通往已经走过的房间 %s，目前只能一路向前" % _starts[at][0].id))
			break
	for room: Dictionary in level.rooms:
		if _whole and not played.has(room.id): notes.append(_say("房间 " + room.id, "没有出口通到这里，试玩时不会出现"))
	return specs

# Whether nobody can leave through the exit because there is nothing to climb.
static func lacks_ladder(exit_kind: int, cells: Array, props := []) -> bool:
	return exit_kind == Zone.Exit.LADDER and not ("H" in "".join(cells) or Props.has_ladder(props))

func _zone(room: Dictionary, start: Vector2i, way: Dictionary) -> Dictionary:
	var size: Vector2i = room.size / Zone.CELL
	var rows := []
	for y in size.y: rows.append(".".repeat(size.x))
	for part: Dictionary in room.terrain:
		var cell_char := _terrain_char(part.kind)
		var from: Vector2i = part.rect.position / Zone.CELL
		var to: Vector2i = part.rect.end / Zone.CELL
		for y in range(from.y, to.y):
			rows[y] = rows[y].left(from.x) + cell_char.repeat(to.x - from.x) + rows[y].substr(to.x)
	var spec := {"id": room.id, "name": room.name, "cells": rows, "spawn": Vector2(start), "pads": [], "guards": [], "props": []}
	for item: Dictionary in room.objects:
		if Props.is_prop_kind(item.kind):
			spec.props.append(Props.from_object(item))
		else:
			match item.kind:
				"pad": spec.pads.append([item.at.x + item.size.x / 2.0, item.at.y, item.size.x])
				"guard": spec.guards.append({"at": Vector2(item.at), "patrol": item.properties.patrol, "cooldown": item.properties.cooldown})
	if way:
		spec.exit = Vector2(way.at)
		spec.exit_kind = STYLES[way.properties.style]
		if Passage.is_door(spec.exit_kind): spec.exit.x = room.size.x - DOOR_FRONT
		else: spec.hints = [{"text": ["向左前进"], "x": Vector2(way.at.x, INF)}]
		if lacks_ladder(spec.exit_kind, rows, spec.props): notes.append(_say(way.id, "ladder 出口要爬梯子离开，这个房间没有梯子，试玩时走不出去"))
	else:
		spec.hints = [{"text": ["这里没有出口"]}]
	return spec
