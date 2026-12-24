extends ScrapProjectile

const ART := preload("res://assets/stages/ferric/fx/rivet.png")

func _ready() -> void:
	collision_size = Vector2(8, 4)
	projectile_gravity = 0
	life_ticks = 110
	super()
	collision_mask = 1

func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0, Vector2(signf(velocity.x), 1))
	draw_texture_rect_region(ART, Rect2(-4, -2, 8, 4), Rect2((_age_ticks / 4 % 2) * 8, 0, 8, 4))
	draw_set_transform(Vector2.ZERO)
