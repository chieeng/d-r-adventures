extends SceneTree
## TALON: a hop sound and a soft landing thump on the home island and the hubs.
## Water sounds at the dock: in Pampang the line whooshes out on a cast and the hook
## drops in with a small splash; ROLYO or DAGIT makes a splash in the water. In Palengke,
## IBALIK throws the fish back and it lands with a big splash, then the hook goes in.
## Uses its own profile file, never the learners'. Run from the project folder:
##   godot --headless --path . -s res://tests/splash_sounds.gd

const PROFILES := "user://splash_profiles.json"

var _failures: Array[String] = []
var _checks := 0
var _main: Node
var _store: Node
var _sfx: GDScript
var _played: Array = []  ## every effect started, in order (a short one is gone when it ends)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_store = root.get_node("Store")
	DirAccess.remove_absolute(PROFILES)
	_store.profiles_path = PROFILES
	_store.attempt_log.logs_dir = "user://splash_logs"
	_store.load_profiles()
	_sfx = load("res://scripts/ui/sfx.gd")
	_sfx.settings_path = "user://splash_settings.cfg"
	root.size = Vector2i(1280, 720)
	root.child_entered_tree.connect(func(n: Node) -> void:
		if n is AudioStreamPlayer:
			_played.append(n.stream))
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await _frames(2)
	_main.screen()._sign_in("TESTSPLASH", 4)
	for area_id in _store.current.areas:
		_store.current.areas[area_id].unlocked = true
	await _frames(2)

	# TALON on the home island: a hop up, then a soft thump on landing.
	var player: Node = _main.screen()._player
	await create_timer(0.5).timeout  # standing on the ground
	var hop := _mark()
	player.jump()
	await create_timer(0.3).timeout
	check(_new(hop, "jump") == 1, "TALON plays the jump sound")
	check(_new(hop, "land") == 0, "no landing sound while in the air")
	await create_timer(1.0).timeout
	check(_new(hop, "land") == 1, "a soft thump when the child lands")
	_main.show_island("din_rin")
	await _frames(3)
	await create_timer(0.5).timeout
	hop = _mark()
	_main.screen()._player.jump()
	await create_timer(1.3).timeout
	check(_new(hop, "jump") == 1 and _new(hop, "land") == 1, "TALON sounds on the island hub too")

	# Pampang: cast, the hook drops in, then DAGIT.
	_main.show_station("pampang", "din_rin")
	await _frames(3)
	var pampang: Node = _main.screen()
	var before := _mark()
	check(pampang.cast(), "Pampang casts")
	check(_new(before, "cast") == 1, "the cast whooshes")
	before = _mark()
	await create_timer(pampang.CAST_TIME + 0.3).timeout
	check(_new(before, "splash") == 1, "the hook drops into the water with a splash")
	before = _mark()
	pampang.move_buttons()["d"].pressed.emit()  # DAGIT
	check(_new(before, "splash") == 1, "DAGIT splashes in the water")
	check(_new(before, "dagit") == 1, "and DAGIT still plays its own sound")

	# Palengke: IBALIK, the fish lands in the sea, then the hook.
	_main.show_station("palengke", "din_rin")
	await _frames(3)
	var palengke: Node = _main.screen()
	check(palengke.on_stall(), "a fish is on Aling Nena's stall")
	before = _mark()
	check(palengke.throw_back(), "IBALIK throws the fish back")
	check(_new(before, "splash") == 0, "no splash before the fish reaches the water")
	await create_timer(palengke.THROW_TIME + 0.1).timeout
	check(_new(before, "splash") == 1, "the thrown fish lands in the sea with a splash")
	before = _mark()
	await create_timer(palengke.CAST_TIME + 0.3).timeout
	check(_new(before, "splash") == 1, "then the hook goes in with a small splash")
	before = _mark()
	palengke.move_buttons()["r"].pressed.emit()  # ROLYO
	check(_new(before, "splash") == 1, "ROLYO splashes in the water at the market too")

	# Tunog: Sarado silences the splashes too (Master bus).
	var any: Array = _sounds()
	check(not any.is_empty() and any.all(func(p: AudioStreamPlayer) -> bool: return p.bus == &"Master"),
			"every effect plays on the Master bus, so Tunog: Sarado silences it")
	_finish()


func _sounds() -> Array:
	return root.get_children().filter(func(n: Node) -> bool: return n is AudioStreamPlayer)


## A mark in the list of started effects; give it to _new.
func _mark() -> int:
	return _played.size()


## How many `sound` effects started since `mark`.
func _new(mark: int, sound: String) -> int:
	return _played.slice(mark).count(_sfx.SOUNDS[sound])


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _finish() -> void:
	_main.queue_free()
	await _frames(2)
	DirAccess.remove_absolute(PROFILES)
	DirAccess.remove_absolute("user://splash_settings.cfg")
	print("splash sounds: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAILED: " + failure)
	quit(1 if not _failures.is_empty() else 0)
