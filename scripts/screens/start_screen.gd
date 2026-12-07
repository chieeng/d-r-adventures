class_name StartScreen
extends Control
## Start screen (REQ-101, SDD 1.1): buttons for the codes saved on this device, and a
## new-player row (code, grade, Simulan). Signs in through Store and emits
## `started` when a learner is in. The researcher's export button (REQ-502, SDD 7.2)
## sits at the bottom right: it writes the ZIP through AttemptLog and, where the device
## has a system save dialog, lets the researcher copy it to a chosen place.

signal started

const GRADES := [3, 4, 5, 6]
const DEFAULT_GRADE := 4

var _code: LineEdit
var _grade_value := DEFAULT_GRADE
var _grade_chips: Dictionary = {}  ## grade -> its chip button
var _message: Label
var _exported: Dictionary = {}  ## the last export_all result
var _export_button: Button
var _title: Label
var _orbit: Node3D   ## turns slowly so the island beside the card is alive
var _time := 0.0

const BACKDROP_PERSON := preload("res://scenes/world/props/person.tscn")
const SEA := preload("res://assets/materials/sea.tres")
const FIELD_BG := Color(1, 1, 1)
const CHIP_OFF := Color(0.93, 0.86, 0.72)
const SKIN := Color(0.78, 0.56, 0.41)
const HAIR := Color(0.13, 0.09, 0.07)


## The island and the title on the left; on the right one card: the saved players as
## big buttons with their shirt colour and bituin, then the new-player form (code,
## grade chips, a wide Simulan). Gamepad and keyboard: the first button has the focus.
func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_add_backdrop()
	_add_title()

	var card := UiKit.panel()
	card.anchor_left = 0.5
	card.anchor_right = 0.96
	card.anchor_top = 0.5
	card.anchor_bottom = 0.5
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(card)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 14)
	card.add_child(rows)

	var first: Control = null
	var codes: Array[String] = Store.saved_codes()
	if not codes.is_empty():
		rows.add_child(UiKit.label(Texts.START_SAVED, 28, UiKit.TITLE_COLOR))
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 12)
		grid.add_theme_constant_override("v_separation", 12)
		for code in codes:
			var player := _player_button(code)
			grid.add_child(player)
			if first == null:
				first = player
		if codes.size() > 4:  # many players on one tablet: the list scrolls
			var scroll := ScrollContainer.new()
			scroll.custom_minimum_size.y = 196
			scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			scroll.add_child(grid)
			rows.add_child(scroll)
		else:
			rows.add_child(grid)
		var line := ColorRect.new()
		line.color = Color(UiKit.BORDER_COLOR, 0.35)
		line.custom_minimum_size.y = 3
		rows.add_child(line)

	rows.add_child(UiKit.label(Texts.START_NEW, 28, UiKit.TITLE_COLOR))
	_code = LineEdit.new()
	_code.placeholder_text = Texts.START_CODE
	_code.max_length = Profile.CODE_MAX
	_code.custom_minimum_size = Vector2(0, 72)
	_code.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_code.add_theme_font_size_override("font_size", 32)
	_code.add_theme_color_override("font_color", UiKit.TEXT_COLOR)
	_code.add_theme_color_override("font_placeholder_color", Color(UiKit.TEXT_COLOR, 0.4))
	_code.add_theme_color_override("caret_color", UiKit.TITLE_COLOR)
	for state in ["normal", "focus", "read_only"]:
		var style := StyleBoxFlat.new()
		style.bg_color = FIELD_BG
		style.border_color = UiKit.GO_COLOR if state == "focus" else UiKit.BORDER_COLOR
		style.set_border_width_all(4 if state == "focus" else 3)
		style.set_corner_radius_all(14)
		style.content_margin_left = 16
		style.content_margin_right = 16
		_code.add_theme_stylebox_override(state, style)
	_code.text_submitted.connect(func(_t: String) -> void: _on_go())
	rows.add_child(_code)
	if first == null:
		first = _code

	var grade_row := HBoxContainer.new()
	grade_row.add_theme_constant_override("separation", 10)
	var grade_label := UiKit.label(Texts.START_GRADE, 26)
	grade_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grade_row.add_child(grade_label)
	for g in GRADES:
		var chip := _chip(str(g))
		chip.pressed.connect(_pick_grade.bind(g))
		grade_row.add_child(chip)
		_grade_chips[g] = chip
	rows.add_child(grade_row)
	_pick_grade(DEFAULT_GRADE)

	var go := UiKit.button(Texts.START_GO, Color(0.93, 0.5, 0.16), 0)
	go.custom_minimum_size.y = 80
	go.add_theme_font_size_override("font_size", 34)
	_white_text(go)
	go.pressed.connect(_on_go)
	rows.add_child(go)
	_message = UiKit.label("", 22, Color(0.7, 0.25, 0.15), true)
	rows.add_child(_message)

	# For the researcher, not the learner: quiet colour, bottom left corner (away from the card).
	var export_button := UiKit.button(Texts.EXPORT_BUTTON, UiKit.BACK_COLOR, 0)
	export_button.name = "ExportButton"
	export_button.custom_minimum_size.y = 44
	export_button.add_theme_font_size_override("font_size", 18)
	export_button.modulate.a = 0.75  # quiet: a pupil should not take it for a game button
	export_button.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	export_button.grow_vertical = Control.GROW_DIRECTION_BEGIN
	export_button.offset_left = 16
	export_button.offset_bottom = -16
	export_button.offset_top = -16
	export_button.pressed.connect(_export)
	add_child(export_button)
	_export_button = export_button
	first.call_deferred("grab_focus")


func _process(delta: float) -> void:
	_time += delta
	if _orbit:
		_orbit.rotation.y = _time * 0.06
	if _title:  # the title bobs gently, like the island on the sea
		_title.position.y = 40 + sin(_time * 1.4) * 6.0


## The game's name, big, over the sky on the left.
func _add_title() -> void:
	var title := UiKit.label(Texts.START_TITLE, 76, Color(1.0, 0.86, 0.3))
	title.add_theme_color_override("font_outline_color", Color(0.12, 0.3, 0.45))
	title.add_theme_constant_override("outline_size", 22)
	title.add_theme_color_override("font_shadow_color", Color(0.05, 0.15, 0.25, 0.45))
	title.add_theme_constant_override("shadow_offset_y", 6)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.anchor_left = 0.02
	title.anchor_right = 0.5
	title.position.y = 40
	add_child(title)
	_title = title


## A saved player: the shirt colour as a little face, the code, and the bituin so far.
func _player_button(code: String) -> Button:
	var profile: Dictionary = Store.profiles.get(code, {})
	var shirt: Color = IslaKo.SHIRTS[clampi(int(profile.get("shirt", 0)), 0, IslaKo.SHIRTS.size() - 1)].color
	var b := UiKit.button(code, UiKit.GO_COLOR, 0)
	b.custom_minimum_size = Vector2(0, 84)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 28)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_white_text(b)
	for state in ["normal", "hover", "pressed", "focus"]:
		var style: StyleBoxFlat = b.get_theme_stylebox(state).duplicate()
		style.content_margin_left = 84  # room for the face
		if state == "focus":
			style.border_color = Color(1.0, 0.86, 0.3)
			style.set_border_width_all(4)
		b.add_theme_stylebox_override(state, style)
	var stars := int(profile.get("bituin", 0))
	var art := Control.new()
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.draw.connect(func() -> void:
		var c := Vector2(42, art.size.y / 2.0)
		art.draw_circle(c, 30, Color(1, 1, 1, 0.9))
		art.draw_circle(c + Vector2(0, 14), 18, shirt)  # the shirt
		art.draw_circle(c + Vector2(0, -6), 13, SKIN)    # the face
		art.draw_arc(c + Vector2(0, -8), 13, PI, TAU, 12, HAIR, 7.0)  # the hair
		if stars > 0:
			var at := Vector2(art.size.x - 60, art.size.y / 2.0)
			HudStats.draw_icon(art, "star", at, 11.0)
			art.draw_string(art.get_theme_default_font(), at + Vector2(16, 8), str(stars),
					HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE))
	b.add_child(art)
	b.pressed.connect(_sign_in.bind(code, int(profile.get("grade", DEFAULT_GRADE))))
	return b


## Pure white text on the coloured buttons, for contrast (game-ui-ux: 4.5:1).
static func _white_text(b: Button) -> void:
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(key, Color.WHITE)
	b.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.25))
	b.add_theme_constant_override("outline_size", 4)


## A grade chip: a big round tap target, lit when chosen.
func _chip(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(68, 64)
	b.add_theme_font_size_override("font_size", 28)
	b.add_theme_color_override("font_color", UiKit.TEXT_COLOR)
	b.add_theme_color_override("font_hover_color", UiKit.TEXT_COLOR)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_focus_color", UiKit.TEXT_COLOR)
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var style := StyleBoxFlat.new()
		var on: bool = String(state).contains("pressed")
		style.bg_color = UiKit.GO_COLOR if on else CHIP_OFF
		style.border_color = UiKit.BORDER_COLOR if state != "focus" else Color(1.0, 0.86, 0.3)
		style.set_border_width_all(4 if state == "focus" else 2)
		style.set_corner_radius_all(32)
		if state == "focus":
			style.draw_center = false
		b.add_theme_stylebox_override(state, style)
	b.pressed.connect(func() -> void: Sfx.play(b, "tap"))
	return b


## Lights the chosen grade's chip (the chips are shapes and numbers, not colour alone).
func _pick_grade(grade: int) -> void:
	_grade_value = grade
	for g: int in _grade_chips:
		(_grade_chips[g] as Button).set_pressed_no_signal(g == grade)


## Isla Bukal on the sea behind the panel, seen from a slowly turning camera, with the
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
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.62, 0.83, 0.95)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.86, 0.91, 1)
	environment.ambient_light_energy = 0.55
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.62, 0.83, 0.95)
	environment.fog_density = 0.004
	var world := WorldEnvironment.new()
	world.environment = environment
	view.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 30, 0)
	sun.light_energy = 1.1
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
	_orbit.rotation.y = 0.0
	view.add_child(_orbit)
	var camera := Camera3D.new()
	camera.fov = 50
	camera.position = Vector3(0, 15, 48)
	camera.rotation_degrees.x = -15
	camera.h_offset = 12.0  # the island sits in the left half, beside the card
	camera.v_offset = -2.0
	_orbit.add_child(camera)
	camera.current = true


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


func _on_go() -> void:
	_sign_in(_code.text, _grade_value)


func _sign_in(code: String, grade: int) -> void:
	var signed: Dictionary = Store.sign_in(code, grade)
	if not signed.ok:
		_message.text = signed.error
		return
	started.emit()
