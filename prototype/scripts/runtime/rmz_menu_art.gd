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

const CHIP_ICON_REGION := Rect2(32, 32, 16, 16)
const CHIP_ICON_PATH_FMT := "res://assets_local/rmz3_menu/metasprites/chip_icon/frame_%02d.png"
const CHIP_FRAME_MAP := {
	"head:none": 31,
	"head:auto_recover": 32,
	"head:quick_charge": 33,
	"head:auto_charge": 34,
	"head:archive_radar": 6,
	"body:none": 35,
	"body:field_guard": 36,
	"body:thermal_guard": 37,
	"body:hydro_guard": 38,
	"body:absorber": 40,
	"foot:none": 41,
	"foot:quick_foot": 42,
	"foot:wall_boost": 43,
	"foot:double_jump": 44,
	"foot:hydro_dash": 45,
	"foot:spike_grip": 46,
}

const _CHIP_ART := {
	"head": [
		".KKKKKKKKKKKKKK.",
		"KWWMMMMMMMMMMMDK",
		"KMPPPKKKKKKPPPDK",
		"KMPPKAAHHAAKPPDK",
		"KMPKAAAWWAAAKPDK",
		"KMPKAAKHHKAAKPDK",
		"KMPKaaKHHKaaKPDK",
		"KMKKaaKKKKaaKKDK",
		"KMKWKaKSSKaKWKDK",
		"KMKMKKSSSSKKMKDK",
		"KMPKKKssssKKKPDK",
		"KMPPPKaaaaKPPPDK",
		"KMPPPPKKKKPPPPDK",
		"KMPPPPPPPPPPPPDK",
		"KMDDDDDDDDDDDDDK",
		".KKKKKKKKKKKKKK.",
	],
	"body": [
		".KKKKKKKKKKKKKK.",
		"KWWMMMMMMMMMMMDK",
		"KMPKKKPPPPKKKPDK",
		"KMKAAAKKKKAAAKDK",
		"KMKAHAAKKAAHAKDK",
		"KMKAaAAMMAaAAKDK",
		"KMKaaKAHHAKaaKDK",
		"KMKKaKAHHAKaKKDK",
		"KMPKKKaaaaKKKPDK",
		"KMPPKAAKKAAKPPDK",
		"KMPPKaaKKaaKPPDK",
		"KMPPKKWWWWKKPPDK",
		"KMPPPKaaaaKPPPDK",
		"KMPPPPKKKKPPPPDK",
		"KMDDDDDDDDDDDDDK",
		".KKKKKKKKKKKKKK.",
	],
	"foot": [
		".KKKKKKKKKKKKKK.",
		"KWWMMMMMMMMMMMDK",
		"KMPPPKKKKKPPPPDK",
		"KMPPKWWWWWKPPPDK",
		"KMPPKAAHAAKPPPDK",
		"KMPPKAAHAAKPPPDK",
		"KMPPKAaHaaKPPPDK",
		"KMPPKaaKaaKKPPDK",
		"KMPKaaKAAHAAKPDK",
		"KMPKAAKAAHHAAKDK",
		"KMPKaaAAaAAaaKDK",
		"KMPKMMMMMMMMMKDK",
		"KMPKKKKKKKKKKKDK",
		"KMPPPPPPPPPPPPDK",
		"KMDDDDDDDDDDDDDK",
		".KKKKKKKKKKKKKK.",
	],
}

const _CHIP_ACCENTS := {
	"none": [UI.METAL_LIGHT, UI.METAL_MID, Color.WHITE],
	"auto_recover": [UI.GREEN_HP, Color("1ea850"), Color("d8ffe6")],
	"quick_charge": [UI.CRIMSON, UI.GOLD, Color("ffe8a0")],
	"auto_charge": [UI.CYAN_BRIGHT, UI.CYAN_MID, Color("ccf8ff")],
	"archive_radar": [UI.CYAN_BRIGHT, UI.GOLD, Color("d8ffe6")],
	"field_guard": [UI.YELLOW_HP, UI.GOLD, Color("ffffc8")],
	"thermal_guard": [UI.CRIMSON, UI.GOLD, Color("ffd480")],
	"hydro_guard": [UI.CYAN_BRIGHT, UI.CYAN_MID, Color("d0faff")],
	"absorber": [UI.GREEN_HP, Color("1ea850"), Color("d8ffe6")],
	"quick_foot": [UI.CRIMSON, UI.GOLD, Color("ffe8a0")],
	"wall_boost": [UI.GOLD, UI.CYAN_BRIGHT, Color("fff4b8")],
	"double_jump": [UI.YELLOW_HP, UI.GOLD, Color("ffffc8")],
	"hydro_dash": [UI.CYAN_BRIGHT, UI.CYAN_MID, Color("d0faff")],
	"spike_grip": [UI.METAL_LIGHT, UI.CRIMSON, Color("ffd0d8")],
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
	for chip_key: String in CHIP_FRAME_MAP:
		var frame_idx: int = CHIP_FRAME_MAP[chip_key]
		var chip_path := CHIP_ICON_PATH_FMT % frame_idx
		if not ResourceLoader.exists(chip_path):
			continue
		var chip_tex := ResourceLoader.load(chip_path, "Texture2D") as Texture2D
		if chip_tex == null:
			continue
		var chip_sz := chip_tex.get_size()
		if chip_sz.x < 48.0 or chip_sz.y < 48.0:
			continue
		_cache["chip:" + chip_key] = chip_tex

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

static func draw_chip_icon(canvas: CanvasItem, slot: String, chip_id: String, top_left: Vector2) -> void:
	_ensure_loaded()
	var x := roundi(top_left.x)
	var y := roundi(top_left.y)
	var slot_key := _normalize_chip_slot(slot)
	var id_key := _normalize_chip_id(chip_id)
	var tex := _cache.get("chip:%s:%s" % [slot_key, id_key]) as Texture2D
	if tex != null:
		canvas.draw_texture_rect_region(tex, Rect2(x, y, 16, 16), CHIP_ICON_REGION, Color.WHITE, false, true)
		return
	var art: Array = _CHIP_ART.get(slot_key, _CHIP_ART["head"])
	var accents: Array = _CHIP_ACCENTS.get(id_key, _CHIP_ACCENTS["none"])
	_draw_chip_pixel_art(canvas, art, x, y, accents[0], accents[1], accents[2])

static func draw_circuit_link(canvas: CanvasItem, a: Vector2, b: Vector2, double_arrow := true, active := false) -> void:
	var x0 := roundi(a.x)
	var y0 := roundi(a.y)
	var x1 := roundi(b.x)
	var y1 := roundi(b.y)
	if x0 == x1 and y0 == y1:
		return
	var col: Color = UI.CYAN_BRIGHT if active else UI.CYAN_MID
	var adx := absi(x1 - x0)
	var ady := absi(y1 - y0)
	var sh_ox := 0 if adx >= ady else 1
	var sh_oy := 1 if adx >= ady else 0
	_draw_circuit_pass(canvas, x0, y0, x1, y1, double_arrow, UI.OUTLINE, sh_ox, sh_oy)
	_draw_circuit_pass(canvas, x0, y0, x1, y1, double_arrow, col, 0, 0)

static func _draw_circuit_pass(canvas: CanvasItem, x0: int, y0: int, x1: int, y1: int, double_arrow: bool, color: Color, ox: int, oy: int) -> void:
	var dx := x1 - x0
	var dy := y1 - y0
	var adx := absi(dx)
	var ady := absi(dy)
	var sx := 1 if dx > 0 else (-1 if dx < 0 else 0)
	var sy := 1 if dy > 0 else (-1 if dy < 0 else 0)
	if ady == 0:
		var lx := mini(x0, x1)
		var rx := maxi(x0, x1)
		var span := rx - lx
		if span >= 28:
			var jog := 2 if span >= 40 else 1
			var wing := floori(float(span) * 0.35)
			var j0 := lx + wing
			var j1 := rx - wing
			if j1 - j0 > jog * 2:
				_px(canvas, lx + ox, y0 + oy, j0 - lx + 1, 1, color)
				for s in range(1, jog):
					_px(canvas, j0 + s + ox, y0 - s + oy, 1, 1, color)
				_px(canvas, j0 + jog + ox, y0 - jog + oy, (j1 - jog) - (j0 + jog) + 1, 1, color)
				for s in range(1, jog):
					_px(canvas, j1 - s + ox, y0 - s + oy, 1, 1, color)
				_px(canvas, j1 + ox, y0 + oy, rx - j1 + 1, 1, color)
			else:
				_px(canvas, lx + ox, y0 + oy, span + 1, 1, color)
		else:
			_px(canvas, lx + ox, y0 + oy, span + 1, 1, color)
		var h_depth := 3 if (span >= 8 or (not double_arrow and span >= 5)) else 2
		_draw_arrow_h(canvas, x1 + ox, y0 + oy, sx, h_depth, color)
		if double_arrow:
			_draw_arrow_h(canvas, x0 + ox, y0 + oy, -sx, h_depth, color)
		return
	if adx == 0:
		var ty := mini(y0, y1)
		var by := maxi(y0, y1)
		var span := by - ty
		_px(canvas, x0 + ox, ty + oy, 1, span + 1, color)
		var v_depth := 3 if (span >= 8 or (not double_arrow and span >= 5)) else 2
		_draw_arrow_v(canvas, x0 + ox, y1 + oy, sy, v_depth, color)
		if double_arrow:
			_draw_arrow_v(canvas, x0 + ox, y0 + oy, -sy, v_depth, color)
		return
	if adx == ady:
		_draw_diag_45(canvas, x0 + ox, y0 + oy, sx, sy, adx, color)
		var d_depth := 3 if (adx >= 6 or (not double_arrow and adx >= 3)) else 2
		_draw_arrow_diag(canvas, x1 + ox, y1 + oy, sx, sy, d_depth, color)
		if double_arrow:
			_draw_arrow_diag(canvas, x0 + ox, y0 + oy, -sx, -sy, d_depth, color)
		return
	if adx > ady:
		if double_arrow and adx >= ady + 8:
			var flat := floori(float(adx - ady) * 0.5)
			var d_start_x := x0 + sx * flat
			var d_end_x := d_start_x + sx * ady
			_draw_hline(canvas, x0 + ox, d_start_x + ox, y0 + oy, color)
			_draw_diag_45(canvas, d_start_x + ox, y0 + oy, sx, sy, ady, color)
			_draw_hline(canvas, d_end_x + ox, x1 + ox, y1 + oy, color)
			_draw_arrow_h(canvas, x1 + ox, y1 + oy, sx, 3, color)
			_draw_arrow_h(canvas, x0 + ox, y0 + oy, -sx, 3, color)
		else:
			var elbow_x := x0 + sx * ady
			_draw_diag_45(canvas, x0 + ox, y0 + oy, sx, sy, ady, color)
			_draw_hline(canvas, elbow_x + ox, x1 + ox, y1 + oy, color)
			var b_depth := 3 if absi(x1 - elbow_x) >= 4 else 2
			_draw_arrow_h(canvas, x1 + ox, y1 + oy, sx, b_depth, color)
			if double_arrow:
				var a_depth := 3 if ady >= 3 else 2
				_draw_arrow_diag(canvas, x0 + ox, y0 + oy, -sx, -sy, a_depth, color)
		return
	if double_arrow and ady >= adx + 8:
		var flat := floori(float(ady - adx) * 0.5)
		var d_start_y := y0 + sy * flat
		var d_end_y := d_start_y + sy * adx
		_draw_vline(canvas, x0 + ox, y0 + oy, d_start_y + oy, color)
		_draw_diag_45(canvas, x0 + ox, d_start_y + oy, sx, sy, adx, color)
		_draw_vline(canvas, x1 + ox, d_end_y + oy, y1 + oy, color)
		_draw_arrow_v(canvas, x1 + ox, y1 + oy, sy, 3, color)
		_draw_arrow_v(canvas, x0 + ox, y0 + oy, -sy, 3, color)
	else:
		var elbow_y := y0 + sy * adx
		_draw_diag_45(canvas, x0 + ox, y0 + oy, sx, sy, adx, color)
		_draw_vline(canvas, x1 + ox, elbow_y + oy, y1 + oy, color)
		var b_depth := 3 if absi(y1 - elbow_y) >= 4 else 2
		_draw_arrow_v(canvas, x1 + ox, y1 + oy, sy, b_depth, color)
		if double_arrow:
			var a_depth := 3 if adx >= 3 else 2
			_draw_arrow_diag(canvas, x0 + ox, y0 + oy, -sx, -sy, a_depth, color)

static func _draw_hline(canvas: CanvasItem, x0: int, x1: int, y: int, color: Color) -> void:
	var lx := mini(x0, x1)
	var rx := maxi(x0, x1)
	_px(canvas, lx, y, rx - lx + 1, 1, color)

static func _draw_vline(canvas: CanvasItem, x: int, y0: int, y1: int, color: Color) -> void:
	var ty := mini(y0, y1)
	var by := maxi(y0, y1)
	_px(canvas, x, ty, 1, by - ty + 1, color)

static func _draw_diag_45(canvas: CanvasItem, x0: int, y0: int, sx: int, sy: int, steps: int, color: Color) -> void:
	for i in range(0, steps + 1):
		_px(canvas, x0 + sx * i, y0 + sy * i, 1, 1, color)

static func _draw_arrow_h(canvas: CanvasItem, tx: int, ty: int, sx: int, depth: int, color: Color) -> void:
	for k in range(0, depth):
		_px(canvas, tx - sx * k, ty - k, 1, k * 2 + 1, color)

static func _draw_arrow_v(canvas: CanvasItem, tx: int, ty: int, sy: int, depth: int, color: Color) -> void:
	for k in range(0, depth):
		_px(canvas, tx - k, ty - sy * k, k * 2 + 1, 1, color)

static func _draw_arrow_diag(canvas: CanvasItem, tx: int, ty: int, sx: int, sy: int, depth: int, color: Color) -> void:
	for k in range(0, depth):
		_px(canvas, tx - sx * k, ty, 1, 1, color)
		_px(canvas, tx, ty - sy * k, 1, 1, color)
	if depth >= 3:
		_px(canvas, tx - sx, ty - sy, 1, 1, color)

static func _normalize_chip_slot(slot: String) -> String:
	match slot.strip_edges().to_lower():
		"head", "helmet":
			return "head"
		"body", "armor", "torso":
			return "body"
		"foot", "feet", "boot", "boots":
			return "foot"
		_:
			return slot.strip_edges().to_lower()

static func _normalize_chip_id(chip_id: String) -> String:
	var key := chip_id.strip_edges().to_lower()
	if key.is_empty() or key == "standard" or key == "normal":
		return "none"
	return key

static func _draw_chip_pixel_art(canvas: CanvasItem, rows: Array, ox: int, oy: int, primary: Color, secondary: Color, highlight: Color) -> void:
	for row_idx in rows.size():
		var row: String = rows[row_idx]
		var py := oy + row_idx
		for col_idx in row.length():
			var ch := row[col_idx]
			if ch == ".":
				continue
			var col: Color
			if ch == "A":
				col = primary
			elif ch == "a":
				col = secondary
			elif ch == "H":
				col = highlight
			elif ch == "P":
				col = UI.PANEL_DARK
			else:
				col = _PALETTE.get(ch, UI.METAL_LIGHT)
			_px(canvas, ox + col_idx, py, 1, 1, col)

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
