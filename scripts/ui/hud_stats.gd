class_name HudStats
extends Control
## Top-right HUD box (REQ-115, REQ-108): coins, lifetime bituin and today's bituin against
## the daily goal, each as a picture with its number and its name under it (Barya, Bituin,
## Ngayon), and one contest lamp per context of the island being worked on, all on a dark
## rounded backing. A lamp's gold ring grows with the counted correct answers (of 12
## needed, the count inside) and the lamp lights, with a check mark, when passed.
## Tapping a picture or a lamp shows (and reads aloud) what it means for a few seconds.
## Reads the Store autoload and refreshes itself when rewards or the profile change; a new
## reward counts up with a little pop once the flying coin (Juice.fly_rewards) arrives.

const LAMP_RADIUS := 22.0
const LAMP_GAP := 110.0
const LAMP_OFF := Color(0.18, 0.2, 0.26, 0.9)
const LAMP_FILL := Color(1.0, 0.8, 0.2)       ## the ring that grows round a lamp as it fills
const LAMP_ON := Color(1.0, 0.85, 0.2, 1.0)
const NUMBER_SIZE := UiKit.TEXT_BIG
const NAME_SIZE := UiKit.TEXT_SMALL
const ICON_RADIUS := 16.0
const ROW_Y := 26.0          ## centre line of the coin / star / today pills
const PILL_HEIGHT := 52.0    ## each number sits on its own glossy blue pill (the mockup)
const PILL_GAP := 10.0
const NAME_Y := 58.0         ## below this the lamps row starts (the pills end above it)
const LAMP_Y := 100.0        ## centre line of the lamps in the panel under the pills
const LAMP_NAME_Y := 156.0   ## the lamps panel's bottom ("Patinig", "Katinig", "W at Y" under the lamps)
const LAMP_ROW_TOP := 68.0
const PILL := Color(0.13, 0.45, 0.86, 1)      ## UiKit.ROUND_COLOR
const PILL_LIP := Color(0.06, 0.25, 0.52, 1)
const OUTLINE := Color(0.1, 0.2, 0.3)
## The rounded backing behind the numbers and lamps, so they read on sand, grass and sea.
const BACKING := Color(0.05, 0.15, 0.25, 0.55)  ## the dark see-through panel behind the lamps
const BACKING_PAD := 14.0
const COUNT_DELAY := 0.45    ## the flying reward takes this long to reach the box
const COUNT_TIME := 0.4
const TIP_TIME := 4.0        ## a tapped picture's explanation shows this long
const KINDS := ["coin", "star", "today"]
## Room at the right for the round pause button (PauseMenu) at the top right corner.
const PAUSE_ROOM := 104.0

var area_id := ""  ## island whose lamps are shown; "" = Store.target_area()

var _shown := {"coin": 0.0, "star": 0.0, "today": 0.0}   ## numbers drawn now (they count up)
var _target := {"coin": 0, "star": 0, "today": 0}
var _pop := {"coin": 0.0, "star": 0.0, "today": 0.0}     ## 0..1 extra size while popping
var _lamps: Dictionary = {}
var _first := true
var _tip: PanelContainer   ## the explanation under the box after a tap
var _tip_label: Label
var _tip_left := 0.0
var _tip_for := ""         ## what the tip explains: a kind or a context


func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -620 - PAUSE_ROOM
	offset_right = -16 - PAUSE_ROOM
	offset_top = UiKit.TOP_ROW  # level with the pause button and Balik
	offset_bottom = UiKit.TOP_ROW + LAMP_NAME_Y + BACKING_PAD
	SafeArea.keep_inside(self)
	# Taps on the pictures show what they mean; the rest of the wide box lets touches
	# through to the world (see _has_point).
	mouse_filter = Control.MOUSE_FILTER_STOP
	_add_tip()
	var store := get_node_or_null("/root/Store")
	if store:
		store.rewards_changed.connect(func(_c: int, _b: int) -> void: refresh())
		store.profile_changed.connect(refresh)
	refresh()


func _process(delta: float) -> void:
	if _tip_left > 0.0:
		_tip_left -= delta
		if _tip_left <= 0.0:
			hide_tip()


func refresh() -> void:
	var store := get_node_or_null("/root/Store")
	if store == null or not store.is_signed_in():
		visible = false
		return
	visible = true
	var today: Dictionary = store.current.today
	var stars := int(today.stars) if today.date == Time.get_date_string_from_system() else 0
	var target := {"coin": store.coins(), "star": store.bituin(), "today": today_shown(stars)}
	for kind: String in KINDS:
		var old: int = _target[kind]
		_target[kind] = target[kind]
		if _first or target[kind] < old or not is_inside_tree():
			_shown[kind] = float(target[kind])  # first show, or spent (the boat): no count-up
		elif target[kind] > old:
			_count_up(kind, old, target[kind])
	_first = false
	_lamps = store.gate_status(area_id if not area_id.is_empty() else store.target_area())
	queue_redraw()


## The number shown now for "coin", "star" or "today" (for the tests: it may still be
## counting up to the real value).
func number(kind: String) -> int:
	return int(round(_shown[kind]))


## Where a kind's picture is on the screen (the flying rewards land there).
func icon_global(kind: String) -> Vector2:
	return get_global_transform() * _layout()[kind]


## Today's bituin as the HUD shows it: it stops at the daily goal (12/12), because the
## stamp is earned at 12. The profile keeps the real count (it can go past 12).
static func today_shown(stars: int) -> int:
	return clampi(stars, 0, Trainer.DAILY_GOAL)


func _count_up(kind: String, from: int, to: int) -> void:
	var tween := create_tween()
	tween.tween_interval(COUNT_DELAY)
	tween.tween_method(func(v: float) -> void:
		_shown[kind] = v
		queue_redraw(), float(from), float(to), COUNT_TIME)
	tween.parallel().tween_method(func(v: float) -> void:
		_pop[kind] = v
		queue_redraw(), 1.0, 0.0, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _text(kind: String) -> String:
	var n := number(kind)
	return "%d/%d" % [n, Trainer.DAILY_GOAL] if kind == "today" else str(n)


## The screen area actually drawn on (the rounded backing with the icons, numbers, lamps
## and their names), so other things (the sea name tags, the pause button) only keep
## clear of that, not of the whole wide box.
func content_rect() -> Rect2:
	var local := backing_rect()
	return Rect2(get_global_transform() * local.position, local.size)


## Everything drawn (the three pills and, under them, the lamps row), in the box's own
## coordinates.
func backing_rect() -> Rect2:
	var left: float = _pill_rect("coin").position.x
	var bottom := PILL_HEIGHT + 6.0
	if not _lamps.is_empty():
		left = minf(left, lamp_row_rect().position.x)
		bottom = LAMP_NAME_Y
	return Rect2(left, 0, size.x - left, bottom)


## Pill centres of the pictures, right to left: today at the right edge, then the
## bituin, then the coins. Each pill is as wide as its picture and number.
func _layout() -> Dictionary:
	var at := {}
	for kind: String in KINDS:
		at[kind] = _pill_rect(kind).position + Vector2(PILL_HEIGHT / 2.0, PILL_HEIGHT / 2.0)
	return at


func _pill_width(kind: String) -> float:
	var width := get_theme_default_font().get_string_size(_text(kind), HORIZONTAL_ALIGNMENT_LEFT, -1, NUMBER_SIZE).x
	return PILL_HEIGHT + 6.0 + width + 22.0


## A kind's pill, in the box's own coordinates.
func _pill_rect(kind: String) -> Rect2:
	var x := size.x
	for i in range(KINDS.size() - 1, -1, -1):
		var width := _pill_width(KINDS[i])
		x -= width
		if KINDS[i] == kind:
			return Rect2(x, 0, width, PILL_HEIGHT)
		x -= PILL_GAP
	return Rect2()


func _name_width(kind: String) -> float:
	return get_theme_default_font().get_string_size(Texts.HUD_NAMES[kind], HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE).x


## Each lamp with its name under it, right to left from the box's right edge: one
## Rect2 per lamp (the part a tap lands on), in lamp_order().
func _lamp_slots() -> Array[Rect2]:
	var font := get_theme_default_font()
	var keys := _lamps.keys()
	var slots: Array[Rect2] = []
	slots.resize(keys.size())
	var x := size.x - BACKING_PAD
	for i in range(keys.size() - 1, -1, -1):
		var lamp_name: String = Texts.LAMP_NAMES.get(keys[i], keys[i])
		var width := maxf(LAMP_RADIUS * 2.0, font.get_string_size(lamp_name, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE).x) + 16.0
		x -= width
		slots[i] = Rect2(x, LAMP_ROW_TOP, width, LAMP_NAME_Y - LAMP_ROW_TOP)
		x -= 8.0
	return slots


## The dark see-through panel behind the lamps.
func lamp_row_rect() -> Rect2:
	var slots := _lamp_slots()
	if slots.is_empty():
		return Rect2()
	return Rect2(slots[0].position.x - BACKING_PAD, LAMP_ROW_TOP, size.x - slots[0].position.x + BACKING_PAD, LAMP_NAME_Y - LAMP_ROW_TOP)


## The centre of lamp `index`, counted from the right.
func _lamp_centre(index: int) -> Vector2:
	var slots := _lamp_slots()
	var slot: Rect2 = slots[slots.size() - 1 - index]
	return Vector2(slot.get_center().x, LAMP_Y)


## Lamp contexts left to right, as drawn.
func lamp_order() -> Array:
	return _lamps.keys()


## The lamp of `context`'s centre on the screen (for the tests).
func lamp_global(context: String) -> Vector2:
	var keys := _lamps.keys()
	var index := keys.size() - 1 - keys.find(context)
	return get_global_transform() * _lamp_centre(index)


## Touches only land on the pills and the lamps row; the rest of the wide box lets them through.
func _has_point(point: Vector2) -> bool:
	if not visible:
		return false
	for kind: String in KINDS:
		if _pill_rect(kind).grow(PILL_GAP / 2.0).has_point(point):
			return true
	return not _lamps.is_empty() and lamp_row_rect().has_point(point)


func _gui_input(event: InputEvent) -> void:
	var press := event as InputEventMouseButton
	if press == null or not press.pressed or press.button_index != MOUSE_BUTTON_LEFT:
		return
	var what := thing_at(press.position)
	if not what.is_empty():
		tap(what)
	accept_event()


## What is under a point of the box: "coin", "star", "today", a lamp's context, or "".
func thing_at(point: Vector2) -> String:
	var keys := _lamps.keys()
	var slots := _lamp_slots()
	for i in keys.size():
		if slots[i].grow(7.0).has_point(point):
			return keys[i]
	if point.y > NAME_Y:
		return ""
	for kind: String in KINDS:
		if _pill_rect(kind).grow(PILL_GAP / 2.0).has_point(point):
			return kind
	return ""


## Shows what a picture or lamp means under the box, and reads it aloud when the
## phone has a Filipino voice. The same picture again hides it.
func tap(what: String) -> void:
	Sfx.play(self, "tap")
	if _tip.visible and _tip_for == what:
		hide_tip()
		return
	_tip_for = what
	_tip_label.text = tip_text(what)
	_tip.visible = true
	_tip.size = Vector2.ZERO
	_tip.reset_size()
	var back := backing_rect()
	_tip.position = Vector2(size.x - _tip.size.x, back.end.y + 8.0)
	_tip_left = TIP_TIME
	Speech.say(_tip_label.text)


func hide_tip() -> void:
	_tip.visible = false
	_tip_left = 0.0
	_tip_for = ""


## The explanation shown in the tip, or "" when nothing is open.
func tip_shown() -> String:
	return _tip_label.text if _tip.visible else ""


func tip_text(what: String) -> String:
	if Texts.HUD_TIPS.has(what):
		return Texts.HUD_TIPS[what]
	var lamp: Dictionary = _lamps.get(what, {})
	var lamp_name: String = Texts.LAMP_NAMES.get(what, what)
	if lamp.get("passed", false):
		return Texts.HUD_LAMP_TIP_LIT % lamp_name
	return Texts.HUD_LAMP_TIP % [lamp_name, mini(int(lamp.get("correct", 0)), int(lamp.get("needed", 12))), int(lamp.get("needed", 12))]


func _add_tip() -> void:
	_tip = UiKit.panel()
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.visible = false
	_tip_label = UiKit.label("", UiKit.TEXT_BODY, UiKit.TEXT_COLOR)
	_tip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip_label.custom_minimum_size.x = 440
	_tip.add_child(_tip_label)
	add_child(_tip)


func _draw() -> void:
	var font := get_theme_default_font()
	for kind: String in KINDS:
		var pill := _pill_rect(kind)
		_draw_pill(pill)
		var centre: Vector2 = pill.position + Vector2(PILL_HEIGHT / 2.0, PILL_HEIGHT / 2.0)
		var grow: float = 1.0 + 0.35 * float(_pop[kind])
		draw_circle(centre, PILL_HEIGHT / 2.0 - 5.0, Color(1, 1, 1, 0.22))
		draw_icon(self, kind, centre, ICON_RADIUS * grow)
		var size_now := int(NUMBER_SIZE * grow)
		var at := Vector2(pill.position.x + PILL_HEIGHT + 4.0, centre.y + size_now * 0.36)
		draw_string_outline(font, at, _text(kind), HORIZONTAL_ALIGNMENT_LEFT, -1, size_now, 7, PILL_LIP)
		draw_string(font, at, _text(kind), HORIZONTAL_ALIGNMENT_LEFT, -1, size_now, Color.WHITE)
	if _lamps.is_empty():
		return
	var row := StyleBoxFlat.new()
	row.bg_color = BACKING
	row.border_color = Color(1, 1, 1, 0.25)
	row.set_border_width_all(2)
	row.set_corner_radius_all(22)
	draw_style_box(row, lamp_row_rect())
	var keys := _lamps.keys()
	var slots := _lamp_slots()
	for i in keys.size():
		var context: String = keys[i]
		var lamp: Dictionary = _lamps[context]
		var centre := Vector2(slots[i].get_center().x, LAMP_Y)
		draw_lamp(self, centre, LAMP_RADIUS, int(lamp.correct), int(lamp.needed), bool(lamp.passed))
		var lamp_name: String = Texts.LAMP_NAMES.get(context, context)
		var name_w := font.get_string_size(lamp_name, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE).x
		var at := Vector2(centre.x - name_w / 2.0, LAMP_NAME_Y - 12.0)
		draw_string_outline(font, at, lamp_name, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE, 6, OUTLINE)
		draw_string(font, at, lamp_name, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE, Color.WHITE)


## A glossy blue pill like the start screen's round buttons: white rim, darker lip,
## a soft shine on its top half.
func _draw_pill(pill: Rect2) -> void:
	var radius := int(PILL_HEIGHT / 2.0)
	var lip := StyleBoxFlat.new()
	lip.bg_color = PILL_LIP
	lip.set_corner_radius_all(radius)
	draw_style_box(lip, Rect2(pill.position + Vector2(0, 5), pill.size))
	var face := StyleBoxFlat.new()
	face.bg_color = PILL
	face.border_color = Color(1, 1, 1, 0.9)
	face.set_border_width_all(3)
	face.set_corner_radius_all(radius)
	draw_style_box(face, pill)
	var shine := StyleBoxFlat.new()
	shine.bg_color = Color(1, 1, 1, 0.16)
	shine.set_corner_radius_all(radius - 6)
	draw_style_box(shine, Rect2(pill.position + Vector2(PILL_HEIGHT * 0.9, 5), Vector2(pill.size.x - PILL_HEIGHT * 0.9 - 10, pill.size.y * 0.38)))


## One context lamp: dark until the first right answers, then a gold ring grows round it
## (correct of needed); once passed it is solid gold with a check mark, so done and not
## done differ by shape as well as colour. The count shows inside while it fills.
static func draw_lamp(canvas: CanvasItem, centre: Vector2, radius: float, correct: int, needed: int, passed: bool) -> void:
	canvas.draw_circle(centre, radius + 3.0, OUTLINE)
	if passed:
		canvas.draw_circle(centre, radius + 6.0, Color(LAMP_ON, 0.3))  # a glow round a lit lamp
		canvas.draw_circle(centre, radius, LAMP_ON)
		canvas.draw_polyline(PackedVector2Array([centre + Vector2(-10, 0), centre + Vector2(-3, 8), centre + Vector2(11, -8)]),
				OUTLINE, 5.0, true)
		return
	canvas.draw_circle(centre, radius, LAMP_OFF)
	canvas.draw_arc(centre, radius - 3.0, 0, TAU, 40, Color(1, 1, 1, 0.25), 4.0, true)
	var fill := clampf(float(correct) / maxf(float(needed), 1.0), 0.0, 1.0)
	if fill > 0.0:
		canvas.draw_arc(centre, radius - 3.0, -PI / 2, -PI / 2 + TAU * fill, 40, LAMP_FILL, 6.0, true)
	var font: Font = ThemeDB.fallback_font  # the project font (Andika) once it is set
	var text := str(mini(correct, needed))
	var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
	canvas.draw_string(font, centre + Vector2(-width / 2.0, 7), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color.WHITE)


## Draws a coin, a star or the sun ("today") on any CanvasItem.
static func draw_icon(canvas: CanvasItem, kind: String, centre: Vector2, radius: float) -> void:
	match kind:
		"coin":
			canvas.draw_circle(centre, radius + 2.0, OUTLINE)
			canvas.draw_circle(centre, radius, Color(0.98, 0.76, 0.18))
			canvas.draw_circle(centre, radius * 0.62, Color(1.0, 0.86, 0.36))
			canvas.draw_rect(Rect2(centre - Vector2(radius * 0.12, radius * 0.38), Vector2(radius * 0.24, radius * 0.76)),
					Color(0.85, 0.6, 0.1))
		"star":
			var points := PackedVector2Array()
			for i in 10:
				var angle := -PI / 2 + i * PI / 5
				points.append(centre + Vector2(cos(angle), sin(angle)) * (radius * 1.2 if i % 2 == 0 else radius * 0.5))
			var rim := points.duplicate()
			rim.append(points[0])
			canvas.draw_colored_polygon(points, Color(1.0, 0.85, 0.2))
			canvas.draw_polyline(rim, OUTLINE, 2.5, true)
		"today":
			for i in 8:
				var angle := i * PI / 4
				var dir := Vector2(cos(angle), sin(angle))
				canvas.draw_line(centre + dir * radius * 0.75, centre + dir * radius * 1.25, Color(1.0, 0.6, 0.15), 3.0, true)
			canvas.draw_circle(centre, radius * 0.7 + 2.0, OUTLINE)
			canvas.draw_circle(centre, radius * 0.7, Color(1.0, 0.72, 0.2))
