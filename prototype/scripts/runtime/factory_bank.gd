extends RefCounted

const ROOT := "res://assets_local/rmz3_world/backgrounds/"
const BANK := ROOT + "tilesets/factory/factory"
const STAGE := ROOT + "stages/repair_factory/"
const SOURCES := [STAGE+"screen.bin", STAGE+"metatile.bin", STAGE+"metatile_attr.bin",
	BANK+"0.png",BANK+"0.pal",BANK+"1.png",BANK+"1.pal",
	BANK+"3.png",BANK+"3.pal",BANK+"4.png",BANK+"4.pal"]
# Static frame-0 colors for stage palette cycling slots (mmzret/rmz3@2a28700e
# src/data/animation/palette.sx: PlttAnimData044 pal 6 ci 12..15, PlttAnimData045 pal 11 ci 10..15).
const PAL6_CYCLE_DEFAULT := [
	Color8(16,197,255), Color8(0,148,205), Color8(0,106,164), Color8(0,82,139),
]
const PAL11_CYCLE_DEFAULT := [
	Color8(255,74,82), Color8(205,49,57), Color8(172,24,32),
	Color8(131,0,16), Color8(98,0,0), Color8(57,0,0),
]
var screens := PackedByteArray()
var tiles := PackedByteArray()
var attributes := PackedByteArray()
var _images := {}
var _palettes := {}
var _blocks := {}

# Matches RMZ3 sTilesetOffset for banks 1, 3 and 4. Screens 03-09 originally use
# BG2-only bank 2 and reference zero tiles >= 512 or palettes >= 9 on foreground.
static func bank_for(room: int) -> int:
	if (room >= 29 and room <= 33) or (room >= 50 and room <= 53): return 4
	if room >= 25 and room <= 28: return 3
	return 1

func read() -> bool:
	screens = FileAccess.get_file_as_bytes(STAGE+"screen.bin")
	tiles = FileAccess.get_file_as_bytes(STAGE+"metatile.bin")
	attributes = FileAccess.get_file_as_bytes(STAGE+"metatile_attr.bin")
	if screens.size() != 114*300 or tiles.size() != 4*attributes.size():
		return false
	for id in [0,1,3,4]:
		var path := BANK+str(id)
		var sheet := Image.new()
		if sheet.load_png_from_buffer(FileAccess.get_file_as_bytes(path+".png")) != OK or sheet.get_size() != Vector2i(256,128):
			return false
		var lines := FileAccess.get_file_as_string(path+".pal").strip_edges().split("\n")
		var colors: Array[Color] = []
		for i in range(3,lines.size()):
			var rgb := lines[i].strip_edges().split(" ",false)
			if rgb.size() != 3: return false
			colors.append(Color8(int(rgb[0]),int(rgb[1]),int(rgb[2])))
		# Replace raw RGBYCM palette-cycling keys with frame 0 of the stage cycle tables.
		if id == 0:
			if colors.size() < 112: return false
			for i in PAL6_CYCLE_DEFAULT.size(): colors[76+i] = PAL6_CYCLE_DEFAULT[i]
		elif id == 1:
			if colors.size() < 64: return false
			for i in PAL11_CYCLE_DEFAULT.size(): colors[42+i] = PAL11_CYCLE_DEFAULT[i]
		_images[id] = sheet
		_palettes[id] = colors
	return true

func stamp(room: int, bank: int, origin: Vector2i, image: Image, grid: Dictionary) -> bool:
	if room < 0 or room*300+300 > screens.size(): return false
	for n in 150:
		var pos := origin + Vector2i(n%15,n/15)
		var id := screens.decode_u16((room*150+n)*2)
		if id*8+8 > tiles.size(): return false
		grid[pos] = attributes.decode_u16(id*2)
		var picture := block(id,bank)
		if picture == null: return false
		image.blit_rect(picture,Rect2i(0,0,16,16),pos*16)
	return true

# Number of the 16 px tile at a cell of an original screen.
func tile(room: int, cell: Vector2i) -> int:
	return screens.decode_u16((room*150 + cell.y*15 + cell.x)*2)

func attribute(id: int) -> int:
	return attributes.decode_u16(id*2)

func block(id: int, bank: int) -> Image:
	var key := Vector2i(bank,id)
	if not _blocks.has(key):
		var picture := _block(id,bank)
		if picture == null: return null
		_blocks[key] = picture
	return _blocks[key]

func _block(id: int, bank: int) -> Image:
	var block := Image.create(16,16,false,Image.FORMAT_RGBA8)
	block.fill(Color.TRANSPARENT)
	for q in 4:
		var entry := tiles.decode_u16(id*8+q*2)
		var index := entry & 511
		var palette := entry >> 12
		var sheet: Image = _images[bank if entry & 512 else 0]
		var colors: Array = _palettes[bank if palette >= 9 else 0]
		var base := (palette - (9 if palette >= 9 else 2))*16
		if base < 0 or base+15 >= colors.size(): return null
		var src := Vector2i(index%32,index/32)*8
		var dst := Vector2i(q%2,q/2)*8
		for y in 8:
			for x in 8:
				var u := 7-x if entry & 1024 else x
				var v := 7-y if entry & 2048 else y
				var pixel := 15-roundi(sheet.get_pixel(src.x+u,src.y+v).r*15)
				if pixel:
					block.set_pixel(dst.x+x,dst.y+y,colors[base+pixel])
	return block
