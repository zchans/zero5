class_name RmzMenuArt
extends RefCounted

const UI := preload("res://scripts/ui_style.gd")

const ASSET_PATHS := {
	"saber": "res://assets_local/rmz3_menu/weapons/saber.png",
	"buster": "res://assets_local/rmz3_menu/weapons/buster.png",
	"rod": "res://assets_local/rmz3_menu/weapons/rod.png",
	"shield": "res://assets_local/rmz3_menu/weapons/shield.png",
	"cursor_large": "res://assets_local/rmz3_menu/cursors/large_00.png",
	"cursor_small": "res://assets_local/rmz3_menu/cursors/small_00.png",
	"portrait": "res://assets_local/rmz3_menu/backgrounds/main_viewport_240x160.png",
}

const PORTRAIT_REGION := Rect2(0, 0, 48, 48)
const CURSOR_LARGE_CORNERS := [
	Rect2(14, 14, 8, 8),
	Rect2(42, 14, 8, 8),
	Rect2(14, 42, 8, 8),
	Rect2(42, 42, 8, 8),
]
const CURSOR_SMALL_CORNERS := [
	Rect2(27, 27, 8, 8),
	Rect2(45, 27, 8, 8),
	Rect2(27, 45, 8, 8),
	Rect2(45, 45, 8, 8),
]
const OFFSETS := [0, 1, 2, 1]

const _PALETTE := {
	"K": UI.OUTLINE,
	"W": UI.METAL_LIGHT,
	"M": UI.METAL_MID,
	"D": UI.METAL_DARK,
	"C": UI.CYAN_BRIGHT,
	"c": UI.CYAN_MID,
	"R": UI.CRIMSON,
	"r": Color("c82238"),
	"d": Color("7c1024"),
	"G": UI.GOLD,
	"g": Color("c49830"),
	"E": UI.GREEN_HP,
	"L": Color("d8ffe6"),
	"e": Color("1ea850"),
	"O": Color("6c7840"),
	"o": Color("3e4a28"),
	"S": Color("f8d8b8"),
	"s": Color("c89878"),
}

const _ZERO_BUST_ART := [
	".....KKWWKK.....",
	"...KKRRWWRRKK...",
	"..KRRRRWWrrrrK..",
	".KRRRRKCCKrrrrK.",
	".KRRrrKCCKrrddK.",
	"KWKrrKKWWKKrrKWK",
	"KMKrKKKKKKKKrKMK",
	"KMKKSKEKKESKKKMK",
	"KWKKSSSSSSSSKKWK",
	".KKGGKssssKGGKK.",
	".KGGgKKssKKgGGK.",
	"KGGgKRRWWrrKgGGK",
	"KggKRRRWWrrrKggK",
	"KgKRRRRCCrrrrKgK",
	".KKrrrKccKrrrKK.",
	"..KKKKKKKKKKKK..",
]

const _WEAPON_ART := {
	"saber": [
		"............KK..",
		"...........KLEK.",
		"..........KLEeK.",
		".........KLEeK..",
		"........KLEeK...",
		".......KLEeK....",
		"......KLEeK.....",
		".....KLEeK......",
		"....KLEeK.......",
		"...KKWGeK.......",
		"..KRRWWK........",
		".KRRKMDK........",
		"..KKMDK.........",
		"..KMDK..........",
		".KMDK...........",
		".KKK............",
	],
	"buster": [
		"................",
		"................",
		"....KKKKKKKK....",
		"...KWWGGGGgOK...",
		"..KWGGGGGGgOOK..",
		".KWGGMMKKOgOCKK.",
		".KGGMKKCCKOCWCK.",
		".KggMKCCCCKOWCK.",
		".KggMKKCCKOCWCK.",
		".KooOMMKKOgOCKK.",
		"..KoooOOOooOOK..",
		"...KKKooKKKKK...",
		"...KggoK........",
		"...KgooK........",
		"....KKK.........",
		"................",
	],
	"rod": [
		".............KK.",
		"...........KKWK.",
		"..........KWWCK.",
		".........KWMCK..",
		"........KMMCK...",
		".......KCCcK....",
		"......KWWCK.....",
		".....KWMCK......",
		"....KRRcK.......",
		"...KRRrK........",
		"..KRRrK.........",
		"..KDDK..........",
		".KWMK...........",
		".KMK............",
		".KK.............",
		"................",
	],
	"shield": [
		".....KKKKKK.....",
		"...KKCCCCCCKK...",
		"..KCCWWccWWCCK..",
		".KCCWRRKKRRWCCK.",
		".KCWRRRGGrrrWCK.",
		"KCCWRRGWWGrrWCCK",
		"KCcKRGWWWWGrKcCK",
		"KCcKGGWCCWGGKcCK",
		"KCcKGGWCCWGGKcCK",
		"KCcKRGWWWWGrKcCK",
		"KCCWrrGWWGrrWCCK",
		".KCWrrrGGrrrWCK.",
		".KCCWrrKKrrWCCK.",
		"..KCCMMccMMCCK..",
		"...KKccccccKK...",
		".....KKKKKK.....",
	],
}

static var _cache := {}
static var _loaded := false

static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	for key: String in ASSET_PATHS:
		var path: String = ASSET_PATHS[key]
		if not ResourceLoader.exists(path):
			continue
		var tex := ResourceLoader.load(path, "Texture2D") as Texture2D
		if tex == null:
			continue
		var sz := tex.get_size()
		if key == "portrait" and (sz.x < 48.0 or sz.y < 48.0):
			continue
		if key.begins_with("cursor_") and (sz.x < 64.0 or sz.y < 64.0):
			continue
		if key in ["saber", "buster", "rod", "shield"] and (sz.x < 16.0 or sz.y < 16.0):
			continue
		_cache[key] = tex

static func has_original_assets() -> bool:
	_ensure_loaded()
	return not _cache.is_empty()

static func draw_zero_portrait(canvas: CanvasItem, top_left: Vector2, target_size := Vector2(40, 40)) -> void:
	_ensure_loaded()
	var x := roundi(top_left.x)
	var y := roundi(top_left.y)
	var w := maxi(16, roundi(target_size.x))
	var h := maxi(16, roundi(target_size.y))
	# Metallic + cyan GBA portrait bezel.
	_px(canvas, x, y, w, h, UI.OUTLINE)
	_px(canvas, x + 1, y + 1, w - 2, h - 2, UI.METAL_MID)
	_px(canvas, x + 1, y + 1, w - 2, 1, UI.METAL_LIGHT)
	_px(canvas, x + 1, y + 1, 1, h - 2, UI.METAL_LIGHT)
	_px(canvas, x + 1, y + h - 2, w - 2, 1, UI.METAL_SHADE)
	_px(canvas, x + w - 2, y + 2, 1, h - 3, UI.METAL_SHADE)
	_px(canvas, x + 2, y + 2, w - 4, h - 4, UI.CYAN_DARK)
	_px(canvas, x + 2, y + 2, w - 4, 1, UI.CYAN_BRIGHT)
	_px(canvas, x + 2, y + 2, 1, h - 4, UI.CYAN_BRIGHT)
	var inner_x := x + 3
	var inner_y := y + 3
	var inner_w := w - 6
	var inner_h := h - 6
	_px(canvas, inner_x, inner_y, inner_w, inner_h, UI.PANEL_DARK)
	var tex := _cache.get("portrait") as Texture2D
	if tex != null:
		canvas.draw_texture_rect_region(
			tex,
			Rect2(inner_x, inner_y, inner_w, inner_h),
			PORTRAIT_REGION,
			Color.WHITE,
			false,
			true
		)
		return
	# Portable fallback: crisp GBA pixel-art Zero helmet & cyan visor emblem.
	_px(canvas, inner_x, inner_y, inner_w, inner_h, UI.BG_DEEP)
	for sy in range(2, inner_h, 4):
		_px(canvas, inner_x, inner_y + sy, inner_w, 1, UI.BG_GRID)
	var scale := maxi(1, mini(floori(float(inner_w) / 16.0), floori(float(inner_h) / 16.0)))
	var art_w := 16 * scale
	var art_h := 16 * scale
	var ox := inner_x + floori(float(inner_w - art_w) * 0.5)
	var oy := inner_y + floori(float(inner_h - art_h) * 0.5)
	_draw_pixel_art(canvas, _ZERO_BUST_ART, ox, oy, scale, Color.WHITE)

static func draw_weapon_icon(canvas: CanvasItem, weapon: String, top_left: Vector2, locked := false) -> void:
	_ensure_loaded()
	var x := roundi(top_left.x)
	var y := roundi(top_left.y)
	var key := _normalize_weapon(weapon)
	var tint := Color(0.45, 0.5, 0.58, 0.78) if locked else Color.WHITE
	var tex := _cache.get(key) as Texture2D
	if tex != null:
		canvas.draw_texture_rect(tex, Rect2(x, y, 16, 16), false, tint)
	else:
		var art: Array = _WEAPON_ART.get(key, _WEAPON_ART["saber"])
		_draw_pixel_art(canvas, art, x, y, 1, tint)
	if locked:
		_draw_lock_badge(canvas, x + 9, y + 8)

static func draw_subtank_icon(canvas: CanvasItem, top_left: Vector2, energy: int, max_energy := 32) -> void:
	var x := roundi(top_left.x)
	var y := roundi(top_left.y)
	# Outer #080808 cylinder silhouette (12x15 centered in 16x16).
	_px(canvas, x + 4, y + 1, 8, 3, UI.OUTLINE)
	_px(canvas, x + 3, y + 3, 10, 2, UI.OUTLINE)
	_px(canvas, x + 2, y + 4, 12, 11, UI.OUTLINE)
	_px(canvas, x + 3, y + 14, 10, 2, UI.OUTLINE)
	# Top metallic nozzle cap & gold collar.
	_px(canvas, x + 5, y + 2, 6, 1, UI.METAL_LIGHT)
	_px(canvas, x + 4, y + 3, 8, 1, UI.METAL_MID)
	_px(canvas, x + 3, y + 4, 10, 1, UI.GOLD)
	_px(canvas, x + 3, y + 4, 2, 1, UI.METAL_LIGHT)
	# Cylinder metallic rails & dark energy chamber (8x8 interior).
	_px(canvas, x + 3, y + 5, 1, 8, UI.METAL_LIGHT)
	_px(canvas, x + 12, y + 5, 1, 8, UI.METAL_SHADE)
	_px(canvas, x + 4, y + 5, 8, 8, UI.PANEL_DARK)
	var ratio := clampf(float(energy) / float(maxi(1, max_energy)), 0.0, 1.0)
	var fill_h := roundi(8.0 * ratio)
	if energy > 0 and fill_h == 0:
		fill_h = 1
	if fill_h > 0:
		var fill_y := y + 13 - fill_h
		var full := energy >= max_energy
		var liquid := UI.GREEN_HP if full else UI.CYAN_BRIGHT
		var shade := Color("20b858") if full else UI.CYAN_MID
		_px(canvas, x + 4, fill_y, 8, fill_h, liquid)
		_px(canvas, x + 10, fill_y, 2, fill_h, shade)
		_px(canvas, x + 4, fill_y, 8, 1, liquid.lightened(0.45))
		_px(canvas, x + 4, fill_y, 1, fill_h, UI.METAL_LIGHT)
	# Bottom metallic base cap.
	_px(canvas, x + 3, y + 13, 10, 1, UI.METAL_MID)
	_px(canvas, x + 4, y + 14, 8, 1, UI.METAL_SHADE)
	# Crisp 3x5 pixel "P" mark centered on tank.
	var px := x + 6
	var py := y + 7
	var mark_color := UI.GOLD if energy >= max_energy else UI.METAL_LIGHT
	_px(canvas, px + 1, py + 1, 1, 5, UI.OUTLINE)
	_px(canvas, px + 1, py + 1, 3, 1, UI.OUTLINE)
	_px(canvas, px + 1, py + 3, 3, 1, UI.OUTLINE)
	_px(canvas, px + 3, py + 2, 1, 1, UI.OUTLINE)
	_px(canvas, px, py, 1, 5, mark_color)
	_px(canvas, px + 1, py, 2, 1, mark_color)
	_px(canvas, px + 2, py + 1, 1, 1, mark_color)
	_px(canvas, px + 1, py + 2, 2, 1, mark_color)

static func draw_disk_icon(canvas: CanvasItem, top_left: Vector2, is_read := false, active := false) -> void:
	var x := roundi(top_left.x)
	var y := roundi(top_left.y)
	# 14x14 Secret-Disk cartridge silhouette with notched top-right corner.
	_px(canvas, x + 1, y, 10, 1, UI.OUTLINE)
	_px(canvas, x, y + 1, 12, 1, UI.OUTLINE)
	_px(canvas, x, y + 2, 13, 1, UI.OUTLINE)
	_px(canvas, x, y + 3, 14, 10, UI.OUTLINE)
	_px(canvas, x + 1, y + 13, 12, 1, UI.OUTLINE)
	# Gold contact pins along top edge.
	var pin_col := UI.GOLD if (active or not is_read) else Color("8a7c48")
	_px(canvas, x + 2, y + 1, 2, 2, pin_col)
	_px(canvas, x + 5, y + 1, 2, 2, pin_col)
	_px(canvas, x + 8, y + 1, 2, 2, pin_col)
	# Silver/indigo casing body.
	var trim := UI.METAL_LIGHT if active else (UI.METAL_MID if not is_read else UI.METAL_SHADE)
	var body := Color("2a3c6a") if not is_read else (Color("243652") if active else Color("1c2638"))
	_px(canvas, x + 1, y + 3, 12, 9, body)
	_px(canvas, x + 1, y + 3, 11, 1, trim)
	_px(canvas, x + 1, y + 3, 1, 9, trim)
	_px(canvas, x + 1, y + 12, 12, 1, UI.METAL_DARK)
	_px(canvas, x + 12, y + 4, 1, 8, UI.METAL_DARK)
	# Indicator LED (upper-right).
	var led := UI.GREEN_HP if active else (UI.CYAN_BRIGHT if not is_read else UI.CYAN_DARK)
	_px(canvas, x + 9, y + 4, 2, 2, led)
	if active or not is_read:
		_px(canvas, x + 9, y + 4, 1, 1, UI.METAL_LIGHT)
	# Lower metallic shutter label plate.
	var plate := UI.METAL_LIGHT if active else (UI.METAL_MID if not is_read else UI.METAL_SHADE)
	_px(canvas, x + 3, y + 7, 8, 5, UI.OUTLINE)
	_px(canvas, x + 4, y + 8, 6, 3, plate)
	_px(canvas, x + 5, y + 9, 4, 1, UI.PANEL_DARK)

static func draw_bracket_cursor(canvas: CanvasItem, rect: Rect2, tick: int, compact := false) -> void:
	_ensure_loaded()
	var pad: int = OFFSETS[posmod(floori(float(tick) / 6.0), 4)]
	var snapped := Rect2(
		roundi(rect.position.x),
		roundi(rect.position.y),
		roundi(rect.size.x),
		roundi(rect.size.y)
	).grow(float(pad))
	var x0 := roundi(snapped.position.x)
	var y0 := roundi(snapped.position.y)
	var x1 := roundi(snapped.end.x)
	var y1 := roundi(snapped.end.y)
	var cw := mini(8, maxi(4, floori(float(x1 - x0 - 2) * 0.5)))
	var ch := mini(8, maxi(4, floori(float(y1 - y0 - 2) * 0.5)))
	var tex_key := "cursor_small" if compact else "cursor_large"
	var tex := _cache.get(tex_key) as Texture2D
	if tex != null:
		var corners: Array = CURSOR_SMALL_CORNERS if compact else CURSOR_LARGE_CORNERS
		var c0: Rect2 = corners[0]
		var c1: Rect2 = corners[1]
		var c2: Rect2 = corners[2]
		var c3: Rect2 = corners[3]
		canvas.draw_texture_rect_region(tex, Rect2(x0, y0, cw, ch), Rect2(c0.position.x, c0.position.y, cw, ch), Color.WHITE, false, true)
		canvas.draw_texture_rect_region(tex, Rect2(x1 - cw, y0, cw, ch), Rect2(c1.end.x - cw, c1.position.y, cw, ch), Color.WHITE, false, true)
		canvas.draw_texture_rect_region(tex, Rect2(x0, y1 - ch, cw, ch), Rect2(c2.position.x, c2.end.y - ch, cw, ch), Color.WHITE, false, true)
		canvas.draw_texture_rect_region(tex, Rect2(x1 - cw, y1 - ch, cw, ch), Rect2(c3.end.x - cw, c3.end.y - ch, cw, ch), Color.WHITE, false, true)
		return
	# Portable fallback: 4-corner metallic-white + bright-green-tip pixel L-brackets with #080808 outline.
	var arm := mini(6 if compact else 7, mini(cw, ch))
	_draw_fallback_corner(canvas, x0, y0, 1, 1, arm)
	_draw_fallback_corner(canvas, x1 - 1, y0, -1, 1, arm)
	_draw_fallback_corner(canvas, x0, y1 - 1, 1, -1, arm)
	_draw_fallback_corner(canvas, x1 - 1, y1 - 1, -1, -1, arm)

static func _draw_fallback_corner(canvas: CanvasItem, cx: int, cy: int, sx: int, sy: int, arm: int) -> void:
	# Outer #080808 outline around L-bracket arms.
	for i in range(0, arm + 1):
		_px(canvas, cx + sx * i, cy - sy, 1, 1, UI.OUTLINE)
		_px(canvas, cx - sx, cy + sy * i, 1, 1, UI.OUTLINE)
	_px(canvas, cx + sx * (arm + 1), cy, 1, 1, UI.OUTLINE)
	_px(canvas, cx + sx * (arm + 1), cy + sy, 1, 1, UI.OUTLINE)
	_px(canvas, cx, cy + sy * (arm + 1), 1, 1, UI.OUTLINE)
	_px(canvas, cx + sx, cy + sy * (arm + 1), 1, 1, UI.OUTLINE)
	for i in range(2, arm + 1):
		_px(canvas, cx + sx * i, cy + sy * 2, 1, 1, UI.OUTLINE)
		_px(canvas, cx + sx * 2, cy + sy * i, 1, 1, UI.OUTLINE)
	# Metallic-white L-bracket body (2px thick arms) + bright green (#62ff83) tips.
	for i in range(0, arm):
		var col := UI.GREEN_HP if i == arm - 1 else (UI.METAL_LIGHT if i < arm - 2 else UI.METAL_MID)
		var inner_col := UI.GREEN_HP if i == arm - 1 else Color.WHITE
		_px(canvas, cx + sx * i, cy, 1, 1, col)
		_px(canvas, cx + sx * i, cy + sy, 1, 1, inner_col)
		_px(canvas, cx, cy + sy * i, 1, 1, col)
		_px(canvas, cx + sx, cy + sy * i, 1, 1, inner_col)
	_px(canvas, cx + sx, cy + sy, 1, 1, Color.WHITE)

static func _draw_lock_badge(canvas: CanvasItem, x: int, y: int) -> void:
	# 7x8 pixel padlock in bottom-right corner of 16x16 weapon icon.
	_px(canvas, x + 1, y, 5, 4, UI.OUTLINE)
	_px(canvas, x + 2, y + 1, 3, 2, UI.METAL_LIGHT)
	_px(canvas, x + 3, y + 2, 1, 1, UI.OUTLINE)
	_px(canvas, x, y + 3, 7, 5, UI.OUTLINE)
	_px(canvas, x + 1, y + 4, 5, 3, UI.GOLD)
	_px(canvas, x + 1, y + 4, 5, 1, UI.METAL_LIGHT)
	_px(canvas, x + 3, y + 5, 1, 2, UI.OUTLINE)

static func _normalize_weapon(weapon: String) -> String:
	match weapon.to_lower():
		"saber", "z_saber", "z-saber":
			return "saber"
		"buster", "buster_shot", "buster-shot":
			return "buster"
		"rod", "recoil_rod", "recoil-rod":
			return "rod"
		"shield", "shield_boomerang", "shield-boomerang":
			return "shield"
		_:
			return weapon.to_lower()

static func _draw_pixel_art(canvas: CanvasItem, rows: Array, ox: int, oy: int, scale: int, tint: Color) -> void:
	var use_tint := tint != Color.WHITE
	for row_idx in rows.size():
		var row: String = rows[row_idx]
		var py := oy + row_idx * scale
		for col_idx in row.length():
			var ch := row[col_idx]
			if ch == ".":
				continue
			var col: Color = _PALETTE.get(ch, UI.METAL_LIGHT)
			if use_tint:
				col = Color(col.r * tint.r, col.g * tint.g, col.b * tint.b, col.a * tint.a)
			_px(canvas, ox + col_idx * scale, py, scale, scale, col)

static func _px(canvas: CanvasItem, x: int, y: int, w: int, h: int, color: Color) -> void:
	if w <= 0 or h <= 0:
		return
	canvas.draw_rect(Rect2(x, y, w, h), color, true)
