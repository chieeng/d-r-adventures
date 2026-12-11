extends SceneTree
## On the home island (Continue, or back from the sea) the child faces the learner: its
## face is on the screen, not its back. The camera still sits south of the child looking
## north into the island, and the child still turns and walks the way the joystick points.
## Run from the project folder:
##   godot --headless --path . -s res://tests/arrival_facing.gd

var _failures: Array[String] = []
var _checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var home: Node = load("res://scenes/world/home_island.tscn").instantiate()
	root.add_child(home)
	for i in 3:
		await process_frame
	var player: Node3D = home.get_node("Player")
	var camera: Camera3D = home.get_node("Camera")

	var face := player.global_basis.z  # the model faces +z
	face.y = 0.0
	var to_camera := camera.global_position - player.global_position
	to_camera.y = 0.0
	_check(face.normalized().dot(to_camera.normalized()) > 0.95,
			"the child's face points at the camera on arrival")
	var look := -camera.global_basis.z
	_check(look.z < -0.9, "the camera still looks north, into the island")

	# Pushing the joystick up walks away from the camera: the child turns round.
	var start := player.global_position
	player.joystick_direction = Vector2(0, -1)
	await create_timer(0.8).timeout
	player.joystick_direction = Vector2.ZERO
	var walk_face := player.global_basis.z
	_check(walk_face.z < -0.7, "joystick up turns the child to walk north (back to the camera)")
	_check(player.global_position.z < start.z - 0.5, "the child walked north")

	home.queue_free()
	print("arrival facing: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAILED: " + failure)
	quit(1 if not _failures.is_empty() else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)
