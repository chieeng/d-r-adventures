extends SceneTree
## One word at a time in Takbo and Isla Loro's Paligsahan: after a gate, the next gate's
## sign and the moves wait until the gate just passed is behind the camera. The sign is
## on the gate's board in 3D and moves only with the gate, never on its own.
## Uses its own profile file, never the learners'. Run from the project folder:
##   godot --headless --path . -s res://tests/one_sign.gd

const WAITING := 1  ## RunningScreen.State (named here: the test loads before the autoloads)

var _failures: Array[String] = []
var _checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var store: Node = root.get_node("Store")
	DirAccess.remove_absolute("user://one_sign_profiles.json")
	store.profiles_path = "user://one_sign_profiles.json"
	store.attempt_log.logs_dir = "user://one_sign_logs"
	store.load_profiles()
	store.sign_in("TESTSIGN", 4)
	for area_id in store.current.areas:
		store.current.areas[area_id].unlocked = true
	await _check("res://scenes/world/takbo.tscn", "takbo", "Takbo")
	await _check("res://scenes/world/takbo_paligsahan.tscn", "paligsahan", "Isla Loro Paligsahan")
	var row := ProgressRow.new()
	row.show_count(8, 8, true)
	check(row.text.is_empty() and row.custom_minimum_size == Vector2.ZERO, "a passed station shows no extra \"Tapos na\" line")
	row.free()
	DirAccess.remove_absolute("user://one_sign_profiles.json")
	print("one sign: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAILED: " + failure)
	quit(1 if not _failures.is_empty() else 0)


func _check(path: String, station: String, where: String) -> void:
	var screen: Node = load(path).instantiate()
	screen.area_id = "daw_raw"
	screen.station_id = station
	root.add_child(screen)
	await process_frame
	check(screen._sign.visible, "%s: the first gate's sign shows at once" % where)
	var niyog := false
	for label in screen._ui.find_children("*", "Label", true, false):
		niyog = niyog or (label as Label).text.begins_with("Niyog")
	check(not niyog, "%s: no Niyog counter on the screen" % where)
	for i in 600:
		if screen.state == WAITING:
			break
		await process_frame
	var old_gate_z: float = screen.gate_z()
	screen.choose(screen.current_round().answer)
	var hidden_while_seen := true
	var shown_later := false
	var moves_with_sign := true
	for i in 600:
		await process_frame
		var camera: Camera3D = screen._camera
		var gate_in_view: bool = screen.gate_z() != old_gate_z \
				and camera.is_position_in_frustum(screen._route.frame(old_gate_z).origin + Vector3.UP)
		if gate_in_view and screen._sign.visible:
			hidden_while_seen = false
		var buttons_on := false
		for b: Control in screen._move_buttons.values():
			buttons_on = buttons_on or b.visible
		if screen.gate_z() != old_gate_z and buttons_on != screen._sign.visible:
			moves_with_sign = false
		if screen.gate_z() != old_gate_z and screen._sign.visible:
			shown_later = true
			break
	check(hidden_while_seen, "%s: the next sign waits while the last gate is in view" % where)
	check(shown_later, "%s: the next sign shows once the last gate is behind the camera" % where)
	check(moves_with_sign, "%s: the moves come with the sign" % where)
	# Running up to the gate: the sign stays on the gate's board the whole way.
	var on_board := true
	var frames := 0
	while screen.state != WAITING and frames < 600:
		await process_frame
		frames += 1
		var board: Node3D = screen._sign_board
		var spot: Vector3 = screen._gate.global_transform * screen.sign_spot()
		if not board.visible or board.global_position.distance_to(spot) > 0.01 \
				or not board.global_basis.z.is_equal_approx(screen._gate.global_basis.z):
			on_board = false
	check(on_board and frames > 10, "%s: the sign stays fixed on the gate's board as the child runs up (%d frames)" % [where, frames])
	check(not screen._gate.get_node("Word").visible, "%s: the gate's painted word hides behind the sign" % where)
	screen.queue_free()
	await process_frame


func check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)
