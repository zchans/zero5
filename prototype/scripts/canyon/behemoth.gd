extends "res://scripts/foundry_boar.gd"

# Scrap Behemoth. Moves like the boar of the furnace. Each change of pole tears one plate
# off and drops it on its knees; plated, it takes half damage outside of that.
const Sheet := preload("res://scripts/canyon/sheet.gd")
const PLATES := preload("res://assets/stages/ferric/fx/scrap-armor.png")
const Chunk := preload("res://scripts/canyon/chunk.gd")
const KNEEL := 64
var sheet: Sheet
var tick := 0
var loose: Array = []  # plates in the air: [index, position, velocity, age]
var kneeling := false

func _ready() -> void:
	sheet = Sheet.of("scrap-behemoth")
	super()
	body_size = Vector2(48, 40)
	(_body_collision.shape as RectangleShape2D).size = body_size
	(_contact_collision.shape as RectangleShape2D).size = Vector2(38, 32)
	_contact_area.position.y = 3
	polarity_cooldown_ticks = 100
	defeat_duration_ticks = 60

func apply_polarity(pole: int) -> bool:
	if not super(pole): return false
	var at: Vector2 = sheet.offset(sheet.extra.plates[_cell()][armor_plates], facing) + Vector2(0, 20)
	loose.append([armor_plates, at, Vector2(-facing * 1.2, -3.2), 0])
	kneeling = true
	grace = 0
	velocity = Vector2.ZERO
	_enter_state(State.RECOVER)
	get_node("/root/SoundService").play("impact")
	return true

func _tick_recover() -> void:
	velocity.x = 0
	if state_ticks < (KNEEL if kneeling else recover_duration_ticks): return
	kneeling = false
	super()

func _physics_process(delta: float) -> void:
	tick += 1
	for plate: Array in loose:
		plate[1] += plate[2]
		plate[2].y += 0.2
		plate[3] += 1
	loose = loose.filter(func(p: Array) -> bool: return p[3] < 50)
	super(delta)

func take_damage(amount: int, source: Vector2, kind := "hit") -> void:
	if dead or amount <= 0 or not _is_player_weapon(kind): return
	var exposed := current_state == State.RECOVER or armor_plates == 0
	if armor_cooldown > 0 and not exposed: return
	armor_cooldown = 0 if exposed else 16
	hp = maxi(0, hp - (amount if exposed else maxi(1, amount / 2)))
	last_hit = kind
	flash_ticks = 5
	health_changed.emit(hp, MAX_HP)
	if hp == 0: _begin_defeat()
	elif not phase_two and hp <= 16:
		phase_two = true
		volley_shot_count = 2
		stalk_duration_ticks = 57
		windup_duration_ticks = 30

func _spawn_debris(index: int) -> void:
	_face_target()
	var shot := Chunk.new()
	shot.kind = index % 3
	shot.position = position + sheet.offset(sheet.extra.hatch, facing) + Vector2(0, 20)
	# A lob that comes down where the player is now, 48 ticks later.
	var away := clampf(player_target.position.x - shot.position.x + (index * 24 if index else 0), -190, 190)
	shot.projectile_gravity = 520.0
	shot.velocity = Vector2(away / 0.8, -520.0 * 0.4 + (position.y + 14 - shot.position.y) / 0.8)
	get_parent().add_child(shot)

func _cell() -> int:
	if dead: return sheet.at("death", defeat_duration_ticks - defeat_ticks)
	match current_state:
		State.WINDUP: return sheet.at("tell1", state_ticks)
		State.CHARGE: return sheet.anims.attack1.frames[state_ticks / 5 % 3]
		State.RECOVER: return sheet.at("stagger", state_ticks)
		State.DEBRIS_VOLLEY:
			return sheet.at("tell2", state_ticks) if state_ticks <= 24 else sheet.at("attack2", (state_ticks - 25) % volley_shot_interval_ticks)
	return sheet.at("move" if absf(velocity.x) > 1 else "idle", tick)

func _draw() -> void:
	var index := _cell()
	var down := Vector2(0, 20)
	if not dead or defeat_ticks % 4 < 2 or defeat_ticks > 24:
		sheet.paint(self, index, down, facing, Color(1.8, 1.8, 1.8) if flash_ticks % 2 else Color.WHITE)
	for i in armor_plates if not dead else 0:
		_plate(i, down + sheet.offset(sheet.extra.plates[index][i], facing), 0)
	for plate: Array in loose: _plate(plate[0], plate[1], plate[3] * 0.2)
	if current_state == State.WINDUP and not dead:
		for x in [34, 42]:
			draw_polyline(PackedVector2Array([Vector2(x * facing, -7), Vector2((x + 4) * facing, -3), Vector2(x * facing, 1)]), Color("ffce52" if state_ticks % 8 < 4 else "ff5941"), 2)

func _plate(index: int, at: Vector2, angle: float) -> void:
	draw_set_transform(at.round(), angle, Vector2(facing, 1))
	draw_texture_rect_region(PLATES, Rect2(-12, -12, 24, 24), Rect2(index * 24, 0, 24, 24))
	draw_set_transform(Vector2.ZERO)
