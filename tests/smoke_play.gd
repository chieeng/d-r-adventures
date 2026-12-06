extends SceneTree
## Automated play-through of the wired game: start screen -> home island -> Maglayag ->
## sail to Isla Bukal -> win Pampang, Palengke and the contest -> back home -> Mang Ambo
## builds the boat -> sail past the buoys to Isla Loro. Uses its own profile and log
## files, never the learners' ones. Run from the project folder:
##   godot --headless --path . -s res://tests/smoke_play.gd

## Same as SailScreen.BUOY_LINE_Z. Screen class names are not used here because this
## script compiles before the Store autoload exists.
const BUOY_LINE_Z := -85.0

var _failures: Array[String] = []
var _main: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var store: Node = root.get_node("Store")
	DirAccess.remove_absolute("user://smoke_profiles.json")
	store.profiles_path = "user://smoke_profiles.json"
	store.attempt_log.logs_dir = "user://smoke_logs"
	store.load_profiles()

	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await _frames(2)
	var start: Node = _main.screen()
	check(_is(start, "start_screen"), "opens on the start screen")
	_check_export_button(start, store)
	start._sign_in("SMOKE-1", 4)
	await _frames(2)
	check(_main.screen().has_signal("talk_chosen"), "home island after sign-in")
	var hud: CanvasLayer = _main.screen().get_node("HUD")
	check(hud.stats.visible, "HUD stats shown")

	# Hut opens Isla Ko, Balik closes it.
	_main.screen().talk_chosen.emit("hut")
	await _frames(2)
	check(_main._isla_ko != null, "Isla Ko opens")
	_main._isla_ko._show_journal()
	_main._isla_ko.closed.emit()
	await _frames(2)

	# Mang Ambo without coins or medal.
	_main.screen().talk_chosen.emit("mang_ambo")
	check(not store.current.boat, "no boat without coins and medal")

	# Maglayag -> sea -> dock at Isla Bukal.
	_main.screen().talk_chosen.emit("dock")
	await _frames(2)
	var sea: Node = _main.screen()
	check(_is(sea, "sail_screen"), "Maglayag opens the sea")
	await _sail_north(sea)
	check(sea._vessel.position.z >= BUOY_LINE_Z, "raft stops at the buoys")
	sea.place_at("din_rin")
	await _frames(3)
	check(sea._hud.talk_panel.visible, "docking question at Isla Bukal")
	sea._hud.talk_panel._answer(true)
	await _frames(2)
	check(_is(_main.screen(), "island_screen"), "Dumaong opens the island hub")

	for station_id in ["pampang", "palengke", "paligsahan"]:
		_main.screen().station_chosen.emit(station_id)
		await _frames(2)
		var station: Node = _main.screen()
		# Pampang is the 3D fishing scene (cast first, then a move); the others are 2D.
		# The fish only comes up at the bite, so it is recorded after the move.
		var fishing := _is(station, "fishing_screen")
		check(fishing == (station_id == "pampang"), station_id + " opens the right scene")
		var fish_seen := {}
		if fishing:
			check(station.cast(), "Pampang: the cast works")
			var first: Dictionary = station.current_round()
			var missed: Dictionary = station.choose("x")
			check(not missed.correct and not missed.feedback.hint.is_empty(), "Pampang: a miss shows the hint")
			check(station.fish_shown() != "fish_plain", "Pampang: a miss brings back the tail")
			for button: Button in station.move_buttons().values():
				check(button.visible and button.icon != null and not button.text.is_empty(), "Pampang: move button with icon and word")
			station.choose(first.answer)
			station.next()
		var rounds := 0
		while station._pass_message.is_empty() and rounds < 300:
			if fishing:
				station.cast()
			var shown: Dictionary = station.current_round()
			var words: Array = station.answer_words()
			if station._trainer.station_type == StationTypes.REPAIR and not shown.answer in words:
				station._show_move_buttons()  # IBALIK, then the move
			station.choose(shown.answer)
			if fishing:
				fish_seen[station.fish_shown()] = true  # the fish out after the bite
			if station._pass_message.is_empty():
				if fishing:
					station.next()
				else:
					station._on_next()
			rounds += 1
			if rounds % 20 == 0:
				await _frames(1)
		check(not station._pass_message.is_empty(), "%s passed (%d rounds)" % [station_id, rounds])
		if fishing:
			check(fish_seen.has("fish_plain"), "Pampang: help fades to the plain fish")
			check(fish_seen.has("fish_open") or fish_seen.has("fish_shut"), "Pampang: a tail fish under full help")
			station.next()
		else:
			station._on_next()
		await _frames(2)
		check(_is(_main.screen(), "island_screen"), "back to the hub after " + station_id)

	check(store.current.areas.din_rin.mastered, "Isla Bukal medal")
	check(store.current.areas.daw_raw.unlocked, "Isla Loro unlocked")
	check(store.current.coins >= 50, "earned at least 50 coins (%d)" % store.current.coins)

	# Back to sea, home, Mang Ambo builds the boat.
	_main.screen().to_sea.emit()
	await _frames(2)
	_main.screen().place_at("")
	await _frames(3)
	_main.screen()._hud.talk_panel._answer(true)
	await _frames(2)
	check(_main.screen().has_signal("talk_chosen"), "docked at home")
	var coins_before: int = store.current.coins
	_main.screen().talk_chosen.emit("mang_ambo")
	check(store.current.boat, "boat built")
	check_eq(store.current.coins, coins_before - 50, "50 coins taken")

	# With the boat, Isla Loro is reachable.
	_main.screen().talk_chosen.emit("dock")
	await _frames(2)
	sea = _main.screen()
	await _sail_north(sea)
	check(sea._vessel.position.z < BUOY_LINE_Z, "boat passes the buoys")
	sea.place_at("daw_raw")
	await _frames(3)
	sea._hud.talk_panel._answer(true)
	await _frames(2)
	check(_is(_main.screen(), "island_screen") and _main.screen().area_id == "daw_raw", "docked at Isla Loro")
	_main.screen().station_chosen.emit("takbo")
	await _frames(2)
	var takbo: Node = _main.screen()
	var shown: Dictionary = takbo.current_round()
	var result: Dictionary = takbo.choose("x")
	check(not result.correct and not result.feedback.hint.is_empty(), "running feedback")
	takbo.choose(shown.answer)

	var saved := FileAccess.get_file_as_string("user://smoke_profiles.json")
	check(saved.contains("\"boat\": true"), "boat saved")
	print("smoke play: %d failed" % _failures.size())
	for failure in _failures:
		printerr("FAIL " + failure)
	quit(0 if _failures.is_empty() else 1)


func _is(node: Object, script_name: String) -> bool:
	return node != null and node.get_script() != null \
			and String(node.get_script().resource_path).ends_with("/%s.gd" % script_name)


func check(condition: bool, what: String) -> void:
	if not condition:
		_failures.append(what)


func check_eq(actual: Variant, expected: Variant, what: String) -> void:
	check(actual == expected, "%s (got %s, expected %s)" % [what, actual, expected])


## Starts just south of the buoys and holds the joystick up for a second.
func _sail_north(sea: Node) -> void:
	sea._vessel.position = Vector3(0, 0, BUOY_LINE_Z + 3)
	sea._joystick = Vector2(0, -1)
	await _frames(60)
	sea._joystick = Vector2.ZERO


func _frames(count: int) -> void:
	for i in count:
		await process_frame


## Export button (REQ-502): one tap makes one ZIP, and while the save dialog is open
## the button is disabled, so repeated taps make no extra ZIPs. Headless has no system
## dialog, so the button comes back at once; an open dialog is simulated.
func _check_export_button(start: Node, store: Node) -> void:
	var exports := "user://smoke_exports"
	store.attempt_log.exports_dir = exports
	DirAccess.make_dir_recursive_absolute(exports)
	for file_name in DirAccess.get_files_at(exports):
		DirAccess.remove_absolute(exports.path_join(file_name))
	var button: Button = start.get_node("ExportButton")
	start._export()
	check(DirAccess.get_files_at(exports).size() == 1, "one tap makes one ZIP")
	check(not button.disabled, "button back when there is no save dialog")
	button.disabled = true  # as while the save dialog is open
	start._export()
	start._export()
	check(DirAccess.get_files_at(exports).size() == 1, "no extra ZIPs while the dialog is open")
	start._on_export_place_chosen(false, PackedStringArray(), 0)
	check(not button.disabled, "Cancel brings the button back")
	start._message.text = ""
