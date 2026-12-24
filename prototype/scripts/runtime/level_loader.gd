extends RefCounted

# Reads a level file written by tools/level/export.py. Its fields are described in
# tools/level/EXPORT.md. A file that is broken or of another version is refused,
# with the place of everything that is wrong. What the kinds and properties mean
# is up to level_builder.gd.
const FORMAT := "zero5-level"
const VERSIONS := [1]
const CELL := 16
const MIN_SIZE := Vector2i(240, 160)
const MAX_SIZE := Vector2i(16384, 16384)
# Fields of each part. JSON has only one kind of number and no vectors: a point or
# size is a list of two whole numbers, a rectangle one of four.
const LEVEL := {"format": TYPE_STRING, "schema_version": TYPE_INT, "id": TYPE_STRING, "name": TYPE_STRING,
	"start": TYPE_STRING, "properties": TYPE_DICTIONARY, "rooms": TYPE_ARRAY}
const ROOM := {"id": TYPE_STRING, "name": TYPE_STRING, "size": TYPE_VECTOR2I, "properties": TYPE_DICTIONARY,
	"terrain": TYPE_ARRAY, "objects": TYPE_ARRAY}
const TERRAIN := {"kind": TYPE_STRING, "rect": TYPE_RECT2I}
const OBJECT := {"id": TYPE_STRING, "kind": TYPE_STRING, "name": TYPE_STRING, "at": TYPE_VECTOR2I,
	"properties": TYPE_DICTIONARY}
const SIZED_OBJECT := {"size": TYPE_VECTOR2I}
const TYPE_NAMES := {TYPE_STRING: "文本", TYPE_INT: "整数", TYPE_FLOAT: "数字", TYPE_BOOL: "真或假",
	TYPE_DICTIONARY: "对象", TYPE_ARRAY: "列表", TYPE_VECTOR2I: "两个整数", TYPE_RECT2I: "四个整数"}

var source: String
var level := {}
var problems := PackedStringArray()

static func read(path: String) -> RefCounted:
	var file := FileAccess.open(path, FileAccess.READ)
	if file: return parse(file.get_as_text(), path)
	var loader := new()
	loader.source = path.get_file()
	loader._problem("关卡", "读不到文件，%s" % error_string(FileAccess.get_open_error()))
	return loader

static func parse(text: String, path: String) -> RefCounted:
	var loader := new()
	loader.source = path.get_file()
	var json := JSON.new()
	if json.parse(text) != OK:
		loader._problem("第 %d 行" % (json.get_error_line() + 1), "不是有效的 JSON，%s" % json.get_error_message())
	elif not json.data is Dictionary:
		loader._problem("关卡", "这不是导出的关卡文件")
	else:
		var found: Dictionary = loader._level(json.data)
		if loader.problems.is_empty(): loader.level = found
	return loader

func _problem(place: String, text: String) -> void:
	problems.append("%s：%s：%s" % [source, place, text])

func _level(data: Dictionary) -> Dictionary:
	var version: Variant = convert_to(data.get("schema_version"), TYPE_INT)
	# What the other fields mean depends on these two, so nothing else is read.
	if not data.get("format") is String or data.format != FORMAT:
		_problem("关卡", "format 应为 %s，现在是 %s，请选导出的关卡文件，不是 .tmj 地图或 .index.json 索引" % [FORMAT, shown(data.get("format"))])
		return {}
	if version == null or not version in VERSIONS:
		_problem("关卡", "schema_version 是 %s，这个版本的游戏只认 %s，请用同一份项目重新导出" % [
			shown(data.get("schema_version")), "、".join(VERSIONS.map(str))])
		return {}
	var level := _fields(data, LEVEL, "关卡")
	if not level.has("rooms"): return level
	if level.rooms.is_empty(): _problem("关卡", "rooms 是空的，至少要有一个房间")
	var ids := {}
	for i in level.rooms.size():
		level.rooms[i] = _room(level.rooms[i], "第 %d 个房间" % (i + 1), ids)
	return level

func _room(data: Variant, place: String, ids: Dictionary) -> Dictionary:
	var id := _id_of(data)
	if id: place = "房间 " + id
	var room := _fields(data, ROOM, place)
	_unique(id, ids, place)
	var area := Rect2i()
	if room.has("size"):
		if room.size.clamp(MIN_SIZE, MAX_SIZE) != room.size or room.size % CELL:
			_problem(place, "size 须在 %s 到 %s 之间，且为 %d 的倍数，现在是 %s" % [
				_pair(MIN_SIZE), _pair(MAX_SIZE), CELL, _pair(room.size)])
		else:
			area.size = room.size
	var label := id if id else place
	for i in room.get("terrain", []).size():
		room.terrain[i] = _terrain(room.terrain[i], "%s 的第 %d 块地形" % [label, i + 1], area)
	var inside := {}
	for i in room.get("objects", []).size():
		room.objects[i] = _object(room.objects[i], "%s 的第 %d 个对象" % [label, i + 1], id, area, inside)
	return room

func _terrain(data: Variant, place: String, area: Rect2i) -> Dictionary:
	var part := _fields(data, TERRAIN, place)
	if part.has("rect"):
		var rect: Rect2i = part.rect
		if rect.size.x <= 0 or rect.size.y <= 0 or rect.position % CELL or rect.size % CELL:
			_problem(place, "rect 的宽高要大于 0，四个数都是 %d 的倍数，现在是 %s" % [CELL, _four(rect)])
		elif area.has_area() and not area.encloses(rect):
			_problem(place, "rect 超出房间，房间为 %s，现在是 %s" % [_pair(area.size), _four(rect)])
	return part

func _object(data: Variant, place: String, room: String, area: Rect2i, ids: Dictionary) -> Dictionary:
	var id := _id_of(data)
	if id: place = id
	var item := _fields(data, OBJECT, place, SIZED_OBJECT)
	_unique(id, ids, place)
	if id and room and (not id.begins_with(room + ".") or id.length() == room.length() + 1):
		_problem(place, "id 应写成 %s.对象" % room)
	if item.has("size") and (item.size.x <= 0 or item.size.y <= 0):
		_problem(place, "size 的宽高要大于 0，现在是 %s" % _pair(item.size))
	elif item.has("at") and area.has_area() and not area.encloses(Rect2i(item.at, item.get("size", Vector2i.ONE))):
		_problem(place, "超出房间，房间为 %s，现在位于 (%d, %d)" % [_pair(area.size), item.at.x, item.at.y])
	return item

static func _id_of(data: Variant) -> String:
	return data.id if data is Dictionary and data.get("id") is String else ""

func _unique(id: String, ids: Dictionary, place: String) -> void:
	if id and ids.has(id): _problem(place, "编号重复")
	ids[id] = true

# The fields that can be used, converted. All others are reported.
func _fields(data: Variant, wanted: Dictionary, place: String, optional := {}) -> Dictionary:
	var out := {}
	if not data is Dictionary:
		_problem(place, "应为对象，现在是 %s" % shown(data))
		return out
	for key: String in wanted:
		if not data.has(key): _problem(place, "缺少 %s" % key)
	for key: String in data:
		var type: Variant = wanted.get(key, optional.get(key))
		var value: Variant = convert_to(data[key], type) if type != null else null
		if type == null: _problem(place, "不认识的字段 %s" % key)
		elif value == null: _problem(place, "%s 应为%s，现在是 %s" % [key, TYPE_NAMES[type], shown(data[key])])
		elif key == "id" and not value: _problem(place, "id 是空的")
		else: out[key] = value
	return out

# The value as this type, or null if it is something else. Whole numbers in a dictionary become int.
static func convert_to(value: Variant, type: int) -> Variant:
	match type:
		TYPE_INT:
			if not (value is float or value is int) or not absf(value) < 1 << 31 or value != floorf(value): return null
			return int(value)
		TYPE_FLOAT:
			return float(value) if (value is float or value is int) and is_finite(value) else null
		TYPE_VECTOR2I, TYPE_RECT2I:
			if not value is Array or value.size() != (2 if type == TYPE_VECTOR2I else 4): return null
			var n: Array = value.map(convert_to.bind(TYPE_INT))
			if n.has(null): return null
			return Vector2i(n[0], n[1]) if type == TYPE_VECTOR2I else Rect2i(n[0], n[1], n[2], n[3])
	if typeof(value) != type: return null
	if value is Dictionary:
		for key in value: value[key] = _plain(value[key])
	return value

# A value as it stands in the file, where whole numbers have no point.
static func shown(value: Variant) -> String:
	if value == null: return "空"
	var text := JSON.stringify(value.map(func(v): return _plain(v)) if value is Array else _plain(value))
	return text if text.length() <= 40 else text.left(40) + "…"

static func _plain(value: Variant) -> Variant:
	var whole: Variant = convert_to(value, TYPE_INT)
	return value if whole == null else whole

static func _pair(value: Vector2i) -> String:
	return "%d × %d" % [value.x, value.y]

static func _four(rect: Rect2i) -> String:
	return str([rect.position.x, rect.position.y, rect.size.x, rect.size.y])
