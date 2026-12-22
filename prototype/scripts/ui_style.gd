extends RefCounted

# The bundled CJK font maps Latin characters to symbols on some platforms.
static var FONT: FontVariation = _make_font()

static func _make_font() -> FontVariation:
	var font := FontVariation.new()
	font.base_font = ThemeDB.fallback_font
	font.fallbacks = [preload("res://assets/fonts/Chinese.ttf")]
	return font

const INK := Color("091521")
const TEXT := Color("e8f1ef")
const MUTED := Color("9cb1be")
const ACCENT := Color("64e4c0")
const EDGE := Color("304858")
const SELECTED := Color("203b49")

static func panel(canvas: CanvasItem, rect: Rect2) -> void:
	canvas.draw_rect(rect, INK)
	canvas.draw_rect(rect.grow(-1), EDGE, false, 1)

static func width_of(value: String, size: int = 10) -> float:
	return FONT.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x

# First wording that fits. List them from fullest to shortest.
static func fit(options: Array[String], width: float, size: int = 10) -> String:
	for option in options:
		if width_of(option, size) <= width: return option
	return options.back()

static func text(canvas: CanvasItem, value: String, at: Vector2, size: int = 10, color: Color = TEXT, width: float = -1) -> void:
	var display := value
	if width > 0:
		while width_of(display, size) > width and display.length() > 1:
			display = display.left(display.length() - 2) + "…"
	canvas.draw_string(FONT, at, display, HORIZONTAL_ALIGNMENT_LEFT, width, size, color)
