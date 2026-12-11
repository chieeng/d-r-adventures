extends SceneTree
## Footsteps: the child's feet make soft sounds in time with the walk and run on the home
## island and the island hubs, faster when running, none while standing or in the air;
## a light knock on the wooden dock and a soft crunch on sand. Uses its own profile file.
## Run from the project folder:
##   godot --headless --path . -s res://tests/footsteps.gd

const PROFILES := "user://steps_profiles.json"

var _failures: Array[String] = []
var _checks := 0
var _main: Node
var _store: Node
var _sfx: GDScript
var _played: Array = []  ## every effect started, in order


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_store = root.get_node("Store")
	DirAccess.remove_absolute(PROFILES)
	_store.profiles_path = PROFILES
	_store.attempt_log.logs_dir = "user://steps_logs"
	_store.load_profiles()
	_sfx = load("res://scripts/ui/sfx.gd")
	_sfx.settings_path = "user://steps_settings.cfg"
	root.size = Vector2i(1280, 720)
	root.child_entered_tree.connect(func(n: Node) -> void:
		if n is AudioStreamPlayer:
			_played.append(n.stream))
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await _frames(2)
	_main.screen()._sign_in("TESTSTEPS", 4)
	for area_id in _store.current.areas:
		_store.current.areas[area_id].unlocked = true
	await _frames(2)

	await _check_screen("home island")
	_main.show_island("din_rin")
	await _frames(3)
	await _check_screen("Isla Bukal hub")

	# Wood on the dock, sand elsewhere.
	_main.show_home()
	await _frames(3)
	var home: Node = _main.screen()
	var player: Node = home._player
	check(player.ground_kind() == "sand", "sand where the child starts")
	var dock: Node3D = home.get_node("Dock")
	var on_dock := _dock_point(player, dock)
	check(on_dock != Vector3.INF, "found a spot on the dock")
	if on_dock != Vector3.INF:
		player.global_position = on_dock
		check(player.ground_kind() == "wood", "wood on the dock")
	_finish()


## Walking, running, standing and jumping on the shown screen.
func _check_screen(where: String) -> void:
	var player: Node = _main.screen()._player
	await create_timer(0.4).timeout
	var mark := _played.size()
	await create_timer(1.0).timeout
	check(_steps(mark) == 0, "no footsteps while standing on the " + where)

	player.jump()
	mark = _played.size()
	await create_timer(0.35).timeout
	check(player.is_airborne() and _steps(mark) == 0, "no footsteps in the air on the " + where)
	await create_timer(0.8).timeout

	var ran := await _walk(player, Vector2(0.1, -0.98), 1.5)  # into the island
	var walked := await _walk(player, Vector2(-0.1, 0.6), 1.5)  # and back toward the shore
	check(walked >= 2, "footsteps while walking on the %s (%d in 1.5 s)" % [where, walked])
	check(ran > walked, "faster footsteps when running on the %s (%d vs %d)" % [where, ran, walked])
	check(ran <= 7, "not a clatter: at most about 4 steps a second running (%d in 1.5 s)" % ran)


## Pushes the joystick for `seconds`; returns the footsteps heard (steady pace only).
func _walk(player: Node, push: Vector2, seconds: float) -> int:
	player.joystick_direction = push
	await create_timer(0.4).timeout  # get up to speed
	var mark := _played.size()
	await create_timer(seconds).timeout
	var count := _steps(mark)
	player.joystick_direction = Vector2.ZERO
	await create_timer(0.6).timeout
	return count


func _steps(mark: int) -> int:
	var count := 0
	for stream in _played.slice(mark):
		for name in ["step_sand_1", "step_sand_2", "step_wood_1", "step_wood_2"]:
			if stream == _sfx.SOUNDS[name]:
				count += 1
	return count


## A point on top of the dock's boards (the highest ray hit on the dock).
func _dock_point(player: Node3D, dock: Node3D) -> Vector3:
	var space := player.get_world_3d().direct_space_state
	for dx in range(-4, 5):
		for dz in range(-8, 9):
			var p := dock.global_position + Vector3(dx * 0.5, 0, dz * 0.5)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0, 20, 0), p + Vector3(0, -5, 0)))
			var node: Node = hit.get("collider")
			while node:
				if node == dock:
					return hit.position
				node = node.get_parent()
	return Vector3.INF


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _finish() -> void:
	_main.queue_free()
	await _frames(2)
	DirAccess.remove_absolute(PROFILES)
	DirAccess.remove_absolute("user://steps_settings.cfg")
	print("footsteps: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAILED: " + failure)
	quit(1 if not _failures.is_empty() else 0)
