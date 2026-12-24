extends PolarityAnchor

# A 48 x 12 magnet platform. Red is drawn with arrows that point in, blue with arrows that point out.
const ART := preload("res://assets/stages/ferric/map/magnet-platform.png")
var tick := 0

static func make(red: Vector2, blue: Vector2, pole: int) -> PolarityAnchor:
	var rail := new()
	rail.position = red
	rail.red_target_offset = Vector2.ZERO
	rail.blue_target_offset = blue - red
	rail.starting_polarity = pole
	return rail

func _physics_process(delta: float) -> void:
	tick += 1
	super(delta)
	queue_redraw()

func _draw() -> void:
	var cell := (4 if _moving else 0 if polarity == POLARITY_RED else 2) + int(tick / (4 if _moving else 16)) % 2
	draw_texture_rect_region(ART, Rect2(-24, -6, 48, 12), Rect2(cell * 48, 0, 48, 12))
