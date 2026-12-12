class_name MoveButton
extends RefCounted
## The big "move" buttons of the fishing and running games (REQ-510): a large tap target with
## the move's picture on top and its word below. From the old build.
## Each move always has the same colour and picture, so colour never gives the answer
## away: ROLYO (the r form) is blue with a reel, DAGIT (the d form) orange with a hook.

const INK := Color("3b2412")
const COLOURS := {"r": Color("3f9ad1"), "d": Color("d9703a")}  ## RuleEngine.FORM_R / FORM_D
const ICONS := {
	Texts.GAME_FISHING: {
		"r": preload("res://assets/art/icon_rolyo.svg"),
		"d": preload("res://assets/art/icon_dagit.svg"),
	},
	Texts.GAME_RUNNING: {
		"r": preload("res://assets/art/icon_ragasa.svg"),
		"d": preload("res://assets/art/icon_dapa.svg"),
	},
}
const SIZE := Vector2(250, 150)
## The sound each move's button plays when tapped (Sfx; the right/wrong sound follows).
const SOUNDS := {
	"ROLYO": "rolyo", "DAGIT": "dagit",   # Texts.MOVES fishing
	"RAGASA": "ragasa", "DAPA": "dapa",   # Texts.MOVES running
	"SARIWA": "sariwa", "IBALIK": "ibalik",  # Texts.PRACTICE_KEEP / PRACTICE_THROW (Palengke)
}


## The button for a game's move that gives `form` (word from Texts.MOVES).
## Every move button carries a round badge with its letter, so ROLYO and RAGASA both read
## "r" and DAGIT and DAPA both read "d": the move names change per game, the letter does not.
static func for_move(game: String, form: String) -> Button:
	var icons: Dictionary = ICONS.get(game, {})
	var b := make(Texts.MOVES[game][form], icons.get(form), COLOURS[form])
	add_badge(b, form, COLOURS[form])
	return b


static func add_badge(b: Button, letter: String, color: Color) -> void:
	var badge := Label.new()
	badge.name = "Badge"
	badge.text = letter
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_theme_font_size_override("font_size", 34)
	badge.add_theme_color_override("font_color", color.darkened(0.35))
	var round_box := StyleBoxFlat.new()
	round_box.bg_color = Color.WHITE
	round_box.border_color = INK
	round_box.set_border_width_all(4)
	round_box.set_corner_radius_all(28)
	badge.add_theme_stylebox_override("normal", round_box)
	badge.position = Vector2(-14, -14)
	badge.size = Vector2(56, 56)
	b.add_child(badge)


static func make(text: String, icon: Texture2D, color: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.icon = icon
	b.expand_icon = true
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = SIZE
	b.add_theme_font_size_override("font_size", 38)
	b.add_theme_constant_override("icon_max_width", 92)
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color"]:
		b.add_theme_color_override(color_name, Color.WHITE)
	b.add_theme_color_override("font_outline_color", INK)
	b.add_theme_constant_override("outline_size", 10)
	paint(b, color)
	var sound: String = SOUNDS.get(text, "tap")
	b.pressed.connect(func() -> void: Sfx.play(b, sound, 0.03))
	return b


## Gives a button its colour.
static func paint(b: Button, color: Color) -> void:
	for state in ["normal", "hover", "pressed", "disabled"]:
		var box := StyleBoxFlat.new()
		box.bg_color = color.darkened(0.15) if state == "pressed" else color
		box.border_color = INK
		box.set_border_width_all(6)
		box.set_corner_radius_all(30)
		box.set_content_margin_all(10)
		box.shadow_color = Color(0, 0, 0, 0.25)
		box.shadow_size = 6
		box.shadow_offset = Vector2(0, 6)
		b.add_theme_stylebox_override(state, box)
