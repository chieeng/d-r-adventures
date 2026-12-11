extends SceneTree
## The first-time tutorial ("Paano Maglaro"): it opens by itself on a new player's first
## visit to the home island (never for TEST codes), the game waits while it is open, the
## cards go forward and back, each card sits on the screen without covering the parts it
## points at (joystick, TALON, coins, lamps, pause), Laktawan / Maglaro na! / the back
## button / Esc close it and it is remembered in the profile, so it does not come back.
## The pause panel's Paano Maglaro shows it again, on the home island and on a hub.
## Uses its own profile file, never the learners'. Run from the project folder:
##   godot --headless --path . -s res://tests/tutorial.gd

const PROFILES := "user://tutorial_profiles.json"
const SHAPES := [Vector2i(1280, 720), Vector2i(1600, 720), Vector2i(1560, 720), Vector2i(960, 720)]

var _failures: Array[String] = []
var _checks := 0
var _main: Node
var _store: Node
var T: GDScript  ## the Tutorial script (loaded at run time: it needs the autoloads)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_store = root.get_node("Store")
	T = load("res://scripts/ui/tutorial.gd")
	DirAccess.remove_absolute(PROFILES)
	_store.profiles_path = PROFILES
	_store.attempt_log.logs_dir = "user://tutorial_logs"
	_store.load_profiles()
	root.size = SHAPES[0]
	_check_texts()

	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await _frames(2)
	check(_main.tutorial == null, "no tutorial on the start screen")

	# A new player: it opens on the home island and the game waits.
	_main.screen()._sign_in("BAGO-1", 4)
	await _frames(3)
	var t: CanvasLayer = _main.tutorial
	check(t != null, "a new player sees how to play on the home island")
	if t == null:
		_finish()
		return
	check(paused, "the game waits while it is open")
	check(t.can_process() and t.next_button.can_process(), "the tutorial works while the game waits")
	check(t.layer > _main.pause_menu.layer, "it is over the pause button, so a tap there does nothing")
	check(t.shade.mouse_filter == Control.MOUSE_FILTER_STOP, "no tap goes through to the game")
	check_eq(t.step, 0, "it starts at the first card")
	check(not t.prev_button.visible, "no Bumalik on the first card")
	check(t.skip_button.visible, "Laktawan is there")
	check_eq(t.count_label.text, "1 / %d" % T.step_count(), "the card shows its number")

	# Every card, on four phone shapes.
	for shape: Vector2i in SHAPES:
		root.size = shape
		await _frames(2)
		await _walk_cards(t, "%dx%d" % [shape.x, shape.y])
	root.size = SHAPES[0]
	await _frames(2)

	# Back and forth.
	t.show_step(0)
	t.next_button.pressed.emit()
	t.next_button.pressed.emit()
	check_eq(t.step, 2, "Susunod goes forward")
	t.prev_button.pressed.emit()
	check_eq(t.step, 1, "Bumalik goes back")

	# The last card: Maglaro na! closes it and it is remembered.
	t.show_step(T.step_count() - 1)
	check_eq(t.next_button.text, Texts.TUTORIAL_DONE, "the last card says Maglaro na!")
	check(not t.skip_button.visible, "no Laktawan on the last card")
	t.next_button.pressed.emit()
	await _frames(2)
	check(_main.tutorial == null and not paused, "Maglaro na! closes it and the game goes on")
	check(_store.current.seen_hints.has(T.SEEN), "it is remembered in the profile")
	var saved = JSON.parse_string(FileAccess.get_file_as_string(PROFILES))
	check(saved is Dictionary and Array(saved.profiles["BAGO-1"].get("seen_hints", [])).has(T.SEEN),
			"and saved")

	# Back from the sea, or the next day: it does not open again.
	_main.show_sea()
	await _frames(2)
	_main.show_home()
	await _frames(2)
	check(_main.tutorial == null, "it does not open again for the same player")
	_main.pause_menu.go_to_start()
	await _frames(2)
	_main.screen()._sign_in("BAGO-1", 4)
	await _frames(2)
	check(_main.tutorial == null and not paused, "not on the next sign-in either")

	# Paano Maglaro on the pause panel shows it again.
	var menu: CanvasLayer = _main.pause_menu
	check(menu.how_to_button != null and menu.how_to_button.text == Texts.PAUSE_HOW_TO, "the pause panel has Paano Maglaro")
	menu.open()
	menu.how_to_button.pressed.emit()
	await _frames(2)
	t = _main.tutorial
	check(t != null and not menu.is_open() and paused, "Paano Maglaro closes the panel and shows the tutorial")
	check(t != null and t.step == 0, "from the first card")
	# The phone's back button: like Laktawan (it does not open the pause panel).
	_main._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _frames(1)
	check(_main.tutorial == null and not menu.is_open() and not paused, "the back button closes it")

	# Esc on a computer, like Laktawan.
	_main.show_tutorial()
	await _frames(1)
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	_main.tutorial._input(esc)
	await _frames(1)
	check(_main.tutorial == null and not menu.is_open() and not paused, "Esc closes it")

	# On an island hub too (the pause panel is everywhere).
	_store.current.areas["din_rin"].unlocked = true
	_main.show_island("din_rin")
	await _frames(3)
	_main.show_tutorial()
	await _frames(2)
	t = _main.tutorial
	check(t != null and paused, "Paano Maglaro works on an island hub")
	if t:
		t.show_step(_step_index("walk"))
		check(t.target_rects().size() == 2, "on the hub it points at the joystick and TALON")
		t.skip_button.pressed.emit()
		await _frames(1)
	check(_main.tutorial == null and not paused, "Laktawan closes it on the hub")
	# Leaving the screen never leaves it open.
	_main.show_tutorial()
	_main.show_sea()
	await _frames(2)
	check(_main.tutorial == null and not paused, "a new screen closes it")

	# Tester codes are for the team: it does not open by itself.
	_main.pause_menu.go_to_start()
	await _frames(2)
	_main.screen()._sign_in("TESTKID", 4)
	await _frames(2)
	check(_main.tutorial == null and not paused, "no tutorial by itself for a TEST code")
	check(T.should_show({"code": "ANA-04", "seen_hints": []}), "should_show: a new learner")
	check(not T.should_show({"code": "ANA-04", "seen_hints": ["tutorial"]}), "should_show: seen")
	check(not T.should_show({}), "should_show: nobody signed in")
	_finish()


## Goes through every card on the shown screen size.
func _walk_cards(t: CanvasLayer, shape: String) -> void:
	var view := root.get_visible_rect()  # the canvas (the design canvas, stretched)
	for i in T.step_count():
		t.show_step(i)
		await _frames(2)
		var id: String = t.current().id
		var where := "%s card %d (%s)" % [shape, i + 1, id]
		var card: Rect2 = t.card.get_global_rect()
		check(view.encloses(card), "the card is on the screen: " + where)
		check(not t.text_label.text.is_empty() and not t.title_label.text.is_empty(), "the card has words: " + where)
		check(t.text_label.get_line_count() <= 3, "the line fits in 3 rows: " + where)
		check(t.picture.size.y >= T.PICTURE.y - 1, "the picture shows: " + where)
		var rects: Array = t.target_rects()
		check_eq(rects.size(), Array(t.current().targets).size(), "it finds every part it points at: " + where)
		for rect: Rect2 in rects:
			check(rect.has_area() and view.intersects(rect), "the part is on the screen: " + where)
			check(not card.intersects(rect), "the card does not cover the part: " + where)
		check(t.pointers.get_index() > t.card.get_index(), "the arrows draw over the card: " + where)
		for arrow: PackedVector2Array in t.arrows():
			var tail: Vector2 = (arrow[3] + arrow[4]) / 2.0
			check(not card.has_point(arrow[0]) and not card.has_point(tail), "the whole arrow is outside the card: " + where)
			check(view.has_point(arrow[0]) and view.has_point(tail), "the arrow is on the screen: " + where)
		for b: Button in [t.skip_button, t.prev_button, t.next_button]:
			if b.visible:
				check(b.size.y >= 64 and view.encloses(b.get_global_rect()), "%s is big and on the screen: %s" % [b.text, where])
				check(b.get_theme_font_size("font_size") >= 22, "%s text is big enough: %s" % [b.text, where])


func _check_texts() -> void:
	check_eq(T.step_count(), 9, "nine cards")
	var ids := []
	for data: Dictionary in Texts.TUTORIAL_STEPS:
		ids.append(data.id)
		check(String(data.text).length() <= 100, "short line for Grade 4: " + data.id)
		check(String(data.title).length() <= 24, "short title: " + data.id)
		var words := String(data.text).to_lower().replace(".", " ").replace(",", " ").replace("!", " ").split(" ")
		check(not words.has("mali"), "never says mali: " + data.id)
	for id in ["welcome", "walk", "talk", "sail", "answer", "help", "coins", "lamps", "pause"]:
		check(ids.has(id), "there is a card about " + id)


func _step_index(id: String) -> int:
	for i in T.step_count():
		if Texts.TUTORIAL_STEPS[i].id == id:
			return i
	return -1


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func check(condition: bool, what: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(what)


func check_eq(actual: Variant, expected: Variant, what: String) -> void:
	check(actual == expected, "%s (got %s, expected %s)" % [what, actual, expected])


func _finish() -> void:
	for failure in _failures:
		print("FAIL: ", failure)
	print("tutorial: %d checks, %d failed" % [_checks, _failures.size()])
	quit(1 if not _failures.is_empty() else 0)
