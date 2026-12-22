extends RmzClassicEnemy

# Mettaur and Batring for stages with factory art. Same behaviour as elsewhere,
# but the frames are composed from the original parts, because the prebuilt ones
# keep a black box, and an enemy that is out of view does not wake up.
const Frames := preload("res://scripts/runtime/factory_frames.gd")
const Rules := preload("res://scripts/runtime/route_rules.gd")
const HUD_HEIGHT := 16
const ROOT := "res://assets_local/rmz3_world/actors/static/enemy/"
# Canvas and pivot of the prebuilt frames, which the motions refer to.
const LAYOUT := {
	Kind.METTAUR: [Vector2i(56, 64), Vector2i(24, 36)],
	Kind.BATRING: [Vector2i(80, 56), Vector2i(39, 25)],
}
static var _frames := {}
static var _motions := {}

static func load_frames(foe: Kind) -> bool:
	if _frames.has(foe): return true
	var folder: String = ROOT + ACTOR_IDS[foe]
	var data = JSON.parse_string(FileAccess.get_file_as_string(folder + "/metasprite.json"))
	var sheet := Frames.read_keyed(folder + "/sheet.png", Color.BLACK)
	if not data is Dictionary or sheet == null: return false
	var frames: Array[Texture2D] = []
	if not Frames.compose(data.data, [sheet], LAYOUT[foe][0], LAYOUT[foe][1], frames): return false
	_frames[foe] = frames
	return true

func _set_motion(submotion: int) -> void:
	if current_submotion == submotion: return
	super(submotion)
	if _motion == null or not load_frames(kind): return
	var key := [kind, submotion]
	if not _motions.has(key):
		var clean: RmzSpriteMotion = _motion.duplicate()
		clean.frames = _frames[kind]
		_motions[key] = clean
	_motion = _motions[key]

# Out of its helmet a Mettaur is 24 px tall. The base class keeps the 16 px of
# the helmet, which every standing shot passes over.
const EXPOSED_HEIGHT := 24.0

func _set_state(next_state: StringName, ticks: int, submotion: int) -> void:
	super(next_state, ticks, submotion)
	if kind != Kind.METTAUR or not is_instance_valid(_body_collision): return
	var height: float = EXPOSED_HEIGHT if state == &"exposed" else BODY_SIZES[kind].y
	_body_collision.shape.size.y = height
	_body_collision.position.y = -height / 2

func _target_distance() -> float:
	if not is_instance_valid(target) or not _in_view(): return INF
	return super()

func _in_view() -> bool:
	var camera := get_viewport().get_camera_2d()
	if camera == null: return false
	var view := Rect2(camera.get_screen_center_position() - Vector2(Rules.WIDTH, Rules.HEIGHT) / 2, Vector2(Rules.WIDTH, Rules.HEIGHT))
	return view.grow_side(SIDE_TOP, -HUD_HEIGHT).has_point(global_position)
