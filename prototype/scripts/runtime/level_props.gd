extends RefCounted

# ED13: interactive props, hazards, pickups, switches, terminals and checkpoints
# for exported levels and EXT01 stage zones. Holds the single source of truth for
# mapping editor fields to runtime components, synchronizing conveyor visuals with
# physical velocity, and isolating checkpoint persistence from user://checkpoint.json.

const Belt := preload("res://scripts/runtime/factory_belt.gd")

const ISOLATED_SAVE_DIR := "user://level_props"
const SAVE_VERSION := 1

const TERRAIN := {
	"ladder": "H",
	"belt_left": "<",
	"belt_right": ">",
	"spikes": "^",
	"pit": "x",
}

const DIRECTIONS := {"left": -1, "right": 1}
const EFFECTS := {
	"water": EnvironmentArea.Kind.WATER,
	"damage": EnvironmentArea.Kind.DAMAGE,
	"spikes": EnvironmentArea.Kind.SPIKES,
	"void": EnvironmentArea.Kind.VOID,
}
const PICKUP_ITEMS := {
	"health": SupplyPickup.Kind.HEALTH,
	"crystal": SupplyPickup.Kind.CRYSTAL,
}
const POLARITIES := {"red": 1, "blue": -1}

# Rectangle kinds: [min_width, fixed_height (0 means variable > 0)].
const RECT_KINDS := {
	"ladder": [16, 0],
	"conveyor": [16, 16],
	"moving_platform": [16, 8],
	"hazard_area": [8, 0],
	"polarity_anchor": [16, 12],
}

# Property specs for level_builder.gd.
# Formats: Dictionary (string enum), [TYPE_BOOL], [TYPE_STRING], [TYPE_INT/FLOAT, min, max].
const KINDS := {
	"ladder": {
		"top_step": [TYPE_BOOL],
	},
	"conveyor": {
		"direction": DIRECTIONS,
		"speed": [TYPE_FLOAT, 1.0, 240.0],
		"one_way": [TYPE_BOOL],
	},
	"moving_platform": {
		"travel_x": [TYPE_INT, -1024, 1024],
		"travel_y": [TYPE_INT, -1024, 1024],
		"speed": [TYPE_FLOAT, 1.0, 300.0],
	},
	"hazard_area": {
		"effect": EFFECTS,
		"damage": [TYPE_INT, 1, 32],
	},
	"pickup": {
		"item": PICKUP_ITEMS,
		"amount": [TYPE_INT, 1, 32],
		"persist": [TYPE_BOOL],
	},
	"breakable": {
		"hp": [TYPE_INT, 1, 64],
		"drop_health": [TYPE_INT, 0, 32],
	},
	"polarity_switch": {
		"polarity": POLARITIES,
		"cooldown": [TYPE_INT, 1, 120],
		"target": [TYPE_STRING],
	},
	"polarity_anchor": {
		"red_x": [TYPE_INT, -512, 512],
		"red_y": [TYPE_INT, -512, 512],
		"blue_x": [TYPE_INT, -512, 512],
		"blue_y": [TYPE_INT, -512, 512],
		"speed": [TYPE_FLOAT, 1.0, 600.0],
		"polarity": POLARITIES,
		"snap_to_start": [TYPE_BOOL],
	},
	"terminal": {
		"title": [TYPE_STRING],
		"message": [TYPE_STRING],
		"radius": [TYPE_FLOAT, 8.0, 120.0],
		"teleport": [TYPE_BOOL],
		"dest_x": [TYPE_INT, 0, 16384],
		"dest_y": [TYPE_INT, 0, 16384],
	},
	"checkpoint": {
		"spawn_dx": [TYPE_INT, -240, 240],
		"spawn_dy": [TYPE_INT, -160, 160],
		"one_shot": [TYPE_BOOL],
	},
}

# Animated visual for an object-placed bidirectional conveyor. Uses the exact
# same tick-to-pixel travel formula and direction lights as FactoryBelt so visual
# motion and physical constant_linear_velocity.x never diverge.
class ConveyorStrip extends RefCounted:
	var id: String
	var rect: Rect2
	var body: StaticBody2D
	var travel := 0
	var direction := 1
	var on_screen := false

	func _init(prop_id: String, bounds: Rect2, floor_body: StaticBody2D) -> void:
		id = prop_id
		rect = bounds
		body = floor_body
		direction = int(signf(floor_body.constant_linear_velocity.x))

	func advance(tick: int, view: Rect2) -> bool:
		var next := roundi(tick * body.constant_linear_velocity.x / Engine.physics_ticks_per_second)
		var shown := view.intersects(rect)
		var changed := shown != on_screen or (shown and travel != next)
		on_screen = shown
		travel = next
		return changed

	func draw(canvas: CanvasItem) -> void:
		if not on_screen:
			return
		var p := rect.position
		var width := int(rect.size.x)
		var height := int(rect.size.y)
		canvas.draw_rect(rect, Belt.SHADE)
		canvas.draw_rect(Rect2(p.x, p.y, width, 5), Belt.STEEL)
		canvas.draw_rect(Rect2(p.x, p.y + height - 3, width, 3), Belt.INK)
		# Moving tread slats clipped to the belt interior.
		for x in range(posmod(travel, Belt.TREAD) - Belt.TREAD, width, Belt.TREAD):
			var slat := Rect2(x, 0, 4, 5).intersection(Rect2(2, 0, maxf(0, width - 4), 5))
			if slat.has_area():
				canvas.draw_rect(Rect2(p + slat.position, slat.size), Color("7976a2"))
		# Direction chevrons matching signed velocity.
		for x in range(posmod(travel, Belt.MARK_SPACING) - Belt.MARK_SPACING, width + 5, Belt.MARK_SPACING):
			for y in range(-2, 3):
				var column := x + direction * (1 - absi(y))
				_light(canvas, column - 4 * direction, y, Color("54999e"))
				_light(canvas, column, y, Belt.LIGHT)
		# Rotating end rollers.
		var rim: Vector2 = Belt.RIM[posmod(travel, Belt.RIM.size())]
		var centers: Array[Vector2] = [p + Vector2(4, 10)]
		if width >= 16:
			centers.append(p + Vector2(width - 5, 10))
		for center in centers:
			canvas.draw_rect(Rect2(center - Vector2(3, 1), Vector2(7, 3)), Belt.SHADE)
			canvas.draw_rect(Rect2(center - Vector2(1, 3), Vector2(3, 7)), Belt.SHADE)
			canvas.draw_rect(Rect2(center - Vector2(2, 2), Vector2(5, 5)), Belt.INK)
			canvas.draw_rect(Rect2(center + rim, Vector2.ONE), Belt.LIGHT)
			canvas.draw_rect(Rect2(center - rim, Vector2.ONE), Belt.STEEL)
			canvas.draw_rect(Rect2(center, Vector2.ONE), Color("e6deee"))

	func _light(canvas: CanvasItem, x: int, y: int, color: Color) -> void:
		if x < 8 or x + 2 > rect.size.x - 8:
			return
		var p := rect.position + Vector2(x, 6 + y)
		canvas.draw_rect(Rect2(p + Vector2.DOWN, Vector2(2, 1)), Belt.INK)
		canvas.draw_rect(Rect2(p, Vector2(2, 1)), color)


# --- Static conversion & validation helpers -----------------------------------

static func is_prop_kind(kind: String) -> bool:
	return KINDS.has(kind)

static func is_rect_kind(kind: String) -> bool:
	return RECT_KINDS.has(kind)

static func check_shape(item: Dictionary) -> String:
	var kind: String = item.kind
	var want_rect := RECT_KINDS.has(kind)
	if want_rect != item.has("size"):
		return "缺少 size" if want_rect else "%s 是一个点，不能有 size" % kind
	if want_rect:
		var limits: Array = RECT_KINDS[kind]
		if item.size.x < limits[0]:
			return "%s 的宽至少为 %d，现在是 %d" % [kind, limits[0], item.size.x]
		if limits[1] > 0 and item.size.y != limits[1]:
			return "%s 的高固定为 %d，现在是 %d" % [kind, limits[1], item.size.y]
		if item.size.y <= 0:
			return "%s 的高要大于 0，现在是 %d" % [kind, item.size.y]
	return ""

static func from_object(item: Dictionary) -> Dictionary:
	var prop := {
		"id": item.id,
		"kind": item.kind,
		"at": Vector2(item.at),
	}
	if item.has("size"):
		prop["size"] = Vector2(item.size)
	var p: Dictionary = item.properties
	match item.kind:
		"ladder":
			prop["top_step"] = bool(p.top_step)
		"conveyor":
			prop["direction"] = p.direction
			prop["speed"] = float(p.speed)
			prop["one_way"] = bool(p.one_way)
		"moving_platform":
			prop["travel"] = Vector2(p.travel_x, p.travel_y)
			prop["speed"] = float(p.speed)
		"hazard_area":
			prop["effect"] = p.effect
			prop["damage"] = int(p.damage)
		"pickup":
			prop["item"] = p.item
			prop["amount"] = int(p.amount)
			prop["persist"] = bool(p.persist)
		"breakable":
			prop["hp"] = int(p.hp)
			prop["drop_health"] = int(p.drop_health)
		"polarity_switch":
			prop["polarity"] = p.polarity
			prop["cooldown"] = int(p.cooldown)
			prop["target"] = p.target
		"polarity_anchor":
			prop["red_offset"] = Vector2(p.red_x, p.red_y)
			prop["blue_offset"] = Vector2(p.blue_x, p.blue_y)
			prop["speed"] = float(p.speed)
			prop["polarity"] = p.polarity
			prop["snap_to_start"] = bool(p.snap_to_start)
		"terminal":
			prop["title"] = p.title
			prop["message"] = p.message
			prop["radius"] = float(p.radius)
			prop["teleport"] = bool(p.teleport)
			prop["dest"] = Vector2(p.dest_x, p.dest_y)
		"checkpoint":
			prop["spawn_offset"] = Vector2(p.spawn_dx, p.spawn_dy)
			prop["one_shot"] = bool(p.one_shot)
	return prop

static func has_ladder(props: Array) -> bool:
	for prop in props:
		if prop is Dictionary and prop.get("kind") == "ladder":
			return true
	return false

static func validate_prop(prop: Variant, area: Rect2) -> String:
	if not prop is Dictionary:
		return "prop must be a Dictionary"
	var kind: Variant = prop.get("kind")
	if not kind is String or not KINDS.has(kind):
		return "prop unknown kind %s" % [kind]
	var id: Variant = prop.get("id", "")
	if not id is String:
		return "prop id must be a String"
	var at: Variant = prop.get("at")
	if not at is Vector2 or not area.has_point(at):
		return "prop %s outside the zone" % [id if id else kind]
	if RECT_KINDS.has(kind):
		var sz: Variant = prop.get("size")
		var limits: Array = RECT_KINDS[kind]
		if not sz is Vector2 or sz.x < limits[0] or sz.y <= 0 or (limits[1] > 0 and sz.y != limits[1]):
			return "prop %s bad size %s" % [id if id else kind, sz]
		if not area.has_point(at + sz - Vector2.ONE):
			return "prop %s rect outside the zone" % [id if id else kind]
	match kind:
		"conveyor":
			if not DIRECTIONS.has(prop.get("direction", "right")):
				return "prop %s bad direction" % [id if id else kind]
			var spd: Variant = prop.get("speed", 36.0)
			if not _is_num(spd) or spd < 1.0 or spd > 240.0:
				return "prop %s bad speed" % [id if id else kind]
		"moving_platform":
			var tr: Variant = prop.get("travel", Vector2(64, 0))
			var spd: Variant = prop.get("speed", 40.0)
			if not tr is Vector2 or not _is_num(spd) or spd < 1.0 or spd > 300.0:
				return "prop %s bad moving_platform" % [id if id else kind]
		"hazard_area":
			if not EFFECTS.has(prop.get("effect", "spikes")):
				return "prop %s bad effect" % [id if id else kind]
			var dmg: Variant = prop.get("damage", 3)
			if not dmg is int or dmg < 1 or dmg > 32:
				return "prop %s bad damage" % [id if id else kind]
		"pickup":
			if not PICKUP_ITEMS.has(prop.get("item", "health")):
				return "prop %s bad item" % [id if id else kind]
			var amt: Variant = prop.get("amount", 4)
			if not amt is int or amt < 1 or amt > 32:
				return "prop %s bad amount" % [id if id else kind]
		"breakable":
			var hp: Variant = prop.get("hp", 4)
			var drop: Variant = prop.get("drop_health", 4)
			if not hp is int or hp < 1 or not drop is int or drop < 0:
				return "prop %s bad breakable" % [id if id else kind]
		"polarity_switch":
			if not POLARITIES.has(prop.get("polarity", "red")):
				return "prop %s bad polarity" % [id if id else kind]
			var cd: Variant = prop.get("cooldown", 12)
			if not cd is int or cd < 1 or cd > 120:
				return "prop %s bad cooldown" % [id if id else kind]
		"polarity_anchor":
			if not POLARITIES.has(prop.get("polarity", "red")):
				return "prop %s bad polarity" % [id if id else kind]
			var spd: Variant = prop.get("speed", 96.0)
			if not _is_num(spd) or spd < 1.0 or spd > 600.0:
				return "prop %s bad speed" % [id if id else kind]
		"terminal":
			var rad: Variant = prop.get("radius", 23.0)
			if not _is_num(rad) or rad < 8.0 or rad > 120.0:
				return "prop %s bad radius" % [id if id else kind]
	return ""

static func _is_num(v: Variant) -> bool:
	return v is int or v is float

static func _unescape_message(text: String) -> String:
	return text.replace("\\n", "\n")

static func _safe_name(text: String) -> String:
	var out := ""
	for i in text.length():
		var c := text[i]
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c in ["-", "_"]:
			out += c
		elif c >= "A" and c <= "Z":
			out += c.to_lower()
		else:
			out += "_"
	return out if out else "stage"

static func _solid(stage: Node2D, rect: Rect2, one_way := false) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.position = rect.get_center()
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	var col := CollisionShape2D.new()
	col.shape = shape
	col.one_way_collision = one_way
	if one_way:
		body.add_to_group("one_way_platform")
	body.add_child(col)
	stage.add_child(body)
	return body


# --- Per-stage runtime state and isolated checkpoint persistence --------------

var save_path := ""
var active := false
var zone_id := ""
var active_checkpoint := ""
var respawn_override: Variant = null  # Vector2 (player center) or null
var saved_tank := 0
var saved_crystals := 0
var saved_pickups := {}       # id -> true (persist=true pickups collected before checkpoint)
var saved_breakables := {}    # id -> true (crates broken before checkpoint)
var saved_checkpoints := {}   # id -> true (one-shot checkpoints activated)
var saved_polarities := {}    # id -> int (1/-1)

var _session_pickups := {}    # id -> persist bool (collected since last checkpoint)
var _session_breakables := {} # id -> true (broken since last checkpoint)
var _session_polarities := {} # id -> int

var belts: Array[ConveyorStrip] = []
var nodes_by_id := {}
var _anchors := {}            # id -> PolarityAnchor
var _switches: Array[Dictionary] = []  # {"id": String, "node": PolaritySwitch, "target": String}
var _canvas: Node2D
var _session: Node
var _initial_saved := false
var _initial_tank := 0
var _initial_crystals := 0

func bind_session(session: Node, route_title := "") -> void:
	_session = session
	if not save_path:
		save_path = "%s/%s.checkpoint.json" % [ISOLATED_SAVE_DIR, _safe_name(route_title)]

func begin_zone(zone_spec: RefCounted, is_retry: bool) -> void:
	belts.clear()
	nodes_by_id.clear()
	_anchors.clear()
	_switches.clear()
	_canvas = null

	var zone_props: Array = zone_spec.props
	var spec_id: String = zone_spec.id
	var has_props: bool = not zone_props.is_empty()
	if not has_props and not active:
		return

	if not _initial_saved and _session != null:
		_initial_saved = true
		_initial_tank = int(_session.tank_energy)
		_initial_crystals = int(_session.crystals)

	if is_retry and spec_id == zone_id:
		# Retry in the same zone: restore snapshot from last checkpoint (or zone entry).
		_session_pickups.clear()
		_session_breakables.clear()
		_session_polarities.clear()
		if _session != null:
			_session.tank_energy = saved_tank
			_session.crystals = saved_crystals
	else:
		# Entering a new zone (or first entry): clear previous zone's checkpoint state.
		var entering_new: bool = zone_id != "" and spec_id != zone_id
		zone_id = spec_id
		active_checkpoint = ""
		respawn_override = null
		# Rooms can be left and entered again: what is only there once stays taken.
		for id: String in _session_pickups:
			if _session_pickups[id]: saved_pickups[id] = true
		saved_breakables.clear()
		saved_checkpoints.clear()
		saved_polarities.clear()
		_session_pickups.clear()
		_session_breakables.clear()
		_session_polarities.clear()
		if _session != null:
			saved_tank = int(_session.tank_energy)
			saved_crystals = int(_session.crystals)
		if entering_new and active:
			_write_isolated_save(zone_spec.spawn - Vector2(0, 15))
		active = has_props

func build(world: Node2D, zone_spec: RefCounted) -> void:
	if zone_spec.props.is_empty():
		return
	active = true
	var conveyor_specs: Array[Dictionary] = []
	var switch_specs: Array[Dictionary] = []
	var index := 0
	for raw in zone_spec.props:
		index += 1
		var prop: Dictionary = raw
		var id: String = prop.get("id", "")
		if not id:
			id = "%s.prop-%d" % [zone_spec.id, index]
		var kind: String = prop.kind
		var at: Vector2 = prop.at
		var sz: Vector2 = prop.get("size", Vector2.ZERO)
		match kind:
			"ladder":
				var ladder := ClimbLadder.new()
				ladder.position = Vector2(at.x + sz.x * 0.5, at.y)
				ladder.width = sz.x
				ladder.height = sz.y
				world.add_child(ladder)
				nodes_by_id[id] = ladder
				if prop.get("top_step", true):
					_solid(world, Rect2(at.x, at.y, sz.x, 4), true)
			"conveyor":
				conveyor_specs.append({"id": id, "prop": prop})
			"moving_platform":
				var plat := MovingPlatform.new()
				plat.platform_size = sz
				plat.travel = prop.get("travel", Vector2(64, 0))
				plat.speed = float(prop.get("speed", 40.0))
				plat.position = at + sz * 0.5
				world.add_child(plat)
				nodes_by_id[id] = plat
			"hazard_area":
				var area := EnvironmentArea.new()
				area.kind = EFFECTS[prop.get("effect", "spikes")]
				area.area_size = sz
				area.damage = int(prop.get("damage", 3))
				area.position = at + sz * 0.5
				world.add_child(area)
				nodes_by_id[id] = area
			"pickup":
				if saved_pickups.has(id):
					continue
				var pickup := SupplyPickup.new()
				pickup.kind = PICKUP_ITEMS[prop.get("item", "health")]
				pickup.amount = int(prop.get("amount", 4))
				pickup.position = at
				var persist := bool(prop.get("persist", false))
				pickup.picked.connect(_on_pickup_picked.bind(id, persist))
				world.add_child(pickup)
				nodes_by_id[id] = pickup
			"breakable":
				if saved_breakables.has(id):
					continue
				var crate := BreakableCrate.new()
				crate.hp = int(prop.get("hp", 4))
				crate.drop_health = int(prop.get("drop_health", 4))
				crate.position = at + Vector2(0, -10)
				crate.broken.connect(_on_breakable_broken.bind(id))
				world.add_child(crate)
				nodes_by_id[id] = crate
			"polarity_anchor":
				var anchor := PolarityAnchor.new()
				anchor.platform_size = sz
				anchor.red_target_offset = prop.get("red_offset", Vector2(-48, 0))
				anchor.blue_target_offset = prop.get("blue_offset", Vector2(48, 0))
				anchor.move_speed = float(prop.get("speed", 96.0))
				var default_pol: int = POLARITIES[prop.get("polarity", "red")]
				anchor.starting_polarity = int(saved_polarities.get(id, default_pol))
				anchor.snap_to_start = bool(prop.get("snap_to_start", true))
				anchor.position = at + sz * 0.5
				world.add_child(anchor)
				_anchors[id] = anchor
				nodes_by_id[id] = anchor
			"polarity_switch":
				switch_specs.append({"id": id, "prop": prop})
			"terminal":
				var term := InteractionTerminal.new()
				term.title = str(prop.get("title", "通讯终端"))
				term.message = _unescape_message(str(prop.get("message", "终端已连接。\n按 {confirm} 继续，{cancel} 返回。")))
				term.interaction_radius = float(prop.get("radius", 23.0))
				term.teleport = bool(prop.get("teleport", false))
				var dest: Vector2 = prop.get("dest", Vector2.ZERO)
				term.destination = dest - Vector2(0, 15)
				term.position = at + Vector2(0, -15)
				world.add_child(term)
				nodes_by_id[id] = term
			"checkpoint":
				var cp := Checkpoint.new()
				cp.spawn_offset = prop.get("spawn_offset", Vector2.ZERO)
				cp.one_shot = bool(prop.get("one_shot", true))
				cp.position = at + Vector2(0, -15)
				if saved_checkpoints.has(id):
					cp.active = true
				cp.activated.connect(_on_checkpoint_activated.bind(id, cp.one_shot))
				world.add_child(cp)
				nodes_by_id[id] = cp

	# Build conveyors with synchronized visual strip overlay.
	if not conveyor_specs.is_empty():
		_canvas = Node2D.new()
		_canvas.draw.connect(_draw_conveyors)
		world.add_child(_canvas)
		for entry in conveyor_specs:
			var id: String = entry.id
			var prop: Dictionary = entry.prop
			var rect := Rect2(prop.at, prop.size)
			var one_way := bool(prop.get("one_way", true))
			var body := _solid(world, rect, one_way)
			var dir_sign: int = DIRECTIONS[prop.get("direction", "right")]
			body.constant_linear_velocity.x = float(dir_sign) * float(prop.get("speed", 36.0))
			var strip := ConveyorStrip.new(id, rect, body)
			belts.append(strip)
			nodes_by_id[id] = body

	# Wire switches after all anchors exist in the room.
	for entry in switch_specs:
		var id: String = entry.id
		var prop: Dictionary = entry.prop
		var sw := PolaritySwitch.new()
		var default_pol: int = POLARITIES[prop.get("polarity", "red")]
		sw.starting_polarity = int(saved_polarities.get(id, default_pol))
		sw.cooldown_ticks = int(prop.get("cooldown", 12))
		sw.position = prop.at + Vector2(0, -14)
		var target: String = str(prop.get("target", ""))
		sw.polarity_requested.connect(_on_polarity_requested.bind(id, target))
		world.add_child(sw)
		_switches.append({"id": id, "node": sw, "target": target})
		nodes_by_id[id] = sw

func apply_spawn(player: FeelPlayer) -> void:
	if respawn_override is Vector2 and is_instance_valid(player):
		player.position = respawn_override
		player.spawn_point = respawn_override

func advance(tick: int, view: Rect2) -> void:
	if belts.is_empty() or not is_instance_valid(_canvas):
		return
	var dirty := false
	for strip in belts:
		if strip.advance(tick, view):
			dirty = true
	if dirty:
		_canvas.queue_redraw()

func _draw_conveyors() -> void:
	if not is_instance_valid(_canvas):
		return
	for strip in belts:
		strip.draw(_canvas)

func _on_pickup_picked(_player: FeelPlayer, id: String, persist: bool) -> void:
	_session_pickups[id] = persist

func _on_breakable_broken(id: String) -> void:
	_session_breakables[id] = true

func _on_polarity_requested(new_polarity: int, source_id: String, target: String) -> void:
	_session_polarities[source_id] = new_polarity
	if target:
		var anchor: PolarityAnchor = _anchors.get(target)
		if is_instance_valid(anchor):
			anchor.set_polarity(new_polarity)
			_session_polarities[target] = new_polarity
		return
	for anchor_id: String in _anchors:
		var anchor: PolarityAnchor = _anchors[anchor_id]
		if is_instance_valid(anchor):
			anchor.set_polarity(new_polarity)
			_session_polarities[anchor_id] = new_polarity
	for entry in _switches:
		if entry.target == "" and entry.id != source_id and is_instance_valid(entry.node):
			entry.node.set_polarity(new_polarity, false)
			_session_polarities[entry.id] = new_polarity

func _on_checkpoint_activated(cp: Checkpoint, _player: Node2D, respawn_pos: Vector2, id: String, one_shot: bool) -> void:
	active_checkpoint = id
	respawn_override = respawn_pos
	if one_shot:
		saved_checkpoints[id] = true
	for pid: String in _session_pickups:
		if _session_pickups[pid]:
			saved_pickups[pid] = true
	_session_pickups.clear()
	for bid: String in _session_breakables:
		saved_breakables[bid] = true
	_session_breakables.clear()
	for key: String in _session_polarities:
		saved_polarities[key] = _session_polarities[key]
	_session_polarities.clear()
	if _session != null:
		saved_tank = int(_session.tank_energy)
		saved_crystals = int(_session.crystals)
	_write_isolated_save(respawn_pos)

func _write_isolated_save(spawn_pos: Vector2) -> bool:
	if not save_path:
		return false
	# Never overwrite the main campaign checkpoint file.
	if save_path == "user://checkpoint.json":
		push_error("LevelProps refused to write main user://checkpoint.json")
		return false
	var abs_path := ProjectSettings.globalize_path(save_path)
	var dir_err := DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	if dir_err != OK and dir_err != ERR_ALREADY_EXISTS:
		return false
	var payload := {
		"format": "zero5-level-props-save",
		"version": SAVE_VERSION,
		"zone_id": zone_id,
		"checkpoint": active_checkpoint,
		"spawn": [spawn_pos.x, spawn_pos.y],
		"tank": saved_tank,
		"crystals": saved_crystals,
		"pickups": saved_pickups.keys(),
		"breakables": saved_breakables.keys(),
		"checkpoints": saved_checkpoints.keys(),
		"polarities": saved_polarities,
	}
	var tmp := abs_path + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload))
	file.flush()
	var err := file.get_error()
	file.close()
	if err != OK:
		return false
	return DirAccess.rename_absolute(tmp, abs_path) == OK

func read_isolated_save() -> Dictionary:
	if not save_path or not FileAccess.file_exists(save_path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if not parsed is Dictionary or parsed.get("format") != "zero5-level-props-save" or parsed.get("version") != SAVE_VERSION:
		return {}
	return parsed

# For a new run of the same stage from its entrance.
func forget() -> void:
	cleanup_on_exit()
	saved_pickups.clear()
	_session_pickups.clear()
	zone_id = ""

func cleanup_on_exit() -> void:
	if _initial_saved and _session != null:
		_session.tank_energy = _initial_tank
		_session.crystals = _initial_crystals
	_initial_saved = false
