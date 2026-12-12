class_name ContestBoard
extends PanelContainer
## The contest's progress lamps (REQ-108, GDD §10.2): a cream board at the top left of
## the Paligsahan with one row per context of the island (patinig, katinig, w/y). Each
## row has a lamp, the context's name, the last 15 counted first attempts as pips
## (filled = right, hollow = not right, faint = not played yet) and a short count
## ("7/12"). A lamp fills as right answers come in and lights, with a check mark, when
## the window is full with at least 12 right. Call show_status(Trainer.gate_status()).
## Small and see-through, and drawn behind the word sign, so the word in the middle of
## the screen is never hidden by it.

const ROW_HEIGHT := 34.0
const LAMP_RADIUS := 12.0
const PIP_RADIUS := 4.5
const PIP_GAP := 11.0
const NAME_WIDTH := 80.0    ## the longest name, "Katinig", is 78 px
const LINE_WIDTH := 68.0   ## the longest count, "15/15", is 65 px (58 cut it to "11/1")
const SEE_THROUGH := 0.7   ## how much of the cream board shows (the world shows through)
const LAMP_OFF := Color(0.32, 0.3, 0.3)
const LAMP_FILL := Color(1.0, 0.8, 0.3, 0.8)
const LAMP_ON := Color(1.0, 0.82, 0.15)
const LAMP_RING := Color(0.55, 0.38, 0.2)
const PIP_RIGHT := Color(0.2, 0.55, 0.35)
const PIP_MISS := Color(0.62, 0.45, 0.3)
const PIP_EMPTY := Color(0.55, 0.5, 0.45, 0.35)

var _status: Dictionary = {}  ## context -> Mastery.progress, plus "window"
var _rows: Control
var _title: Label


func _ready() -> void:
	var style := StyleBoxFlat.new()  # the talk panel's look (UiKit.panel), a little tighter
	style.bg_color = Color(UiKit.PANEL_COLOR, SEE_THROUGH)
	style.border_color = Color(UiKit.BORDER_COLOR, SEE_THROUGH)
	style.set_border_width_all(3)
	style.set_corner_radius_all(14)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	add_theme_stylebox_override("panel", style)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	_title = UiKit.label(Texts.CONTEST_BOARD, UiKit.TEXT_SMALL, UiKit.TITLE_COLOR)
	_title.visible = false  # kept for the tests and the teacher check; the lamps say it
	box.add_child(_title)
	_rows = Control.new()
	_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows.custom_minimum_size = Vector2(row_width(), ROW_HEIGHT)
	_rows.draw.connect(_draw_rows)
	box.add_child(_rows)


static func row_width() -> float:
	return LAMP_RADIUS * 2 + 8 + NAME_WIDTH + Mastery.WINDOW_SIZE * PIP_GAP + 8 + LINE_WIDTH


## `status`: {context: {count, correct, size, needed, passed}} from Trainer.gate_status();
## `windows`: {context: [0/1 ...]} for the pips.
func show_status(status: Dictionary, windows: Dictionary) -> void:
	_status = {}
	for context in status:
		var row: Dictionary = status[context].duplicate()
		row.window = windows.get(context, [])
		_status[context] = row
	if _rows:
		_rows.custom_minimum_size = Vector2(row_width(), ROW_HEIGHT * maxi(_status.size(), 1))
		_rows.queue_redraw()


## The lamps as shown now, for the tests: {context: {lit, fill, pips, line}}.
func shown() -> Dictionary:
	var out := {}
	for context in _status:
		var row: Dictionary = _status[context]
		out[context] = {
			"lit": bool(row.passed),
			"fill": _fill(row),
			"pips": ContestLook.pips(row.window),
			"line": ContestLook.lamp_line(row),
		}
	return out


## The count beside the pips: right answers of those played so far ("8/12").
## Before the first sentence of that kind it shows a dash, not a broken-looking "0/0".
static func short_count(row: Dictionary) -> String:
	if int(row.count) == 0:
		return "–"
	return "%d/%d" % [int(row.correct), int(row.count)]


func _fill(row: Dictionary) -> float:
	return 1.0 if row.passed else clampf(float(row.correct) / maxf(float(row.needed), 1.0), 0.0, 1.0)


func _draw_rows() -> void:
	var font := get_theme_default_font()
	var y := ROW_HEIGHT / 2.0
	for context: String in _status:
		var row: Dictionary = _status[context]
		var x := LAMP_RADIUS
		var centre := Vector2(x, y)
		_rows.draw_circle(centre, LAMP_RADIUS, LAMP_OFF)
		var fill := _fill(row)
		if row.passed:
			_rows.draw_circle(centre, LAMP_RADIUS + 4, Color(LAMP_ON, 0.35))  # the glow around a lit lamp
			_rows.draw_circle(centre, LAMP_RADIUS, LAMP_ON)
			# A check mark too, so a lit lamp does not rely on colour alone.
			_rows.draw_polyline(PackedVector2Array([centre + Vector2(-6, 0), centre + Vector2(-2, 5), centre + Vector2(7, -5)]),
					UiKit.TEXT_COLOR, 3.0, true)
		elif fill > 0.0:
			_rows.draw_circle(centre, LAMP_RADIUS * fill, LAMP_FILL)
		_rows.draw_arc(centre, LAMP_RADIUS, 0, TAU, 32, LAMP_RING, 2.5, true)
		x += LAMP_RADIUS + 8
		var lamp_name: String = Texts.LAMP_NAMES.get(context, context)
		_rows.draw_string(font, Vector2(x, y + 8), lamp_name, HORIZONTAL_ALIGNMENT_LEFT, NAME_WIDTH, UiKit.TEXT_SMALL, UiKit.TEXT_COLOR)
		x += NAME_WIDTH
		for pip in ContestLook.pips(row.window):
			var at := Vector2(x + PIP_RADIUS, y)
			match pip:
				ContestLook.PIP_RIGHT:
					_rows.draw_circle(at, PIP_RADIUS, PIP_RIGHT)
				ContestLook.PIP_MISS:
					_rows.draw_arc(at, PIP_RADIUS - 1, 0, TAU, 16, PIP_MISS, 2.0, true)
				_:
					_rows.draw_circle(at, PIP_RADIUS * 0.55, PIP_EMPTY)
			x += PIP_GAP
		x += 8
		var colour := UiKit.GO_COLOR if row.passed else UiKit.TEXT_COLOR
		_rows.draw_string(font, Vector2(x, y + 8), short_count(row), HORIZONTAL_ALIGNMENT_LEFT, LINE_WIDTH, UiKit.TEXT_SMALL, colour)
		y += ROW_HEIGHT
