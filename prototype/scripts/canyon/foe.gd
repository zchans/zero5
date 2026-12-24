extends PatrolEnemy

# What the enemies of the canyon share: a sheet, a pose with its own clock, and damage
# that goes through the hurtbox of the player (scripts/foundry_hurtbox.gd).
const Sheet := preload("res://scripts/canyon/sheet.gd")
const Rules := preload("res://scripts/runtime/route_rules.gd")
var player: FeelPlayer
var sheet: Sheet
var pose := "idle"
var pose_tick := 0
var ground := 0.0  # from the origin down to the foot

func setup(sheet_name: String, health: int, size: Vector2, touch: Vector2) -> void:
	sheet = Sheet.of(sheet_name)
	max_hp = health
	body_size = size
	contact_size = touch
	ground = size.y / 2
	defeat_duration_ticks = sheet.length("death")

func _ready() -> void:
	super()
	_contact_area.collision_mask = 0
	_contact_area.monitorable = true
	_contact_area.set_meta("contact", contact_damage)

func can_touch() -> bool:
	return not dead

func show_pose(value: String) -> void:
	if pose == value: return
	pose = value
	pose_tick = 0

func gap() -> Vector2:
	return player.position - position

# Only acts on a player who can see it, and never on one who has just come back.
func watching(reach: float) -> bool:
	if dead or player.death_ticks or player.interaction_locked or absf(gap().x) > reach: return false
	return Rules.clear_sight(self, player, get_viewport().get_camera_2d())

func take_damage(amount: int, source: Vector2, kind := "hit") -> void:
	super(amount, source, kind)
	if dead: show_pose("death")

func _draw() -> void:
	var tint := Color(1.8, 1.8, 1.8) if flash_ticks % 2 else Color.WHITE
	sheet.paint(self, sheet.at(pose, pose_tick), Vector2(0, ground), direction, tint)
