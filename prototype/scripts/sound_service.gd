extends Node

var cache: Dictionary = {}
var voices: Array[AudioStreamPlayer] = []
var cursor := 0
var _quitting := false
# The audio server drops a stopped sound only after a few more mixes. Quitting
# before that leaks the playback and its stream, so every exit waits here.
const RELEASE_MIN_MS := 100 # Covers sounds whose player is already gone.
const RELEASE_MAX_MS := 500
const PROFILES := {"relay": [840.0, 0.25], "alarm": [385.0, 0.23], "impact": [105.0, 0.09], "clear": [1320.0, 0.6], "jump": [550.0, 0.05], "dash": [180.0, 0.09], "saber": [900.0, 0.07], "buster": [1200.0, 0.04], "hurt": [120.0, 0.12], "pickup": [1500.0, 0.12], "death": [90.0, 0.25]}

func _ready() -> void:
	get_tree().auto_accept_quit = false
	for i in 8:
		var voice := AudioStreamPlayer.new()
		voice.bus = &"SFX"
		add_child(voice)
		voices.append(voice)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit_game()

func quit_game(exit_code := 0) -> void:
	if _quitting: return
	_quitting = true
	await release_audio()
	get_tree().quit(exit_code)

# Stops every sound and waits until the audio server has let go of them.
# Real time, because --fixed-fps runs frames faster than the mixer.
func release_audio() -> bool:
	var start := Time.get_ticks_msec()
	var held: Array[WeakRef] = []
	while true:
		# Repeat, in case something started a sound while waiting.
		for player: AudioStreamPlayer in get_tree().root.find_children("*", "AudioStreamPlayer", true, false):
			if player.has_stream_playback(): # Unlike `playing`, true while paused.
				held.append(weakref(player.get_stream_playback()))
				player.stop()
		held = held.filter(func(sound: WeakRef) -> bool: return sound.get_ref() != null)
		var waited := Time.get_ticks_msec() - start
		if waited >= RELEASE_MAX_MS or (held.is_empty() and waited >= RELEASE_MIN_MS): break
		await get_tree().process_frame
	return held.is_empty()

func play(kind: String) -> void:
	if DisplayServer.get_name() == "headless" or not PROFILES.has(kind):
		return
	if not cache.has(kind):
		var profile: Array = PROFILES[kind]
		var rate := 22050
		var count := int(float(profile[1]) * rate)
		var data := PackedByteArray()
		data.resize(count * 2)
		for i in count:
			var progress := float(i) / count
			var wave := sin(TAU * float(profile[0]) * (1.0 - progress * 0.35) * i / rate)
			data.encode_s16(i * 2, int(wave * (1.0 - progress) * 5500))
		var stream := AudioStreamWAV.new()
		stream.mix_rate = rate
		stream.format = AudioStreamWAV.FORMAT_16_BITS
		stream.data = data
		cache[kind] = stream
	var voice := voices[cursor]
	cursor = (cursor + 1) % voices.size()
	voice.stream = cache[kind]
	voice.play()
