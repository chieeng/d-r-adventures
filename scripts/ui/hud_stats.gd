class_name HudStats
extends Control
## Top-right HUD box (REQ-115, REQ-108): coins, lifetime bituin, today's bituin against
## the daily goal, and one contest lamp per context of the island being worked on.
## A lamp fills with the counted correct answers (of 12 needed) and lights when passed.
## Reads the Store autoload and refreshes itself when rewards or the profile change.

const LAMP_RADIUS := 16.0
const LAMP_GAP := 96.0
const LAMP_OFF := Color(0.25, 0.25, 0.3, 0.75)
const LAMP_FILL := Color(1.0, 0.85, 0.35, 0.55)
const LAMP_ON := Color(1.0, 0.85, 0.2, 1.0)

var area_id := ""  ## island whose lamps are shown; "" = Store.target_area()

var _line: Label
var _lamps: Dictionary = {}


func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -620
	offset_right = -16
	offset_top = 64
	offset_bottom = 170
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_line = Label.new()
	_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_line.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_line.add_theme_font_size_override("font_size", 24)
	_line.add_theme_color_override("font_color", Color.WHITE)
	_line.add_theme_color_override("font_outline_color", Color(0.1, 0.2, 0.3))
	_line.add_theme_constant_override("outline_size", 8)
	add_child(_line)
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
	_line.text = "%s   %s   %s" % [Texts.COINS % store.coins(), Texts.BITUIN % store.bituin(), Texts.TODAY % today_shown(stars)]
	_lamps = store.gate_status(area_id if not area_id.is_empty() else store.target_area())
	queue_redraw()


## Today's bituin as the HUD shows it: it stops at the daily goal (12/12), because the
## stamp is earned at 12. The profile keeps the real count (it can go past 12).
static func today_shown(stars: int) -> int:
	return clampi(stars, 0, Trainer.DAILY_GOAL)


func _draw() -> void:
	var font := get_theme_default_font()
	var x := size.x - LAMP_RADIUS - 8
	var keys := _lamps.keys()
	keys.reverse()
	for context: String in keys:
		var lamp: Dictionary = _lamps[context]
		var centre := Vector2(x, 62)
		draw_circle(centre, LAMP_RADIUS, LAMP_OFF)
		if lamp.passed:
			draw_circle(centre, LAMP_RADIUS, LAMP_ON)
		elif lamp.correct > 0:
			draw_circle(centre, LAMP_RADIUS * minf(float(lamp.correct) / lamp.needed, 1.0), LAMP_FILL)
		draw_arc(centre, LAMP_RADIUS, 0, TAU, 32, Color.WHITE, 2.0, true)
		var lamp_name: String = Texts.LAMP_NAMES.get(context, context)
		var width := font.get_string_size(lamp_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		draw_string_outline(font, centre + Vector2(-width / 2, 40), lamp_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 6, Color(0.1, 0.2, 0.3))
		draw_string(font, centre + Vector2(-width / 2, 40), lamp_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color.WHITE)
		x -= LAMP_GAP
