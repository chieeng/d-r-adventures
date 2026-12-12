extends SceneTree
## Isla Ko like the mockup: a picture card per decoration (green once earned, grey
## before), no progress bar, no "Kailangan mo ng ... bituin" line, no Nakuha / Hindi pa
## badges; the four shirt swatches with their names, a check on the one worn and a
## padlock on locked ones; the child's portrait; the stamp count and a chip per day;
## everything inside the card at 1280x720. Uses its own profile file. Run with:
##   godot --headless --path . -s res://tests/isla_ko_look.gd

const PROFILES := "user://isla_ko_look_profiles.json"

var _failures: Array[String] = []
var _checks := 0
var _main: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var store: Node = root.get_node("Store")
	DirAccess.remove_absolute(PROFILES)
	store.profiles_path = PROFILES
	store.attempt_log.logs_dir = "user://isla_ko_look_logs"
	store.load_profiles()
	root.size = Vector2i(1280, 720)
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await _frames(2)
	_main.screen()._sign_in("TESTISLAKO", 4)
	await _frames(5)
	store.current.bituin = 40
	store.current.shirt = 1
	store.current.stamps = ["2026-12-11", "2026-12-12"]
	_main.show_isla_ko()
	await _frames(5)
	var isla: Control = _main._isla_ko

	var cards: Array = isla.find_child("Cards", true, false).get_children()
	check(cards.size() == 8, "a card for each of the 8 decorations (%d)" % cards.size())
	var earned := 0
	for card: Control in cards:
		var want: bool = 40 >= int(_main._home.get_node("Decorations/" + card.name).get_meta("bituin"))
		check(card.get_meta("earned") == want, "%s is %s" % [card.name, "green" if want else "grey"])
		check(card.find_children("*", "TextureRect", true, false).size() == 1, "%s has its picture" % card.name)
		earned += int(want)
	check(earned == 4, "40 bituin earn the first four decorations (%d)" % earned)

	var words: Array[String] = []
	for l: Label in isla.find_children("*", "Label", true, false):
		words.append(l.text)
	var all_words := " | ".join(words)
	for crossed: String in ["Nakuha", "Hindi pa", "Kailangan", "bituin pa"]:
		check(not all_words.contains(crossed), "no \"%s\" on the card" % crossed)
	check(isla.find_children("*", "ProgressBar", true, false).is_empty(), "no progress bar")
	for name: String in Texts.SHIRT_NAMES:
		check(words.has(name), "the %s swatch is named" % name)
	check(words.has("Mga Selyo:") and words.has("2"), "Mga Selyo: 2")
	check(words.has("2026-12-11") and words.has("2026-12-12"), "a chip for each stamp day")

	var shirts: Array = isla.find_child("Swatches", true, false).get_children()
	var worn: Button = shirts[1].get_child(0)
	check(worn.get_meta("worn") and not shirts[0].get_child(0).get_meta("worn"), "the worn shirt (Asul) has the check")
	check(shirts[3].get_child(0).disabled, "Pula still needs 60 bituin")
	check(isla.find_child("Portrait", true, false) != null, "the child's portrait shows")

	var chosen := []
	isla.shirt_chosen.connect(func(c: Color) -> void: chosen.append(c))
	shirts[2].get_child(0).pressed.emit()
	await _frames(2)
	check(int(store.current.shirt) == 2 and chosen.size() == 1, "choosing Berde saves it and recolours the child")
	shirts = isla.find_child("Swatches", true, false).get_children()
	check(shirts[2].get_child(0).get_meta("worn"), "the check moves to Berde")

	# Everything fits inside the card at 1280x720: no part of the summary scrolls.
	await _frames(3)
	var scroll: ScrollContainer = isla._scroll
	check(isla._body.size.y <= scroll.size.y + 1, "the summary fits the card without scrolling (%d of %d)" % [isla._body.size.y, scroll.size.y])
	var panel: Rect2 = isla._panel.get_global_rect()
	for b: Button in [isla.find_child("Journal", true, false), isla.find_child("Back", true, false)]:
		check(panel.encloses(b.get_global_rect()), "%s is inside the card" % b.text)
	check(not isla.find_child("Back", true, false).get_global_rect().intersects(_main.pause_menu.button.get_global_rect()),
			"Balik keeps clear of the pause button")

	isla.find_child("Journal", true, false).pressed.emit()
	await _frames(2)
	check(isla._in_journal, "Talaan ng Huli opens the catch journal")
	isla.find_child("Back", true, false).pressed.emit()
	await _frames(2)
	check(not isla._in_journal and isla.find_child("Cards", true, false) != null, "Balik goes back to the summary")

	print("isla ko look: %d checks, %d failed" % [_checks, _failures.size()])
	for f in _failures:
		print("  FAILED: ", f)
	DirAccess.remove_absolute(PROFILES)
	quit(1 if not _failures.is_empty() else 0)


func check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
