extends PanelContainer
## Short talk with two answers (REQ-102): the first answer goes on, the second
## (usually "Mamaya na" [Later]) closes the panel and the learner keeps walking.

signal answered(talk_id: String, chose_first: bool)

var _talk_id := ""

@onready var _speaker: Label = %Speaker
@onready var _line: Label = %Line
@onready var _first: Button = %FirstAnswer
@onready var _second: Button = %SecondAnswer


func _ready() -> void:
	hide()
	_first.pressed.connect(_answer.bind(true))
	_second.pressed.connect(_answer.bind(false))


func open(spot: TalkSpot) -> void:
	_talk_id = spot.talk_id
	_speaker.text = spot.speaker
	_line.text = spot.line
	_first.text = spot.first_answer
	_second.text = spot.second_answer
	show()


func close() -> void:
	hide()


func _answer(chose_first: bool) -> void:
	hide()
	answered.emit(_talk_id, chose_first)
