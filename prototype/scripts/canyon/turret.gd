extends "res://scripts/canyon/foe.gd"

# 铆钉炮台. Stands still, shows a 26 tick tell, then fires a level rivet 24 px above the floor.
const Rivet := preload("res://scripts/canyon/rivet.gd")
const SPEED := 105.0
var timer := Rules.ACQUIRE_TICKS

func _ready() -> void:
	setup("rivet-turret", 6, Vector2(16, 28), Vector2(16, 22))
	move_speed = 0
	patrol_distance = 0
	super()
	_contact_area.position.y = 3

func _physics_process(delta: float) -> void:
	pose_tick += 1
	super(delta)
	if dead: return
	direction = 1 if gap().x > 0 else -1
	if pose == "attack" and pose_tick >= sheet.length("attack"): show_pose("idle")
	if absf(gap().y) > 40 or absf(player.position.x - player.spawn_point.x) <= 14 or not watching(150):
		timer = Rules.ACQUIRE_TICKS
		if pose == "tell": show_pose("idle")
		return
	timer -= 1
	if timer == sheet.length("tell"): show_pose("tell")
	if timer <= 0:
		timer = 108
		show_pose("attack")
		var bolt := Rivet.new()
		var out: Vector2 = sheet.offset(sheet.extra.muzzle, direction) if sheet.extra.has("muzzle") else Vector2(14 * direction, -24)
		bolt.position = position + Vector2(out.x, ground - 24)
		bolt.velocity = Vector2(SPEED * direction, 0)
		get_parent().add_child(bolt)
