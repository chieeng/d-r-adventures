class_name UiKit
extends RefCounted
## Small helpers that build the panels, labels and buttons of the code-built screens
## (start screen, Isla Ko, island hub, practice screen) in the same style as the HUD's
## talk panel: cream panel, brown border, green first answer, grey second answer.

const PANEL_COLOR := Color(0.99, 0.96, 0.88, 0.96)
const BORDER_COLOR := Color(0.55, 0.38, 0.2, 1)
const TEXT_COLOR := Color(0.15, 0.13, 0.1, 1)
const TITLE_COLOR := Color(0.55, 0.3, 0.12, 1)
const GO_COLOR := Color(0.2, 0.55, 0.35, 1)
const BACK_COLOR := Color(0.2, 0.42, 0.72, 1)  ## Balik, Mamaya na: the blue of the round top buttons
const LOCKED_COLOR := Color(0.72, 0.7, 0.66, 1)
## The start screen's look, shared by every screen: wooden planks, round blue top
## buttons, the yellow focus ring.
const WOOD_COLOR := Color(0.8, 0.5, 0.24, 1)
const WOOD_DARK := Color(0.42, 0.22, 0.08, 1)
const ROUND_COLOR := Color(0.13, 0.45, 0.86, 1)
const FOCUS_COLOR := Color(1.0, 0.86, 0.3, 1)
## One text scale for every screen (start, Isla Ko, the hubs, the stations, the pause
## panel), all in the project font (Andika, made for children learning to read: its
## "d" and "b" never mirror each other). Nothing a child reads is smaller than TEXT_SMALL.
const TEXT_SMALL := 22   ## names under icons, the journal, small notes
const TEXT_BODY := 26    ## talk lines, feedback, buttons
const TEXT_HINT := 28    ## the hint line over the 3D world
const TEXT_BIG := 32     ## big buttons (pause panel, Simulan), numbers
const TEXT_TITLE := 36   ## panel and station titles
const FONT_SIZE := TEXT_BODY
## The top row of every game screen: Balik and the title at the left, the coins box and
## the round pause button at the right all start this far down, so their tops line up.
const TOP_ROW := 12.0


static func panel() -> PanelContainer:
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", card_style())
	return box


## The start screen's card: cream, a brown rim that is thicker at the bottom, a soft
## shadow. The content margins are fixed, so the rim never changes a panel's size.
static func card_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_COLOR
	style.border_color = BORDER_COLOR
	style.set_border_width_all(4)
	style.border_width_bottom = 8
	style.set_corner_radius_all(22)
	style.shadow_color = Color(0, 0.1, 0.2, 0.25)
	style.shadow_size = 8
	style.shadow_offset = Vector2(0, 4)
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.content_margin_top = 18
	style.content_margin_bottom = 18
	return style


## A centred panel filling `ratio` of the screen, with a VBox inside; returns the VBox.
static func centred_panel(parent: Control, ratio := Vector2(0.8, 0.85)) -> VBoxContainer:
	var left := (1.0 - ratio.x) / 2.0
	var top := (1.0 - ratio.y) / 2.0
	return panel_at(parent, Rect2(left, top, ratio.x, ratio.y))


## A panel over `area` (fractions of the screen: x, y, width, height); returns its VBox.
## Game screens use the left part so the HUD box at the top right stays visible.
static func panel_at(parent: Control, area: Rect2) -> VBoxContainer:
	var box := panel()
	box.anchor_left = area.position.x
	box.anchor_top = area.position.y
	box.anchor_right = area.end.x
	box.anchor_bottom = area.end.y
	parent.add_child(box)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 12)
	box.add_child(rows)
	return rows


## `wrap` only for labels that fill a VBox row; a wrapped label in an HBox or grid
## shrinks to one letter wide.
static func label(text: String, size := FONT_SIZE, color := TEXT_COLOR, wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 200
	return l


static func title(text: String) -> Label:
	return label(text, TEXT_TITLE, TITLE_COLOR)


static func button(text: String, color := GO_COLOR, min_width := 220.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_width, 64)
	b.add_theme_font_size_override("font_size", FONT_SIZE)
	style_button(b, color)
	b.pressed.connect(func() -> void: Sfx.play(b, "tap"))
	return b


## The start screen's game-button look on any Button: rounded, bright, a darker "lip"
## under it that flattens when pressed, white words, a yellow ring when focused.
static func style_button(b: Button, color: Color, radius := 18) -> void:
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(state, game_style(LOCKED_COLOR if state == "disabled" else color, state, radius))
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(key, Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.75))
	b.add_theme_color_override("font_outline_color", Color(color.darkened(0.55), 0.55))
	b.add_theme_constant_override("outline_size", 5)


## One state of the game-button box (see style_button).
static func game_style(color: Color, state := "normal", radius := 18) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	var pressed := state.contains("pressed")
	style.bg_color = color.lightened(0.1) if state == "hover" else color
	style.border_color = color.darkened(0.4)
	style.set_border_width_all(2)
	style.border_width_bottom = 2 if pressed else 6
	style.set_corner_radius_all(radius)
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 6 if pressed else 2  # the word sinks with the button
	style.content_margin_bottom = 2 if pressed else 6
	if state == "focus":
		style.draw_center = false
		style.border_color = FOCUS_COLOR
		style.set_border_width_all(4)
	return style


## A title on a wooden plank, like "Ituloy ang laro:" on the start screen.
static func plank_title(text: String, size := TEXT_TITLE) -> PanelContainer:
	var plank := PanelContainer.new()
	plank.name = "Plank"
	plank.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plank.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var wood := StyleBoxFlat.new()
	wood.bg_color = WOOD_COLOR
	wood.border_color = WOOD_DARK
	wood.set_border_width_all(3)
	wood.border_width_bottom = 6
	wood.set_corner_radius_all(12)
	wood.shadow_color = Color(0, 0, 0, 0.2)
	wood.shadow_size = 4
	wood.shadow_offset = Vector2(0, 3)
	wood.content_margin_left = 18
	wood.content_margin_right = 18
	wood.content_margin_top = 0
	wood.content_margin_bottom = 4
	plank.add_theme_stylebox_override("panel", wood)
	var words := label(text, size, Color(1, 0.97, 0.88))
	words.name = "Words"
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	words.add_theme_color_override("font_outline_color", WOOD_DARK)
	words.add_theme_constant_override("outline_size", 8)
	plank.add_child(words)
	return plank


## A full-screen Control on its own CanvasLayer, so it draws over the 3D world.
static func overlay(owner: Node, layer := 10) -> Control:
	var canvas := CanvasLayer.new()
	canvas.layer = layer
	owner.add_child(canvas)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(root)
	return root


# --- the start screen's pictures, for every screen (all drawn in code, no images) ---

const LEAF := Color(0.26, 0.62, 0.2)
const LEAF_DARK := Color(0.15, 0.44, 0.13)
const SPARKLE := Color(1.0, 0.85, 0.22)
const SPARKLE_RIM := Color(0.1, 0.24, 0.42)
const CORNER_SIZE := Vector2(72, 60)


## A wooden title plank that sits across the top edge of the card it is the first row
## of (drawn above its own small box), with sparkle marks at its right end.
static func header_plank(text: String, size := TEXT_TITLE) -> Control:
	var header := Control.new()
	header.name = "HeaderPlank"
	header.custom_minimum_size.y = 18
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.set_meta("text", text)
	header.draw.connect(func() -> void:
		var font := header.get_theme_default_font()
		var words: String = header.get_meta("text")
		var text_w := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var plank := Rect2(Vector2((header.size.x - text_w - 64.0) / 2.0, -50), Vector2(text_w + 64.0, 64))
		var wood := StyleBoxFlat.new()
		wood.bg_color = Color(0.93, 0.52, 0.16)
		wood.border_color = WOOD_DARK
		wood.set_border_width_all(4)
		wood.border_width_bottom = 8
		wood.set_corner_radius_all(14)
		wood.shadow_color = Color(0, 0, 0, 0.2)
		wood.shadow_size = 4
		wood.shadow_offset = Vector2(0, 3)
		header.draw_style_box(wood, plank)
		header.draw_line(plank.position + Vector2(16, 8), Vector2(plank.end.x - 16, plank.position.y + 8), Color(1, 0.85, 0.6, 0.6), 3.0)
		var baseline := Vector2(plank.position.x + 32, plank.position.y + 30 + size * 0.36)
		header.draw_string_outline(font, baseline, words, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 8, WOOD_DARK)
		header.draw_string(font, baseline, words, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(1, 0.97, 0.88))
		draw_sparkles(header, Vector2(plank.end.x + 2, plank.position.y + 10), 30.0))
	return header


## Three short yellow strokes fanning up and to the right from `at`.
static func draw_sparkles(canvas: CanvasItem, at: Vector2, length: float) -> void:
	for angle: float in [-1.35, -0.85, -0.3]:
		var dir := Vector2.from_angle(angle)
		var from := at + dir * length * 0.35
		var to := at + dir * length * (1.0 if angle != -0.85 else 1.2)
		canvas.draw_line(from, to, SPARKLE_RIM, 10.0, true)
		canvas.draw_line(from, to, SPARKLE, 5.5, true)


## One palm leaf: a curved stem from `base` at `angle` with leaflets on both sides.
static func draw_frond(canvas: CanvasItem, base: Vector2, angle: float, length: float, bend: float) -> void:
	var dir := Vector2.from_angle(angle)
	var side := dir.orthogonal()
	var steps := 14
	var spine := PackedVector2Array()
	for i in steps + 1:
		var t := float(i) / steps
		spine.append(base + dir * length * t + side * bend * length * t * t)
	# Every leaflet and the stem go to the screen as one list of triangles: one draw call
	# for the frond instead of one for each leaflet (27 a frond; the HUD has four fronds).
	var points := PackedVector2Array()
	var colours := PackedColorArray()
	for i in range(2, steps):
		var t := float(i) / steps
		var p := spine[i]
		var along := (spine[i + 1] - spine[i - 1]).normalized()
		var across := along.orthogonal()
		var reach := length * 0.32 * sin(PI * t) + 8.0
		for s: float in [-1.0, 1.0]:
			var tip := p + across * s * reach + along * reach * 0.55
			var colour := LEAF if s > 0 else LEAF_DARK
			points.append_array([p - along * 6.0, tip, p + along * 10.0])
			colours.append_array([colour, colour, colour])
	for i in steps:  # the stem, 4 wide
		var across := (spine[i + 1] - spine[i]).normalized().orthogonal() * 2.0
		points.append_array([spine[i] - across, spine[i] + across, spine[i + 1] + across,
				spine[i] - across, spine[i + 1] + across, spine[i + 1] - across])
		for k in 6:
			colours.append(LEAF_DARK)
	var indices := PackedInt32Array()
	indices.resize(points.size())
	for i in points.size():
		indices[i] = i
	RenderingServer.canvas_item_add_triangle_array(canvas.get_canvas_item(), indices, points, colours)


## A round blue top button (home, sound) like the start screen's, with its picture.
static func corner_button(node_name: String, icon: String) -> Button:
	var b := Button.new()
	b.name = node_name
	b.custom_minimum_size = CORNER_SIZE
	b.focus_mode = Control.FOCUS_NONE  # never takes the keyboard from the game
	for state in ["normal", "hover", "pressed"]:
		var style := game_style(ROUND_COLOR, state, 18)
		style.border_color = Color.WHITE
		style.border_width_left = 3
		style.border_width_right = 3
		style.border_width_top = 3
		b.add_theme_stylebox_override(state, style)
	b.pressed.connect(func() -> void: Sfx.play(b, "tap"))
	add_icon(b, icon, false)
	return b


## Puts a white picture on a button: in the middle when it has no text, else just left
## of its centred words. Kinds: home, sound (crossed out while muted), play, pad, book, back,
## exit.
static func add_icon(b: Button, icon: String, beside_text := true) -> Control:
	var art := Control.new()
	art.name = "Icon"
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.draw.connect(func() -> void:
		var c := Vector2(art.size.x / 2.0, art.size.y / 2.0 - 2.0)
		if beside_text and not b.text.is_empty():
			var font := b.get_theme_font("font")
			var font_size := b.get_theme_font_size("font_size")
			var text_w := font.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			c.x = art.size.x / 2.0 + 24.0 - text_w / 2.0 - 34.0
		draw_picture(art, icon, c, 16.0))
	b.add_child(art)
	if beside_text:
		for state in ["normal", "hover", "pressed", "focus", "disabled"]:
			var style := b.get_theme_stylebox(state)
			if style is StyleBoxFlat:
				(style as StyleBoxFlat).content_margin_left += 48.0  # the words move right of the picture
	return art


static func draw_picture(canvas: CanvasItem, icon: String, c: Vector2, r: float) -> void:
	var white := Color.WHITE
	match icon:
		"home":
			canvas.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 1.15, -r * 0.05), c + Vector2(0, -r * 1.05),
					c + Vector2(r * 1.15, -r * 0.05)]), white)
			canvas.draw_rect(Rect2(c + Vector2(-r * 0.75, -r * 0.1), Vector2(r * 1.5, r * 1.05)), white)
			canvas.draw_rect(Rect2(c + Vector2(-r * 0.22, r * 0.35), Vector2(r * 0.44, r * 0.6)), ROUND_COLOR)
		"sound":
			var o := c + Vector2(-r * 0.45, 0)
			canvas.draw_rect(Rect2(o + Vector2(-r * 0.55, -r * 0.35), Vector2(r * 0.5, r * 0.7)), white)
			canvas.draw_colored_polygon(PackedVector2Array([o + Vector2(-r * 0.1, -r * 0.35), o + Vector2(r * 0.45, -r * 0.85),
					o + Vector2(r * 0.45, r * 0.85), o + Vector2(-r * 0.1, r * 0.35)]), white)
			if Sfx.is_muted():
				var x := c + Vector2(r * 0.6, 0)
				canvas.draw_line(x + Vector2(-r * 0.35, -r * 0.35), x + Vector2(r * 0.35, r * 0.35), white, 4.0, true)
				canvas.draw_line(x + Vector2(-r * 0.35, r * 0.35), x + Vector2(r * 0.35, -r * 0.35), white, 4.0, true)
			else:
				canvas.draw_arc(o + Vector2(r * 0.45, 0), r * 0.45, -0.9, 0.9, 10, white, 3.5, true)
				canvas.draw_arc(o + Vector2(r * 0.45, 0), r * 0.85, -0.9, 0.9, 12, white, 3.5, true)
		"play":
			canvas.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.7, -r), c + Vector2(r, 0), c + Vector2(-r * 0.7, r)]), white)
		"pad":  # a game controller
			var body := StyleBoxFlat.new()
			body.bg_color = white
			body.set_corner_radius_all(int(r * 0.6))
			canvas.draw_style_box(body, Rect2(c + Vector2(-r * 1.25, -r * 0.6), Vector2(r * 2.5, r * 1.3)))
			canvas.draw_circle(c + Vector2(-r * 0.8, r * 0.55), r * 0.45, white)
			canvas.draw_circle(c + Vector2(r * 0.8, r * 0.55), r * 0.45, white)
			var ink := Color(0.85, 0.5, 0.1)
			canvas.draw_rect(Rect2(c + Vector2(-r * 0.85, -r * 0.1), Vector2(r * 0.6, r * 0.2)), ink)
			canvas.draw_rect(Rect2(c + Vector2(-r * 0.65, -r * 0.3), Vector2(r * 0.2, r * 0.6)), ink)
			canvas.draw_circle(c + Vector2(r * 0.5, -r * 0.12), r * 0.14, ink)
			canvas.draw_circle(c + Vector2(r * 0.8, r * 0.15), r * 0.14, ink)
		"book":  # an open book (the catch journal)
			for s: float in [-1.0, 1.0]:
				canvas.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.6), c + Vector2(s * r * 1.15, -r * 0.85),
						c + Vector2(s * r * 1.15, r * 0.75), c + Vector2(0, r * 0.95)]), white)
				for line in 3:
					var y := -r * 0.4 + line * r * 0.38
					canvas.draw_line(c + Vector2(s * r * 0.25, y), c + Vector2(s * r * 0.9, y - r * 0.12), Color(0.2, 0.5, 0.3), 2.5)
			canvas.draw_line(c + Vector2(0, -r * 0.6), c + Vector2(0, r * 0.95), Color(0.2, 0.5, 0.3), 3.0)
		"back":  # a curved arrow pointing left
			canvas.draw_arc(c + Vector2(r * 0.1, r * 0.3), r * 0.75, -PI / 2.0, PI * 0.55, 16, white, r * 0.42)
			canvas.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 1.05, -r * 0.45), c + Vector2(r * 0.15, -r * 1.25),
					c + Vector2(r * 0.15, r * 0.35)]), white)
		"exit":
			canvas.draw_polyline(PackedVector2Array([c + Vector2(r * 0.1, -r * 0.55), c + Vector2(r * 0.1, -r * 0.95),
					c + Vector2(-r * 0.9, -r * 0.95), c + Vector2(-r * 0.9, r * 0.95), c + Vector2(r * 0.1, r * 0.95),
					c + Vector2(r * 0.1, r * 0.55)]), white, 4.0)
			canvas.draw_line(c + Vector2(-r * 0.35, 0), c + Vector2(r * 0.7, 0), white, 4.5)
			canvas.draw_colored_polygon(PackedVector2Array([c + Vector2(r * 0.55, -r * 0.45), c + Vector2(r * 1.1, 0),
					c + Vector2(r * 0.55, r * 0.45)]), white)
