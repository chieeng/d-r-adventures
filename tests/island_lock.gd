extends SceneTree
## Islands open one by one: at the start only Isla Tahanan and Isla Bukal; Isla Loro
## after the Isla Bukal medal (its Paligsahan, the mastery gate); Isla Kabibe (the 3rd
## island) after the Isla Loro medal; Isla 4 and the review island are not built, so
## they stay locked. A locked island shows a padlock at sea and on the home
## signpost, and sailing to it says what to finish first. TEST codes and the debug
## setting open everything for the team.
## Run from the project folder:
##   godot --headless --path . -s res://tests/island_lock.gd
## (The Store autoload is reached through the tree: this script compiles before it exists.)

## SailScreen.planned_names(3): the islands still to come after the three built ones.
const PLANNED: Array[String] = ["Isla 4", "Isla ng Balik-aral"]

var _failures: Array[String] = []
var _checks := 0
var _store: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_store = root.get_node("Store")
	_store.profiles_path = "user://lock_profiles.json"
	_store.attempt_log.logs_dir = "user://lock_logs"
	_store.profiles = {}
	_test_rule()
	_test_lines()
	_test_tester_and_setting()
	_test_icon()
	await _test_sea()
	await _test_signpost()
	ProjectSettings.set_setting(IslandLock.UNLOCK_ALL_SETTING, false)
	print("island lock: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		printerr("FAIL " + failure)
	quit(0 if _failures.is_empty() else 1)


func _test_rule() -> void:
	_store.sign_in("LOCK-1", 4)
	var path := IslandLock.path(_store.areas, PLANNED)
	_check(_store.is_area_open("din_rin"), "Isla Bukal is open at the start")
	_check(not _store.is_area_open("daw_raw"), "Isla Loro is locked at the start")
	_check(_store.make_trainer("daw_raw", "takbo") == null, "no station of a locked island can be played")
	for i in range(2, path.size()):
		_check(not IslandLock.is_open_at(_store.current, path, i), "%s is locked" % path[i].name)
	_check_eq(IslandLock.first_locked(_store.current, path), 1, "Isla Loro is the next island to open")

	# Win the Isla Bukal Paligsahan: the gate opens Isla Loro.
	_win(_store.current, "din_rin")
	_check(_store.current.areas.din_rin.mastered, "the Isla Bukal medal is won")
	_check(_store.is_area_open("daw_raw"), "the medal opens Isla Loro")
	_check_eq(IslandLock.first_locked(_store.current, path), 2, "Isla Kabibe is next, still locked")

	# Win the Isla Loro Paligsahan: the gate opens Isla Kabibe.
	_win(_store.current, "daw_raw")
	_check(_store.is_area_open("dito_diyan"), "the Isla Loro medal opens Isla Kabibe")
	_check_eq(IslandLock.first_locked(_store.current, path), 3, "Isla 4 is next, not built")


## Plays the island's Paligsahan right until the gate passes (the real Trainer).
func _win(profile: Dictionary, area_id: String) -> void:
	for context: String in ["vowel", "consonant", "wy", "exception"]:
		profile.help[context] = {"level": 0, "streak": 0}
	for station_id: String in profile.areas[area_id].stations:
		if station_id != "paligsahan":
			profile.areas[area_id].stations[station_id].passed = true  # the stations before the contest
	var trainer: Trainer = _store.make_trainer(area_id, "paligsahan")
	if trainer == null:
		_check(false, "Paligsahan of %s opens" % area_id)
		return
	var rounds := 0
	while not trainer.area_passed() and rounds < 300:
		var shown := trainer.next_round()
		_store.answer(trainer, shown.answer)
		rounds += 1


func _test_lines() -> void:
	var fresh := Profile.create("ANA-04", 4, _store.areas)
	var path := IslandLock.path(_store.areas, PLANNED)
	_check_eq(IslandLock.locked_line(fresh, path, 0), "", "no lock line for the open Isla Bukal")
	_check_eq(IslandLock.locked_line(fresh, path, 1), Texts.ISLAND_LOCKED % ["Isla Loro", "Isla Bukal"],
			"Isla Loro says to win Isla Bukal's Paligsahan first")
	_check_eq(IslandLock.locked_line(fresh, path, 2), Texts.ISLAND_LOCKED % ["Isla Kabibe", "Isla Loro"],
			"Isla Kabibe says to win Isla Loro's Paligsahan first")
	_check_eq(IslandLock.locked_line(fresh, path, 4), Texts.ISLAND_COMING_SOON % "Isla ng Balik-aral",
			"the review island (after an island not built yet) is coming soon")
	fresh.areas.din_rin.mastered = true
	fresh.areas.daw_raw.unlocked = true
	fresh.areas.daw_raw.mastered = true
	fresh.areas.dito_diyan.unlocked = true
	_check_eq(IslandLock.locked_line(fresh, path, 2), "", "with Isla Loro won, Isla Kabibe is open")
	fresh.areas.dito_diyan.mastered = true
	_check_eq(IslandLock.locked_line(fresh, path, 3), Texts.ISLAND_COMING_SOON % "Isla 4",
			"with Isla Kabibe won, Isla 4 is coming soon")
	for line: String in [Texts.ISLAND_LOCKED % ["Isla Kabibe", "Isla Loro"], Texts.ISLAND_COMING_SOON % "Isla 4"]:
		_check(line.length() <= 90, "the lock line is short for a child (%d letters)" % line.length())


func _test_tester_and_setting() -> void:
	var tester := Profile.create("TEST-1", 4, _store.areas)
	_check(IslandLock.is_open(tester, "daw_raw"), "a TEST code opens Isla Loro")
	tester.areas.daw_raw.unlocked = false  # an island added to areas.json after the tester's save
	_check(IslandLock.is_open(tester, "daw_raw"), "a TEST code opens islands added later too")
	_check(IslandLock.is_open(tester, "dito_diyan"), "a TEST code opens Isla Kabibe")
	_check(not IslandLock.is_open(tester, "planned_3"), "islands not built never open")
	var pupil := Profile.create("ANA-04", 4, _store.areas)
	_check(not IslandLock.unlock_all(), "the debug setting is off in the project")
	ProjectSettings.set_setting(IslandLock.UNLOCK_ALL_SETTING, true)
	_check(IslandLock.is_open(pupil, "daw_raw"), "the debug setting opens Isla Loro for any code")
	ProjectSettings.set_setting(IslandLock.UNLOCK_ALL_SETTING, false)
	_check(not IslandLock.is_open(pupil, "daw_raw"), "switched off again, Isla Loro is locked")
	_check(not IslandLock.is_open({}, "din_rin"), "nothing is open before sign-in")


func _test_icon() -> void:
	var image := IslandLock.icon().get_image()
	_check_eq(image.get_size(), Vector2i(64, 64), "the padlock is 64 x 64")
	_check(image.get_pixel(32, 50).a > 0.9, "the padlock body is solid")
	_check(image.get_pixel(32, 15).a < 0.1, "the shackle is open in the middle")
	_check(image.get_pixel(32, 9).a > 0.9, "the shackle's top is drawn")
	_check(image.get_pixel(1, 1).a < 0.1, "the corners are clear")


func _test_sea() -> void:
	_store.sign_in("LOCK-2", 4)
	var sea: Node3D = load("res://scripts/screens/sail_screen.gd").new()
	root.add_child(sea)
	await _frames(3)
	var names := {}
	for island: Dictionary in sea._islands:
		names[island.talk_id] = island.tag
	_check(names[""].get_node_or_null("Lock") == null, "no padlock on Isla Tahanan")
	_check(names["din_rin"].get_node_or_null("Lock") == null, "no padlock on Isla Bukal")
	_check(names["daw_raw"].get_node_or_null("Lock") != null, "a padlock over Isla Loro's name")
	_check(names["dito_diyan"].get_node_or_null("Lock") != null, "a padlock over Isla Kabibe's name")
	_check(names["planned_3"].get_node_or_null("Lock") != null, "a padlock over Isla 4's name")

	# The raft at the north buoys: Isla Loro beyond them is locked.
	sea._vessel.position = Vector3(0, 0, -45)
	sea._velocity = Vector3.ZERO
	sea._joystick = Vector2(0, -1)
	for i in 60:
		await process_frame
		sea._process(1.0 / 30.0)
	sea._joystick = Vector2.ZERO
	_check(sea._at_buoys, "the raft stops at the north buoys")
	_check_eq(sea._hint, Texts.ISLAND_LOCKED % ["Isla Loro", "Isla Bukal"], "the north buoys say what opens Isla Loro")
	for i in 30:
		await process_frame
		sea._process(1.0 / 30.0)
	_check_eq(sea._hint, Texts.ISLAND_LOCKED % ["Isla Loro", "Isla Bukal"], "the line stays after the raft stops")

	# Sailing up to Isla Loro's dock (only with the boat and the medal rule off): no docking.
	sea.place_at("daw_raw")
	sea._velocity = Vector3.ZERO
	sea._process(1.0 / 60.0)
	_check(not sea._hud.talk_panel.visible, "no docking question at locked Isla Loro")
	_check_eq(sea._hint, Texts.ISLAND_LOCKED % ["Isla Loro", "Isla Bukal"], "the dock says what to finish first")

	# The edge tag of a locked island has the padlock.
	sea._vessel.position = Vector3(0, 0, 30)
	sea._camera.swing_behind = 0.0
	sea._camera.yaw = PI  # looking south, away from the islands: they all get edge tags
	sea._camera.place(1.0)
	await _frames(2)
	var found_loro := false
	for tag: Dictionary in sea.edge_tags():
		if tag.text == "Isla Loro":
			found_loro = true
			_check(tag.locked, "Isla Loro's edge tag is locked")
		if tag.text == "Isla Bukal":
			_check(not tag.locked, "Isla Bukal's edge tag is open")
	_check(found_loro, "Isla Loro has an edge tag from home")
	sea.queue_free()
	await _frames(2)

	# After the Isla Bukal medal the padlock is gone and the next locked one is Isla Kabibe.
	_win(_store.current, "din_rin")
	sea = load("res://scripts/screens/sail_screen.gd").new()
	root.add_child(sea)
	await _frames(3)
	for island: Dictionary in sea._islands:
		if island.talk_id == "daw_raw":
			_check(island.tag.get_node_or_null("Lock") == null, "no padlock on Isla Loro after the medal")
	sea._vessel.position = Vector3(0, 0, -45)
	sea._joystick = Vector2(0, -1)
	for i in 60:
		await process_frame
		sea._process(1.0 / 30.0)
	_check_eq(sea._hint, Texts.SAIL_BUOYS, "with Isla Loro open, the raft's north buoys point to the boat")
	sea.queue_free()
	await _frames(2)


func _test_signpost() -> void:
	_store.sign_in("LOCK-3", 4)
	var home: Node = load("res://scenes/world/home_island.tscn").instantiate()
	root.add_child(home)
	await _frames(3)
	_check(not home.board_locked(0), "Isla Bukal's board has no padlock")
	_check(home.board_locked(1), "Isla Loro's board has a padlock")
	_win(_store.current, "din_rin")
	home.refresh_progress()
	await _frames(1)
	_check(not home.board_locked(1), "the padlock comes off Isla Loro's board after the medal")
	home.queue_free()
	await _frames(2)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _check(condition: bool, what: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(what)


func _check_eq(actual: Variant, expected: Variant, what: String) -> void:
	_check(actual == expected, "%s (got %s, expected %s)" % [what, actual, expected])
