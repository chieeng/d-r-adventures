extends PanelContainer
## Short talk with two answers (REQ-102): the first answer goes on, the second
## (usually "Mamaya na" [Later]) closes the panel and the learner keeps walking.
## A long line is shown one sentence at a time: "Susunod" [Next] turns the page, and the
## first answer only shows on the last page. "Mamaya na" can close it on any page.

signal answered(talk_id: String, chose_first: bool)

const SHORT := 28  ## a sentence this short is shown together with the next one

var _talk_id := ""
var _pages: PackedStringArray = []
var _page := 0
var _first_answer := ""

@onready var _speaker: Label = %Speaker
@onready var _line: Label = %Line
@onready var _first: Button = %FirstAnswer
@onready var _second: Button = %SecondAnswer


func _ready() -> void:
	hide()
	_first.pressed.connect(_on_first)
	_second.pressed.connect(_answer.bind(false))
	_second.pressed.connect(func() -> void: Sfx.play(self, "tap"))


func open(spot: TalkSpot) -> void:
	_talk_id = spot.talk_id
	_speaker.text = spot.speaker
	_pages = pages_of(spot.line)
	_page = 0
	_first_answer = spot.first_answer
	_second.text = spot.second_answer
	_second.visible = not spot.second_answer.is_empty()  # one answer only: "Sige po"
	_show_page()
	show()


func close() -> void:
	hide()


## The page shown now (0 = first) and how many there are, for the tests.
func page() -> int:
	return _page


func page_count() -> int:
	return _pages.size()


## Turns to the next page; false when already on the last one.
func next_page() -> bool:
	if _page >= _pages.size() - 1:
		return false
	_page += 1
	_show_page()
	Juice.pop(_line, 0.06)
	return true


## A line cut into sentences (after . ! or ?); very short sentences join the next one.
static func pages_of(line: String) -> PackedStringArray:
	var sentences: PackedStringArray = []
	var start := 0
	for i in line.length():
		var c := line[i]
		var at_end := i == line.length() - 1 or line[i + 1] == " "
		if (c == "." or c == "!" or c == "?") and at_end:
			sentences.append(line.substr(start, i + 1 - start).strip_edges())
			start = i + 1
	var rest := line.substr(start).strip_edges()
	if not rest.is_empty():
		sentences.append(rest)
	var pages: PackedStringArray = []
	var carry := ""
	for sentence in sentences:
		var text := (carry + " " + sentence).strip_edges()
		if text.length() < SHORT and sentence != sentences[sentences.size() - 1]:
			carry = text
		else:
			pages.append(text)
			carry = ""
	if pages.is_empty():
		pages.append(line)
	return pages


func _show_page() -> void:
	_line.text = _pages[_page]
	var last := _page >= _pages.size() - 1
	_first.text = _first_answer if last else Texts.PRACTICE_NEXT


func _on_first() -> void:
	Sfx.play(self, "tap")
	if not next_page():
		_answer(true)


func _answer(chose_first: bool) -> void:
	hide()
	answered.emit(_talk_id, chose_first)
