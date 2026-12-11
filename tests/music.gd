extends SceneTree
## Background music and island ambience: the calm music starts on the start screen and
## carries on, without restarting, through the home island, the sea, the island hubs and
## the stations; waves and birds play on the islands, only waves at sea; the music is
## lower at the stations; everything dips while the read-aloud voice speaks and comes
## back after; Tunog: Sarado silences it (Master bus); it keeps playing under the pause
## panel; the loops are OGG, loop, and stay small.
## Uses its own profile and settings files, never the learners'. Run from the project folder:
##   godot --headless --path . -s res://tests/music.gd

const PROFILES := "user://music_profiles.json"
const SETTINGS := "user://music_settings.cfg"

var _failures: Array[String] = []
var _checks := 0
var _main: Node
var _store: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_store = root.get_node("Store")
	DirAccess.remove_absolute(PROFILES)
	DirAccess.remove_absolute(SETTINGS)
	_store.profiles_path = PROFILES
	_store.attempt_log.logs_dir = "user://music_logs"
	_store.load_profiles()
	var sfx: GDScript = load("res://scripts/ui/sfx.gd")
	sfx.settings_path = SETTINGS
	root.size = Vector2i(1280, 720)

	_check_files()

	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await _frames(2)
	var music: Node = _main.music
	check(music != null and music.get_parent() == _main, "main has the Music node")
	if music == null:
		_finish()
		return
	music.speaking = func() -> bool: return false  # no voice in this test unless we say so

	_check_place(music, "start", "start screen")
	check(music.players.music.playing, "the music plays on the start screen")
	check(not music.players.birds.playing, "no birds on the start screen")
	_settle(music)
	check_near(music.players.music.volume_db, music.PLACES.start.music, "the music fades up to its start-screen level")
	var first_music: AudioStreamPlayer = music.players.music

	_main.screen()._sign_in("TESTMUSIC", 4)
	for area_id in _store.current.areas:
		_store.current.areas[area_id].unlocked = true
	await _frames(2)
	_check_place(music, "home", "home island")
	check(music.players.birds.playing and music.players.waves.playing, "birds and waves on the home island")
	check(music.players.music == first_music and music.players.music.playing,
			"the music carries on into the game (same player, still playing)")
	check(music.players.birds.volume_db < -40.0, "the birds fade in, not at once")
	_settle(music)
	for layer in music.LAYERS:
		check_near(music.players[layer].volume_db, music.PLACES.home[layer], "home island %s level" % layer)

	# Isla Ko over the home island keeps the home sound.
	_main.show_isla_ko()
	await _frames(2)
	check_eq(music.place, "home", "Isla Ko keeps the home island sound")
	_main._isla_ko.closed.emit()
	await _frames(2)

	_main.show_sea()
	await _frames(2)
	_check_place(music, "sea", "sea")
	_settle(music)
	check(not music.players.birds.playing, "the birds stop at sea")
	check(music.players.waves.playing and music.players.music.playing, "waves and music at sea")
	check(music.PLACES.sea.waves > music.PLACES.home.waves, "the waves are louder at sea")

	for area_id in ["din_rin", "daw_raw"]:
		_main.show_island(area_id)
		await _frames(2)
		_check_place(music, "island", "island hub " + area_id)
		_settle(music)
		check(music.players.birds.playing, "birds on the island hub " + area_id)

	for pair in [["din_rin", "pampang"], ["din_rin", "palengke"], ["din_rin", "paligsahan"],
			["daw_raw", "takbo"], ["daw_raw", "paligsahan"]]:
		_main.show_station(pair[1], pair[0])
		await _frames(2)
		_check_place(music, "station", "%s %s" % pair)
	check(music.PLACES.station.music < music.PLACES.island.music, "the music is lower at the stations")
	var plain: Node = load("res://scripts/screens/station_screen.gd").new()
	check_eq(music.get_script().place_for(plain), "quiet", "the plain 2D station screen is quiet (music only)")
	plain.free()
	check(music.players.music == first_music and music.players.music.playing, "still the same music, never restarted")

	# Read-aloud: everything dips under the voice, then comes back slowly.
	_settle(music)
	var base: float = music.players.music.volume_db
	music.speaking = func() -> bool: return true
	music._process(0.5)
	check_near(music.players.music.volume_db, base + music.DUCK_DB, "the music dips under the voice")
	check_near(music.players.waves.volume_db, music.level.waves + music.DUCK_DB, "the ambience dips too")
	music.speaking = func() -> bool: return false
	music._process(0.5)
	check(music.players.music.volume_db < base - 1.0, "it comes back slowly, not at once")
	music._process(2.0)
	check_near(music.players.music.volume_db, base, "and is back after the sentence")
	check(not load("res://scripts/ui/speech.gd").is_speaking(), "no voice speaking in the test (headless)")

	# Sound off (pause panel's Tunog) silences the music; it is on the Master bus.
	for layer in music.LAYERS:
		check_eq(music.players[layer].bus, &"Master", "%s plays on the Master bus" % layer)
	sfx.set_muted(true)
	check(AudioServer.is_bus_mute(0), "Tunog: Sarado mutes the Master bus (music, waves, birds)")
	sfx.set_muted(false)
	check(not AudioServer.is_bus_mute(0), "Tunog: Bukas brings them back")

	# Under the pause panel the music goes on (and can still dip and fade).
	_main.pause_menu.open()
	await _frames(1)
	check(paused and music.can_process(), "the music keeps going while paused")
	_main.pause_menu.close()

	# Phone sent to the background: the music waits, then goes on.
	music._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	check(music.players.music.stream_paused, "the music waits while the app is in the background")
	music._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(not music.players.music.stream_paused, "and goes on when the child comes back")

	# The pause panel's button back to the start screen: back to the start-screen sound.
	# (Called start_button after the UI work renamed it, menu_button before.)
	var menu: Node = _main.pause_menu
	var to_start: Button = menu.get("start_button") if menu.get("start_button") != null else menu.get("menu_button")
	menu.open()
	to_start.pressed.emit()
	await _frames(2)
	_check_place(music, "start", "start screen after the pause panel's back-to-start button")
	_settle(music)
	check(not music.players.birds.playing, "the birds stop on the start screen")
	check(music.players.music == first_music and music.players.music.playing, "the music is still the same one")
	_finish()


func _check_files() -> void:
	var total := 0
	for name in ["music_calm", "amb_waves", "amb_birds"]:
		var path := "res://assets/audio/%s.ogg" % name
		var stream: AudioStream = load(path)
		check(stream is AudioStreamOggVorbis, name + " is OGG Vorbis")
		if stream is AudioStreamOggVorbis:
			check(stream.loop, name + " loops (loop=true in its .import)")
			check(stream.get_length() >= 25.0, "%s is a long loop (%.0f s)" % [name, stream.get_length()])
		var file := FileAccess.open(path, FileAccess.READ)
		if file:
			total += file.get_length()
	check(total < 1024 * 1024, "the three loops add under 1 MB to the APK (%d KB)" % (total / 1024))


func _check_place(music: Node, want: String, where: String) -> void:
	check_eq(music.place, want, "the sound of the " + where)
	for layer in music.LAYERS:
		var on: bool = float(music.PLACES[want][layer]) > music.OFF
		if on:
			check(music.players[layer].playing, "%s plays on the %s" % [layer, where])


## Runs the fades to the end.
func _settle(music: Node) -> void:
	for i in 10:
		music._process(0.5)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func check_eq(got, want, what: String) -> void:
	check(got == want, "%s (got %s, want %s)" % [what, got, want])


func check_near(got: float, want: float, what: String) -> void:
	check(absf(got - want) < 0.05, "%s (got %.2f, want %.2f)" % [what, got, want])


func _finish() -> void:
	paused = false
	if _main:
		_main.queue_free()
	await _frames(2)
	DirAccess.remove_absolute(PROFILES)
	DirAccess.remove_absolute(SETTINGS)
	print("music: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAILED: " + failure)
	quit(1 if not _failures.is_empty() else 0)
