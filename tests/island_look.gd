extends SceneTree
## The start screen's look on the islands (the HUD, talk and pause mockups), on a 16:9,
## a 20:9 phone with a notch and a 4:3 tablet:
##   - home and sound at the top left, on the screen, outside a notch, clear of the hint
##     line and of the coin/star/today pills; hidden at sea (the island names are there)
##   - three pills and the lamps panel under them; a tap on a pill or a lamp is that thing
##   - the sound button mutes and unmutes; home saves and shows the start screen
##   - the talk card's name tab is on the screen and shows the speaker
## Uses its own profile and settings files. Run from the project folder:
##   godot --headless --path . -s res://tests/island_look.gd

const PROFILES := "user://island_look_profiles.json"
const SHAPES := {
	"16:9": Vector2i(1280, 720),
	"20:9": Vector2i(1600, 720),
	"4:3 tablet": Vector2i(960, 720),
}
const NOTCH := Vector3(56, 0, 0)

var _failures: Array[String] = []
var _checks := 0
var _main: Node
var _store: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_store = root.get_node("Store")
	DirAccess.remove_absolute(PROFILES)
	_store.profiles_path = PROFILES
	_store.attempt_log.logs_dir = "user://island_look_logs"
	_store.load_profiles()
	var sfx: GDScript = load("res://scripts/ui/sfx.gd")
	sfx.settings_path = "user://island_look_settings.cfg"
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await _frames(2)
	_main.screen()._sign_in("TESTLOOK", 4)
	_store.current.coins = 999  # wide pills
	_store.current.bituin = 230
	_store.notify_changed()
	await _frames(3)
	for shape: String in SHAPES:
		SafeArea.test_insets = NOTCH if shape == "20:9" else Vector3.ZERO
		root.size = SHAPES[shape]
		_main.show_home()
		await _frames(3)
		_check_top(shape, "home island")
		_main.show_island(_store.areas[0].id)
		await _frames(3)
		_check_top(shape, "Isla Bukal")
		_main.show_sea()
		await _frames(3)
		var hud: Node = _main.screen()._hud
		check(not hud.home_button.visible and not hud.sound_button.visible, "%s: no home/sound buttons at sea" % shape)
		check(hud.joystick.get("blue") == true, "%s: the joystick is blue at sea" % shape)
	SafeArea.test_insets = Vector3.ZERO
	root.size = SHAPES["16:9"]
	await _check_buttons(sfx)
	DirAccess.remove_absolute(PROFILES)
	print("island look: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAIL: " + failure)
	quit(1 if not _failures.is_empty() else 0)


func _check_top(shape: String, where: String) -> void:
	var at := "%s, %s" % [shape, where]
	var screen := root.get_visible_rect()
	var hud: Node = _main.screen().get_node("HUD")
	var stats: HudStats = hud.stats
	var home: Control = hud.home_button
	var sound: Control = hud.sound_button
	var hint: Control = hud.get_node("Hint")
	check(home.visible and sound.visible, "%s: home and sound show" % at)
	check(hud.joystick.get("blue") == false, "%s: the joystick is cream on land" % at)
	for b: Control in [home, sound]:
		var rect := b.get_global_rect()
		check(screen.encloses(rect), "%s: %s is on the screen" % [at, b.name])
		check(rect.position.x >= SafeArea.test_insets.x, "%s: %s is outside the notch" % [at, b.name])
		check(not rect.intersects(stats.content_rect()), "%s: %s is clear of the pills" % [at, b.name])
		check(not rect.intersects(hint.get_global_rect()), "%s: %s is clear of the hint line" % [at, b.name])
	check(not home.get_global_rect().intersects(sound.get_global_rect()), "%s: home and sound side by side" % at)
	check(not hint.get_global_rect().intersects(stats.content_rect()), "%s: the hint line is clear of the pills" % at)
	check(screen.encloses(stats.content_rect()), "%s: the pills and lamps are on the screen" % at)
	var origin := stats.get_global_rect().position
	for kind: String in HudStats.KINDS:
		check_eq(stats.thing_at(stats.icon_global(kind) - origin), kind, "%s: a tap on the %s pill" % [at, kind])
	for lamp: String in stats.lamp_order():
		check_eq(stats.thing_at(stats.lamp_global(lamp) - origin), lamp, "%s: a tap on the %s lamp" % [at, lamp])
		check(stats.lamp_global(lamp).y > stats.icon_global("coin").y + HudStats.PILL_HEIGHT / 2.0,
				"%s: the %s lamp is under the pills" % [at, lamp])


func _check_buttons(sfx: GDScript) -> void:
	_main.show_home()
	await _frames(3)
	var hud: Node = _main.screen().get_node("HUD")
	var was_muted: bool = sfx.is_muted()
	hud.sound_button.pressed.emit()
	check(sfx.is_muted() != was_muted, "the sound button mutes")
	hud.sound_button.pressed.emit()
	check(sfx.is_muted() == was_muted, "and unmutes")
	# The talk card: the name on its tab, the tab over the card's top edge.
	var spot: Node = _main.screen().get_node("TalkSpots/Dock")
	hud.talk_panel.open(spot)
	await _frames(3)
	var speaker: Label = hud.talk_panel.get_node("%Speaker")
	check_eq(speaker.text, spot.speaker, "the tab shows who talks")
	var tab := speaker.get_global_rect()
	var card := (hud.talk_panel as Control).get_global_rect()
	check(tab.position.y < card.position.y and tab.end.y > card.position.y, "the name tab sits across the card's top edge")
	check(root.get_visible_rect().encloses(tab), "the name tab is on the screen")
	check(speaker.get_theme_font_size("font_size") >= UiKit.TEXT_SMALL, "the name is big enough to read")
	hud.talk_panel.close()
	_store.current.coins = 41
	hud.home_button.pressed.emit()
	await _frames(3)
	var still: Script = _main.screen().get_script()
	check(still != null and not still.resource_path.ends_with("start_screen.gd"), "one tap on home does not quit")
	check(_main.pause_menu.is_open(), "home opens the pause panel to ask first")
	_main.pause_menu.go_to_start()
	await _frames(3)
	var script: Script = _main.screen().get_script()
	check(script != null and script.resource_path.ends_with("start_screen.gd"), "home shows the start screen")
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PROFILES))
	check_eq(int(saved.profiles.TESTLOOK.coins), 41, "home saved the player first")


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(label)


func check_eq(got: Variant, want: Variant, label: String) -> void:
	check(got == want, "%s (got %s, want %s)" % [label, got, want])
