extends RefCounted

# The count of guards in view moved to the rules that the level editor shares.
const Checks := preload("res://scripts/runtime/layout_checks.gd")
const VIEW := Checks.VIEW

static func peak(bounds: Rect2i, boxes: Array) -> Dictionary:
	return Checks.Crowd.peak(bounds, boxes)
