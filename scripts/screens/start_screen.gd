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
var _grade: OptionButton
var _message: Label
var _exported: Dictionary = {}  ## the last export_all result
var _export_button: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color(0.62, 0.83, 0.95)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var rows := UiKit.centred_panel(self, Vector2(0.62, 0.8))
	rows.add_child(UiKit.title(Texts.START_TITLE))

	var codes: Array[String] = Store.saved_codes()
	if not codes.is_empty():
		rows.add_child(UiKit.label(Texts.START_SAVED))
		var saved := HFlowContainer.new()
		saved.add_theme_constant_override("h_separation", 12)
		saved.add_theme_constant_override("v_separation", 12)
		for code in codes:
			var b := UiKit.button(code, UiKit.GO_COLOR, 160)
			b.pressed.connect(_sign_in.bind(code, DEFAULT_GRADE))
			saved.add_child(b)
		rows.add_child(saved)

	rows.add_child(UiKit.label(Texts.START_NEW, UiKit.FONT_SIZE, UiKit.TITLE_COLOR))
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	_code = LineEdit.new()
	_code.placeholder_text = Texts.START_CODE
	_code.max_length = Profile.CODE_MAX
	_code.custom_minimum_size = Vector2(260, 64)
	_code.add_theme_font_size_override("font_size", UiKit.FONT_SIZE)
	_code.text_submitted.connect(func(_t: String) -> void: _on_go())
	line.add_child(_code)
	line.add_child(UiKit.label(Texts.START_GRADE))
	_grade = OptionButton.new()
	_grade.add_theme_font_size_override("font_size", UiKit.FONT_SIZE)
	_grade.custom_minimum_size = Vector2(90, 64)
	for g in GRADES:
		_grade.add_item(str(g), g)
	_grade.select(GRADES.find(DEFAULT_GRADE))
	line.add_child(_grade)
	var go := UiKit.button(Texts.START_GO, UiKit.GO_COLOR, 180)
	go.pressed.connect(_on_go)
	line.add_child(go)
	rows.add_child(line)
	_message = UiKit.label("", 22, Color(0.7, 0.25, 0.15), true)
	rows.add_child(_message)

	# For the researcher, not the learner: quiet colour, bottom right corner.
	var export_button := UiKit.button(Texts.EXPORT_BUTTON, UiKit.BACK_COLOR, 0)
	export_button.name = "ExportButton"
	export_button.custom_minimum_size.y = 52
	export_button.add_theme_font_size_override("font_size", 20)
	export_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	export_button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	export_button.grow_vertical = Control.GROW_DIRECTION_BEGIN
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		export_button.set_offset(side, -16)
	export_button.pressed.connect(_export)
	add_child(export_button)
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


func _on_go() -> void:
	_sign_in(_code.text, _grade.get_selected_id())


func _sign_in(code: String, grade: int) -> void:
	var signed: Dictionary = Store.sign_in(code, grade)
	if not signed.ok:
		_message.text = signed.error
		return
	started.emit()
