class_name ProgressRow
extends Label
## A station's pass progress as pictures a child can read at a glance (REQ-108): one slot
## per right answer needed (8 of the last 10), filled gold as they come, instead of the
## line "Tama sa huling 10: 5/8". Once passed it shows nothing (the HUD lamps and the
## station's message say it is done; no extra "Tapos na" line at the top left).
## A slot that fills pops; the slots are shapes as well as colours.

const SLOT := 26.0
const GAP := 6.0
const EMPTY := Color(1, 1, 1, 0.55)
const FULL := Color(1.0, 0.82, 0.2)
const OUTLINE := Color(0.1, 0.2, 0.3)

var kind := "fish"   ## "fish" (Pampang, Palengke) or "star" (Takbo)
var _filled := 0
var _needed := 0
var _pop := 0.0


func _init() -> void:
	add_theme_font_size_override("font_size", UiKit.TEXT_BODY)
	add_theme_color_override("font_color", Color.WHITE)
	add_theme_color_override("font_outline_color", OUTLINE)
	add_theme_constant_override("outline_size", 6)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Shows `correct` of `needed` slots filled, or the passed text.
func show_count(correct: int, needed: int, passed: bool) -> void:
	if passed:
		text = ""
		_needed = 0
	else:
		text = ""
		var grew := correct > _filled and _needed > 0
		_needed = needed
		if grew:
			var tween := create_tween()
			tween.tween_method(func(v: float) -> void:
				_pop = v
				queue_redraw(), 1.0, 0.0, 0.35)
	_filled = clampi(correct, 0, maxi(needed, 0))
	custom_minimum_size = Vector2(_needed * (SLOT + GAP), SLOT + 8) if _needed > 0 else Vector2.ZERO
	size = custom_minimum_size
	queue_redraw()


## How many slots are filled (for the tests).
func filled() -> int:
	return _filled


func _draw() -> void:
	if _needed > 0:  # a dark pill so the empty slots read on sand and on water
		var back := StyleBoxFlat.new()
		back.bg_color = Color(0.05, 0.15, 0.25, 0.55)
		back.set_corner_radius_all(int(SLOT / 2.0 + 4))
		draw_style_box(back, Rect2(-8, 0, _needed * (SLOT + GAP) + 10, SLOT + 8))
	for i in _needed:
		var centre := Vector2(i * (SLOT + GAP) + SLOT / 2.0, SLOT / 2.0 + 4)
		var on := i < _filled
		var grow := 1.0 + (0.4 * _pop if on and i == _filled - 1 else 0.0)
		if kind == "star" and on:
			HudStats.draw_icon(self, "star", centre, SLOT * 0.42 * grow)
		elif kind == "star":
			_star_outline(centre)
		else:
			_fish(centre, grow, on)


func _fish(centre: Vector2, grow: float, on: bool) -> void:
	var w := SLOT * 0.42 * grow
	var h := SLOT * 0.26 * grow
	var body := PackedVector2Array()
	for k in 16:
		var a := k * TAU / 16
		body.append(centre + Vector2(cos(a) * w * 0.8 - w * 0.1, sin(a) * h))
	var tail := PackedVector2Array([centre + Vector2(w * 0.55, 0), centre + Vector2(w * 1.05, -h), centre + Vector2(w * 1.05, h)])
	var colour := FULL if on else EMPTY
	draw_colored_polygon(body, colour)
	draw_colored_polygon(tail, colour)
	if on:
		var rim := body.duplicate()
		rim.append(body[0])
		draw_polyline(rim, OUTLINE, 1.5, true)
		draw_circle(centre + Vector2(-w * 0.45, -h * 0.15), 2.0, OUTLINE)


func _star_outline(centre: Vector2) -> void:
	var points := PackedVector2Array()
	for i in 11:
		var angle := -PI / 2 + i * PI / 5
		points.append(centre + Vector2(cos(angle), sin(angle)) * (SLOT * 0.5 if i % 2 == 0 else SLOT * 0.21))
	draw_polyline(points, EMPTY, 2.0, true)
