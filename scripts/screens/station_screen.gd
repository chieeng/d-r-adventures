class_name StationScreen
extends Control
## Plain placeholder for every station's mini-game (REQ-106, 107, 108, 202, 203). It
## drives the real Trainer through Store.answer, so help, feedback, review, the gate,
## rewards, saving and the log all work now, before the fishing and running scenes exist.
##   build / run / test : the word before (its ending glows at help 1-2, a cue at help 2)
##                        and two moves: the R-named move gives the r form, the D-named
##                        move the d form (ROLYO/DAGIT fishing, RAGASA/DAPA running)
##   repair (Palengke)  : the full sentence with the shown form; SARIWA keeps it,
##                        IBALIK throws it back and then a move answers
##   choose (Laot)      : one button per word in the item's options
## Emits `finished(message)` when the learner leaves (message is "" or a pass message).
## Swap this for the 3D mini-game scenes: they only need the same Trainer calls.

signal finished(message: String)

const GLOW := "#f2b632"

var area_id := ""
var station_id := ""

var _trainer: Trainer
var _shown: Dictionary = {}
var _started_ms := 0
var _pass_message := ""
var _word: RichTextLabel
var _cue: Label
var _feedback: Label
var _progress: Label
var _buttons: HBoxContainer
var _next: Button
var _moves: Dictionary = {}  ## word -> its button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color(0.4, 0.68, 0.85)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var stats := HudStats.new()
	stats.area_id = area_id
	add_child(stats)
	var rows := UiKit.panel_at(self, Rect2(0.03, 0.06, 0.72, 0.9))
	var top := HBoxContainer.new()
	var title := UiKit.title(IslandScreen.STATION_NAMES.get(station_id, station_id))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var back := UiKit.button(Texts.BACK, UiKit.BACK_COLOR, 140)
	back.pressed.connect(func() -> void: finished.emit(_pass_message))
	top.add_child(back)
	rows.add_child(top)
	_progress = UiKit.label("", UiKit.TEXT_SMALL)
	rows.add_child(_progress)
	_word = RichTextLabel.new()
	_word.bbcode_enabled = true
	_word.fit_content = true
	_word.scroll_active = false
	_word.add_theme_font_size_override("normal_font_size", 44)
	_word.add_theme_color_override("default_color", UiKit.TEXT_COLOR)
	rows.add_child(_word)
	_cue = UiKit.label("", UiKit.TEXT_BODY, UiKit.TITLE_COLOR)
	rows.add_child(_cue)
	_buttons = HBoxContainer.new()
	_buttons.add_theme_constant_override("separation", 24)
	_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	rows.add_child(_buttons)
	_feedback = UiKit.label("", UiKit.TEXT_BODY, UiKit.TEXT_COLOR, true)
	_feedback.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(_feedback)
	_next = UiKit.button(Texts.PRACTICE_NEXT)
	_next.pressed.connect(_on_next)
	rows.add_child(_next)

	_trainer = Store.make_trainer(area_id, station_id)
	if _trainer == null:
		_feedback.text = Texts.STATION_LOCKED
		_next.hide()
		return
	_new_round()


## The words the learner can answer with now (for tests and the play-through).
func answer_words() -> Array:
	return _moves.keys()


## Answers as if the learner pressed the button for `word`.
func choose(word: String) -> Dictionary:
	if _shown.is_empty():
		return {}
	var result: Dictionary = Store.answer(_trainer, word, Time.get_ticks_msec() - _started_ms)
	_show_result(result)
	return result


func current_round() -> Dictionary:
	return _shown


func _new_round() -> void:
	_shown = _trainer.next_round()
	_started_ms = Time.get_ticks_msec()
	_feedback.text = ""
	_next.hide()
	if _shown.is_empty():
		_feedback.text = Texts.SAIL_NO_DOCK
		return
	_show_word(_shown.help_level)
	_update_progress()
	if _trainer.station_type == StationTypes.REPAIR:
		_show_repair_buttons()
	else:
		_show_move_buttons()


func _show_word(help_level: int) -> void:
	var word: String = _shown.word_before
	var ending: String = _shown.ending
	var glow := help_level >= HelpFader.LEVEL_MEDIUM and word.to_lower().ends_with(ending)
	var shown_word := word
	if glow:
		var cut := word.length() - ending.length()
		shown_word = "%s[color=%s]%s[/color]" % [word.substr(0, cut), GLOW, word.substr(cut)]
	if _trainer.station_type == StationTypes.REPAIR:
		var parts := String(_shown.sentence).split(ItemBank.BLANK)
		var before := parts[0].strip_edges().trim_suffix(word).strip_edges()
		_word.text = "[center]%s %s [u]%s[/u]%s[/center]" % [before, shown_word, _shown.shown_form, parts[1]]
	else:
		_word.text = "[center]%s ...[/center]" % shown_word
	_cue.text = Texts.PRACTICE_LOOK % ending if help_level >= HelpFader.LEVEL_FULL else ""


func _clear_buttons() -> void:
	_moves.clear()
	for child in _buttons.get_children():
		child.queue_free()


func _show_move_buttons() -> void:
	_clear_buttons()
	var words: Array = []
	if _trainer.station_type == StationTypes.CHOOSE:
		words = _shown.options
	else:
		words = [RuleEngine.word_for(_shown.pair, RuleEngine.FORM_R), RuleEngine.word_for(_shown.pair, RuleEngine.FORM_D)]
	var names: Dictionary = Texts.MOVES.get(_trainer.game, Texts.MOVES[Texts.GAME_FISHING])
	for word: String in words:
		var label := word
		if _trainer.station_type != StationTypes.CHOOSE:
			label = names.r if word == words[0] else names.d
		var b := UiKit.button(label, UiKit.GO_COLOR, 240)
		b.pressed.connect(choose.bind(word))
		_buttons.add_child(b)
		_moves[word] = b


func _show_repair_buttons() -> void:
	_clear_buttons()
	var keep := UiKit.button(Texts.PRACTICE_KEEP, UiKit.GO_COLOR, 240)
	keep.pressed.connect(choose.bind(_shown.shown_form))
	_buttons.add_child(keep)
	_moves[_shown.shown_form] = keep
	var throw := UiKit.button(Texts.PRACTICE_THROW, UiKit.BACK_COLOR, 240)
	throw.pressed.connect(_show_move_buttons)  # the fish bites again: answer with a move
	_buttons.add_child(throw)


func _show_result(result: Dictionary) -> void:
	_update_progress()
	if result.correct:
		_clear_buttons()
		var sentence := ItemBank.fill(_shown.item, _shown.answer)
		_word.text = "[center]%s[/center]" % sentence
		Speech.say(sentence)  # read aloud when the device has a Filipino voice (REQ-106)
		_cue.text = ""
		var lines: Array[String] = [Texts.PRACTICE_CAUGHT]
		if result.rewards.stamp:
			lines.append(Texts.STAMP_EARNED)
		if result.area_mastered:
			_pass_message = Texts.AREA_MASTERED
			lines.append(_pass_message)
		elif result.station_passed:
			_pass_message = Texts.STATION_PASSED
			lines.append(_pass_message)
		_feedback.text = "\n".join(lines)
		_feedback.add_theme_color_override("font_color", UiKit.GO_COLOR)
		_next.show()
		return
	var feedback: Dictionary = result.feedback
	var lines: Array[String] = []
	if _trainer.station_type == StationTypes.REPAIR:
		lines.append(Texts.PRACTICE_NOT_FRESH)
	for key in ["hint", "rule", "example"]:
		if not String(feedback[key]).is_empty():
			lines.append(feedback[key])
	_feedback.text = "\n".join(lines)
	_feedback.add_theme_color_override("font_color", UiKit.TITLE_COLOR)
	_show_word(result.help_level if result.first_attempt else maxi(result.help_level, HelpFader.LEVEL_MEDIUM))
	if feedback.move_button and _moves.has(_shown.answer):
		_wiggle(_moves[_shown.answer])


func _update_progress() -> void:
	if _trainer.station_type == StationTypes.TEST:
		_progress.text = ""
		return
	var progress := _trainer.station_progress()
	_progress.text = Texts.HUB_PASSED if progress.passed else Texts.PRACTICE_PROGRESS % progress.correct


func _on_next() -> void:
	if not _pass_message.is_empty():
		finished.emit(_pass_message)
		return
	_new_round()


func _wiggle(button: Control) -> void:
	button.pivot_offset = button.size / 2
	var tween := create_tween().set_loops(3)
	tween.tween_property(button, "rotation", 0.12, 0.08)
	tween.tween_property(button, "rotation", -0.12, 0.08)
	tween.tween_property(button, "rotation", 0.0, 0.08)
