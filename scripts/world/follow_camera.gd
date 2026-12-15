class_name FollowCamera
extends Camera3D
## Third-person camera for the walk areas: the home island (the child) and the sea (the
## raft or bangka). It sits behind and above the target and follows it smoothly.
## Drag anywhere the joystick does not take (a finger, or the mouse on a computer) to turn
## it around the target and tilt it a little. When the learner is not turning it, it slowly
## swings back behind the way the target faces while the target moves.
## The stations (Pamimingwit, Palengke, Takbo, the contests) keep their own fixed cameras.

@export var distance := 8.0           ## from the point looked at
@export var look_height := 1.0        ## the point looked at, above the target's origin
@export_range(-80, 0) var pitch_degrees := -22.0  ## tilt: 0 level, -90 straight down
@export_range(-80, 0) var min_pitch_degrees := -60.0
@export_range(-80, 0) var max_pitch_degrees := -8.0
@export var turn_per_pixel := 0.006   ## radians turned per pixel dragged
@export var swing_behind := 1.2       ## how fast it swings back behind a moving target (0 = never)
@export var smoothing := 12.0         ## how fast it catches up with the target
@export var wait_after_drag := 1.5    ## seconds after a drag before it swings back on its own
## The camera swings behind only while the target walks roughly away from it (within
## this many degrees of straight ahead). Walking sideways or toward the camera then keeps
## the view still, so a held stick walks a straight line instead of a circle (the stick is
## relative to the camera). 180 = always swing (the sea, where the boat turns slowly).
@export_range(0, 180) var swing_cone_degrees := 60.0
## In a room (see `room_view`): how steeply the camera looks down and how far back it is.
@export_range(-80, 0) var room_pitch_degrees := -40.0
@export var room_distance := 7.5
@export var keep_out_of_ground := false  ## pull in when a hill (collision) is between camera and child

var target: Node3D
var yaw := 0.0  ## 0 = behind a target that faces -z (the camera looks north)
## While set (a Vector3), the camera looks at this point instead of the target.
var focus_point: Variant = null
## While set (a turn in radians), the child is in a house's room (WalkInHouse): the camera
## looks in from the room's front, higher and steeper, like a doll's house, and does not
## turn with a drag or swing behind the child.
var room_view: Variant = null
## What the "keep out of the ground" ray hits (physics layers).
var ray_mask := WalkInHouse.CAMERA_MASK

## Things that may stand between the camera and the target: {node, radius, top}. When one
## does, the camera comes in closer, in front of it, so the child is never hidden.
var _occluders: Array[Dictionary] = []

var _drag_index := -1
var _since_drag := 100.0
var _last_target := Vector3.INF
var _room := 0.0  ## 0 in the open air, 1 in the room view (eased between)


func _ready() -> void:
	process_priority = 100  # after the child or the boat has moved this frame, so it never trails a frame behind


func _process(delta: float) -> void:
	if target == null:
		return
	_since_drag += delta
	var at := target.global_position
	var moved := Vector2(at.x - _last_target.x, at.z - _last_target.z).length() if _last_target != Vector3.INF else 0.0
	_last_target = at
	var in_room := room_view != null and focus_point == null
	_room = move_toward(_room, 1.0 if in_room else 0.0, delta * 2.5)
	var ahead := absf(angle_difference(yaw, behind_yaw())) <= deg_to_rad(swing_cone_degrees)
	if in_room:
		yaw = lerp_angle(yaw, float(room_view), 1.0 - exp(-5.0 * delta))
	elif swing_behind > 0.0 and ahead and focus_point == null and _since_drag > wait_after_drag and moved > 0.0005:
		yaw = lerp_angle(yaw, behind_yaw(), 1.0 - exp(-swing_behind * delta))
	place(1.0 - exp(-smoothing * delta))


func _unhandled_input(event: InputEvent) -> void:
	# A mouse on a computer arrives as touches too (emulate_touch_from_mouse), so only
	# touches are read. The joystick marks its own touches as handled, so they never get here.
	var touch := event as InputEventScreenTouch
	if touch:
		if touch.pressed and _drag_index == -1:
			_drag_index = touch.index
		elif not touch.pressed and touch.index == _drag_index:
			_drag_index = -1
		return
	var drag := event as InputEventScreenDrag
	if drag and drag.index == _drag_index:
		turn(drag.relative)


## Turns the camera as for a drag of `pixels` (x turns around, y tilts).
func turn(pixels: Vector2) -> void:
	if room_view != null:
		return  # the room is always seen from its front
	yaw -= pixels.x * turn_per_pixel
	pitch_degrees = clampf(pitch_degrees - pixels.y * turn_per_pixel * 40.0, min_pitch_degrees, max_pitch_degrees)
	_since_drag = 0.0


## The yaw that puts the camera right behind the target (models face +z).
func behind_yaw() -> float:
	if target == null:
		return yaw
	var facing := target.global_basis.z
	return atan2(-facing.x, -facing.z)


## Puts the camera behind the target at once (on arrival, after a teleport). When a prop
## stands right behind the target (a stall after a contest, the signpost at the spawn),
## the camera turns a little to the nearest side with a clear view instead of starting
## inside the prop.
func snap_behind() -> void:
	yaw = behind_yaw()
	if target != null and _reach_at(yaw) < distance * 0.6:
		for step in [0.35, -0.35, 0.7, -0.7, 1.05, -1.05, 1.4, -1.4]:
			if _reach_at(yaw + step) >= distance * 0.9:
				yaw += step
				break
	place(1.0)


## How far out the camera can sit at this yaw before a prop is in the way.
func _reach_at(at_yaw: float) -> float:
	var look := target.global_position + Vector3(0, look_height, 0)
	var back := Basis(Vector3.UP, at_yaw) * Basis(Vector3.RIGHT, deg_to_rad(pitch_degrees)) * Vector3(0, 0, 1)
	return _clear_distance(look, back)


## Moves the camera `weight` of the way (1 = all the way) to its place.
func place(weight: float) -> void:
	if target == null:
		return
	var look: Vector3 = focus_point if focus_point != null else target.global_position + Vector3(0, look_height, 0)
	var room := smoothstep(0.0, 1.0, _room)
	var pitch := deg_to_rad(lerpf(pitch_degrees, room_pitch_degrees, room))
	var back := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * Vector3(0, 0, 1)
	var reach := distance if focus_point != null else _clear_distance(look, back)
	if keep_out_of_ground and is_inside_tree() and room_view == null:
		reach = _clear_of_ground(look, back, reach)
	reach = lerpf(reach, room_distance, room)
	global_position = global_position.lerp(look + back * reach, clampf(weight, 0.0, 1.0))
	if global_position.distance_to(look) > 0.01:
		look_at(look)


## Adds something the camera must not look through (a person, a tree, the hut). `radius`
## is how wide it is; its height comes from its meshes.
func add_occluder(node: Node3D, radius: float) -> void:
	if node == null or node == target:
		return
	# A prop wider than where it blocks feet (the signpost's boards, a stall's awning)
	# sets "camera_radius" so the camera keeps clear of all of it.
	radius = maxf(radius, float(node.get_meta("camera_radius", 0.0)))
	var top := node.global_position.y + 2.0
	for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		var box := mesh.global_transform * mesh.get_aabb()
		top = maxf(top, box.end.y) if mesh.is_visible_in_tree() else top
	_occluders.append({"node": node, "radius": radius, "top": top})


## Shortens `reach` so no ground (a hill) is between the point looked at and the camera.
func _clear_of_ground(look: Vector3, back: Vector3, reach: float) -> float:
	var query := PhysicsRayQueryParameters3D.create(look, look + back * (reach + 0.6), ray_mask)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return reach
	return maxf(look.distance_to(hit.position) - 0.6, 1.6)


## How far back the camera can be along `back` from `look` without anything in between.
func _clear_distance(look: Vector3, back: Vector3) -> float:
	var reach := distance
	var flat := Vector2(back.x, back.z)
	var flat_length := flat.length()
	if flat_length < 0.01:
		return reach
	for item in _occluders:
		var node: Node3D = item.node
		if not is_instance_valid(node) or not node.is_visible_in_tree():
			continue
		var centre := Vector2(node.global_position.x - look.x, node.global_position.z - look.z)
		var along := centre.dot(flat / flat_length)  # metres out along the ground towards the camera
		var radius: float = item.radius
		if along <= 0.0 or along - radius > reach * flat_length:
			continue  # behind the child, or further away than the camera
		var side := absf(centre.cross(flat / flat_length))
		if side > radius + 0.35:
			continue  # off to one side
		var t := along / flat_length  # distance along the camera line at that point
		if look.y + back.y * t > float(item.top):
			continue  # the camera looks over it
		reach = minf(reach, maxf((along - radius - 0.4) / flat_length, 1.6))
	return reach


## Joystick direction (y down the screen) to a flat world direction: up = away from the
## camera, right = the camera's right.
func flat_direction(stick: Vector2) -> Vector3:
	var right := Vector3(global_basis.x.x, 0, global_basis.x.z).normalized()
	var back := Vector3(global_basis.z.x, 0, global_basis.z.z).normalized()
	return right * stick.x + back * stick.y


## A flat world offset to screen axes (x right, y down), for arrows and edge tags.
func screen_direction(offset: Vector3) -> Vector2:
	var right := Vector3(global_basis.x.x, 0, global_basis.x.z).normalized()
	var back := Vector3(global_basis.z.x, 0, global_basis.z.z).normalized()
	return Vector2(offset.dot(right), offset.dot(back))
