extends "res://scripts/repair_lab.gd"

# Its own scene, so that a retry from the result panel plays this stage again.
const Rework := preload("res://scripts/runtime/rework_zones.gd")

func _init() -> void:
	route = Route.new(Rework.SPECS, Rework.TITLE)
