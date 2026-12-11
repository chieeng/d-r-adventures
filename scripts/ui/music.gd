class_name Music
extends Node
## Calm background music and the island ambience (waves and birds).
## The music starts on the start screen and keeps playing, without restarting, from screen
## to screen; each kind of place sets how loud the music, the waves and the birds are, and
## the change fades over about a second. While the read-aloud voice (Speech) speaks,
## everything dips (DUCK_DB) so the sentence stays clear, then comes back slowly.
## All three are loops made from code (tools/audio/make_music.py), so they need no
## licence. They play on the Master bus, so the pause panel's Tunog: Sarado (Sfx.set_muted)
## silences them too. Main adds one Music node and calls go_to() on every screen change.

const MUSIC := preload("res://assets/audio/music_calm.ogg")
const WAVES := preload("res://assets/audio/amb_waves.ogg")
const BIRDS := preload("res://assets/audio/amb_birds.ogg")

const OFF := -80.0  ## a layer at OFF is stopped, so it costs nothing
const LAYERS: Array[String] = ["music", "waves", "birds"]
## Loudness (dB) of each layer at each kind of place. The music sits well under the
## sound effects (-3 to -10 dB) and lower again at the stations, where the child reads.
const PLACES := {
	"start": {"music": -13.0, "waves": -22.0, "birds": OFF},
	"home": {"music": -15.0, "waves": -16.0, "birds": -13.0},     # home island, Isla Ko
	"island": {"music": -15.0, "waves": -17.0, "birds": -13.0},   # Isla Bukal / Isla Loro hubs
	"sea": {"music": -15.0, "waves": -12.0, "birds": OFF},        # sailing: waves, no birds
	"station": {"music": -18.0, "waves": -20.0, "birds": -17.0},  # Pampang, Palengke, Takbo ...
	"quiet": {"music": -18.0, "waves": OFF, "birds": OFF},        # the plain 2D station screen
}
const DUCK_DB := -9.0      ## how much lower everything goes while the voice speaks
const DUCK_HOLD := 0.6     ## s: duck at once when Speech.say() starts (the phone is a bit slow to report it)
const FADE_SPEED := 45.0   ## dB per second between places (about 1.5 s from silent to playing)
const DUCK_DOWN := 40.0    ## dB per second going under the voice
const DUCK_UP := 6.0       ## dB per second coming back after it

var place := ""
var players := {}            ## layer -> AudioStreamPlayer
var level := {}              ## layer -> dB now (before ducking)
var target := {}             ## layer -> dB wanted at this place
var duck := 0.0              ## dB now, 0 .. DUCK_DB
## Says whether the read-aloud voice is speaking; tests replace it.
var speaking: Callable = func() -> bool: return Speech.is_speaking(DUCK_HOLD)


## The kind of place a screen is (a key of PLACES).
static func place_for(screen: Node) -> String:
	if screen is StartScreen:
		return "start"
	if screen.has_signal("talk_chosen"):
		return "home"
	if screen is SailScreen:
		return "sea"
	if screen is IslandScreen:
		return "island"
	if screen is FishingScreen or screen is RunningScreen:
		return "station"
	return "quiet"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # the music goes on under the pause panel
	for layer in LAYERS:
		var stream: AudioStreamOggVorbis = {"music": MUSIC, "waves": WAVES, "birds": BIRDS}[layer]
		stream.loop = true
		var player := AudioStreamPlayer.new()
		player.name = layer.capitalize()
		player.stream = stream
		player.bus = &"Master"
		player.volume_db = OFF
		add_child(player)
		players[layer] = player
		level[layer] = OFF
		target[layer] = OFF


## Fades to the loudness of `new_place` (a key of PLACES). The music carries on from
## where it is; a layer that was off starts from the beginning.
func go_to(new_place: String) -> void:
	if not PLACES.has(new_place):
		new_place = "quiet"
	place = new_place
	for layer in LAYERS:
		target[layer] = float(PLACES[place][layer])
		if target[layer] > OFF and not players[layer].playing:
			players[layer].play()


func _process(delta: float) -> void:
	var want_duck := DUCK_DB if speaking.call() else 0.0
	duck = move_toward(duck, want_duck, (DUCK_DOWN if want_duck < duck else DUCK_UP) * delta)
	for layer in LAYERS:
		level[layer] = move_toward(level[layer], target[layer], FADE_SPEED * delta)
		var player: AudioStreamPlayer = players[layer]
		player.volume_db = level[layer] + duck
		if level[layer] <= OFF and player.playing:
			player.stop()


## On a phone, the music stops while the game is in the background and goes on after.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_RESUMED:
		for player: AudioStreamPlayer in players.values():
			player.stream_paused = what == NOTIFICATION_APPLICATION_PAUSED
