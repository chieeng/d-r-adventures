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
@export var smoothing := 8.0          ## how fast it catches up with the target
@export var wait_after_drag := 1.5    ## seconds after a drag before it swings back on its own

var target: Node3D
var yaw := 0.0  ## 0 = behind a target that faces -z (the camera looks north)
## While set (a Vector3), the camera looks at this point instead of the target.
var focus_point: Variant = null

var _drag_index := -1
var _since_drag := 100.0
var _last_target := Vector3.INF


func _process(delta: float) -> void:
	if target == null:
		return
	_since_drag += delta
	var at := target.global_position
	var moved := Vector2(at.x - _last_target.x, at.z - _last_target.z).length() if _last_target != Vector3.INF else 0.0
	_last_target = at
	if swing_behind > 0.0 and focus_point == null and _since_drag > wait_after_drag and moved > 0.0005:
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
	yaw -= pixels.x * turn_per_pixel
	pitch_degrees = clampf(pitch_degrees - pixels.y * turn_per_pixel * 40.0, min_pitch_degrees, max_pitch_degrees)
	_since_drag = 0.0


## The yaw that puts the camera right behind the target (models face +z).
func behind_yaw() -> float:
	if target == null:
		return yaw
	var facing := target.global_basis.z
	return atan2(-facing.x, -facing.z)


## Puts the camera behind the target at once (on arrival, after a teleport).
func snap_behind() -> void:
	yaw = behind_yaw()
	place(1.0)


## Moves the camera `weight` of the way (1 = all the way) to its place.
func place(weight: float) -> void:
	if target == null:
		return
	var look: Vector3 = focus_point if focus_point != null else target.global_position + Vector3(0, look_height, 0)
	var pitch := deg_to_rad(pitch_degrees)
	var offset := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * Vector3(0, 0, distance)
	global_position = global_position.lerp(look + offset, clampf(weight, 0.0, 1.0))
	if global_position.distance_to(look) > 0.01:
		look_at(look)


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
