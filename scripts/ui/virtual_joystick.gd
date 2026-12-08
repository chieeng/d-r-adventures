extends Control
## Virtual joystick at the bottom-left of the screen (GDD 6.2; replaces tap-to-walk,
## Open decision 11). Emits a direction whose length is 0..1; y points down the screen.

signal changed(direction: Vector2)

@export var base_radius := 90.0
@export var knob_radius := 40.0
@export var dead_zone := 0.15  ## small pushes are ignored so the child does not drift

var _touch_index := -1
var _knob := Vector2.ZERO  ## knob offset from the centre, in pixels


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var local := _to_local(event.position)
		if event.pressed and _touch_index == -1 and Rect2(Vector2.ZERO, size).has_point(local):
			_touch_index = event.index
			_move_knob(local)
			get_viewport().set_input_as_handled()
		elif not event.pressed and event.index == _touch_index:
			_touch_index = -1
			_knob = Vector2.ZERO
			changed.emit(Vector2.ZERO)
			queue_redraw()
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and event.index == _touch_index:
		_move_knob(_to_local(event.position))
		get_viewport().set_input_as_handled()


## The pause panel opened (the finger's lift never reaches a paused joystick): let go,
## so the child does not walk on by itself after Ituloy.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED and _touch_index != -1:
		_touch_index = -1
		_knob = Vector2.ZERO
		changed.emit(Vector2.ZERO)
		queue_redraw()


func _to_local(viewport_position: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * viewport_position


func _move_knob(local: Vector2) -> void:
	_knob = (local - size / 2.0).limit_length(base_radius)
	var direction := _knob / base_radius
	if direction.length() < dead_zone:
		direction = Vector2.ZERO
	changed.emit(direction)
	queue_redraw()


func _draw() -> void:
	var centre := size / 2.0
	draw_circle(centre, base_radius, Color(1, 1, 1, 0.22))
	draw_arc(centre, base_radius, 0.0, TAU, 48, Color(1, 1, 1, 0.65), 3.0, true)
	draw_circle(centre + _knob, knob_radius, Color(1, 1, 1, 0.85))
