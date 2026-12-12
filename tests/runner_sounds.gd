extends SceneTree
## Takbo's runner sounds, lively like an endless runner: a whoosh when the child swipes to
## another lane (none at the edge of the road), a springy leap over the stream for RAGASA
## with a thump on landing, and a sliding drop for DAPA. Also in Isla Loro's Paligsahan.
## Uses its own profile file, never the learners'. Run from the project folder:
##   godot --headless --path . -s res://tests/runner_sounds.gd

const WAITING := 1  ## RunningScreen.State (named here: the test loads before the autoloads)
const PROFILES := "user://runner_sound_profiles.json"

var _failures: Array[String] = []
var _checks := 0
var _sfx: GDScript
var _played: Array = []  ## every effect started, in order


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var store: Node = root.get_node("Store")
	DirAccess.remove_absolute(PROFILES)
	store.profiles_path = PROFILES
	store.attempt_log.logs_dir = "user://runner_sound_logs"
	store.load_profiles()
	store.sign_in("TESTRUNSFX", 4)
	for area_id in store.current.areas:
		store.current.areas[area_id].unlocked = true
	_sfx = load("res://scripts/ui/sfx.gd")
	_sfx.settings_path = "user://runner_sound_settings.cfg"
	for key in ["run_swipe", "run_jump", "run_slide"]:
		check(_sfx.SOUNDS.has(key) and _sfx.VOLUME.has(key), "Sfx knows %s and its loudness" % key)
	root.child_entered_tree.connect(func(n: Node) -> void:
		if n is AudioStreamPlayer:
			_played.append(n.stream))
	await _check("res://scenes/world/takbo.tscn", "takbo", "Takbo")
	await _check("res://scenes/world/takbo_paligsahan.tscn", "paligsahan", "Isla Loro Paligsahan")
	DirAccess.remove_absolute(PROFILES)
	DirAccess.remove_absolute("user://runner_sound_settings.cfg")
	print("runner sounds: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAILED: " + failure)
	quit(1 if not _failures.is_empty() else 0)


func _check(path: String, station: String, where: String) -> void:
	var screen: Node = load(path).instantiate()
	screen.area_id = "daw_raw"
	screen.station_id = station
	root.add_child(screen)
	await process_frame

	# Lane swipes: a whoosh each time the child really moves.
	screen.lane = 1
	var mark := _mark()
	screen.change_lane(-1)
	check(screen.lane == 0 and _new(mark, "run_swipe") == 1, "%s: a swipe left whooshes" % where)
	mark = _mark()
	screen.change_lane(-1)
	check(screen.lane == 0 and _new(mark, "run_swipe") == 0, "%s: no whoosh at the edge of the road" % where)
	mark = _mark()
	screen.change_lane(1)
	screen.change_lane(1)
	check(screen.lane == 2 and _new(mark, "run_swipe") == 2, "%s: two swipes right, two whooshes" % where)
	var swipe := InputEventMouseButton.new()
	swipe.button_index = MOUSE_BUTTON_LEFT
	swipe.pressed = true
	swipe.position = Vector2(700, 400)
	screen._unhandled_input(swipe)
	var lift := swipe.duplicate()
	lift.pressed = false
	lift.position = Vector2(500, 400)
	mark = _mark()
	screen._unhandled_input(lift)
	check(screen.lane == 1 and _new(mark, "run_swipe") == 1, "%s: a finger swipe whooshes too" % where)

	# The moves: a springy leap with a landing thump, a slide for DAPA.
	mark = _mark()
	screen._start_move(RuleEngine.FORM_R, screen.MOVE_TIME)
	check(_new(mark, "run_jump") == 1 and _new(mark, "run_slide") == 0, "%s: the leap plays the springy jump" % where)
	screen._end_move()
	check(_new(mark, "land") == 1, "%s: a thump when the leap lands" % where)
	mark = _mark()
	screen._start_move(RuleEngine.FORM_D, screen.MOVE_TIME)
	check(_new(mark, "run_slide") == 1 and _new(mark, "run_jump") == 0, "%s: DAPA plays the slide" % where)
	screen._end_move()
	check(_new(mark, "land") == 0, "%s: no landing thump after DAPA" % where)

	# A real gate: the right move's sound plays when the child reaches the obstacle.
	for i in 600:
		if screen.state == WAITING:
			break
		await process_frame
	var shown: Dictionary = screen.current_round()
	var form := RuleEngine.FORM_R if String(shown.answer) == RuleEngine.word_for(shown.pair, RuleEngine.FORM_R) else RuleEngine.FORM_D
	mark = _mark()
	screen.choose(shown.answer)
	await create_timer(screen.APPROACH_TIME + 0.2).timeout
	var key := "run_jump" if form == RuleEngine.FORM_R else "run_slide"
	check(_new(mark, key) == 1, "%s: passing a gate plays the move's sound (%s)" % [where, key])
	screen.queue_free()
	await process_frame


## A mark in the list of started effects; give it to _new.
func _mark() -> int:
	return _played.size()


## How many `sound` effects started since `mark`.
func _new(mark: int, sound: String) -> int:
	return _played.slice(mark).count(_sfx.SOUNDS[sound])


func check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)
