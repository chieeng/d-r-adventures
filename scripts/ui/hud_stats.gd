class_name HudStats
extends Control
## Top-right HUD box (REQ-115, REQ-108): coins, lifetime bituin and today's bituin against
## the daily goal, each as a picture with its number (a coin, a star, a sun for "today"),
## and one contest lamp per context of the island being worked on. A lamp fills with the
## counted correct answers (of 12 needed) and lights, with a check mark, when passed.
## Reads the Store autoload and refreshes itself when rewards or the profile change; a new
## reward counts up with a little pop once the flying coin (Juice.fly_rewards) arrives.

const LAMP_RADIUS := 16.0
const LAMP_GAP := 96.0
const LAMP_OFF := Color(0.25, 0.25, 0.3, 0.75)
const LAMP_FILL := Color(1.0, 0.85, 0.35, 0.55)
const LAMP_ON := Color(1.0, 0.85, 0.2, 1.0)
const NUMBER_SIZE := 30
const ICON_RADIUS := 15.0
const ROW_Y := 20.0          ## centre line of the coin / star / today row
const LAMP_Y := 76.0
const OUTLINE := Color(0.1, 0.2, 0.3)
const COUNT_DELAY := 0.45    ## the flying reward takes this long to reach the box
const COUNT_TIME := 0.4
const KINDS := ["coin", "star", "today"]
## Room at the right for the round pause button (PauseMenu) at the top right corner.
const PAUSE_ROOM := 104.0

var area_id := ""  ## island whose lamps are shown; "" = Store.target_area()

var _shown := {"coin": 0.0, "star": 0.0, "today": 0.0}   ## numbers drawn now (they count up)
var _target := {"coin": 0, "star": 0, "today": 0}
var _pop := {"coin": 0.0, "star": 0.0, "today": 0.0}     ## 0..1 extra size while popping
var _lamps: Dictionary = {}
var _first := true


func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -620 - PAUSE_ROOM
	offset_right = -16 - PAUSE_ROOM
	offset_top = 64
	offset_bottom = 170
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var store := get_node_or_null("/root/Store")
	if store:
		store.rewards_changed.connect(func(_c: int, _b: int) -> void: refresh())
		store.profile_changed.connect(refresh)
	refresh()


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


## The screen area actually drawn on (icons, numbers, lamps and their names), so other
## things (the sea name tags) only keep clear of that, not of the whole wide box.
func content_rect() -> Rect2:
	var left: float = _layout()["coin"].x - ICON_RADIUS - 6.0
	if not _lamps.is_empty():
		left = minf(left, size.x - LAMP_RADIUS - 8 - LAMP_GAP * (_lamps.size() - 1) - LAMP_GAP / 2.0)
	var top_left := get_global_rect().position + Vector2(left, 0)
	return Rect2(top_left, Vector2(get_global_rect().end.x - top_left.x, size.y))


## Icon centres, right to left: today at the right edge, then the bituin, then the coins.
func _layout() -> Dictionary:
	var font := get_theme_default_font()
	var at := {}
	var x := size.x - 8.0
	for i in range(KINDS.size() - 1, -1, -1):
		var kind: String = KINDS[i]
		var width := font.get_string_size(_text(kind), HORIZONTAL_ALIGNMENT_LEFT, -1, NUMBER_SIZE).x
		x -= width + 8.0 + ICON_RADIUS
		at[kind] = Vector2(x, ROW_Y)
		x -= ICON_RADIUS + 22.0
	return at


func _draw() -> void:
	var font := get_theme_default_font()
	var places := _layout()
	for kind: String in KINDS:
		var centre: Vector2 = places[kind]
		var grow: float = 1.0 + 0.35 * float(_pop[kind])
		draw_icon(self, kind, centre, ICON_RADIUS * grow)
		var size_now := int(NUMBER_SIZE * grow)
		var at := centre + Vector2(ICON_RADIUS + 8.0, size_now * 0.36)
		draw_string_outline(font, at, _text(kind), HORIZONTAL_ALIGNMENT_LEFT, -1, size_now, 8, OUTLINE)
		draw_string(font, at, _text(kind), HORIZONTAL_ALIGNMENT_LEFT, -1, size_now, Color.WHITE)
	var x := size.x - LAMP_RADIUS - 8
	var keys := _lamps.keys()
	keys.reverse()
	for context: String in keys:
		var lamp: Dictionary = _lamps[context]
		var centre := Vector2(x, LAMP_Y)
		draw_circle(centre, LAMP_RADIUS, LAMP_OFF)
		if lamp.passed:
			draw_circle(centre, LAMP_RADIUS, LAMP_ON)
			# A check mark too, so a lit lamp does not rely on colour alone.
			draw_polyline(PackedVector2Array([centre + Vector2(-7, 0), centre + Vector2(-2, 6), centre + Vector2(8, -6)]),
					OUTLINE, 4.0, true)
		elif lamp.correct > 0:
			draw_circle(centre, LAMP_RADIUS * minf(float(lamp.correct) / lamp.needed, 1.0), LAMP_FILL)
		draw_arc(centre, LAMP_RADIUS, 0, TAU, 32, Color.WHITE, 2.0, true)
		var lamp_name: String = Texts.LAMP_NAMES.get(context, context)
		var width := font.get_string_size(lamp_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		draw_string_outline(font, centre + Vector2(-width / 2, 40), lamp_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 6, OUTLINE)
		draw_string(font, centre + Vector2(-width / 2, 40), lamp_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color.WHITE)
		x -= LAMP_GAP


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
