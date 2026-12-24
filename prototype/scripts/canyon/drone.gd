extends "res://scripts/canyon/foe.gd"

# 吸盘飞片. Hovers along a fixed line, turns round when the pole of the room changes, and
# drops on a player below it after an 18 tick tell. It comes back up before it moves on.
const DIVE := 40
var home := 0.0
var clock := 0
var rest := 60
var dive := 0

func _ready() -> void:
	setup("disc-drone", 3, Vector2(20, 16), Vector2(16, 12))
	move_speed = 38.0
	super()
	collision_mask = 0
	_floor_probe.enabled = false
	home = position.y

func flip() -> void:
	if dead: return
	direction *= -1
	dive = 0
	rest = 50
	show_pose("flip")

func _physics_process(delta: float) -> void:
	pose_tick += 1
	clock += 1
	rest = maxi(0, rest - 1)
	flash_ticks = maxi(0, flash_ticks - 1)
	queue_redraw()
	if dead:
		defeat_ticks -= 1
		if defeat_ticks <= 0: queue_free()
		return
	if pose == "flip":
		if pose_tick >= 24: show_pose("move")
		return
	if pose == "tell":
		if pose_tick >= sheet.length("tell"):
			dive = 1
			show_pose("attack")
		return
	if dive:
		# Down, a moment at the bottom, and back: a sine over 54 ticks.
		dive += 1
		position.y = home + sin(minf(1.0, dive / 54.0) * PI) * DIVE
		if dive >= 54:
			dive = 0
			rest = 80
			show_pose("move")
		return
	show_pose("move")
	var off := position.x - patrol_origin_x
	if absf(off) >= patrol_distance and signf(off) == direction: direction *= -1
	position += Vector2(direction * move_speed * delta, 0)
	position.y = home + roundf(sin(clock / 18.0) * 3)
	if rest == 0 and gap().y > 8 and gap().y < 70 and absf(gap().x) < 20 and not player.death_ticks and not player.interaction_locked:
		show_pose("tell")

func _draw() -> void:
	# The sheet has its foot on the floor and the body 16 px above it.
	var tint := Color(1.8, 1.8, 1.8) if flash_ticks % 2 else Color.WHITE
	var middle: float = sheet.foot.y + 1 - sheet.body.get_center().y
	sheet.paint(self, sheet.at(pose, pose_tick), Vector2(0, middle), direction, tint)
