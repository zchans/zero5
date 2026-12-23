extends RefCounted

# Zones in the order they are played. Each one leads into the next. The stage ends
# with the boss or through the exit of the last one.
const Zone := preload("res://scripts/runtime/stage_zone.gd")

var title: String
var problems := PackedStringArray()
var _zones: Array[Zone] = []

func _init(specs: Array, name := "修理工厂") -> void:
	title = name
	var ids := {}
	for spec: Dictionary in specs:
		var zone := Zone.new(spec)
		_zones.append(zone)
		var label := "zone %02d %s: " % [_zones.size(), zone.id]
		for problem in zone.problems: problems.append(label + problem)
		if ids.has(zone.id): problems.append(label + "id used twice")
		ids[zone.id] = true
		if zone.exit_kind == Zone.NO_EXIT and _zones.size() < specs.size():
			problems.append(label + "only the last zone can do without an exit")
	if _zones.is_empty(): problems.append("no zones")
	_zones.make_read_only()

func size() -> int:
	return _zones.size()

func zone(index: int) -> Zone:
	return _zones[index]

func is_last(index: int) -> bool:
	return index == _zones.size() - 1

# How the player gets into a zone: the exit of the one before.
func entry_kind(index: int) -> int:
	return _zones[index - 1].exit_kind if index > 0 else Zone.NO_EXIT
