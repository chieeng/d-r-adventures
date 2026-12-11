class_name JumpButton
extends Control
## The round TALON [Jump] button at the bottom right of the island hubs, across from the
## joystick, so one thumb walks and the other jumps. Big (190 px) for small fingers.
## Reads touches itself, like the joystick, so it works while the other finger holds the
## joystick and a tap on it never turns the camera.

signal pressed

const DIAMETER := 190.0
const MARGIN := 30.0
const FILL := Color(0.2, 0.58, 0.32, 0.96)   ## UiKit.GO_COLOR, bright like the start screen
const RIM := Color(1, 0.96, 0.84, 1)  ## the mockup's cream ring
const INK := Color(0.1, 0.2, 0.3)

var _touch_index := -1
var _down := 0.0  ## 1 just after a press, fades to 0 (the button squashes a little)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	offset_left = -MARGIN - DIAMETER
	offset_top = -MARGIN - DIAMETER
	offset_right = -MARGIN
	offset_bottom = -MARGIN
	SafeArea.keep_inside(self)  # clear of a notch or rounded corner on the phone
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # touches are read in _input


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		_touch_index = -1
		return
	var touch := event as InputEventScreenTouch
	if touch == null:
		var drag := event as InputEventScreenDrag
		if drag and drag.index == _touch_index:
			get_viewport().set_input_as_handled()  # a finger sliding on the button is not a camera turn
		return
	if touch.pressed and _touch_index == -1 and _hits(touch.position):
		_touch_index = touch.index
		press()
		get_viewport().set_input_as_handled()
	elif not touch.pressed and touch.index == _touch_index:
		_touch_index = -1
		get_viewport().set_input_as_handled()


## The pause panel opened: forget the finger, so the first tap after Ituloy jumps.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		_touch_index = -1


## Presses the button (a tap, or the tests).
func press() -> void:
	_down = 1.0
	queue_redraw()
	pressed.emit()


func _process(delta: float) -> void:
	if _down > 0.0:
		_down = maxf(_down - delta * 6.0, 0.0)
		queue_redraw()


## True when a screen point is on the round button (a little extra room around it).
func _hits(viewport_position: Vector2) -> bool:
	var local := get_global_transform_with_canvas().affine_inverse() * viewport_position
	return local.distance_to(size / 2.0) <= DIAMETER / 2.0 + 12.0


func _draw() -> void:
	var centre := size / 2.0
	var radius := DIAMETER / 2.0 * (1.0 - 0.08 * _down)
	draw_circle(centre + Vector2(0, 10), radius, Color(0, 0, 0, 0.22))
	draw_circle(centre + Vector2(0, 7.0 * (1.0 - _down)), radius, Color(0.08, 0.3, 0.16))  # the lip, as on the start screen
	draw_circle(centre, radius, FILL.lightened(0.15 * _down))
	draw_circle(centre + Vector2(0, -radius * 0.45), radius * 0.5, Color(1, 1, 1, 0.05))  # a soft shine
	draw_arc(centre, radius + 2.0, 0.0, TAU, 64, RIM, 9.0, true)
	# An up arrow over the word.
	var tip := centre + Vector2(0, -radius * 0.62)
	var arrow := PackedVector2Array([
		tip, tip + Vector2(34, 34), tip + Vector2(14, 34), tip + Vector2(14, 62),
		tip + Vector2(-14, 62), tip + Vector2(-14, 34), tip + Vector2(-34, 34)])
	draw_colored_polygon(arrow, Color.WHITE)
	var font := get_theme_default_font()
	var font_size := 36
	var text := Texts.JUMP_BUTTON
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var baseline := centre + Vector2(-width / 2.0, radius * 0.5)
	draw_string_outline(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 8, INK)
	draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)
