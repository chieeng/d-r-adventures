extends SceneTree
## The island houses are bahay kubo the child can walk into (WalkInHouse): up the bamboo
## stairs and through the door; the roof and the front wall lift off while the child is in
## the room; the walls and the furniture stop the child; the chest's talk (Isla Ko) opens
## only from inside; nobody walks under a house; and houses that are only looked at carry
## no unseen shapes. Uses its own profile file, never the learners'.
## Run from the project folder:
##   godot --headless --path . -s res://tests/walk_in_house.gd

const PROFILES := "user://walk_in_profiles.json"
## Where each kind of house has the foot of its stairs, in its own space: x, z.
const STAIRS := {"": Vector2(0.6, 3.9), "din_rin": Vector2(0.0, 4.3), "daw_raw": Vector2(0.0, 5.2), "dito_diyan": Vector2(0.6, 3.9)}

var _failures: Array[String] = []
var _checks := 0
var _main: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var store: Node = root.get_node("Store")
	DirAccess.remove_absolute(PROFILES)
	store.profiles_path = PROFILES
	store.attempt_log.logs_dir = "user://walk_in_logs"
	store.load_profiles()
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await _frames(3)
	_main.screen()._sign_in("TESTKUBO", 4)  # a tester code opens every island
	for area_id in store.current.areas:
		store.current.areas[area_id].unlocked = true
	await _frames(3)
	if _main.tutorial:
		_main.tutorial.skip_button.pressed.emit()
	await _frames(2)

	await _check_home()
	for area_id in ["din_rin", "daw_raw", "dito_diyan"]:
		_main.show_island(area_id, "")
		await _frames(8)
		await _check_hub(area_id)
	_check_models()

	DirAccess.remove_absolute(PROFILES)
	print("walk in house: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAILED: " + failure)
	quit(1 if not _failures.is_empty() else 0)


func _check_home() -> void:
	var home: Node = _main.screen()
	var player: Node3D = home._player
	var camera: FollowCamera = home._camera
	check_eq(home._houses.size(), 1, "the home island has one house to walk into")
	var house: WalkInHouse = home._houses[0]
	check(house.lid != null and house.room.size.x > 3.0 and house.room.size.z > 3.0, "the hut has a lid and a room of a good size")
	check(not (home.get_node("Hut") as Node3D).has_meta("block_radius"), "the hut no longer keeps the child away with a ring")
	var hut: Node3D = house.model
	var floor_y := hut.global_position.y + house.room.position.y + 0.4

	# Up the stairs and in.
	await _stand_at_stairs(home, house, "")
	check(not house.inside and house.lid.visible, "outside, the hut has its roof on")
	await _walk(home, Vector2(0, -0.8), 3.2)
	check(house.inside, "walking up the stairs and on takes the child into the room")
	check(not house.lid.visible, "inside, the roof and the front wall are off")
	check(camera.room_view != null, "inside, the camera looks into the room from the front")
	check(absf(player.global_position.y - floor_y) < 0.05, "the child stands on the house's floor (%.2f)" % player.global_position.y)
	check_eq(player.ground_kind(), "wood", "footsteps in the house knock on wood")

	# The walls stop the child.
	await _walk(home, Vector2(0, -1), 2.0)
	var local: Vector3 = hut.global_transform.affine_inverse() * player.global_position
	check(local.z > house.room.position.z + 0.2, "the back wall stops the child (%.2f)" % local.z)
	await _walk(home, Vector2(-1, 0), 2.5)
	local = hut.global_transform.affine_inverse() * player.global_position
	check(local.x > house.room.position.x + 0.2, "the side wall stops the child (%.2f)" % local.x)
	check(house.inside, "the child is still in the room after walking into the walls")

	# The chest opens Isla Ko's talk, and only from the floor it stands on.
	var spot: TalkSpot = home.get_node("TalkSpots/Hut")
	check_eq(spot.prompt_text(), "Buksan", "the chest's bubble says Buksan")
	player.global_position = Vector3(spot.global_position.x - 0.3, spot.global_position.y, spot.global_position.z)
	await _frames(4)
	check(home._nearest_spot() == spot, "next to the chest, its talk opens")
	var below := Vector3(hut.global_position.x + house.room.end.x + 0.9, hut.global_position.y, spot.global_position.z)
	player.global_position = below
	await _frames(4)
	check(home._nearest_spot() != spot, "on the ground beside the house, the chest's talk does not open")

	# Out again.
	player.global_position = hut.global_transform * Vector3(STAIRS[""].x, house.room.position.y + 0.4, 0.0)
	await _frames(4)
	check(house.inside, "back in the room")
	player.rotation.y = hut.global_rotation.y
	await _walk(home, Vector2(0, 0.8), 2.2)
	check(not house.inside and house.lid.visible, "walking out of the door puts the roof back on")
	check(camera.room_view == null, "outside, the camera follows the child again")
	check(absf(player.global_position.y - hut.global_position.y) < 0.1, "the child is back on the ground (%.2f)" % player.global_position.y)

	# Nobody walks under the house: pushed at its side, the child stops at the floor's edge
	# (or slides along it), and is never under the floor or up on it.
	var edge := hut.global_position.x + house.room.position.x - 0.3
	player.global_position = Vector3(edge - 2.0, hut.global_position.y, hut.global_position.z)
	camera.yaw = -PI / 2  # looking east: joystick up walks at the house
	camera.place(1.0)
	await _frames(6)
	var under := false
	player.joystick_direction = Vector2(0, -0.8)
	for i in 240:
		await process_frame
		local = hut.global_transform.affine_inverse() * player.global_position
		if absf(local.x) < house.room.size.x / 2.0 + 0.25 and local.z > house.room.position.z - 0.25 \
				and local.z < house.room.end.z + 0.45 and local.y < 0.6:
			under = true
	player.joystick_direction = Vector2.ZERO
	await _frames(10)
	check(not under, "the child cannot walk in under the floor")
	check(absf(player.global_position.y - hut.global_position.y) < 0.3, "nor step up onto it from the side (%.2f)" % player.global_position.y)

	# The camera keeps the house from hiding the child.
	player.global_position = Vector3(hut.global_position.x, hut.global_position.y, hut.global_position.z - house.room.size.z / 2.0 - 1.6)
	camera.yaw = 0.0  # the camera is to the south: the house is between it and the child
	await _frames(30)
	check(camera.global_position.distance_to(player.global_position) < 5.0, "behind the house, the camera comes in front of it (%.1f m)"
			% camera.global_position.distance_to(player.global_position))


func _check_hub(area_id: String) -> void:
	var hub: Node = _main.screen()
	check_eq(hub._houses.size(), 2, "%s: two houses to walk into" % area_id)
	for index in hub._houses.size():
		var house: WalkInHouse = hub._houses[index]
		check(house.lid != null and house.room.size.x > 3.0, "%s house %d has a lid and a room" % [area_id, index + 1])
		var holder := house.model.get_parent() as Node3D
		check(not holder.has_meta("block_radius"), "%s house %d has no ring round it" % [area_id, index + 1])
		await _stand_at_stairs(hub, house, area_id)
		await _walk(hub, Vector2(0, -0.8), 4.2)
		check(house.inside and not house.lid.visible, "%s house %d: up the stairs and into the room" % [area_id, index + 1])
		for other: WalkInHouse in hub._houses:
			if other != house:
				check(not other.inside and other.lid.visible, "%s: the other house keeps its roof on" % area_id)
		# back to the open air for the next one
		hub._player.global_position = Vector3(12.0, 1.25, 2.0)
		await _frames(4)
		check(not house.inside and house.lid.visible, "%s house %d: away from it, the roof is back" % [area_id, index + 1])


## Houses bring one picture each for the shell and the lid (two draw calls a house), and a
## house that is only looked at carries no unseen shapes.
func _check_models() -> void:
	# Loaded here, not named: IslandLooks leans on scripts that use the Store autoload, which
	# is not there yet when a test script is compiled.
	var looks: Script = load("res://scripts/world/island_looks.gd")
	for area_id in ["", "din_rin", "daw_raw"]:
		var walk_in: Node3D = looks.new_house(area_id, true)
		var meshes := walk_in.find_children("*", "MeshInstance3D", true, false)
		check_eq(meshes.size(), 2, "house '%s': a shell and a lid" % area_id)
		for mesh: MeshInstance3D in meshes:
			check_eq(mesh.mesh.get_surface_count(), 1, "house '%s' %s: one surface" % [area_id, mesh.name])
		check_eq(walk_in.find_children("*", "StaticBody3D", true, false).size(), 3, "house '%s': solid, roof and room shapes" % area_id)
		walk_in.free()
		var scenery: Node3D = looks.new_house(area_id, false)
		check_eq(scenery.find_children("*", "StaticBody3D", true, false).size(), 0, "a house only looked at has no unseen shapes ('%s')" % area_id)
		scenery.free()


## Puts the child a little way in front of a house's stairs, facing its door, the camera
## straight behind.
func _stand_at_stairs(screen: Node, house: WalkInHouse, area_id: String) -> void:
	var model := house.model
	var foot: Vector2 = STAIRS[area_id]
	var start: Vector3 = model.global_transform * Vector3(foot.x, 0, foot.y + 1.0)
	var player: Node3D = screen._player
	var hit := player.get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(Vector3(start.x, 30, start.z), Vector3(start.x, -5, start.z), WalkInHouse.GROUND))
	player.global_position = Vector3(start.x, hit.position.y if not hit.is_empty() else model.global_position.y, start.z)
	player.rotation.y = model.global_rotation.y + PI
	await _frames(3)
	var camera := screen._camera as FollowCamera
	camera.yaw = model.global_rotation.y
	camera.place(1.0)  # straight behind the child at once: the stick's "up" is toward the door
	await _frames(6)


func _walk(screen: Node, stick: Vector2, seconds: float) -> void:
	screen._player.joystick_direction = stick
	await create_timer(seconds).timeout
	screen._player.joystick_direction = Vector2.ZERO
	await create_timer(0.35).timeout


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func check_eq(got: Variant, want: Variant, what: String) -> void:
	check(got == want, "%s (got %s, want %s)" % [what, str(got), str(want)])
