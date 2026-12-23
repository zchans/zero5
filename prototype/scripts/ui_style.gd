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

# Authentic RMZ3 GBA palette sampled from assets_local/rmz3_menu/backgrounds/*.png.
const BG_DEEP := Color("00081c")
const BG_GRID := Color("08295a")
const BG_GRID_HI := Color("10467a")
const PANEL_FILL := Color("00325e")
const PANEL_DARK := Color("041830")
const CYAN_BRIGHT := Color("31deff")
const CYAN_MID := Color("1d86b0")
const CYAN_DARK := Color("0e4b73")
const METAL_LIGHT := Color("f6f4ea")
const METAL_MID := Color("cdc9b8")
const METAL_SHADE := Color("8c8872")
const METAL_DARK := Color("524d44")
const OUTLINE := Color("080808")
const GOLD := Color("ffdf64")
const CRIMSON := Color("ff5262")
const GREEN_HP := Color("62ff83")
const YELLOW_HP := Color("ffff52")

const _CURSOR_BOUNCE := [0, 1, 2, 1]

static func _px(canvas: CanvasItem, x: int, y: int, w: int, h: int, color: Color) -> void:
	if w <= 0 or h <= 0:
		return
	canvas.draw_rect(Rect2(x, y, w, h), color, true)

static func _frame(canvas: CanvasItem, x: int, y: int, w: int, h: int, color: Color) -> void:
	if w <= 0 or h <= 0:
		return
	_px(canvas, x, y, w, 1, color)
	if h > 1:
		_px(canvas, x, y + h - 1, w, 1, color)
	if h > 2:
		_px(canvas, x, y + 1, 1, h - 2, color)
		if w > 1:
			_px(canvas, x + w - 1, y + 1, 1, h - 2, color)

static func _truncate(value: String, size: int, width: float) -> String:
	var display := value
	if width > 0:
		while width_of(display, size) > width and display.length() > 1:
			display = display.left(display.length() - 2) + "…"
	return display

static func panel(canvas: CanvasItem, rect: Rect2) -> void:
	var x := roundi(rect.position.x)
	var y := roundi(rect.position.y)
	var w := roundi(rect.size.x)
	var h := roundi(rect.size.y)
	if w <= 0 or h <= 0:
		return
	_px(canvas, x, y, w, h, INK)
	if w < 4 or h < 4:
		_frame(canvas, x, y, w, h, EDGE)
		return
	_frame(canvas, x, y, w, h, OUTLINE)
	# Crisp 1px inner bevel preserving dark readable INK interior.
	_px(canvas, x + 1, y + 1, w - 2, 1, CYAN_MID)
	_px(canvas, x + 1, y + 1, 1, h - 2, EDGE)
	_px(canvas, x + 1, y + h - 2, w - 2, 1, CYAN_DARK)
	_px(canvas, x + w - 2, y + 2, 1, h - 3, CYAN_DARK)
	_px(canvas, x + 1, y + 1, 2, 1, CYAN_BRIGHT)
	_px(canvas, x + w - 3, y + 1, 2, 1, CYAN_BRIGHT)

static func width_of(value: String, size: int = 10) -> float:
	return FONT.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x

# First wording that fits. List them from fullest to shortest.
static func fit(options: Array[String], width: float, size: int = 10) -> String:
	for option in options:
		if width_of(option, size) <= width: return option
	return options.back()

static func text(canvas: CanvasItem, value: String, at: Vector2, size: int = 10, color: Color = TEXT, width: float = -1) -> void:
	var display := _truncate(value, size, width)
	canvas.draw_string(FONT, at, display, HORIZONTAL_ALIGNMENT_LEFT, width, size, color)

static func text_shadow(canvas: CanvasItem, value: String, at: Vector2, size: int = 10, color: Color = TEXT, width: float = -1) -> void:
	var display := _truncate(value, size, width)
	var pos := Vector2(roundi(at.x), roundi(at.y))
	canvas.draw_string(FONT, pos + Vector2(1, 1), display, HORIZONTAL_ALIGNMENT_LEFT, width, size, OUTLINE)
	canvas.draw_string(FONT, pos, display, HORIZONTAL_ALIGNMENT_LEFT, width, size, color)

static func blueprint_bg(canvas: CanvasItem, rect: Rect2, grid_offset := Vector2.ZERO) -> void:
	var x := roundi(rect.position.x)
	var y := roundi(rect.position.y)
	var w := roundi(rect.size.x)
	var h := roundi(rect.size.y)
	if w <= 0 or h <= 0:
		return
	_px(canvas, x, y, w, h, BG_DEEP)
	var ox := floori(grid_offset.x)
	var oy := floori(grid_offset.y)
	var first_vx := posmod(-ox, 8)
	var first_hy := posmod(-oy, 8)
	# Minor 8px blueprint grid pass first, then major 32px (every 4th) pass so highlights sit on top.
	var vx := first_vx
	while vx < w:
		var idx := floori(float(vx + ox) / 8.0)
		if posmod(idx, 4) != 0:
			_px(canvas, x + vx, y, 1, h, BG_GRID)
		vx += 8
	var hy := first_hy
	while hy < h:
		var idx := floori(float(hy + oy) / 8.0)
		if posmod(idx, 4) != 0:
			_px(canvas, x, y + hy, w, 1, BG_GRID)
		hy += 8
	vx = first_vx
	while vx < w:
		var idx := floori(float(vx + ox) / 8.0)
		if posmod(idx, 4) == 0:
			_px(canvas, x + vx, y, 1, h, BG_GRID_HI)
		vx += 8
	hy = first_hy
	while hy < h:
		var idx := floori(float(hy + oy) / 8.0)
		if posmod(idx, 4) == 0:
			_px(canvas, x, y + hy, w, 1, BG_GRID_HI)
		hy += 8

static func chassis_frame(canvas: CanvasItem, rect: Rect2, left_tab := "", right_tab := "", left_key := "", right_key := "") -> void:
	var x := roundi(rect.position.x)
	var y := roundi(rect.position.y)
	var w := roundi(rect.size.x)
	var h := roundi(rect.size.y)
	if w < 16 or h < 16:
		return
	# Left 6px metallic rail.
	_px(canvas, x, y, 1, h, OUTLINE)
	_px(canvas, x + 1, y, 1, h, METAL_LIGHT)
	_px(canvas, x + 2, y, 2, h, METAL_MID)
	_px(canvas, x + 4, y, 1, h, METAL_SHADE)
	_px(canvas, x + 5, y, 1, h, OUTLINE)
	# Right 6px metallic rail.
	var rx := x + w - 6
	_px(canvas, rx, y, 1, h, OUTLINE)
	_px(canvas, rx + 1, y, 1, h, METAL_LIGHT)
	_px(canvas, rx + 2, y, 2, h, METAL_MID)
	_px(canvas, rx + 4, y, 1, h, METAL_SHADE)
	_px(canvas, rx + 5, y, 1, h, OUTLINE)
	# Top 3px metallic trim bar + inner outline seam.
	_px(canvas, x, y, w, 1, OUTLINE)
	_px(canvas, x + 1, y + 1, w - 2, 1, METAL_LIGHT)
	_px(canvas, x + 1, y + 2, w - 2, 1, METAL_SHADE)
	_px(canvas, x + 6, y + 3, w - 12, 1, OUTLINE)
	# Bottom 4px metallic bar.
	_px(canvas, x + 6, y + h - 4, w - 12, 1, OUTLINE)
	_px(canvas, x + 1, y + h - 3, w - 2, 1, METAL_LIGHT)
	_px(canvas, x + 1, y + h - 2, w - 2, 1, METAL_SHADE)
	_px(canvas, x, y + h - 1, w, 1, OUTLINE)
	# 2x2 riveted accents on left & right rails.
	_draw_rivet(canvas, x + 2, y + 5)
	_draw_rivet(canvas, x + 2, y + h - 7)
	_draw_rivet(canvas, rx + 2, y + 5)
	_draw_rivet(canvas, rx + 2, y + h - 7)
	if h >= 80:
		var mid_y := y + floori(float(h) * 0.5) - 1
		_draw_rivet(canvas, x + 2, mid_y)
		_draw_rivet(canvas, rx + 2, mid_y)
	# Optional angled RMZ3-style L/R shoulder tabs on bottom-left and bottom-right.
	var max_tab_w := floori(float(w) * 0.5) - 12
	if not left_tab.is_empty() and max_tab_w >= 24:
		_draw_shoulder_tab(canvas, x + 5, y + h - 13, max_tab_w, left_tab, left_key, true)
	if not right_tab.is_empty() and max_tab_w >= 24:
		_draw_shoulder_tab(canvas, x + w - 5, y + h - 13, max_tab_w, right_tab, right_key, false)

static func _draw_rivet(canvas: CanvasItem, x: int, y: int) -> void:
	_px(canvas, x, y, 2, 2, METAL_DARK)
	_px(canvas, x, y, 1, 1, METAL_LIGHT)

static func _draw_shoulder_tab(canvas: CanvasItem, anchor_x: int, top_y: int, max_top_w: int, tab_label: String, key_label: String, is_left: bool) -> void:
	var has_key := not key_label.is_empty()
	var key_w := ceili(width_of(key_label, 7)) + 6 if has_key else 0
	var lbl_w := ceili(width_of(tab_label, 8))
	var content_w := key_w + (3 if has_key else 0) + lbl_w
	var top_w := clampi(content_w + 10, 26, max_top_w)
	var tab_h := 13
	var slope := 6
	for row in tab_h:
		var span := top_w + mini(row, slope)
		var sx := anchor_x if is_left else anchor_x - span
		var outer_x := (anchor_x + span - 1) if is_left else sx
		if row == 0 or row == tab_h - 1:
			_px(canvas, sx, top_y + row, span, 1, OUTLINE)
		elif row == 1:
			_px(canvas, sx, top_y + row, span, 1, METAL_LIGHT)
			_px(canvas, outer_x, top_y + row, 1, 1, OUTLINE)
		elif row == tab_h - 2:
			_px(canvas, sx, top_y + row, span, 1, METAL_SHADE)
			_px(canvas, outer_x, top_y + row, 1, 1, OUTLINE)
		else:
			_px(canvas, sx, top_y + row, span, 1, METAL_MID)
			var inner_margin := 3
			var inner_w := span - inner_margin - 2
			if inner_w > 4:
				var ix := (anchor_x + 2) if is_left else (sx + inner_margin)
				_px(canvas, ix, top_y + row, inner_w, 1, CYAN_MID if row == 2 else PANEL_DARK)
			if is_left:
				_px(canvas, anchor_x + span - 2, top_y + row, 1, 1, METAL_SHADE)
			else:
				_px(canvas, sx + 1, top_y + row, 1, 1, METAL_LIGHT)
			_px(canvas, outer_x, top_y + row, 1, 1, OUTLINE)
	var avail_lbl := float(maxi(8, top_w - key_w - (11 if has_key else 8)))
	if is_left:
		var tx := anchor_x + 3
		if has_key:
			_draw_mini_key(canvas, tx, top_y + 2, key_w, key_label)
			tx += key_w + 3
		text_shadow(canvas, tab_label, Vector2(tx, top_y + 10), 8, TEXT, avail_lbl)
	else:
		var right_edge := anchor_x - 3
		var draw_lbl_w := mini(lbl_w, int(avail_lbl))
		if has_key:
			var kx := right_edge - key_w
			_draw_mini_key(canvas, kx, top_y + 2, key_w, key_label)
			text_shadow(canvas, tab_label, Vector2(kx - 3 - draw_lbl_w, top_y + 10), 8, TEXT, avail_lbl)
		else:
			text_shadow(canvas, tab_label, Vector2(right_edge - draw_lbl_w, top_y + 10), 8, TEXT, avail_lbl)

static func _draw_mini_key(canvas: CanvasItem, x: int, y: int, w: int, label: String) -> void:
	_px(canvas, x, y, w, 9, OUTLINE)
	_px(canvas, x + 1, y + 1, w - 2, 7, CYAN_DARK)
	_px(canvas, x + 1, y + 1, w - 2, 1, CYAN_BRIGHT)
	var tw := ceili(width_of(label, 7))
	var lx := x + floori(float(w - tw) * 0.5)
	text_shadow(canvas, label, Vector2(lx, y + 7), 7, GOLD)

static func cyber_panel(canvas: CanvasItem, rect: Rect2, active := false, header := "") -> void:
	var x := roundi(rect.position.x)
	var y := roundi(rect.position.y)
	var w := roundi(rect.size.x)
	var h := roundi(rect.size.y)
	if w < 6 or h < 6:
		return
	var rim := CYAN_BRIGHT if active else CYAN_MID
	# Interior fill bounded inside notched silhouette.
	_px(canvas, x + 2, y + 1, w - 4, h - 2, PANEL_FILL)
	_px(canvas, x + 1, y + 2, w - 2, h - 4, PANEL_FILL)
	# 1px bottom/right inner shadow.
	_px(canvas, x + 2, y + h - 3, w - 4, 1, CYAN_DARK)
	_px(canvas, x + w - 3, y + 2, 1, h - 4, CYAN_DARK)
	# 1px beveled cyan rim.
	_px(canvas, x + 2, y + 1, w - 4, 1, rim)
	_px(canvas, x + 2, y + h - 2, w - 4, 1, rim)
	_px(canvas, x + 1, y + 2, 1, h - 4, rim)
	_px(canvas, x + w - 2, y + 2, 1, h - 4, rim)
	# Notched outer 1px OUTLINE border (skip 4 outermost corner pixels, bevel 1px inward).
	_px(canvas, x + 1, y, w - 2, 1, OUTLINE)
	_px(canvas, x + 1, y + h - 1, w - 2, 1, OUTLINE)
	_px(canvas, x, y + 1, 1, h - 2, OUTLINE)
	_px(canvas, x + w - 1, y + 1, 1, h - 2, OUTLINE)
	_px(canvas, x + 1, y + 1, 1, 1, OUTLINE)
	_px(canvas, x + w - 2, y + 1, 1, 1, OUTLINE)
	_px(canvas, x + 1, y + h - 2, 1, 1, OUTLINE)
	_px(canvas, x + w - 2, y + h - 2, 1, 1, OUTLINE)
	if active:
		_px(canvas, x + 2, y + 2, 1, 1, CYAN_BRIGHT)
		_px(canvas, x + w - 3, y + 2, 1, 1, CYAN_BRIGHT)
	if not header.is_empty():
		var tw := ceili(width_of(header, 8))
		var max_rib_w := maxi(16, w - 10)
		var rib_w := mini(tw + 14, max_rib_w)
		var rib_h := 11
		var rx := x + 4
		var ry := maxi(0, y - 5)
		var accent := CYAN_BRIGHT if active else CYAN_MID
		for row in rib_h:
			var chamfer := mini(row, 4)
			var span := rib_w - (4 - chamfer)
			if span <= 2:
				continue
			if row == 0 or row == rib_h - 1:
				_px(canvas, rx, ry + row, span, 1, OUTLINE)
			elif row == 1:
				_px(canvas, rx, ry + row, 1, 1, OUTLINE)
				_px(canvas, rx + 1, ry + row, span - 2, 1, accent)
				_px(canvas, rx + span - 1, ry + row, 1, 1, OUTLINE)
			else:
				_px(canvas, rx, ry + row, 1, 1, OUTLINE)
				_px(canvas, rx + 1, ry + row, span - 2, 1, CYAN_DARK if active else PANEL_DARK)
				_px(canvas, rx + span - 2, ry + row, 1, 1, accent)
				_px(canvas, rx + span - 1, ry + row, 1, 1, OUTLINE)
		text_shadow(canvas, header, Vector2(rx + 4, ry + 9), 8, METAL_LIGHT if active else TEXT, float(maxi(8, rib_w - 11)))

static func meter_bar(canvas: CanvasItem, rect: Rect2, value: float, maximum: float, fill_color: Color = CYAN_BRIGHT, empty_color: Color = PANEL_DARK, segments: int = 0) -> void:
	var x := roundi(rect.position.x)
	var y := roundi(rect.position.y)
	var w := roundi(rect.size.x)
	var h := roundi(rect.size.y)
	if w < 4 or h < 3:
		return
	_frame(canvas, x, y, w, h, OUTLINE)
	var inner_w := w - 2
	var inner_h := h - 2
	_px(canvas, x + 1, y + 1, inner_w, inner_h, empty_color)
	var ratio := clampf(value / maximum, 0.0, 1.0) if maximum > 0.0 else 0.0
	var fill_w := roundi(float(inner_w) * ratio)
	if value > 0.0 and fill_w == 0:
		fill_w = 1
	if fill_w > 0:
		_px(canvas, x + 1, y + 1, fill_w, inner_h, fill_color)
		if inner_h >= 2:
			_px(canvas, x + 1, y + 1, fill_w, 1, fill_color.lightened(0.35))
	if segments > 1:
		for i in range(1, segments):
			var sx := x + 1 + roundi(float(inner_w * i) / float(segments))
			if sx > x + 1 and sx < x + w - 1:
				_px(canvas, sx, y + 1, 1, inner_h, OUTLINE)

static func keycap(canvas: CanvasItem, label: String, at: Vector2, size: int = 8, active: bool = false) -> float:
	var x := roundi(at.x)
	var y := roundi(at.y)
	var tw := ceili(width_of(label, size))
	var w := maxi(tw + 8, size + 4)
	var h := size + 4
	_frame(canvas, x, y, w, h, OUTLINE)
	_px(canvas, x + 1, y + 1, w - 2, h - 2, CYAN_DARK if active else PANEL_DARK)
	_px(canvas, x + 1, y + 1, w - 2, 1, CYAN_BRIGHT if active else METAL_MID)
	_px(canvas, x + 1, y + 1, 1, h - 2, CYAN_BRIGHT if active else METAL_MID)
	_px(canvas, x + 1, y + h - 2, w - 2, 1, CYAN_MID if active else METAL_DARK)
	_px(canvas, x + w - 2, y + 2, 1, h - 3, CYAN_MID if active else METAL_DARK)
	var lx := x + floori(float(w - tw) * 0.5)
	text_shadow(canvas, label, Vector2(lx, y + size + 1), size, GOLD if active else METAL_LIGHT)
	return float(w)

# Draws a 5x7 pixel right-pointing cursor at top-left `at` with 6-tick breathing bounce.
static func draw_list_cursor(canvas: CanvasItem, at: Vector2, tick: int, color: Color = GREEN_HP) -> void:
	var dx: int = _CURSOR_BOUNCE[posmod(floori(float(tick) / 6.0), 4)]
	var x := roundi(at.x) + dx
	var y := roundi(at.y)
	# Outer #080808 silhouette.
	_px(canvas, x, y, 2, 1, OUTLINE)
	_px(canvas, x, y + 1, 3, 1, OUTLINE)
	_px(canvas, x, y + 2, 4, 1, OUTLINE)
	_px(canvas, x, y + 3, 5, 1, OUTLINE)
	_px(canvas, x, y + 4, 4, 1, OUTLINE)
	_px(canvas, x, y + 5, 3, 1, OUTLINE)
	_px(canvas, x, y + 6, 2, 1, OUTLINE)
	# Crisp filled triangle core + 1px bright specular tip.
	_px(canvas, x + 1, y + 1, 1, 5, color)
	_px(canvas, x + 2, y + 2, 1, 3, color)
	_px(canvas, x + 3, y + 3, 1, 1, color.lightened(0.35))

# Draws a crisp 3x5 pixel horizontal mini arrow centered at `center` (dir_x < 0 left, > 0 right).
static func draw_mini_arrow(canvas: CanvasItem, center: Vector2, dir_x: int, color: Color) -> void:
	var cx := roundi(center.x)
	var cy := roundi(center.y)
	var sx := -1 if dir_x < 0 else 1
	# 1px drop shadow
	for k in 3:
		var h := 5 - k * 2
		_px(canvas, cx + sx * (k - 1) + 1, cy - (h >> 1) + 1, 1, h, OUTLINE)
	# Crisp filled arrow pixels
	for k in 3:
		var h := 5 - k * 2
		_px(canvas, cx + sx * (k - 1), cy - (h >> 1), 1, h, color)

static func scrollbar(canvas: CanvasItem, track: Rect2, index: int, visible_count: int, total_count: int) -> void:
	if total_count <= visible_count or visible_count <= 0:
		return
	var x := roundi(track.position.x)
	var y := roundi(track.position.y)
	var w := maxi(4, roundi(track.size.x))
	var h := roundi(track.size.y)
	if h < 8:
		return
	_frame(canvas, x, y, w, h, OUTLINE)
	var inner_w := w - 2
	var inner_h := h - 2
	_px(canvas, x + 1, y + 1, inner_w, inner_h, PANEL_DARK)
	var thumb_h := clampi(roundi(float(inner_h) * float(visible_count) / float(total_count)), 4, inner_h)
	var max_travel := inner_h - thumb_h
	var progress := clampf(float(index) / float(maxi(1, total_count - 1)), 0.0, 1.0)
	var thumb_y := y + 1 + roundi(float(max_travel) * progress)
	_px(canvas, x + 1, thumb_y, inner_w, thumb_h, CYAN_BRIGHT)
	_px(canvas, x + 1, thumb_y, inner_w, 1, METAL_LIGHT)
	if thumb_h > 2:
		_px(canvas, x + 1, thumb_y + thumb_h - 1, inner_w, 1, CYAN_MID)
