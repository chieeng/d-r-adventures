extends SceneTree
## The start screen built like the mockup, on a 16:9, a 20:9 phone (with a notch) and a
## 4:3 tablet, with no saved players, four, and nine (the list scrolls):
##   - the card, its plank, the title, the home/sound buttons and the export button are
##     all on the screen and never on top of each other
##   - grade chips light one at a time; the sound button mutes and unmutes the game;
##     home empties the code field; Simulan and a player tile sign in
## Uses its own profile file, never the learners'. Run from the project folder:
##   godot --headless --path . -s res://tests/start_screen.gd

const PROFILES := "user://start_screen_profiles.json"
const SHAPES := {
	"16:9": Vector2i(1280, 720),
	"20:9": Vector2i(1600, 720),
	"4:3 tablet": Vector2i(960, 720),
}
const NOTCH := Vector3(56, 0, 0)
const PLANK_RISE := 66.0  ## the plank sits this far above the card's content

var _failures: Array[String] = []
var _checks := 0
var _store: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_store = root.get_node("Store")
	_store.attempt_log.logs_dir = "user://start_screen_logs"
	_sfx().settings_path = "user://start_screen_settings.cfg"  # never the player's own setting
	for players: int in [0, 4, 9]:
		_make_profiles(players)
		for shape: String in SHAPES:
			SafeArea.test_insets = NOTCH if shape == "20:9" else Vector3.ZERO
			root.size = SHAPES[shape]
			await _check_layout("%s, %d players" % [shape, players], players)
	SafeArea.test_insets = Vector3.ZERO
	root.size = SHAPES["16:9"]
	await _check_controls()
	DirAccess.remove_absolute(PROFILES)
	print("start screen: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAIL: " + failure)
	quit(1 if not _failures.is_empty() else 0)


func _make_profiles(count: int) -> void:
	DirAccess.remove_absolute(PROFILES)
	_store.profiles_path = PROFILES
	_store.load_profiles()
	for i in count:
		_store.sign_in("TEST%d" % (i + 1), 4)
		_store.current.bituin = i * 37
	_store.current = {}
	_store.save()


func _open() -> Control:
	var start: Control = load("res://scripts/screens/start_screen.gd").new()
	root.add_child(start)
	await _frames(4)
	return start


func _check_layout(where: String, players: int) -> void:
	var start: Control = await _open()
	var screen := root.get_visible_rect()  # the 1280 x 720 canvas, stretched to the shape
	var card: Control = start.get_node("Card")
	var card_rect := card.get_global_rect()
	var with_plank := Rect2(card_rect.position - Vector2(0, PLANK_RISE - 34.0), card_rect.size + Vector2(0, PLANK_RISE - 34.0))
	check(screen.encloses(with_plank), "%s: the card and its plank are on the screen (%s)" % [where, with_plank])
	var home: Control = start.get_node("HomeButton")
	var sound: Control = start.get_node("SoundButton")
	var export_button: Control = start.get_node("ExportButton")
	var title: Control = start.get_node("Title")
	for corner: Control in [home, sound, export_button]:
		check(screen.encloses(corner.get_global_rect()), "%s: %s is on the screen" % [where, corner.name])
		check(not corner.get_global_rect().intersects(with_plank), "%s: %s is clear of the card" % [where, corner.name])
		check(corner.get_global_rect().size.y >= 52.0, "%s: %s is big enough to tap" % [where, corner.name])
	check(home.get_global_rect().position.x >= SafeArea.test_insets.x, "%s: home is outside the notch" % where)
	var title_rect := title.get_global_rect()
	check(title_rect.end.x <= card_rect.position.x, "%s: the title is left of the card" % where)
	check(not title_rect.intersects(home.get_global_rect()) and not title_rect.intersects(sound.get_global_rect()),
			"%s: the title is under the corner buttons" % where)
	var tiles := card.find_children("Player_*", "Button", true, false)
	check_eq(tiles.size(), players, "%s: one tile per saved player" % where)
	for tile: Button in tiles:
		check(tile.size.y >= 64.0 and tile.size.x >= 150.0, "%s: tile %s is a big tap target (%s)" % [where, tile.name, tile.size])
	# The longest message (where the export went) must not push the card off the screen.
	start._message.text = Texts.EXPORT_DONE % 1234 + "\n" + Texts.EXPORT_WHERE % "C:/Users/guro/Documents/dr-export.zip"
	await _frames(3)
	check(screen.encloses(card.get_global_rect()), "%s: the card still fits with the export message" % where)
	start.queue_free()
	await _frames(1)


func _check_controls() -> void:
	_make_profiles(2)
	var start: Control = await _open()
	var chips: Dictionary = start._grade_chips
	(chips[6] as Button).pressed.emit()
	check_eq(start._grade_value, 6, "tapping chip 6 picks grade 6")
	var lit := 0
	for g: int in chips:
		lit += 1 if (chips[g] as Button).button_pressed else 0
	check_eq(lit, 1, "only one chip is lit")
	var was_muted: bool = _sfx().is_muted()
	(start.get_node("SoundButton") as Button).pressed.emit()
	check(_sfx().is_muted() != was_muted, "the sound button mutes")
	(start.get_node("SoundButton") as Button).pressed.emit()
	check(_sfx().is_muted() == was_muted, "and unmutes")
	start._code.text = "ABC"
	(start.get_node("HomeButton") as Button).pressed.emit()
	check(start._code.text.is_empty() and start._grade_value == 4, "home clears the form")
	var signed := [false]
	start.started.connect(func() -> void: signed[0] = true)
	start._code.text = "X"
	(start.find_child("Simulan", true, false) as Button).pressed.emit()
	check(not signed[0] and not start._message.text.is_empty(), "a one-letter code is refused with a message")
	await _frames(2)
	check(start._message.visible, "the message shows")
	start._code.text = "NEWKID"
	(start.find_child("Simulan", true, false) as Button).pressed.emit()
	check(signed[0] and _store.current.code == "NEWKID", "Simulan signs the new code in")
	signed[0] = false
	(start.find_child("Player_TEST1", true, false) as Button).pressed.emit()
	check(signed[0] and _store.current.code == "TEST1", "a player tile signs that player in")
	start.queue_free()
	await _frames(1)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(label)


func check_eq(got: Variant, want: Variant, label: String) -> void:
	check(got == want, "%s (got %s, want %s)" % [label, got, want])


func _sfx() -> GDScript:
	return load("res://scripts/ui/sfx.gd")
