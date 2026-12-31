extends SceneTree

const Builder := preload("res://scripts/runtime/level_builder.gd")

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var demo := ProjectSettings.globalize_path("res://../tools/tests/fixtures/level_demo.json")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(demo))
	var guards := []
	for item: Dictionary in data.rooms[0].objects:
		if item.kind == "player_start": item.properties.loadout = "buster"
		if item.kind == "guard": guards.append(item.properties)
	for field: String in ["frame", "fire", "template"]:
		var invalid: Dictionary = Builder.Loader.read(demo).level
		for item: Dictionary in invalid.rooms[0].objects:
			if item.kind == "guard": item.properties[field] = "res://unknown.gd"
		if Builder.build(invalid).problems.is_empty():
			push_error("accepted invalid " + field)
			quit(1)
			return
	guards[0].template = "armored_guard"
	guards[1].fire = "heavy"
	var path := "user://test_profiles.json"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	var stage: Node = load("res://scenes/level.tscn").instantiate()
	stage.level_path = ProjectSettings.globalize_path(path)
	root.add_child(stage)
	await physics_frame
	var enemies := {}
	for enemy in get_nodes_in_group("enemy"): enemies[enemy.get_meta("id")] = enemy
	var heavy: RmzClassicEnemy = enemies["intro.guard-a"]
	var light: RmzClassicEnemy = enemies["intro.guard-b"]
	var ok: bool = stage.player.equipped_weapon("main") == "buster" and stage.player.equipped_weapon("sub") == "saber" \
		and heavy._body_collision.shape.size == Vector2(24, 36) and heavy._contact_collision.shape.size == Vector2(26, 37) \
		and light._body_collision.shape.size == Vector2(18, 30) and light.hunter_rest == 105 \
		and heavy.hunter_speed == 90 and heavy.hunter_muzzle().is_equal_approx(Vector2(-52.0 / 3, -25.2))
	# Have the real AI acquire the player, then observe the actual projectile.
	stage.player.position = heavy.position - Vector2(60, 15)
	heavy.cooldown_ticks = 0
	var fired := false
	for tick in 50:
		await physics_frame
		for shot in get_nodes_in_group("enemy_projectile"):
			if shot.shooter == heavy:
				fired = shot.velocity == Vector2(-90, 0)
				break
		if fired: break
	ok = ok and fired
	Input.action_press("main_attack")
	await physics_frame
	Input.action_release("main_attack")
	await physics_frame
	ok = ok and not get_nodes_in_group("player_buster").is_empty()
	print("ED15 profiles ", ok, " fired=", fired)
	quit(0 if ok else 1)
