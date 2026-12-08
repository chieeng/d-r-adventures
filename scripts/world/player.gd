extends Node3D
## The learner's child character (REQ-102, GDD 6.2). Walks with the virtual joystick
## (arrow keys also work when testing on a computer), faces the way it moves and plays
## its walk animation (idle when it stands). It stays on dry ground, does not climb or step
## off cliffs, and walks around anything with "block_radius".

@export var speed := 4.0
@export var body_radius := 0.35
@export var min_ground_height := 0.7  ## lower ground is sea or wet sand: not walkable

## Ground steeper than this (rise per metre walked) stops the child, up or down: cliffs
## and steep banks. MAX_STEP lets it over small edges (the dock's boards, a kerb of sand).
const MAX_SLOPE := 1.5
const MAX_STEP := 0.15

var joystick_direction := Vector2.ZERO  ## set by the joystick; y points down the screen
var camera: Camera3D
var obstacles: Array[Node3D] = []  ## nodes with metadata "block_radius"

@onready var _body: Node3D = $Body


func _process(delta: float) -> void:  # every drawn frame, so the camera follows smoothly
	var direction := joystick_direction
	var keys := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if keys != Vector2.ZERO:
		direction = keys
	direction = direction.limit_length(1.0)

	if direction == Vector2.ZERO:
		_animate("idle", 1.0)
		return

	var step := _screen_to_world(direction) * speed * delta
	var start := global_position
	# Measure rises from the ground under the child, not from its own height: if it was put
	# down a little above or below the ground (after a station, a scene change), every step
	# looked like a cliff and the child could never move again.
	var here := _ground_height(start)
	var base_y := start.y if is_nan(here) else here
	# Try the full step, then slide along x or z alone (along a wall or the shore).
	for candidate in [start + step, start + Vector3(step.x, 0, 0), start + Vector3(0, 0, step.z)]:
		var target := _push_out_of_obstacles(candidate)
		var ground := _ground_height(target)
		var rise := absf(ground - base_y) if not is_nan(ground) else 0.0
		if not is_nan(ground) and rise <= MAX_STEP + Vector2(target.x - start.x, target.z - start.z).length() * MAX_SLOPE:
			global_position = Vector3(target.x, ground, target.z)
			break

	var facing := atan2(step.x, step.z)  # the model faces +Z
	rotation.y = lerp_angle(rotation.y, facing, 1.0 - exp(-14.0 * delta))
	_animate("walk", lerpf(0.6, 1.3, direction.length()))  # a light push walks slowly


func _animate(anim: String, anim_speed: float) -> void:
	var body := _body as AnimatedModel
	if body:
		body.play(anim, 0.2, anim_speed)


## Joystick up = away from the camera, right = camera right.
func _screen_to_world(direction: Vector2) -> Vector3:
	var forward := Vector3.FORWARD
	var right := Vector3.RIGHT
	if camera:
		forward = -camera.global_basis.z
		right = camera.global_basis.x
	forward = Vector3(forward.x, 0, forward.z).normalized()
	right = Vector3(right.x, 0, right.z).normalized()
	return right * direction.x - forward * direction.y


func _push_out_of_obstacles(point: Vector3) -> Vector3:
	for obstacle in obstacles:
		if not obstacle.is_visible_in_tree():
			continue  # decorations that are still locked do not block
		var centre := Vector2(obstacle.global_position.x, obstacle.global_position.z)
		var offset := Vector2(point.x, point.z) - centre
		var reach := float(obstacle.get_meta("block_radius")) + body_radius
		if offset.length() < reach:
			if offset == Vector2.ZERO:
				offset = Vector2.RIGHT
			var pushed := centre + offset.normalized() * reach
			point = Vector3(pushed.x, point.y, pushed.y)
	return point


## Height of walkable ground at the point, or NAN when it is sea or off the island.
## Five rays a little apart so the small gaps between dock planks do not count as sea.
func _ground_height(point: Vector3) -> float:
	var space := get_world_3d().direct_space_state
	var best := NAN
	for offset in [Vector2.ZERO, Vector2(0.1, 0), Vector2(-0.1, 0), Vector2(0, 0.1), Vector2(0, -0.1)]:
		var x: float = point.x + offset.x
		var z: float = point.z + offset.y
		var hit := space.intersect_ray(
			PhysicsRayQueryParameters3D.create(Vector3(x, 20.0, z), Vector3(x, -5.0, z)))
		if not hit.is_empty() and (is_nan(best) or hit.position.y > best):
			best = hit.position.y
	if is_nan(best) or best < min_ground_height:
		return NAN
	return best
