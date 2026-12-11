class_name SafeArea
extends RefCounted
## Keeps the corner buttons (joystick, TALON, pause, the coins box) inside the part of a
## phone screen that is not under a notch, a punch-hole camera or rounded corners
## (DisplayServer.get_display_safe_area). The phone turns both ways in landscape, so the
## notch can be on either side: the same room is kept on the left and the right.
## On a computer there is no notch, so nothing moves.

## For the tests: pretend the phone keeps this much room (left/right, top, bottom, in
## canvas pixels). Vector3.ZERO = use the real screen.
static var test_insets := Vector3.ZERO


## Room to keep clear: x = each side (left and right), y = top, z = bottom, in canvas
## pixels (the 1280 x 720 design canvas, stretched).
static func insets(node: Node) -> Vector3:
	if test_insets != Vector3.ZERO:
		return test_insets
	if not OS.has_feature("mobile") or node.get_viewport() == null:
		return Vector3.ZERO
	var window := Vector2(DisplayServer.window_get_size())
	var safe := Rect2(DisplayServer.get_display_safe_area())
	if window.x <= 0.0 or window.y <= 0.0 or safe.size.x <= 0.0:
		return Vector3.ZERO
	var canvas := node.get_viewport().get_visible_rect().size
	var k := canvas.x / window.x  # screen pixels -> canvas pixels
	var left := maxf(safe.position.x, 0.0)
	var right := maxf(window.x - safe.end.x, 0.0)
	var top := maxf(safe.position.y, 0.0)
	var bottom := maxf(window.y - safe.end.y, 0.0)
	return Vector3(maxf(left, right), top, bottom) * k


## Moves a Control anchored to a corner or edge inward by the safe-area room, from the
## offsets it was given (`base`: left, top, right, bottom). Call again when the screen
## size changes.
static func fit(control: Control, base: Vector4) -> void:
	var room := insets(control)
	var dx := 0.0
	var dy := 0.0
	if control.anchor_left == 0.0 and control.anchor_right == 0.0:
		dx = room.x
	elif control.anchor_left == 1.0 and control.anchor_right == 1.0:
		dx = -room.x
	if control.anchor_top == 0.0 and control.anchor_bottom == 0.0:
		dy = room.y
	elif control.anchor_top == 1.0 and control.anchor_bottom == 1.0:
		dy = -room.z
	control.offset_left = base.x + dx
	control.offset_top = base.y + dy
	control.offset_right = base.z + dx
	control.offset_bottom = base.w + dy


## Fits `control` now (or once it is on the screen) and again whenever the window
## changes size. Call it after the control's anchors and offsets are set.
static func keep_inside(control: Control) -> void:
	var keeper := _Keeper.new()
	keeper.name = "SafeArea"
	keeper.base = Vector4(control.offset_left, control.offset_top, control.offset_right, control.offset_bottom)
	control.add_child(keeper, false, Node.INTERNAL_MODE_BACK)


## Lives under the control, so its link to the window goes when the control goes.
class _Keeper extends Node:
	var base := Vector4.ZERO

	func _ready() -> void:
		refit()
		get_viewport().size_changed.connect(refit)

	func refit() -> void:
		SafeArea.fit(get_parent() as Control, base)
