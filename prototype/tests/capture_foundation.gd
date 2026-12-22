extends SceneTree

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	root.get_node("SessionService").save_path = "user://capture_foundation_unused.json"
	var title: Node2D = load("res://scenes/initial_menu.tscn").instantiate()
	root.add_child(title)
	await _save("title")
	title.settings_menu.open_menu()
	await _settle()
	await _save("title_controls")
	title.queue_free()
	await process_frame
	var lab: Node2D = load("res://scenes/interaction_lab.tscn").instantiate()
	root.add_child(lab)
	await _settle()
	await _save("interaction")
	lab.player.position = Vector2(120,125)
	for i in 3: await physics_frame
	Input.action_press("move_up")
	for i in 30: await physics_frame
	Input.action_release("move_up")
	if not is_instance_valid(lab.player.ladder):
		push_error("Ladder capture must show a climbing player")
		quit(1)
		return
	await _save("ladder")
	Input.action_press("main_attack")
	for i in 3: await physics_frame
	await _save("ladder_saber")
	Input.action_release("main_attack")
	for i in 28: await physics_frame
	lab.manual_paused = true
	paused = true
	lab.settings_menu.open_menu()
	await _settle()
	for page in 5:
		lab.settings_menu.set_page(page)
		await _settle()
		await _save("pause_%d" % page)
	lab.settings_menu.set_page(0)
	await _settle()
	lab.settings_menu.select_row(0)
	lab.settings_menu._activate_current()
	await _save("weapon_selector")
	paused = false
	root.get_node("SoundService").quit_game()

func _settle() -> void:
	for i in 20:
		await physics_frame

func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var path := "res://screenshots/foundation/" + name + ".png"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	root.get_texture().get_image().save_png(path)
	print("CAPTURED ", name)
