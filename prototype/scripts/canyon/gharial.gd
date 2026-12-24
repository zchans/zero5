extends Area2D

# 铁极恒河鳄 Ferric Gharial. The states, times and boxes come from fight.js of the boss study
# (branch claude/enemy-pixel-animation-1z3rrb, art/enemies/gharial), one tick for one tick.
# He has one field. It either holds scrap on him as armour or throws it, so every attack
# ends with the field off: lamps dark, touch harmless, full damage.
#
# Everything is reckoned in the arena: x from 16 to 224, y from the floor up. The parent
# is the room, and FLOOR is the line of its floor.
signal defeated
signal health_changed(current: int, maximum: int)

const DIR := "res://assets/stages/ferric/boss/"
const SHEET := preload("res://assets/stages/ferric/boss/gharial.png")
const PROPS := preload("res://assets/stages/ferric/boss/props.png")
const FX := preload("res://assets/stages/ferric/boss/fx.png")
const POLE := preload("res://scripts/canyon/pole.gdshader")
const FLOOR := 136.0
const LEFT := 16.0
const RIGHT := 224.0
const MAX_HP := 80
const HALF := 40
const BLOCK_HP := 6
const SNOUT := 58.0
const TAIL := 44.0
const HOOK_Y := -20.0
const REST := [46, 30]
const GAP := 36  # ticks between two thrown blocks
const INTRO := 210
const HURT := {"contact": 2, "bite": 4, "chomp": 5, "fly": 2, "lane": 3, "pincer": 6}
const LOW := ["bite", "dash", "stuck", "yank", "rewind", "lock", "clamp", "weak", "daze", "chomp"]
const OPEN := ["stuck", "vent", "daze", "weak", "parried"]
const SOFT := ["stuck", "vent", "daze", "weak", "parried", "yank", "rewind", "turn", "reel", "down", "intro"]
const BOX := {
	"up": [Rect2(-13, -54, 31, 54), Rect2(-54, -44, 42, 22)],
	"low": [Rect2(-13, -37, 38, 37), Rect2(-58, -28, 46, 24)],
}
const BITE := Rect2(-56, -27, 74, 27)
const SLOT := {
	"up": [Vector2(-29, -28), Vector2(-9, -41), Vector2(-15, -13)],
	"low": [Vector2(-31, -16), Vector2(-6, -30), Vector2(-9, -11)],
}

# A pressed block of scrap. The player can stand on one that lies still.
class Block extends StaticBody2D:
	var kind := 0
	var at := Vector2.ZERO  # middle of the foot, y from the floor
	var speed := Vector2.ZERO
	var st := "idle"
	var hp := BLOCK_HP
	var age := 0
	var slot := -1
	var keep := -1
	var go := 0
	var high := false
	var side := 1
	var was := ""
	var from := Vector2.ZERO
	var to := Vector2.ZERO
	var shape := CollisionShape2D.new()

	func drop(vx: float, vy := -2.6) -> void:
		st = "fall"
		speed = Vector2(vx, vy)
		slot = -1
		hp = BLOCK_HP
		age = 0

	func box(margin := 2.0) -> Rect2:
		return Rect2(at.x - 8 + margin, FLOOR + at.y - 16 + margin, 16 - 2 * margin, 16 - 2 * margin)

# The hook on his tail, as something the sabre and the buster can hit.
class Hook extends Area2D:
	signal parried
	var side := 1
	var from := 0.0
	var out := true
	var wait := 0
	var spent := false

	func take_damage(_amount: int, _source: Vector2, kind := "hit") -> void:
		# A plain shot only rings on it.
		if out and not spent and kind != "buster":
			spent = true
			parried.emit()

var player: FeelPlayer
var data: Dictionary
var st := "intro"
var t := 0
var hp := MAX_HP
var dead := false
var facing := -1
var spot := Vector2(176, 0)
var speed := Vector2.ZERO
var flash := 0
var phase := 1
var pole := "red"
var plates := 0
var rest := 30
var walk := 0
var walked := 0.0
var ex := false
var again := false
var side := 1
var closing := 0
var last: Array[String] = []
var since := {"gather": 9, "pincer": 0}
var held := false
var mash := 0
var tick := 0
var shake := 0
var blocks: Array[Block] = []
var hook: Hook
var dice := RandomNumberGenerator.new()
var puffs: Array = []  # [clip, place, age, rise]
var log: Array[String] = []
var _shapes: Array[CollisionShape2D] = []
var _body := Node2D.new()
var _front := Node2D.new()

func _ready() -> void:
	process_physics_priority = FrameSnapshot.Phase.ENEMY
	data = JSON.parse_string(FileAccess.get_file_as_string(DIR + "gharial.json"))
	dice.seed = 5
	collision_layer = 8
	collision_mask = 0
	monitoring = false
	add_to_group("boss")
	for i in 2:
		var shape := CollisionShape2D.new()
		shape.shape = RectangleShape2D.new()
		add_child(shape)
		_shapes.append(shape)
	for start: Array in [[104.0, 0], [136.0, 1], [84.0, 2]]:
		var block := Block.new()
		block.kind = start[1]
		block.at = Vector2(start[0], 0)
		# Hazard layer as a body: the player stands on it, shots pass over it.
		block.collision_layer = 16
		block.collision_mask = 0
		block.add_to_group("one_way_platform")
		var shape := RectangleShape2D.new()
		shape.size = Vector2(16, 16)
		block.shape.shape = shape
		block.shape.one_way_collision = true
		block.position = Vector2(block.at.x, FLOOR - 8)
		block.add_child(block.shape)
		block.material = _paint()
		block.draw.connect(_draw_block.bind(block))
		add_child(block)
		blocks.append(block)
	_body.material = _paint()
	_body.draw.connect(_draw_body)
	add_child(_body)
	_front.draw.connect(_draw_front)
	_front.z_index = 2
	add_child(_front)
	_place()

func _paint() -> ShaderMaterial:
	var paint := ShaderMaterial.new()
	paint.shader = POLE
	paint.set_shader_parameter("key_dark", _rgb(data.key[0]))
	paint.set_shader_parameter("key_light", _rgb(data.key[1]))
	return paint

func _rgb(c: Array) -> Vector3:
	return Vector3(c[0], c[1], c[2]) / 255.0

func _tint(paint: ShaderMaterial, which: String, white := 0.0) -> void:
	paint.set_shader_parameter("pole_dark", _rgb(data.poles[which][0]))
	paint.set_shader_parameter("pole_light", _rgb(data.poles[which][1]))
	paint.set_shader_parameter("flash", white)

# --- boxes ------------------------------------------------------------------------------

func stance() -> String:
	return "low" if st in LOW else "up"

# Boxes are written for a boss that looks left.
func box(r: Rect2) -> Rect2:
	var x := spot.x + r.position.x if facing < 0 else spot.x - r.position.x - r.size.x
	return Rect2(Vector2(x, FLOOR + spot.y + r.position.y), r.size)

func front() -> float:
	return spot.x + facing * SNOUT

func _slot(i: int) -> Vector2:
	var o: Vector2 = SLOT[stance()][i]
	return Vector2(spot.x - o.x * facing, spot.y + o.y + 8)

func _touches(r: Rect2) -> bool:
	var sensor: Area2D = player.get_node("Hurtbox")
	var size: Vector2 = sensor.box.size
	return r.intersects(Rect2(to_local(sensor.global_position) - size / 2, size))

func _hurt(amount: int, x: float, kind: String) -> void:
	player.take_damage(amount, to_global(Vector2(x, FLOOR - 16)), kind)

func _here() -> Vector2:
	return to_local(player.global_position)

# --- damage -----------------------------------------------------------------------------

func take_damage(amount: int, source: Vector2, kind := "hit") -> void:
	if amount <= 0 or flash > 0 or dead or st in ["intro", "down"]: return
	var where := Vector2(clampf(to_local(source).x, box(BOX[stance()][0]).position.x, box(BOX[stance()][0]).end.x), to_local(source).y)
	var worn := blocks.filter(func(b: Block) -> bool: return b.st == "armor")
	if not worn.is_empty() and (to_local(source).x - spot.x) * facing > 0:
		# Armour only covers the front.
		var plate: Block = worn[0]
		for b: Block in worn:
			if absf(b.box().get_center().y - where.y) < absf(plate.box().get_center().y - where.y): plate = b
		plate.hp -= amount
		flash = 8
		_puff("clang", plate.box().get_center())
		if plate.hp <= 0: plate.drop(facing * 1.6)
		get_node("/root/SoundService").play("impact")
		return
	if kind.begins_with("buster") and st not in OPEN: amount = maxi(1, amount / 2)
	hp = maxi(0, hp - amount)
	flash = 8
	_puff("hit", where)
	health_changed.emit(hp, MAX_HP)
	if hp == 0:
		_let_go()
		_drop_hook()
		again = false
		for b in blocks:
			if b.st != "idle": b.drop((dice.randf() - 0.5) * 3)
		spot.y = 0
		dead = true
		_go("down")

func can_touch() -> bool:
	return not dead

# --- the fight --------------------------------------------------------------------------

func _go(next: String) -> void:
	st = next
	t = 0
	log.append(next)

func skip_intro() -> void:
	if st == "intro": t = INTRO

func _rest() -> void:
	rest = REST[1 if ex else 0]
	_go("stalk")

func _choose() -> String:
	if hp <= HALF and not ex: return "pincer"
	var chance := {
		"bite": 3, "hook": 3 if absf(_here().x - spot.x) > 66 else 0,
		"gather": 0 if plates else 5 if since.gather >= 2 else 1,
		"flip": 5 if plates and since.gather >= 1 else 1,
		"pincer": 4 if ex and since.pincer >= 4 else 0,
	}
	# Never three in a row.
	if last.size() > 1 and last[-1] == last[-2]: chance[last[-1]] = 0
	var total := 0
	for n: int in chance.values(): total += n
	var roll := dice.randf() * total
	for name: String in chance:
		roll -= chance[name]
		if roll < 0: return name
	return "bite"

func _begin(act: String) -> void:
	last.append(act)
	for name: String in since: since[name] += 1
	if since.has(act): since[act] = 0
	if act == "pincer":
		ex = true
		phase = 2
	if act == "bite": again = ex
	if _here().x != spot.x: facing = 1 if _here().x > spot.x else -1
	_go("roar" if act == "pincer" else act)

func _physics_process(_delta: float) -> void:
	tick += 1
	t += 1
	flash = maxi(0, flash - 1)
	shake = maxi(0, shake - 1)
	plates = blocks.filter(func(b: Block) -> bool: return b.st == "armor").size()
	for puff: Array in puffs:
		puff[2] += 1
		puff[1].y += puff[3]
	puffs = puffs.filter(func(p: Array) -> bool: return _clip_cell(p[0], p[2]) >= 0)
	if player.death_ticks:
		_let_go()
	elif held:
		_struggle()
	_step()
	for b in blocks: _step_block(b)
	if not held: _touch()
	_place()

func _touch() -> void:
	if st == "dash" or st == "clamp":
		if _touches(box(BITE)): _hurt(HURT.bite if st == "dash" else HURT.pincer, spot.x, st)
	elif st not in SOFT:
		var r: Rect2 = BOX[stance()][0]
		if _touches(box(Rect2(r.position + Vector2(5, 6), r.size - Vector2(10, 6)))): _hurt(HURT.contact, spot.x, "contact")

func _step() -> void:
	match st:
		"intro":
			if t >= INTRO: _rest()
		"stalk":
			var away := _here().x - spot.x
			if away * facing < 0:
				rest = maxi(rest, 10)
				_go("turn")
				return
			walk = 1 if absf(away) > 98 else -1 if absf(away) < 72 else 0
			var x := clampf(spot.x + facing * walk * 0.5, LEFT + TAIL, RIGHT - TAIL)
			walked += (x - spot.x) * facing
			spot.x = x
			rest -= 1
			if rest <= 0: _begin(_choose())
		"turn":
			if t >= 8:
				facing *= -1
				_go("stalk")
		# 1. Bite: runs until the jaws clamp the wall magnet, and stays there.
		"bite", "rewind":
			if t == 1: get_node("/root/SoundService").play("alarm")
			if t >= 24:
				_go("dash")
				_puff("dust", Vector2(spot.x - facing * 18, FLOOR))
		"dash":
			spot.x += facing * 3.75
			if t % 5 == 0: _puff("dust", Vector2(spot.x - facing * 14, FLOOR))
			if front() <= LEFT or front() >= RIGHT:
				spot.x = LEFT + SNOUT if facing < 0 else RIGHT - SNOUT
				_slam(Vector2(front(), FLOOR - 14))
				if again:
					again = false
					facing *= -1
					spot.x = clampf(spot.x, LEFT + TAIL, RIGHT - TAIL)
					_go("rewind")
				else: _go("stuck")
		"stuck":
			if t >= 64: _go("yank")
		"yank":
			spot.x -= facing * 0.8
			if t >= 10: _rest()
		# 2. Hook: a catch is a drag, not a wound. Mash to break it, hit it to parry.
		"hook":
			if t == 1: get_node("/root/SoundService").play("alarm")
			if t >= 22:
				_cast()
				_go("cast")
		"cast": _step_hook()
		"reel":
			if t >= 18: _rest()
		"parried":
			if t >= 48: _rest()
		"chomp":
			if t == 16:
				var caught := held
				_let_go()
				if caught or _touches(box(Rect2(-62, -34, 54, 34))): _hurt(HURT.chomp, spot.x, "chomp")
				_puff("clang", Vector2(spot.x + facing * 48, FLOOR - 20))
			if t >= 30: _rest()
		# 3. Gather: every plate has to cross the room to reach him.
		"gather":
			if t == 1:
				var free := blocks.filter(func(b: Block) -> bool: return b.st != "armor")
				free.sort_custom(func(a: Block, b: Block) -> bool: return absf(a.at.x - spot.x) < absf(b.at.x - spot.x))
				for i in free.size():
					free[i].slot = [2, 0, 1][i]
					free[i].go = i * 9
			for b in blocks:
				if b.st in ["idle", "fall"] and b.slot >= 0 and t - 20 >= b.go:
					b.st = "fly"
					b.age = 0
			# A plate knocked off meanwhile is not waited for.
			if t > 20 and blocks.all(func(b: Block) -> bool: return b.st == "armor" or b.slot < 0):
				closing += 1
				if closing >= 14:
					closing = 0
					_rest()
			else: closing = 0
		# 4. Flip: the field that throws the scrap is the field that held it.
		"flip":
			if t == 1: _load_lanes()
			if t >= 26:
				_go("slam")
				_slam(Vector2(spot.x + facing * 22, FLOOR - 2))
		"slam":
			if t >= 10: _go("vent")
		"vent":
			if t % 8 == 0: _puff("steam", Vector2(spot.x - facing * 4, FLOOR - 48), -0.4)
			if t >= 60 + GAP * 2 and not blocks.any(func(b: Block) -> bool: return b.st in ["charge", "lane"]): _rest()
		# 5. Pincer, from half his health: he is one jaw, the scrap is the other.
		"roar":
			if t == 1:
				pole = "hot"
				side = 1 if spot.x > 120 else -1
				get_node("/root/SoundService").play("alarm")
			if t >= 34:
				speed = Vector2(((RIGHT - TAIL if side > 0 else LEFT + TAIL) - spot.x) / 34.0, -4.25)
				for i in blocks.size():
					var b := blocks[i]
					b.st = "stack"
					b.from = b.at
					b.to = Vector2(LEFT + 8 if side > 0 else RIGHT - 8, -16 * i)
					b.age = 0
					b.slot = -1
					b.hp = BLOCK_HP
				_go("leap")
		"leap":
			spot += speed
			speed.y += 0.25
			if t >= 34:
				spot.y = 0
				facing = -side
				_go("lock")
				_slam(Vector2(spot.x, FLOOR - 2))
		"lock":
			if t >= 32:
				for b in blocks:
					if b.st == "stack":
						b.st = "slide"
						b.speed.x = side * 3.75
				_go("clamp")
		"clamp":
			spot.x += facing * 3.75
			var pile := blocks.filter(func(b: Block) -> bool: return b.st == "slide")
			if pile.is_empty() or (front() - pile[0].at.x) * facing >= -8:
				shake = 16
				for i in 4: _puff("blast", Vector2(front() + [0, -14, 12, 2][i], FLOOR - 22 + [0, 8, 4, -14][i]))
				for i in blocks.size(): blocks[i].drop(-facing * (i - 1) * 1.7 + facing * 0.8, -3.4 - i * 0.4)
				get_node("/root/SoundService").play("death")
				_go("daze")
		"daze":
			if t >= 112: _rest()
		"weak":
			if t >= 90: _rest()
		"down":
			if t % 9 == 1 and t < 100:
				shake = 5
				_puff("blast", Vector2(spot.x + (dice.randf() - 0.5) * 50, FLOOR - 6 - dice.randf() * 44))
			if t == 150: defeated.emit()
	if pole == "hot" and st not in ["roar", "leap", "lock", "clamp"]: pole = "red"

func _slam(at: Vector2) -> void:
	shake = 8
	_puff("dust", at)
	get_node("/root/SoundService").play("impact")

func _load_lanes() -> void:
	pole = "blue" if pole == "red" else "red"
	var wall := LEFT if facing < 0 else RIGHT
	var row := blocks.duplicate()
	row.sort_custom(func(a: Block, b: Block) -> bool:
		if (a.st == "armor") != (b.st == "armor"): return b.st == "armor"
		return absf(a.at.x - wall) < absf(b.at.x - wall))
	for i in row.size():
		var b: Block = row[i]
		b.was = "armor" if b.st == "armor" else "idle"
		b.keep = b.slot
		b.st = "charge"
		b.go = 26 + i * GAP
		b.high = i == 1
		b.side = facing
		b.age = 0
		b.speed = Vector2.ZERO

func _step_block(b: Block) -> void:
	b.age += 1
	var harm := 0
	match b.st:
		"fall":
			b.at += b.speed
			b.speed.y += 0.25
			if b.at.x < LEFT + 8 or b.at.x > RIGHT - 8:
				b.at.x = clampf(b.at.x, LEFT + 8, RIGHT - 8)
				b.speed.x *= -0.5
			if b.at.y >= 0:
				b.at.y = 0
				if b.speed.y > 1.5: b.speed *= Vector2(0.6, -0.35)
				else:
					b.speed = Vector2.ZERO
					b.st = "idle"
		"fly":
			var goal := _slot(b.slot)
			if absf(goal.x - b.at.x) > 30: goal.y = 0
			var pace := minf(4.2, 0.6 + b.age * 0.22)
			if st != "gather": b.drop(0)
			elif b.at.distance_to(goal) <= pace and goal == _slot(b.slot):
				b.st = "armor"
				b.hp = BLOCK_HP
				_puff("clang", b.box().get_center())
			else: b.at = b.at.move_toward(goal, pace)
			harm = HURT.fly
		"armor": b.at = _slot(b.slot)
		"charge":
			# Waits for its turn, then takes its lane.
			if b.was == "armor": b.at = _slot(b.keep)
			else: b.at.y = maxf(b.at.y - 0.5, -3 + (1 if b.age % 6 > 2 else 0))
			if b.age > b.go:
				b.st = "lane"
				b.age = 0
				if b.was == "armor": b.at.x = spot.x + facing * 26
				_puff("arc", b.box().get_center())
		"lane":
			b.at.y += clampf((-35.0 if b.high else 0.0) - b.at.y, -4, 4)
			b.at.x += b.side * 3
			harm = HURT.lane
			if b.at.x < LEFT + 8 or b.at.x > RIGHT - 8:
				b.at.x = clampf(b.at.x, LEFT + 8, RIGHT - 8)
				_puff("clang", b.box().get_center())
				harm = 0
				b.drop(-b.side * 0.7, -1)
		"stack":
			var f := minf(1, b.age / 26.0)
			b.at = b.from.lerp(b.to, f) - Vector2(0, sin(f * PI) * 46)
			if st == "lock": harm = HURT.pincer
		"slide":
			b.at.x += b.speed.x
			harm = HURT.pincer
	if harm and not held and _touches(b.box()): _hurt(harm, b.at.x, "scrap")

# --- hook -------------------------------------------------------------------------------

func _cast() -> void:
	hook = Hook.new()
	hook.side = facing
	hook.from = spot.x
	hook.position = Vector2(spot.x + facing * 34, FLOOR + HOOK_Y)
	hook.collision_layer = 8
	hook.collision_mask = 0
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	(shape.shape as RectangleShape2D).size = Vector2(14, 12)
	hook.add_child(shape)
	hook.parried.connect(_parry)
	add_child(hook)

func _parry() -> void:
	_puff("parry", hook.position)
	_drop_hook()
	hp = maxi(1, hp - 1)
	health_changed.emit(hp, MAX_HP)
	_go("parried")

func _drop_hook() -> void:
	if hook: hook.queue_free()
	hook = null

func _step_hook() -> void:
	if not hook:
		_go("reel")
		return
	if hook.wait: hook.wait -= 1
	elif hook.out:
		hook.position.x += hook.side * 4.5
		if absf(hook.position.x - hook.from) >= 132 or hook.position.x < LEFT + 6 or hook.position.x > RIGHT - 6:
			hook.out = false
			hook.wait = 4
		elif not player.invulnerable_ticks and not player.interaction_locked and _touches(Rect2(hook.position - Vector2(7, 6), Vector2(14, 12))):
			hook.out = false
			hook.wait = 3
			held = true
			mash = 0
			player.cancel_weapon_state_for_equipment_change()
			player.interaction_locked = true
			_puff("clang", hook.position)
	else:
		hook.position.x -= hook.side * 5
		var left := (hook.position.x - spot.x) * hook.side
		if held:
			var foot := minf(FLOOR - 15, _here().y + 2)
			player.global_position = to_global(Vector2(clampf(hook.position.x, LEFT + 8, RIGHT - 8), foot))
			if left <= 46:
				_drop_hook()
				_go("chomp")
				return
		if left <= 34:
			_drop_hook()
			_go("reel")

func _struggle() -> void:
	var inputs: FrameSnapshot = get_node("/root/FrameInput")
	for action: StringName in [&"jump", &"dash", &"main_attack", &"sub_attack"]:
		if inputs.pressed(action):
			mash += 1
			_puff("spark", _here())
			break
	if mash >= 3:
		_let_go()
		player.invulnerable_ticks = 26
		player.velocity = Vector2(0, -180)

func _let_go() -> void:
	if held: player.interaction_locked = false
	held = false

# --- picture ----------------------------------------------------------------------------

func _place() -> void:
	var now: Array = BOX[stance()]
	for i in 2:
		var r := box(now[i])
		(_shapes[i].shape as RectangleShape2D).size = r.size
		_shapes[i].position = r.get_center()
	collision_layer = 0 if dead else 8
	var white := 0.55 if flash > 5 else 0.0
	var field := "dead" if st in OPEN or dead else pole
	_tint(_body.material, field, white if plates == 0 else 0.0)
	_body.queue_redraw()
	_front.queue_redraw()
	for b in blocks:
		b.position = Vector2(b.at.x, FLOOR + b.at.y - 8)
		b.shape.disabled = b.st != "idle"
		b.z_index = 1 if b.st == "armor" or b.st == "charge" and b.was == "armor" else 0
		_tint(b.material, "hot" if b.st in ["stack", "slide"] else pole if b.st in ["charge", "lane"] else field)
		b.queue_redraw()

func _cell(sheet: Dictionary, index: int) -> Rect2:
	var size := Vector2(sheet.cell[0], sheet.cell[1])
	return Rect2(Vector2(index % int(sheet.columns), index / int(sheet.columns)) * size, size)

func _blit(on: CanvasItem, texture: Texture2D, sheet: Dictionary, index: int, at: Vector2, flip := false) -> void:
	on.draw_set_transform(at.round(), 0, Vector2(-1 if flip else 1, 1))
	on.draw_texture_rect_region(texture, Rect2(-Vector2(sheet.origin[0], sheet.origin[1]), Vector2(sheet.cell[0], sheet.cell[1])), _cell(sheet, index))
	on.draw_set_transform(Vector2.ZERO)

func _motion(name: String, at: int) -> int:
	var steps: Array = data.boss.motions[name][1]
	var total := 0
	for s: Array in steps: total += int(s[1])
	at = at % total if data.boss.motions[name][0] else mini(at, total - 1)
	for s: Array in steps:
		at -= int(s[1])
		if at < 0: return int(s[0])
	return int(steps[-1][0])

func _pose() -> int:
	if st == "stalk":
		if walk: return int(data.boss.motions.walk[1][posmod(floori(walked / 4), 6)][0])
		return _motion("idle", tick)
	if st == "gather" and closing: return _motion("seal", closing)
	return _motion(st, maxi(0, t - 1))

func _prop(name: String) -> int:
	return data.props.names.find(name)

func _draw_body() -> void:
	# Wall magnets light up for the jaw that is about to clamp them.
	var both := st in ["lock", "clamp", "leap", "roar"]
	var one := st in ["bite", "dash", "stuck", "rewind", "flip", "slam"]
	for d in [-1, 1]:
		_blit(_body, PROPS, data.props, _prop("rail1" if both or one and d == facing else "rail0"), Vector2(13 if d < 0 else 227, FLOOR), d < 0)
	_blit(_body, SHEET, data.boss, _pose(), Vector2(spot.x, FLOOR + spot.y), facing > 0)
	if hook:
		var tail: Array = data.boss.tail[_pose()]
		var a := Vector2(spot.x + tail[0] * -facing, FLOOR + spot.y + tail[1])
		var b := Vector2(hook.position.x - hook.side * 6, hook.position.y)
		var links := maxi(2, roundi(a.distance_to(b) / 4.5))
		for i in links + 1:
			var f := i / float(links)
			_blit(_body, PROPS, data.props, _prop("link%d" % (i % 2)), Vector2(lerpf(a.x, b.x, f), a.y + (b.y - a.y) * f * (2 - f)))
		_blit(_body, PROPS, data.props, _prop("hook"), hook.position, hook.side > 0)

func _draw_block(b: Block) -> void:
	var live: bool = b.st not in ["idle", "fall"] or st == "gather" and b.slot >= 0
	var look := "scrap" if not live else "torn" if b.st == "armor" and b.hp <= 2 else "worn" if b.st == "armor" and b.hp < BLOCK_HP else "live"
	var shiver := 1 if b.st in ["charge", "stack"] and tick % 4 >= 2 else 0
	b.draw_set_transform(Vector2(shiver, 8))
	b.draw_texture_rect_region(PROPS, Rect2(-Vector2(data.props.origin[0], data.props.origin[1]), Vector2(24, 48)), _cell(data.props, _prop(look + str(b.kind))))
	b.draw_set_transform(Vector2.ZERO)

# Direction is told by moving arrows, never by colour alone.
func _arrows(a: float, b: float, y: float, d: int, colour: Color) -> void:
	var run := tick / 2 % 12
	var x := minf(a, b) + (run if d > 0 else 12 - run)
	while x < maxf(a, b) - 3:
		for i in 3:
			var e := roundf(x) + (i if d > 0 else 3 - i)
			_front.draw_rect(Rect2(e, y - 3 + i, 2, 1), colour)
			_front.draw_rect(Rect2(e, y + 2 - i, 2, 1), colour)
		x += 12

func _colour(which: String) -> Color:
	var c: Array = data.poles[which][1]
	return Color8(int(c[0]), int(c[1]), int(c[2]))

func _draw_front() -> void:
	var live := _colour(pole)
	var wall := LEFT + 8 if facing < 0 else RIGHT - 8
	if st in ["bite", "rewind"]: _arrows(front(), wall, FLOOR - 14, facing, live)
	if st == "hook": _arrows(spot.x + facing * 50, clampf(spot.x + facing * 132, LEFT + 8, RIGHT - 8), FLOOR + HOOK_Y, -facing, live)
	if st in ["flip", "slam", "vent"]:
		var row := blocks.filter(func(b: Block) -> bool: return b.st == "charge")
		row.sort_custom(func(a: Block, b: Block) -> bool: return a.go < b.go)
		if not row.is_empty():
			var b: Block = row[0]
			_arrows(spot.x + facing * 30 if b.was == "armor" else b.at.x + b.side * 10, LEFT + 8 if b.side < 0 else RIGHT - 8, FLOOR - (43 if b.high else 8), b.side, live)
	if st == "lock":
		var pile := LEFT + 18 if side > 0 else RIGHT - 18
		var middle := (front() + pile) / 2
		_arrows(front(), middle, FLOOR - 14, facing, live)
		_arrows(middle, pile, FLOOR - 14, -facing, live)
		_arrows(middle, pile, FLOOR - 38, -facing, live)
	if st == "down" and t > 60:
		_blit(_front, FX, data.fx, int(data.fx.clips.core[tick / 12 % 2][0]), Vector2(spot.x + facing * 6, FLOOR - 24 - minf(1, (t - 60) / 60.0) * 34))
	for puff: Array in puffs:
		_blit(_front, FX, data.fx, _clip_cell(puff[0], puff[2]), puff[1])

func _puff(clip: String, at: Vector2, rise := 0.0) -> void:
	puffs.append([clip, at, 0, rise])

func _clip_cell(clip: String, age: int) -> int:
	for step: Array in data.fx.clips[clip]:
		age -= int(step[1])
		if age < 0: return int(step[0])
	return -1
