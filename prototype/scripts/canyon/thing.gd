extends Area2D

# What the player walks up to: checkpoint, repair cell, bypass switch, freed workers and their cart.
signal touched(thing: Area2D)
const SHEETS := {
	"checkpoint": preload("res://assets/stages/ferric/map/checkpoint.png"),
	"bypass": preload("res://assets/stages/ferric/map/bypass.png"),
	"worker": preload("res://assets/stages/ferric/map/rescue.png"),
	"cart": preload("res://assets/stages/ferric/map/rescue-cart.png"),
}
var kind := "health"
var used := false
var age := 0
var tick := 0

func _ready() -> void:
	z_index = -1
	collision_layer = 0
	collision_mask = 2
	if used: age = 9999
	if kind in ["worker", "cart"]: return
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	(shape.shape as RectangleShape2D).size = Vector2(12, 26)
	shape.position = Vector2(0, -14)
	add_child(shape)

func use() -> void:
	if used: return
	used = true
	age = 0

func _physics_process(_delta: float) -> void:
	tick += 1
	if used: age += 1
	elif monitoring and kind not in ["worker", "cart"]:
		for body in get_overlapping_bodies():
			if body is FeelPlayer and not body.death_ticks: touched.emit(self)
	if kind == "health" and used: queue_free()
	queue_redraw()

func _draw() -> void:
	match kind:
		"checkpoint": _show(16, 32, 0 if not used else 1 + tick / 8 % 4)
		"bypass": _show(16, 32, tick / 20 % 2 if not used else mini(4, 2 + age / 8))
		# Freed, they walk to the cart, and it takes them out.
		"worker":
			if not used: _show(24, 32, tick / 16 % 2)
			elif age < 150: _show(24, 32, 2 + tick / 12 % 2)
		"cart":
			if not used or age < 150: _show(48, 24, 0)
			elif age < 330: _show(48, 24, tick / 4 % 2, (age - 150) * (age - 150) * 0.02)
		"health":
			var y := -14 + roundi(sin(tick / 14.0) * 2)
			draw_rect(Rect2(-6, y - 5, 12, 10), Color("14101f"))
			draw_rect(Rect2(-5, y - 4, 10, 8), Color("e8f1ef"))
			draw_rect(Rect2(-5, y + 2, 10, 2), Color("9cb1be"))
			draw_rect(Rect2(-1, y - 3, 2, 6), Color("e0464a"))
			draw_rect(Rect2(-3, y - 1, 6, 2), Color("e0464a"))

func _show(w: int, h: int, index: int, x := 0.0) -> void:
	draw_texture_rect_region(SHEETS[kind], Rect2(-w / 2 + roundf(x), -h, w, h), Rect2(index * w, 0, w, h))
