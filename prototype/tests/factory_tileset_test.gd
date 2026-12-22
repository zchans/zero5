extends SceneTree

# ART01: Automated audit of all 51 Repair Factory foreground screens (03-53).
# Verifies tileset bank selection against RMZ3 sTilesetOffset, tile/palette
# bounds, H/V/HV flip pixel decoding, cycling-key replacement (pal 6 & pal 11),
# transparent-pixel integrity on solid/hazard cells, internal zone seams, and
# fault-injection counterexamples.
# Reference: prototype/FACTORY_TILESET_AUDIT.md.
const Bank := preload("res://scripts/runtime/factory_bank.gd")
const Map := preload("res://scripts/runtime/factory_map.gd")

# RMZ3 sTilesetOffset for screens 03-53 (mmzret/rmz3@2a28700e landscape.c).
const ORIG_BANK := {
	3:2, 4:2, 5:2, 6:2, 7:2, 8:2, 9:2,
	25:3, 26:3, 27:3, 28:3,
	29:4, 30:4, 31:4, 32:4, 33:4,
	50:4, 51:4, 52:4, 53:4,
}
# The 14 screens with BG2-transparent foreground regions (remaining 37 are 100% opaque).
const TRANSPARENT_SCREENS := [6, 7, 8, 9, 23, 27, 30, 31, 32, 43, 44, 45, 52, 53]
# Exact counts of Bank-4 overhead girder cells on Screens 30 and 32.
const BANK4_GIRDER_CELLS := {30: 16, 32: 26}
# Exact counts of Palette-6 cycling conduit cells (Screens 32, 35, 38, 39).
const PAL6_CONDUIT_CELLS := {32: 6, 35: 6, 38: 6, 39: 6}
# Exact counts of Palette-11 cycling circuit cells (Screens 36, 37, 39, 40, 41).
const PAL11_CIRCUIT_CELLS := {36: 21, 37: 13, 39: 19, 40: 43, 41: 44}
# The only 14 intentional pure-red (#FF0000) indicator pixels (pal 10 ci=1, PlttAnimData046).
const RED_LED_CELLS := {
	52: [Vector2i(8,2), Vector2i(8,3), Vector2i(8,4), Vector2i(8,5), Vector2i(8,6), Vector2i(8,7)],
	53: [Vector2i(2,3), Vector2i(2,4), Vector2i(2,6), Vector2i(2,7),
		Vector2i(3,3), Vector2i(3,4), Vector2i(3,6), Vector2i(3,7)],
}
const FORBIDDEN_KEYS := [
	Color8(0,255,0), Color8(0,0,255), Color8(255,255,0),
	Color8(255,0,255), Color8(0,255,255),
]
const PURE_RED := Color8(255,0,0)
# Frame 0 from PlttAnimData044/045. Keep these independent of Bank's defaults
# so a different ramp or a permutation of the right colors cannot pass.
const CYCLE_FRAME0 := {
	6: [Color8(16,197,255), Color8(0,148,205), Color8(0,106,164), Color8(0,82,139)],
	11: [Color8(255,74,82), Color8(205,49,57), Color8(172,24,32),
		Color8(131,0,16), Color8(98,0,0), Color8(57,0,0)],
}

var checks := 0
var failures := 0
var trace_parts: Array[String] = []


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ART01 " + detail)


func _is_sheet_tile_empty(sheet: Image, index: int) -> bool:
	var src := Vector2i(index % 32, index / 32) * 8
	for y in 8:
		for x in 8:
			if 15 - roundi(sheet.get_pixel(src.x + x, src.y + y).r * 15) != 0:
				return false
	return true


func _scan_screen_image(img: Image, room: int, grid: Dictionary) -> Dictionary:
	var trans_px := 0
	var solid_trans := 0
	var key_hits: Array[Vector2i] = []
	var red_cells := {}
	var red_px := 0
	for my in 10:
		for mx in 15:
			var attr: int = grid.get(Vector2i(mx, my), 0)
			var cell_key := false
			for py in 16:
				for px in 16:
					var c := img.get_pixel(mx * 16 + px, my * 16 + py)
					if c.a == 0.0:
						trans_px += 1
						if attr != 0:
							solid_trans += 1
						continue
					if c in FORBIDDEN_KEYS:
						cell_key = true
					elif c == PURE_RED:
						red_px += 1
						red_cells[Vector2i(mx, my)] = true
			if cell_key:
				key_hits.append(Vector2i(mx, my))
	return {
		"room": room,
		"trans_px": trans_px,
		"solid_trans": solid_trans,
		"key_hits": key_hits,
		"red_px": red_px,
		"red_cells": red_cells,
	}


func _audit_screen(bank_obj: Bank, room: int, bank_override := -1) -> Dictionary:
	var proj_bank := bank_override if bank_override >= 0 else Bank.bank_for(room)
	var orig_bank: int = ORIG_BANK.get(room, 1)
	var hi_tiles := 0
	var hi_pals := 0
	var empty_nonzero := 0
	var out_of_range := 0
	var pal6_conduit := 0
	var pal11_circuit := 0
	var bank4_girder := 0
	var h_flips := 0
	var v_flips := 0
	var hv_flips := 0

	for n in 150:
		var id := bank_obj.screens.decode_u16((room * 150 + n) * 2)
		var cell_pal6 := false
		var cell_pal11 := false
		var cell_girder := false
		for q in 4:
			var entry := bank_obj.tiles.decode_u16(id * 8 + q * 2)
			var index := entry & 511
			var hi := (entry & 512) != 0
			var pal := entry >> 12
			var hf := (entry & 1024) != 0
			var vf := (entry & 2048) != 0
			if hf and vf: hv_flips += 1
			elif hf: h_flips += 1
			elif vf: v_flips += 1
			if hi:
				hi_tiles += 1
				if proj_bank == 1 and index >= 504:
					out_of_range += 1
			if pal >= 9:
				hi_pals += 1
			var sheet_id := proj_bank if hi else 0
			var sheet: Image = bank_obj._images[sheet_id]
			if (hi or index != 0) and _is_sheet_tile_empty(sheet, index):
				empty_nonzero += 1
			var colors: Array = bank_obj._palettes[proj_bank if pal >= 9 else 0]
			var base := (pal - (9 if pal >= 9 else 2)) * 16
			if base < 0 or base + 15 >= colors.size():
				out_of_range += 1
			if not hi and pal == 6 and index in [333, 362, 363, 364]:
				cell_pal6 = true
			if hi and pal == 11 and proj_bank == 1 and index >= 425 and index <= 476:
				cell_pal11 = true
			if hi and pal == 11 and index >= 259 and index <= 273:
				cell_girder = true
		if cell_pal6: pal6_conduit += 1
		if cell_pal11: pal11_circuit += 1
		if cell_girder: bank4_girder += 1

	var img := Image.create(240, 160, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	var grid := {}
	var stamped := bank_obj.stamp(room, proj_bank, Vector2i.ZERO, img, grid)
	var px := _scan_screen_image(img, room, grid)
	return {
		"room": room,
		"proj_bank": proj_bank,
		"orig_bank": orig_bank,
		"stamped": stamped,
		"hi_tiles": hi_tiles,
		"hi_pals": hi_pals,
		"empty_nonzero": empty_nonzero,
		"out_of_range": out_of_range,
		"pal6_conduit": pal6_conduit,
		"pal11_circuit": pal11_circuit,
		"bank4_girder": bank4_girder,
		"flips": Vector3i(h_flips, v_flips, hv_flips),
		"image": img,
		"grid": grid,
		"px": px,
	}


func _verify_flip_cell(bank_obj: Bank, room: int, cell: Vector2i, expect_h: bool, expect_v: bool, ignore_flip := false) -> bool:
	var img := Image.create(240, 160, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	var grid := {}
	var b := Bank.bank_for(room)
	if not bank_obj.stamp(room, b, Vector2i.ZERO, img, grid):
		return false
	var mid := bank_obj.screens.decode_u16((room * 150 + cell.y * 15 + cell.x) * 2)
	var matched_flag := false
	for q in 4:
		var entry := bank_obj.tiles.decode_u16(mid * 8 + q * 2)
		var hf := (entry & 1024) != 0
		var vf := (entry & 2048) != 0
		if hf == expect_h and vf == expect_v:
			matched_flag = true
		var idx := entry & 511
		var pal := entry >> 12
		var sheet: Image = bank_obj._images[b if (entry & 512) else 0]
		var colors: Array = bank_obj._palettes[b if pal >= 9 else 0]
		var base := (pal - (9 if pal >= 9 else 2)) * 16
		var src := Vector2i(idx % 32, idx / 32) * 8
		var dst := cell * 16 + Vector2i(q % 2, q / 2) * 8
		for y in 8:
			for x in 8:
				var u := x if ignore_flip else (7 - x if hf else x)
				var v := y if ignore_flip else (7 - y if vf else y)
				var val := 15 - roundi(sheet.get_pixel(src.x + u, src.y + v).r * 15)
				var expected: Color = colors[base + val] if val != 0 else Color.TRANSPARENT
				if img.get_pixel(dst.x + x, dst.y + y) != expected:
					return false
	return matched_flag


func _matches_cycle(bank_obj: Bank, pal: int) -> bool:
	var colors: Array = bank_obj._palettes[0].slice(76, 80) if pal == 6 else bank_obj._palettes[1].slice(42, 48)
	return colors == CYCLE_FRAME0[pal]


func _matches_screen(img: Image, room: int, screens: Dictionary) -> bool:
	return img.get_data() == screens[room]


func _audit_zones(screens: Dictionary) -> void:
	var seen_rooms := {}
	var adapted_seams: Array[String] = []
	for z in Map.ZONES.size():
		var map := Map.new()
		var ok := map.decode(Map.Zone.new(Map.Factory.SPECS[z]))
		_check(ok, "Z%02d decode failed" % (z + 1))
		if not ok:
			continue
		var rows: Array = Map.ZONES[z][1]
		var h := rows.size()
		var w: int = rows[0].size()
		_check(map.size == Vector2i(w * 240, h * 160), "Z%02d image size mismatch" % (z + 1))
		for ry in h:
			for rx in w:
				var room: int = rows[ry][rx]
				if room == 0:
					continue
				seen_rooms[room] = z + 1
				# Verify zero forbidden key colors in decoded zone image slice.
				var slice := map.image.get_region(Rect2i(rx * 240, ry * 160, 240, 160))
				# Compare the actual room in Map.decode with the independently stamped
				# screen. A stale selection in Map can bypass Bank.bank_for entirely.
				_check(_matches_screen(slice, room, screens),
					"Z%02d Scr %02d decoded RGBA differs from single-screen stamp" % [z + 1, room])
				var sub_grid := {}
				for cy in 10:
					for cx in 15:
						sub_grid[Vector2i(cx, cy)] = map.grid.get(Vector2i(rx * 15 + cx, ry * 10 + cy), 0)
				var px := _scan_screen_image(slice, room, sub_grid)
				_check(px["key_hits"].is_empty(), "Z%02d Scr %02d leaked cycling key colors at %s" % [z + 1, room, px["key_hits"]])
				_check(px["solid_trans"] == 0, "Z%02d Scr %02d has %d transparent pixels in solid/hazard cells" % [z + 1, room, px["solid_trans"]])
				# Check Zone 13 inverted seam (49v50) and ensure no unexpected vertical full-span ceiling seam exists elsewhere.
				if ry + 1 < h and rows[ry + 1][rx] != 0:
					var lower: int = rows[ry + 1][rx]
					var open_to_solid := 0
					for cx in range(4, 14):
						var top_a: int = map.grid.get(Vector2i(rx * 15 + cx, ry * 10 + 9), 0)
						var bot_a: int = map.grid.get(Vector2i(rx * 15 + cx, (ry + 1) * 10), 0)
						if top_a == 0 and bot_a == 1:
							open_to_solid += 1
					if open_to_solid >= 8:
						adapted_seams.append("Z%02d:%02dv%02d(%d)" % [z + 1, room, lower, open_to_solid])
	_check(seen_rooms.size() == 51, "expected 51 unique route screens across 15 zones, got %d" % seen_rooms.size())
	_check(adapted_seams == ["Z13:49v50(10)"], "unexpected adapted vertical seams %s" % [adapted_seams])
	trace_parts.append("seams=" + ",".join(adapted_seams))


func _counterexamples(bank_obj: Bank, screens: Dictionary) -> void:
	# 1. Wrong bank on Screen 30 (old bank 3) and Screen 32 (old bank 1) drops girder transparency.
	var s30_ok := _audit_screen(bank_obj, 30, 4)
	var s30_bad := _audit_screen(bank_obj, 30, 3)
	_check(s30_ok["px"]["trans_px"] > s30_bad["px"]["trans_px"],
		"counterexample: Scr 30 bank 3 did not differ from bank 4")
	var s32_ok := _audit_screen(bank_obj, 32, 4)
	var s32_bad := _audit_screen(bank_obj, 32, 1)
	_check(s32_ok["px"]["trans_px"] > s32_bad["px"]["trans_px"],
		"counterexample: Scr 32 bank 1 did not differ from bank 4")

	_check(not _matches_screen(s30_bad["image"], 30, screens), "counterexample: accepted stale map bank on Scr 30")
	_check(not _matches_screen(s32_bad["image"], 32, screens), "counterexample: accepted stale map bank on Scr 32")

	# 2. Unpatched factory0 pal 6 leaks RGBY placeholder keys (including opaque #00FF00) on 6 cells of Scr 32.
	var unpatched0 := Bank.new()
	_check(unpatched0.read(), "counterexample bank read failed")
	unpatched0._palettes[0][76] = Color8(111, 21, 222)
	_check(not _matches_cycle(unpatched0, 6), "counterexample: missed altered pal 6 color")
	unpatched0._palettes[0][76] = Color8(255, 0, 0)
	unpatched0._palettes[0][77] = Color8(0, 255, 0)
	unpatched0._palettes[0][78] = Color8(0, 0, 255)
	unpatched0._palettes[0][79] = Color8(255, 255, 0)
	unpatched0._blocks.clear()
	var s32_raw := _audit_screen(unpatched0, 32, 4)
	_check(s32_raw["px"]["key_hits"].size() == 6,
		"counterexample: unpatched pal 6 expected 6 key cells on Scr 32, got %d" % s32_raw["px"]["key_hits"].size())

	# 3. Unpatched factory1 pal 11 leaks RGBYCM placeholder keys on Scr 36.
	var unpatched1 := Bank.new()
	_check(unpatched1.read(), "counterexample bank1 read failed")
	unpatched1._palettes[1][42] = CYCLE_FRAME0[11][1]
	unpatched1._palettes[1][43] = CYCLE_FRAME0[11][0]
	_check(not _matches_cycle(unpatched1, 11), "counterexample: missed swapped pal 11 colors")
	var raw11 := [Color8(255,0,0), Color8(255,0,255), Color8(255,255,0),
		Color8(0,255,0), Color8(0,255,255), Color8(0,0,255)]
	for i in 6: unpatched1._palettes[1][42 + i] = raw11[i]
	unpatched1._blocks.clear()
	var s36_raw := _audit_screen(unpatched1, 36, 1)
	_check(s36_raw["px"]["key_hits"].size() == 12 and s36_raw["px"]["red_cells"].size() > 0,
		"counterexample: unpatched pal 11 expected 12 key cells + pure red on Scr 36, got %d/%d" % [
			s36_raw["px"]["key_hits"].size(), s36_raw["px"]["red_cells"].size()])

	# 4. Transparent pixel injected into a solid cell is detected immediately.
	var img: Image = s30_ok["image"].duplicate()
	img.set_pixel(0, 0, Color.TRANSPARENT) # (0,0) on Scr 30 is attr=0x1 solid wall
	var solid_scan := _scan_screen_image(img, 30, s30_ok["grid"])
	_check(solid_scan["solid_trans"] == 1,
		"counterexample: injected solid transparency was missed (%d)" % solid_scan["solid_trans"])

	# 5. Flip verifier detects pixel-level mismatch if flip bits are ignored on V-flip / HV-flip cells.
	_check(not _verify_flip_cell(bank_obj, 6, Vector2i(11, 4), false, true, true),
		"counterexample: flip verifier failed to reject unflipped pixels on Scr 06 (11,4)")
	_check(not _verify_flip_cell(bank_obj, 9, Vector2i(11, 6), true, true, true),
		"counterexample: flip verifier failed to reject unflipped pixels on Scr 09 (11,6)")
	print("TILESET counterexamples detected: wrong_bank_30, wrong_bank_32, raw_pal6, raw_pal11, solid_alpha, flip_pixels, changed_pal6, swapped_pal11")


func _run() -> void:
	if not Map.available():
		push_error("Restore factory assets before running factory_tileset_test")
		quit(1)
		return
	var bank_obj := Bank.new()
	_check(bank_obj.read(), "Bank.read() failed")
	if failures:
		quit(1)
		return
	_check(Bank.bank_for(54) == 1 and Bank.bank_for(55) == 1, "alternate rooms 54-55 must stay on bank 1")

	for pal in CYCLE_FRAME0:
		_check(_matches_cycle(bank_obj, pal), "pal %d frame-0 colors or order differ" % pal)
	var screens := {}
	var total_red_px := 0
	var actual_trans_screens: Array[int] = []
	var pal6_pixels_total := 0
	var pal11_pixels_total := 0

	for room in range(3, 54):
		var res := _audit_screen(bank_obj, room)
		screens[room] = res["image"].get_data()
		var px: Dictionary = res["px"]
		_check(res["stamped"], "Scr %02d failed to stamp" % room)
		_check(res["out_of_range"] == 0, "Scr %02d has %d out-of-range tile/palette entries" % [room, res["out_of_range"]])
		_check(res["empty_nonzero"] == 0, "Scr %02d references %d empty non-zero tiles" % [room, res["empty_nonzero"]])
		if res["orig_bank"] == 2:
			_check(res["hi_tiles"] == 0 and res["hi_pals"] == 0 and res["proj_bank"] == 1,
				"Scr %02d bank-2 fallback invalid hi=%d pal=%d proj=%d" % [room, res["hi_tiles"], res["hi_pals"], res["proj_bank"]])
		else:
			_check(res["proj_bank"] == res["orig_bank"],
				"Scr %02d bank mismatch proj=%d orig=%d" % [room, res["proj_bank"], res["orig_bank"]])

		_check(px["key_hits"].is_empty(), "Scr %02d leaked forbidden key colors at %s" % [room, px["key_hits"]])
		_check(px["solid_trans"] == 0, "Scr %02d has %d transparent pixels in solid/hazard cells" % [room, px["solid_trans"]])
		if px["trans_px"] > 0:
			actual_trans_screens.append(room)

		# Verify expected pure-red LEDs only on Screens 52 and 53.
		var expected_leds: Array = RED_LED_CELLS.get(room, []).duplicate()
		var actual_led_cells: Array = px["red_cells"].keys()
		actual_led_cells.sort()
		expected_leds.sort()
		_check(actual_led_cells == expected_leds,
			"Scr %02d unexpected pure-red cells %s vs %s" % [room, actual_led_cells, expected_leds])
		_check(px["red_px"] == expected_leds.size(),
			"Scr %02d expected %d pure-red pixels got %d" % [room, expected_leds.size(), px["red_px"]])
		total_red_px += px["red_px"]

		# Verify tracked Bank-4 girder, Pal-6 conduit, and Pal-11 circuit cell counts.
		if BANK4_GIRDER_CELLS.has(room):
			_check(res["bank4_girder"] == BANK4_GIRDER_CELLS[room],
				"Scr %02d girder cells=%d expected %d" % [room, res["bank4_girder"], BANK4_GIRDER_CELLS[room]])
		if PAL6_CONDUIT_CELLS.has(room):
			_check(res["pal6_conduit"] == PAL6_CONDUIT_CELLS[room],
				"Scr %02d pal6 conduit cells=%d expected %d" % [room, res["pal6_conduit"], PAL6_CONDUIT_CELLS[room]])
			for y in 160:
				for x in 240:
					if res["image"].get_pixel(x, y) in CYCLE_FRAME0[6]:
						pal6_pixels_total += 1
		if PAL11_CIRCUIT_CELLS.has(room):
			_check(res["pal11_circuit"] == PAL11_CIRCUIT_CELLS[room],
				"Scr %02d pal11 circuit cells=%d expected %d" % [room, res["pal11_circuit"], PAL11_CIRCUIT_CELLS[room]])
			for y in 160:
				for x in 240:
					if res["image"].get_pixel(x, y) in CYCLE_FRAME0[11]:
						pal11_pixels_total += 1

		# Verify exact Bank-4 transparent pixel counts on fixed Screens 30 & 32.
		if room == 30:
			_check(px["trans_px"] == 11582, "Scr 30 bank-4 trans_px=%d expected 11582" % px["trans_px"])
		elif room == 32:
			_check(px["trans_px"] == 21090, "Scr 32 bank-4 trans_px=%d expected 21090" % px["trans_px"])

		var f: Vector3i = res["flips"]
		trace_parts.append("%02d:b%d:t%d:f%d/%d/%d" % [room, res["proj_bank"], px["trans_px"], f.x, f.y, f.z])

	_check(actual_trans_screens == TRANSPARENT_SCREENS,
		"transparent screen set mismatch %s vs %s" % [actual_trans_screens, TRANSPARENT_SCREENS])
	_check(total_red_px == 14, "expected 14 intentional red LED pixels total, got %d" % total_red_px)
	_check(pal6_pixels_total == 368, "expected 368 patched pal-6 conduit pixels across 4 screens, got %d" % pal6_pixels_total)
	_check(pal11_pixels_total == 2589, "expected 2589 patched pal-11 circuit pixels across 5 screens, got %d" % pal11_pixels_total)

	# Verify exact pixel decoding on H-flip, V-flip and HV-flip cells.
	_check(_verify_flip_cell(bank_obj, 6, Vector2i(11, 4), false, true), "V-flip pixel mismatch Scr 06 (11,4)")
	_check(_verify_flip_cell(bank_obj, 6, Vector2i(13, 5), false, true), "V-flip pixel mismatch Scr 06 (13,5)")
	_check(_verify_flip_cell(bank_obj, 9, Vector2i(11, 6), true, true), "HV-flip pixel mismatch Scr 09 (11,6)")
	_check(_verify_flip_cell(bank_obj, 49, Vector2i(14, 0), false, true), "V-flip pixel mismatch Scr 49 (14,0)")
	_check(_verify_flip_cell(bank_obj, 3, Vector2i(1, 0), true, false), "H-flip pixel mismatch Scr 03 (1,0)")

	_audit_zones(screens)
	_counterexamples(bank_obj, screens)

	var trace := "|".join(trace_parts).hash()
	print("TILESET RESULT screens=51 zones=15 checks=%d failures=%d pal6_px=%d pal11_px=%d red_led=%d trace=%d" % [
		checks, failures, pal6_pixels_total, pal11_pixels_total, total_red_px, trace])
	quit(1 if failures else 0)
