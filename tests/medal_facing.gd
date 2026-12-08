extends SceneTree
## The contest medal faces the learner: after a Paligsahan win on Isla Bukal and on
## Isla Loro the child turns to the camera and the medal's face (its +z, where the
## triangle is) points at the camera. Uses its own profile file, never the learners'.
## Run from the project folder:
##   godot --headless --path . -s res://tests/medal_facing.gd

var _failures: Array[String] = []
var _checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var store: Node = root.get_node("Store")
	DirAccess.remove_absolute("user://medal_profiles.json")
	store.profiles_path = "user://medal_profiles.json"
	store.attempt_log.logs_dir = "user://medal_logs"
	store.load_profiles()
	store.sign_in("TESTMEDAL", 4)  # a tester code opens every station
	for area_id in store.current.areas:
		store.current.areas[area_id].unlocked = true

	var bukal: Node = await _win("res://scenes/world/paligsahan.tscn", "din_rin", false)
	await create_timer(1.4).timeout  # the medal flies for ContestScreen.MEDAL_TIME (1.1 s)
	_check_facing(bukal, "Isla Bukal")
	bukal.queue_free()

	var loro: Node = await _win("res://scenes/world/takbo_paligsahan.tscn", "daw_raw", true)
	for i in 3:
		await process_frame  # the camera follows the child past the gate
	_check_facing(loro, "Isla Loro")
	loro.queue_free()

	DirAccess.remove_absolute("user://medal_profiles.json")
	print("medal facing: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAILED: " + failure)
	quit(1 if not _failures.is_empty() else 0)


## Opens a Paligsahan and answers right until the island's medal is won.
func _win(path: String, area_id: String, running: bool) -> Node:
	var screen: Node = load(path).instantiate()
	screen.area_id = area_id
	screen.station_id = "paligsahan"
	if running:
		screen.instant = true
	root.add_child(screen)
	await process_frame
	var won := false
	var rounds := 0
	while not won and rounds < 300:
		if not running:
			screen.cast()
		won = screen.choose(screen.current_round().answer).area_mastered
		if not won and not running:
			screen.next()
		rounds += 1
	check(won, "%s: the medal is won (%d rounds)" % [area_id, rounds])
	return screen


func _check_facing(screen: Node, island: String) -> void:
	check(screen.medal_on_child(), "%s: the medal hangs on the child" % island)
	check(screen.child_faces_camera(), "%s: the child turns to the camera" % island)
	var medal: Node3D = screen._medal
	var camera: Camera3D = screen._camera
	var to_camera := (camera.global_position - medal.global_position).normalized()
	var face := medal.global_basis.z.normalized()
	check(face.dot(to_camera) > 0.7, "%s: the medal's face points at the camera (%.2f)" % [island, face.dot(to_camera)])
	var child_to_medal := medal.global_position - (screen._child as Node3D).global_position
	child_to_medal.y = 0.0
	var flat_to_camera := Vector3(to_camera.x, 0.0, to_camera.z)
	check(child_to_medal.dot(flat_to_camera) > 0.0, "%s: the medal is on the camera's side of the child" % island)


func check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)
