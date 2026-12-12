class_name StartScreen
extends Control
## Start screen (REQ-101, SDD 1.1): buttons for the codes saved on this device, and a
## new-player row (code, grade, Simulan). Signs in through Store and emits
## `started` when a learner is in. The researcher's export button (REQ-502, SDD 7.2)
## sits at the bottom left: it writes the ZIP through AttemptLog and, where the device
## has a system save dialog, lets the researcher copy it to a chosen place.
##
## Look: Isla Bukal in 3D behind everything, the big yellow title with sparkles at the
## left, round home and sound buttons in the top-left corner, and one cream card at the
## right under a wooden "Ituloy ang laro:" plank: the saved players as green tiles, then
## the new-player form (code field, Baitang chips, a big orange Simulan). Every picture
## (icons, plank, palm leaves, birds) is drawn in code, so there are no image files.

signal started

const GRADES := [3, 4, 5, 6]
const DEFAULT_GRADE := 4

var _code: LineEdit
var _grade_value := DEFAULT_GRADE
var _grade_chips: Dictionary = {}  ## grade -> its chip button
var _message: Label
var _exported: Dictionary = {}  ## the last export_all result
var _export_button: Button
var _home_button: Button
var _sound_button: Button
var _title: Label
var _title_y := 88.0
var _card: PanelContainer
var _scroll: ScrollContainer
var _first: Control
var _decor: Control
var _orbit: Node3D   ## turns slowly so the island beside the card is alive
var _time := 0.0

const BACKDROP_PERSON := preload("res://scenes/world/props/person.tscn")
const SEA := preload("res://assets/materials/sea.tres")
const SKIN := Color(0.78, 0.56, 0.41)
const HAIR := Color(0.13, 0.09, 0.07)
## Colours of the mockup: bright game buttons with a darker "lip" under each.
const TITLE_YELLOW := Color(1.0, 0.85, 0.22)
const TITLE_OUTLINE := Color(0.1, 0.24, 0.42)
const CARD_COLOR := Color(1.0, 0.96, 0.86)
const CARD_BORDER := Color(0.62, 0.42, 0.22)
const TILE := Color(0.2, 0.62, 0.28)
const TILE_LIP := Color(0.1, 0.4, 0.17)
const CHIP_OFF := Color(0.98, 0.92, 0.8)
const CHIP_LIP := Color(0.72, 0.56, 0.38)
const GO := Color(0.99, 0.56, 0.12)
const GO_LIP := Color(0.8, 0.34, 0.04)
const CORNER_BLUE := Color(0.13, 0.45, 0.86)
const CORNER_LIP := Color(0.07, 0.27, 0.58)
const FIELD_BORDER := Color(0.82, 0.74, 0.62)
const WOOD := Color(0.8, 0.5, 0.24)
const WOOD_DARK := Color(0.42, 0.22, 0.08)
const LEAF := Color(0.26, 0.62, 0.2)
const LEAF_DARK := Color(0.15, 0.44, 0.13)
const FOCUS := Color(1.0, 0.86, 0.3)
const CORNER_SIZE := Vector2(72, 60)


## Gamepad and keyboard: the first player tile (or the code field) has the focus.
func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_add_backdrop()
	_decor = Control.new()
	_decor.name = "Decor"
	_decor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_decor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_decor.draw.connect(_draw_decor)
	add_child(_decor)
	_add_title()
	_add_card()
	_add_corner_buttons()
	_add_export_button()
	resized.connect(_layout)
	_layout()
	_first.call_deferred("grab_focus")


func _process(delta: float) -> void:
	_time += delta
	if _orbit:
		_orbit.rotation.y = _time * 0.06
	if _title:  # the title bobs gently, like the island on the sea
		_title.position.y = _title_y + sin(_time * 1.4) * 6.0
	_decor.queue_redraw()  # the birds glide
	_message.visible = not _message.text.is_empty()


## Places the card at the right (wider on wide phones, never under a notch) and fits
## the title into the room left of it.
func _layout() -> void:
	var room := SafeArea.insets(self)
	var w := size.x
	var card_w := clampf(w * 0.46, 460.0, 600.0)
	var right := maxf(w * 0.035, 24.0) + room.x
	_card.anchor_left = 1.0
	_card.anchor_right = 1.0
	_card.offset_left = -(right + card_w)
	_card.offset_right = -right
	_card.anchor_top = 0.5
	_card.anchor_bottom = 0.5
	_card.grow_vertical = Control.GROW_DIRECTION_BOTH
	_card.offset_top = 16.0  # a little low: room above for the plank
	_card.offset_bottom = 16.0
	var left := 16.0 + room.x
	var title_room := w - right - card_w - left - 12.0
	var font_size := int(clampf(title_room / 8.4, 48.0, 84.0))
	_title.add_theme_font_size_override("font_size", font_size)
	_title.add_theme_constant_override("outline_size", int(font_size * 0.28))
	_title.position.x = left
	_title.size = Vector2(title_room, 0)
	_title_y = UiKit.TOP_ROW + CORNER_SIZE.y + 18.0 + room.y


# --- the backdrop ---

## Isla Bukal on the sea behind the card, seen from a slowly turning camera, with the
## child waving on the beach. It is only a picture: nothing there can be tapped.
func _add_backdrop() -> void:
	var holder := SubViewportContainer.new()
	holder.stretch = true
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(holder)
	var view := SubViewport.new()
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_2X
	holder.add_child(view)
	var environment: Environment = preload("res://assets/materials/day_environment.tres")  # sky, haze, glow
	var world := WorldEnvironment.new()
	world.environment = environment
	view.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 70, 0)
	sun.light_color = Color(1, 0.95, 0.84)  # bright tropical midday
	sun.light_energy = 1.45
	view.add_child(sun)
	var sea := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(3000, 3000)
	sea.mesh = plane
	sea.material_override = SEA
	sea.position.y = -0.1
	view.add_child(sea)
	view.add_child(IslandLooks.make("din_rin"))
	var child: Node3D = BACKDROP_PERSON.instantiate()
	child.position = Vector3(13.5, 1.0, 3.5)
	child.rotation.y = PI / 2
	view.add_child(child)
	(child as AnimatedModel).play("wave")
	_orbit = Node3D.new()
	view.add_child(_orbit)
	var camera := Camera3D.new()
	camera.fov = 50
	camera.position = Vector3(0, 16, 46)
	camera.rotation_degrees.x = -17
	camera.h_offset = 12.0  # the island sits in the left half, beside the card
	camera.v_offset = -3.5
	_orbit.add_child(camera)
	camera.current = true


## Seagulls over the sea and palm leaves in the bottom corners (drawn over the 3D view).
func _draw_decor() -> void:
	var w := _decor.size.x
	var h := _decor.size.y
	var card_left := _card.position.x if _card else w * 0.5
	for gull: Vector3 in [Vector3(0.42, 46, 1.0), Vector3(0.52, 30, 0.7), Vector3(0.6, 58, 0.85)]:
		var at := Vector2(card_left * gull.x + sin(_time * 0.5 + gull.y) * 10.0, gull.y + sin(_time * 1.1 + gull.x * 9.0) * 3.0)
		_draw_gull(_decor, at, 14.0 * gull.z, sin(_time * 3.0 + gull.y) * 0.25)
	# Bottom left, behind the export button.
	_draw_frond(_decor, Vector2(-30, h + 30), -0.55, 230.0, 0.25)
	_draw_frond(_decor, Vector2(-30, h + 30), -1.05, 190.0, -0.2)
	_draw_frond(_decor, Vector2(-30, h + 30), -0.15, 200.0, 0.3)
	# Bottom right, peeking out under the card.
	_draw_frond(_decor, Vector2(w + 30, h + 30), PI + 0.5, 220.0, -0.25)
	_draw_frond(_decor, Vector2(w + 30, h + 30), PI + 1.05, 180.0, 0.2)


static func _draw_gull(canvas: CanvasItem, at: Vector2, span: float, flap: float) -> void:
	var lift := span * (0.45 + flap)
	var left := PackedVector2Array([at + Vector2(-span, -lift * 0.3), at + Vector2(-span * 0.5, -lift), at])
	var right := PackedVector2Array([at, at + Vector2(span * 0.5, -lift), at + Vector2(span, -lift * 0.3)])
	canvas.draw_polyline(left, Color.WHITE, 3.5, true)
	canvas.draw_polyline(right, Color.WHITE, 3.5, true)


## One palm leaf: a curved stem from `base` at `angle` with leaflets on both sides.
static func _draw_frond(canvas: CanvasItem, base: Vector2, angle: float, length: float, bend: float) -> void:
	var dir := Vector2.from_angle(angle)
	var side := dir.orthogonal()
	var steps := 14
	var spine := PackedVector2Array()
	for i in steps + 1:
		var t := float(i) / steps
		spine.append(base + dir * length * t + side * bend * length * t * t)
	for i in range(2, steps):
		var t := float(i) / steps
		var p := spine[i]
		var along := (spine[i + 1] - spine[i - 1]).normalized()
		var across := along.orthogonal()
		var reach := length * 0.32 * sin(PI * t) + 8.0
		for s: float in [-1.0, 1.0]:
			var tip := p + across * s * reach + along * reach * 0.55
			var leaf := PackedVector2Array([p - along * 6.0, tip, p + along * 10.0])
			canvas.draw_colored_polygon(leaf, LEAF if s > 0 else LEAF_DARK)
	canvas.draw_polyline(spine, LEAF_DARK, 4.0, true)


# --- the title ---

## The game's name, big and yellow with a dark outline, and sparkle marks at its corner.
func _add_title() -> void:
	var title := UiKit.label(Texts.START_TITLE, 80, TITLE_YELLOW)
	title.name = "Title"
	title.add_theme_color_override("font_outline_color", TITLE_OUTLINE)
	title.add_theme_constant_override("outline_size", 22)
	title.add_theme_color_override("font_shadow_color", Color(0.04, 0.12, 0.24, 0.5))
	title.add_theme_constant_override("shadow_offset_y", 7)
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title)
	_title = title
	var sparkles := Control.new()
	sparkles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sparkles.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sparkles.draw.connect(func() -> void:
		var font_size := title.get_theme_font_size("font_size")
		var text_w := title.get_theme_font("font").get_string_size(title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var corner := Vector2(title.size.x / 2.0 + text_w / 2.0 + font_size * 0.02, font_size * 0.38)
		_draw_sparkles(sparkles, corner, font_size * 0.5))
	title.add_child(sparkles)
	title.resized.connect(sparkles.queue_redraw)


## Three short yellow strokes fanning up and to the right from `at`.
static func _draw_sparkles(canvas: CanvasItem, at: Vector2, length: float) -> void:
	for angle: float in [-1.35, -0.85, -0.3]:
		var dir := Vector2.from_angle(angle)
		var from := at + dir * length * 0.35
		var to := at + dir * length * (1.0 if angle != -0.85 else 1.2)
		canvas.draw_line(from, to, TITLE_OUTLINE, 11.0, true)
		canvas.draw_line(from, to, TITLE_YELLOW, 6.0, true)


# --- the corner buttons ---

## Home (clears the form, back to the top) and sound on/off, round and blue.
func _add_corner_buttons() -> void:
	_home_button = _corner_button("HomeButton", "home", 16.0)
	_home_button.tooltip_text = "Simula"
	_home_button.pressed.connect(_go_home)
	_sound_button = _corner_button("SoundButton", "sound", 16.0 + CORNER_SIZE.x + 14.0)
	_sound_button.tooltip_text = "Tunog"
	_sound_button.pressed.connect(_toggle_sound)


func _corner_button(node_name: String, icon: String, x: float) -> Button:
	var b := Button.new()
	b.name = node_name
	b.custom_minimum_size = CORNER_SIZE
	for state in ["normal", "hover", "pressed", "focus"]:
		var style := _game_style(CORNER_BLUE, CORNER_LIP, 18, state)
		if state != "focus":
			style.border_color = Color.WHITE
			style.border_width_left = 3
			style.border_width_right = 3
			style.border_width_top = 3
		b.add_theme_stylebox_override(state, style)
	b.offset_left = x
	b.offset_top = UiKit.TOP_ROW
	b.offset_right = x + CORNER_SIZE.x
	b.offset_bottom = UiKit.TOP_ROW + CORNER_SIZE.y
	b.pressed.connect(func() -> void: Sfx.play(b, "tap"))
	var art := Control.new()
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.draw.connect(func() -> void:
		var c := Vector2(art.size.x / 2.0, art.size.y / 2.0 - 2.0)
		if icon == "home":
			_draw_home_icon(art, c, 17.0)
		else:
			_draw_sound_icon(art, c, 17.0, Sfx.is_muted()))
	b.add_child(art)
	add_child(b)
	SafeArea.keep_inside(b)
	return b


static func _draw_home_icon(canvas: CanvasItem, c: Vector2, r: float) -> void:
	canvas.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 1.15, -r * 0.05), c + Vector2(0, -r * 1.05),
			c + Vector2(r * 1.15, -r * 0.05)]), Color.WHITE)
	canvas.draw_rect(Rect2(c + Vector2(-r * 0.75, -r * 0.1), Vector2(r * 1.5, r * 1.05)), Color.WHITE)
	canvas.draw_rect(Rect2(c + Vector2(-r * 0.22, r * 0.35), Vector2(r * 0.44, r * 0.6)), CORNER_BLUE)


static func _draw_sound_icon(canvas: CanvasItem, c: Vector2, r: float, muted: bool) -> void:
	var o := c + Vector2(-r * 0.45, 0)
	canvas.draw_rect(Rect2(o + Vector2(-r * 0.55, -r * 0.35), Vector2(r * 0.5, r * 0.7)), Color.WHITE)
	canvas.draw_colored_polygon(PackedVector2Array([o + Vector2(-r * 0.1, -r * 0.35), o + Vector2(r * 0.45, -r * 0.85),
			o + Vector2(r * 0.45, r * 0.85), o + Vector2(-r * 0.1, r * 0.35)]), Color.WHITE)
	if muted:
		var x := c + Vector2(r * 0.6, 0)
		canvas.draw_line(x + Vector2(-r * 0.35, -r * 0.35), x + Vector2(r * 0.35, r * 0.35), Color.WHITE, 4.0, true)
		canvas.draw_line(x + Vector2(-r * 0.35, r * 0.35), x + Vector2(r * 0.35, -r * 0.35), Color.WHITE, 4.0, true)
	else:
		canvas.draw_arc(o + Vector2(r * 0.45, 0), r * 0.45, -0.9, 0.9, 10, Color.WHITE, 3.5, true)
		canvas.draw_arc(o + Vector2(r * 0.45, 0), r * 0.85, -0.9, 0.9, 12, Color.WHITE, 3.5, true)


## Home: the code field empty, the grade back to 4, the list at the top, the focus on
## the first button. (The start screen is the game's first screen; there is no menu above it.)
func _go_home() -> void:
	_code.text = ""
	_message.text = ""
	_pick_grade(DEFAULT_GRADE)
	if _scroll:
		_scroll.scroll_vertical = 0
	_first.grab_focus()


## Sound on/off for the whole game, remembered on this device (the pause panel's Tunog).
func _toggle_sound() -> void:
	Sfx.set_muted(not Sfx.is_muted())
	_sound_button.get_child(0).queue_redraw()


# --- the card ---

func _add_card() -> void:
	_card = PanelContainer.new()
	_card.name = "Card"
	var style := StyleBoxFlat.new()
	style.bg_color = CARD_COLOR
	style.border_color = CARD_BORDER
	style.set_border_width_all(5)
	style.border_width_bottom = 9
	style.set_corner_radius_all(26)
	style.shadow_color = Color(0, 0.1, 0.2, 0.3)
	style.shadow_size = 10
	style.shadow_offset = Vector2(0, 6)
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.content_margin_top = 34
	style.content_margin_bottom = 20
	_card.add_theme_stylebox_override("panel", style)
	add_child(_card)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 14)
	_card.add_child(rows)

	var codes: Array[String] = Store.saved_codes()
	rows.add_child(_header(Texts.START_SAVED if not codes.is_empty() else Texts.START_NEW))
	if not codes.is_empty():
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 14)
		grid.add_theme_constant_override("v_separation", 12)
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for code in codes:
			var player := _player_button(code)
			grid.add_child(player)
			if _first == null:
				_first = player
		if codes.size() > 4:  # many players on one tablet: the list scrolls
			_scroll = ScrollContainer.new()
			_scroll.custom_minimum_size.y = 176
			_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			_scroll.add_child(grid)
			rows.add_child(_scroll)
		else:
			rows.add_child(grid)
		var line := ColorRect.new()
		line.color = Color(CARD_BORDER, 0.3)
		line.custom_minimum_size.y = 3
		rows.add_child(line)
		rows.add_child(_icon_row("backpack", Texts.START_NEW, UiKit.TEXT_HINT))

	_code = LineEdit.new()
	_code.name = "Code"
	_code.placeholder_text = Texts.START_CODE
	_code.max_length = Profile.CODE_MAX
	_code.custom_minimum_size = Vector2(0, 64)
	_code.add_theme_font_size_override("font_size", UiKit.TEXT_HINT)
	_code.add_theme_color_override("font_color", UiKit.TEXT_COLOR)
	_code.add_theme_color_override("font_placeholder_color", Color(UiKit.TEXT_COLOR, 0.42))
	_code.add_theme_color_override("caret_color", UiKit.TITLE_COLOR)
	for state in ["normal", "focus", "read_only"]:
		var field := StyleBoxFlat.new()
		field.bg_color = Color.WHITE
		field.border_color = UiKit.GO_COLOR if state == "focus" else FIELD_BORDER
		field.set_border_width_all(4 if state == "focus" else 3)
		field.set_corner_radius_all(16)
		field.content_margin_left = 62  # room for the person icon
		field.content_margin_right = 16
		_code.add_theme_stylebox_override(state, field)
	var person := Control.new()
	person.mouse_filter = Control.MOUSE_FILTER_IGNORE
	person.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	person.draw.connect(func() -> void: _draw_person(person, Vector2(32, person.size.y / 2.0), 15.0, Color(0.6, 0.66, 0.75)))
	_code.add_child(person)
	_code.text_submitted.connect(func(_t: String) -> void: _on_go())
	_code.text_changed.connect(_on_code_typed)
	rows.add_child(_code)
	if _first == null:
		_first = _code

	var grade_row := _icon_row("people", Texts.START_GRADE, UiKit.TEXT_HINT)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grade_row.add_child(spacer)
	for g in GRADES:
		var chip := _chip(str(g))
		chip.pressed.connect(_pick_grade.bind(g))
		grade_row.add_child(chip)
		_grade_chips[g] = chip
	rows.add_child(grade_row)
	_pick_grade(DEFAULT_GRADE)

	rows.add_child(_go_button())
	_message = UiKit.label("", UiKit.TEXT_SMALL, Color(0.7, 0.25, 0.15), true)
	_message.visible = false
	rows.add_child(_message)


## The wooden plank with a star across the card's top edge (drawn above its own box).
func _header(text: String) -> Control:
	var header := Control.new()
	header.name = "Header"
	header.custom_minimum_size.y = 8
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.draw.connect(func() -> void:
		var font := header.get_theme_default_font()
		var font_size := UiKit.TEXT_HINT
		var text_w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var plank := Rect2(Vector2(36, -66), Vector2(text_w + 104, 62))
		# Palm leaves behind the plank's left end.
		_draw_frond(header, plank.position + Vector2(16, 40), -2.3, 90.0, 0.2)
		_draw_frond(header, plank.position + Vector2(16, 40), -1.55, 80.0, -0.2)
		_draw_frond(header, plank.position + Vector2(16, 40), -2.9, 70.0, 0.25)
		var wood := StyleBoxFlat.new()
		wood.bg_color = WOOD
		wood.border_color = WOOD_DARK
		wood.set_border_width_all(4)
		wood.border_width_bottom = 7
		wood.set_corner_radius_all(12)
		wood.shadow_color = Color(0, 0, 0, 0.2)
		wood.shadow_size = 4
		wood.shadow_offset = Vector2(0, 3)
		header.draw_style_box(wood, plank)
		var inner := plank.grow(-8)
		header.draw_line(inner.position + Vector2(10, 1), Vector2(inner.end.x - 10, inner.position.y + 1), Color(1, 0.8, 0.55, 0.55), 3.0)
		for x: float in [plank.position.x + 12.0, plank.end.x - 12.0]:
			header.draw_circle(Vector2(x, plank.position.y + 30), 3.5, WOOD_DARK)
		HudStats.draw_icon(header, "star", plank.position + Vector2(44, 29), 15.0)
		var baseline := plank.position + Vector2(72, 29 + font_size * 0.36)
		header.draw_string_outline(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 8, WOOD_DARK)
		header.draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(1, 0.97, 0.88)))
	return header


## A small picture and a brown word, for "Bagong manlalaro" and "Baitang".
func _icon_row(icon: String, text: String, font_size: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var art := Control.new()
	art.custom_minimum_size = Vector2(42, 42)
	art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.draw.connect(func() -> void:
		var c := art.size / 2.0
		if icon == "backpack":
			_draw_backpack(art, c, 18.0)
		else:
			_draw_person(art, c + Vector2(7, 2), 12.0, Color(0.48, 0.58, 0.72))
			_draw_person(art, c + Vector2(-7, 4), 12.0, Color(0.85, 0.55, 0.3)))
	row.add_child(art)
	var word := UiKit.label(text, font_size, UiKit.TITLE_COLOR)
	word.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(word)
	return row


static func _draw_backpack(canvas: CanvasItem, c: Vector2, r: float) -> void:
	canvas.draw_arc(c + Vector2(0, -r * 0.7), r * 0.38, PI, TAU, 10, Color(0.55, 0.3, 0.1), 4.0, true)
	var body := StyleBoxFlat.new()
	body.bg_color = Color(0.95, 0.55, 0.18)
	body.border_color = Color(0.55, 0.3, 0.1)
	body.set_border_width_all(2)
	body.set_corner_radius_all(int(r * 0.45))
	canvas.draw_style_box(body, Rect2(c + Vector2(-r * 0.85, -r * 0.75), Vector2(r * 1.7, r * 1.75)))
	var flap := body.duplicate() as StyleBoxFlat
	flap.bg_color = Color(0.85, 0.42, 0.12)
	canvas.draw_style_box(flap, Rect2(c + Vector2(-r * 0.85, -r * 0.75), Vector2(r * 1.7, r * 0.75)))
	var pocket := body.duplicate() as StyleBoxFlat
	pocket.bg_color = Color(1.0, 0.68, 0.3)
	pocket.set_corner_radius_all(int(r * 0.2))
	canvas.draw_style_box(pocket, Rect2(c + Vector2(-r * 0.5, r * 0.25), Vector2(r, r * 0.55)))


static func _draw_person(canvas: CanvasItem, c: Vector2, r: float, color: Color) -> void:
	canvas.draw_circle(c + Vector2(0, -r * 0.45), r * 0.48, color)
	var shoulders := PackedVector2Array()
	for i in 13:
		var a := PI + PI * i / 12.0
		shoulders.append(c + Vector2(0, r * 1.0) + Vector2(cos(a) * r * 0.9, sin(a) * r * 0.75))
	canvas.draw_colored_polygon(shoulders, color)


## A game-button box: rounded, with a darker lip under it that flattens when pressed.
static func _game_style(color: Color, lip: Color, radius: int, state: String) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color.lightened(0.08) if state == "hover" else color
	style.border_color = lip
	style.set_border_width_all(2)
	style.border_width_bottom = 3 if state.contains("pressed") else 7
	style.set_corner_radius_all(radius)
	style.content_margin_top = 4.0 if state.contains("pressed") else 0.0
	style.anti_aliasing = true
	if state == "focus":
		style.draw_center = false
		style.border_color = FOCUS
		style.set_border_width_all(5)
	return style


## A saved player: a round face in the shirt colour, the code, and the bituin so far.
func _player_button(code: String) -> Button:
	var profile: Dictionary = Store.profiles.get(code, {})
	var shirt: Color = IslaKo.SHIRTS[clampi(int(profile.get("shirt", 0)), 0, IslaKo.SHIRTS.size() - 1)].color
	var b := Button.new()
	b.name = "Player_" + code
	b.tooltip_text = code
	b.custom_minimum_size = Vector2(0, 78)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for state in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(state, _game_style(TILE, TILE_LIP, 16, state))
	b.pressed.connect(func() -> void: Sfx.play(b, "tap"))
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 8
	row.offset_right = -12
	row.offset_bottom = -6  # above the lip
	row.add_theme_constant_override("separation", 8)
	b.add_child(row)
	var face := Control.new()
	face.custom_minimum_size = Vector2(60, 60)
	face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.draw.connect(func() -> void:
		var c := face.size / 2.0
		face.draw_circle(c, 29, Color(0.08, 0.32, 0.14))
		face.draw_circle(c, 27, Color(1, 0.98, 0.93))
		face.draw_circle(c + Vector2(0, 17), 17, shirt)          # the shirt
		face.draw_circle(c + Vector2(0, -4), 12.5, SKIN)          # the face
		face.draw_arc(c + Vector2(0, -6), 12.5, PI, TAU, 12, HAIR, 7.0))  # the hair
	row.add_child(face)
	var name_label := UiKit.label(code, UiKit.TEXT_BODY, Color.WHITE)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.add_theme_color_override("font_outline_color", Color(0, 0.2, 0.05, 0.5))
	name_label.add_theme_constant_override("outline_size", 5)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(name_label)
	var star := Control.new()
	star.custom_minimum_size = Vector2(26, 26)
	star.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	star.mouse_filter = Control.MOUSE_FILTER_IGNORE
	star.draw.connect(func() -> void: HudStats.draw_icon(star, "star", star.size / 2.0, 10.5))
	row.add_child(star)
	var count := UiKit.label(str(int(profile.get("bituin", 0))), UiKit.TEXT_SMALL, Color.WHITE)
	count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	count.add_theme_color_override("font_outline_color", Color(0, 0.2, 0.05, 0.5))
	count.add_theme_constant_override("outline_size", 5)
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(count)
	b.pressed.connect(_sign_in.bind(code, int(profile.get("grade", DEFAULT_GRADE))))
	return b


## A grade chip: a big round tap target, green with white text when chosen.
func _chip(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(62, 62)
	b.add_theme_font_size_override("font_size", UiKit.TEXT_HINT)
	b.add_theme_color_override("font_color", UiKit.TEXT_COLOR)
	b.add_theme_color_override("font_hover_color", UiKit.TEXT_COLOR)
	b.add_theme_color_override("font_focus_color", UiKit.TEXT_COLOR)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var on: bool = String(state).contains("pressed")
		var style := _game_style(TILE if on else CHIP_OFF, TILE_LIP if on else CHIP_LIP, 31, state)
		style.content_margin_top = 0
		if state != "focus":
			style.border_width_bottom = 6  # stays round when chosen
		if on:
			style.border_color = FOCUS
			style.set_border_width_all(3)
			style.border_width_bottom = 6
		b.add_theme_stylebox_override(state, style)
	b.pressed.connect(func() -> void: Sfx.play(b, "tap"))
	return b


## Lights the chosen grade's chip (the chips are shapes and numbers, not colour alone).
func _pick_grade(grade: int) -> void:
	_grade_value = grade
	for g: int in _grade_chips:
		(_grade_chips[g] as Button).set_pressed_no_signal(g == grade)


## Simulan: big, orange, a play triangle before the word and sparkles at its corner.
func _go_button() -> Button:
	var go := Button.new()
	go.name = "Simulan"
	go.text = Texts.START_GO
	go.custom_minimum_size.y = 84
	go.add_theme_font_size_override("font_size", 40)
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		go.add_theme_color_override(key, Color.WHITE)
	go.add_theme_color_override("font_outline_color", Color(0.6, 0.25, 0.0, 0.6))
	go.add_theme_constant_override("outline_size", 8)
	for state in ["normal", "hover", "pressed", "focus"]:
		var style := _game_style(GO, GO_LIP, 24, state)
		if state != "focus":
			style.border_width_bottom += 2
		style.content_margin_left = 64  # room for the play triangle
		style.content_margin_right = 12
		go.add_theme_stylebox_override(state, style)
	go.pressed.connect(func() -> void: Sfx.play(go, "tap"))
	go.pressed.connect(_on_go)
	var art := Control.new()
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.draw.connect(func() -> void:
		var shine := StyleBoxFlat.new()
		shine.bg_color = Color(1, 1, 1, 0.18)
		shine.set_corner_radius_all(18)
		art.draw_style_box(shine, Rect2(Vector2(8, 5), Vector2(art.size.x - 16, art.size.y * 0.36)))
		var font := go.get_theme_font("font")
		var text_w := font.get_string_size(go.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x
		var x := (art.size.x + 64 - 12) / 2.0 - text_w / 2.0 - 40.0
		var c := Vector2(x, art.size.y / 2.0 - 3)
		var tri := PackedVector2Array([c + Vector2(-12, -18), c + Vector2(20, 0), c + Vector2(-12, 18)])
		art.draw_colored_polygon(tri, Color.WHITE)
		var rim := tri.duplicate()
		rim.append(tri[0])
		art.draw_polyline(rim, Color.WHITE, 5.0, true)
		_draw_sparkles(art, Vector2(art.size.x + 6, 2), 30.0))
	go.add_child(art)
	return go


# --- export ---

## For the researcher, not the learner: a quiet blue pill in the bottom-left corner,
## away from the card, with a download arrow.
func _add_export_button() -> void:
	var export_button := Button.new()
	export_button.name = "ExportButton"
	export_button.text = Texts.EXPORT_BUTTON
	export_button.add_theme_font_size_override("font_size", UiKit.TEXT_SMALL)
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		export_button.add_theme_color_override(key, Color.WHITE)
	export_button.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.6))
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.08, 0.27, 0.5, 0.82 if state != "hover" else 0.92)
		if state == "disabled":
			style.bg_color = Color(UiKit.LOCKED_COLOR, 0.85)
		style.border_color = Color(1, 1, 1, 0.75) if state != "focus" else FOCUS
		style.set_border_width_all(2 if state != "focus" else 4)
		style.set_corner_radius_all(28)
		style.content_margin_left = 56  # room for the arrow
		style.content_margin_right = 22
		export_button.add_theme_stylebox_override(state, style)
	export_button.custom_minimum_size.y = 52
	var art := Control.new()
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.draw.connect(func() -> void:
		var c := Vector2(30, art.size.y / 2.0)
		art.draw_line(c + Vector2(0, -12), c + Vector2(0, 4), Color.WHITE, 4.0)
		art.draw_colored_polygon(PackedVector2Array([c + Vector2(-8, -1), c + Vector2(8, -1), c + Vector2(0, 8)]), Color.WHITE)
		art.draw_polyline(PackedVector2Array([c + Vector2(-12, 4), c + Vector2(-12, 12), c + Vector2(12, 12), c + Vector2(12, 4)]),
				Color.WHITE, 3.5))
	export_button.add_child(art)
	export_button.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	export_button.grow_vertical = Control.GROW_DIRECTION_BEGIN
	export_button.offset_left = 16
	export_button.offset_bottom = -16
	export_button.offset_top = -16
	export_button.pressed.connect(func() -> void: Sfx.play(export_button, "tap"))
	export_button.pressed.connect(_export)
	add_child(export_button)
	SafeArea.keep_inside(export_button)
	_export_button = export_button


## Writes the export ZIP, then offers the system save dialog where there is one.
## The button stays disabled until the dialog closes, so repeated taps make one ZIP.
func _export() -> void:
	if _export_button.disabled:
		return
	_export_button.disabled = true
	var result: Dictionary = AttemptLog.export_all(Store.profiles)
	if not result.ok:
		_message.text = Texts.EXPORT_FAIL
		_export_button.disabled = false
		return
	_exported = result
	_show_export_place(ProjectSettings.globalize_path(result.zip))
	if not DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		_export_button.disabled = false
		return
	# Start in Documents, never in the game's own folder (pupil data must not land in the repo).
	var start_dir := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	var error := DisplayServer.file_dialog_show(Texts.EXPORT_BUTTON, start_dir, result.name, false,
		DisplayServer.FILE_DIALOG_MODE_SAVE_FILE, PackedStringArray(["*.zip"]), _on_export_place_chosen)
	if error != OK:
		_export_button.disabled = false


## Save dialog closed. Copies the ZIP there; cancelling keeps it in user://exports.
func _on_export_place_chosen(confirmed: bool, paths: PackedStringArray, _filter: int) -> void:
	_export_button.disabled = false
	if not confirmed or paths.is_empty():
		return
	var target := paths[0]
	if not target.to_lower().ends_with(".zip"):
		target += ".zip"
	if AttemptLog.copy_file(_exported.zip, target):
		_show_export_place(target)
	else:
		_message.text = Texts.EXPORT_FAIL


func _show_export_place(place: String) -> void:
	_message.text = (Texts.EXPORT_DONE % int(_exported.attempts)) + "\n" + (Texts.EXPORT_WHERE % place)


## The field always shows the code exactly as it will be saved (upper case, no spaces,
## Ñ as N), so a child never signs in as someone else without seeing it; the "too
## short" line goes away as soon as they type again.
func _on_code_typed(typed: String) -> void:
	var clean := Profile.clean_code(typed)
	if clean != typed:
		_code.text = clean
		_code.caret_column = clean.length()
	if _message.text == Texts.CODE_TOO_SHORT:
		_message.text = ""


func _on_go() -> void:
	_sign_in(_code.text, _grade_value)


func _sign_in(code: String, grade: int) -> void:
	var signed: Dictionary = Store.sign_in(code, grade)
	if not signed.ok:
		_message.text = signed.error
		return
	started.emit()
