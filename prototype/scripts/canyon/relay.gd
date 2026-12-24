extends PolaritySwitch

# All switches of a room show the same pole. The stage tells them when it changes.
const ART := preload("res://assets/stages/ferric/map/polarity-switch.png")
const TURN := 12
var hung := false
var turning := 0

func _init() -> void:
	cooldown_ticks = 24  # two quick shots count as one

func _physics_process(delta: float) -> void:
	turning = maxi(0, turning - 1)
	super(delta)

func show_pole(value: int) -> void:
	if polarity != value: polarity = value
	turning = TURN
	cooldown_remaining_ticks = cooldown_ticks

func _draw() -> void:
	# The origin is the middle of the 28 px box, so the foot is 14 px below it.
	if hung:
		draw_rect(Rect2(-7, 14, 14, 2), Color("2a2438"))
		draw_rect(Rect2(-1, 16, 2, 5), Color("2a2438"))
	var cell := 0 if is_red() else 1
	if turning:
		var step := mini(2, (TURN - turning) / 4)
		cell = 2 + (2 - step if is_red() else step)
	var tint := Color(1.6, 1.6, 1.6) if flash_ticks % 2 else Color.WHITE
	draw_texture_rect_region(ART, Rect2(-8, -18, 16, 32), Rect2(cell * 16, 0, 16, 32), tint)
