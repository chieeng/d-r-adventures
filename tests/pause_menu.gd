extends SceneTree
## Pause and back to the start screen: the round pause button shows on the home island, Isla Ko,
## the sea, the island hubs and every station (Pampang, Palengke, Paligsahan, Takbo, the
## Takbo Paligsahan), never on the start screen. It opens the panel and pauses the game;
## Ituloy and the back button (again) go on; Tunog turns the sound off and on and is
## remembered; Bumalik sa Simula saves the player and shows the start screen. The phone's
## back button opens the panel too. The screens' Balik buttons still work.
## Uses its own profile and settings files, never the learners'. Run from the project folder:
##   godot --headless --path . -s res://tests/pause_menu.gd

const PROFILES := "user://pause_profiles.json"
const SETTINGS := "user://pause_settings.cfg"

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
	_store.attempt_log.logs_dir = "user://pause_logs"
	_store.load_profiles()
	var sfx: GDScript = load("res://scripts/ui/sfx.gd")
	sfx.settings_path = SETTINGS
	root.size = Vector2i(1280, 720)  # a phone-shaped screen, also when headless

	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await _frames(2)
	var menu: CanvasLayer = _main.pause_menu
	check(_is_start(), "opens on the start screen")
	check(not menu.button.visible, "no pause button on the start screen")
	menu.open()
	check(not paused and not menu.is_open(), "the start screen cannot be paused")

	_main.screen()._sign_in("TESTPAUSE", 4)  # a tester code opens every island
	for area_id in _store.current.areas:
		_store.current.areas[area_id].unlocked = true
	await _frames(2)
	check(_main.screen().has_signal("talk_chosen"), "home island after sign-in")
	await _check_pause("home island")
	await _check_joystick_lets_go()

	# Isla Ko over the home island: the pause panel draws over it.
	_main.show_isla_ko()
	await _frames(2)
	check(menu.layer > 20, "the pause panel draws over Isla Ko")
	await _check_pause("Isla Ko")
	_main._isla_ko.closed.emit()
	await _frames(2)

	# Esc on a computer, like the back button.
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	menu._unhandled_key_input(esc)
	check(menu.is_open() and paused, "Esc opens the panel")
	menu._unhandled_key_input(esc)
	check(not menu.is_open() and not paused, "Esc again closes it")

	# The phone's back button.
	_main._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(menu.is_open() and paused, "the phone's back button opens the panel")
	_main._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(not menu.is_open() and not paused, "and closes it again")
	check(not quit_on_go_back, "the back button does not close the app in the game")

	# Sound off and on, remembered on this device.
	check(not sfx.is_muted(), "sound starts on")
	menu.open()
	menu.sound_button.pressed.emit()
	check(sfx.is_muted(), "Tunog turns the sound off")
	check_eq(menu.sound_button.text, "Tunog: Sarado", "the button says the sound is off")
	var config := ConfigFile.new()
	check(config.load(SETTINGS) == OK and config.get_value("sound", "muted", false) == true, "sound off is saved")
	AudioServer.set_bus_mute(0, false)
	sfx.load_setting()
	check(sfx.is_muted(), "and comes back when the game opens again")
	menu.sound_button.pressed.emit()
	check(not sfx.is_muted(), "Tunog again turns it on")
	check_eq(menu.sound_button.text, "Tunog: Bukas", "the button says the sound is on")
	menu.resume_button.pressed.emit()
	check(not paused, "Ituloy goes on")

	_main.show_sea()
	await _frames(3)
	await _check_pause("sea")
	_check_clear_of_hud("sea")

	_main.show_island("din_rin")
	await _frames(3)
	await _check_pause("Isla Bukal")
	_check_clear_of_hud("Isla Bukal")
	_main.show_island("daw_raw")
	await _frames(3)
	await _check_pause("Isla Loro")

	for pair in [["din_rin", "pampang"], ["din_rin", "palengke"], ["din_rin", "paligsahan"],
			["daw_raw", "takbo"], ["daw_raw", "paligsahan"]]:
		_main.show_station(pair[1], pair[0])
		await _frames(3)
		var name: String = "%s %s" % pair
		await _check_pause(name)
		_check_clear_of_balik(name)

	# The station's own Balik still goes back to the island hub.
	_main.show_station("pampang", "din_rin")
	await _frames(3)
	var balik := _find_button(_main.screen(), "Balik")
	check(balik != null, "Pampang still has its Balik button")
	if balik:
		balik.pressed.emit()
		await _frames(3)
		check(_main.screen().get("area_id") == "din_rin" and _main.screen().has_signal("station_chosen"),
				"Balik still goes back to the island hub")
		check(menu.button.visible, "the pause button is there on the hub")

	# Bumalik sa Simula: saves and shows the start screen.
	_store.current.coins = 37
	menu.open()
	menu.start_button.pressed.emit()
	await _frames(3)
	check(_is_start(), "Bumalik sa Simula shows the start screen")
	check(not paused, "the game is not paused on the start screen")
	check(not menu.button.visible and not menu.is_open(), "no pause button or panel there")
	var saved = JSON.parse_string(FileAccess.get_file_as_string(PROFILES))
	check(saved is Dictionary and int(saved.profiles.get("TESTPAUSE", {}).get("coins", -1)) == 37,
			"the player was saved before the menu")
	check(_store.saved_codes().has("TESTPAUSE"), "the player is on the start screen to go on")
	menu.back_pressed()  # (on the start screen main.gd closes the app instead, as before)
	check(not menu.is_open() and not paused, "the panel cannot open on the start screen")
	_finish()


## Opens the panel on the shown screen: the game pauses (the screen stops, the panel
## works), Ituloy closes it and the game goes on.
func _check_pause(where: String) -> void:
	var menu: CanvasLayer = _main.pause_menu
	var screen: Node = _main.screen()
	check(menu.button.visible, "pause button on the " + where)
	menu.button.pressed.emit()
	await _frames(1)
	check(menu.is_open() and paused, "the pause button pauses the " + where)
	check(not screen.can_process(), "the %s stops while paused" % where)
	check(menu.can_process() and menu.resume_button.can_process(), "the panel works while paused on the " + where)
	check(not menu.button.visible, "the round button hides behind the panel on the " + where)
	menu.resume_button.pressed.emit()
	await _frames(1)
	check(not menu.is_open() and not paused, "Ituloy goes on in the " + where)
	check(screen.can_process(), "the %s runs again" % where)


## A finger on the joystick when the panel opens: after Ituloy the child stands still.
func _check_joystick_lets_go() -> void:
	var hud: Node = _main.screen().get_node("HUD")
	var stick: Control = hud.joystick
	var last := [Vector2.ONE]
	stick.changed.connect(func(direction: Vector2) -> void: last[0] = direction)
	var touch := InputEventScreenTouch.new()
	touch.index = 0
	touch.pressed = true
	touch.position = stick.get_global_rect().get_center() + Vector2(80, 0)
	stick._input(touch)
	check(last[0].length() > 0.5, "the joystick is pushed")
	_main.pause_menu.open()
	await _frames(1)
	_main.pause_menu.close()
	check(last[0] == Vector2.ZERO, "the joystick lets go when the game pauses")
	check(stick._touch_index == -1, "and waits for a new finger")


## The pause button never covers the coins and lamps box.
func _check_clear_of_hud(where: String) -> void:
	var hud: Node = _main.screen().get_node_or_null("HUD")
	if hud == null:
		hud = _find_hud(_main.screen())
	check(hud != null, "the %s has a HUD" % where)
	if hud:
		var rect: Rect2 = hud.stats.content_rect()
		check(not rect.intersects(_main.pause_menu.button.get_global_rect()),
				"the pause button is clear of the coins and lamps on the " + where)


## The pause button is far from the station's Balik button and its coins box.
func _check_clear_of_balik(where: String) -> void:
	var button: Rect2 = _main.pause_menu.button.get_global_rect()
	var balik := _find_button(_main.screen(), "Balik")
	check(balik != null, "%s has its Balik button" % where)
	if balik:
		check(not balik.get_global_rect().intersects(button), "the pause button is clear of Balik in " + where)
	var stats := _find_stats(_main.screen())
	if stats:
		check(not stats.content_rect().intersects(button), "the pause button is clear of the coins in " + where)


func _find_button(node: Node, text: String) -> Button:
	if node is Button and node.text == text and node.is_visible_in_tree():
		return node
	for child in node.get_children():
		var found := _find_button(child, text)
		if found:
			return found
	return null


func _find_hud(node: Node) -> Node:
	for child in node.get_children():
		if child is CanvasLayer and child.get("stats") != null:
			return child
		var found := _find_hud(child)
		if found:
			return found
	return null


func _find_stats(node: Node) -> Control:
	for child in node.get_children():
		if child is Control and child.has_method("content_rect") and child.has_method("refresh"):
			return child
		var found := _find_stats(child)
		if found:
			return found
	return null


func _is_start() -> bool:
	var script: Script = _main.screen().get_script()
	return script != null and script.resource_path.ends_with("start_screen.gd")


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func check_eq(got, want, what: String) -> void:
	check(got == want, "%s (got %s, want %s)" % [what, got, want])


func _finish() -> void:
	paused = false
	_main.queue_free()
	await _frames(2)
	DirAccess.remove_absolute(PROFILES)
	DirAccess.remove_absolute(SETTINGS)
	print("pause menu: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAILED: " + failure)
	quit(1 if not _failures.is_empty() else 0)
