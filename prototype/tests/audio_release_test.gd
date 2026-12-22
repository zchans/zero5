extends SceneTree

# AUD01. Sounds must be gone after every scene change and before the process
# ends. Without arguments: check each state, then close the window during music.
# `-- exit=<state>` only enters that state and leaves the way a player would, so
# tools/check_audio_exit.sh can read the engine's own leak report for each one.
const STATES := ["factory", "boss", "clear", "foundry", "paused", "sfx", "title", "settings"] # And "left", on exit only.
const ROUNDS := 10

var failures := 0
var sound: Node

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	root.get_node("SessionService").save_path = "user://audio_release_test_missing.json"
	root.get_node("SettingsService").config_path = "user://audio_release_test.cfg"
	sound = root.get_node("SoundService")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("exit="):
			await _enter(arg.trim_prefix("exit="))
			_leave(arg.trim_prefix("exit="))
			return
	for state: String in STATES:
		await _enter(state)
		var sounds := _playbacks()
		_check(not sounds.is_empty(), state + " has a sound to release")
		var start := Time.get_ticks_msec()
		var released: bool = await sound.release_audio()
		var held := sounds.filter(func(item: WeakRef) -> bool: return item.get_ref() != null).size()
		print("AUDIO %s sounds=%d held=%d ms=%d" % [state, sounds.size(), held, Time.get_ticks_msec() - start])
		_check(released and held == 0, state + " still holds a sound")
	await _rounds()
	await _enter("factory")
	if failures:
		push_error("AUDIO RELEASE TEST: %d failure(s)" % failures)
		sound.quit_game(1)
		return
	print("AUDIO RELEASE PASS")
	_leave("factory") # The runner fails on "resources still in use at exit".

func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error(what)

# Title, factory, boss room, title: nothing may keep playing or pile up.
func _rounds() -> void:
	var bus := AudioServer.get_bus_index(&"Music")
	var baseline := 0
	for i in ROUNDS:
		await _enter("boss")
		var sounds := _playbacks()
		await _open("initial_menu")
		await _real(150)
		_check(AudioServer.get_bus_peak_volume_left_db(bus, 0) < -100.0, "music still audible at the title, round %d" % (i + 1))
		_check(sounds.all(func(item: WeakRef) -> bool: return item.get_ref() == null), "round %d left a playback" % (i + 1))
		var objects := int(Performance.get_monitor(Performance.OBJECT_COUNT))
		if i == 0: baseline = objects
		_check(objects <= baseline, "objects grew from %d to %d by round %d" % [baseline, objects, i + 1])
	print("AUDIO rounds=%d objects=%d" % [ROUNDS, baseline])

func _enter(state: String) -> void:
	match state:
		"factory", "boss", "clear":
			await _open("repair_lab")
			if state != "factory":
				current_scene._enter(14)
				await _frames(3)
			_play(current_scene.music)
			if state == "clear":
				current_scene.boss.take_damage(36, current_scene.player.position, "saber")
				await _frames(4)
				_voice()
		"foundry", "paused":
			await _open("foundry")
			_play(current_scene.music)
			await _frames(5)
			if state == "paused": current_scene._open_menu()
		"sfx":
			await _open("initial_menu")
			_voice()
		"left":
			# Its player is freed, so only the wait itself can cover this music.
			await _open("repair_lab")
			_play(current_scene.music)
			await _frames(5)
			change_scene_to_file("res://scenes/initial_menu.tscn")
			await scene_changed
			return
		"title", "settings":
			await _open("repair_lab")
			_play(current_scene.music)
			await _frames(5)
			await _open("initial_menu")
			if state == "settings":
				var menu: SettingsMenu = current_scene.settings_menu
				menu.open_menu()
				menu._page = SettingsMenu.PAGE_SYSTEM
				menu.select_row(2)
				await _frames(20)
				menu._activate_current()
			_voice() # Long enough to still play when the choice is made.
	await _frames(2)

func _leave(state: String) -> void:
	match state:
		"title":
			current_scene.selected_index = current_scene.MENU_ITEMS.size() - 1
			current_scene._activate_selection()
		"settings":
			current_scene.settings_menu._activate_current()
		_:
			# What the engine does when the window's close button is pressed.
			root.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
			root.close_requested.emit()

# Scenes stay silent in headless mode, so start their own players here.
func _play(player: AudioStreamPlayer) -> void:
	if not player.playing: player.play()

func _voice() -> void:
	var voice: AudioStreamPlayer = sound.voices.back() # The game starts from the first.
	voice.stream = preload("res://assets/foundry/shift.ogg")
	voice.play()

func _playbacks() -> Array:
	return root.find_children("*", "AudioStreamPlayer", true, false).filter(
		func(player: AudioStreamPlayer) -> bool: return player.has_stream_playback()
	).map(func(player: AudioStreamPlayer) -> WeakRef: return weakref(player.get_stream_playback()))

func _open(scene: String) -> void:
	paused = false
	change_scene_to_file("res://scenes/%s.tscn" % scene)
	await scene_changed
	await _frames(4)

func _frames(count: int) -> void:
	for i in count: await physics_frame

func _real(ms: int) -> void:
	var end := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < end: await process_frame
