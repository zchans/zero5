extends "res://scripts/canyon/foe.gd"

# 磁钩搬运兵. Patrols, then swings its hook 24 px ahead after a 22 tick tell. The scrap on
# its back is iron: a red pole lifts it to the nearest magnet, where it hangs for 90 ticks.
const REACH := 24
const HOLD := 90
const PULL := 150.0
var rest := 40
var hook := Area2D.new()
var held := 0
var pulled := false
var magnet := Vector2.ZERO

func _ready() -> void:
	setup("hook-hauler", 5, Vector2(18, 26), Vector2(15, 20))
	move_speed = 30.0
	super()
	_contact_area.position.y = 2
	hook.collision_layer = 0
	hook.collision_mask = 0
	hook.set_meta("contact", 3)
	var box := RectangleShape2D.new()
	box.size = Vector2(REACH, 12)
	var shape := CollisionShape2D.new()
	shape.shape = box
	hook.add_child(shape)
	add_child(hook)

func attract(at: Vector2) -> void:
	if dead or held or pulled or position.distance_to(at) > 90: return
	pulled = true
	magnet = at - Vector2(0, ground)
	hook.collision_layer = 0
	show_pose("cling")

func release() -> void:
	if held or pulled:
		held = 0
		pulled = false
		show_pose("idle")

func can_touch() -> bool:
	return not dead and not pulled and not held

func _physics_process(delta: float) -> void:
	pose_tick += 1
	rest = maxi(0, rest - 1)
	if dead or not (pulled or held or pose in ["tell", "attack"]):
		hook.collision_layer = 0
		if not dead:
			show_pose("move")
			if rest == 0 and watching(46) and absf(gap().y) < 24:
				direction = 1 if gap().x > 0 else -1
				show_pose("tell")
		super(delta)
		return
	flash_ticks = maxi(0, flash_ticks - 1)
	velocity = Vector2.ZERO
	if pulled:
		position = position.move_toward(magnet, PULL * delta)
		if position == magnet:
			pulled = false
			held = HOLD
	elif held:
		held -= 1
		if held == 0: show_pose("idle")
	elif pose == "tell":
		if pose_tick >= sheet.length("tell"): show_pose("attack")
	else:
		# Out for the first two poses, on its way back in the last.
		hook.position = Vector2((body_size.x / 2 + REACH / 2.0) * direction, 1)
		hook.collision_layer = 16 if pose_tick < sheet.length("attack") - 10 else 0
		if pose_tick >= sheet.length("attack"):
			hook.collision_layer = 0
			rest = 70
			show_pose("move")
	queue_redraw()
