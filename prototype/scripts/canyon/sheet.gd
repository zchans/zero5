extends RefCounted

# One strip of a character in the format of tools/assets: a PNG with equal cells
# and a JSON of the same name with the foot, the body box and the pace of each pose.
const DIR := "res://assets/stages/ferric/actors/"
static var _loaded := {}
var texture: Texture2D
var cell := Vector2.ZERO
var foot := Vector2.ZERO
var body := Rect2()
var anims := {}
var extra := {}

# Keeps the files, not the sheets: a script that holds its own instances is never freed.
static func of(name: String) -> RefCounted:
	if not _loaded.has(name):
		_loaded[name] = [load(DIR + name + ".png"), JSON.parse_string(FileAccess.get_file_as_string(DIR + name + ".json"))]
	var sheet: RefCounted = new()
	sheet._read(_loaded[name])
	return sheet

func _read(files: Array) -> void:
	texture = files[0]
	extra = files[1]
	cell = Vector2(extra.frame[0], extra.frame[1])
	foot = Vector2(extra.foot[0], extra.foot[1])
	body = Rect2(extra.body[0], extra.body[1], extra.body[2], extra.body[3])
	anims = extra.anims

func length(anim: String) -> int:
	var total := 0
	for hold: float in anims[anim].ticks: total += int(hold)
	return total

# The cell shown `tick` ticks into an animation. One that does not loop keeps its last pose.
func at(anim: String, tick: int) -> int:
	var data: Dictionary = anims[anim]
	var left := tick % length(anim) if data.loop else mini(tick, length(anim) - 1)
	for i in data.ticks.size():
		left -= int(data.ticks[i])
		if left < 0: return int(data.frames[i])
	return int(data.frames[-1])

# `ground` is where the foot stands: the line between the last body row and the floor.
func paint(canvas: CanvasItem, index: int, ground: Vector2, facing: int, tint := Color.WHITE) -> void:
	canvas.draw_set_transform(ground, 0, Vector2(facing, 1))
	canvas.draw_texture_rect_region(texture, Rect2(-foot - Vector2(0, 1), cell), Rect2(Vector2(cell.x * index, 0), cell), tint)
	canvas.draw_set_transform(Vector2.ZERO)

# From a point inside a cell to an offset from the ground point.
func offset(point: Array, facing: int) -> Vector2:
	return Vector2((point[0] - foot.x) * facing, point[1] - foot.y - 1)
