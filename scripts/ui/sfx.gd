class_name Sfx
extends RefCounted
## Sound effects and the sea's ambience. The sounds are made from code
## (tools/audio/make_sounds.py), so they need no licence. Each effect plays on its own
## player at the root, so it finishes even when the screen that started it closes, with a
## small random pitch so repeated sounds do not grate.

const SOUNDS := {
	"tap": preload("res://assets/audio/tap.wav"),
	"coin": preload("res://assets/audio/coin.wav"),
	"correct": preload("res://assets/audio/correct.wav"),
	"miss": preload("res://assets/audio/miss.wav"),
	"splash": preload("res://assets/audio/splash.wav"),
	"cast": preload("res://assets/audio/cast.wav"),
	"fanfare": preload("res://assets/audio/fanfare.wav"),
	"talk": preload("res://assets/audio/talk.wav"),
}
const WAVES := preload("res://assets/audio/waves.wav")
## Loudness of each effect (dB), so the mix stays even: taps quiet, rewards clear.
const VOLUME := {"tap": -10.0, "coin": -8.0, "correct": -4.0, "miss": -6.0, "splash": -7.0,
		"cast": -9.0, "fanfare": -3.0, "talk": -9.0}
const AMBIENCE_DB := -14.0


## Plays an effect. `from` is any node in the tree.
static func play(from: Node, sound: String, pitch_jitter := 0.06) -> void:
	if from == null or not from.is_inside_tree() or not SOUNDS.has(sound):
		return
	var player := AudioStreamPlayer.new()
	player.stream = SOUNDS[sound]
	player.volume_db = VOLUME.get(sound, -6.0)
	player.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	player.finished.connect(player.queue_free)
	from.get_tree().root.add_child(player)
	player.play()


## The waves, looping quietly under a scene; stops when the scene closes.
static func ambience(owner: Node) -> AudioStreamPlayer:
	var stream: AudioStreamWAV = WAVES
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = stream.data.size() / 2  # 16-bit mono: two bytes per frame
	var player := AudioStreamPlayer.new()
	player.name = "Waves"
	player.stream = stream
	player.volume_db = AMBIENCE_DB
	player.autoplay = true
	owner.add_child(player)
	return player
