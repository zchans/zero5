extends RefCounted

# Only registered combinations. A map cannot provide paths or executable behavior.
const LOADOUTS := {"settings": true, "buster": true, "saber": true}
const OPTIONS := {"inherit": true, "standard": true, "heavy": true}
const DEFAULTS := {"loadout": "settings", "frame": "inherit", "fire": "inherit"}
const FRAMES := {
	"standard": Vector2(18, 30),
	"heavy": Vector2(24, 36),
}
const SHOTS := {
	"standard": {"speed": 120.0, "rest": 75},
	"heavy": {"speed": 90.0, "rest": 105},
}

static func apply(guard: RmzClassicEnemy, props: Dictionary) -> void:
	var base := "heavy" if props.template == "armored_guard" else "standard"
	var size: Vector2 = FRAMES[base if props.frame == "inherit" else props.frame]
	var shot: Dictionary = SHOTS[base if props.fire == "inherit" else props.fire]
	guard.hunter_size = size
	guard.hunter_speed = shot.speed
	guard.hunter_rest = shot.rest
