extends ScrapProjectile

const ART := preload("res://assets/stages/ferric/fx/scrap-chunk.png")
var kind := 0

func _ready() -> void:
	collision_size = Vector2(11, 11)
	super()
	collision_mask = 1

func _draw() -> void:
	draw_set_transform(Vector2.ZERO, _age_ticks / 6 % 4 * PI / 2)
	draw_texture_rect_region(ART, Rect2(-8, -8, 16, 16), Rect2(kind * 16, 0, 16, 16))
	draw_set_transform(Vector2.ZERO)
