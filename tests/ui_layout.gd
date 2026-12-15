extends SceneTree
## The UI for young learners on phone-shaped screens:
##   - one font (Andika) and no text a child reads smaller than UiKit.TEXT_SMALL (22)
##   - the HUD box: a backing, names under the coin/star/sun, bigger lamps, tap tips
##   - the signpost names on their own boards, big enough to read
##   - the talk bubble near Mang Ambo, the hut, the dock and the villagers; a tap opens the talk
##   - the corner buttons (joystick, TALON, pause, coins box, Balik, the move buttons)
##     stay on the screen, inside a notch's safe area, and never on top of each other,
##     on a 16:9, a 19.5:9, a tall 20:9 phone and a 4:3 tablet
## Uses its own profile file, never the learners'. Run from the project folder:
##   godot --headless --path . -s res://tests/ui_layout.gd

const PROFILES := "user://ui_layout_profiles.json"
## Screen shapes (canvas pixels; the game stretches its 1280 x 720 canvas to fit).
const SHAPES := {
	"16:9": Vector2i(1280, 720),
	"19.5:9": Vector2i(1560, 720),
	"20:9": Vector2i(1600, 720),
	"4:3 tablet": Vector2i(960, 720),
}
## A notch or punch-hole camera on a tall phone: this much room is kept at each side.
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
	_store.attempt_log.logs_dir = "user://ui_layout_logs"
	_store.load_profiles()
	root.size = SHAPES["16:9"]
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await _frames(2)
	_check_font()
	await _check_text_sizes("start screen")
	_main.screen()._sign_in("TESTLAYOUT", 4)  # a tester code opens every island
	for area_id in _store.current.areas:
		_store.current.areas[area_id].unlocked = true
	await _frames(3)
	await _check_text_sizes("home island")
	await _check_hud_box()
	await _check_signpost()
	await _check_talk_bubble()
	await _check_hub_bubble()

	for shape: String in SHAPES:
		var notch: Vector3 = Vector3.ZERO if shape == "16:9" or shape == "4:3 tablet" else NOTCH
		SafeArea.test_insets = notch
		root.size = SHAPES[shape]
		await _check_screens(shape, notch)
	SafeArea.test_insets = Vector3.ZERO
	root.size = SHAPES["16:9"]

	_main.queue_free()
	await _frames(2)
	print("ui layout: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAILED: " + failure)
	DirAccess.remove_absolute(PROFILES)
	quit(1 if not _failures.is_empty() else 0)


func _check_font() -> void:
	var font_name := ThemeDB.fallback_font.get_font_name()
	check(font_name.contains("Andika"), "the game font is Andika (got %s)" % font_name)


## Every label and button a child reads on the screen is at least TEXT_SMALL.
func _check_text_sizes(where: String) -> void:
	await _frames(2)
	var small: Array[String] = []
	for node in _main.screen().find_children("*", "Control", true, false):
		var control := node as Control
		if not control.is_visible_in_tree():
			continue
		if (control is Label or control is Button) and not String(control.get("text")).is_empty():
			var font_size := control.get_theme_font_size("font_size")
			if font_size < UiKit.TEXT_SMALL:
				small.append("%s (%d)" % [control.get("text"), font_size])
	check(small.is_empty(), "no text under %d on the %s: %s" % [UiKit.TEXT_SMALL, where, ", ".join(small)])


## The coins box: backing, names, lamps, and the tap tips.
func _check_hud_box() -> void:
	_main.show_home()
	await _frames(3)
	var stats: HudStats = _main.screen().get_node("HUD").stats
	var back := stats.content_rect()
	check(back.size.x > 200 and back.size.y >= HudStats.LAMP_NAME_Y, "the coins box has a backing round the numbers and lamps")
	check(HudStats.LAMP_RADIUS >= 20.0, "the lamps are big enough to tap")
	check_eq(stats.lamp_order().size(), 3, "Isla Bukal shows three lamps")
	for kind: String in HudStats.KINDS:
		var at: Vector2 = stats.icon_global(kind) - stats.get_global_rect().position
		check_eq(stats.thing_at(at), kind, "a tap on the %s picture is the %s" % [kind, kind])
		stats.tap(kind)
		check_eq(stats.tip_shown(), Texts.HUD_TIPS[kind], "tapping the %s explains it" % kind)
	stats.tap("today")
	check_eq(stats.tip_shown(), "", "tapping the same picture again hides the tip")
	var first_lamp: String = stats.lamp_order()[0]
	var lamp_at := stats.lamp_global(first_lamp) - stats.get_global_rect().position
	check_eq(stats.thing_at(lamp_at), first_lamp, "a tap on a lamp is that lamp")
	stats.tap(first_lamp)
	var lamp_name: String = Texts.LAMP_NAMES[first_lamp]
	check(stats.tip_shown().begins_with("Ilaw ng " + lamp_name) and stats.tip_shown().contains("/12"),
			"tapping the %s lamp shows its count (%s)" % [lamp_name, stats.tip_shown()])
	# A passed lamp says so.
	stats._lamps[first_lamp] = {"correct": 12, "needed": 12, "passed": true}
	check_eq(stats.tip_text(first_lamp), Texts.HUD_LAMP_TIP_LIT % lamp_name, "a lit lamp's tip says it is lit")
	stats.refresh()
	check(not stats._has_point(Vector2(stats.backing_rect().position.x - 10, 20)),
			"taps left of the backing go through to the world")
	stats.hide_tip()


func _check_signpost() -> void:
	var home: Node = _main.screen()
	var post: Node3D = home.get_node("Signpost")
	for i in 2:
		var label := post.get_node_or_null("Name%d" % i) as Label3D
		var board := post.get_node_or_null("Board%d" % i) as MeshInstance3D
		check(label != null and board != null, "signpost name %d has its own board" % i)
		if label and board:
			check(label.font_size >= 64 and label.outline_size >= 12, "signpost name %d is big with a dark outline" % i)
			var text_width := ThemeDB.fallback_font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size).x * label.pixel_size
			check((board.mesh as BoxMesh).size.x > text_width, "the board is wider than \"%s\"" % label.text)


## Home island: the bubble shows near Mang Ambo, a tap opens his talk, "Mamaya na" keeps
## the bubble, walking away hides it.
func _check_talk_bubble() -> void:
	var home: Node = _main.screen()
	var hud: Node = home.get_node("HUD")
	var prompt: TalkPrompt = hud.talk_prompt
	var player: Node3D = home.get_node("Player")
	var spot: TalkSpot = home.get_node("TalkSpots/MangAmbo")
	var away := Vector3(-1, 0, 0)
	player.global_position = spot.global_position + away * (spot.radius + 1.5)
	await _frames(3)
	check(prompt.is_showing() and prompt.spot == spot, "the talk bubble shows near Mang Ambo")
	check(not prompt.bubble_rect().intersects(hud.stats.content_rect()), "the bubble is not under the coins box")
	check(not hud.talk_panel.visible, "his talk is not open yet")
	check_eq(spot.prompt_text(), Texts.TALK_PROMPT, "it says Usap")
	check_eq(home.get_node("TalkSpots/Hut").prompt_text(), "Buksan", "the hut's chest says Buksan")
	check_eq(home.get_node("TalkSpots/Dock").prompt_text(), "Sakay", "the dock's says Sakay")
	check(home.new_signs().has("mang_ambo") and not home.get_node("New_mang_ambo").visible,
			"the bubble takes the place of his \"!\"")
	prompt.press()
	await _frames(2)
	check(hud.talk_panel.visible, "tapping the bubble opens his talk from there")
	check(not prompt.is_showing(), "no bubble while the talk is open")
	await _frames(3)
	check(hud.talk_panel.visible, "the talk stays open while the child stands there")
	hud.talk_panel._answer(false)  # Mamaya na
	await _frames(3)
	check(prompt.is_showing(), "after Mamaya na the bubble is back, to open it again")
	player.global_position = spot.global_position + away * (spot.radius + TalkPrompt.REACH + 2.0)
	await _frames(3)
	check(not prompt.is_showing() and not hud.talk_panel.visible, "walking away hides the bubble and the talk")
	player.global_position = spot.global_position + away * 0.3
	await _frames(3)
	check(hud.talk_panel.visible, "walking right up still opens the talk by itself")


func _check_hub_bubble() -> void:
	_main.show_island(_store.areas[0].id)
	await _frames(3)
	await _check_text_sizes("island hub")
	var hub: Node = _main.screen()
	var hud: Node = hub.get_node("HUD")
	var spot: TalkSpot = hub.talk_spot("pampang")
	var player: Node3D = hub.get_node("Player")
	var person: Node3D = hub.villager_of("pampang")
	var out := (spot.global_position - person.global_position)
	out.y = 0
	player.global_position = spot.global_position + out.normalized() * (spot.radius + 1.2)
	await _frames(3)
	check(hud.talk_prompt.is_showing() and hud.talk_prompt.spot == spot, "the talk bubble shows near Mang Tibo")
	check(not hub._signs["pampang"].visible, "it takes the place of his \"!\"")
	hud.talk_prompt.press()
	await _frames(2)
	check(hud.talk_panel.visible, "tapping it opens his offer")


## On each screen: the corner controls are on the screen, inside the safe area, and apart.
func _check_screens(shape: String, notch: Vector3) -> void:
	_main.show_home()
	await _frames(3)
	_main.screen().get_node("HUD").talk_panel.close()
	await _check_corners(shape, notch, "home island")
	_main.show_sea()
	await _frames(3)
	await _check_corners(shape, notch, "sea")
	_store.current.coins = 999  # a wide coins box
	_store.notify_changed()
	_main.screen()._set_hint(Texts.SAIL_BUOYS)  # the longest sea hint
	await _frames(3)
	var hint: Label = _main.screen()._hud.get_node("Hint")
	check(hint.get_line_count() <= 2, "%s: the long sea hint fits in 2 lines (%d)" % [shape, hint.get_line_count()])
	await _check_corners(shape, notch, "sea, long hint")
	_store.current.coins = 0
	_store.notify_changed()
	var first: String = _store.areas[0].id
	var second: String = _store.areas[1].id
	_main.show_island(first)
	await _frames(3)
	_main.screen().get_node("HUD").talk_panel.close()
	await _check_corners(shape, notch, "Isla Bukal")
	for station: Array in [["pampang", first], ["palengke", first], ["paligsahan", first], ["takbo", second], ["paligsahan", second]]:
		_main.show_station(station[0], station[1])
		await _frames(3)
		await _check_corners(shape, notch, "%s (%s)" % [station[0], station[1]])
		await _check_text_sizes("%s station" % station[0])
		_check_board_small(shape, "%s (%s)" % [station[0], station[1]])


func _check_corners(shape: String, notch: Vector3, where: String) -> void:
	await _frames(2)
	_check_top_row(shape, where)
	var view := root.get_visible_rect().size
	var safe := Rect2(notch.x, notch.y, view.x - notch.x * 2.0, view.y - notch.y - notch.z).grow(1.0)
	var rects := {}
	var screen: Node = _main.screen()
	rects["pause button"] = _main.pause_menu.button.get_global_rect()
	var stats := _find_stats(screen)
	if stats and stats.is_visible_in_tree():
		rects["coins box"] = stats.content_rect()
	var hud := screen.get_node_or_null("HUD")
	if hud:
		if hud.joystick.is_visible_in_tree():
			rects["joystick"] = hud.joystick.get_global_rect()
		if hud.jump_button.is_visible_in_tree():
			rects["TALON"] = hud.jump_button.get_global_rect()
	var balik := _find_button(screen, Texts.BACK)
	if balik:
		rects["Balik"] = balik.get_global_rect()
	if screen.has_method("move_buttons"):
		for form: String in screen.move_buttons():
			var b: Control = screen.move_buttons()[form]
			rects["move " + form] = Rect2(b.global_position, MoveButton.SIZE)
	var names := rects.keys()
	for i in names.size():
		var rect: Rect2 = rects[names[i]]
		check(safe.encloses(rect), "%s: the %s is on the screen and clear of the notch on the %s (%s in %s)" % [shape, names[i], where, rect, safe])
		for j in range(i + 1, names.size()):
			check(not rect.intersects(rects[names[j]]), "%s: the %s and the %s do not overlap on the %s" % [shape, names[i], names[j], where])


## Balik, the coins box and the pause button start at the same height, and the hint line
## never runs under the coins box.
func _check_top_row(shape: String, where: String) -> void:
	var screen: Node = _main.screen()
	var pause_top: float = _main.pause_menu.button.get_global_rect().position.y
	var stats := _find_stats(screen)
	if stats and stats.is_visible_in_tree():
		check(absf(stats.content_rect().position.y - pause_top) < 1.0,
				"%s: the coins box and the pause button line up on the %s" % [shape, where])
		var hint := screen.get_node_or_null("HUD/Hint") as Label
		if hint and hint.is_visible_in_tree() and not hint.text.is_empty():
			var rect := hint.get_global_rect()
			check(not rect.intersects(stats.content_rect()) or rect.position.y >= stats.content_rect().end.y,
					"%s: the hint line keeps clear of the coins box on the %s" % [shape, where])
	var balik := _find_button(screen, Texts.BACK)
	if balik:
		check(absf(balik.get_global_rect().position.y - pause_top) < 1.0,
				"%s: Balik lines up with the pause button on the %s" % [shape, where])


## The contest lamp board stays small and see-through at the top left, out of the
## middle where the word sign is, and is drawn behind the sign.
func _check_board_small(shape: String, where: String) -> void:
	var screen: Node = _main.screen()
	var board = screen.get("_board")
	if board == null:
		return
	var view := root.get_visible_rect().size
	var rect: Rect2 = board.get_global_rect()
	check(rect.end.x < view.x * 0.42, "%s: the lamp board keeps out of the middle on %s (%s)" % [shape, where, rect])
	check(rect.end.y < 220.0, "%s: the lamp board is short on %s (%s)" % [shape, where, rect])
	var style: StyleBoxFlat = board.get_theme_stylebox("panel")
	check(style.bg_color.a < 0.8, "%s: the lamp board is see-through on %s" % [shape, where])
	if screen.get("_sign_board") != null:  # running: the word sign is on the gate in 3D
		var spot: Vector3 = screen._gate.global_transform * screen.sign_spot()
		check(not screen._sign_board.visible or screen._sign_board.global_position.distance_to(spot) < 0.2,
				"%s: the word sign is on the gate, not over the lamp board, on %s" % [shape, where])
	else:  # fishing: the word sign is drawn over the board
		check(board.get_index() < screen._sign.get_index(), "%s: the word sign draws over the lamp board on %s" % [shape, where])
	# Every count and lamp name fits its column whole ("11/12", never cut to "11/1").
	var font: Font = board.get_theme_default_font()
	for count in ["15/15", "12/12", "11/12"]:
		var wide := font.get_string_size(count, HORIZONTAL_ALIGNMENT_LEFT, -1, UiKit.TEXT_SMALL).x
		check(wide <= ContestBoard.LINE_WIDTH, "%s: the count \"%s\" fits the lamp board on %s (%d > %d)" % [shape, count, where, wide, ContestBoard.LINE_WIDTH])
	for lamp_name: String in Texts.LAMP_NAMES.values():
		var wide := font.get_string_size(lamp_name, HORIZONTAL_ALIGNMENT_LEFT, -1, UiKit.TEXT_SMALL).x
		check(wide <= ContestBoard.NAME_WIDTH, "%s: the lamp name \"%s\" fits the lamp board on %s" % [shape, lamp_name, where])


func _find_stats(node: Node) -> HudStats:
	for child in node.find_children("*", "Control", true, false):
		if child is HudStats:
			return child
	return null


func _find_button(node: Node, text: String) -> Button:
	for child in node.find_children("*", "Button", true, false):
		if child.text == text and child.is_visible_in_tree():
			return child
	return null


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func check_eq(got, want, what: String) -> void:
	check(got == want, "%s (got %s, want %s)" % [what, got, want])
