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
const BACK_COLOR := Color(0.55, 0.5, 0.45, 1)
const LOCKED_COLOR := Color(0.72, 0.7, 0.66, 1)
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
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_COLOR
	style.border_color = BORDER_COLOR
	style.set_border_width_all(4)
	style.set_corner_radius_all(18)
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.content_margin_top = 18
	style.content_margin_bottom = 18
	box.add_theme_stylebox_override("panel", style)
	return box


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
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var style := StyleBoxFlat.new()
		style.bg_color = LOCKED_COLOR if state == "disabled" else color
		style.set_corner_radius_all(14)
		style.content_margin_left = 20
		style.content_margin_right = 20
		b.add_theme_stylebox_override(state, style)
	b.pressed.connect(func() -> void: Sfx.play(b, "tap"))
	return b


## A full-screen Control on its own CanvasLayer, so it draws over the 3D world.
static func overlay(owner: Node, layer := 10) -> Control:
	var canvas := CanvasLayer.new()
	canvas.layer = layer
	owner.add_child(canvas)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(root)
	return root
