extends RefCounted

# Zones and the ways between them. Here each zone leads into the next, and the stage ends
# with the boss or through the exit of the last one. The rooms of a level are connected
# in any way, see level_passages.gd.
#
# A way has the `kind` of passage (Zone.Exit), the foot point `at` of its mouth, the index
# of the zone it leads `to`, or END, and the foot point where the player `arrives` there.
const Zone := preload("res://scripts/runtime/stage_zone.gd")
const END := -1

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
	if _zones.is_empty(): problems.append("no zones")
	_zones.make_read_only()
	_check_ends()

func _check_ends() -> void:
	for i in _zones.size() - 1:
		if ways(i).is_empty(): problems.append("zone %02d %s: only the last zone can do without an exit" % [i + 1, _zones[i].id])

func size() -> int:
	return _zones.size()

func zone(index: int) -> Zone:
	return _zones[index]

# The ways out of a zone. Stage and passages keep to this order.
func ways(index: int) -> Array:
	var here := _zones[index]
	if here.exit_kind == Zone.NO_EXIT: return []
	var last := index == _zones.size() - 1
	return [{"kind": here.exit_kind, "at": here.exit, "to": END if last else index + 1,
		"arrives": Vector2.ZERO if last else _zones[index + 1].spawn}]

# The way that leads into a zone, unless the player takes another one.
func way_in(index: int) -> Dictionary:
	return ways(index - 1)[0] if index else {"kind": Zone.NO_EXIT, "arrives": _zones[0].spawn}
