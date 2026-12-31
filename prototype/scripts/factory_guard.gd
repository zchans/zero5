extends RmzClassicEnemy

const Rules := preload("res://scripts/runtime/route_rules.gd")
const HUD_HEIGHT := 16
const VIEW := Vector2(Rules.WIDTH, Rules.HEIGHT)

# Black must become transparent before the OAM parts overlap. Keying a
# flattened frame leaves holes wherever a front tile erased the torso.
const Frames := preload("res://scripts/runtime/factory_frames.gd")
const ROOT := "res://assets_local/rmz3_world/actors/static/enemy/pantheon_hunter/"
const SOURCES := [ROOT+"metasprite.json", ROOT+"sheet.png"]
const CANVAS := Vector2i(64, 72)
const PIVOT := Vector2i(36, 45)
static var _frames: Array[Texture2D] = []
static var _motions: Dictionary = {}

static func load_frames() -> bool:
	if not _frames.is_empty(): return true
	for path: String in SOURCES:
		if not FileAccess.file_exists(path): return false
	var data = JSON.parse_string(FileAccess.get_file_as_string(SOURCES[0]))
	if not data is Dictionary or data.get("data",[]).size() != 15: return false
	var sheet := Frames.read_keyed(SOURCES[1], Color.BLACK)
	if sheet == null: return false
	var frames: Array[Texture2D] = []
	if not Frames.compose(data.data, [sheet], CANVAS, PIVOT, frames): return false
	_frames = frames
	return true

func _ready() -> void:
	require_continuous_aim = true
	super()

func _set_motion(submotion: int) -> void:
	if current_submotion == submotion: return
	super(submotion)
	if kind == Kind.PANTHEON_HUNTER and _motion and load_frames():
		# Preserve the cached motion used by other levels without re-duplicating every state switch.
		var entry: Dictionary = _motions.get(submotion, {})
		var patched: RmzSpriteMotion = entry.get("patched")
		if patched == null or entry.get("source") != _motion or patched.frames != _frames:
			patched = _motion.duplicate()
			patched.frames = _frames
			_motions[submotion] = {"source": _motion, "patched": patched}
		_motion = patched

func _target_in_front(max_x: float, max_y: float) -> bool:
	if not is_instance_valid(target) or not target.is_inside_tree() or target.is_queued_for_deletion():
		return false
	if target is FeelPlayer and (target.death_ticks > 0 or target.hp <= 0):
		return false
	if not super(minf(max_x, 105), minf(max_y, 23)):
		return false
	var camera := get_viewport().get_camera_2d()
	if not camera:
		return false
	var hud := Vector2(0, HUD_HEIGHT)
	var view := Rect2(camera.get_screen_center_position() - VIEW / 2 + hud, VIEW - hud)
	var muzzle := global_position + hunter_muzzle()
	if not view.has_point(muzzle) or not view.has_point(target.global_position):
		return false
	var ray := PhysicsRayQueryParameters2D.create(muzzle, target.global_position, 1)
	return get_world_2d().direct_space_state.intersect_ray(ray).is_empty()
