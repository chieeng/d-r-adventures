class_name Plank
extends Control
## One wooden plank with a word on it (from the old build). Used for the word sign
## over the fish in Pampang; the old build also used it for the bridge and for the
## answer choices on the banig (the work mat).
##
## The in-play help is drawn here:
##   glow_count > 0 : the last letters of the word glow (the deciding sound)
##   right_end BUMP : this word ends in a sound that takes the r form
##   left_end NOTCH : this answer plank fits onto a BUMP
## The game screen sets these depending on the current help level.

## Sent when the learner lets go of a draggable plank.
## was_tap is true when the plank was tapped without really moving.
signal dropped(plank: Control, was_tap: bool)
## Sent when a tappable plank (the "?" plank at a repair station) is tapped.
signal tapped(plank: Control)

enum End { FLAT, BUMP, NOTCH }

const PAD_X := 24.0
const TAP_DISTANCE := 14.0
const TEXT_COLOR := Color("3b2412")
const EDGE_COLOR := Color("3b2412")
const GLOW_COLOR := Color("ffd23f")
const GLOW_TEXT_COLOR := Color("a3200d")
const ROPE := Color("f1e4c0")

var text := ""
var font_size := 44
var left_end: int = End.FLAT
var right_end: int = End.FLAT
var glow_count := 0
var wood_color := Color("c98b4b")
var is_slot := false        # true = the empty place in the bridge
var slot_active := false    # the gap that a tap will fill (long bridge)
var lashed := false         # tied to the bridge with rope
var question_tag := false   # repair station: "is this plank sturdy?"
var draggable := false
var tappable := false
var home := Vector2.ZERO    # where the plank rests on the mat

var _dragging := false
var _press_position := Vector2.ZERO
var _time := 0.0


func _ready() -> void:
	refresh()


## Call after changing properties so the plank is drawn again.
func refresh() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP if (draggable or tappable) else Control.MOUSE_FILTER_IGNORE
	# Only planks that pulse need to redraw every frame.
	set_process(glow_count > 0 or (is_slot and slot_active))
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


## Size a plank needs for a text at a font size.
static func measure(font: Font, p_text: String, p_font_size: int, min_width: float) -> Vector2:
	var text_width := font.get_string_size(p_text, HORIZONTAL_ALIGNMENT_LEFT, -1, p_font_size).x
	return Vector2(maxf(min_width, text_width + PAD_X * 2.0), maxf(84.0, p_font_size * 2.0))


func _outline(w: float, h: float, r: float) -> PackedVector2Array:
	# Outline of the plank, clockwise from the top-left corner.
	var pts := PackedVector2Array()
	pts.append(Vector2(0, 0))
	pts.append(Vector2(w, 0))
	if right_end == End.BUMP:
		for i in 9:
			var a := -PI / 2.0 + PI * i / 8.0
			pts.append(Vector2(w + cos(a) * r, h / 2.0 + sin(a) * r))
	pts.append(Vector2(w, h))
	pts.append(Vector2(0, h))
	if left_end == End.NOTCH:
		for i in 9:
			var a := PI / 2.0 - PI * i / 8.0
			pts.append(Vector2(cos(a) * r, h / 2.0 + sin(a) * r))
	return pts


func _draw() -> void:
	var w := size.x
	var h := size.y
	var r := h * 0.26     # radius of the bump / notch

	if is_slot:
		_draw_slot(w, h)
		return

	var pts := _outline(w, h, r)

	# Soft shadow under the plank.
	var shadow := PackedVector2Array()
	for p in pts:
		shadow.append(p + Vector2(0, 7))
	draw_colored_polygon(shadow, Color(0, 0, 0, 0.22))

	# Wood: lighter at the top, darker at the bottom.
	var top := wood_color.lightened(0.16)
	var bottom := wood_color.darkened(0.14)
	var colors := PackedColorArray()
	for p in pts:
		colors.append(top.lerp(bottom, clampf(p.y / h, 0.0, 1.0)))
	draw_polygon(pts, colors)

	# Grain lines, a knot, and darker end bands.
	var grain := wood_color.darkened(0.2)
	draw_line(Vector2(r + 8, h * 0.2), Vector2(w - 16, h * 0.2), Color(grain, 0.55), 2.0)
	draw_line(Vector2(r + 20, h * 0.82), Vector2(w - 10, h * 0.82), Color(grain, 0.55), 2.0)
	draw_arc(Vector2(w - 26, h * 0.3), 6.0, 0.0, TAU, 12, Color(grain, 0.6), 2.0)
	draw_line(Vector2(6, 4), Vector2(w - 6, 4), Color(1, 1, 1, 0.35), 3.0)

	var outline := pts.duplicate()
	outline.append(pts[0])
	draw_polyline(outline, EDGE_COLOR, 4.0, true)

	if lashed:
		_draw_rope(w * 0.5 - 13.0, h)
	if question_tag:
		_draw_question_tag(w)
	_draw_text(w, h, r)


func _draw_slot(w: float, h: float) -> void:
	# The gap in the bridge: a light box with a dashed border.
	var pulse := 0.5 + 0.5 * sin(_time * 4.0) if slot_active else 0.0
	draw_rect(Rect2(0, 0, w, h), Color(1, 1, 1, 0.22 + 0.2 * pulse), true)
	var dash := Color(1, 1, 1, 0.95)
	draw_dashed_line(Vector2(0, 0), Vector2(w, 0), dash, 4.0, 12.0)
	draw_dashed_line(Vector2(w, 0), Vector2(w, h), dash, 4.0, 12.0)
	draw_dashed_line(Vector2(w, h), Vector2(0, h), dash, 4.0, 12.0)
	draw_dashed_line(Vector2(0, h), Vector2(0, 0), dash, 4.0, 12.0)


## A rope tie that holds the plank to the beam below it.
func _draw_rope(x: float, h: float) -> void:
	var rect := Rect2(x, h * 0.58, 26.0, h * 0.42 + 12.0)
	draw_rect(rect, ROPE, true)
	draw_rect(rect, EDGE_COLOR, false, 3.0)
	for i in 3:
		var y := rect.position.y + 10.0 + i * 14.0
		draw_line(Vector2(rect.position.x + 2, y + 6), Vector2(rect.end.x - 2, y - 4), Color("b9a26a"), 2.5)


## A paper tag with "?" (repair station: the plank to check).
func _draw_question_tag(w: float) -> void:
	var center := Vector2(w - 6.0, 2.0)
	draw_circle(center, 21.0, EDGE_COLOR)
	draw_circle(center, 17.5, Color("fff4d6"))
	var font := get_theme_default_font()
	var s := font.get_string_size("?", HORIZONTAL_ALIGNMENT_LEFT, -1, 28)
	draw_string(font, center + Vector2(-s.x / 2.0, 10.0), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color("c8442f"))


func _draw_text(w: float, h: float, r: float) -> void:
	var font := get_theme_default_font()
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var x := (w - text_size.x) / 2.0
	if left_end == End.NOTCH:
		x += r * 0.4
	var ascent := font.get_ascent(font_size)
	var descent := font.get_descent(font_size)
	var baseline := (h + ascent - descent) / 2.0
	var light := Color(1, 1, 1, 0.3)   # thin light edge: the letters look carved

	var glow := mini(glow_count, text.length())
	if glow <= 0:
		draw_string(font, Vector2(x, baseline + 2.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, light)
		draw_string(font, Vector2(x, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, TEXT_COLOR)
		return

	# Help: the deciding final letters get a pulsing highlight.
	var head := text.substr(0, text.length() - glow)
	var tail := text.substr(text.length() - glow)
	var head_width := font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var tail_width := font.get_string_size(tail, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var pulse := 0.65 + 0.35 * sin(_time * 4.0)
	var box := Rect2(x + head_width - 5.0, baseline - ascent - 2.0, tail_width + 10.0, ascent + descent + 4.0)
	draw_rect(box.grow(5.0 * pulse), Color(GLOW_COLOR, 0.4 * pulse), true)
	draw_rect(box, Color(GLOW_COLOR, 0.95), true)
	draw_rect(box, EDGE_COLOR, false, 2.0)
	draw_string(font, Vector2(x, baseline + 2.0), head, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, light)
	draw_string(font, Vector2(x, baseline), head, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, TEXT_COLOR)
	# Drawn twice, one pixel apart, to look bold.
	draw_string(font, Vector2(x + head_width, baseline), tail, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, GLOW_TEXT_COLOR)
	draw_string(font, Vector2(x + head_width + 1.0, baseline), tail, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, GLOW_TEXT_COLOR)


# Dragging and tapping. Touches arrive as mouse events (Godot's default on mobile).
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if tappable:
			if not event.pressed:
				tapped.emit(self)
			return
		if not draggable:
			return
		if event.pressed:
			_dragging = true
			_press_position = global_position
			z_index = 10
		elif _dragging:
			_dragging = false
			z_index = 0
			var was_tap := global_position.distance_to(_press_position) < TAP_DISTANCE
			dropped.emit(self, was_tap)
	elif event is InputEventMouseMotion and _dragging and draggable:
		global_position += event.relative
