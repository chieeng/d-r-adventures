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
	# the big move buttons (MoveButton): what the tap does, not whether it was right
	"rolyo": preload("res://assets/audio/move_rolyo.wav"),
	"dagit": preload("res://assets/audio/move_dagit.wav"),
	"ragasa": preload("res://assets/audio/move_ragasa.wav"),
	"dapa": preload("res://assets/audio/move_dapa.wav"),
	"sariwa": preload("res://assets/audio/move_sariwa.wav"),
	"ibalik": preload("res://assets/audio/move_ibalik.wav"),
	"jump": preload("res://assets/audio/jump.wav"),  # TALON (Player)
	"land": preload("res://assets/audio/land.wav"),
	# footsteps (Player): two of each, left and right foot
	"step_sand_1": preload("res://assets/audio/step_sand_1.wav"),
	"step_sand_2": preload("res://assets/audio/step_sand_2.wav"),
	"step_wood_1": preload("res://assets/audio/step_wood_1.wav"),
	"step_wood_2": preload("res://assets/audio/step_wood_2.wav"),
	# the Takbo runner (RunningScreen): lane swipe, the leap over the stream, the DAPA slide
	"run_swipe": preload("res://assets/audio/run_swipe.wav"),
	"run_jump": preload("res://assets/audio/run_jump.wav"),
	"run_slide": preload("res://assets/audio/run_slide.wav"),
}
const WAVES := preload("res://assets/audio/waves.wav")
## Loudness of each effect (dB), so the mix stays even: taps quiet, rewards clear.
const VOLUME := {"tap": -10.0, "coin": -8.0, "correct": -4.0, "miss": -6.0, "splash": -7.0,
		"cast": -9.0, "fanfare": -3.0, "talk": -9.0,
		"rolyo": -9.0, "dagit": -9.0, "ragasa": -9.0, "dapa": -8.0, "sariwa": -9.0, "ibalik": -9.0,
		"jump": -10.0, "land": -11.0,
		"step_sand_1": -19.0, "step_sand_2": -19.0, "step_wood_1": -17.0, "step_wood_2": -17.0,
		"run_swipe": -9.0, "run_jump": -7.0, "run_slide": -7.0}
const AMBIENCE_DB := -14.0
## Sound on/off (the pause panel's Tunog button) is kept per device, not per player.
const SETTINGS_PATH := "user://settings.cfg"

static var settings_path := SETTINGS_PATH  ## tests point this at their own file


## True when the sound is off. Mutes the Master bus, so effects, the waves and any
## later music all go quiet; the read-aloud voice (Speech) is the device's own and stays.
static func is_muted() -> bool:
	return AudioServer.is_bus_mute(0)


## Turns the sound off (true) or on (false) and remembers it on this device.
static func set_muted(muted: bool) -> void:
	AudioServer.set_bus_mute(0, muted)
	var config := ConfigFile.new()
	config.load(settings_path)  # keeps any other setting already saved
	config.set_value("sound", "muted", muted)
	config.save(settings_path)


## Applies the saved sound setting (called once when the game opens).
static func load_setting() -> void:
	var config := ConfigFile.new()
	var muted := false
	if config.load(settings_path) == OK:
		muted = bool(config.get_value("sound", "muted", false))
	AudioServer.set_bus_mute(0, muted)


## Plays an effect. `from` is any node in the tree. `pitch` above 1 makes it higher and
## shorter (a small splash), below 1 lower and longer (a big one).
static func play(from: Node, sound: String, pitch_jitter := 0.06, pitch := 1.0) -> void:
	if from == null or not from.is_inside_tree() or not SOUNDS.has(sound):
		return
	var player := AudioStreamPlayer.new()
	player.stream = SOUNDS[sound]
	player.volume_db = VOLUME.get(sound, -6.0)
	player.pitch_scale = pitch * (1.0 + randf_range(-pitch_jitter, pitch_jitter))
	player.finished.connect(player.queue_free)
	player.process_mode = Node.PROCESS_MODE_ALWAYS  # a tap on the pause panel still clicks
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
