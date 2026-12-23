class_name ClassicEnemyProjectile
extends Area2D

@export var velocity := Vector2(-120, 0)
@export var gravity_acceleration := 0.0
@export_range(1, 8, 1) var damage := 2
@export_range(1, 240, 1) var life_ticks := 120
@export var color := Color("ffd84a")
var shooter: Node2D  # may be gone before the shot is


func _ready() -> void:
	process_physics_priority = FrameSnapshot.Phase.PROJECTILE
	process_mode = Node.PROCESS_MODE_PAUSABLE
	collision_layer = 16
	collision_mask = 2
	monitoring = true
	monitorable = false
	var shape := CircleShape2D.new()
	shape.radius = 3.0
	var collision := CollisionShape2D.new()
	collision.shape = shape
	add_child(collision)
	body_entered.connect(_on_body_entered)
	add_to_group("hazard")
	add_to_group("enemy_projectile")
	queue_redraw()


func _physics_process(delta: float) -> void:
	velocity.y += gravity_acceleration * delta
	global_position += velocity * delta
	life_ticks -= 1
	if life_ticks <= 0:
		queue_free()


func _on_body_entered(body: Node2D) -> void:
	if body.has_method("take_damage"):
		body.call("take_damage", damage, global_position, "enemy_projectile")
	queue_free()


func _draw() -> void:
	draw_circle(Vector2.ZERO, 3.0, color)
	draw_rect(Rect2(-1, -1, 2, 2), Color.WHITE, true)
