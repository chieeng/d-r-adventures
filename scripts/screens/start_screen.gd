class_name StartScreen
extends Control
## Start screen (REQ-101, SDD 1.1): buttons for the codes saved on this device, and a
## new-player row (code, grade, Simulan). Signs in through Store and emits
## `started` when a learner is in. The export button (REQ-502) is not built yet.

signal started

const GRADES := [3, 4, 5, 6]
const DEFAULT_GRADE := 4

var _code: LineEdit
var _grade: OptionButton
var _message: Label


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


func _on_go() -> void:
	_sign_in(_code.text, _grade.get_selected_id())


func _sign_in(code: String, grade: int) -> void:
	var signed: Dictionary = Store.sign_in(code, grade)
	if not signed.ok:
		_message.text = signed.error
		return
	started.emit()
