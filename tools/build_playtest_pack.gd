extends SceneTree
# Build with the same Godot version as the Windows runner. Only include imported
# resources used by the game, never the editor's scan cache or the screenshots.
var pack := PCKPacker.new()
var failed := false
var included := {}

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or args[1] not in ["local", "portable"]:
		push_error("Expected output path and local or portable")
		quit(1)
		return
	var out := args[0]
	if pack.pck_start(out) != OK:
		push_error("Cannot create " + out)
		quit(1)
		return
	var config := FileAccess.get_file_as_string("res://project.godot")
	config = config.replace("[application]", "[application]\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name=\"FerricPlaytest\"")
	var cfg := out + ".cfg"
	var file := FileAccess.open(cfg,FileAccess.WRITE)
	if file == null:
		quit(1)
		return
	file.store_string(config)
	file.close()
	_add("res://project.godot",cfg)
	for path in ["default_bus_layout.tres",".godot/global_script_class_cache.cfg"]:
		_add("res://" + path)
	for dir in ["scripts","scenes","assets"]:
		_tree("res://" + dir)
	if args[1] == "local":
		# Raw bytes are decoded at runtime. Keep these out of portable builds.
		for path in preload("res://scripts/runtime/factory_map.gd").SOURCES + preload("res://scripts/runtime/hellbat_frames.gd").sources():
			_add(path)
		for dir in ["rmz3_hud","rmz3_menu/weapons","rmz3_menu/cursors","rmz3_menu/backgrounds","rmz3_menu/metasprites/chip_icon","rmz3_classic_enemies","zero_mmz3/frames","zero_mmz3/resources","zero_mmz3/ladder_effects","zero_mmz3/library/frames","zero_mmz3/library/resources"]:
			_tree("res://assets_local/" + dir)
		for path in ["library/catalog.json","oam_reference/manifest.json"]:
			_add("res://assets_local/zero_mmz3/" + path)
	var result := pack.flush()
	DirAccess.remove_absolute(cfg)
	if result != OK or failed:
		push_error("Playtest build failed. Import the project before rebuilding.")
		quit(1)
		return
	print("Packed ",included.size()," runtime files into ",out)
	quit()

func _tree(dir: String) -> void:
	for subdir in DirAccess.get_directories_at(dir):
		_tree(dir.path_join(subdir))
	for name in DirAccess.get_files_at(dir):
		var path := dir.path_join(name)
		match name.get_extension():
			"import":
				var metadata := ConfigFile.new()
				if metadata.load(path) != OK or not metadata.has_section_key("remap","path"):
					push_error("Missing import metadata: " + path)
					failed = true
					continue
				_add(path)
				_add(metadata.get_value("remap","path"))
			"tres", "gd", "gdshader", "tscn", "json", "res", "txt":
				if not (name.ends_with(".tres") and FileAccess.file_exists(path.get_basename()+".res")):
					_add(path)

func _add(path: String, source: String = "") -> void:
	if included.has(path):
		return
	if pack.add_file(path,source if source else path) != OK:
		push_error("Cannot pack " + path)
		failed = true
	included[path] = true
