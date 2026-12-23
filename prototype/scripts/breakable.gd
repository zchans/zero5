class_name BreakableCrate
extends StaticBody2D

signal broken
@export var hp := 4
@export var drop_health := 4
var destroyed := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	collision_layer = 1 | 8
	collision_mask = 0
	add_to_group("damageable")
	var shape := RectangleShape2D.new()
	shape.size = Vector2(20, 20)
	var collision := CollisionShape2D.new()
	collision.shape = shape
	add_child(collision)

func take_damage(amount: int, _source: Vector2, _kind: String = "saber") -> void:
	if destroyed:
		return
	hp = maxi(0, hp - amount)
	if hp == 0:
		destroyed = true
		broken.emit()
		_spawn_drop.call_deferred()

func _spawn_drop() -> void:
	if drop_health > 0:
		var pickup := SupplyPickup.new()
		pickup.position = position
		pickup.amount = drop_health
		get_parent().add_child(pickup)
	queue_free()

func _draw() -> void:
	draw_rect(Rect2(-10, -10, 20, 20), Color("735f47"))
	draw_rect(Rect2(-10, -10, 20, 20), Color("d6bd8a"), false)
	draw_line(Vector2(-8,-8), Vector2(8,8), Color("d6bd8a"), 2)
	draw_line(Vector2(8,-8), Vector2(-8,8), Color("d6bd8a"), 2)
