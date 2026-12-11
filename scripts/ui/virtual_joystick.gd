extends Control
## Virtual joystick at the bottom-left of the screen (GDD 6.2; replaces tap-to-walk,
## Open decision 11). Emits a direction whose length is 0..1; y points down the screen.
## Kept inside the phone's safe area (SafeArea).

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


## Dark ring, dark see-through base and a white knob with a dark rim: the joystick reads on
## bright sand and white foam as well as on grass and the sea.
const INK := Color(0.1, 0.2, 0.3)          ## the HUD's outline colour
## The mockup's cream joystick: a sand-coloured base, a beige ring, light arrows.
const BASE := Color(0.82, 0.76, 0.58, 0.85)
const RING := Color(0.97, 0.93, 0.82, 1)
const RING_LIGHT := Color(0.7, 0.62, 0.46, 0.9)
const ARROW := Color(1, 0.98, 0.92, 0.95)
## At sea the joystick is blue with a white ring (the mockup), so it reads on the water.
const SEA_BASE := Color(0.13, 0.45, 0.86, 0.75)
const SEA_RING := Color(0.07, 0.3, 0.62, 1)
const SEA_RING_LIGHT := Color(1, 1, 1, 0.9)

var blue := false:
	set(value):
		if blue != value:
			blue = value
			queue_redraw()


func _ready() -> void:
	SafeArea.keep_inside(self)


func _draw() -> void:
	var centre := size / 2.0
	draw_circle(centre, base_radius, SEA_BASE if blue else BASE)
	draw_arc(centre, base_radius, 0.0, TAU, 64, SEA_RING if blue else RING, 7.0, true)
	draw_arc(centre, base_radius - 5.0, 0.0, TAU, 64, SEA_RING_LIGHT if blue else RING_LIGHT, 2.5, true)
	# Four small arrows: the joystick moves every way.
	for i in 4:
		var dir := Vector2.from_angle(i * PI / 2.0)
		var side := dir.orthogonal()
		var tip := centre + dir * (base_radius - 14.0)
		draw_colored_polygon(PackedVector2Array([tip, tip - dir * 14.0 + side * 11.0, tip - dir * 14.0 - side * 11.0]), ARROW)
	var knob := centre + _knob
	draw_circle(knob + Vector2(0, 4), knob_radius, Color(0, 0, 0, 0.25))  # a soft shadow
	draw_circle(knob, knob_radius + 4.0, SEA_RING if blue else Color(0.72, 0.64, 0.5))
	draw_circle(knob, knob_radius, Color(1, 1, 1, 0.95))
