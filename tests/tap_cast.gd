extends SceneTree
## Tap to cast: a tap on the water sends the hook (bite spot, fish and bobber) to that
## spot in Pampang and in the Paligsahan (which extends it): middle taps go in front of
## the dock, left taps go left, right taps go right, never under ROLYO or DAGIT and never
## on the beach. A tap on a button never casts. Palengke still has no casting.
## Uses its own profile file, never the learners'. Run from the project folder:
##   godot --headless --path . -s res://tests/tap_cast.gd

var _failures: Array[String] = []
var _checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var store: Node = root.get_node("Store")
	DirAccess.remove_absolute("user://tapcast_profiles.json")
	store.profiles_path = "user://tapcast_profiles.json"
	store.attempt_log.logs_dir = "user://tapcast_logs"
	store.load_profiles()
	root.size = Vector2i(1280, 720)  # a phone-shaped screen, also when headless
	store.sign_in("TESTTAPCAST", 4)  # a tester code opens every station
	for area_id in store.current.areas:
		store.current.areas[area_id].unlocked = true

	for station in ["pampang", "paligsahan"]:
		await _check_station(station)
	await _check_market()

	DirAccess.remove_absolute("user://tapcast_profiles.json")
	print("tap cast: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAILED: " + failure)
	quit(1 if not _failures.is_empty() else 0)


func _open(station: String) -> Node:
	var path := {"pampang": "res://scenes/world/pampang.tscn", "paligsahan": "res://scenes/world/paligsahan.tscn",
		"palengke": "res://scenes/world/palengke.tscn"}[station] as String
	var screen: Node = load(path).instantiate()
	screen.area_id = "din_rin"
	screen.station_id = station
	root.add_child(screen)
	await process_frame
	return screen


func _check_station(station: String) -> void:
	var screen: Node = await _open(station)
	var size: Vector2 = root.get_visible_rect().size
	var bottom_y := size.y * 0.86  # the water in front of the dock, between the buttons

	# The middle: in front of the dock, in the middle of the screen.
	var mid := await _tap_and_bite(screen, Vector2(size.x / 2, bottom_y))
	check(absf(mid.x) < 0.3, "%s: a middle tap casts to the middle (x %.2f)" % [station, mid.x])
	check(mid.z >= screen.DOCK_FRONT - 0.01, "%s: the middle cast is in front of the dock (z %.2f)" % [station, mid.z])
	check(screen.state == screen.State.BITING, "%s: a fish bites after the tap" % station)
	var fish: Node3D = screen._fish
	check(fish != null and Vector2(fish.position.x, fish.position.z).distance_to(Vector2(mid.x, mid.z)) < 0.2,
		"%s: the fish comes up where the hook went" % station)
	check(absf(screen._bobber.position.x - (mid.x - 1.2)) < 0.01 and absf(screen._bobber.position.z - mid.z) < 0.01,
		"%s: the hook is at the fish's mouth" % station)
	var on_screen := screen._camera.unproject_position(mid) as Vector2
	check(absf(on_screen.x - size.x / 2) < 20.0, "%s: the middle fish is in the middle of the screen" % station)
	# A miss: the bubble moves up so the fish under it stays in sight.
	screen.choose(_wrong(screen))
	for i in 3:
		await process_frame
	var bubble: Rect2 = screen._feedback_panel.get_global_rect()
	check(screen._feedback_panel.visible and bubble.end.y < on_screen.y,
		"%s: the feedback bubble goes above a fish in the middle (%.0f < %.0f)" % [station, bubble.end.y, on_screen.y])
	_land(screen)

	# The left and the right.
	var left := await _tap_and_bite(screen, Vector2(size.x * 0.2, size.y * 0.7))
	check(left.x < -3.0, "%s: a left tap casts to the left (x %.2f)" % [station, left.x])
	check(not screen._under_a_button(left), "%s: the left fish is not under ROLYO" % station)
	_land(screen)
	var right := await _tap_and_bite(screen, Vector2(size.x * 0.8, size.y * 0.7))
	check(right.x > 3.0, "%s: a right tap casts to the right (x %.2f)" % [station, right.x])
	check(not screen._under_a_button(right), "%s: the right fish is not under DAGIT" % station)
	_land(screen)
	# The child turns toward the cast.
	var to: Vector3 = screen._bite_spot.global_position - screen._child.global_position
	check(absf(angle_difference(screen._child.rotation.y, atan2(to.x, to.z))) < 0.05, "%s: the child turns toward the hook" % station)

	# Kept in reach: the far corner, the beach and the sky.
	var corner := screen.water_spot(Vector2(4, size.y - 4)) as Vector3
	check(corner.x >= screen.CAST_LEFT - 0.01 and corner.z <= screen.CAST_FAR + 0.01 and not screen._under_a_button(corner),
		"%s: a tap under ROLYO stays in reach and clear of it (%s)" % [station, corner])
	var beach := screen.water_spot(Vector2(size.x * 0.3, size.y * 0.3)) as Vector3
	check(beach.z >= screen.CAST_NEAR - 0.01, "%s: a tap on the beach stays on the water (z %.2f)" % [station, beach.z])
	var dock := screen.water_spot(Vector2(size.x / 2, size.y * 0.6)) as Vector3
	check(dock.z >= screen.DOCK_FRONT - 0.01, "%s: a tap on the dock goes in front of it (z %.2f)" % [station, dock.z])
	var before: Vector3 = screen._bite_spot.position
	check(screen.water_spot(Vector2(size.x / 2, -size.y * 20.0)) == before, "%s: a tap above the horizon keeps the spot" % station)

	# Taps on buttons never cast.
	var back: Button = _find_button(screen._ui, "Balik")
	check(back != null, "%s: the Balik button is there" % station)
	if back:
		_click(back.get_global_rect().get_center())
		await process_frame
		check(screen.state == screen.State.READY, "%s: a tap on Balik does not cast" % station)
	# A plain tap on the water still casts (the real input path).
	_click(Vector2(size.x * 0.25, size.y * 0.65))
	await process_frame
	check(screen.state == screen.State.CASTING or screen.state == screen.State.BITING,
		"%s: a tap on the water casts" % station)
	check(screen._bite_spot.position.x < -2.0, "%s: ... to where it was tapped (x %.2f)" % [station, screen._bite_spot.position.x])
	await create_timer(screen.CAST_TIME + 0.1).timeout
	# ROLYO is on screen now: a tap on it answers, it does not cast again.
	var rolyo: Control = screen.move_buttons()["r"]
	var spot: Vector3 = screen._bite_spot.position
	_click(rolyo.get_global_rect().get_center())
	await process_frame
	check(screen.state != screen.State.CASTING and screen._bite_spot.position == spot,
		"%s: a tap on ROLYO answers and does not cast" % station)
	screen.queue_free()
	await process_frame


func _check_market() -> void:
	var screen: Node = await _open("palengke")
	var size: Vector2 = root.get_visible_rect().size
	var spot: Vector3 = screen._bite_spot.position
	_click(Vector2(size.x / 2, size.y * 0.86))
	await process_frame
	check(screen.on_stall() and screen._bite_spot.position == spot, "palengke: a tap on the water does not cast at the market")
	screen.queue_free()
	await process_frame


func _tap_and_bite(screen: Node, tap: Vector2) -> Vector3:
	check(screen.cast_at(tap), "cast_at %s works" % tap)
	await create_timer(screen.CAST_TIME + 0.15).timeout
	return screen._bite_spot.position


func _wrong(screen: Node) -> String:
	for word: String in screen.answer_words():
		if word != screen.current_round().answer:
			return word
	return ""


func _land(screen: Node) -> void:
	screen.choose(screen.current_round().answer)
	screen._pass_message = ""  # keep fishing even if the station is passed
	screen.next()


func _click(at: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = at
		event.global_position = at
		root.push_input(event, true)  # viewport coordinates


func _find_button(node: Node, text: String) -> Button:
	for b in node.find_children("*", "Button", true, false):
		if (b as Button).text == text and (b as Button).is_visible_in_tree():
			return b
	return null


func check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)
